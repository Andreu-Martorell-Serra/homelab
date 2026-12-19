#!/usr/bin/env bash
# Actualitza la IP pública a deSEC i/o DuckDNS (IPv4).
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

PROVIDER="${DDNS_PROVIDER:-both}"
PUBLIC_IP_URL="${PUBLIC_IP_URL:-https://api.ipify.org}"
STATE_DIR="/var/lib/homelab"
STATE_FILE="${STATE_DIR}/last-public-ip"
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

log() {
    logger -t homelab-ddns "$*" 2>/dev/null || true
    echo "$*"
}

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

if [[ "$PROVIDER" == "desec" || "$PROVIDER" == "both" ]]; then
    : "${DESEC_DOMAIN:?Falta DESEC_DOMAIN a $ENV_FILE}"
    : "${DESEC_TOKEN:?Falta DESEC_TOKEN a $ENV_FILE}"
    URL="${DESEC_UPDATE_URL:-https://update.dedyn.io/}"
    RESP="$(curl -fsS --max-time 15 --user "${DESEC_DOMAIN}:${DESEC_TOKEN}" \
        "${URL%/}/?hostname=${DESEC_DOMAIN}&myip=${IP}")"
    if [[ "$RESP" != *good* ]]; then
        log "ERROR deSEC per ${DESEC_DOMAIN}: $RESP"
        exit 1
    fi
    log "deSEC actualitzat: ${DESEC_DOMAIN} -> ${IP} (${RESP})"
fi

if [[ "$PROVIDER" == "duckdns" || "$PROVIDER" == "both" ]]; then
    : "${DUCKDNS_DOMAINS:?Falta DUCKDNS_DOMAINS a $ENV_FILE}"
    : "${DUCKDNS_TOKEN:?Falta DUCKDNS_TOKEN a $ENV_FILE}"
    RESP="$(curl -fsS --max-time 15 \
        "https://www.duckdns.org/update?domains=${DUCKDNS_DOMAINS}&token=${DUCKDNS_TOKEN}&ip=${IP}" | tr -d '\r\n')"
    if [[ "$RESP" != OK* ]]; then
        log "ERROR DuckDNS per ${DUCKDNS_DOMAINS}: $RESP"
        exit 1
    fi
    log "DuckDNS actualitzat: ${DUCKDNS_DOMAINS} -> ${IP} (${RESP})"
fi

echo "$IP" > "$STATE_FILE"
log "IP pública actual: ${IP}"
