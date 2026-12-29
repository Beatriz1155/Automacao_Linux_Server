#!/usr/bin/env bash
# =============================================================================
# 02_mariadb.sh — Configuração segura do MariaDB (não-interativa)
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root

# Password do root: variável de ambiente ou argumento, nunca hardcoded no repo
ROOT_PASS="${MARIADB_ROOT_PASS:-${1:-}}"
if [[ -z "$ROOT_PASS" ]]; then
  erro "Define a password: MARIADB_ROOT_PASS='...' $0   ou   $0 'password'"
  exit 1
fi
if [[ ${#ROOT_PASS} -lt 12 ]]; then #Less than(-lt) 
  aviso "Password com menos de 12 caracteres — recomendado >= 12."
fi

info "=== [1/5] Garantir que o MariaDB está ativo ==="
enable_start mariadb

info "=== [2/5] Aplicar configuração segura ==="
# Nota: usa socket local (root sem password inicial) para aplicar as alterações.
mariadb --protocol=socket <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED BY '${ROOT_PASS}';
DELETE FROM mysql.user WHERE User='';
DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
FLUSH PRIVILEGES;
SQL
ok "Utilizadores anónimos removidos, base de dados test eliminada, privilégios recarregados."

info "=== [3/5] Desativar login remoto do root ==="
# Garantia extra: root só pode ligar-se localmente
mariadb -uroot -p"${ROOT_PASS}" -e "SELECT User,Host FROM mysql.user;" >/dev/null 2>&1 \
  && ok "Login root local validado com a nova password." \
  || { erro "Não foi possível autenticar com a nova password."; exit 1; }

info "=== [4/5] Verificar bind-address ==="
# Por omissão o MariaDB escuta só em 127.0.0.1 (bind-address no my.cnf).
if grep -qE '^[[:space:]]*bind-address' /etc/my.cnf.d/mariadb-server.cnf 2>/dev/null; then
  info "bind-address já definido em /etc/my.cnf.d/mariadb-server.cnf"
else
  info "bind-address não explícito — o MariaDB usa 127.0.0.1 por omissão (aceitável)."
fi

info "=== [5/5] Estado final ==="
mariadb -uroot -p"${ROOT_PASS}" -e "SELECT VERSION() AS versao;" 2>/dev/null || true
ok "Script mariadb concluído."
