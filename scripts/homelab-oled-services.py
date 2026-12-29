#!/usr/bin/env python3
"""Exporta l'estat del homelab per a les pàgines OLED 'services' i 'mascot'.

S'executa com a root (systemd) perquè el socket de Docker, la base SQLite
d'Uptime Kuma i els fitxers d'estat de les còpies no són accessibles a
l'usuari pironman5. Els fitxers de sortida són llegibles per qualsevol usuari.
"""

import http.client
import json
import os
import re
import socket
import sqlite3
import subprocess
import time
from pathlib import Path

DOCKER_SOCKET = '/var/run/docker.sock'
HOMELAB_DIR = '/opt/homelab'
RUN_DIR = Path('/run/homelab')
OUTPUT_PATH = RUN_DIR / 'docker-status.json'
MONITOR_OUTPUT_PATH = RUN_DIR / 'monitor-status.json'
MASCOT_OUTPUT_PATH = RUN_DIR / 'mascot-status.json'
BACKUP_MARKER = Path('/var/lib/homelab/backup-status.json')
OFFSITE_MARKER = Path('/var/lib/homelab/offsite-status.json')
UPTIME_DB = Path(os.environ.get(
    'UPTIME_KUMA_DB', '/srv/homelab/uptime-kuma/kuma.db'))
UPTIME_STATUS_SLUG = os.environ.get('UPTIME_KUMA_STATUS_SLUG', 'homelab')
INTERVAL = 2.0
COMPOSE_REFRESH = 300.0

# Llindars d'activitat sostinguda del moix (5 segons).
ACTIVITY_WINDOW = 5.0
ACTIVITY_CLEAR_AFTER = 4.0
CONTAINER_CPU_THRESHOLD = 15.0          # % d'un nucli
NETWORK_THRESHOLD = 2 * 1024 * 1024     # bytes/s
DISK_THRESHOLD = 5 * 1024 * 1024        # bytes/s

DISK_DEVICE_RE = re.compile(
    r'^(sd[a-z]+|hd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme\d+n\d+|mmcblk\d+)$'
)


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, socket_path, timeout=3.0):
        super().__init__('localhost', timeout=timeout)
        self.socket_path = socket_path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.socket_path)


def docker_containers():
    conn = UnixHTTPConnection(DOCKER_SOCKET)
    try:
        conn.request('GET', '/containers/json?all=1')
        response = conn.getresponse()
        body = response.read()
        if response.status != 200:
            raise RuntimeError(f'Docker API HTTP {response.status}')
    finally:
        conn.close()

    containers = {}
    for container in json.loads(body.decode('utf-8')):
        labels = container.get('Labels') or {}
        if labels.get('com.docker.compose.project') != 'homelab':
            continue
        service = labels.get('com.docker.compose.service')
        if not service:
            service = (container.get('Names') or [''])[0].lstrip('/')
        status = container.get('Status', '')
        health = ''
        if '(healthy)' in status:
            health = 'healthy'
        elif '(unhealthy)' in status:
            health = 'unhealthy'
        elif '(health: starting)' in status:
            health = 'starting'
        containers[service] = {
            'id': container.get('Id', ''),
            'name': (container.get('Names') or [''])[0].lstrip('/'),
            'state': container.get('State', ''),
            'health': health,
        }
    return containers


def compose_services():
    try:
        output = subprocess.check_output(
            [
                'docker', 'compose',
                '--project-directory', HOMELAB_DIR,
                '-f', f'{HOMELAB_DIR}/compose.yaml',
                'config', '--services',
            ],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return []
    return sorted({line.strip() for line in output.splitlines() if line.strip()})


def build_status(expected, containers):
    down = []
    unhealthy = []
    running = 0
    for service in expected:
        container = containers.get(service)
        if container and container['state'] == 'running':
            running += 1
            if container['health'] == 'unhealthy':
                unhealthy.append(service)
        else:
            down.append(service)
    return {
        'running': running,
        'total': len(expected),
        'down': down,
        'unhealthy': unhealthy,
        'updated': int(time.time()),
    }


def uptime_monitor_status():
    """Llegeix els monitors publicats a la status page d'Uptime Kuma.

    Substitueix la consulta a l'API web per una lectura SQLite en mode només
    lectura: el port 3001 no està publicat al host i el dimoni ja s'executa
    com a root. Els estats d'Uptime Kuma són 0=caigut, 1=amunt, 2=pendent i
    3=en manteniment.
    """
    uri = f'file:{UPTIME_DB}?mode=ro'
    connection = sqlite3.connect(uri, uri=True, timeout=2.0)
    try:
        rows = connection.execute(
            '''
            SELECT m.name,
                   (SELECT h.status FROM heartbeat h
                    WHERE h.monitor_id = m.id
                    ORDER BY h.time DESC, h.id DESC LIMIT 1)
            FROM monitor m
            JOIN monitor_group mg ON mg.monitor_id = m.id
            JOIN "group" g ON g.id = mg.group_id
            JOIN status_page sp ON sp.id = g.status_page_id
            WHERE sp.slug = ?
              AND sp.published = 1
              AND g.public = 1
              AND g.active = 1
              AND m.active = 1
            GROUP BY m.id
            ORDER BY m.id
            ''',
            (UPTIME_STATUS_SLUG,),
        ).fetchall()
    finally:
        connection.close()

    if not rows:
        raise RuntimeError(
            f'cap monitor publicat a la status page "{UPTIME_STATUS_SLUG}"')

    down = []
    pending = []
    maintenance = []
    up = 0
    for name, status in rows:
        if status == 1:
            up += 1
        elif status == 0:
            down.append(name)
        elif status == 3:
            maintenance.append(name)
        else:
            pending.append(name)
    return {
        'up': up,
        'total': len(rows),
        'down': down,
        'pending': pending,
        'maintenance': maintenance,
        'updated': int(time.time()),
    }


def write_json_atomic(path, payload):
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_name(path.name + '.tmp')
    tmp_path.write_text(json.dumps(payload, ensure_ascii=False))
    os.chmod(tmp_path, 0o644)
    os.replace(tmp_path, path)


def read_marker(path, boot_epoch):
    try:
        data = json.loads(path.read_text())
        state = str(data.get('state', 'none'))
        updated = int(float(data.get('updated', 0)))
    except (OSError, ValueError, TypeError):
        return {'state': 'none', 'updated': 0}
    # Un estat 'running' anterior a l'arrencada actual és una còpia que va
    # quedar interrompuda (tall de llum, reinici forçat): la marquem fallida.
    if state == 'running' and updated < boot_epoch:
        state = 'failed'
    return {'state': state, 'updated': updated}


def read_boot_time():
    try:
        uptime = float(Path('/proc/uptime').read_text().split()[0])
    except (OSError, ValueError, IndexError):
        uptime = 0.0
    return int(time.time() - uptime)


def cgroup_cpu_usec(container_ids):
    total = 0
    for container_id in container_ids:
        if not container_id:
            continue
        path = Path(
            '/sys/fs/cgroup/system.slice/'
            f'docker-{container_id}.scope/cpu.stat'
        )
        try:
            for line in path.read_text().splitlines():
                if line.startswith('usage_usec '):
                    total += int(line.split()[1])
                    break
        except (OSError, ValueError, IndexError):
            continue
    return total


def network_bytes():
    total = 0
    try:
        lines = Path('/proc/net/dev').read_text().splitlines()[2:]
    except OSError:
        return 0
    for line in lines:
        if ':' not in line:
            continue
        name, data = line.split(':', 1)
        if name.strip() == 'lo':
            continue
        fields = data.split()
        if len(fields) >= 10:
            try:
                # bytes rebuts + bytes enviats
                total += int(fields[0]) + int(fields[8])
            except ValueError:
                pass
    return total


def disk_bytes():
    total = 0
    try:
        lines = Path('/proc/diskstats').read_text().splitlines()
    except OSError:
        return 0
    for line in lines:
        parts = line.split()
        if len(parts) < 10 or not DISK_DEVICE_RE.match(parts[2]):
            continue
        try:
            # sectors llegits + sectors escrits (512 bytes per sector)
            total += (int(parts[5]) + int(parts[9])) * 512
        except ValueError:
            pass
    return total


class ActivityTracker:
    def __init__(self):
        self.prev_time = None
        self.prev_cpu = 0
        self.prev_net = 0
        self.prev_disk = 0
        self.above_since = None
        self.last_above = None
        self.active = False
        self.last_sample = {
            'activity': False,
            'container_cpu': 0.0,
            'network_bps': 0,
            'disk_bps': 0,
        }

    def sample(self, container_ids):
        now = time.monotonic()
        cpu_usec = cgroup_cpu_usec(container_ids)
        net_bytes = network_bytes()
        disk_bytes_total = disk_bytes()

        if self.prev_time is not None and now > self.prev_time:
            dt = now - self.prev_time
            cpu_pct = max(
                0.0,
                (cpu_usec - self.prev_cpu) / (dt * 1_000_000.0) * 100.0,
            )
            net_bps = max(0.0, (net_bytes - self.prev_net) / dt)
            disk_bps = max(0.0, (disk_bytes_total - self.prev_disk) / dt)

            above = (
                cpu_pct >= CONTAINER_CPU_THRESHOLD
                or net_bps >= NETWORK_THRESHOLD
                or disk_bps >= DISK_THRESHOLD
            )
            if above:
                self.last_above = now
                if self.above_since is None:
                    self.above_since = now
                if now - self.above_since >= ACTIVITY_WINDOW:
                    self.active = True
            else:
                self.above_since = None
                if (self.active and self.last_above is not None
                        and now - self.last_above >= ACTIVITY_CLEAR_AFTER):
                    self.active = False

            self.last_sample = {
                'activity': self.active,
                'container_cpu': round(cpu_pct, 1),
                'network_bps': int(net_bps),
                'disk_bps': int(disk_bps),
            }
        else:
            self.last_sample['activity'] = self.active

        self.prev_time = now
        self.prev_cpu = cpu_usec
        self.prev_net = net_bytes
        self.prev_disk = disk_bytes_total
        return dict(self.last_sample)


def main():
    expected = compose_services()
    expected_updated = time.monotonic()
    boot_epoch = read_boot_time()
    tracker = ActivityTracker()
    last_container_ids = []

    while True:
        containers = None
        try:
            if not expected or time.monotonic() - expected_updated >= COMPOSE_REFRESH:
                refreshed = compose_services()
                if refreshed:
                    expected = refreshed
                    expected_updated = time.monotonic()
            containers = docker_containers()
            if not expected:
                expected = sorted(containers)
            write_json_atomic(OUTPUT_PATH, build_status(expected, containers))
            last_container_ids = [
                container.get('id', '')
                for container in containers.values()
                if container.get('state') == 'running' and container.get('id')
            ]
        except Exception as error:  # el servei ha de continuar reintentant
            print(f'error docker: {error}', flush=True)

        try:
            write_json_atomic(
                MONITOR_OUTPUT_PATH, uptime_monitor_status())
        except Exception as error:
            print(f'error uptime-kuma: {error}', flush=True)

        try:
            metrics = tracker.sample(last_container_ids)
            now = int(time.time())
            mascot_status = {
                'updated': now,
                'activity': bool(metrics['activity']),
                'metrics': {
                    'container_cpu': metrics['container_cpu'],
                    'network_bps': metrics['network_bps'],
                    'disk_bps': metrics['disk_bps'],
                },
                'backup': read_marker(BACKUP_MARKER, boot_epoch),
                'offsite': read_marker(OFFSITE_MARKER, boot_epoch),
            }
            write_json_atomic(MASCOT_OUTPUT_PATH, mascot_status)
        except Exception as error:
            print(f'error mascot: {error}', flush=True)

        time.sleep(INTERVAL)


if __name__ == '__main__':
    main()
