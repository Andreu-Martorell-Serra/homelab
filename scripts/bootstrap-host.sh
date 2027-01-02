#!/usr/bin/env bash
# Crea directoris d'estat, espai de dades i configuració inicial dels serveis.
# Ús: sudo bash /opt/homelab/scripts/bootstrap-host.sh
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_HOMELAB_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="${ENV_FILE:-${HOMELAB_DIR:-$DEFAULT_HOMELAB_DIR}/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
    echo "No trobo $ENV_FILE. Copia .env.example a .env i edita'l primer." >&2
    exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

HOMELAB_DIR="${HOMELAB_DIR:-$DEFAULT_HOMELAB_DIR}"
STATE_DIR="${STATE_DIR:-/srv/homelab}"
NAS_DATA_DIR="${NAS_DATA_DIR:-/srv/nas}"
CADDY_LOG_DIR="${CADDY_LOG_DIR:-/var/log/caddy}"
PC_ENV_FILE="${PC_ENV_FILE:-/etc/homelab/pc.env}"
PC_COMMAND_PATH="/usr/local/libexec/homelab-pc-command"
PC_COMPLETION_PATH="/etc/profile.d/homelab-pc-completion.sh"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

if [[ "$HOMELAB_DIR" -ef "$DEFAULT_HOMELAB_DIR" ]]; then
    :
else
    echo "AVÍS: HOMELAB_DIR=$HOMELAB_DIR però aquest script és a $DEFAULT_HOMELAB_DIR" >&2
fi

echo "Bootstrap: HOMELAB_DIR=$HOMELAB_DIR STATE_DIR=$STATE_DIR NAS_DATA_DIR=$NAS_DATA_DIR PUID=$PUID PGID=$PGID"

# Cal que l'UID/GID existeixin a l'host per poder fer chown
if ! getent group "$PGID" >/dev/null 2>&1; then
    echo "ERROR: no existeix cap grup amb GID $PGID a l'host. Ajusta PGID al .env." >&2
    exit 1
fi
if ! getent passwd "$PUID" >/dev/null 2>&1; then
    echo "ERROR: no existeix cap usuari amb UID $PUID a l'host. Ajusta PUID al .env." >&2
    exit 1
fi

# Directoris d'estat (NVMe)
install -d -m 755 "$STATE_DIR"
install -d -m 755 "$STATE_DIR/caddy"
install -d -m 750 "$STATE_DIR/caddy/data" "$STATE_DIR/caddy/config"
install -d -m 755 "$STATE_DIR/caddy-local"
install -d -m 750 "$STATE_DIR/caddy-local/data" "$STATE_DIR/caddy-local/config"
install -d -m 700 -o "$PUID" -g "$PGID" \
    "$STATE_DIR/filebrowser" \
    "$STATE_DIR/filebrowser/db" \
    "$STATE_DIR/filebrowser/config"
install -d -m 755 "$STATE_DIR/drawings" "$STATE_DIR/drawings/mysql"
# Jellyfin (perfil music): el contenidor corre com a PUID:PGID i ha de poder
# escriure a config i cache. La biblioteca de música és un muntatge extern
# en només lectura i no es crea aquí.
install -d -m 750 -o "$PUID" -g "$PGID" \
    "$STATE_DIR/jellyfin" \
    "$STATE_DIR/jellyfin/config" \
    "$STATE_DIR/jellyfin/cache"
install -d -m 750 -o "$PUID" -g "$PGID" \
    "$STATE_DIR/showdown" \
    "$STATE_DIR/showdown/config" \
    "$STATE_DIR/showdown/logs"
if [[ ! -f "$STATE_DIR/showdown/config/usergroups.csv" ]]; then
    install -m 640 -o "$PUID" -g "$PGID" /dev/null "$STATE_DIR/showdown/config/usergroups.csv"
fi
chown "$PUID:$PGID" "$STATE_DIR/showdown/config/usergroups.csv"
chmod 640 "$STATE_DIR/showdown/config/usergroups.csv"
install -d -m 700 "$STATE_DIR/showdown/postgres"
install -d -m 755 "$CADDY_LOG_DIR"
install -d -m 750 /var/log/homelab
touch /var/log/homelab/pc-run.log
chmod 600 /var/log/homelab/pc-run.log
install -d -m 750 /var/backups/homelab /var/backups/homelab/dumps
install -d -m 755 /var/lib/homelab
install -d -m 700 /etc/homelab

if [[ ! -f "$PC_ENV_FILE" ]]; then
    install -m 600 "$HOMELAB_DIR/scripts/pc.env.example" "$PC_ENV_FILE"
fi

install -d -m 755 /usr/local/libexec /usr/local/bin /etc/profile.d
install -m 755 "$HOMELAB_DIR/scripts/pc-command" "$PC_COMMAND_PATH"
for command_name in pc-on pc-off pc-reboot pc-status pc-ssh pc-connect pc-setup pc-help; do
    command_path="/usr/local/bin/$command_name"
    if [[ -e "$command_path" && ! -L "$command_path" ]]; then
        echo "ERROR: ja existeix una ordre no gestionada a $command_path" >&2
        exit 1
    fi
    if [[ -L "$command_path" && "$(readlink "$command_path")" != "$PC_COMMAND_PATH" ]]; then
        echo "ERROR: ja existeix un enllaç no gestionat a $command_path" >&2
        exit 1
    fi
    ln -sfn "$PC_COMMAND_PATH" "$command_path"
done
install -m 644 "$HOMELAB_DIR/scripts/pc-completion" "$PC_COMPLETION_PATH"

# AdGuard Home: el contenidor corre com a root; conf i work 700 (AdGuard
# comprova permisos i vol 0700 al directori de treball).
install -d -m 700 "$STATE_DIR/adguard" "$STATE_DIR/adguard/conf" "$STATE_DIR/adguard/work"

# Uptime Kuma: SQLite a /app/data; el contenidor corre amb PUID:PGID.
install -d -m 700 -o "$PUID" -g "$PGID" "$STATE_DIR/uptime-kuma"

# Homepage: config YAML propietat de PUID:PGID; còpia inicial de les plantilles.
install -d -m 700 -o "$PUID" -g "$PGID" "$STATE_DIR/homepage" "$STATE_DIR/homepage/config"
for f in settings.yaml services.yaml bookmarks.yaml widgets.yaml docker.yaml; do
    src="$HOMELAB_DIR/homepage/config/$f"
    dst="$STATE_DIR/homepage/config/$f"
    if [[ ! -f "$dst" ]]; then
        if [[ -f "$src" ]]; then
            install -o "$PUID" -g "$PGID" -m 640 "$src" "$dst"
        else
            echo "AVÍS: falta la plantilla $src; no s'ha copiat $f" >&2
        fi
    fi
done
chown -R "$PUID:$PGID" "$STATE_DIR/homepage"

# CaptionIt: dades crues de PostgreSQL (mai a edge; el dump SQL és el backup).
# El directori és propietat de root; l'entrypoint de postgres l'ajusta a 999.
install -d -m 700 "$STATE_DIR/captionit" "$STATE_DIR/captionit/postgres"

# Configuració inicial de FileBrowser (si no existeix)
if [[ ! -f "$STATE_DIR/filebrowser/config/settings.json" ]]; then
    install -o "$PUID" -g "$PGID" -m 640 \
        "$HOMELAB_DIR/nas/filebrowser/settings.json" \
        "$STATE_DIR/filebrowser/config/settings.json"
fi
chown -R "$PUID:$PGID" "$STATE_DIR/filebrowser"

# Dades de FileBrowser (PUID:PGID; setgid per heretar el grup)
install -d -m 2770 -o "$PUID" -g "$PGID" "$NAS_DATA_DIR"
install -d -m 2770 -o "$PUID" -g "$PGID" "$NAS_DATA_DIR/general" "$NAS_DATA_DIR/clients"
chown "$PUID:$PGID" "$NAS_DATA_DIR" "$NAS_DATA_DIR/general" "$NAS_DATA_DIR/clients"
chmod 2770 "$NAS_DATA_DIR/general" "$NAS_DATA_DIR/clients"

# Backups: el directori dels dumps és només root
chmod 700 /var/backups/homelab /var/backups/homelab/dumps

# Permisos d'execució dels scripts (systemd ExecStart requereix +x)
if [[ -d "$HOMELAB_DIR/scripts" ]]; then
    chmod 0755 "$HOMELAB_DIR"/scripts/*.sh 2>/dev/null || true
    chmod 0755 "$HOMELAB_DIR/scripts/pc-wake" "$HOMELAB_DIR/scripts/pc-run" "$HOMELAB_DIR/scripts/pc-command"
fi
echo "Bootstrap completat."
