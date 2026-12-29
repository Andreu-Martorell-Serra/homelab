import json
import time
from pathlib import Path

from pm_auto.libs.oled_page import OLEDPage
from pm_auto.libs.utils import get_font

font_title = get_font('UbuntuSans-Regular.ttf')
font_big = get_font('UbuntuSans-Regular.ttf')

STATUS_PATH = Path('/run/homelab/docker-status.json')
STALE_AFTER = 20  # segons


class PageServices(OLEDPage):
    """Resum dels contenidors del homelab en marxa (p. ex. 14/14)."""

    def main(self, oled, data, config):
        running = total = None
        down = unhealthy = 0
        try:
            status = json.loads(STATUS_PATH.read_text())
            if time.time() - float(status.get('updated', 0)) <= STALE_AFTER:
                running = int(status.get('running', 0))
                total = int(status.get('total', 0))
                down = len(status.get('down', []))
                unhealthy = len(status.get('unhealthy', []))
        except (OSError, ValueError, TypeError):
            pass

        oled.clear()
        oled.draw_text('SERVEIS', 0, 0, size=12, font_path=font_title)

        if running is None or total is None:
            oled.draw_text('--/--', 64, 12, align='center', size=32,
                           font_path=font_big)
            oled.draw_text('sense dades', 64, 50, align='center', size=12,
                           font_path=font_title)
        else:
            oled.draw_text(f'{running}/{total}', 64, 11, align='center',
                           size=32, font_path=font_big)
            if down > 0:
                label = f'{down} aturat' if down == 1 else f'{down} aturats'
            elif unhealthy > 0:
                label = f'{unhealthy} no saludable'
                if unhealthy > 1:
                    label = f'{unhealthy} no saludables'
            else:
                label = 'contenidors actius'
            oled.draw_text(label, 64, 50, align='center', size=12,
                           font_path=font_title)

        oled.display()
