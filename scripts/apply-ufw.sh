#!/usr/bin/env bash
# Aplica les regles UFW base del homelab, SSH via Tailscale i les regles DOCKER-USER (AdGuard i panells LAN).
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

LAN_CIDR="${LAN_CIDR:-}"
LAN_IFACE="${LAN_IFACE:-}"
SSH_ALLOW_WAN="${SSH_ALLOW_WAN:-0}"
TAILSCALE_IFACE="${TAILSCALE_IFACE:-tailscale0}"

if [[ -z "$LAN_CIDR" || -z "$LAN_IFACE" ]]; then
    echo "ERROR: defineix LAN_CIDR i LAN_IFACE a .env abans d'aplicar UFW." >&2
    exit 1
fi

if ! ip link show "$LAN_IFACE" >/dev/null 2>&1; then
    echo "ERROR: la interfície $LAN_IFACE no existeix. Mira 'ip -br link' i ajusta LAN_IFACE al .env abans d'aplicar UFW (si no, et pots quedar sense SSH)." >&2
    exit 1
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

# SSH remot per Tailscale: només per la interfície tailscale0, que només
# transporta peers autenticats al tailnet. No obre SSH a Internet.
if command -v tailscale >/dev/null 2>&1 && [[ -n "$TAILSCALE_IFACE" ]]; then
    ufw allow in on "$TAILSCALE_IFACE" to any port 22 proto tcp comment 'SSH Tailscale'
fi

# Web públic: només Caddy
ufw allow 80/tcp comment 'Caddy HTTP/ACME'
ufw allow 443/tcp comment 'Caddy HTTPS'
ufw allow 443/udp comment 'Caddy HTTP/3'

# AdGuard Home: DNS només des de la xarxa local. Els ports publicats amb
# `ports:` de Docker passen per FORWARD/DOCKER-USER (no per INPUT): la defensa
# efectiva és la regla DOCKER-USER d'apply-docker-user.sh; aquestes regles UFW
# són defensa en profunditat per als ports publicats per Docker.
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 53 proto tcp comment 'AdGuard DNS LAN TCP'
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 53 proto udp comment 'AdGuard DNS LAN UDP'

# Panells d'administració només LAN (caddy-local a LAN_IP:8080/8443). Igual que
# amb el 53, la defensa efectiva és la cadena DOCKER-USER d'apply-docker-user.sh.
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 8080 proto tcp comment 'Panells locals LAN'
ufw allow in on "$LAN_IFACE" from "$LAN_CIDR" to any port 8443 proto tcp comment 'Panells locals HTTPS LAN'

ufw --force enable
ufw status verbose

# Regla DOCKER-USER: 53/tcp, 53/udp i panells 8080/8443 només per a LAN_CIDR.
if [[ -f "$SCRIPT_DIR/apply-docker-user.sh" ]]; then
    if command -v iptables >/dev/null 2>&1 && iptables -nL DOCKER-USER >/dev/null 2>&1; then
        bash "$SCRIPT_DIR/apply-docker-user.sh"
    else
        echo "AVÍS: Docker encara no ha creat la cadena DOCKER-USER; executa apply-docker-user.sh després d'instal·lar/arrencar Docker (o habilita homelab-firewall.service)." >&2
    fi
fi
