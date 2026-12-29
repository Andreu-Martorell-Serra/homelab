#!/usr/bin/env bash
# Publica de forma atòmica l'estat de les còpies de seguretat perquè el
# daemon homelab-oled-services l'exporti a la pàgina OLED del moix.
# Els fitxers viuen a /var/lib/homelab perquè un backup fallit es mantingui
# fins al pròxim backup correcte, fins i tot després d'un reinici.

write_homelab_marker() {
    local path="$1"
    local state="$2"
    local now tmp

    now="$(date +%s)"
    install -d -m 700 "$(dirname "$path")" 2>/dev/null || return 0
    tmp="${path}.tmp.$$"
    if ! printf '{"state":"%s","updated":%s}\n' "$state" "$now" > "$tmp" 2>/dev/null; then
        rm -f "$tmp" 2>/dev/null || true
        return 0
    fi
    chmod 644 "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$path" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
    return 0
}
