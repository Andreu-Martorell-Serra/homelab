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
for c in homelab-caddy homelab-filebrowser homelab-samba; do
    st="$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo missing)"
    if [[ "$st" == "running" ]]; then ok "Contenidor $c running"; else fail "Contenidor $c: $st"; fi
done
for c in homelab-barcodes homelab-drawings-mysql homelab-drawings-app homelab-serrasport homelab-portfolio homelab-nfs homelab-apache-php homelab-tomcat; do
    st="$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo missing)"
    case "$st" in
        running) ok "Contenidor $c running" ;;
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
else
    fail "UFW no actiu o no accessible (sudo)"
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

for d in "${BARCODES_DOMAIN:-}" "${DRAWINGS_DOMAIN:-}" "${SERRASPORT_DOMAIN:-}" "${FILES_DOMAIN:-}"; do
    check_cert "$d"
done
if [[ -f "${HOMELAB_DIR}/proxy/sites/35-portfolio.caddy" ]]; then
    check_cert "${PORTFOLIO_DOMAIN:-}"
fi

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

echo "=== Resum: $PASS OK, $WARN WARN, $FAIL FAIL ==="
[[ "$FAIL" -eq 0 ]]
