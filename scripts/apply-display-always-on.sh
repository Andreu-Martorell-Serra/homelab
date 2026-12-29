#!/usr/bin/env bash
# Aplica la configuració de la pantalla local de la Raspberry Pi: evita el
# blanking automàtic (consoleblank=0 persistent, tty1 sense blanking/powerdown,
# logind sense acció d'inactivitat, suspensió bloquejada i X11 sense estalvi)
# i instal·la el control DPMS per encendre/apagar la pantalla segons el perfil
# dia/nit de Pironman.
# Ús: sudo bash scripts/apply-display-always-on.sh
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"
RUNTIME_SCRIPT_SRC="$HOMELAB_DIR/scripts/display-always-on.sh"
DPMS_SCRIPT_SRC="$HOMELAB_DIR/scripts/display-power.py"
UNIT_SRC="$HOMELAB_DIR/systemd/homelab-display-always-on.service"
LOGIND_DROPIN="/etc/systemd/logind.conf.d/99-homelab-no-idle.conf"
CMDLINE="/boot/firmware/cmdline.txt"
[[ -f "$CMDLINE" ]] || CMDLINE="/boot/cmdline.txt"

for src in "$RUNTIME_SCRIPT_SRC" "$DPMS_SCRIPT_SRC" "$UNIT_SRC"; do
    if [[ ! -f "$src" ]]; then
        echo "ERROR: falta $src" >&2
        exit 1
    fi
done

if [[ ! -f "$CMDLINE" ]]; then
    echo "ERROR: no s'ha trobat cmdline.txt a /boot/firmware ni /boot" >&2
    exit 1
fi

# 1) Scripts d'execució (control de consola i DPMS) i servei de pantalla
install -m 755 "$RUNTIME_SCRIPT_SRC" /usr/local/bin/homelab-display-always-on
install -m 755 "$DPMS_SCRIPT_SRC" /usr/local/bin/homelab-display-power
install -m 644 "$UNIT_SRC" /etc/systemd/system/homelab-display-always-on.service

# 2) Impedeix que el kernel faci blanking de la consola en arrencar
if ! grep -Eq '(^|[[:space:]])consoleblank=0([[:space:]]|$)' "$CMDLINE"; then
    backup="${CMDLINE}.bak.$(date +%Y%m%d%H%M%S)"
    cp -a "$CMDLINE" "$backup"
    tmp="$(mktemp)"
    tr -d '\r\n' < "$CMDLINE" \
        | sed -E 's/(^|[[:space:]])consoleblank=[^[:space:]]+//g; s/[[:space:]]+/ /g; s/^ //; s/ $//' \
        > "$tmp"
    if [[ -s "$tmp" ]]; then
        printf ' ' >> "$tmp"
    fi
    printf 'consoleblank=0\n' >> "$tmp"
    if [[ "$(wc -l < "$tmp")" -ne 1 ]] || ! grep -q 'root=' "$tmp"; then
        rm -f "$tmp"
        echo "ERROR: cmdline.txt resultant no és vàlid; no s'ha modificat" >&2
        exit 1
    fi
    cat "$tmp" > "$CMDLINE"
    rm -f "$tmp"
    echo "cmdline.txt actualitzat amb consoleblank=0 (còpia: $backup)"
else
    echo "cmdline.txt ja conté consoleblank=0"
fi

# 3) logind: cap acció per inactivitat
install -d -m 755 /etc/systemd/logind.conf.d
cat > "$LOGIND_DROPIN" <<'EOF'
# homelab: impedeix suspendre/estalviar energia per inactivitat
[Login]
IdleAction=ignore
IdleActionSec=0
EOF
chmod 644 "$LOGIND_DROPIN"

# 4) Bloqueja les accions de suspensió/hibernació de systemd
systemctl mask \
    sleep.target \
    suspend.target \
    hibernate.target \
    hybrid-sleep.target \
    suspend-then-hibernate.target >/dev/null

# 5) X11 (només si existeix; en aquest host ara no hi ha servidor X instal·lat)
if [[ -d /etc/X11 ]]; then
    install -d -m 755 /etc/X11/xorg.conf.d
    cat > /etc/X11/xorg.conf.d/99-homelab-no-blank.conf <<'EOF'
# homelab: desactiva blanking/DPMS de X11
Section "ServerFlags"
    Option "BlankTime" "0"
    Option "StandbyTime" "0"
    Option "SuspendTime" "0"
    Option "OffTime" "0"
EndSection
EOF
    chmod 644 /etc/X11/xorg.conf.d/99-homelab-no-blank.conf
fi

# 6) Activa els canvis en calent
systemctl daemon-reload
systemctl enable --now homelab-display-always-on.service
systemctl reload systemd-logind 2>/dev/null || true

echo "Pantalla local gestionada pel perfil dia/nit aplicada:"
systemctl is-enabled homelab-display-always-on.service
systemctl is-active homelab-display-always-on.service
for t in sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target; do
    printf '%s: %s\n' "$t" "$(systemctl is-enabled "$t" 2>&1 || true)"
done
grep -Eo '(^| )consoleblank=[^ ]+' "$CMDLINE" || true
