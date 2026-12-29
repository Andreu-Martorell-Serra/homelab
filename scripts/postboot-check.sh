#!/usr/bin/env bash

# Comprovació única després d'un reinici: estat de systemd, serveis crítics i
# perfil Pironman aplicat (dia/nit, ventilador de CPU al mínim, ventiladors de
# caixa en marxa de dia, RGB blau viu fix i LEDs de placa).
set -u

LOG=/var/log/homelab-postboot-check.log
failures=0

log() {
    printf '%s\n' "$*" | tee -a "$LOG"
}

{
    log "=== Homelab post-boot check: $(date -Is) ==="
    log "uptime: $(uptime -p 2>/dev/null || true)"

    system_state="$(systemctl is-system-running 2>&1 || true)"
    log "systemd state: $system_state"
    if [[ "$system_state" != "running" && "$system_state" != "starting" ]]; then
        log "ERROR: systemd no està en estat 'running' (o 'starting' durant la comprovació)"
        ((failures++))
    fi

    failed_units="$(systemctl --failed --no-legend --plain 2>/dev/null || true)"
    if [[ -n "$failed_units" ]]; then
        log "ERROR: hi ha unitats fallides:"
        log "$failed_units"
        ((failures++))
    else
        log "systemctl --failed: cap unitat fallida"
    fi

    critical_units=(
        pironman5.service
        homelab-pironman-profile.timer
        homelab-display-always-on.service
        homelab-oled-services.service
        ssh.service
        NetworkManager.service
        docker.service
        containerd.service
        fail2ban.service
        influxdb.service
        cron.service
        avahi-daemon.service
        bluetooth.service
        smartmontools.service
        wpa_supplicant.service
        ufw.service
        homelab-firewall.service
    )
    for unit in "${critical_units[@]}"; do
        state="$(systemctl is-active "$unit" 2>&1 || true)"
        log "$unit: $state"
        if [[ "$state" != "active" ]]; then
            log "ERROR: unitat crítica no activa: $unit ($state)"
            ((failures++))
        fi
    done

    log "--- Enabled service units ---"
    while read -r unit; do
        [[ -n "$unit" ]] || continue
        state="$(systemctl is-active "$unit" 2>&1 || true)"
        log "$unit: $state"
    done < <(systemctl list-unit-files --state=enabled --type=service --no-legend 2>/dev/null | awk '{print $1}')

    log "--- Enabled timers ---"
    while read -r unit; do
        [[ -n "$unit" ]] || continue
        state="$(systemctl is-active "$unit" 2>&1 || true)"
        log "$unit: $state"
    done < <(systemctl list-unit-files --state=enabled --type=timer --no-legend 2>/dev/null | awk '{print $1}')

    log "--- Pironman config ---"
    config_summary="$(pironman5 -c 2>/dev/null | grep -E '"(oled_enable|rgb_enable|rgb_color|rgb_brightness|rgb_style|rgb_speed|gpio_fan_pin|gpio_fan_mode)"' || true)"
    log "$config_summary"
    if ! grep -q '"rgb_style": "solid"' <<<"$config_summary" ||
       ! grep -q '"rgb_color": "0a1aff"' <<<"$config_summary"; then
        log "ERROR: els LEDs WS2812 no estan configurats en blau viu fix (solid, 0a1aff)"
        ((failures++))
    fi

    log "--- OLED / pàgines personalitzades ---"
    oled_pages="$(python3 - <<'PY'
import json
with open('/opt/pironman5/config.json') as f:
    print(','.join(json.load(f)['system'].get('oled_pages', [])))
PY
)"
    log "oled_pages: $oled_pages"
    for page in mix disk clock services mascot; do
        if [[ ",$oled_pages," != *",$page,"* ]]; then
            log "ERROR: falta la pàgina OLED '$page' a oled_pages ($oled_pages)"
            ((failures++))
        fi
    done
    if [[ -r /run/homelab/docker-status.json ]]; then
        log "docker-status: $(cat /run/homelab/docker-status.json 2>/dev/null || true)"
    else
        log "ERROR: no es pot llegir /run/homelab/docker-status.json"
        ((failures++))
    fi
    if [[ -r /run/homelab/monitor-status.json ]]; then
        log "monitor-status: $(cat /run/homelab/monitor-status.json 2>/dev/null || true)"
        if ! python3 - <<'PY'
import json, sys, time
try:
    with open('/run/homelab/monitor-status.json') as f:
        status = json.load(f)
    age = time.time() - float(status['updated'])
    total = int(status['total'])
    up = int(status['up'])
    assert total > 0, 'cap monitor publicat'
    assert 0 <= up <= total, f'up={up} total={total}'
    assert 0 <= age <= 60, f'estat de fa {age:.0f} s'
except Exception as error:
    print(f'ERROR: monitor-status.json no és vàlid o està caducat: {error}')
    sys.exit(1)
PY
        then
            ((failures++))
        fi
    else
        log "ERROR: no es pot llegir /run/homelab/monitor-status.json"
        ((failures++))
    fi
    if [[ -r /run/homelab/mascot-status.json ]]; then
        log "mascot-status: $(cat /run/homelab/mascot-status.json 2>/dev/null || true)"
        if ! python3 - <<'PY'
import json, sys, time
try:
    with open('/run/homelab/mascot-status.json') as f:
        status = json.load(f)
    age = time.time() - float(status['updated'])
    assert 'activity' in status and 'backup' in status and 'offsite' in status
    assert 0 <= age <= 60, f'estat de fa {age:.0f} s'
except Exception as error:
    print(f'ERROR: mascot-status.json no és vàlid o està caducat: {error}')
    sys.exit(1)
PY
        then
            ((failures++))
        fi
    else
        log "ERROR: no es pot llegir /run/homelab/mascot-status.json"
        ((failures++))
    fi

    log "--- Fans / LEDs / pins ---"
    temp="$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo '?')"
    log "temp_mC: $temp"
    for dev in /sys/class/thermal/cooling_device*; do
        [[ -d "$dev" ]] || continue
        log "$(basename "$dev") type=$(cat "$dev/type" 2>/dev/null) cur=$(cat "$dev/cur_state" 2>/dev/null) max=$(cat "$dev/max_state" 2>/dev/null)"
    done
    for f in /sys/devices/platform/cooling_fan/hwmon/hwmon*/pwm1 \
             /sys/devices/platform/cooling_fan/hwmon/hwmon*/fan1_input; do
        [[ -f "$f" ]] && log "$(basename "$f"): $(cat "$f" 2>/dev/null)"
    done
    for pin in 6 45; do
        log "gpio$pin: $(pinctrl get "$pin" 2>&1 || true)"
    done
    for led in ACT PWR; do
        if [[ -d "/sys/class/leds/$led" ]]; then
            log "LED $led: brightness=$(cat "/sys/class/leds/$led/brightness" 2>/dev/null) trigger=$(grep -o '\[[^]]*\]' "/sys/class/leds/$led/trigger" 2>/dev/null || true)"
        fi
    done

    profile_result="$(systemctl show -p Result --value homelab-pironman-profile.service 2>/dev/null || true)"
    log "homelab-pironman-profile.service result: ${profile_result:-unknown}"
    if [[ "$profile_result" != "success" ]]; then
        log "ERROR: l'última execució del perfil Pironman no ha estat correcta"
        ((failures++))
    fi

    hour="$(date +%H)"; hour="$((10#$hour))"
    if (( hour >= 21 || hour < 10 )); then
        log "franja: nit"
    else
        log "franja: dia"
        cooling_cur="$(for dev in /sys/class/thermal/cooling_device*; do
            [[ "$(cat "$dev/type" 2>/dev/null || true)" == "pwm-fan" ]] && cat "$dev/cur_state" 2>/dev/null && break
        done)"
        pwm_val="$(cat /sys/devices/platform/cooling_fan/hwmon/hwmon*/pwm1 2>/dev/null | head -n1)"
        rpm_val="$(cat /sys/devices/platform/cooling_fan/hwmon/hwmon*/fan1_input 2>/dev/null | head -n1)"
        gpio6_line="$(pinctrl get 6 2>&1 || true)"
        act_b="$(cat /sys/class/leds/ACT/brightness 2>/dev/null || echo 0)"
        pwr_b="$(cat /sys/class/leds/PWR/brightness 2>/dev/null || echo 0)"
        log "LEDs dia: ACT=$act_b PWR=$pwr_b"
        if [[ "${cooling_cur:-0}" -lt 1 || "${pwm_val:-0}" -le 0 || "${rpm_val:-0}" -le 0 ]]; then
            log "ERROR: de dia el ventilador de CPU no està al mínim (cur=${cooling_cur:-?} pwm=${pwm_val:-?} rpm=${rpm_val:-?})"
            ((failures++))
        fi
        if [[ "$gpio6_line" != *" op dh "* && "$gpio6_line" != *" op dh"* ]]; then
            log "ERROR: de dia el GPIO6 dels ventiladors de caixa ha d'estar alt (ventiladors en marxa)"
            ((failures++))
        fi
        if [[ "${act_b:-0}" -le 0 || "${pwr_b:-0}" -ne 0 ]]; then
            log "ERROR: de dia el LED verd ACT ha d'estar encès i el vermell PWR apagat"
            ((failures++))
        fi
    fi

    log "RESULTAT: $([[ $failures -eq 0 ]] && echo OK || echo "FALLIDA ($failures errors)")"
} 2>&1

# Aquesta comprovació només s'executa un cop després del reinici programat.
rm -f /etc/homelab-postboot-check.pending
systemctl disable homelab-postboot-check.service >/dev/null 2>&1 || true
exit "$failures"
