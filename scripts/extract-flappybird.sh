#!/usr/bin/env bash
# Extreu l'export web de FlappyBird (Games/FlappyBird-Web.zip) a
# ${APPS_DIR}/FlappyBird/web i renombra 'Flappy Bird.html' a index.html.
# La resta de fitxers amb espais (JS/WASM/PCK/imatges) es mantenen tal qual.
# Ús: bash /opt/homelab/scripts/extract-flappybird.sh [ruta/al/zip]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_HOMELAB_DIR="$(dirname "$SCRIPT_DIR")"
ENV_FILE="${ENV_FILE:-${HOMELAB_DIR:-$DEFAULT_HOMELAB_DIR}/.env}"

if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$ENV_FILE"
    set +a
fi

APPS_DIR="${APPS_DIR:-/opt/apps}"
ZIP="${1:-${APPS_DIR}/FlappyBird/Games/FlappyBird-Web.zip}"
DEST="${APPS_DIR}/FlappyBird/web"

if [[ ! -f "$ZIP" ]]; then
    echo "ERROR: no trobo el ZIP: $ZIP" >&2
    exit 1
fi

if [[ ! -d "$(dirname "$DEST")" ]]; then
    echo "ERROR: no existeix el repo del projecte a $(dirname "$DEST"). Clona FlappyBird a ${APPS_DIR}/FlappyBird." >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

extract_zip() {
    if command -v unzip >/dev/null 2>&1; then
        unzip -q "$ZIP" -d "$TMP_DIR"
    elif command -v python3 >/dev/null 2>&1; then
        python3 -m zipfile -e "$ZIP" "$TMP_DIR"
    else
        echo "ERROR: cal 'unzip' o 'python3' (sudo apt install -y unzip)." >&2
        exit 1
    fi
}

echo "Extraient $ZIP ..."
extract_zip

if [[ ! -d "$TMP_DIR/web" || ! -f "$TMP_DIR/web/Flappy Bird.html" ]]; then
    echo "ERROR: el ZIP no conté web/Flappy Bird.html (estructura inesperada)." >&2
    exit 1
fi

mv "$TMP_DIR/web/Flappy Bird.html" "$TMP_DIR/web/index.html"

# Substitució completa del directori web (mai deixa una barreja a mitges)
rm -rf "$DEST"
mkdir -p "$DEST"
cp -a "$TMP_DIR/web/." "$DEST/"

if [[ ${EUID} -eq 0 && -n "${PUID:-}" && -n "${PGID:-}" ]]; then
    chown -R "$PUID:$PGID" "$DEST"
fi

if [[ ! -f "$DEST/index.html" || ! -f "$DEST/Flappy Bird.wasm" ]]; then
    echo "ERROR: falten fitxers esperats a $DEST després d'extreure." >&2
    exit 1
fi

echo "FlappyBird web preparat a $DEST:"
ls -lh "$DEST/index.html" "$DEST/Flappy Bird.wasm" "$DEST/Flappy Bird.pck"
echo "Recorda: afegeix el perfil 'sites' a COMPOSE_PROFILES i aixeca el servei flappybird."
