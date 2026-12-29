import json
import time
from pathlib import Path

from pm_auto.libs.oled_page import OLEDPage
from pm_auto.libs.utils import get_font

font_title = get_font('UbuntuSans-Regular.ttf')
font_big = get_font('UbuntuSans-Regular.ttf')

STATUS_PATH = Path('/run/homelab/monitor-status.json')
STALE_AFTER = 20  # segons


class PageServices(OLEDPage):
    """Resum dels monitors d'Uptime Kuma en marxa (p. ex. 16/16)."""

    def main(self, oled, data, config):
        up = total = None
        down = pending = maintenance = 0
        try:
            status = json.loads(STATUS_PATH.read_text())
            if time.time() - float(status.get('updated', 0)) <= STALE_AFTER:
                up = int(status.get('up', 0))
                total = int(status.get('total', 0))
                down = len(status.get('down', []))
                pending = len(status.get('pending', []))
                maintenance = len(status.get('maintenance', []))
        except (OSError, ValueError, TypeError):
            pass

        oled.clear()
        oled.draw_text('SERVEIS', 0, 0, size=12, font_path=font_title)

        if up is None or total is None or total <= 0:
            oled.draw_text('--/--', 64, 12, align='center', size=32,
                           font_path=font_big)
            oled.draw_text('sense dades', 64, 50, align='center', size=12,
                           font_path=font_title)
        else:
            oled.draw_text(f'{up}/{total}', 64, 11, align='center',
                           size=32, font_path=font_big)
            if down > 0:
                label = f'{down} caigut' if down == 1 else f'{down} caiguts'
            elif pending > 0:
                label = f'{pending} pendent' if pending == 1 else f'{pending} pendents'
            elif maintenance > 0:
                label = '1 en manteniment' if maintenance == 1 \
                    else f'{maintenance} en manteniment'
            else:
                label = 'monitors OK'
            oled.draw_text(label, 64, 50, align='center', size=12,
                           font_path=font_title)

        oled.display()
