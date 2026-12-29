import time

from PIL import ImageFont

from pm_auto.libs.oled_page import OLEDPage
from pm_auto.libs.utils import format_bytes, get_font, get_icon

font_path = get_font('UbuntuSans-Regular.ttf')
FONTS = {size: ImageFont.truetype(font_path, size) for size in (9, 10, 11, 12)}

sdcard_icon = get_icon('icon_sd_card_20.png')
nvme_icon = get_icon('icon_hard_drive_20.png')
usb_stick_icon = get_icon('icon_usb_disk_20.png')
hard_disk_icon = get_icon('icon_hard_drive_20.png')
raid_icon = get_icon('icon_raid_20.png')
error_icon = get_icon('icon_error_20.png')

ICONS = {
    'sd': (sdcard_icon, 130),
    'nvme': (nvme_icon, 120),
    'usb': (usb_stick_icon, 100),
    'hd': (hard_disk_icon, 100),
    'raid': (raid_icon, 100),
}


def _fit_size(used_text, percent_text, max_width):
    for size in (12, 11, 10, 9):
        font = FONTS[size]
        needed = (font.getlength(used_text) + 4
                  + font.getlength(percent_text))
        if needed <= max_width:
            return size
    return 9


class PageDisks(OLEDPage):
    def __init__(self):
        super().__init__()
        self.disk_index = 0
        self.disk_num = 0
        self.cycle_time_start = 0

    def main(self, oled, data, config):
        scroll_interval = config['scroll_interval']
        disks = list(data.get('disks', {}).items())
        num_disks = len(disks)

        oled.clear()

        if num_disks == 0:
            oled.draw_icon(error_icon, 54, 4, scale=1, invert=False,
                           dither=False, threshold=50)
            oled.draw_text('SENSE DISCS', 64, 29, align='center', size=14,
                           font_path=font_path)
            oled.display()
            return

        if self.disk_num != num_disks:
            self.disk_index = 0
            self.disk_num = num_disks
            self.cycle_time_start = time.time()

        if num_disks > 3 and time.time() - self.cycle_time_start >= scroll_interval:
            self.cycle_time_start = time.time()
            self.disk_index = (self.disk_index + 3) % num_disks

        page_disks = disks[self.disk_index:self.disk_index + 3]

        if num_disks == 1:
            rows = [21]
        elif num_disks == 2:
            rows = [6, 35]
        else:
            rows = [0, 21, 42]

        for row, (_name, info) in zip(rows, page_disks):
            icon_info = ICONS.get(info.type)
            if icon_info:
                icon, threshold = icon_info
                oled.draw_icon(icon, 0, row, dither=False, threshold=threshold)

            total_str, unit = format_bytes(info.total)
            used_str = format_bytes(info.used, unit)
            used_text = f'{used_str}/{total_str} {unit}'
            percent = max(0, min(info.percent, 100))
            percent_text = f'{percent:.0f}%'

            size = _fit_size(used_text, percent_text, 128 - 26)
            oled.draw_text(used_text, 26, row, size=size, font_path=font_path)
            oled.draw_text(percent_text, 127, row, align='right', size=size,
                           font_path=font_path)
            oled.draw_bar_graph_horizontal(percent, 26, row + 15, 100, 5)

        oled.display()
