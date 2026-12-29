#!/usr/bin/env bash
# Còpia offsite del repositori restic cap al PC Windows via SMB.
# El host remot ha de tenir el recurs compartit definit a backup.env.
# Si el PC està apagat o inaccessible, surt netament sense fer fallar el backup local.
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
MARKER_FILE=/var/lib/homelab/offsite-status.json
OFFSITE_FINAL=0
on_offsite_exit() {
    if declare -F cleanup >/dev/null 2>&1; then
        cleanup || true
    fi
    if [[ "$OFFSITE_FINAL" != "1" ]]; then
        write_homelab_marker "$MARKER_FILE" failed || true
    fi
}
trap on_offsite_exit EXIT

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

OFFSITE_ENABLED="${OFFSITE_ENABLED:-1}"
OFFSITE_HOST="${OFFSITE_HOST:-}"
OFFSITE_SHARE="${OFFSITE_SHARE:-HomelabBackups}"
OFFSITE_MOUNT="${OFFSITE_MOUNT:-/mnt/homelab-pc-backup}"
OFFSITE_SMB_CREDENTIALS="${OFFSITE_SMB_CREDENTIALS:-/etc/homelab/smb-backup.credentials}"
OFFSITE_SUBDIR="${OFFSITE_SUBDIR:-restic/homelab}"
STATE_HOME=/var/lib/homelab
MARKER_FILE="$STATE_HOME/offsite-status.json"

log() { logger -t homelab-offsite "$*" 2>/dev/null || true; echo "$*"; }

if [[ "$OFFSITE_ENABLED" != "1" ]]; then
    log "Còpia offsite desactivada (OFFSITE_ENABLED=$OFFSITE_ENABLED)"
    OFFSITE_FINAL=1
    write_homelab_marker "$MARKER_FILE" disabled || true
    exit 0
fi
if [[ -z "$OFFSITE_HOST" ]]; then
    log "ERROR: defineix OFFSITE_HOST a $ENV_FILE quan OFFSITE_ENABLED=1"
    exit 1
fi

mountpoint -q "$BACKUP_MOUNT" || { log "ERROR: $BACKUP_MOUNT no està muntat; còpia offsite cancel·lada"; exit 1; }
[[ -d "$RESTIC_REPO" ]] || { log "ERROR: no existeix el repo restic $RESTIC_REPO"; exit 1; }
[[ -f "$RESTIC_PASSWORD_FILE" ]] || { log "ERROR: falta $RESTIC_PASSWORD_FILE"; exit 1; }

# Comprovació d'enxarxament: si el PC està apagat (ni ping ni 445/tcp), sortim amb èxit.
PC_PING=0
if ping -c 1 -W 2 "$OFFSITE_HOST" >/dev/null 2>&1; then
    PC_PING=1
fi
PC_445=0
if timeout 3 bash -c "exec 3<>/dev/tcp/${OFFSITE_HOST}/445" >/dev/null 2>&1; then
    PC_445=1
fi
if [[ "$PC_PING" -eq 0 && "$PC_445" -eq 0 ]]; then
    log "PC $OFFSITE_HOST inaccessible (sense ping ni 445/tcp); s'omet la còpia offsite"
    OFFSITE_FINAL=1
    write_homelab_marker "$MARKER_FILE" unreachable || true
    exit 0
fi
if [[ "$PC_445" -eq 0 ]]; then
    log "ERROR: el PC $OFFSITE_HOST respon però el port 445/tcp no és accessible; revisa el tallafocs de Windows"
    exit 1
fi

[[ -f "$OFFSITE_SMB_CREDENTIALS" ]] || { log "ERROR: falta el fitxer de credencials SMB $OFFSITE_SMB_CREDENTIALS (ha de ser 600 de root)"; exit 1; }
PERMS="$(stat -c '%a' "$OFFSITE_SMB_CREDENTIALS")"
if [[ "$PERMS" != "600" && "$PERMS" != "400" ]]; then
    log "ERROR: permisos insegurs a $OFFSITE_SMB_CREDENTIALS ($PERMS); cal chmod 600"
    exit 1
fi

command -v restic >/dev/null || { log "ERROR: restic no instal·lat"; exit 1; }
command -v rsync >/dev/null || { log "ERROR: rsync no instal·lat"; exit 1; }
command -v mount >/dev/null || { log "ERROR: mount no disponible"; exit 1; }

# Mateix lock que backup.sh: evita copiar el repo mentre el backup local hi escriu.
exec 9>/run/lock/homelab-backup.lock
flock -n 9 || { log "Ja hi ha un backup local en curs; s'omet la còpia offsite"; OFFSITE_FINAL=1; write_homelab_marker "$MARKER_FILE" skipped || true; exit 0; }

export RESTIC_REPOSITORY="$RESTIC_REPO"
export RESTIC_PASSWORD_FILE
export RESTIC_CACHE_DIR=/var/cache/restic-homelab

install -d -m 700 "$STATE_HOME"
install -d -m 700 "$OFFSITE_MOUNT"

MOUNTED_BY_US=0
cleanup() {
    if [[ "$MOUNTED_BY_US" == "1" ]] && mountpoint -q "$OFFSITE_MOUNT"; then
        umount "$OFFSITE_MOUNT" || log "AVÍS: no s'ha pogut desmuntar $OFFSITE_MOUNT"
    fi
}
# El trap EXIT únic (on_offsite_exit) ja crida cleanup() abans de marcar error.

if mountpoint -q "$OFFSITE_MOUNT"; then
    log "AVÍS: $OFFSITE_MOUNT ja estava muntat; es reutilitza"
else
    log "Muntant //$OFFSITE_HOST/$OFFSITE_SHARE a $OFFSITE_MOUNT"
    if ! mount -t cifs "//${OFFSITE_HOST}/${OFFSITE_SHARE}" "$OFFSITE_MOUNT" \
        -o "credentials=${OFFSITE_SMB_CREDENTIALS},vers=3.0,seal,uid=0,gid=0,file_mode=0600,dir_mode=0700,noserverino"; then
        log "ERROR: no s'ha pogut muntar el recurs SMB //$OFFSITE_HOST/$OFFSITE_SHARE"
        exit 1
    fi
    MOUNTED_BY_US=1
fi

DEST="${OFFSITE_MOUNT}/${OFFSITE_SUBDIR}"
mkdir -p "$DEST"

write_homelab_marker "$MARKER_FILE" running || true
log "Sincronitzant repo restic ($RESTIC_REPO) cap a $DEST"
# Exclou locks perquè la còpia no quedi bloquejada per un lock antic.
# No intentem canviar propietari/permisos al CIFS (els fixa el muntatge).
if ! rsync -a --no-owner --no-group --no-perms --delete --partial --exclude='locks/**' "$RESTIC_REPO/" "$DEST/"; then
    log "ERROR: rsync ha fallat"
    exit 1
fi

RESTIC_DEST=(restic -r "$DEST" --password-file "$RESTIC_PASSWORD_FILE" --no-cache)
if ! "${RESTIC_DEST[@]}" cat config >/dev/null 2>&1; then
    log "ERROR: el repo restic copiat a $DEST no és vàlid"
    exit 1
fi
SRC_IDS="$(restic snapshots --json --tag homelab 2>/dev/null | grep -o '"short_id":[[:space:]]*"[0-9a-f]\{8\}"' | grep -o '[0-9a-f]\{8\}' | sort || true)"
DST_IDS="$("${RESTIC_DEST[@]}" snapshots --json --tag homelab 2>/dev/null | grep -o '"short_id":[[:space:]]*"[0-9a-f]\{8\}"' | grep -o '[0-9a-f]\{8\}' | sort || true)"
if [[ -z "$SRC_IDS" || "$SRC_IDS" != "$DST_IDS" ]]; then
    log "ERROR: els snapshots copiats no coincideixen amb l'origen"
    exit 1
fi
SNAPSHOT_COUNT="$(printf '%s\n' "$DST_IDS" | wc -l | tr -d '[:space:]')"
if ! "${RESTIC_DEST[@]}" check --no-lock >/dev/null 2>&1; then
    log "ERROR: restic check ha fallat sobre la còpia offsite"
    exit 1
fi
log "Còpia offsite verificada: $SNAPSHOT_COUNT snapshots a //$OFFSITE_HOST/$OFFSITE_SHARE/$OFFSITE_SUBDIR (restic check OK)"
printf '%s %s\n' "$(date -Is)" "$SNAPSHOT_COUNT" > "$STATE_HOME/offsite-last-sync"
OFFSITE_FINAL=1
write_homelab_marker "$MARKER_FILE" success || true
