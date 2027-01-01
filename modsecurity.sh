#!/usr/bin/env bash
# =============================================================================
# modsecurity.sh — ModSecurity + OWASP CRS no Apache
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root

info "=== [1/5] Instalação ==="
install_pkgs mod_security mod_security_crs

info "=== [2/5] Ativar módulo ==="
if [[ -f /etc/httpd/conf.modules.d/10-mod_security.conf ]]; then
  info "Módulo já carregado via 10-mod_security.conf"
else
  aviso "Ficheiro de módulo não encontrado — verifica a instalação."
fi

info "=== [3/5] Configuração base ==="
MODSEC_CONF="/etc/httpd/conf.d/mod_security.conf"
backup_file "$MODSEC_CONF"
if [[ -f "$MODSEC_CONF" ]]; then
  set_ini "$MODSEC_CONF" "SecRuleEngine" "On"
else
  cat > "$MODSEC_CONF" <<'EOF'
SecRuleEngine On
SecRequestBodyAccess On
SecResponseBodyAccess Off
SecAuditEngine RelevantOnly
SecAuditLog /var/log/httpd/modsec_audit.log
IncludeOptional /etc/httpd/modsecurity.d/*.conf
IncludeOptional /usr/share/mod_security_crs/*.conf
EOF
  ok "Criado $MODSEC_CONF"
fi

info "=== [4/5] Reiniciar Apache ==="
restart_if_active httpd
sleep 1
if service_active httpd; then
  ok "Apache ativo com ModSecurity."
else
  erro "Apache não arrancou — verifica: apachectl configtest"
  exit 1
fi

info "=== [5/5] Testes de proteção (SQLi e XSS) ==="
IP_PUB="$(curl -s --max-time 10 https://ifconfig.me || echo "127.0.0.1")"
BASE="http://${IP_PUB}"

SQLI="http://${BASE}/?id=1%27%20OR%20%271%27%3D%271"
XSS="http://${BASE}/?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"

for nome_url in "SQLi|$SQLI" "XSS|$XSS"; do
  nome="${nome_url%%|*}"; url="${nome_url#*|}"
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url" || echo 000)"
  info "Teste $nome -> HTTP $code"
  if [[ "$code" == "403" || "$code" == "406" ]]; then
    ok "$nome bloqueado (HTTP $code)"
    seg_log "MODSECURITY: $nome bloqueado (HTTP $code)"
  else
    aviso "$nome devolveu $code — verifica as regras CRS."
  fi
done

info "Log de auditoria: /var/log/httpd/modsec_audit.log"
ok "Script 06 concluído."
