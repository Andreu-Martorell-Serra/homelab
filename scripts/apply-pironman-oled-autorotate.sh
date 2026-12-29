#!/usr/bin/env bash

# Afegeix rotació automàtica de pàgines i refresc per pàgina a l'OLED de
# Pironman 5. L'interval de rotació es configura amb la variable d'entorn
# HOMELAB_OLED_PAGE_INTERVAL (segons; 0 o absent = desactivat). El drop-in de
# systemd l'estableix a 10 s. Les pàgines poden declarar `refresh_interval`
# per refrescar-se més sovint (el moix ho fa a 8 fps).
# És idempotent: si els pedaços ja hi són, no fa res. Si una actualització del
# paquet pironman5 sobreescriu el fitxer, cal tornar a executar aquest script.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOMELAB_DIR="${HOMELAB_DIR:-$(dirname "$SCRIPT_DIR")}"
DROPIN_SRC="$HOMELAB_DIR/systemd/pironman5.service.d/10-homelab-oled-autorotate.conf"
DROPIN_DST=/etc/systemd/system/pironman5.service.d/10-homelab-oled-autorotate.conf

oled_init=/opt/pironman5/venv/lib/python3.13/site-packages/pm_auto/addons/oled/__init__.py
[[ -r "$oled_init" ]] || { echo "No existeix $oled_init" >&2; exit 1; }
[[ -r "$DROPIN_SRC" ]] || { echo "No existeix $DROPIN_SRC" >&2; exit 1; }

python3 - "$oled_init" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
s = path.read_text()
orig = s

# 1. Rotació automàtica de pàgines (HOMELAB_OLED_AUTOROTATE)
if 'HOMELAB_OLED_AUTOROTATE' in s:
    print("Rotació automàtica ja pedaçada.")
else:
    # Import d'os
    s = s.replace(
        "import time\nimport asyncio\n",
        "import os  # HOMELAB_OLED_AUTOROTATE\nimport time\nimport asyncio\n",
        1,
    )

    # Inicialització dels atributs de rotació
    s = s.replace(
        "        self.wake_flag = True\n"
        "        self.wake_start_time = 0\n"
        "        self.is_power_off = False\n",
        "        self.wake_flag = True\n"
        "        self.wake_start_time = 0\n"
        "        self.is_power_off = False\n"
        "        # HOMELAB_OLED_AUTOROTATE: canvia de pàgina cada N segons (0 = desactivat)\n"
        "        try:\n"
        "            self.auto_page_interval = float(os.environ.get('HOMELAB_OLED_PAGE_INTERVAL', '0'))\n"
        "        except (TypeError, ValueError):\n"
        "            self.auto_page_interval = 0.0\n"
        "        self._last_auto_page_switch = time.time()\n",
        1,
    )

    # Reinicia el temporitzador quan la pantalla es desperta
    s = s.replace(
        "    def wake(self):\n"
        "        self.wake_start_time = time.time()\n"
        "        self.wake_flag = True\n",
        "    def wake(self):\n"
        "        self.wake_start_time = time.time()\n"
        "        self.wake_flag = True\n"
        "        self._last_auto_page_switch = time.time()\n",
        1,
    )

    # Rotació automàtica dins del bucle principal
    old_loop = (
        "            if self.is_wake_page_next:\n"
        "                if not self.wake_flag:\n"
        "                    self.log.debug(\"OLED service waking up\")\n"
        "                    self.wake_flag = True\n"
        "                    self.last_page_index = -1\n"
        "                else:\n"
        "                    self.page_index += 1\n"
        "                    if self.page_index >= len(self.pages):\n"
        "                        self.page_index = 0\n"
        "                self.wake_start_time = time.time()\n"
        "                self.is_wake_page_next = False\n"
        "            elif self.is_page_prev:\n"
        "                if self.wake_flag:\n"
        "                    self.page_index -= 1\n"
        "                    if self.page_index < 0:\n"
        "                        self.page_index = len(self.pages) - 1\n"
        "                    self.wake_start_time = time.time()\n"
        "                self.is_page_prev = False\n"
    )
    new_loop = (
        "            if self.is_wake_page_next:\n"
        "                if not self.wake_flag:\n"
        "                    self.log.debug(\"OLED service waking up\")\n"
        "                    self.wake_flag = True\n"
        "                    self.last_page_index = -1\n"
        "                else:\n"
        "                    self.page_index += 1\n"
        "                    if self.page_index >= len(self.pages):\n"
        "                        self.page_index = 0\n"
        "                self.wake_start_time = time.time()\n"
        "                self._last_auto_page_switch = time.time()\n"
        "                self.is_wake_page_next = False\n"
        "            elif self.is_page_prev:\n"
        "                if self.wake_flag:\n"
        "                    self.page_index -= 1\n"
        "                    if self.page_index < 0:\n"
        "                        self.page_index = len(self.pages) - 1\n"
        "                    self.wake_start_time = time.time()\n"
        "                self._last_auto_page_switch = time.time()\n"
        "                self.is_page_prev = False\n"
        "\n"
        "            # HOMELAB_OLED_AUTOROTATE: rotació automàtica de pàgines\n"
        "            if (self.wake_flag and len(self.pages) > 1 and self.auto_page_interval > 0\n"
        "                    and time.time() - self._last_auto_page_switch >= self.auto_page_interval):\n"
        "                self.page_index = (self.page_index + 1) % len(self.pages)\n"
        "                self.last_page_index = -1\n"
        "                self.wake_start_time = time.time()\n"
        "                self._last_auto_page_switch = time.time()\n"
        "                self.log.debug(\n"
        "                    f\"OLED auto page switch: {self.page_index + 1}/{len(self.pages)}\")\n"
    )
    assert old_loop in s, "No s'ha trobat el bloc de canvi de pàgina esperat"
    s = s.replace(old_loop, new_loop, 1)
    print("Pedaç de rotació automàtica aplicat.")

# 2. Refresc per pàgina (HOMELAB_OLED_PAGE_REFRESH)
if 'HOMELAB_OLED_PAGE_REFRESH' in s:
    print("Refresc per pàgina ja pedaçat.")
else:
    old_refresh = (
        "                if self.last_page_index != self.page_index or time.time() - last_refresh_time > self.REFRESH_INTERVAL:\n"
    )
    new_refresh = (
        "                # HOMELAB_OLED_PAGE_REFRESH: cada pàgina pot definir refresh_interval\n"
        "                _page_interval = getattr(self.pages[self.page_index], 'refresh_interval', self.REFRESH_INTERVAL)\n"
        "                if self.last_page_index != self.page_index or time.time() - last_refresh_time >= _page_interval:\n"
    )
    assert old_refresh in s, "No s'ha trobat la condició de refresc esperada"
    s = s.replace(old_refresh, new_refresh, 1)
    print("Pedaç de refresc per pàgina aplicat.")

if s != orig:
    path.write_text(s)
    print(f"Pedaç aplicat a {path}")
else:
    print("El fitxer OLED ja tenia tots els pedaços.")
PY

python3 -m py_compile "$oled_init"

# Instal·la el drop-in de systemd amb l'interval de rotació (10 s).
install -d -m 755 "$(dirname "$DROPIN_DST")"
if [[ ! -f "$DROPIN_DST" ]] || ! cmp -s "$DROPIN_SRC" "$DROPIN_DST"; then
    install -m 644 "$DROPIN_SRC" "$DROPIN_DST"
    systemctl daemon-reload
    echo "Drop-in de rotació automàtica instal·lat (interval 10 s)."
else
    echo "Drop-in de rotació automàtica ja actualitzat."
fi

# Reinicia Pironman si està actiu perquè carregui els pedaços i el drop-in.
if systemctl is-active --quiet pironman5.service; then
    systemctl restart pironman5.service
fi
