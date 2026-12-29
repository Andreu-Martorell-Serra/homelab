#!/usr/bin/env bash

# Perfil diari de la caixa Pironman 5.
#   Dia  (10:00-21:00): LEDs WS2812 de la placa en blau viu fix, pantalla
#                       OLED i pantalla local enceses, LEDs ACT/PWR de la
#                       placa encesos, ventilador de CPU al mínim, ventiladors
#                       de caixa en marxa (GPIO6 alt) i govern tèrmic normal.
#   Nit  (21:00-10:00): LEDs WS2812 apagats, pantalles OLED i local apagades,
#                       LEDs ACT/PWR apagats, ventilador de CPU aturat i
#                       ventiladors de caixa aturats.
#   Els ventiladors de caixa (GPIO6) només tenen marxa/aturada (no PWM). De
#   dia es mantenen en marxa; de nit s'engeguen si la temperatura arriba a
#   60 °C i es mantenen fins que baixa de 55 °C. Els seus LEDs RGB no
#   controlables també s'encenen quan giren.
set -euo pipefail

config_path=/opt/pironman5/config.json
[[ -r "$config_path" ]] || exit 1

case_fans_marker=/run/homelab-pironman-case-fans
fan_on_temp=60000   # mil·ligraus Celsius (60 °C)
fan_off_temp=55000  # mil·ligraus Celsius (55 °C)

hour="$(date +%H)"
hour="$((10#$hour))"

# HOMELAB_PIRONMAN_PERIOD=day|night i HOMELAB_PIRONMAN_TEMP_RAW només per a
# proves manuals.
force_period="${HOMELAB_PIRONMAN_PERIOD:-}"
is_night=0
if [[ "$force_period" == "night" ]]; then
    is_night=1
elif [[ "$force_period" == "day" ]]; then
    is_night=0
elif (( hour >= 21 || hour < 10 )); then
    is_night=1
fi

if [[ -n "${HOMELAB_PIRONMAN_TEMP_RAW:-}" ]]; then
    temp_raw="$HOMELAB_PIRONMAN_TEMP_RAW"
else
    temp_raw="$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null || echo 0)"
fi
temp_raw="${temp_raw%%.*}"

# Estat dels ventiladors de caixa (GPIO6): de dia sempre en marxa. De nit,
# només en emergència tèrmica: s'engeguen a 60 °C i es mantenen fins que
# baixen de 55 °C (histèresi per evitar oscil·lacions).
case_fans_active=0
if (( temp_raw >= fan_on_temp )); then
    case_fans_active=1
    touch "$case_fans_marker"
elif [[ -f "$case_fans_marker" ]] && (( temp_raw > fan_off_temp )); then
    case_fans_active=1
else
    rm -f "$case_fans_marker"
fi
if (( is_night == 0 )); then
    case_fans_active=1
fi
rm -f /run/homelab-pironman-night-fans

# Pironman controla sempre un GPIO inactiu (27) perquè no toqui el GPIO6 dels
# ventiladors de caixa; el perfil controla directament el GPIO6 i el PWM del
# ventilador de CPU. Així s'eviten els canvis de pin en calent i el RGB dels
# ventiladors de caixa queda apagat mentre estan aturats.
desired_fan_mode=1
desired_fan_pin=27
desired_rgb_enable=false
desired_oled_enable=false
if (( is_night == 0 )); then
    desired_rgb_enable=true
    desired_oled_enable=true
fi

config_state="$(python3 - <<PY
import json
with open("$config_path") as f:
    system = json.load(f)["system"]
print(
    system.get("gpio_fan_mode"),
    system.get("gpio_fan_pin"),
    str(system.get("rgb_enable")).lower(),
    system.get("rgb_brightness"),
    str(system.get("rgb_color", "")).lstrip("#").lower(),
    system.get("rgb_style"),
    system.get("rgb_speed"),
    str(system.get("oled_enable")).lower(),
    system.get("oled_sleep_timeout"),
)
PY
)"

read -r current_fan_mode current_fan_pin current_rgb_enable \
    current_rgb_brightness current_rgb_color current_rgb_style \
    current_rgb_speed current_oled_enable current_oled_sleep_timeout \
    <<<"$config_state"

needs_update=0
if [[ "$current_fan_mode" != "$desired_fan_mode" ||
      "$current_fan_pin" != "$desired_fan_pin" ||
      "$current_rgb_enable" != "$desired_rgb_enable" ||
      "$current_oled_enable" != "$desired_oled_enable" ||
      "$current_oled_sleep_timeout" != "0" ||
      "$current_rgb_brightness" != "100" ||
      "$current_rgb_color" != "0a1aff" ||
      "$current_rgb_style" != "solid" ||
      "$current_rgb_speed" != "50" ]]; then
    needs_update=1
fi

if (( needs_update == 1)); then
    if [[ "$desired_rgb_enable" == "true" ]]; then
        pironman5 -gm "$desired_fan_mode" -gp "$desired_fan_pin" \
            -re true -rc 0a1aff -rb 100 -rs solid -rp 50 \
            -oe true -os 0 >/dev/null
    else
        pironman5 -gm "$desired_fan_mode" -gp "$desired_fan_pin" \
            -re false -oe false -os 0 >/dev/null
    fi
    # Pironman aplica el canvi de config al seu bucle (1 s); esperem perquè
    # hagi alliberat/recladat el GPIO del ventilador abans de tocar-lo.
    sleep 2
fi

# Control físic dels ventiladors.
#   - GPIO6 alt posa en marxa els ventiladors de caixa (i els seus LEDs RGB no
#     controlables); baix els atura. No tenen control de velocitat, així que
#     en marxa giren sempre al mínim possible. De dia estan sempre en marxa;
#     de nit només en emergència tèrmica.
#   - El pin PWM del ventilador de CPU (GPIO45) és actiu en baix: per aturar-lo
#     es força sortida alta (op dh); per deixar-lo funcionar es restaura la
#     funció PWM (a0). De dia o en emergència s'assegura l'estat tèrmic mínim
#     (nivell 1, PWM 75/255); el govern tèrmic del kernel el pot apujar segons
#     la temperatura.
cooling_device=""
for dev in /sys/class/thermal/cooling_device*; do
    if [[ "$(cat "$dev/type" 2>/dev/null || true)" == "pwm-fan" ]]; then
        cooling_device="$dev"
        break
    fi
done

if (( case_fans_active == 1 )); then
    if ! pinctrl get 6 2>/dev/null | grep -Eq '^[[:space:]]*6:.*op.*dh'; then
        pinctrl set 6 op dh >/dev/null 2>&1 || true
    fi
else
    if ! pinctrl get 6 2>/dev/null | grep -Eq '^[[:space:]]*6:.*op.*dl'; then
        pinctrl set 6 op dl >/dev/null 2>&1 || true
    fi
    pinctrl set 6 op dl >/dev/null 2>&1 || true
fi

if (( is_night == 1 && case_fans_active == 0 )); then
    if ! pinctrl get 45 2>/dev/null | grep -Eq '^[[:space:]]*45:.*op.*dh'; then
        pinctrl set 45 op dh >/dev/null 2>&1 || true
    fi
else
    if ! pinctrl get 45 2>/dev/null | grep -Eq '^[[:space:]]*45:.*a0'; then
        pinctrl set 45 a0 >/dev/null 2>&1 || true
    fi
    if [[ -n "$cooling_device" && -w "$cooling_device/cur_state" ]]; then
        current_cooling_state="$(cat "$cooling_device/cur_state" 2>/dev/null || echo 0)"
        if (( current_cooling_state < 1 )); then
            echo 1 > "$cooling_device/cur_state" 2>/dev/null || true
        fi
    fi
fi

if (( is_night == 0 )); then
    /usr/local/bin/homelab-display-always-on on || true
else
    /usr/local/bin/homelab-display-always-on off || true
fi

# LEDs de la placa: ACT és el verd i PWR el vermell. De dia es deixa el verd
# encès i el vermell apagat (perquè la placa es vegi verda, no vermella); de
# nit tots dos queden apagats.
set_led() {
    local name="$1" want="$2"
    local base="/sys/class/leds/$name"
    [[ -d "$base" ]] || return 0
    if ! grep -q '\[none\]' "$base/trigger" 2>/dev/null; then
        echo none > "$base/trigger" 2>/dev/null || true
    fi
    if [[ "$(cat "$base/brightness" 2>/dev/null || true)" != "$want" ]]; then
        echo "$want" > "$base/brightness" 2>/dev/null || true
    fi
}

led_state=0
if (( is_night == 0 )); then
    led_state=1
fi
set_led ACT "$led_state"
set_led PWR 0
