import time

from pm_auto.libs.oled_page import OLEDPage
from pm_auto.libs.utils import format_bytes, get_font, get_icon

font = get_font('UbuntuSans-Regular.ttf')

ethernet_icon = get_icon('icon_lan_20.png')
wifi_icon = get_icon('icon_wifi_20.png')
error_icon = get_icon('icon_error_20.png')
cpu_icon = get_icon('icon_cpu_24.png')
temp_icon = get_icon('icon_temperature_24.png')
ram_icon = get_icon('icon_ram_24.png')


def _physical_ips(ips):
    """Retorna només les interfícies físiques (ethernet/wifi), no els bridges."""
    if not isinstance(ips, dict):
        return []
    return [
        (name, ip) for name, ip in ips.items()
        if str(name).startswith(('eth', 'en', 'wlan', 'wl'))
    ]


class PageMix(OLEDPage):
    needs_ip = True

    def __init__(self):
        super().__init__()
        self.ip_index = 0
        self.ip_count = 0
        self.cycle_time_start = 0

    def main(self, oled, data, config):
        scroll_interval = config['scroll_interval']
        temperature_unit = config['temperature_unit']

        ips = _physical_ips(data.get('ips', {}))

        cpu_temp_c = data.get('cpu_temperature') or 0
        cpu_temp = cpu_temp_c if temperature_unit == 'C' else cpu_temp_c * 9 / 5 + 32
        cpu_usage = min(data.get('cpu_percent') or 0, 100)
        memory_percent = min(data.get('memory_percent') or 0, 100)

        oled.clear()

        # Fila 1: interfície de xarxa i adreça IP
        if not ips:
            oled.draw_icon(error_icon, 0, 0, scale=1, invert=False,
                           dither=False, threshold=50)
            oled.draw_text('SENSE XARXA', 24, 1, size=14, font_path=font)
        else:
            if self.ip_count != len(ips):
                self.ip_index = 0
                self.ip_count = len(ips)
                self.cycle_time_start = time.time()

            if time.time() - self.cycle_time_start >= scroll_interval:
                self.cycle_time_start = time.time()
                self.ip_index = (self.ip_index + 1) % len(ips)

            interface, ip = ips[self.ip_index % len(ips)]
            if interface.startswith(('wlan', 'wl')):
                oled.draw_icon(wifi_icon, 0, 0, scale=1, invert=False,
                               dither=False, threshold=85)
            else:
                oled.draw_icon(ethernet_icon, 0, 0, scale=1, invert=False,
                               dither=False, threshold=80)
            oled.draw_text(str(ip), 24, 1, size=14, font_path=font)

        # Fila 2 esquerra: CPU
        oled.draw_icon(cpu_icon, 0, 15, scale=1, invert=False,
                       dither=False, threshold=127)
        oled.draw_text('CPU', 27, 14, size=10, font_path=font)
        oled.draw_text(f'{cpu_usage:.0f}%', 27, 24, size=14, font_path=font)

        # Fila 2 dreta: temperatura
        oled.draw_icon(temp_icon, 64, 15, scale=1, invert=False,
                       dither=False, threshold=127)
        oled.draw_text('TEMP', 89, 14, size=10, font_path=font)
        oled.draw_text(f'{cpu_temp:.0f}°{temperature_unit}', 89, 24,
                       size=14, font_path=font)

        # Fila 3: RAM (icona, percentatge i barra amb us/total)
        oled.draw_icon(ram_icon, 0, 40, scale=1, invert=False,
                       dither=False, threshold=127)
        oled.draw_text('RAM', 27, 39, size=10, font_path=font)
        oled.draw_text(f'{memory_percent:.0f}%', 27, 49, size=14,
                       font_path=font)

        memory_total = data.get('memory_total') or 0
        memory_used = data.get('memory_used') or 0
        if memory_total:
            total_str, unit = format_bytes(memory_total)
            used_str = format_bytes(memory_used, unit)
            oled.draw_text(f'{used_str}/{total_str} {unit}', 77, 40,
                           size=10, font_path=font)
        oled.draw_bar_graph_horizontal(memory_percent, 77, 54, 49, 5)

        oled.display()
