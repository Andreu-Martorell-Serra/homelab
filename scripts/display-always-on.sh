#!/usr/bin/env bash

# Manté la pantalla local de la Raspberry Pi sempre encesa (sense blanking,
# DPMS ni estalvi d'energia). La persistència entre arrencades es configura
# amb consoleblank=0 al cmdline i amb la resta de mesures d'aquest mateix
# desplegament.
set -euo pipefail

# Framebuffers: 0 = FB_BLANK_UNBLANK
shopt -s nullglob
for fb in /sys/class/graphics/fb*/blank; do
    if [[ -w "$fb" ]]; then
        echo 0 > "$fb" 2>/dev/null || true
    fi
done

# Consola virtual tty1: blanking, powerdown i powersave desactivats
if command -v setterm >/dev/null 2>&1 && [[ -c /dev/tty1 ]]; then
    TERM=linux setterm --blank 0 --powerdown 0 --powersave off \
        < /dev/tty1 > /dev/tty1 2>/dev/null || true
fi
