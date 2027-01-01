#!/usr/bin/env bash
# Restaura l'últim snapshot restic sobre el sistema (recuperació completa).
# ATENCIÓ: sobreescriu fitxers de configuració i estat. Ús:
#   sudo bash /opt/homelab/scripts/restore.sh [/ruta/al/repo/restic]
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

ENV_FILE="${BACKUP_ENV_FILE:-/etc/homelab/backup.env}"
HOMELAB_DIR="${HOMELAB_DIR:-/opt/homelab}"
STATE_DIR="${STATE_DIR:-/srv/homelab}"
NAS_DATA_DIR="${NAS_DATA_DIR:-/srv/nas}"

if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$ENV_FILE"
    set +a
fi

RESTIC_REPO="${1:-${RESTIC_REPO:-/mnt/backup-sd/restic/homelab}}"
RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-/etc/homelab/restic-password}"
PC_ENV_FILE="${PC_ENV_FILE:-/etc/homelab/pc.env}"

command -v restic >/dev/null || { echo "Instal·la restic: sudo apt install -y restic"; exit 1; }
[[ -f "$RESTIC_PASSWORD_FILE" ]] || { echo "ERROR: falta $RESTIC_PASSWORD_FILE"; exit 1; }

export RESTIC_REPOSITORY="$RESTIC_REPO"
export RESTIC_PASSWORD_FILE
export RESTIC_CACHE_DIR=/var/cache/restic-homelab
install -d -m 700 /var/cache/restic-homelab

echo "Repositori: $RESTIC_REPO"
restic snapshots --latest 3

read -r -p "Escriu exactament RESTORE per restaurar l'últim snapshot sobre /: " CONFIRM
if [[ "$CONFIRM" != "RESTORE" ]]; then
    echo "Cancel·lat."
    exit 1
fi

INCLUDES=(
    --include "$HOMELAB_DIR"
    --include "$STATE_DIR"
    --include "/etc/homelab"
    --include "/etc/ssh/sshd_config.d"
    --include "/etc/ufw"
    --include "/etc/fail2ban"
    --include "/etc/systemd/system"
    --include "/var/backups/homelab/dumps"
)

# El NAS només s'inclou si el snapshot conté alguna ruta crítica seva
if restic ls latest 2>/dev/null | grep -q "^${NAS_DATA_DIR}/"; then
    INCLUDES+=(--include "$NAS_DATA_DIR")
fi

restic restore latest --target / "${INCLUDES[@]}"
echo "Restauració de fitxers completada."

# Restaura propietats dels directoris del NAS i estat de les aplicacions
if [[ -f "$HOMELAB_DIR/.env" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$HOMELAB_DIR/.env"
    set +a
    PUID="${PUID:-1000}"
    PGID="${PGID:-1000}"
    chown -R "$PUID:$PGID" "$STATE_DIR/filebrowser" 2>/dev/null || true
    chmod 700 "$STATE_DIR/filebrowser" "$STATE_DIR/filebrowser/db" "$STATE_DIR/filebrowser/config" 2>/dev/null || true
    # Uptime Kuma (SQLite) i Homepage (YAML) pertanyen a PUID:PGID
    if [[ -d "$STATE_DIR/uptime-kuma" ]]; then
        chown -R "$PUID:$PGID" "$STATE_DIR/uptime-kuma" 2>/dev/null || true
        chmod 700 "$STATE_DIR/uptime-kuma" 2>/dev/null || true
    fi
    if [[ -d "$STATE_DIR/homepage" ]]; then
        chown -R "$PUID:$PGID" "$STATE_DIR/homepage" 2>/dev/null || true
        chmod 700 "$STATE_DIR/homepage" "$STATE_DIR/homepage/config" 2>/dev/null || true
    fi
    # AdGuard i CaptionIt PostgreSQL són root (700); els contenidors ajusten el necessari
    if [[ -d "$STATE_DIR/adguard" ]]; then
        chown -R root:root "$STATE_DIR/adguard" 2>/dev/null || true
        chmod 700 "$STATE_DIR/adguard" "$STATE_DIR/adguard/conf" "$STATE_DIR/adguard/work" 2>/dev/null || true
    fi
    if [[ -d "$STATE_DIR/captionit" ]]; then
        chown -R root:root "$STATE_DIR/captionit" 2>/dev/null || true
        chmod 700 "$STATE_DIR/captionit" "$STATE_DIR/captionit/postgres" 2>/dev/null || true
    fi
    install -d -m 750 -o "$PUID" -g "$PGID" \
        "$STATE_DIR/showdown" "$STATE_DIR/showdown/config" "$STATE_DIR/showdown/logs"
    chown -R "$PUID:$PGID" "$STATE_DIR/showdown/config" "$STATE_DIR/showdown/logs"
    chmod 750 "$STATE_DIR/showdown" "$STATE_DIR/showdown/config" "$STATE_DIR/showdown/logs"
    if [[ -f "$STATE_DIR/showdown/config/usergroups.csv" ]]; then
        chmod 640 "$STATE_DIR/showdown/config/usergroups.csv"
    fi
    install -d -m 700 "$STATE_DIR/showdown/postgres"
    if [[ -f "$PC_ENV_FILE" ]]; then
        chown root:root "$PC_ENV_FILE"
        chmod 600 "$PC_ENV_FILE"
    fi
    chown "$PUID:$PGID" "$NAS_DATA_DIR" "$NAS_DATA_DIR/general" "$NAS_DATA_DIR/clients" 2>/dev/null || true
    if [[ -f "$HOMELAB_DIR/.env" ]] && getent group docker >/dev/null 2>&1; then
        chown root:docker "$HOMELAB_DIR/.env" 2>/dev/null || true
        chmod 640 "$HOMELAB_DIR/.env" 2>/dev/null || true
    fi
fi

cat <<'EOF'

Passos següents (recuperació completa):
  1) Copia els timers/serveis (inclou homelab-firewall.service):
       sudo cp /opt/homelab/systemd/homelab-*.service /opt/homelab/systemd/homelab-*.timer /etc/systemd/system/
       sudo systemctl daemon-reload
  2) Si la BD MySQL és nova, aixeca només el contenidor i importa el dump:
       cd /opt/homelab && docker compose up -d drawings-mysql
       cat /var/backups/homelab/dumps/<timestamp>/mysql-homelab-drawings-mysql.sql | \
         docker compose exec -T drawings-mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
  3) Si el PostgreSQL de CaptionIt és nou (volum buit), aixeca només la BD,
     atura l'API/web i importa el dump (pg_dumpall --clean --if-exists):
       cd /opt/homelab && docker compose up -d captionit-db
       docker compose ps captionit-db            # espera 'healthy'
       docker compose stop captionit-api captionit-web || true
       cat /var/backups/homelab/dumps/<timestamp>/postgres-homelab-captionit-db.sql | \
         docker compose exec -T captionit-db psql -U postgres -d postgres
     És normal veure avisos benignes de DROP/CREATE del rol 'postgres'
     (el propi usuari connectat no es pot esborrar): la resta es restaura.
     Comprova que hi ha dades:
       docker compose exec -T captionit-db psql -U postgres -d captionit -c '\dt'
  4) Aixeca la resta (inclòs CaptionIt; els scripts initdb NO es tornen a
     executar perquè el volum ja no és buit):
       cd /opt/homelab && docker compose up -d --build
  5) Torna a activar timers i firewall DOCKER-USER:
       sudo systemctl enable --now homelab-backup.timer homelab-ddns.timer homelab-firewall.service
       sudo bash /opt/homelab/scripts/apply-ufw.sh
  6) Comprova:
       sudo bash /opt/homelab/scripts/healthcheck.sh
EOF
