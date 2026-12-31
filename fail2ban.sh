#!/usr/bin/env bash
# =============================================================================
# fail2ban.sh — Fail2ban para SSH e Apache (bloqueio após 3 tentativas)
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root

info "=== [1/5] Instalação ==="
install_pkgs fail2ban fail2ban-firewalld

info "=== [2/5] Configuração jail.local ==="
JAIL="/etc/fail2ban/jail.local"
backup_file "$JAIL"
cat > "$JAIL" <<'EOF'
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 3
backend  = systemd
banaction = firewallcmd-rich-rules
destemail = root@localhost
sender    = fail2ban@localhost
action    = %(action_mwl)s

[sshd]
enabled = true
port    = ssh
maxretry = 3
bantime = 1h

[apache-auth]
enabled = true
port    = http,https
maxretry = 3
bantime = 1h

[apache-badbots]
enabled = true
port    = http,https
maxretry = 3
bantime = 1h
EOF
ok "jail.local escrito."

info "=== [3/5] Ativar e iniciar ==="
systemctl enable --now fail2ban
sleep 1
if service_active fail2ban; then
  ok "fail2ban ativo."
else
  erro "fail2ban não arrancou — vê: journalctl -u fail2ban -n 50"
  exit 1
fi

info "=== [4/5] Estado das jails ==="
fail2ban-client status 2>/dev/null || true
fail2ban-client status sshd 2>/dev/null || true

info "=== [5/5] Registo ==="
seg_log "FAIL2BAN: ativo jails=$(fail2ban-client status 2>/dev/null | grep 'Jail list' | sed 's/.*Jail list:[[:space:]]*//')"
ok "Script 05 concluído."
