#!/usr/bin/env bash

set -euo pipefail

temperature_file=/sys/class/thermal/thermal_zone0/temp
[[ -r "$temperature_file" ]] || exit 1

temperature_milli="$(cat "$temperature_file")"
temperature_c="$((temperature_milli / 1000))"
hour="$(date +%H)"
hour="$((10#$hour))"

is_night=0
if (( hour >= 21 || hour < 10)); then
    is_night=1
fi

# At or above the safety threshold, use the more active fan profile regardless
# of time. The Raspberry Pi OS thermal governor remains authoritative for PWM.
if (( temperature_c >= 65)); then
    if (( is_night == 1)); then
        desired_fan_mode=1
        desired_rgb_enable=false
    else
        desired_fan_mode=1
        desired_rgb_enable=true
    fi
elif (( is_night == 1)); then
    desired_fan_mode=4
    desired_rgb_enable=false
else
    desired_fan_mode=1
    desired_rgb_enable=true
fi

config_state="$(python3 - <<PY
import json
with open("/opt/pironman5/config.json") as f:
    system = json.load(f)["system"]
print(
    system.get("gpio_fan_mode"),
    str(system.get("rgb_enable")).lower(),
    system.get("rgb_brightness"),
    system.get("rgb_style"),
    str(system.get("oled_enable")).lower(),
    system.get("oled_sleep_timeout"),
)
PY
)"

read -r current_fan_mode current_rgb_enable current_rgb_brightness current_rgb_style current_oled_enable current_oled_sleep_timeout <<<"$config_state"

needs_update=0
if [[ "$current_fan_mode" != "$desired_fan_mode" ||
      "$current_rgb_enable" != "$desired_rgb_enable" ||
      "$current_oled_enable" != "true" ||
      "$current_oled_sleep_timeout" != "0" ]]; then
    needs_update=1
fi
if [[ "$desired_rgb_enable" == "true" &&
      ( "$current_rgb_brightness" != "100" || "$current_rgb_style" != "breathing" ) ]]; then
    needs_update=1
fi

if (( needs_update == 1)); then
    if [[ "$desired_rgb_enable" == "true" ]]; then
        pironman5 -gm "$desired_fan_mode" -re true -rb 100 -rs breathing -oe true -os 0
    else
        pironman5 -gm "$desired_fan_mode" -re false -oe true -os 0
    fi
fi
