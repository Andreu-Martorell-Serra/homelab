#!/usr/bin/env bash

# Instal·la les pàgines personalitzades 'clock' (rellotge), 'services'
# (monitors d'Uptime Kuma) i 'mascot' (el moix animat) a l'OLED de la
# Pironman 5, i el petit servei que exporta l'estat de Docker, els monitors,
# l'activitat i les còpies per a les pàgines. També afegeix 'mascot' al final
# de la rotació.
# És idempotent: si una actualització del paquet pironman5 sobreescriu els
# fitxers pedaçats, cal tornar a executar aquest script.
set -euo pipefail

APP_HOME=/opt/pironman5
SITE="$APP_HOME/venv/lib/python3.13/site-packages"
PAGES_DIR="$SITE/pm_auto/addons/oled/pages"
OLED_MODULE="$SITE/pironman5/variants/modules/oled.py"
PAGES_INIT="$PAGES_DIR/__init__.py"
CONFIG_JSON="$APP_HOME/config.json"
SRC_DIR=/opt/homelab/scripts/pironman-oled-pages
STATUS_DAEMON=/opt/homelab/scripts/homelab-oled-services.py
UNIT_SRC=/opt/homelab/systemd/homelab-oled-services.service

[[ -d "$PAGES_DIR" && -r "$OLED_MODULE" ]] || {
    echo "No s'ha trobat la instal·lació de Pironman 5 a $SITE" >&2
    exit 1
}

# 1. Copia els mòduls de les pàgines personalitzades i les versions
#    millorades de mix i disk
for page in clock services mix disks mascot mascot_art mascot_anims; do
    install -o pironman5 -g pironman5 -m 644 \
        "$SRC_DIR/$page.py" "$PAGES_DIR/$page.py"
done

# 2. Registra les pàgines a get_pages()
python3 - "$PAGES_INIT" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if 'from .mascot import PageMascot' in text:
    print("pages/__init__.py ja tenia el moix registrat.")
else:
    anchor = (
        "        else:\n"
        "            raise ValueError(f\"Unknown page name: {name}\")\n"
    )
    if anchor not in text:
        raise SystemExit("No s'ha trobat el bloc esperat a pages/__init__.py")
    add = ""
    if 'from .clock import PageClock' not in text:
        add += (
            "        elif 'clock' == name:  # HOMELAB_OLED_CUSTOM_PAGES\n"
            "            from .clock import PageClock\n"
            "            pages.append(PageClock())\n"
        )
    if 'from .services import PageServices' not in text:
        add += (
            "        elif 'services' == name:\n"
            "            from .services import PageServices\n"
            "            pages.append(PageServices())\n"
        )
    add += (
        "        elif 'mascot' == name:\n"
        "            from .mascot import PageMascot\n"
        "            pages.append(PageMascot())\n"
    )
    path.write_text(text.replace(anchor, add + anchor, 1))
    print(f"Pedaçat {path}")
PY
chown pironman5:pironman5 "$PAGES_INIT"

# 3. Afegeix les pàgines a la llista de peripherals del mòdul OLED perquè
#    `pironman5 -op` i la validació en calent les acceptin.
python3 - "$OLED_MODULE" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()
if "'oled_page_mascot'" in text:
    print("El mòdul OLED ja tenia el moix.")
else:
    anchor = "        'oled_page_disk',\n"
    if anchor not in text:
        raise SystemExit("No s'ha trobat la llista de peripherals OLED esperada")
    add = anchor
    if "'oled_page_clock'" not in text:
        add += "        'oled_page_clock',\n"
    if "'oled_page_services'" not in text:
        add += "        'oled_page_services',\n"
    add += "        'oled_page_mascot',\n"
    path.write_text(text.replace(anchor, add, 1))
    print(f"Pedaçat {path}")
PY
chown pironman5:pironman5 "$OLED_MODULE"

python3 -m py_compile \
    "$PAGES_DIR/clock.py" "$PAGES_DIR/services.py" \
    "$PAGES_DIR/mix.py" "$PAGES_DIR/disks.py" \
    "$PAGES_DIR/mascot.py" "$PAGES_DIR/mascot_art.py" \
    "$PAGES_DIR/mascot_anims.py" "$PAGES_INIT" "$OLED_MODULE"

# 4. Afegeix 'mascot' al final de la rotació de pàgines, sense tocar la resta
#    de la configuració (perfil dia/nit, RGB, ventiladors...).
#    Atura Pironman abans d'editar el fitxer: el procés en marxa recarrega
#    config.json cada segon i, amb la llista de peripherals antiga a memòria,
#    podria rebutjar 'mascot' i sobreescriure l'edició.
pironman_was_active=0
if systemctl is-active --quiet pironman5.service; then
    pironman_was_active=1
    systemctl stop pironman5.service
fi
python3 - "$CONFIG_JSON" <<'PY'
import json
import os
import sys
from pathlib import Path

path = Path(sys.argv[1])
config = json.loads(path.read_text())
system = config.setdefault('system', {})
pages = system.setdefault('oled_pages', [])
if 'mascot' in pages:
    print("config.json ja incloïa 'mascot'.")
else:
    pages.append('mascot')
    mode = path.stat().st_mode & 0o777
    tmp = path.with_name(path.name + '.tmp')
    tmp.write_text(json.dumps(config, indent=4))
    os.chmod(tmp, mode)
    os.replace(tmp, path)
    print(f"Afegeix 'mascot' a oled_pages: {pages}")
PY
chown pironman5:pironman5 "$CONFIG_JSON"

# 5. Instal·la i activa el servei que exporta l'estat del homelab
install -m 755 "$STATUS_DAEMON" /usr/local/bin/homelab-oled-services
install -m 644 "$UNIT_SRC" /etc/systemd/system/homelab-oled-services.service
systemctl daemon-reload
systemctl enable homelab-oled-services.service
systemctl restart homelab-oled-services.service

# 6. Torna a engegar Pironman perquè carregui les pàgines i la configuració
if [[ "$pironman_was_active" -eq 1 ]]; then
    systemctl start pironman5.service
fi
