#!/bin/sh
set -eu

LAN_CIDR="${LAN_CIDR:-192.0.2.10/24}"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

# Renderitza exports amb la xarxa local permesa i l'anonuid/anongid
sed -e "s|__LAN_CIDR__|${LAN_CIDR}|g" \
    -e "s|__PUID__|${PUID}|g" \
    -e "s|__PGID__|${PGID}|g" \
    /etc/exports.template > /etc/exports

mkdir -p /run/rpcbind /run/sendsigs.omit.d /run/mountd \
    /var/lib/nfs/rpc_pipefs /var/lib/nfs/sm /var/lib/nfs/sm.bak \
    /var/lib/nfs/v4recovery /var/lib/nfs/statd/sm /var/lib/nfs/statd/sm.bak \
    /proc/fs/nfsd
chown -R rpc:rpc /run/rpcbind /run/sendsigs.omit.d /var/lib/nfs 2>/dev/null || true

# Pseudo-filesystems del kernel NFS (cal contenidor privilegiat)
mountpoint -q /var/lib/nfs/rpc_pipefs || mount -t rpc_pipefs sunrpc /var/lib/nfs/rpc_pipefs
mountpoint -q /proc/fs/nfsd || mount -t nfsd nfsd /proc/fs/nfsd

# rpcbind/mountd per a NFSv3/v4; el trànsit extern el filtra UFW a l'host
rpcbind -w >/dev/null 2>&1 || true

# Publica les exportacions i arrenca els fils del kernel nfsd
exportfs -ra
rpc.nfsd 8 >/dev/null

echo "NFS exportat: /srv/nas (NFSv4, LAN=${LAN_CIDR})"
exec rpc.mountd --foreground --no-nfs-version 2
