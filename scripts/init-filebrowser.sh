#!/usr/bin/env bash
# Crea/actualitza la BD de FileBrowser, defineix la contrasenya forta de
# l'admin, desactiva el signup i el Command Runner.
# Ús: sudo bash /opt/homelab/scripts/init-filebrowser.sh
#
# Nota: la BD de FileBrowser és BoltDB i només admet un procés obert alhora.
# Per això aturem el contenidor mentre fem servir el CLI en un contenidor
# one-off (docker compose run) i el tornem a arrencar en acabar.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"
ENV_FILE="${ENV_FILE:-${HOMELAB_DIR}/.env}"

if [[ ! -f "$ENV_FILE" ]]; then
    echo "Falta $ENV_FILE" >&2
    exit 1
fi
set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

USER_NAME="${FILEBROWSER_ADMIN_USER:-admin}"
PASSWORD="${FILEBROWSER_ADMIN_PASSWORD:-}"

if [[ -z "$PASSWORD" || "$PASSWORD" == CHANGE_ME* ]]; then
    echo "ERROR: posa una contrasenya forta a FILEBROWSER_ADMIN_PASSWORD dins .env" >&2
    echo "Genera'n una amb: openssl rand -base64 24 | tr -d '/+='" >&2
    exit 1
fi

compose() {
    docker compose --project-directory "$HOMELAB_DIR" -f "$HOMELAB_DIR/compose.yaml" "$@"
}

# El binari de la imatge és /filebrowser (no és al PATH).
fb() {
    compose run --rm --no-deps --entrypoint /filebrowser filebrowser \
        -c /config/settings.json "$@"
}

WAS_RUNNING=0
if docker inspect -f '{{.State.Running}}' homelab-filebrowser 2>/dev/null | grep -qx true; then
    WAS_RUNNING=1
    echo "Aturant FileBrowser temporalment per inicialitzar la BD..."
    compose stop filebrowser >/dev/null
fi

restart_fb() {
    if [[ "$WAS_RUNNING" == "1" ]]; then
        compose start filebrowser >/dev/null || echo "AVÍS: arrenca manualment FileBrowser (docker compose start filebrowser)." >&2
    fi
}
trap restart_fb EXIT

# 1) Inicialitza la BD si encara no existeix / no és llegible.
if ! fb users ls >/dev/null 2>&1; then
    fb config init --signup=false --disable-exec=true >/dev/null
fi

# 2) Crea l'admin o actualitza'n la contrasenya i permisos.
if ! fb users add "$USER_NAME" "$PASSWORD" --perm.admin >/dev/null 2>&1; then
    fb users update "$USER_NAME" --password "$PASSWORD" --perm.admin >/dev/null
fi

# 3) Assegura signup desactivat i Command Runner inhabilitat.
fb config set --signup=false --disable-exec=true >/dev/null

echo "FileBrowser: usuari '$USER_NAME' configurat amb contrasenya forta."
echo "Signup desactivat i Command Runner inhabilitat."
echo "Recorda guardar la contrasenya al gestor de contrasenyes."
