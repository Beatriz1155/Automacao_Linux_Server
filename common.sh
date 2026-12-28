#!/usr/bin/env bash
# =============================================================================
# common.sh — biblioteca comum a todos os scripts do projeto
# Uso:  source "$(dirname "$0")/lib/common.sh"
# =============================================================================

set -euo pipefail

# --- Caminhos -----------------------------------------------------------------
PROJ_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LOG_DIR="/var/log/projeto"
LOG_FILE="${LOG_DIR}/setup.log"
SEG_LOG="/var/log/seguranca.log"
BACKUP_CFG="/var/backups/projeto-config"
ESTADO_DIR="/var/lib/projeto"

# --- Cores (desligadas se não for tty) ----------------------------------------
if [[ -t 1 ]]; then
  C_RED=$'\e[31m'; C_GRN=$'\e[32m'; C_YEL=$'\e[33m'; C_BLU=$'\e[34m'; C_RST=$'\e[0m'
else
  C_RED=''; C_GRN=''; C_YEL=''; C_BLU=''; C_RST=''
fi

# --- Logging ------------------------------------------------------------------
_init_log() {
  mkdir -p "$LOG_DIR" "$ESTADO_DIR"
  touch "$LOG_FILE"
  chmod 640 "$LOG_FILE" # 6 = ler e escrever (root) // 4 = só ler (grupo) // 0 = nada (outros)
}

_log() {
  local nivel="$1"; shift
  local ts; ts="$(date '+%Y-%m-%d %H:%M:%S')" #Timestamp ano/mês/dia hora/minuto/segundo
  local msg="[$ts] [$nivel] $*" 
  _init_log
  echo "$msg" >> "$LOG_FILE"
  case "$nivel" in
    OK)   echo "${C_GRN}✔${C_RST} $*" ;;
    ERRO) echo "${C_RED}✘${C_RST} $*" >&2 ;;
    AVISO) echo "${C_YEL}⚠${C_RST} $*" ;;
    INFO) echo "${C_BLU}ℹ${C_RST} $*" ;;
    *)    echo "$*" ;;
  esac
}

info()  { _log INFO  "$@"; } #chama a função log com nivel fixo e passa os argumentos
ok()    { _log OK    "$@"; }
aviso() { _log AVISO "$@"; }
erro()  { _log ERRO  "$@"; }

# Regista no log de segurança (usado pelos scripts 4, 5, 6, 11)
seg_log() {
  local ts; ts="$(date '+%Y-%m-%d %H:%M:%S')"
  mkdir -p "$(dirname "$SEG_LOG")" #-p não da erro se a pasta ja existir
  echo "[$ts] $*" >> "$SEG_LOG"
  chmod 640 "$SEG_LOG" 2>/dev/null || true #2>/dev/null esconde o erro e || true impede que o script aborte se o chmod falhar
}

# --- Guardas ------------------------------------------------------------------
check_root() {
  if [[ "${EUID}" -ne 0 ]]; then #Id do user not equal to 0(root) então erro
    erro "Este script tem de ser executado como root (sudo)."
    exit 1
  fi
}

check_centos() {
  if [[ ! -f /etc/os-release ]]; then #Se o -f(ficheiro) não existir(!) então erro
    erro "/etc/os-release não encontrado — não consigo identificar o SO."
    exit 1
  fi
  # shellcheck disable=SC1091
  source /etc/os-release #Carrega as variaveis do ficheiro para o script
  if [[ "${ID:-}" != "centos" && "${ID_LIKE:-}" != *rhel* ]]; then #Se as variaveis não baterem com info do centos aviso
    aviso "SO detetado: ${PRETTY_NAME:-desconhecido}. Este projeto foi escrito para CentOS Stream 10."
  else
    info "SO: ${PRETTY_NAME:-CentOS}"
  fi
}

# --- Idempotência: backup de ficheiro antes de editar -------------------------
# Uso: backup_file /etc/my.cnf
backup_file() {
  local f="$1" #Gaurda o ficheiro
  [[ -f "$f" ]] || return 0
  mkdir -p "$BACKUP_CFG"
  local dest="${BACKUP_CFG}/$(echo "$f" | tr '/' '_').$(date +%Y%m%d-%H%M%S)" #/var/backups/projeto-config/_etc_my.cnf.20261228-153000
  cp -a "$f" "$dest" #Copia e preserva permissões(-a)
  info "Backup de $f -> $dest"
}

# --- Rollback: restaura o backup mais recente de um ficheiro ------------------
# Uso: restore_file /etc/my.cnf
restore_file() {
  local f="$1"
  local prefix="${BACKUP_CFG}/$(echo "$f" | tr '/' '_')." #/var/backups/projeto-config/_etc_my.cnf.
  local last
  last="$(ls -1t "${prefix}"* 2>/dev/null | head -n1 || true)" #lista os backups mais recentes(ls -1t) mostra apenas o primeiro(head -n1)
  if [[ -n "$last" ]]; then #-n: não esta vazio
    cp -a "$last" "$f" #Copia o backup para o original
    aviso "Restaurado $f a partir de $last"
  else
    aviso "Sem backup para restaurar: $f"
  fi
}

# --- Edição idempotente de ficheiros ini --------------------------------------
# Uso: set_ini /etc/my.cnf "max_connections" "100"
set_ini() {
  local f="$1" key="$2" val="$3"
  [[ -f "$f" ]] || { erro "Ficheiro não existe: $f"; return 1; }
  if grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$f"; then #Por exemplo, procura se existe a linha que comece por (espaços) max_connections (espaços) =
    sed -i -E "s|^[[:space:]]*${key}[[:space:]]*=.*|${key} = ${val}|" "$f"#Editor(sed) para editar diretamente(-i) substituindo o antigo pelo novo(s|...|...|) 
    info "  $key = $val (atualizado em $f)"
  else
    echo "${key} = ${val}" >> "$f"
    info "  $key = $val (adicionado em $f)"
  fi
}

# --- Serviços -----------------------------------------------------------------
service_active() { systemctl is-active --quiet "$1"; } #Pergunta se o serviço esta ativo sem mostrar

enable_start() {
  local svc="$1"
  systemctl enable --now "$svc" #Inicia o serviço agora
  if service_active "$svc"; then
    ok "Serviço $svc ativo e habilitado."
  else
    erro "Serviço $svc NÃO está ativo."
    return 1
  fi
}

restart_if_active() {
  local svc="$1"
  if service_active "$svc"; then
    systemctl restart "$svc"
    ok "Serviço $svc reiniciado."
  else
    aviso "Serviço $svc não está ativo — não reiniciei."
  fi
}

# --- Pacotes ------------------------------------------------------------------
pkg_installed() { rpm -q "$1" &>/dev/null; } #Verifica se o pacote ja está instalado

install_pkgs() {
  local pkgs=("$@") #Pacotes que queremos instalar
  local missing=()
  for p in "${pkgs[@]}"; do
    pkg_installed "$p" || missing+=("$p") #Verificar se os pacotes estão instalados, se não guardar na variavel missing
  done
  if [[ ${#missing[@]} -eq 0 ]]; then
    ok "Todos os pacotes já instalados: ${pkgs[*]}"
    return 0
  fi
  info "A instalar: ${missing[*]}"
  dnf install -y "${missing[@]}"
  ok "Pacotes instalados."
}

# TRAP: armadilha (ou "apanha") que o Bash executa automaticamente quando acontece um certo evento. Neste caso um erro
trap 'rc=$?; [[ $rc -ne 0 ]] && erro "Script terminou com erro (código $rc) na linha ${LINENO}."' ERR 
