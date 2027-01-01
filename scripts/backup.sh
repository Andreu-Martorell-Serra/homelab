#!/usr/bin/env bash
# Backup automatitzat del homelab cap a la microSD amb restic.
# Executat per systemd (homelab-backup.service) o manualment amb sudo.
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

MARKER_HELPER=/opt/homelab/scripts/homelab-backup-marker.sh
if [[ -r "$MARKER_HELPER" ]]; then
    # shellcheck source=/opt/homelab/scripts/homelab-backup-marker.sh
    source "$MARKER_HELPER"
else
    write_homelab_marker() { :; }
fi
MARKER_FILE=/var/lib/homelab/backup-status.json
BACKUP_FINAL=0
on_backup_exit() {
    if declare -F cleanup >/dev/null 2>&1; then
        cleanup || true
    fi
    if [[ "$BACKUP_FINAL" != "1" ]]; then
        write_homelab_marker "$MARKER_FILE" failed || true
    fi
}
trap on_backup_exit EXIT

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
MYSQL_DATABASE="${MYSQL_DATABASE:-drawingsdb}"
FILEBROWSER_CONTAINER="${FILEBROWSER_CONTAINER:-homelab-filebrowser}"
STOP_FILEBROWSER_FOR_BACKUP="${STOP_FILEBROWSER_FOR_BACKUP:-1}"
UPTIME_KUMA_CONTAINER="${UPTIME_KUMA_CONTAINER:-homelab-uptime-kuma}"
STOP_UPTIME_KUMA_FOR_BACKUP="${STOP_UPTIME_KUMA_FOR_BACKUP:-1}"
RETENTION_DAILY="${RETENTION_DAILY:-7}"
RETENTION_WEEKLY="${RETENTION_WEEKLY:-4}"
RETENTION_MONTHLY="${RETENTION_MONTHLY:-3}"

# Rotació automàtica per espai a la microSD (vegeu docs/backup-restore.md)
SPACE_PRUNE_ENABLED="${SPACE_PRUNE_ENABLED:-1}"
SPACE_PRUNE_USED_PCT="${SPACE_PRUNE_USED_PCT:-85}"
SPACE_PRUNE_MIN_FREE_MB="${SPACE_PRUNE_MIN_FREE_MB:-10240}"
SPACE_PRUNE_STRICT_DAILY="${SPACE_PRUNE_STRICT_DAILY:-3}"
SPACE_PRUNE_STRICT_WEEKLY="${SPACE_PRUNE_STRICT_WEEKLY:-2}"
SPACE_PRUNE_STRICT_MONTHLY="${SPACE_PRUNE_STRICT_MONTHLY:-1}"
SPACE_PRUNE_MIN_KEEP="${SPACE_PRUNE_MIN_KEEP:-1}"
SPACE_PRUNE_DRY_RUN="${SPACE_PRUNE_DRY_RUN:-0}"
STATE_HOME=/var/lib/homelab
MARKER_FILE="$STATE_HOME/backup-status.json"
PRUNE_DONE_THIS_RUN=0

log() { logger -t homelab-backup "$*" 2>/dev/null || true; echo "$*"; }

for _var in SPACE_PRUNE_USED_PCT SPACE_PRUNE_MIN_FREE_MB SPACE_PRUNE_STRICT_DAILY SPACE_PRUNE_STRICT_WEEKLY SPACE_PRUNE_STRICT_MONTHLY SPACE_PRUNE_MIN_KEEP; do
    [[ "${!_var}" =~ ^[0-9]+$ ]] || { log "ERROR: $_var ha de ser un enter no negatiu (valor: ${!_var})"; exit 1; }
done
(( SPACE_PRUNE_USED_PCT >= 1 && SPACE_PRUNE_USED_PCT <= 100 )) || { log "ERROR: SPACE_PRUNE_USED_PCT ha d'estar entre 1 i 100"; exit 1; }
(( SPACE_PRUNE_MIN_KEEP >= 1 )) || { log "ERROR: SPACE_PRUNE_MIN_KEEP ha de ser >= 1 per protegir l'últim snapshot"; exit 1; }

command -v restic >/dev/null || { log "ERROR: restic no instal·lat"; exit 1; }
mountpoint -q "$BACKUP_MOUNT" || { log "ERROR: $BACKUP_MOUNT no està muntat; backup cancel·lat"; exit 1; }
[[ -f "$RESTIC_PASSWORD_FILE" ]] || { log "ERROR: falta $RESTIC_PASSWORD_FILE"; exit 1; }

export RESTIC_REPOSITORY="$RESTIC_REPO"
export RESTIC_PASSWORD_FILE
export RESTIC_CACHE_DIR=/var/cache/restic-homelab
install -d -m 700 /var/cache/restic-homelab
install -d -m 700 "$STATE_HOME"

# Evita execucions simultànies (a més del lock propi de restic sobre el repo)
exec 9>/run/lock/homelab-backup.lock
flock -n 9 || { log "Ja hi ha un backup en curs; surto."; BACKUP_FINAL=1; exit 0; }

restic cat config >/dev/null 2>&1 || { log "ERROR: repo restic no inicialitzat a $RESTIC_REPO (executa init-backup-target.sh)"; exit 1; }

write_homelab_marker "$MARKER_FILE" running || true

# --- Rotació per espai: funcions auxiliars ---
space_stats() {
    local line
    line="$(df -Pm "$BACKUP_MOUNT" | awk 'NR==2 {gsub("%","",$5); print $3, $4, $5}')" || return 1
    read -r SPACE_USED_MB SPACE_AVAIL_MB SPACE_USED_PCT <<< "$line"
    [[ "$SPACE_USED_MB" =~ ^[0-9]+$ && "$SPACE_AVAIL_MB" =~ ^[0-9]+$ && "$SPACE_USED_PCT" =~ ^[0-9]+$ ]]
}

space_is_low() {
    (( SPACE_USED_PCT >= SPACE_PRUNE_USED_PCT )) || (( SPACE_AVAIL_MB < SPACE_PRUNE_MIN_FREE_MB ))
}

snapshot_count() {
    local json
    json="$(restic snapshots --json --tag homelab 2>/dev/null)" || return 1
    printf '%s' "$json" | { grep -o '"short_id":' || true; } | wc -l | tr -d '[:space:]'
}

latest_snapshot_ok() {
    local out
    out="$(restic snapshots --latest 1 --tag homelab --json 2>/dev/null)" || return 1
    [[ "$out" == *'"short_id":'* ]]
}

verify_repo_after_prune() {
    local remaining
    remaining="$(snapshot_count)" || return 1
    (( remaining >= 1 )) || return 1
    latest_snapshot_ok
}

perform_forget_prune() {
    local desc="$1"
    shift
    log "Rotació per espai: $desc"
    if [[ "$SPACE_PRUNE_DRY_RUN" == "1" ]]; then
        log "Ordre (dry-run): restic forget --tag homelab --group-by host $* --dry-run"
        restic forget --tag homelab --group-by host "$@" --dry-run
        log "DRY-RUN: no s'ha esborrat cap snapshot ni s'ha executat prune"
        return 0
    fi
    log "Ordre: restic forget --tag homelab --group-by host $* --prune"
    if ! restic forget --tag homelab --group-by host "$@" --prune; then
        log "ERROR: restic forget/prune ha fallat"
        return 1
    fi
    if ! verify_repo_after_prune; then
        log "ERROR CRÍTIC: la verificació posterior al prune ha fallat (no es garanteix cap snapshot vàlid); aturo"
        return 1
    fi
    log "Rotació per espai: verificació OK (queda almenys un snapshot llegible)"
}

check_space_after_level() {
    local level="$1"
    if ! space_stats; then
        log "AVÍS: no s'ha pogut consultar l'espai després del $level; s'atura la rotació"
        return 0
    fi
    if ! space_is_low; then
        log "Espai recuperat després del $level: ${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures"
        return 0
    fi
    log "AVÍS: després del $level l'espai continua baix: ${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures"
    return 1
}

space_rotate_before_backup() {
    if [[ "$SPACE_PRUNE_ENABLED" != "1" ]]; then
        log "Rotació per espai desactivada (SPACE_PRUNE_ENABLED=$SPACE_PRUNE_ENABLED)"
        return 0
    fi
    if ! space_stats; then
        log "AVÍS: no s'ha pogut consultar l'espai de $BACKUP_MOUNT (df ha fallat)"
        return 0
    fi
    log "Espai a $BACKUP_MOUNT: ${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures (llindars: ${SPACE_PRUNE_USED_PCT}% / ${SPACE_PRUNE_MIN_FREE_MB} MiB)"
    if ! space_is_low; then
        return 0
    fi

    log "AVÍS: espai baix a $BACKUP_MOUNT (${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures); s'inicia rotació progressiva abans del backup"
    local count
    count="$(snapshot_count)" || { log "ERROR: no s'han pogut llistar els snapshots"; return 1; }
    log "Snapshots existents amb tag homelab: $count"
    if (( count == 0 )); then
        log "AVÍS: no hi ha cap snapshot a eliminar; no s'aplica rotació per espai"
        return 0
    fi
    if ! latest_snapshot_ok; then
        log "ERROR: no s'ha pogut verificar cap snapshot recent; no s'aplica rotació per protegir les dades"
        return 1
    fi

    if [[ "$SPACE_PRUNE_DRY_RUN" == "1" ]]; then
        log "AVÍS: SPACE_PRUNE_DRY_RUN=1; es mostra només el nivell 1 (retenció normal) sense esborrar res"
        perform_forget_prune "nivell 1/3 (retenció normal: diària $RETENTION_DAILY, setmanal $RETENTION_WEEKLY, mensual $RETENTION_MONTHLY)" \
            --keep-daily "$RETENTION_DAILY" --keep-weekly "$RETENTION_WEEKLY" --keep-monthly "$RETENTION_MONTHLY" --keep-last 1
        log "DRY-RUN: en mode real, si l'espai continués baix s'aplicarien el nivell 2 (estricte) i el nivell 3 (mínim, keep-last $SPACE_PRUNE_MIN_KEEP)"
        return 0
    fi

    # Nivell 1: retenció normal (sempre conserva com a mínim l'últim snapshot)
    perform_forget_prune "nivell 1/3 (retenció normal: diària $RETENTION_DAILY, setmanal $RETENTION_WEEKLY, mensual $RETENTION_MONTHLY)" \
        --keep-daily "$RETENTION_DAILY" --keep-weekly "$RETENTION_WEEKLY" --keep-monthly "$RETENTION_MONTHLY" --keep-last 1
    PRUNE_DONE_THIS_RUN=1
    if check_space_after_level "nivell 1"; then return 0; fi

    # Nivell 2: retenció estricta
    perform_forget_prune "nivell 2/3 (retenció estricta: diària $SPACE_PRUNE_STRICT_DAILY, setmanal $SPACE_PRUNE_STRICT_WEEKLY, mensual $SPACE_PRUNE_STRICT_MONTHLY)" \
        --keep-daily "$SPACE_PRUNE_STRICT_DAILY" --keep-weekly "$SPACE_PRUNE_STRICT_WEEKLY" --keep-monthly "$SPACE_PRUNE_STRICT_MONTHLY" --keep-last 1
    if check_space_after_level "nivell 2"; then return 0; fi

    # Nivell 3: retenció mínima (keep-last >= 1; mai elimina l'últim snapshot)
    perform_forget_prune "nivell 3/3 (retenció mínima: keep-last $SPACE_PRUNE_MIN_KEEP)" \
        --keep-last "$SPACE_PRUNE_MIN_KEEP"
    if check_space_after_level "nivell 3"; then return 0; fi

    log "AVÍS: després de la rotació progressiva l'espai continua baix (${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures). Cal alliberar espai manualment, reduir CRITICAL_NAS_PATHS o usar una SD més gran."
    return 0
}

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
# El trap EXIT únic (on_backup_exit) ja crida cleanup() abans de marcar error.

container_running() {
    docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null | grep -qx true
}

log "Inici backup $STAMP"

# --- 0) Espai a la microSD i rotació progressiva abans de la còpia nova ---
space_rotate_before_backup

# --- 1) Dumps de bases de dades ---
for c in ${MYSQL_CONTAINERS:-}; do
    if container_running "$c"; then
        if docker exec -e MYSQL_DATABASE="$MYSQL_DATABASE" "$c" sh -c '
            set -eu
            umask 077
            client_config="$(mktemp)"
            trap "rm -f \"$client_config\"" EXIT
            escaped_password="$(printf "%s" "$MYSQL_ROOT_PASSWORD" | sed "s/\\\\/\\\\\\\\/g; s/\"/\\\\\"/g")"
            printf "[client]\nuser=root\npassword=\"%s\"\n" "$escaped_password" > "$client_config"
            mysqldump --defaults-extra-file="$client_config" --single-transaction --routines --triggers --events --complete-insert --extended-insert --databases "$MYSQL_DATABASE"
        ' > "${DUMPS}/mysql-${c}.sql"; then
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
EXCLUDE_ARGS+=(--exclude "${STATE_DIR}/showdown/postgres")
# Cau i transcodificacions de Jellyfin: dades temporals reconstruïbles.
EXCLUDE_ARGS+=(--exclude "${STATE_DIR}/jellyfin/cache")
# La contrasenya del repo no es copia dins del mateix repo (ha de viure fora)
EXCLUDE_ARGS+=(--exclude "$RESTIC_PASSWORD_FILE")

restic backup --tag homelab "${EXCLUDE_ARGS[@]}" "${PATHS[@]}"
log "Backup restic completat"

# Avís si després del backup l'espai continua per sota del llindar
if [[ "$SPACE_PRUNE_ENABLED" == "1" ]] && space_stats && space_is_low; then
    log "AVÍS: després del backup l'espai a $BACKUP_MOUNT continua baix (${SPACE_USED_PCT}% usat, ${SPACE_AVAIL_MB} MiB lliures); la propera execució tornarà a aplicar rotació per espai"
fi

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
PRUNE_STATE="${STATE_HOME}/last-prune-week"
WEEK="$(date +%G-W%V)"
if [[ "$PRUNE_DONE_THIS_RUN" == "1" ]]; then
    echo "$WEEK" > "$PRUNE_STATE"
    log "Retenció per espai ja aplicada aquesta setmana ($WEEK); no es repeteix la retenció setmanal"
elif [[ "$(cat "$PRUNE_STATE" 2>/dev/null || true)" != "$WEEK" ]]; then
    if [[ "$SPACE_PRUNE_DRY_RUN" == "1" ]]; then
        restic forget --tag homelab --group-by host \
            --keep-daily "$RETENTION_DAILY" \
            --keep-weekly "$RETENTION_WEEKLY" \
            --keep-monthly "$RETENTION_MONTHLY" \
            --keep-last 1 \
            --dry-run
        log "DRY-RUN: retenció setmanal no aplicada ($WEEK)"
    else
        restic forget --tag homelab --group-by host \
            --keep-daily "$RETENTION_DAILY" \
            --keep-weekly "$RETENTION_WEEKLY" \
            --keep-monthly "$RETENTION_MONTHLY" \
            --keep-last 1 \
            --prune
        if ! verify_repo_after_prune; then
            log "ERROR CRÍTIC: la verificació posterior a la retenció setmanal ha fallat; aturo"
            exit 1
        fi
        echo "$WEEK" > "$PRUNE_STATE"
        log "Retenció aplicada ($WEEK)"
    fi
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
BACKUP_FINAL=1
write_homelab_marker "$MARKER_FILE" success || true
