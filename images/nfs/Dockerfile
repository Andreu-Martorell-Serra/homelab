# Servidor NFSv4 per a arm64 (Raspberry Pi OS 64-bit), basat en nfs-kernel-server.
# Requereix contenidor privilegiat + host network + mòdul nfsd carregat a l'host.
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        nfs-kernel-server nfs-common rpcbind tini procps \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/exports

COPY exports.template /etc/exports.template
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

EXPOSE 2049/tcp

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
