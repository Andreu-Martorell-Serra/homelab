#!/usr/bin/env bash
# Comprovació de salut del homelab. Ús: sudo bash /opt/homelab/scripts/healthcheck.sh
set -uo pipefail

PASS=0; WARN=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  [OK]   $*"; }
warn() { WARN=$((WARN+1)); echo "  [WARN] $*"; }
fail() { FAIL=$((FAIL+1)); echo "  [FAIL] $*"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"
ENV_FILE="${ENV_FILE:-${HOMELAB_DIR}/.env}"

if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$ENV_FILE"
    set +a
fi

if [[ -f /etc/homelab/backup.env ]]; then
    set -a
    # shellcheck disable=SC1090
    source /etc/homelab/backup.env
    set +a
fi

STATE_DIR="${STATE_DIR:-/srv/homelab}"
NAS_DATA_DIR="${NAS_DATA_DIR:-/srv/nas}"
BACKUP_MOUNT="${BACKUP_MOUNT:-/mnt/backup-sd}"
LAN_IP="${LAN_IP:-}"

compose() {
    docker compose --project-directory "$HOMELAB_DIR" -f "$HOMELAB_DIR/compose.yaml" "$@"
}

echo "=== Salut del homelab ==="

# Docker / Compose
if docker info >/dev/null 2>&1; then
    ok "Docker daemon accessible"
else
    fail "Docker daemon no accessible (executa-ho amb sudo o amb l'usuari al grup docker)"
fi

if compose config --quiet >/dev/null 2>&1; then
    ok "docker compose config vàlid"
else
    fail "docker compose config invàlid"
fi

# Contenidors
for c in homelab-caddy homelab-caddy-local homelab-filebrowser; do
    if ! st="$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)"; then
        st=missing
    fi
    if [[ "$st" == "running" ]]; then ok "Contenidor $c running"; else fail "Contenidor $c: $st"; fi
done
for c in homelab-barcodes homelab-drawings-mysql homelab-drawings-app \
         homelab-captionit-db homelab-captionit-api homelab-captionit-web \
         homelab-adguard homelab-uptime-kuma homelab-homepage homelab-docker-socket-proxy \
         homelab-apache-php homelab-tomcat homelab-jellyfin homelab-showdown \
         homelab-showdown-db; do
    if ! st="$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null)"; then
        st=missing
    fi
    case "$st" in
        running)
            health="$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$c" 2>/dev/null || true)"
            if [[ "$health" == "unhealthy" ]]; then
                fail "Contenidor $c running però unhealthy"
            else
                ok "Contenidor $c running${health:+ ($health)}"
            fi
            ;;
        missing) warn "Contenidor $c no desplegat (perfil inactiu?)" ;;
        *) fail "Contenidor $c: $st" ;;
    esac
done

# Discs
for p in / /var/lib/docker "$STATE_DIR" "$NAS_DATA_DIR" "$BACKUP_MOUNT"; do
    if [[ -e "$p" ]]; then
        use="$(df -P "$p" | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
        avail="$(df -Ph "$p" | awk 'NR==2 {print $4}')"
        if [[ -n "$use" && "$use" -lt 80 ]]; then
            ok "Espai $p: ${use}% usat (lliure $avail)"
        elif [[ -n "$use" && "$use" -lt 90 ]]; then
            warn "Espai $p: ${use}% usat (lliure $avail)"
        else
            fail "Espai $p: ${use}% usat (lliure $avail)"
        fi
    else
        warn "Ruta inexistent: $p"
    fi
done

if mountpoint -q "$BACKUP_MOUNT"; then
    ok "MicroSD muntada a $BACKUP_MOUNT"
else
    fail "MicroSD NO muntada a $BACKUP_MOUNT"
fi

# UFW
if ufw status 2>/dev/null | grep -q "Status: active"; then
    ok "UFW actiu"
    if ufw status 2>/dev/null | grep -qE '53/(tcp|udp).*ALLOW'; then
        ok "UFW permet 53/tcp i 53/udp (només LAN)"
    else
        warn "No s'han trobat regles UFW de 53 LAN (executa scripts/apply-ufw.sh)"
    fi
    if ufw status 2>/dev/null | grep -qE '8080/tcp.*ALLOW'; then
        ok "UFW permet 8080/tcp (només LAN)"
    else
        warn "No s'ha trobat regla UFW de 8080 LAN (executa scripts/apply-ufw.sh)"
    fi
    if ufw status 2>/dev/null | grep -qE '8443/tcp.*ALLOW'; then
        ok "UFW permet 8443/tcp (només LAN)"
    else
        warn "No s'ha trobat regla UFW de 8443 LAN (executa scripts/apply-ufw.sh)"
    fi
else
    fail "UFW no actiu o no accessible (sudo)"
fi

# DOCKER-USER (AdGuard 53 i caddy-local 8080/8443 només LAN)
if command -v iptables >/dev/null 2>&1; then
    if iptables -C DOCKER-USER -j HOMELAB-DOCKER-USER 2>/dev/null; then
        ok "Regles DOCKER-USER actives (53, 8080 i 8443 només LAN)"
    else
        warn "Regles DOCKER-USER no actives (executa scripts/apply-docker-user.sh)"
    fi
fi

# Fail2ban
if fail2ban-client status >/dev/null 2>&1; then
    ok "Fail2ban actiu"
    for j in sshd caddy-auth; do
        if fail2ban-client status "$j" >/dev/null 2>&1; then
            ok "Jail $j activa"
        else
            warn "Jail $j no trobada"
        fi
    done
else
    fail "Fail2ban no accessible (sudo)"
fi

# AdGuard DNS (dins del contenidor, si està desplegat)
if [[ "$(docker inspect -f '{{.State.Running}}' homelab-adguard 2>/dev/null || echo false)" == "true" ]]; then
    if docker exec homelab-adguard nslookup "${DOMAIN:-example.com}" 127.0.0.1 >/dev/null 2>&1; then
        ok "AdGuard resol DNS a 127.0.0.1:53"
    else
        fail "AdGuard no resol DNS (revisa la configuració inicial/upstreams)"
    fi
    if [[ -n "$LAN_IP" ]] && (ss -lntu 2>/dev/null | grep -q "${LAN_IP}:53 " || ss -lntu 2>/dev/null | grep -q ":53 "); then
        ok "Port 53 escoltant (${LAN_IP:-totes}:53)"
    else
        warn "No s'ha pogut comprovar l'escolta del port 53 a ${LAN_IP:-?}"
    fi
fi

# Uptime Kuma / Homepage (comprovació HTTP interna)
if [[ "$(docker inspect -f '{{.State.Running}}' homelab-uptime-kuma 2>/dev/null || echo false)" == "true" ]]; then
    if docker exec homelab-uptime-kuma curl -fsS -o /dev/null http://127.0.0.1:3001/ 2>/dev/null; then
        ok "Uptime Kuma respon a 127.0.0.1:3001"
    else
        fail "Uptime Kuma no respon"
    fi
fi
if [[ "$(docker inspect -f '{{.State.Running}}' homelab-homepage 2>/dev/null || echo false)" == "true" ]]; then
    if docker exec homelab-homepage wget -q -O /dev/null http://127.0.0.1:3000/ 2>/dev/null; then
        ok "Homepage respon a 127.0.0.1:3000"
    else
        fail "Homepage no respon"
    fi
    if [[ "$(docker inspect -f '{{.State.Running}}' homelab-showdown 2>/dev/null || echo false)" == "true" ]]; then
        if docker exec homelab-showdown node -e "fetch('http://127.0.0.1:8000/').then(r=>process.exit(r.status < 500 ? 0 : 1)).catch(()=>process.exit(1))" >/dev/null 2>&1; then
            ok "Pokémon Showdown respon a 127.0.0.1:8000"
        else
            fail "Pokémon Showdown no respon"
        fi
    fi
fi

# Caddy config i TLS
if [[ "$(docker inspect -f '{{.State.Running}}' homelab-caddy 2>/dev/null || echo false)" == "true" ]]; then
    if compose exec -T caddy caddy validate --config /etc/caddy/Caddyfile >/dev/null 2>&1; then
        ok "Caddyfile vàlid"
    else
        fail "Caddyfile invàlid"
    fi
else
    warn "Caddy no corrent; s'omet validació i TLS"
fi
if [[ "$(docker inspect -f '{{.State.Running}}' homelab-caddy-local 2>/dev/null || echo false)" == "true" ]]; then
    if compose exec -T caddy-local caddy validate --config /etc/caddy/Caddyfile.local >/dev/null 2>&1; then
        ok "Caddyfile.local vàlid"
    else
        fail "Caddyfile.local invàlid"
    fi
    local_ca="${STATE_DIR}/caddy-local/data/caddy/pki/authorities/local/root.crt"
    local_code=""
    if [[ -n "$LAN_IP" && -f "$local_ca" ]]; then
        local_code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 \
            --cacert "$local_ca" --resolve "home.homelab:8443:${LAN_IP}" \
            https://home.homelab:8443/ 2>/dev/null || true)"
    fi
    if [[ "$local_code" == "401" ]]; then
        ok "caddy-local HTTPS i Basic Auth vàlids a ${LAN_IP}:8443"
    else
        fail "caddy-local HTTPS/CA/Basic Auth no vàlids a ${LAN_IP:-?}:8443 (HTTP ${local_code:-?})"
    fi
else
    warn "caddy-local no corrent; s'omet validació"
fi

check_cert() {
    local d="$1"
    [[ -z "$d" ]] && return 0
    local end end_epoch now days
    # Connecta a localhost amb SNI del domini (evita dependre de DNS/hairpin NAT)
    end="$(echo | timeout 10 openssl s_client -servername "$d" -connect "127.0.0.1:443" 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2- || true)"
    if [[ -z "$end" ]]; then
        fail "Certificat TLS de $d: no s'ha pogut consultar"
        return 0
    fi
    end_epoch="$(LC_ALL=C date -d "$end" +%s 2>/dev/null || echo 0)"
    now="$(date +%s)"
    days=$(( (end_epoch - now) / 86400 ))
    if [[ "$days" -ge 14 ]]; then
        ok "Certificat TLS $d vàlid ($days dies)"
    else
        fail "Certificat TLS $d caduca en $days dies"
    fi
}

# Un únic certificat per al domini públic (DOMAIN) si el lloc 00-homelab.caddy
# és actiu. Els dominis de clients (.caddy) es poden comprovar amb check_cert.
check_cert_if_site() {
    local site="$1"
    local d="$2"
    [[ -f "${HOMELAB_DIR}/proxy/sites/${site}" ]] || return 0
    check_cert "$d"
}

check_cert_if_site "00-homelab.caddy" "${DOMAIN:-}"
check_cert_if_site "20-showdown.caddy" "${SHOWDOWN_DOMAIN:-}"

# Backup restic
if mountpoint -q "$BACKUP_MOUNT" && command -v restic >/dev/null 2>&1 && [[ -f "${RESTIC_PASSWORD_FILE:-/etc/homelab/restic-password}" ]]; then
    export RESTIC_REPOSITORY="${RESTIC_REPO:-${BACKUP_MOUNT}/restic/homelab}"
    export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-/etc/homelab/restic-password}"
    export RESTIC_CACHE_DIR=/var/cache/restic-homelab
    if restic snapshots --latest 1 >/dev/null 2>&1; then
        ok "Repositori restic accessible"
    else
        fail "Repositori restic no accessible o contrasenya incorrecta"
    fi
else
    warn "No s'ha pogut comprovar restic (muntatge/contrasenya/restic absent)"
fi

if systemctl is-enabled homelab-backup.timer >/dev/null 2>&1; then
    ok "Timer homelab-backup actiu"
else
    warn "Timer homelab-backup no habilitat"
fi
if systemctl is-enabled homelab-ddns.timer >/dev/null 2>&1; then
    ok "Timer homelab-ddns actiu"
else
    warn "Timer homelab-ddns no habilitat"
fi
if systemctl is-enabled homelab-firewall.service >/dev/null 2>&1; then
    ok "Servei homelab-firewall actiu"
else
    warn "Servei homelab-firewall no habilitat"
fi

echo "=== Resum: $PASS OK, $WARN WARN, $FAIL FAIL ==="
[[ "$FAIL" -eq 0 ]]
