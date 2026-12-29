"""Pàgina OLED 'mascot': el moix animat i reactiu del homelab.

La pàgina es refresca a 8 fps (la resta de pàgines ho fan a 1 fps) i canvia
d'animació segons l'estat de la màquina: càrrega, temperatura, discs, serveis,
xarxa i còpies de seguretat.
"""

import json
import time
from pathlib import Path

from pm_auto.libs.oled_page import OLEDPage

try:
    from .mascot_anims import (
        anim_backup_fail, anim_backup_ok, anim_backup_pc, anim_backup_sd,
        anim_boot, anim_busy, anim_cpu, anim_disk_critical, anim_disk_high,
        anim_hot, anim_hot_critical, anim_no_data, anim_no_net, anim_ok,
        anim_pc_no, anim_service_down, anim_service_unhealthy,
    )
except ImportError:  # execució directa per proves
    from mascot_anims import (
        anim_backup_fail, anim_backup_ok, anim_backup_pc, anim_backup_sd,
        anim_boot, anim_busy, anim_cpu, anim_disk_critical, anim_disk_high,
        anim_hot, anim_hot_critical, anim_no_data, anim_no_net, anim_ok,
        anim_pc_no, anim_service_down, anim_service_unhealthy,
    )

DOCKER_STATUS_PATH = Path('/run/homelab/docker-status.json')
MASCOT_STATUS_PATH = Path('/run/homelab/mascot-status.json')
DOCKER_STALE_AFTER = 20.0
MASCOT_STALE_AFTER = 12.0
SUCCESS_VISIBLE_FOR = 15.0
PC_NO_VISIBLE_FOR = 300.0
BOOT_VISIBLE_UNTIL = 75.0

ST_BOOT = 'boot'
ST_OK = 'ok'
ST_BUSY = 'busy'
ST_CPU = 'cpu'
ST_HOT = 'hot'
ST_HOT_CRIT = 'hot_critical'
ST_DISK_HIGH = 'disk_high'
ST_DISK_CRIT = 'disk_critical'
ST_SVC_DOWN = 'svc_down'
ST_SVC_UNHEALTHY = 'svc_unhealthy'
ST_BACKUP_SD = 'backup_sd'
ST_BACKUP_PC = 'backup_pc'
ST_BACKUP_OK = 'backup_ok'
ST_BACKUP_FAIL = 'backup_fail'
ST_PC_NO = 'pc_no'
ST_NO_NET = 'no_net'
ST_NO_DATA = 'no_data'

ANIMATIONS = {
    ST_BOOT: anim_boot,
    ST_OK: anim_ok,
    ST_BUSY: anim_busy,
    ST_CPU: anim_cpu,
    ST_HOT: anim_hot,
    ST_HOT_CRIT: anim_hot_critical,
    ST_DISK_HIGH: anim_disk_high,
    ST_DISK_CRIT: anim_disk_critical,
    ST_SVC_DOWN: anim_service_down,
    ST_SVC_UNHEALTHY: anim_service_unhealthy,
    ST_BACKUP_SD: anim_backup_sd,
    ST_BACKUP_PC: anim_backup_pc,
    ST_BACKUP_OK: anim_backup_ok,
    ST_BACKUP_FAIL: anim_backup_fail,
    ST_PC_NO: anim_pc_no,
    ST_NO_NET: anim_no_net,
    ST_NO_DATA: anim_no_data,
}


def _physical_ips(ips):
    if not isinstance(ips, dict):
        return []
    return [
        (name, ip) for name, ip in ips.items()
        if str(name).startswith(('eth', 'en', 'wlan', 'wl'))
    ]


def _worst_disk_percent(data):
    """Retorna el pitjor % usat, comptant també el marge lliure real."""
    worst = 0.0
    disks = data.get('disks') or {}
    if isinstance(disks, dict):
        values = disks.values()
    else:
        values = disks
    for info in values:
        try:
            percent = float(getattr(info, 'percent', 0) or 0)
        except (TypeError, ValueError):
            percent = 0.0
        try:
            total = float(getattr(info, 'total', 0) or 0)
            free = float(getattr(info, 'free', 0) or 0)
        except (TypeError, ValueError):
            total = free = 0.0
        # Un disc amb menys del 5 % lliure també és crític, encara que el
        # percentatge usat (sense blocs reservats) no arribi al 95 %.
        if total > 0:
            percent = max(percent, 100.0 * (1.0 - free / total))
        worst = max(worst, percent)
    return worst


class PageMascot(OLEDPage):
    refresh_interval = 0.125  # 8 fps només mentre aquesta pàgina és visible

    def __init__(self):
        super().__init__()
        self._docker_status = None
        self._docker_read = None
        self._mascot_status = None
        self._mascot_read = None
        self._uptime = 0.0
        self._uptime_read = None

        # Histeresi d'estats
        self._temp_level = 0
        self._disk_level = 0
        self._cpu_high = False
        self._cpu_high_since = None
        self._cpu_low_since = None

        self._state_key = None
        self._state_since = time.monotonic()

    def _cached_json(self, path, cache_attr, time_attr, mono, max_age=0.5):
        last = getattr(self, time_attr)
        if last is None or mono - last >= max_age:
            setattr(self, time_attr, mono)
            try:
                value = json.loads(path.read_text())
            except (OSError, ValueError, TypeError):
                value = None
            setattr(self, cache_attr, value)
        return getattr(self, cache_attr)

    def _get_uptime(self, mono):
        if self._uptime_read is None or mono - self._uptime_read >= 1.0:
            self._uptime_read = mono
            try:
                self._uptime = float(
                    Path('/proc/uptime').read_text().split()[0])
            except (OSError, ValueError, IndexError):
                self._uptime = 0.0
        return self._uptime

    def _update_hysteresis(self, mono, data):
        # Temperatura: calor >= 60 (surt < 55), crítica >= 70 (surt < 65)
        try:
            temp_c = float(data.get('cpu_temperature') or 0.0)
        except (TypeError, ValueError):
            temp_c = 0.0
        if temp_c >= 70.0:
            self._temp_level = 2
        elif self._temp_level == 2 and temp_c >= 65.0:
            self._temp_level = 2
        elif temp_c >= 60.0:
            self._temp_level = 1
        elif self._temp_level in (1, 2) and temp_c >= 55.0:
            self._temp_level = 1
        else:
            self._temp_level = 0

        # Discs: alt >= 85 (surt < 82), crític >= 95 (surt < 92)
        pct = _worst_disk_percent(data)
        if pct >= 95.0:
            self._disk_level = 2
        elif self._disk_level == 2 and pct >= 92.0:
            self._disk_level = 2
        elif pct >= 85.0:
            self._disk_level = 1
        elif self._disk_level in (1, 2) and pct >= 82.0:
            self._disk_level = 1
        else:
            self._disk_level = 0

        # CPU alta: >= 85 % sostingut 10 s; surt per sota del 70 % durant 5 s
        try:
            cpu = min(max(float(data.get('cpu_percent') or 0.0), 0.0), 100.0)
        except (TypeError, ValueError):
            cpu = 0.0
        if cpu >= 85.0:
            self._cpu_low_since = None
            if self._cpu_high_since is None:
                self._cpu_high_since = mono
            if (not self._cpu_high
                    and mono - self._cpu_high_since >= 10.0):
                self._cpu_high = True
        else:
            self._cpu_high_since = None
            if self._cpu_high:
                if cpu < 70.0:
                    if self._cpu_low_since is None:
                        self._cpu_low_since = mono
                    if mono - self._cpu_low_since >= 5.0:
                        self._cpu_high = False
                        self._cpu_low_since = None
                else:
                    self._cpu_low_since = None

    def _resolve_state(self, now_wall, data, config, docker, mascot, uptime):
        docker_fresh = (
            isinstance(docker, dict)
            and now_wall - float(docker.get('updated', 0) or 0)
            <= DOCKER_STALE_AFTER
        )
        mascot_fresh = (
            isinstance(mascot, dict)
            and now_wall - float(mascot.get('updated', 0) or 0)
            <= MASCOT_STALE_AFTER
        )
        # 1. Arrencant (primers 75 s, mentre els serveis no estan a punt)
        if uptime < BOOT_VISIBLE_UNTIL:
            running = int((docker or {}).get('running', 0) or 0) if docker_fresh else 0
            total = int((docker or {}).get('total', 0) or 0) if docker_fresh else 0
            if not docker_fresh or not mascot_fresh or not total or running < total:
                return ST_BOOT, 'ARRENCANT'

        # 2. Sense dades
        if not docker_fresh or not mascot_fresh:
            return ST_NO_DATA, 'SENSE DADES'

        backup = mascot.get('backup') or {}
        offsite = mascot.get('offsite') or {}

        # 3. Servei caigut
        down = docker.get('down') or []
        if down:
            running = int(docker.get('running', 0) or 0)
            total = int(docker.get('total', 0) or 0)
            if total:
                return ST_SVC_DOWN, f'SERVEIS {running}/{total} !'
            return ST_SVC_DOWN, 'SERVEI CAIGUT !'

        # 4. Còpia local fallida (persisteix fins al pròxim èxit)
        if backup.get('state') == 'failed':
            return ST_BACKUP_FAIL, 'CÒPIA KO !'

        unit = config.get('temperature_unit', 'C')
        try:
            temp_c = float(data.get('cpu_temperature') or 0.0)
        except (TypeError, ValueError):
            temp_c = 0.0
        temp_display = temp_c if unit == 'C' else temp_c * 9 / 5 + 32

        # 5. Calor crítica
        if self._temp_level >= 2:
            return ST_HOT_CRIT, f'CALOR {temp_display:.0f}°{unit} !'

        # 6. Disc crític
        disk_pct = _worst_disk_percent(data)
        if self._disk_level >= 2:
            return ST_DISK_CRIT, f'DISC {disk_pct:.0f}% !'

        # 7. Calor
        if self._temp_level == 1:
            return ST_HOT, f'CALOR {temp_display:.0f}°{unit}'

        # 8. Disc alt
        if self._disk_level == 1:
            return ST_DISK_HIGH, f'DISC {disk_pct:.0f}%'

        # 9. Servei no saludable
        unhealthy = docker.get('unhealthy') or []
        if unhealthy:
            n = len(unhealthy)
            label = '1 MALALT' if n == 1 else f'{n} MALALTS'
            return ST_SVC_UNHEALTHY, label

        # 10-11. Còpies en curs
        if offsite.get('state') == 'running':
            return ST_BACKUP_PC, 'CÒPIA PC'
        if backup.get('state') == 'running':
            return ST_BACKUP_SD, 'CÒPIA SD'

        # 12. PC inaccessible (avís temporal de 5 minuts)
        if offsite.get('state') in ('failed', 'unreachable'):
            updated = float(offsite.get('updated', 0) or 0)
            if updated and 0 <= now_wall - updated <= PC_NO_VISIBLE_FOR:
                return ST_PC_NO, 'PC NO'

        # 13. Sense xarxa física
        if not _physical_ips(data.get('ips')):
            return ST_NO_NET, 'SENSE XARXA'

        # 14. CPU alta
        if self._cpu_high:
            try:
                cpu = min(max(float(data.get('cpu_percent') or 0.0),
                              0.0), 100.0)
            except (TypeError, ValueError):
                cpu = 0.0
            return ST_CPU, f'CPU {cpu:.0f}%'

        # 15. Activitat sostinguda dels serveis
        if mascot.get('activity'):
            return ST_BUSY, 'EN ÚS'

        # 16. Còpia acabada fa poc (celebració de 15 s)
        off_ok = offsite.get('state') == 'success'
        off_age = now_wall - float(offsite.get('updated', 0) or 0)
        off_fresh = off_ok and 0 <= off_age <= SUCCESS_VISIBLE_FOR
        bk_ok = backup.get('state') == 'success'
        bk_age = now_wall - float(backup.get('updated', 0) or 0)
        bk_fresh = bk_ok and 0 <= bk_age <= SUCCESS_VISIBLE_FOR
        if off_fresh or bk_fresh:
            if off_fresh and (not bk_fresh or off_age <= bk_age):
                return ST_BACKUP_OK, 'CÒPIA PC OK'
            return ST_BACKUP_OK, 'CÒPIA SD OK'

        # 17. Tot tranquil
        return ST_OK, 'TOT OK'

    def main(self, oled, data, config):
        now_mono = time.monotonic()
        now_wall = time.time()

        docker = self._cached_json(
            DOCKER_STATUS_PATH, '_docker_status', '_docker_read', now_mono)
        mascot = self._cached_json(
            MASCOT_STATUS_PATH, '_mascot_status', '_mascot_read', now_mono)
        uptime = self._get_uptime(now_mono)

        self._update_hysteresis(now_mono, data)
        key, label = self._resolve_state(
            now_wall, data, config, docker, mascot, uptime)

        if key != self._state_key:
            self._state_key = key
            self._state_since = now_mono

        t = now_mono - self._state_since
        oled.clear()
        ANIMATIONS.get(key, anim_no_data)(oled, t, label)
        oled.display()
