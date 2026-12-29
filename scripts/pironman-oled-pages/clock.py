from datetime import datetime

from pm_auto.libs.oled_page import OLEDPage
from pm_auto.libs.utils import get_font

font_big = get_font('UbuntuMono-Regular.ttf')
font_small = get_font('UbuntuSans-Regular.ttf')

WEEKDAYS = ('dl', 'dt', 'dc', 'dj', 'dv', 'ds', 'dg')
MONTHS = (
    'gen', 'febr', 'març', 'abr', 'maig', 'juny',
    'jul', 'ag', 'set', 'oct', 'nov', 'des',
)


class PageClock(OLEDPage):
    """Rellotge amb hora i data en català per a l'OLED de la Pironman."""

    def main(self, oled, data, config):
        now = datetime.now()
        time_text = now.strftime('%H:%M')
        date_text = (
            f"{WEEKDAYS[now.weekday()]}. {now.day} "
            f"{MONTHS[now.month - 1]} {now.year}"
        )

        oled.clear()
        oled.draw_text(time_text, 64, 1, align='center', size=46,
                       font_path=font_big)
        oled.draw_text(date_text, 64, 46, align='center', size=14,
                       font_path=font_small)
        oled.display()
