#!/usr/bin/env bash
# Inicialitza el repositori restic a la microSD (o comprova que ja existeix).
# Ús: sudo bash /opt/homelab/scripts/init-backup-target.sh
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

ENV_FILE="${BACKUP_ENV_FILE:-/etc/homelab/backup.env}"
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Falta $ENV_FILE (copia scripts/backup.env.example i edita'l)." >&2
    exit 1
fi
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

BACKUP_MOUNT="${BACKUP_MOUNT:-/mnt/backup-sd}"
RESTIC_REPO="${RESTIC_REPO:-${BACKUP_MOUNT}/restic/homelab}"
RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-/etc/homelab/restic-password}"

command -v restic >/dev/null || { echo "Instal·la restic: sudo apt install -y restic"; exit 1; }
mountpoint -q "$BACKUP_MOUNT" || { echo "ERROR: $BACKUP_MOUNT no és un punt de muntatge. Munta la microSD."; exit 1; }
[[ -f "$RESTIC_PASSWORD_FILE" ]] || { echo "ERROR: falta $RESTIC_PASSWORD_FILE (chmod 600)."; exit 1; }

export RESTIC_REPOSITORY="$RESTIC_REPO"
export RESTIC_PASSWORD_FILE
export RESTIC_CACHE_DIR=/var/cache/restic-homelab
install -d -m 700 /var/cache/restic-homelab

if restic snapshots >/dev/null 2>&1; then
    echo "El repositori restic ja existeix: $RESTIC_REPO"
else
    install -d -m 700 "$(dirname "$RESTIC_REPO")"
    restic init
    echo "Repositori restic inicialitzat: $RESTIC_REPO"
fi

restic check
df -h "$BACKUP_MOUNT"
echo "Backup target llest. Recorda guardar una còpia de $RESTIC_PASSWORD_FILE FORA de la Raspberry!"
