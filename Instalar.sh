#!/usr/bin/env bash
# =============================================================================
# 01_instalar.sh — Instalação dos serviços principais (Apache, PHP, MariaDB)
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root
check_centos

info "=== [1/5] Instalação de pacotes ==="
install_pkgs httpd php php-cli php-mysqlnd php-gd php-xml php-mbstring php-fpm mariadb-server mariadb curl #Pacotes a instalar

info "=== [2/5] Ativar serviços ==="
enable_start httpd
enable_start mariadb
# No CentOS 10 o PHP corre por omissão como módulo do Apache (php.conf);
if pkg_installed php-fpm; then
  enable_start php-fpm
fi

info "=== [3/5] Ficheiro de teste info.php ==="
INFO_PHP="/var/www/html/info.php"
if [[ -f "$INFO_PHP" ]]; then
  aviso "$INFO_PHP já existe — não sobrescrevi."
else
  #Apaga e escreve no ficheiro até a linha EOF
  cat > "$INFO_PHP" <<'EOF'
<?php
phpinfo();
EOF
  chown root:root "$INFO_PHP" #O dono passa a ser root e o grupo root
  chmod 644 "$INFO_PHP"
  ok "Criado $INFO_PHP"
fi

# SELinux: garantir contexto correto do diretório web
if command -v restorecon &>/dev/null; then #Verifica se o comando existe
  restorecon -Rv /var/www/html >/dev/null 2>&1 || true #Repõe o contexto SELinux para o Apache ler (etiqueta) o novo ficheiro
fi

info "=== [4/5] Verificação local ==="
sleep 1
LOCAL_CODE="$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/info.php || echo 000)" #Faz o pedido HTTP(curl) em silencio(-s) imprime so o codigo de resposta (-w '%{http_code}') no URL
if [[ "$LOCAL_CODE" == "200" ]]; then
  ok "HTTP local OK (200) em http://127.0.0.1/info.php"
else
  erro "HTTP local falhou (código $LOCAL_CODE)."
fi

info "=== [5/5] Verificação via IP público ==="
IP_PUB="$(curl -s --max-time 10 https://ifconfig.me || echo "")"
if [[ -z "$IP_PUB" ]]; then #Se estiver vazio(-z)
  aviso "Não foi possível obter o IP público (sem Internet?)."
else
  info "IP público detetado: $IP_PUB"
  PUB_CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://${IP_PUB}/info.php" || echo 000)"
  if [[ "$PUB_CODE" == "200" ]]; then
    ok "Acesso externo OK (200) em http://${IP_PUB}/info.php"
  else
    aviso "Acesso externo devolveu $PUB_CODE — verifica firewall (script 03) e port forwarding do router."
  fi
fi

info "=== Resumo ==="
for s in httpd mariadb; do
  printf '  %-10s %s\n' "$s" "$(systemctl is-active "$s" || true)"
done
