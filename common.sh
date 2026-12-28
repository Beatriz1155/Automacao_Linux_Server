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
  chmod 640 "$LOG_FILE"
}

_log() {
  local nivel="$1"; shift
  local ts; ts="$(date '+%Y-%m-%d %H:%M:%S')"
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

info()  { _log INFO  "$@"; }
ok()    { _log OK    "$@"; }
aviso() { _log AVISO "$@"; }
erro()  { _log ERRO  "$@"; }

# Regista no log de segurança (usado pelos scripts 4, 5, 6, 11)
seg_log() {
  local ts; ts="$(date '+%Y-%m-%d %H:%M:%S')"
  mkdir -p "$(dirname "$SEG_LOG")"
  echo "[$ts] $*" >> "$SEG_LOG"
  chmod 640 "$SEG_LOG" 2>/dev/null || true
}

# --- Guardas ------------------------------------------------------------------
check_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    erro "Este script tem de ser executado como root (sudo)."
    exit 1
  fi
}

check_centos() {
  if [[ ! -f /etc/os-release ]]; then
    erro "/etc/os-release não encontrado — não consigo identificar o SO."
    exit 1
  fi
  # shellcheck disable=SC1091
  source /etc/os-release
  if [[ "${ID:-}" != "centos" && "${ID_LIKE:-}" != *rhel* ]]; then
    aviso "SO detetado: ${PRETTY_NAME:-desconhecido}. Este projeto foi escrito para CentOS Stream 10."
  else
    info "SO: ${PRETTY_NAME:-CentOS}"
  fi
}

# --- Idempotência: backup de ficheiro antes de editar -------------------------
# Uso: backup_file /etc/my.cnf
backup_file() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  mkdir -p "$BACKUP_CFG"
  local dest="${BACKUP_CFG}/$(echo "$f" | tr '/' '_').$(date +%Y%m%d-%H%M%S)"
  cp -a "$f" "$dest"
  info "Backup de $f -> $dest"
}

# --- Rollback: restaura o backup mais recente de um ficheiro ------------------
# Uso: restore_file /etc/my.cnf
restore_file() {
  local f="$1"
  local prefix="${BACKUP_CFG}/$(echo "$f" | tr '/' '_')."
  local last
  last="$(ls -1t "${prefix}"* 2>/dev/null | head -n1 || true)"
  if [[ -n "$last" ]]; then
    cp -a "$last" "$f"
    aviso "Restaurado $f a partir de $last"
  else
    aviso "Sem backup para restaurar: $f"
  fi
}

# --- Edição idempotente de ficheiros ini --------------------------------------
# Substitui a linha "chave = valor" se existir, senão acrescenta.
# Uso: set_ini /etc/my.cnf "max_connections" "100"
set_ini() {
  local f="$1" key="$2" val="$3"
  [[ -f "$f" ]] || { erro "Ficheiro não existe: $f"; return 1; }
  if grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$f"; then
    sed -i -E "s|^[[:space:]]*${key}[[:space:]]*=.*|${key} = ${val}|" "$f"
    info "  $key = $val (atualizado em $f)"
  else
    echo "${key} = ${val}" >> "$f"
    info "  $key = $val (adicionado em $f)"
  fi
}

# --- Serviços -----------------------------------------------------------------
service_active() { systemctl is-active --quiet "$1"; }

enable_start() {
  local svc="$1"
  systemctl enable --now "$svc"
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
pkg_installed() { rpm -q "$1" &>/dev/null; }

install_pkgs() {
  local pkgs=("$@")
  local missing=()
  for p in "${pkgs[@]}"; do
    pkg_installed "$p" || missing+=("$p")
  done
  if [[ ${#missing[@]} -eq 0 ]]; then
    ok "Todos os pacotes já instalados: ${pkgs[*]}"
    return 0
  fi
  info "A instalar: ${missing[*]}"
  dnf install -y "${missing[@]}"
  ok "Pacotes instalados."
}

# --- Fim ----------------------------------------------------------------------
trap 'rc=$?; [[ $rc -ne 0 ]] && erro "Script terminou com erro (código $rc) na linha ${LINENO}."' ERR
