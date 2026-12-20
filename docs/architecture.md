# Arquitectura lògica i decisions de disseny

## 1. Flux multidomini

```text
Client (navegador) ──HTTPS──► Router :443 ──► Caddy (container)
                                              │
                 Host header + SNI ───────────┤
                                              ├─ barcodes.example.com   → barcodes:8080
                                              ├─ drawings.example.com   → drawings-app:8080
                                              ├─ serrasport.example.com → serrasport:80 (si s'aprova)
                                              ├─ captionit.example.com  → web / postgrest:3000 / sse:3001
                                              ├─ files.example.com      → filebrowser:8080
                                              ├─ home.example.com       → homepage:3000 (basic_auth)
                                              ├─ uptime.example.com     → uptime-kuma:3001 (basic_auth)
                                              ├─ adguard.example.com    → adguard:3000 (només LAN)
                                              └─ cliente.com            → apache-cliente:80

Client (SMB/NFS, només LAN) ──► Samba :445 / NFS :2049 ──► /srv/nas (NVMe)
Client (DNS, només LAN)     ──► AdGuard :53 (LAN_IP) ──► upstream DNS (dns_egress)
```

### Tipus de domini suportats

1. **Domini propi** (`example.com`): registres DNS `A` (IP pública) o `CNAME`
   cap a un DDNS. Un bloc de lloc Caddy per subdomini/servei. Certificat
   Let's Encrypt obtingut automàticament per HTTP-01 (cal port 80 obert).
2. **DDNS gratuït** (`algo.dedyn.io`, `algo.duckdns.org`): el DNS apunta a la
   IP pública; `scripts/ddns-update.sh` + timer systemd actualitzen el registre
   quan canvia la IP. Caddy emet i renova el certificat igualment per HTTP-01.
3. **Dominis de clients**: el client crea un `A` (o `CNAME`) del seu domini cap
   a la teva IP pública (o cap al teu DDNS); tu crees un fitxer a
   `proxy/sites/` amb el domini i l'upstream del contenidor del client i
   recarregues Caddy. Cada domini rep el seu propi certificat. Vegeu
   `docs/new-client-domain.md`.

Per a comoditat, els noms dels serveis propis són variables a `.env`
(`BARCODES_DOMAIN`, `DRAWINGS_DOMAIN`, `FILES_DOMAIN`, `SERRASPORT_DOMAIN`,
`CAPTIONIT_DOMAIN`, `HOMEPAGE_DOMAIN`, `UPTIME_KUMA_DOMAIN`, `ADGUARD_DOMAIN`)
i el `Caddyfile` les interpola amb `{$VAR}`; `SERRASPORT_DOMAIN` només es
configura si el client aprova l'app. Els dominis de clients es poden escriure
directament al seu fitxer `.caddy`.

### TLS / ACME

- Caddy escolta 80/tcp i 443/tcp + 443/udp (HTTP/3) i redirigeix HTTP→HTTPS.
- Cada bloc de lloc demana el seu certificat Let's Encrypt per HTTP-01; els
  certificats es guarden a `${STATE_DIR}/caddy/data` (persistent, inclòs a
  restic) i es renoven automàticament (Caddy gestiona la renovació ~30 dies
  abans de caducar).
- Renovació i altes: `docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile`
  (l'admin API local de Caddy no està publicat fora del contenidor).
- Si més endavant necessites wildcard (`*.example.com`) o domini amb DNS que no
  pugui rebre HTTP-01, caldrà una imatge de Caddy amb el mòdul DNS del
  proveïdor (DNS-01). La base actual no ho requereix.

### CGNAT / IPv4 dinàmica

- **IPv4 pública (cas actual)**: port forward al router de 80/tcp, 443/tcp i
  443/udp cap a la IP fixa de la Pi. Si la IPv4 és dinàmica, activa el timer
  DDNS (`systemd/homelab-ddns.timer`) i posa els registres `A`/`CNAME` apuntant
  al nom DDNS.
- **CGNAT amb IPv6 pública** (alternativa futura): publica `AAAA` al DDNS i obre
  només IPv6 al router; Let's Encrypt pot validar per IPv6 si el port 80 hi és
  accessible. Si no hi ha IPv6 entrant, caldrà túnel.
- **CGNAT sense IPv6 entrant** (alternativa futura): Cloudflare Tunnel
  (`cloudflared`, gratuït; el dimoni és OSS) o una VPN (WireGuard/Tailscale
  free tier). En aquest cas Caddy pot continuar fent de proxy intern i el túnel
  publica només els hostnames necessaris. No és la configuració base.

## 2. Xarxes Docker i aïllament

| Xarxa | `internal` | Contingut | Per què |
| --- | --- | --- | --- |
| `edge` | sí | Caddy + serveis publicats | Ingress només des de Caddy; sense sortida a Internet per als serveis |
| `egress` | no | Només Caddy | ACME, OCSP, resolució DNS de Let's Encrypt |
| `drawings_backend` | sí | `drawings-app` + `drawings-mysql` | BD inaccessible des de `edge` |
| `captionit_backend` | sí | `captionit-db` + `captionit-postgrest` + `captionit-sse` | PostgreSQL de CaptionIt inaccessible des de `edge` |
| `monitoring` | no | `uptime-kuma` + `homepage` | Sortida per a alertes i comprovacions HTTPS públiques |
| `dns_egress` | no | Només `adguard` | AdGuard consulta resolvers upstream |
| `socket_proxy` | sí | `homepage` + `docker-socket-proxy` | Socket Docker en només lectura, aïllat de `edge` |
| `apache_backend` | sí | Plantilla Apache/PHP + BD opcional | Aïllament per projecte |
| `tomcat_backend` | sí | Plantilla Tomcat + BD opcional | Aïllament per projecte |

Regles d'or:

- Cap servei de projecte no publica `ports:` a l'host. Només Caddy (80/443) i
  AdGuard (`53/tcp` i `53/udp` enllaçats a `${LAN_IP}`, mai el 3000).
- Cap base de dades no es connecta a `edge` (MySQL de DRAWINGS, PostgreSQL de
  CaptionIt).
- Cada client/projecte nou té el seu propi fitxer Compose i la seva pròpia
  xarxa interna (`<client>_backend`), el seu propi volum/estat i límits de
  memòria/PID separats.
- Tots els serveis: `cap_drop: [ALL]` (+ capacitats mínimes), `no-new-privileges`,
  `pids_limit`, `mem_limit`, i `read_only` quan l'aplicació ho permet.
- No es fan servir imatges `:latest` sense fixar; reviseu i fixeu digest/tag
  abans de producció.

> **Caveat UFW + Docker**: Docker afegeix regles DNAT/iptables pròpies que
> poden ignorar UFW per als ports publicats amb `ports:`. Per això els únics
> ports publicats són Caddy (80/443) i AdGuard 53 a `${LAN_IP}`. A més,
> `scripts/apply-docker-user.sh` crea la cadena `HOMELAB-DOCKER-USER` dins
> `DOCKER-USER` (permet `RELATED,ESTABLISHED` i `LAN_CIDR` → 53 tcp/udp per
> `LAN_IFACE`, i descarta la resta cap a 53) i `systemd/homelab-firewall.service`
> la reaplica a cada arrencada després de Docker. Vegeu `security/ufw/README.md`.

## 3. Disc i RAM

### NVMe 1 TB (OS + Docker + NAS)

Layout LVM recomanat (destructiu; vegeu `scripts/00-partition-nvme.sh`):

```text
/dev/nvme0n1
├─ p1  512M  vfat  /boot/firmware
└─ p2  resta LVM  vg0
   ├─ lv_root    64G  ext4  /
   ├─ lv_docker 128G  ext4  /var/lib/docker
   └─ lv_nas   ~800G  ext4  /srv/nas
```

- `/srv/homelab` (estat persistent dels contenidors) viu a `lv_root`; els
  contenidors no guarden dades crítiques en volums anònims.
- `lv_nas` és muntat amb `noatime`; els usuaris SMB/NFS i FileBrowser comparteixen
  UID/GID `1000` (`PUID`/`PGID`) per evitar problemes de propietat.
- `lv_docker` separat evita que imatges/builds omplin el sistema o el NAS.
- Swap/zram implementat a `scripts/apply-host-tuning.sh`: zram 25 % de la RAM
  (~2 GB amb 8 GB, `lz4`, prioritat 100) + swapfile de 4 GB al NVMe
  (`/swapfile`, prioritat 10); `vm.swappiness=10` i `vm.vfs_cache_pressure=50`.
  Mai swap a la microSD.

### MicroSD 64 GB

- Particionada en ext4, muntada a `/mnt/backup-sd` amb `noatime,nofail`.
- Conté el repositori restic xifrat (`/mnt/backup-sd/restic/homelab`), mai les
  dades originals.
- Bo per a backup/recuperació, no per executar-hi serveis (desgast i velocitat).
- Recomanació 3-2-1: la SD és una còpia local; periòdicament copieu el repo
  restic o exposeu-ne un segon destí (USB xifrat, màquina externa) perquè la SD
  no és una còpia offsite.

### RAM (8 GB)

Límits definits als fitxers Compose (`mem_limit`). Pressupost:

| Component | Límit | Comentari |
| --- | --- | --- |
| Caddy | 256 MB | pot baixar-se a 128 MB amb pocs certs |
| FileBrowser | 256 MB | puja un poc amb transferències grans |
| Samba | 256 MB | |
| NFS | 256 MB | contenidor privilegiat; vegeu nota |
| Barcodes | 512 MB | Java amb `-XX:+UseSerialGC -XX:MaxRAMPercentage=60 -XX:ActiveProcessorCount=2 -XX:MaxMetaspaceSize=128m -Xss512k` |
| DRAWINGS app | 768 MB | Spring Boot + Thymeleaf; JVM tunada i `SERVER_TOMCAT_THREADS_MAX=40` |
| DRAWINGS MySQL | 1 GB | `performance_schema=OFF`, `innodb_buffer_pool_size=256M`, `max_connections=40` |
| SerraSport (si el client l'aprova) | 256 MB | Apache estàtic |
| CaptionIt web / PostgREST / SSE | 128 MB / 128 MB / 256 MB | build Vite, PostgREST i Node SSE |
| CaptionIt PostgreSQL | 768 MB | `shared_buffers` baix, `max_connections` limitat |
| AdGuard Home | 256 MB | DNS + panell |
| Uptime Kuma | 256 MB | SQLite local |
| Homepage | 256 MB | panell d'inici |
| docker-socket-proxy | 64 MB | només lectura |
| Apache/PHP client | 256 MB cadascun | |
| Tomcat | 768 MB | WAR Java (plantilla, no engegar amb la resta) |
| SO + Docker + agents | ~0,7 GB | |

Total de límits amb tots els serveis actius ~6,4–6,8 GB; el consum real en
repòs és molt inferior (~2–3 GB). Queden ~1–1,5 GB de marge per a pics de
build i càrrega; vegeu el pressupost detallat al `README.md` i `PENDENTS.md`.

## 4. NAS: Samba, NFS i FileBrowser

- **Samba** (`homelab-samba`): imatge propi Debian + Samba, `network_mode: host`,
  només TCP 445, SMB2/SMB3, `hosts allow` limitat a `LAN_CIDR`, sense impressores
  ni NetBIOS. Usuari `nas` ∈ grup `nas` amb UID/GID de `.env`. Contrasenya amb
  `scripts/set-samba-user.sh` (es desa a `${STATE_DIR}/samba`, persistent).
- **NFS** (`homelab-nfs`): imatge propi arm64 basat en `nfs-kernel-server`
  (Debian bookworm), contenidor privilegiat amb `network_mode: host`, NFSv4
  (`fsid=0`), `root_squash`/`all_squash` i exportació limitada a `LAN_CIDR`.
  Requereix el mòdul `nfsd` carregat a l'host. Si el contenidor privilegiat o
  el kernel donen problemes a Pi OS, hi ha el fallback natiu
  `nas/nfs/exports.host` (nfs-kernel-server a l'host); en tots dos casos el port
  2049 queda filtrat per UFW fora de LAN.
- **FileBrowser** (`homelab-filebrowser`): munta `/srv/nas` (mateixa carpeta) i
  només és a la xarxa `edge`; Caddy el publica a `files.example.com` amb TLS.
  No té cap port publicat a l'host. Contrasenya d'admin forta generada amb
  `scripts/init-filebrowser.sh`; `signup` desactivat. Fail2ban bloqueja IPs amb
  401/403 repetits a `/api/login` (rate limit passiu) i Caddy afegeix capçaleres de
  seguretat. Caddy és la imatge pròpia `homelab/caddy:local` amb el mòdul
  `rate_limit` (`images/caddy/Dockerfile`), aplicat a CaptionIt; es pot afegir el
  mateix bloc `rate_limit` a FileBrowser o altres llocs si cal.

## 5. Serveis nous: AdGuard, Uptime Kuma, Homepage i CaptionIt

- **AdGuard Home** (`homelab-adguard`, `compose/adguard.yml`, perfil
  `monitoring`): mode bridge a `edge` + `dns_egress`; publica només
  `53/tcp` i `53/udp` a `${LAN_IP}` (el 3000 no es publica mai). Estat a
  `${STATE_DIR}/adguard/conf` (`AdGuardHome.yaml`) i `work` (700). Panell via
  `adguard.example.com` amb allowlist `remote_ip private_ranges` (404 per a la
  resta). UFW obre 53 només a `LAN_CIDR` i la cadena `DOCKER-USER`
  (`scripts/apply-docker-user.sh`) impedeix que Docker se salti UFW. No s'ha de
  configurar mai el port forwarding de 53 al router.
- **Uptime Kuma** (`homelab-uptime-kuma`, `compose/monitoring.yml`): SQLite a
  `${STATE_DIR}/uptime-kuma` (NVMe local, mai NFS), `read_only`, xarxes `edge` +
  `monitoring`, `NODE_OPTIONS=--max-old-space-size=160`. Caddy el publica a
  `uptime.example.com` amb `basic_auth`. `backup.sh` l'atura breument
  (`STOP_UPTIME_KUMA_FOR_BACKUP=1`) per copiar SQLite de forma consistent.
- **Homepage** (`homelab-homepage`, `compose/monitoring.yml`): `HOMEPAGE_ALLOWED_HOSTS`
  obligatori (`${HOMEPAGE_DOMAIN},localhost,127.0.0.1`); YAML versionats a
  `homepage/config/` (es copien a `${STATE_DIR}/homepage/config` al bootstrap) i
  sense secrets: fan servir `{{HOMEPAGE_VAR_*}}` (dominis i credencials passades
  per `.env`). Veu l'estat dels contenidors amb `docker-socket-proxy`
  (`ghcr.io/tecnativa/docker-socket-proxy:3.4`, xarxa interna `socket_proxy`,
  socket muntat només a ell en `:ro`, només `CONTAINERS/NETWORKS/INFO/VERSION/PING`).
  Caddy el publica a `home.example.com` amb `basic_auth`.
- **CaptionIt** (`compose/apps/captionit.yml`, perfil `apps`):
  - `captionit-web`: build multi-etapa (`images/captionit/web.Dockerfile`, Node
    22 → `php:8.3-apache-bookworm`) amb `VITE_API_URL=/api`,
    `VITE_SSE_URL=/sse/events` i `VITE_BROADCAST_URL=/sse`; només a `edge`.
  - `captionit-db`: `postgres:17.6-bookworm`, només a `captionit_backend`,
    dades a `${STATE_DIR}/captionit/postgres` (exclòs de restic; el backup és
    `pg_dumpall`), `shared_buffers` baix, healthcheck `pg_isready` per TCP.
  - `captionit-postgrest`: `postgrest/postgrest:v16.8`, a `captionit_backend` +
    `edge`, `PGRST_DB_ANON_ROLE=anon`, `PGRST_JWT_SECRET` i CORS restringit al
    domini; sense shell (no té healthcheck propi).
  - `captionit-sse`: build de `backend/sse-service`, a `captionit_backend` +
    `edge`, healthcheck `/health`, keepalive cada 25 s.
  - Caddy (`50-captionit.caddy`): un sol domini; `handle_path /api/*` →
    `captionit-postgrest:3000`, `handle_path /sse/*` → `captionit-sse:3001`
    amb `flush_interval -1` i eliminació de capçaleres CORS upstream; `handle`
    → `captionit-web:80`. Límit de cos 256 KB. `basic_auth` a tot el lloc com a
    protecció per defecte (el model d'autenticació del projecte no és apte per
    exposició oberta: `/broadcast`, `/answers` i `/votes` sense auth i RLS
    permissives). `rate_limit` de 120 peticions/minut per IP (mòdul de la
    imatge pròpia `homelab/caddy:local`, `images/caddy/Dockerfile`).
    `encode zstd gzip` només a `/api/*` i al frontend (mai a `/sse/*`);
    `Cache-Control` immutable per a `/assets/*` i `no-cache` per a la resta.
  - El timeout global de Caddy 2.10 només defineix `read_body`, `read_header`
    i `idle`; no hi ha `write`/`write_idle` granular, de manera que els streams
    SSE llargs no es tallen.
- **Apache endurit** (tots els serveis Apache): `images/apache/apache-hardening.conf`
  es munta com a `zz-homelab.conf` per carregar-se després de `security.conf`
  de Debian i carrega `mod_headers` condicionalment (`ServerTokens Prod`,
  `ServerSignature Off`, `TraceEnable Off`, bloqueig de `.git`/fitxers sensibles).

## 6. Secrets i configuració

- `.env` al servidor (`/opt/homelab/.env`, `chown root:docker`, `chmod 640`):
  dominis, contrasenyes de MySQL/PostgreSQL, JWT de CaptionIt, admin de
  FileBrowser, usuaris i hashes `basic_auth` de Caddy (CaptionIt, Homepage,
  Uptime Kuma), credencials `HOMEPAGE_VAR_*`, UID/GID i rutes. El grup `docker`
  pot llegir-lo per executar `docker compose`; és equivalent a root, per tant no
  hi ha d'haver usuaris no confiables en aquest grup. **Els hashes bcrypt han
  d'anar entre cometes simples** (`'$2a$14$...'`): Compose interpola els `$` si
  no es protegeixen i el hash arribaria trencat. `CAPTIONIT_DB_PASSWORD` només
  amb caràcters URL-safe (p. ex. `openssl rand -hex 32`).
- `/etc/homelab/restic-password` (o `RESTIC_PASSWORD_FILE`): contrasenya del
  repo restic, `chmod 600`. Guardeu una còpia fora de la Pi (gestor de
  contrasenyes) per poder recuperar si la Pi mor.
- `/etc/homelab/ddns.env`: tokens de deSEC/DuckDNS, `chmod 600`.
- Cap secret no va al repositori Git; `.gitignore` exclou `.env`, logs i dades.
