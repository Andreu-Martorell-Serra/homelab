#!/usr/bin/env bash
# Crea un bloc de Caddy per a un domini de client/projecte i recarrega Caddy.
# Ús: sudo bash scripts/add-client-domain.sh "client.com,www.client.com" "apache-client:80" [nom]
# Requisits: DNS del domini apuntant a la IP pública/DDNS; contenidor upstream a 'edge'.
set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Ús: $0 \"domini1,domini2\" upstream:port [nom]" >&2
    exit 1
fi

DOMAINS="$1"
UPSTREAM="$2"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"
NAME="${3:-$(echo "$DOMAINS" | cut -d, -f1 | sed 's/[^a-zA-Z0-9.-]/_/g')}"
SITES_DIR="${HOMELAB_DIR}/proxy/sites"
FILE="${SITES_DIR}/60-client-${NAME}.caddy"

if [[ -e "$FILE" ]]; then
    echo "ERROR: ja existeix $FILE" >&2
    exit 1
fi

compose() {
    docker compose --project-directory "$HOMELAB_DIR" -f "$HOMELAB_DIR/compose.yaml" "$@"
}

cat > "$FILE" <<EOF
# Client ${NAME} — generat per add-client-domain.sh ($(date -Iseconds))
# Assegura't que el DNS de ${DOMAINS} apunta a la IP pública/DDNS.
${DOMAINS} {
	import security_headers
	import log_common
	encode zstd gzip
	reverse_proxy ${UPSTREAM}
}
EOF

if ! compose exec -T caddy caddy validate --config /etc/caddy/Caddyfile >/dev/null; then
    echo "ERROR: Caddyfile invàlid; s'esborra $FILE" >&2
    rm -f "$FILE"
    exit 1
fi

compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile
echo "Creat $FILE i Caddy recarregat per: $DOMAINS -> $UPSTREAM"
echo "Comprova el certificat amb: openssl s_client -servername $(echo "$DOMAINS" | cut -d, -f1) -connect $(echo "$DOMAINS" | cut -d, -f1):443 </dev/null 2>/dev/null | openssl x509 -noout -subject -dates"
