#!/usr/bin/env bash
# Actualitza la IP pública IPv4 a DuckDNS.
# Llegeix el domini i el token de /etc/homelab/ddns.env (mai del repo).
# Executat per homelab-ddns.timer o manualment. Ús: ddns-update.sh [--force]
set -euo pipefail

ENV_FILE="${DDNS_ENV_FILE:-/etc/homelab/ddns.env}"
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Falta $ENV_FILE" >&2
    exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

PUBLIC_IP_URL="${PUBLIC_IP_URL:-https://api.ipify.org}"
STATE_DIR="${DDNS_STATE_DIR:-/var/lib/homelab}"
STATE_FILE="${STATE_DIR}/last-public-ip"
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

log() {
    logger -t homelab-ddns "$*" 2>/dev/null || true
    echo "$*"
}

: "${DUCKDNS_DOMAINS:?Falta DUCKDNS_DOMAINS a $ENV_FILE}"
: "${DUCKDNS_TOKEN:?Falta DUCKDNS_TOKEN a $ENV_FILE}"
if [[ "$DUCKDNS_DOMAINS" == CHANGE_ME* || "$DUCKDNS_TOKEN" == CHANGE_ME* ]]; then
    log "ERROR: DUCKDNS_DOMAINS/DUCKDNS_TOKEN són placeholders a $ENV_FILE"
    exit 1
fi
# Els noms de DuckDNS (sense .duckdns.org) i el token són segurs dins d'una
# configuració de curl; evitem caràcters que trencarien el fitxer de config.
if [[ ! "$DUCKDNS_DOMAINS" =~ ^[A-Za-z0-9,-]+$ ]]; then
    log "ERROR: DUCKDNS_DOMAINS conté caràcters no permesos"
    exit 1
fi
if [[ ! "$DUCKDNS_TOKEN" =~ ^[A-Za-z0-9-]+$ ]]; then
    log "ERROR: DUCKDNS_TOKEN conté caràcters no permesos"
    exit 1
fi

mkdir -p "$STATE_DIR"

IP="$(curl -4 -fsS --max-time 10 "$PUBLIC_IP_URL" | tr -d '\r\n')"
if [[ ! "$IP" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
    log "ERROR: IP pública invàlida rebuda: '$IP'"
    exit 1
fi

OLD="$(cat "$STATE_FILE" 2>/dev/null || true)"
if [[ "$OLD" == "$IP" && "$FORCE" -eq 0 ]]; then
    exit 0
fi

# El token es passa a curl per stdin (--config -), no com a argument visible
# a la llista de processos ni als logs.
if ! RESP="$(curl -fsS --max-time 15 --config - <<EOF | tr -d '\r\n'
url = "https://www.duckdns.org/update"
get
data-urlencode = "domains=${DUCKDNS_DOMAINS}"
data-urlencode = "token=${DUCKDNS_TOKEN}"
data-urlencode = "ip=${IP}"
EOF
)"; then
    log "ERROR DuckDNS per ${DUCKDNS_DOMAINS}: no s'ha pogut contactar el servei"
    exit 1
fi

if [[ "$RESP" != OK* ]]; then
    log "ERROR DuckDNS per ${DUCKDNS_DOMAINS}: resposta inesperada '$RESP'"
    exit 1
fi

echo "$IP" > "$STATE_FILE"
log "DuckDNS actualitzat: ${DUCKDNS_DOMAINS}.duckdns.org -> ${IP} (${RESP})"
