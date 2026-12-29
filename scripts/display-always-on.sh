#!/usr/bin/env bash

# Gestiona la pantalla local de la Raspberry Pi segons el perfil dia/nit.
#   on   -> pantalla encesa (DPMS On, sense blanking ni estalvi d'energia)
#   off  -> pantalla apagada (DPMS Off i consola en blanc)
#   auto -> decideix segons l'horari del perfil Pironman (defecte)
#
# L'horari és el mateix que el de les llums de la caixa: dia 10:00-21:00 i nit
# 21:00-10:00. La persistència de consoleblank=0 i de logind es configura amb
# apply-display-always-on.sh.
set -euo pipefail

mode="${1:-auto}"

if [[ "$mode" == "auto" ]]; then
    hour="$(date +%H)"
    hour="$((10#$hour))"
    if (( hour >= 21 || hour < 10 )); then
        mode=off
    else
        mode=on
    fi
fi

case "$mode" in
    on|off) ;;
    *)
        echo "Ús: $0 [on|off|auto]" >&2
        exit 2
        ;;
esac

# Connectors DRM/HDMI: DPMS On/Off (si hi ha pantalla connectada).
if [[ -x /usr/local/bin/homelab-display-power ]]; then
    /usr/local/bin/homelab-display-power "$mode" 2>/dev/null || true
fi

shopt -s nullglob

if [[ "$mode" == "on" ]]; then
    # Framebuffers: 0 = FB_BLANK_UNBLANK
    for fb in /sys/class/graphics/fb*/blank; do
        if [[ -w "$fb" ]]; then
            echo 0 > "$fb" 2>/dev/null || true
        fi
    done

    # Consola virtual tty1: desactiva blanking/powerdown i treu el blanc.
    if command -v setterm >/dev/null 2>&1 && [[ -c /dev/tty1 ]]; then
        TERM=linux setterm --blank poke --powerdown 0 --powersave off \
            < /dev/tty1 > /dev/tty1 2>/dev/null || true
        TERM=linux setterm --blank 0 \
            < /dev/tty1 > /dev/tty1 2>/dev/null || true
    fi
else
    # Consola virtual tty1: força el blanc immediatament.
    if command -v setterm >/dev/null 2>&1 && [[ -c /dev/tty1 ]]; then
        TERM=linux setterm --blank force \
            < /dev/tty1 > /dev/tty1 2>/dev/null || true
    fi

    # Framebuffers: 1 = FB_BLANK_NORMAL (si n'hi ha)
    for fb in /sys/class/graphics/fb*/blank; do
        if [[ -w "$fb" ]]; then
            echo 1 > "$fb" 2>/dev/null || true
        fi
    done
fi
