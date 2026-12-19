#!/usr/bin/env bash
# Crea/actualitza la contrasenya SMB de l'usuari 'nas' (interactiu).
# Ús: sudo bash /opt/homelab/scripts/set-samba-user.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"

if ! docker inspect -f '{{.State.Running}}' homelab-samba 2>/dev/null | grep -qx true; then
    echo "ERROR: el contenidor homelab-samba no està corrent." >&2
    echo "Aixeca'l amb: cd $HOMELAB_DIR && docker compose up -d --build samba" >&2
    exit 1
fi

echo "Introdueix la contrasenya SMB per a l'usuari 'nas' (es demanarà dues vegades):"
docker compose --project-directory "$HOMELAB_DIR" -f "$HOMELAB_DIR/compose.yaml" \
    exec samba smbpasswd -a nas

echo "Usuari SMB 'nas' configurat. Prova: smbclient -L //IP -U nas"
