#!/usr/bin/env bash
# Aplica les regles UFW base del homelab i les regles DOCKER-USER per a AdGuard.
# Ús: sudo bash scripts/apply-ufw.sh
# Llegeix LAN_CIDR, LAN_IFACE, LAN_IP i SSH_ALLOW_WAN de /opt/homelab/.env si existeix.
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${ENV_FILE:-/opt/homelab/.env}"
if [[ ! -f "$ENV_FILE" && -f "$(dirname "$SCRIPT_DIR")/.env" ]]; then
    ENV_FILE="$(dirname "$SCRIPT_DIR")/.env"
fi
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck disable=SC1090
    set -a; source "$ENV_FILE"; set +a
fi

LAN_CIDR="${LAN_CIDR:-192.0.2.10/24}"
LAN_IFACE="${LAN_IFACE:-end0}"
SSH_ALLOW_WAN="${SSH_ALLOW_WAN:-0}"

if ! ip link show "$LAN_IFACE" >/dev/null 2>&1; then
    echo "AVÍS: la interfície $LAN_IFACE no existeix. Comprova LAN_IFACE amb: ip -br link" >&2
fi

echo "Aplicant UFW: LAN_CIDR=$LAN_CIDR LAN_IFACE=$LAN_IFACE SSH_ALLOW_WAN=$SSH_ALLOW_WAN"

ufw --force default deny incoming
ufw --force default allow outgoing
ufw --force default deny routed

# SSH: només LAN per defecte (recomanat). Si cal accés extern, posa SSH_ALLOW_WAN=1
# i idealment restringeix-lo per IP o fes servir una VPN.
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 22 proto tcp comment 'SSH LAN'
if [[ "$SSH_ALLOW_WAN" == "1" ]]; then
    ufw limit 22/tcp comment 'SSH limitat (WAN)'
fi

# Web públic: només Caddy
ufw allow 80/tcp comment 'Caddy HTTP/ACME'
ufw allow 443/tcp comment 'Caddy HTTPS'
ufw allow 443/udp comment 'Caddy HTTP/3'

# NAS: només xarxa local
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 445 proto tcp comment 'Samba LAN'
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 2049 proto tcp comment 'NFS LAN'
# NFS pot fer servir mountd/rpcbind en NFSv3; si uses NFSv3, afegeix:
# ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 111 proto tcp
# ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 111 proto udp
# ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 20048 proto tcp

# AdGuard Home: DNS només des de la xarxa local. Els ports publicats amb
# `ports:` de Docker passen per FORWARD/DOCKER-USER (no per INPUT): la defensa
# efectiva és la regla DOCKER-USER d'apply-docker-user.sh; aquestes regles UFW
# són defensa en profunditat i cobreixen el fallback amb network_mode: host.
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 53 proto tcp comment 'AdGuard DNS LAN TCP'
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 53 proto udp comment 'AdGuard DNS LAN UDP'

ufw --force enable
ufw status verbose

# Regla DOCKER-USER: 53/tcp i 53/udp només per a LAN_CIDR (si Docker ja hi és).
if [[ -f "$SCRIPT_DIR/apply-docker-user.sh" ]]; then
    if command -v iptables >/dev/null 2>&1 && iptables -nL DOCKER-USER >/dev/null 2>&1; then
        bash "$SCRIPT_DIR/apply-docker-user.sh"
    else
        echo "AVÍS: Docker encara no ha creat la cadena DOCKER-USER; executa apply-docker-user.sh després d'instal·lar/arrencar Docker (o habilita homelab-firewall.service)." >&2
    fi
fi
