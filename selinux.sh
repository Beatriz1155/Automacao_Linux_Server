#!/usr/bin/env bash
# =============================================================================
# selinux.sh — SELinux em modo enforcing + relatórios e log centralizado
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root

info "=== [1/5] Estado do SELinux ==="
if ! command -v getenforce &>/dev/null; then
  install_pkgs policycoreutils selinux-policy-targeted
fi

ESTADO="$(getenforce 2>/dev/null || echo Disabled)"
info "Estado atual: $ESTADO"

if [[ "$ESTADO" == "Disabled" ]]; then
  erro "SELinux está desativado no kernel — ativa em /etc/selinux/config e reinicia."
  seg_log "SELINUX: estado=Disabled (ação necessária)"
  exit 1
fi

if [[ "$ESTADO" != "Enforcing" ]]; then
  info "A colocar SELinux em Enforcing..."
  setenforce 1
  sed -i -E 's|^SELINUX=.*|SELINUX=enforcing|' /etc/selinux/config
  ok "SELinux em Enforcing (persistente em /etc/selinux/config)."
else
  ok "SELinux já está em Enforcing."
fi

info "=== [2/5] Ferramentas de análise ==="
install_pkgs setroubleshoot-server policycoreutils-python-utils

info "=== [3/5] Contextos do diretório web ==="
restorecon -Rv /var/www/html >/dev/null 2>&1 || true
ls -Z /var/www/html 2>/dev/null | head -n 10 || true

info "=== [4/5] Relatório de negações (sealert) ==="
if [[ -f /var/log/audit/audit.log ]]; then
  if command -v sealert &>/dev/null; then
    sealert -a /var/log/audit/audit.log > /tmp/sealert.out 2>&1 || true
    N_NEG="$(grep -c 'denied' /var/log/audit/audit.log 2>/dev/null || echo 0)"
    info "Negação(ões) no audit.log: $N_NEG"
    seg_log "SELINUX: modo=$(getenforce) negacoes=$N_NEG"
    if [[ "$N_NEG" -gt 0 ]]; then
      aviso "Existem negações — vê /tmp/sealert.out e o log de segurança."
    fi
  else
    aviso "sealert não disponível."
  fi
else
  aviso "/var/log/audit/audit.log não existe (auditd pode não estar ativo)."
fi

info "=== [5/5] Estado final ==="
info "getenforce -> $(getenforce)"
ok "Script 04 concluído."