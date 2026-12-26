#!/usr/bin/env bash
set -Eeuo pipefail

usage() {
    cat <<'EOF'
Ús: deploy-ghcr.sh --tag <tag> [--dry-run]

Desplega les quatre imatges d'apps des de GHCR i espera healthchecks.
EOF
}

TAG=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --tag)
            [[ $# -ge 2 ]] || { usage >&2; exit 2; }
            TAG="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
done

if [[ ! "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$ ]] ||
   [[ "$TAG" == "latest" ]]; then
    echo "Tag immutable no valid" >&2
    exit 2
fi

HOMELAB_DIR="${HOMELAB_DIR:-/opt/homelab}"
HOMELAB_COMPOSE_DIR="${HOMELAB_COMPOSE_DIR:-$HOMELAB_DIR}"
ENV_FILE="${HOMELAB_DIR}/.env"
GHCR_OWNER="andreu-martorell-serra"

export BARCODES_IMAGE="ghcr.io/${GHCR_OWNER}/homelab-barcodes:${TAG}"
export DRAWINGS_IMAGE="ghcr.io/${GHCR_OWNER}/homelab-drawings:${TAG}"
export CAPTIONIT_API_IMAGE="ghcr.io/${GHCR_OWNER}/homelab-captionit-api:${TAG}"
export CAPTIONIT_WEB_IMAGE="ghcr.io/${GHCR_OWNER}/homelab-captionit-web:${TAG}"

compose() {
    docker compose \
        --project-directory "${HOMELAB_COMPOSE_DIR}" \
        --env-file "${ENV_FILE}" \
        -f "${HOMELAB_COMPOSE_DIR}/compose.yaml" \
        "$@"
}

if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'Desplegament sec: %s\n' "$TAG"
    printf '  %s\n' "$BARCODES_IMAGE" "$DRAWINGS_IMAGE" \
        "$CAPTIONIT_API_IMAGE" "$CAPTIONIT_WEB_IMAGE"
    exit 0
fi

if [[ ! -f "$ENV_FILE" ]]; then
    echo "No existeix ${ENV_FILE}" >&2
    exit 1
fi

resolved_images="$(compose config --images)"
for expected_image in \
    "$BARCODES_IMAGE" \
    "$DRAWINGS_IMAGE" \
    "$CAPTIONIT_API_IMAGE" \
    "$CAPTIONIT_WEB_IMAGE"; do
    if ! grep -Fqx -- "$expected_image" <<<"$resolved_images"; then
        echo "La configuració Compose no resol la imatge esperada: ${expected_image}" >&2
        exit 1
    fi
done

compose pull barcodes drawings-app captionit-api captionit-web
compose up -d --no-build barcodes drawings-app captionit-api captionit-web

containers=(
    homelab-barcodes
    homelab-drawings-app
    homelab-captionit-api
    homelab-captionit-web
)

deadline=$((SECONDS + 300))
for container in "${containers[@]}"; do
    status=""
    while (( SECONDS < deadline)); do
        status="$(docker inspect --format '{{.State.Health.Status}}' "$container" 2>/dev/null || true)"
        if [[ "$status" == "healthy" ]]; then
            break
        fi
        if [[ "$status" == "unhealthy" ]]; then
            echo "Healthcheck incorrecte: ${container}" >&2
            exit 1
        fi
        sleep 5
    done

    if [[ "$status" != "healthy" ]]; then
        echo "Timeout de healthcheck: ${container}" >&2
        exit 1
    fi

    deployed_tag="$(
        docker inspect \
            --format '{{ index .Config.Labels "org.opencontainers.image.version" }}' \
            "$container"
    )"
    if [[ "$deployed_tag" != "$TAG" ]]; then
        echo "Tag desplegat no coincideix: ${container}" >&2
        exit 1
    fi
done

compose ps barcodes drawings-app captionit-api captionit-web
