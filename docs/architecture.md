# Arquitectura lògica i decisions de disseny

## 1. Flux de domini únic i rutes públiques

```text
Client (navegador) ──HTTPS──► Router :443 ──► Caddy públic (container)
                                              │
                         Host: DOMAIN ────────┤
                         (example.com)
                                              ├─ /files/    → filebrowser:8080 (baseURL /files)
                                              ├─ /barcodes/ → barcodes:8080 (imatge prefixada)
                                              ├─ /drawings/ → drawings-app:8080 (X-Forwarded-Prefix)
                                              ├─ /cliente…  → fitxers .caddy de clients
                                              └─ resta      → 404

Client LAN ──HTTP──► LAN_IP:8080 ──► caddy-local (només LAN, sense ACME)
                                     ├─ adguard.homelab   → adguard:3000
                                     ├─ uptime.homelab    → uptime-kuma:3001 (basic_auth)
                                     ├─ home.homelab      → homepage:3000 (basic_auth)
                                     ├─ captionit.homelab → web / postgrest:3000 / sse:3001
                                     └─ qualsevol altre Host → 404

Client (DNS, només LAN) ──► AdGuard :53 (LAN_IP) ──► upstream DNS (dns_egress)
Client (HTTPS) ──► Caddy públic ──► FileBrowser ──► /srv/nas (NVMe)
```

### Domini, DDNS i rutes

1. **Domini públic únic**: `DOMAIN=example.com` (DuckDNS gratuït).
   No hi ha subdominis públics: tot el que s'exposa a Internet viu sota el
   mateix domini amb prefixos de ruta:
   - `https://example.com/files/` → FileBrowser
   - `https://example.com/barcodes/` → Barcodes
   - `https://example.com/drawings/` → DRAWINGS
   - qualsevol altra ruta (incloent `/`, `/files`, `/barcodes`, `/drawings` sense
     barra final té una redirecció 308 a la forma amb `/`) retorna **404**.
2. **DDNS DuckDNS**: `scripts/ddns-update.sh` + `systemd/homelab-ddns.timer`
   consulten la IP pública i actualitzen el registre `A` de
   `example.com`. El domini (sense `.duckdns.org`) i el token es
   llegeixen de `/etc/homelab/ddns.env` (`chmod 600`), mai del repositori ni de
   `.env`. A Windows/proves locals hi ha una còpia a `.local-secrets/ddns.env`
   (ignorada per Git). Caddy emet i renova el certificat Let's Encrypt per
   HTTP-01 (cal port 80 obert i DNS apuntant a la IP pública).
3. **Panells només LAN**: AdGuard Home, Uptime Kuma, Homepage i CaptionIt no
   tenen cap ruta al Caddy públic. Els serveix `caddy-local`
   (`proxy/Caddyfile.local`) escoltant només `${LAN_IP}:8080` en HTTP pla,
   sense ACME ni sortida a Internet. Els noms locals (`adguard.homelab`,
   `uptime.homelab`, `home.homelab`, `captionit.homelab`) s'han de resoldre a
   `LAN_IP` a la xarxa local (realscriptura DNS a AdGuard Home, router o
   `/etc/hosts`). Per a accés remot cal un túnel SSH o una VPN, que no formen
   part d'aquesta configuració.
4. **Dominis de clients**: opcionals i independents. El client crea un `A` (o
   `CNAME`) del seu domini cap a la teva IP pública (o cap al teu DDNS); tu
   crees un fitxer a `proxy/sites/` amb el domini i l'upstream del contenidor
   del client i recarregues Caddy. Cada domini rep el seu propi certificat.
   Vegeu `docs/new-client-domain.md`. Els dominis de clients es poden escriure
   directament al seu fitxer `.caddy`; no es fan servir subdominis del domini
   DuckDNS.

### TLS / ACME

- El Caddy públic escolta 80/tcp i 443/tcp + 443/udp (HTTP/3) i redirigeix
  HTTP→HTTPS. Demana un certificat Let's Encrypt per a `DOMAIN` (i per a cada
  domini de client actiu) via HTTP-01; els certificats es guarden a
  `${STATE_DIR}/caddy/data` (persistent, inclòs a restic) i es renoven
  automàticament.
- Renovació i altes: `docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile`
  (l'admin API local de Caddy no està publicat fora del contenidor).
- `caddy-local` té `auto_https off` i escolta només HTTP a `LAN_IP:8080`: no
  obté certificats ni necessita ports públics.
- Si més endavant necessites wildcard o un domini amb DNS que no pugui rebre
  HTTP-01, caldrà una imatge de Caddy amb el mòdul DNS del proveïdor (DNS-01).
  La base actual no ho requereix.

### CGNAT / IPv4 dinàmica

- **Topologia actual (doble NAT resolt amb doble forwarding):** Movistar HGU
  GPT-2742GX4X5v6 (`192.0.2.10`) amb WAN pública `203.0.113.81` (PPPoE, sense
  CGNAT) → TP-Link Archer AX10 / AX1500 (`192.0.2.10`, WAN `192.0.2.10`) →
  Raspberry Pi 5 (`192.0.2.10`, xarxa `192.0.2.10/24`).
- **Port forwarding:** a l'HGU ja hi ha actives `Caddy-80` (`80/TCP` →
  `192.0.2.10`) i `Caddy-443` (`443/TCP+UDP` → `192.0.2.10`). Queda
  pendent, quan la Pi sigui física, la reserva DHCP de `192.0.2.10` a l'AX10
  i reenviar-hi `80/tcp`, `443/tcp` i `443/udp` cap a `192.0.2.10`.
  Recomanat: reservar `192.0.2.10` a l'HGU (o WAN estàtica a l'AX10) perquè
  les regles no es trenquin si canvia la IP WAN de l'AX10.
- **IPv4 dinàmica:** si la IPv4 pública canvia, el timer DDNS manté
  `example.com` apuntant-hi.
- **CGNAT:** no aplica ara mateix; la WAN de l'HGU coincideix amb la IP
  pública. Si algun dia l'ISP hi posa CGNAT (WAN `100.64.0.0/10` o privada),
  caldrà demanar IP pública/bridge o passar a les alternatives següents.
- **CGNAT amb IPv6 pública** (alternativa futura): publica `AAAA` al DDNS i obre
  només IPv6 al router; Let's Encrypt pot validar per IPv6 si el port 80 hi és
  accessible. Si no hi ha IPv6 entrant, caldrà túnel.
- **CGNAT sense IPv6 entrant** (alternativa futura): Cloudflare Tunnel
  (`cloudflared`, gratuït; el dimoni és OSS) o una VPN (WireGuard/Tailscale
  free tier). En aquest cas Caddy pot continuar fent de proxy intern i el túnel
  publica només les rutes necessàries. No és la configuració base.

## 2. Xarxes Docker i aïllament

| Xarxa | `internal` | Contingut | Per què |
| --- | --- | --- | --- |
| `edge` | sí | Caddy públic, `caddy-local` i serveis publicats/local | Ingress només des dels Caddy; sense sortida a Internet per als serveis |
| `egress` | no | Només Caddy públic | ACME, OCSP, resolució DNS de Let's Encrypt |
| `drawings_backend` | sí | `drawings-app` + `drawings-mysql` | BD inaccessible des de `edge` |
| `captionit_backend` | sí | `captionit-db` + `captionit-postgrest` + `captionit-sse` | PostgreSQL de CaptionIt inaccessible des de `edge` |
| `monitoring` | no | `uptime-kuma` + `homepage` | Sortida per a alertes i comprovacions HTTPS públiques |
| `dns_egress` | no | Només `adguard` | AdGuard consulta resolvers upstream |
| `socket_proxy` | sí | `homepage` + `docker-socket-proxy` | Socket Docker en només lectura, aïllat de `edge` |
| `apache_backend` | sí | Plantilla Apache/PHP + BD opcional | Aïllament per projecte |
| `tomcat_backend` | sí | Plantilla Tomcat + BD opcional | Aïllament per projecte |

Regles d'or:

- Cap servei de projecte no publica `ports:` a l'host. Només el Caddy públic
  (80/443), `caddy-local` (`8080/tcp` enllaçat a `${LAN_IP}`) i AdGuard
  (`53/tcp` i `53/udp` enllaçats a `${LAN_IP}`, mai el 3000).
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
> ports publicats són el Caddy públic (80/443), `caddy-local` (8080 a
> `${LAN_IP}`) i AdGuard (53 a `${LAN_IP}`). A més,
> `scripts/apply-docker-user.sh` crea la cadena `HOMELAB-DOCKER-USER` dins
> `DOCKER-USER` (permet `RELATED,ESTABLISHED` i `LAN_CIDR` → 53 tcp/udp i 8080
> tcp per `LAN_IFACE`, i descarta la resta cap a aquests ports) i
> `systemd/homelab-firewall.service` la reaplica a cada arrencada després de
> Docker. Vegeu `security/ufw/README.md`.

## 3. Disc i RAM

### NVMe ~500 GB (OS + Docker + NAS)

Layout LVM recomanat (destructiu; vegeu `scripts/00-partition-nvme.sh`):

```text
/dev/nvme0n1
├─ p1  512M  vfat  /boot/firmware
└─ p2  resta LVM  vg0
   ├─ lv_root    64G  ext4  /
   ├─ lv_docker 128G  ext4  /var/lib/docker
   └─ lv_nas   la resta (~275G)  ext4  /srv/nas
```

- `/srv/homelab` (estat persistent dels contenidors) viu a `lv_root`; els
  contenidors no guarden dades crítiques en volums anònims.
- `lv_nas` és muntat amb `noatime`; FileBrowser utilitza UID/GID `1000`
  (`PUID`/`PGID`) per evitar problemes de propietat.
- `lv_docker` separat evita que imatges/builds omplin el sistema o el NAS.
- Swap/zram implementat a `scripts/apply-host-tuning.sh`: zram 25 % de la RAM
  (~2 GB amb 8 GB, `lz4`, prioritat 100) + swapfile de 4 GB al NVMe
  (`/swapfile`, prioritat 10); `vm.swappiness=10` i `vm.vfs_cache_pressure=50`.
  Mai swap a la microSD.

### MicroSD 128 GB (uns 119 GiB visibles)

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
| Caddy públic | 256 MB | només TLS/rutes públiques |
| Caddy local (`caddy-local`) | 128 MB | només LAN, sense ACME |
| FileBrowser | 256 MB | puja un poc amb transferències grans |
| Barcodes | 512 MB | Java amb `-XX:+UseSerialGC -XX:MaxRAMPercentage=60 -XX:ActiveProcessorCount=2 -XX:MaxMetaspaceSize=128m -Xss512k` |
| DRAWINGS app | 768 MB | Spring Boot + Thymeleaf; JVM tunada i `SERVER_TOMCAT_THREADS_MAX=40` |
| DRAWINGS MySQL | 1 GB | `performance_schema=OFF`, `innodb_buffer_pool_size=256M`, `max_connections=40` |
| CaptionIt web / PostgREST / SSE | 128 MB / 128 MB / 256 MB | build Vite, PostgREST i Node SSE |
| CaptionIt PostgreSQL | 768 MB | `shared_buffers` baix, `max_connections` limitat |
| AdGuard Home | 256 MB | DNS + panell |
| Uptime Kuma | 256 MB | SQLite local |
| Homepage | 256 MB | panell d'inici |
| docker-socket-proxy | 64 MB | només lectura |
| Apache/PHP client | 256 MB cadascun | |
| Tomcat | 768 MB | WAR Java (plantilla, no engegar amb la resta) |
| SO + Docker + agents | ~0,7 GB | |

El pressupost orientatiu dels serveis més SO és ~5,5–6,0 GB; no inclou les
plantilles Apache/PHP i Tomcat, que són opcionals i no s'han d'aixecar amb la
resta. El consum real estimat és ~1,8–3,2 GB en repòs, ~2,6–4,5 GB amb poc
trànsit i ~3,7–6,0 GB amb 10 usuaris simultanis per app. Són estimacions, no
mesures de la Pi; vegeu el detall i les hipòtesis a `README.md` i `PENDENTS.md`.

## 4. Fitxers: FileBrowser

- **FileBrowser** (`homelab-filebrowser`): munta `/srv/nas` i
  només és a la xarxa `edge`; el Caddy públic el publica a
  `https://<DOMAIN>/files/` amb TLS. El seu `settings.json` té
  `"baseURL": "/files"` perquè el frontend generi tots els enllaços i crides API
  sota `/files/`; Caddy fa `handle_path /files/*` i elimina el prefix abans del
  `reverse_proxy`. No té cap port publicat a l'host. Contrasenya d'admin forta
  generada amb `scripts/init-filebrowser.sh`; `signup` desactivat. Fail2ban
  bloqueja IPs amb 401/403 repetits a `/files/api/login` (rate limit passiu) i
  Caddy afegeix capçaleres de seguretat. Caddy és la imatge pròpia
  `homelab/caddy:local` amb el mòdul `rate_limit` (`images/caddy/Dockerfile`),
  aplicat a CaptionIt a `caddy-local`; es pot afegir el mateix bloc
  `rate_limit` a FileBrowser o altres llocs si cal.

## 4b. Barcodes i DRAWINGS amb prefix de ruta

Els repositoris font (`/opt/apps/Barcodes` i `/opt/apps/DRAWINGS`) no es
modifiquen. Les imatges pròpies `images/barcodes/Dockerfile` i
`images/drawings/Dockerfile` en construeixen una còpia i adapten només les rutes
que l'aplicació envia al navegador:

- **Barcodes**: `index.html` referenciava `/styles.css`, `/app.js` i `/` i
  `app.js` cridava `/api/encode` i `/api/decode`; la imatge els reescriu a
  `/barcodes/...` i comprova amb `grep` que els patrons existeixen (si el
  projecte canvia, el build falla per revisar-ho). Caddy fa
  `handle_path /barcodes/*` i elimina el prefix.
- **DRAWINGS**: només tres literals JS (`/drawings/save` i les rutes generades
  `/drawings/editor?id=...`) es reescriuen a `/drawings/drawings/...` (el primer
  `/drawings` és el prefix públic; el segon és la ruta interna de l'aplicació).
  Caddy fa `handle_path /drawings/*` (elimina el prefix extern) i envia
  `X-Forwarded-Prefix: /drawings`; amb `SERVER_FORWARD_HEADERS_STRATEGY=framework`
  Spring/Thymeleaf generen la resta d'enllaços, formularis i redireccions amb el
  prefix públic. Per això després del login es pot veure
  `/drawings/drawings/editor` (doble segment acceptat per aquest disseny).

## 5. Serveis nous: AdGuard, Uptime Kuma, Homepage i CaptionIt (només LAN)

Tots quatre es serveixen exclusivament per `caddy-local`
(`proxy/Caddyfile.local`, contenidor `homelab-caddy-local`, imatge
`homelab/caddy:local`, port `${LAN_IP}:8080` enllaçat només a LAN). No hi ha cap
`proxy/sites/*.caddy` per a ells: el Caddy públic només té
`proxy/sites/00-homelab.caddy` i retorna 404 per a qualsevol altra ruta.

- **AdGuard Home** (`homelab-adguard`, `compose/adguard.yml`, perfil
  `monitoring`): mode bridge a `edge` + `dns_egress`; publica només
  `53/tcp` i `53/udp` a `${LAN_IP}` (el 3000 no es publica mai). Estat a
  `${STATE_DIR}/adguard/conf` (`AdGuardHome.yaml`) i `work` (700). Panell a
  `http://adguard.homelab:8080` (només LAN, login propi d'AdGuard). UFW obre 53
  només a `LAN_CIDR` i la cadena `DOCKER-USER` (`scripts/apply-docker-user.sh`)
  impedeix que Docker se salti UFW. No s'ha de configurar mai el port forwarding
  de 53 al router.
- **Uptime Kuma** (`homelab-uptime-kuma`, `compose/monitoring.yml`): SQLite a
  `${STATE_DIR}/uptime-kuma` (NVMe local), `read_only`, xarxes `edge` +
  `monitoring`, `NODE_OPTIONS=--max-old-space-size=160`. `caddy-local` el
  publica a `http://uptime.homelab:8080` amb `basic_auth`. `backup.sh` l'atura
  breument (`STOP_UPTIME_KUMA_FOR_BACKUP=1`) per copiar SQLite de forma
  consistent. Les alertes es configuren per Gmail SMTP des de la UI
  (`smtp.gmail.com`, port `587`, STARTTLS, usuari i destinatari iguals a
  `ACME_EMAIL`); la contrasenya d'aplicació "Homelab Uptime Kuma" ja és al
  gestor de contrasenyes i es desa a SQLite, mai al repo. Si la contrasenya es
  va exposar en una captura, cal revocar-la i regenerar-ne una de nova.
- **Homepage** (`homelab-homepage`, `compose/monitoring.yml`):
  `HOMEPAGE_ALLOWED_HOSTS` obligatori
  (`home.homelab:8080,home.homelab,localhost:8080,localhost,127.0.0.1:8080,127.0.0.1`);
  YAML versionats a `homepage/config/` (es copien a
  `${STATE_DIR}/homepage/config` al bootstrap) i sense secrets: fan servir
  `{{HOMEPAGE_VAR_*}}` (`HOMEPAGE_VAR_DOMAIN` per als enllaços públics
  `/files/`, `/barcodes/`, `/drawings/`, i els hostnames `*.homelab:8080` per
  als panells locals; credencials passades per `.env`). Veu l'estat dels
  contenidors amb `docker-socket-proxy`
  (`ghcr.io/tecnativa/docker-socket-proxy:3.4`, xarxa interna `socket_proxy`,
  socket muntat només a ell en `:ro`, només `CONTAINERS/NETWORKS/INFO/VERSION/PING`).
  `caddy-local` el publica a `http://home.homelab:8080` amb `basic_auth`.
- **CaptionIt** (`compose/apps/captionit.yml`, perfil `apps`, només LAN):
  - `captionit-web`: build multi-etapa (`images/captionit/web.Dockerfile`, Node
    22 → `php:8.3-apache-bookworm`) amb `VITE_API_URL=/api`,
    `VITE_SSE_URL=/sse/events` i `VITE_BROADCAST_URL=/sse`; només a `edge`.
  - `captionit-db`: `postgres:17.6-bookworm`, només a `captionit_backend`,
    dades a `${STATE_DIR}/captionit/postgres` (exclòs de restic; el backup és
    `pg_dumpall`), `shared_buffers` baix, healthcheck `pg_isready` per TCP.
  - `captionit-postgrest`: `postgrest/postgrest:v16.8`, a `captionit_backend` +
    `edge`, `PGRST_DB_ANON_ROLE=anon`, `PGRST_JWT_SECRET` i
    `PGRST_SERVER_CORS_ALLOWED_ORIGINS=http://captionit.homelab:8080`; sense
    shell (no té healthcheck propi).
  - `captionit-sse`: build de `backend/sse-service`, a `captionit_backend` +
    `edge`, healthcheck `/health`, keepalive cada 25 s.
  - `caddy-local` (`Caddyfile.local`, site `http://captionit.homelab:8080`):
    `handle_path /api/*` → `captionit-postgrest:3000`, `handle_path /sse/*` →
    `captionit-sse:3001` amb `flush_interval -1` i eliminació de capçaleres CORS
    upstream; `handle` → `captionit-web:80`. Límit de cos 256 KB. `basic_auth` a
    tot el lloc com a protecció per defecte (el model d'autenticació del
    projecte no és apte per exposició oberta: `/broadcast`, `/answers` i
    `/votes` sense auth i RLS permissives). `rate_limit` de 120 peticions/minut
    per IP (mòdul de la imatge pròpia `homelab/caddy:local`,
    `images/caddy/Dockerfile`). `encode zstd gzip` només a `/api/*` i al
    frontend (mai a `/sse/*`); `Cache-Control` immutable per a `/assets/*` i
    `no-cache` per a la resta. Els streams SSE llargs no es tallen perquè el
    timeout global només defineix `read_body`, `read_header` i `idle`.
- **Apache endurit** (tots els serveis Apache): `images/apache/apache-hardening.conf`
  es munta com a `zz-homelab.conf` per carregar-se després de `security.conf`
  de Debian i carrega `mod_headers` condicionalment (`ServerTokens Prod`,
  `ServerSignature Off`, `TraceEnable Off`, bloqueig de `.git`/fitxers sensibles).

## 6. Secrets i configuració

- `.env` al servidor (`/opt/homelab/.env`, `chown root:docker`, `chmod 640`):
  domini `DOMAIN`, rutes, contrasenyes de MySQL/PostgreSQL, JWT de CaptionIt,
  admin de FileBrowser, usuaris i hashes `basic_auth` de `caddy-local`
  (CaptionIt, Homepage, Uptime Kuma), credencials `HOMEPAGE_VAR_*`, UID/GID i
  rutes. El grup `docker` pot llegir-lo per executar `docker compose`; és
  equivalent a root, per tant no hi ha d'haver usuaris no confiables en aquest
  grup. **Els hashes bcrypt han d'anar entre cometes simples**
  (`'$2a$14$...'`): Compose interpola els `$` si no es protegeixen i el hash
  arribaria trencat. `CAPTIONIT_DB_PASSWORD` només amb caràcters URL-safe
  (p. ex. `openssl rand -hex 32`). **El token DDNS no va mai a `.env`**.
- `/etc/homelab/restic-password` (o `RESTIC_PASSWORD_FILE`): contrasenya del
  repo restic, `chmod 600`. Guardeu una còpia fora de la Pi (gestor de
  contrasenyes) per poder recuperar si la Pi mor.
- `/etc/homelab/ddns.env` (`chmod 600`): `DUCKDNS_DOMAINS=amartorells`,
  `DUCKDNS_TOKEN=...` i `PUBLIC_IP_URL`; és l'única ubicació al servidor del
  token DuckDNS. Plantilla versionada sense secret a `scripts/ddns.env.example`.
- Cap secret no va al repositori Git; `.gitignore` exclou `.env`,
  `.local-secrets/`, logs i dades.
