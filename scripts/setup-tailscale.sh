#!/usr/bin/env bash
# Instal·la Tailscale en un host Debian/Ubuntu, activa tailscaled i permet
# només SSH per la interfície tailscale0. L'autenticació del node es fa
# manualment després amb `sudo tailscale up --hostname=<nom-tailnet>`.
# Ús: sudo bash scripts/setup-tailscale.sh
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

if ! command -v tailscale >/dev/null 2>&1; then
    if [[ ! -r /etc/os-release ]]; then
        echo "ERROR: no s'ha pogut detectar la distribució." >&2
        exit 1
    fi
    # shellcheck disable=SC1091
    . /etc/os-release
    case "${ID:-}" in
        debian|ubuntu)
            CODENAME="${VERSION_CODENAME:-}"
            if [[ -z "$CODENAME" ]]; then
                echo "ERROR: VERSION_CODENAME buit a /etc/os-release." >&2
                exit 1
            fi
            export DEBIAN_FRONTEND=noninteractive
            apt-get update
            apt-get install -y ca-certificates curl gnupg
            install -d -m 755 /usr/share/keyrings
            curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${CODENAME}.noarmor.gpg" \
                -o /usr/share/keyrings/tailscale-archive-keyring.gpg
            curl -fsSL "https://pkgs.tailscale.com/stable/${ID}/${CODENAME}.tailscale-keyring.list" \
                -o /etc/apt/sources.list.d/tailscale.list
            chmod 644 /usr/share/keyrings/tailscale-archive-keyring.gpg \
                /etc/apt/sources.list.d/tailscale.list
            apt-get update
            apt-get install -y tailscale
            ;;
        *)
            echo "ERROR: distribució no suportada ($ID). Instal·la Tailscale manualment." >&2
            exit 1
            ;;
    esac
fi

systemctl enable --now tailscaled

if command -v ufw >/dev/null 2>&1; then
    ufw allow in on tailscale0 to any port 22 proto tcp comment 'SSH Tailscale'
fi

echo "Tailscale instal·lat i tailscaled actiu."
echo "Següent pas: sudo tailscale up --hostname=$(hostname -s)"
