#!/usr/bin/env bash
# =============================================================================
# network_firewall.sh — Rede (IP fixo) e Firewall (firewalld)
# =============================================================================

source "$(dirname "$0")/lib/common.sh"

check_root

IP_FIXO=""; GW=""; IFACE=""; DNS=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ip) IP_FIXO="$2"; shift 2 ;;
    --gw) GW="$2"; shift 2 ;;
    --iface) IFACE="$2"; shift 2 ;;
    --dns) DNS="$2"; shift 2 ;;
    *) erro "Opção desconhecida: $1"; exit 1 ;;
  esac
done

info "=== [1/5] Detetar IP público ==="
IP_PUB="$(curl -s --max-time 10 https://ifconfig.me || echo "")"
[[ -n "$IP_PUB" ]] && ok "IP público: $IP_PUB" || aviso "Sem acesso à Internet para obter o IP público."

info "=== [2/5] Interface de rede e IP fixo ==="
if [[ -z "$IFACE" ]]; then
  IFACE="$(ip -o route show default | awk '{print $5; exit}')"
fi
if [[ -z "$IFACE" ]]; then
  erro "Não consegui determinar a interface de rede."
  exit 1
fi
info "Interface: $IFACE"
CON_NAME="$(nmcli -t -f NAME,DEVICE connection show --active | awk -F: -v d="$IFACE" '$2==d{print $1; exit}')"
[[ -n "$CON_NAME" ]] || CON_NAME="$IFACE"
info "Ligação NetworkManager: $CON_NAME"

if [[ -n "$IP_FIXO" && -n "$GW" ]]; then
  info "A configurar IP fixo $IP_FIXO (gw $GW) em $CON_NAME ..."
  nmcli connection modify "$CON_NAME" \
    ipv4.method manual \
    ipv4.addresses "$IP_FIXO" \
    ipv4.gateway "$GW"
  [[ -n "$DNS" ]] && nmcli connection modify "$CON_NAME" ipv4.dns "$DNS"
  nmcli connection up "$CON_NAME"
  ok "IP fixo aplicado. Verifica com: ip -4 addr show $IFACE"
else
  aviso "Sem --ip/--gw: não alterei a configuração de rede (evita perder o SSH)."
  info "Exemplo: $0 --ip 192.168.1.50/24 --gw 192.168.1.1 --iface $IFACE"
fi

info "=== [3/5] Firewall (firewalld) ==="
install_pkgs firewalld
enable_start firewalld

# Abre apenas 22, 80, 443
for p in 22 80 443; do
  if firewall-cmd --permanent --query-port="${p}/tcp" &>/dev/null; then
    info "Porta ${p}/tcp já aberta."
  else
    firewall-cmd --permanent --add-port="${p}/tcp" >/dev/null
    ok "Porta ${p}/tcp aberta."
  fi
done
firewall-cmd --reload >/dev/null
ok "firewalld recarregado."

info "=== [4/5] Estado do firewall ==="
firewall-cmd --list-all

info "=== [5/5] Testes de conectividade ==="
PING_OK=0
ping -c 2 -W 3 1.1.1.1 &>/dev/null && { ok "Ping a 1.1.1.1 OK"; PING_OK=1; } || aviso "Ping a 1.1.1.1 falhou (pode estar bloqueado)."
if [[ -n "$IP_PUB" ]]; then
  CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "http://${IP_PUB}/" || echo 000)"
  info "curl http://${IP_PUB}/ -> HTTP $CODE"
else
  aviso "Sem IP público — teste externo ignorado."
fi

info "Nota: o redirecionamento de portas no router (NAT) NÃO é automatizável de forma fiável."
info "      Se for VM em cloud, o IP público já é fixo e não há NAT a configurar."
ok "Script 03 concluído."
