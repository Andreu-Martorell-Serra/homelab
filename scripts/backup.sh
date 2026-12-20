#!/usr/bin/env bash
# Backup automatitzat del homelab cap a la microSD amb restic.
# Executat per systemd (homelab-backup.service) o manualment amb sudo.
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

ENV_FILE="${BACKUP_ENV_FILE:-/etc/homelab/backup.env}"
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Falta $ENV_FILE" >&2
    exit 1
fi
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

BACKUP_MOUNT="${BACKUP_MOUNT:-/mnt/backup-sd}"
RESTIC_REPO="${RESTIC_REPO:-${BACKUP_MOUNT}/restic/homelab}"
RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-/etc/homelab/restic-password}"
HOMELAB_DIR="${HOMELAB_DIR:-/opt/homelab}"
STATE_DIR="${STATE_DIR:-/srv/homelab}"
NAS_DATA_DIR="${NAS_DATA_DIR:-/srv/nas}"
DUMPS_ROOT="/var/backups/homelab/dumps"
FILEBROWSER_CONTAINER="${FILEBROWSER_CONTAINER:-homelab-filebrowser}"
STOP_FILEBROWSER_FOR_BACKUP="${STOP_FILEBROWSER_FOR_BACKUP:-1}"
UPTIME_KUMA_CONTAINER="${UPTIME_KUMA_CONTAINER:-homelab-uptime-kuma}"
STOP_UPTIME_KUMA_FOR_BACKUP="${STOP_UPTIME_KUMA_FOR_BACKUP:-1}"
RETENTION_DAILY="${RETENTION_DAILY:-7}"
RETENTION_WEEKLY="${RETENTION_WEEKLY:-4}"
RETENTION_MONTHLY="${RETENTION_MONTHLY:-3}"

log() { logger -t homelab-backup "$*" 2>/dev/null || true; echo "$*"; }

command -v restic >/dev/null || { log "ERROR: restic no instal·lat"; exit 1; }
mountpoint -q "$BACKUP_MOUNT" || { log "ERROR: $BACKUP_MOUNT no està muntat; backup cancel·lat"; exit 1; }
[[ -f "$RESTIC_PASSWORD_FILE" ]] || { log "ERROR: falta $RESTIC_PASSWORD_FILE"; exit 1; }

export RESTIC_REPOSITORY="$RESTIC_REPO"
export RESTIC_PASSWORD_FILE
export RESTIC_CACHE_DIR=/var/cache/restic-homelab
install -d -m 700 /var/cache/restic-homelab

# Evita execucions simultànies
exec 9>/run/lock/homelab-backup.lock
flock -n 9 || { log "Ja hi ha un backup en curs; surto."; exit 0; }

restic cat config >/dev/null 2>&1 || { log "ERROR: repo restic no inicialitzat a $RESTIC_REPO (executa init-backup-target.sh)"; exit 1; }

STAMP="$(date +%Y%m%d-%H%M%S)"
DUMPS="${DUMPS_ROOT}/${STAMP}"
install -d -m 700 "$DUMPS_ROOT" "$DUMPS"
chmod 700 "$DUMPS_ROOT" "$DUMPS"

RESTART_FILEBROWSER=0
RESTART_UPTIME_KUMA=0
cleanup() {
    if [[ "$RESTART_FILEBROWSER" == "1" ]]; then
        docker start "$FILEBROWSER_CONTAINER" >/dev/null 2>&1 || log "AVÍS: no s'ha pogut rearrencar $FILEBROWSER_CONTAINER"
        RESTART_FILEBROWSER=0
    fi
    if [[ "$RESTART_UPTIME_KUMA" == "1" ]]; then
        docker start "$UPTIME_KUMA_CONTAINER" >/dev/null 2>&1 || log "AVÍS: no s'ha pogut rearrencar $UPTIME_KUMA_CONTAINER"
        RESTART_UPTIME_KUMA=0
    fi
}
trap cleanup EXIT

container_running() {
    docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null | grep -qx true
}

log "Inici backup $STAMP"

# --- 1) Dumps de bases de dades ---
for c in ${MYSQL_CONTAINERS:-}; do
    if container_running "$c"; then
        if docker exec "$c" sh -c 'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers --events --all-databases' > "${DUMPS}/mysql-${c}.sql"; then
            chmod 600 "${DUMPS}/mysql-${c}.sql"
            log "Dump MySQL OK: $c"
        else
            log "ERROR: dump MySQL fallit: $c"
            exit 1
        fi
    else
        log "AVÍS: contenidor MySQL '$c' no està corrent; s'omet el dump"
    fi
done

for c in ${POSTGRES_CONTAINERS:-}; do
    if container_running "$c"; then
        # --clean --if-exists permet restaurar sobre un volum nou amb el mateix
        # esquema/rols (vegeu docs/backup-restore.md i scripts/restore.sh).
        if docker exec "$c" sh -c 'exec pg_dumpall --clean --if-exists -U "${POSTGRES_USER:-postgres}"' > "${DUMPS}/postgres-${c}.sql"; then
            chmod 600 "${DUMPS}/postgres-${c}.sql"
            log "Dump PostgreSQL OK: $c"
        else
            log "ERROR: dump PostgreSQL fallit: $c"
            exit 1
        fi
    else
        log "AVÍS: contenidor PostgreSQL '$c' no està corrent; s'omet el dump"
    fi
done

# --- 2) Atura FileBrowser i Uptime Kuma breument per copiar les BD de forma consistent ---
if [[ "$STOP_FILEBROWSER_FOR_BACKUP" == "1" ]] && container_running "$FILEBROWSER_CONTAINER"; then
    if docker stop -t 15 "$FILEBROWSER_CONTAINER" >/dev/null; then
        RESTART_FILEBROWSER=1
        log "FileBrowser aturat temporalment per al backup"
    fi
fi

if [[ "$STOP_UPTIME_KUMA_FOR_BACKUP" == "1" ]] && container_running "$UPTIME_KUMA_CONTAINER"; then
    if docker stop -t 20 "$UPTIME_KUMA_CONTAINER" >/dev/null; then
        RESTART_UPTIME_KUMA=1
        log "Uptime Kuma aturat temporalment per al backup (SQLite consistent)"
    fi
fi

# --- 3) Rutes a copiar ---
shopt -s nullglob
PATHS=(
    "$HOMELAB_DIR"
    "$STATE_DIR"
    "/etc/homelab"
    "/etc/ssh/sshd_config.d"
    "/etc/ufw"
    "/etc/fail2ban"
    "/etc/fstab"
    "$DUMPS_ROOT"
)
for f in /etc/systemd/system/homelab-*.service /etc/systemd/system/homelab-*.timer; do
    PATHS+=("$f")
done
for p in ${CRITICAL_NAS_PATHS:-}; do
    if [[ -e "$p" ]]; then
        PATHS+=("$p")
    else
        log "AVÍS: ruta crítica del NAS inexistent (s'omet): $p"
    fi
done

# --- 4) Backup restic ---
EXCLUDES="${HOMELAB_DIR}/backups/restic-excludes.txt"
EXCLUDE_ARGS=()
if [[ -f "$EXCLUDES" ]]; then
    EXCLUDE_ARGS+=(--exclude-file "$EXCLUDES")
fi
# Estat cru de MySQL/PostgreSQL: la còpia consistent és el dump SQL
EXCLUDE_ARGS+=(--exclude "${STATE_DIR}/drawings/mysql")
EXCLUDE_ARGS+=(--exclude "${STATE_DIR}/captionit/postgres")
# La contrasenya del repo no es copia dins del mateix repo (ha de viure fora)
EXCLUDE_ARGS+=(--exclude "$RESTIC_PASSWORD_FILE")

restic backup --tag homelab "${EXCLUDE_ARGS[@]}" "${PATHS[@]}"
log "Backup restic completat"

# Rearrenca els contenidors tan aviat com acabi la còpia
if [[ "$RESTART_FILEBROWSER" == "1" ]]; then
    docker start "$FILEBROWSER_CONTAINER" >/dev/null 2>&1 || log "AVÍS: no s'ha pogut rearrencar $FILEBROWSER_CONTAINER"
    RESTART_FILEBROWSER=0
fi
if [[ "$RESTART_UPTIME_KUMA" == "1" ]]; then
    docker start "$UPTIME_KUMA_CONTAINER" >/dev/null 2>&1 || log "AVÍS: no s'ha pogut rearrencar $UPTIME_KUMA_CONTAINER"
    RESTART_UPTIME_KUMA=0
fi

# --- 5) Retenció setmanal (forget + prune) ---
STATE_HOME=/var/lib/homelab
PRUNE_STATE="${STATE_HOME}/last-prune-week"
WEEK="$(date +%G-W%V)"
if [[ "$(cat "$PRUNE_STATE" 2>/dev/null || true)" != "$WEEK" ]]; then
    restic forget \
        --keep-daily "$RETENTION_DAILY" \
        --keep-weekly "$RETENTION_WEEKLY" \
        --keep-monthly "$RETENTION_MONTHLY" \
        --prune
    echo "$WEEK" > "$PRUNE_STATE"
    log "Retenció aplicada ($WEEK)"
fi

# --- 6) Comprovació mensual d'integritat ---
CHECK_STATE="${STATE_HOME}/last-check-month"
MONTH="$(date +%Y-%m)"
if [[ "$(cat "$CHECK_STATE" 2>/dev/null || true)" != "$MONTH" ]]; then
    restic check
    echo "$MONTH" > "$CHECK_STATE"
    log "restic check OK ($MONTH)"
fi

# --- 7) Neteja de dumps locals antics (>14 dies) ---
find "$DUMPS_ROOT" -mindepth 1 -maxdepth 1 -type d -mtime +14 -exec rm -rf {} + 2>/dev/null || true

log "Backup finalitzat correctament: $STAMP"
restic snapshots --latest 1 || true
