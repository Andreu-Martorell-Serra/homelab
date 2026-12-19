#!/bin/sh
set -eu

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
LAN_CIDR="${LAN_CIDR:-192.0.2.10/24}"

# Crea el grup i usuari 'nas' amb l'UID/GID de l'host (idempotent)
getent group nas >/dev/null 2>&1 || groupadd -o -g "$PGID" nas
getent passwd nas >/dev/null 2>&1 || \
    useradd -o -u "$PUID" -g "$PGID" -M -d /srv/nas -s /usr/sbin/nologin nas

mkdir -p /run/samba /var/log/samba /var/lib/samba/private /var/lib/samba/usershares

# Renderitza la plantilla amb la xarxa local permesa
sed "s|__LAN_CIDR__|${LAN_CIDR}|g" \
    /etc/samba/smb.conf.template > /etc/samba/smb.conf

# Valida la configuració abans d'arrencar
testparm -s /etc/samba/smb.conf >/dev/null

exec smbd --foreground --no-process-group --debug-stdout
