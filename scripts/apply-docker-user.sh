#!/usr/bin/env bash
# Regles DOCKER-USER per limitar els ports publicats amb `ports:` de Docker.
# Actualment: AdGuard publica 53/tcp i 53/udp a LAN_IP i caddy-local
# publica 8080/tcp i 8443/tcp (panells nomes LAN) a LAN_IP; Docker pot saltar-se UFW
# (FORWARD). Aquesta cadena nomes permet 53, 8080 i 8443 des de LAN_CIDR per
# LAN_IFACE i descarta la resta de transit entrant cap a aquests ports.
# També s'executa a l'arrencada amb systemd/homelab-firewall.service.
# Ús: sudo bash /opt/homelab/scripts/apply-docker-user.sh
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

if [[ -z "$LAN_CIDR" || -z "$LAN_IFACE" ]]; then
    echo "ERROR: defineix LAN_CIDR i LAN_IFACE a .env abans d'aplicar les regles." >&2
    exit 1
fi

command -v iptables >/dev/null 2>&1 || { echo "ERROR: iptables no instal·lat" >&2; exit 1; }
if ! iptables -nL DOCKER-USER >/dev/null 2>&1; then
    echo "ERROR: la cadena DOCKER-USER no existeix. Instal·la/arrenca Docker i torna-ho a executar." >&2
    exit 1
fi
if ! ip link show "$LAN_IFACE" >/dev/null 2>&1; then
    echo "ERROR: la interfície $LAN_IFACE no existeix. Mira 'ip -br link' i ajusta LAN_IFACE al .env abans d'aplicar les regles." >&2
    exit 1
fi

echo "Aplicant DOCKER-USER: DNS 53/tcp,udp i panells 8080,8443/tcp només des de $LAN_CIDR per $LAN_IFACE"

CHAIN="HOMELAB-DOCKER-USER"
iptables -N "$CHAIN" 2>/dev/null || true
iptables -F "$CHAIN"

iptables -A "$CHAIN" -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
iptables -A "$CHAIN" -i "$LAN_IFACE" -s "$LAN_CIDR" -p udp --dport 53 -j RETURN
iptables -A "$CHAIN" -i "$LAN_IFACE" -s "$LAN_CIDR" -p tcp --dport 53 -j RETURN
iptables -A "$CHAIN" -i "$LAN_IFACE" -p udp --dport 53 -j DROP
iptables -A "$CHAIN" -i "$LAN_IFACE" -p tcp --dport 53 -j DROP
iptables -A "$CHAIN" -i "$LAN_IFACE" -s "$LAN_CIDR" -p tcp --dport 8080 -j RETURN
iptables -A "$CHAIN" -i "$LAN_IFACE" -p tcp --dport 8080 -j DROP
iptables -A "$CHAIN" -i "$LAN_IFACE" -s "$LAN_CIDR" -p tcp --dport 8443 -j RETURN
iptables -A "$CHAIN" -i "$LAN_IFACE" -p tcp --dport 8443 -j DROP
iptables -A "$CHAIN" -j RETURN

if ! iptables -C DOCKER-USER -j "$CHAIN" 2>/dev/null; then
    # A dalt de tot: el trànsit cap a 53 es filtra abans de les regles de Docker.
    iptables -I DOCKER-USER 1 -j "$CHAIN"
fi

echo "Regles DOCKER-USER aplicades:"
iptables -S DOCKER-USER
iptables -S "$CHAIN"
