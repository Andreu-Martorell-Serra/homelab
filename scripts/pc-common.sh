pc_load_environment() {
    PC_ENV_FILE="${PC_ENV_FILE:-/etc/homelab/pc.env}"
    if [[ ! -r "$PC_ENV_FILE" ]]; then
        printf 'ERROR: no es pot llegir la configuració %s\n' "$PC_ENV_FILE" >&2
        return 1
    fi
    set -a
    . "$PC_ENV_FILE"
    set +a
    PC_HOST="${PC_HOST:-}"
    PC_PORT="${PC_PORT:-}"
    PC_MAC="${PC_MAC:-}"
    PC_SSH_ALIAS="${PC_SSH_ALIAS:-}"
    PC_RUN_LOG="${PC_RUN_LOG:-}"
}

pc_validate_environment() {
    [[ "$PC_HOST" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || {
        printf 'ERROR: PC_HOST no és vàlid\n' >&2
        return 1
    }
    [[ "$PC_PORT" =~ ^[0-9]+$ ]] && (( PC_PORT >= 1 && PC_PORT <= 65535 )) || {
        printf 'ERROR: PC_PORT ha de ser un port entre 1 i 65535\n' >&2
        return 1
    }
    [[ "$PC_MAC" =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]] || {
        printf 'ERROR: PC_MAC ha de ser una adreça MAC vàlida\n' >&2
        return 1
    }
    [[ "$PC_SSH_ALIAS" =~ ^[A-Za-z0-9][A-Za-z0-9_.@-]*$ ]] || {
        printf 'ERROR: PC_SSH_ALIAS no és vàlid\n' >&2
        return 1
    }
    [[ "$PC_RUN_LOG" == /* ]] || {
        printf 'ERROR: PC_RUN_LOG ha de ser una ruta absoluta\n' >&2
        return 1
    }
    command -v python3 >/dev/null 2>&1 || {
        printf 'ERROR: cal instal·lar python3 per comprovar la xarxa i enviar WoL\n' >&2
        return 1
    }
}

pc_host_is_private() {
    python3 -c 'import ipaddress,socket,sys
try:
    addresses = {ipaddress.ip_address(item[4][0].split("%")[0]) for item in socket.getaddrinfo(sys.argv[1], None)}
except OSError:
    sys.exit(1)
sys.exit(0 if addresses and all(address.is_private and not address.is_loopback and not address.is_link_local and not address.is_multicast and not address.is_unspecified for address in addresses) else 1)' "$PC_HOST"
}

pc_is_reachable() {
    pc_host_is_private >/dev/null 2>&1 || return 1
    python3 -c 'import socket,sys
try:
    with socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=2):
        sys.exit(0)
except OSError:
    sys.exit(1)' "$PC_HOST" "$PC_PORT" >/dev/null 2>&1
}

pc_log() {
    local timestamp
    timestamp="$(date -Is)"
    printf '%s %s\n' "$timestamp" "$*" | tee -a "$PC_RUN_LOG"
}
