# Arquitectura lògica i decisions de disseny

Les adreces i dominis entre claudàtors són valors de configuració, no dades de
producció.

## 1. Flux de dominis i rutes públiques

```text
Client (navegador) ──HTTPS──► Router :443 ──► Caddy públic (container)
                                              │
                         Host: DOMAIN ────────┤
                         (<DOMAIN>)
                                              ├─ /files/    → filebrowser:8080 (baseURL /files)
                                              ├─ /barcodes/ → barcodes:8080 (imatge prefixada)
                                              ├─ /drawings/ → drawings-app:8080 (X-Forwarded-Prefix)
                                              ├─ /captionit/ → web estàtica + captionit-api:8080 (/api/*)
                                              ├─ /music/    → jellyfin:8096 (streaming; admin no-LAN bloquejat)
                         Host: SHOWDOWN_DOMAIN ─► showdown:8000 (WebSocket)
                                              ├─ /cliente…  → fitxers .caddy de clients
                                              └─ resta      → 404

Client LAN ──HTTP──► LAN_IP:8080 ──308──► HTTPS LAN_IP:8443 ──► caddy-local (CA interna)
                                                               ├─ adguard.homelab   → adguard:3000
                                                               ├─ uptime.homelab    → uptime-kuma:3001 (basic_auth)
                                                               ├─ home.homelab      → homepage:3000 (basic_auth)
                                                               ├─ jellyfin.homelab  → jellyfin:8096 (admin només LAN)
                                                               ├─ barcodes.homelab  → barcodes:8080
                                                               └─ captionit.homelab → redir 308 a https://DOMAIN/captionit/

Client (DNS, només LAN) ──► AdGuard :53 (LAN_IP) ──► upstream DNS (dns_egress)
Client (HTTPS) ──► Caddy públic ──► FileBrowser ──► /srv/nas (NVMe)
```

### Domini, DDNS i rutes

1. **Domini públic**: defineix `DOMAIN` amb un domini que controlis. Les
   aplicacions principals viuen sota aquest domini amb prefixos:
   - `https://<DOMAIN>/files/` → FileBrowser
   - `https://<DOMAIN>/barcodes/` → Barcodes
   - `https://<DOMAIN>/drawings/` → DRAWINGS
   - `https://<DOMAIN>/captionit/` → CaptionIt (web + API Java)
   - `https://<DOMAIN>/music/` → Jellyfin (streaming i descàrregues per usuaris normals)
   - qualsevol altra ruta (incloent `/`, `/api/`, `/postgrest/` i `/sse/`)
     retorna **404**.
   Pokémon Showdown és opcional i usa el seu propi `SHOWDOWN_DOMAIN` perquè
   pugui servir la interfície i negociar WebSockets des de l'arrel sense
   reescriure prefixos. El registre DNS apunta al mateix Caddy; no s'obre cap
   port nou a l'host.
2. **DDNS DuckDNS**: `scripts/ddns-update.sh` + `systemd/homelab-ddns.timer`
   consulten la IP pública i actualitzen el registre `A` de
   el domini configurat. El domini i el token es llegeixen de
   `/etc/homelab/ddns.env` (`chmod 600`), mai del repositori ni de `.env`.
   Caddy emet i renova el certificat Let's Encrypt per HTTP-01 (cal port 80
   obert i DNS apuntant a la IP pública).
3. **Panells només LAN**: AdGuard Home, Uptime Kuma i Homepage no tenen cap
   ruta al Caddy públic. Els serveix `caddy-local` (`proxy/Caddyfile.local`)
   enllaçat només a `${LAN_IP}:8080` (redirecció HTTP) i `${LAN_IP}:8443`
   (HTTPS amb CA interna de Caddy), sense ACME ni sortida a
   Internet. Els noms locals (`adguard.homelab`, `uptime.homelab`,
   `home.homelab`, `jellyfin.homelab`, `captionit.homelab`) s'han de resoldre
   a `LAN_IP` a la xarxa local (reescriptura DNS a AdGuard Home; no editis
   `/etc/hosts`). La ruta pública `/music/` serveix Jellyfin als usuaris; la
   seva interfície administrativa completa només s'utilitza a la LAN.
   `captionit.homelab:8080` només redirigeix 308 a la ruta pública HTTPS, perquè
   la cookie de sessió de CaptionIt és `Secure`. Per a accés remot, el host pot
   fer servir Tailscale (vegeu [acces-remot.md](acces-remot.md)): UFW només
   permet SSH per `tailscale0` i els panells, el DNS i la resta de serveis
   continuen restringits a la LAN.
4. **Dominis de clients**: opcionals i independents. El client crea un `A` (o
   `CNAME`) del seu domini cap a la teva IP pública (o cap al teu DDNS); tu
   crees un fitxer a `proxy/sites/` amb el domini i l'upstream del contenidor
   del client i recarregues Caddy. Cada domini rep el seu propi certificat.
   Vegeu `docs/new-client-domain.md`. Els dominis de clients es poden escriure
   directament al seu fitxer `.caddy`; no es fan servir subdominis del domini
   DuckDNS.

### TLS / ACME

- El Caddy públic escolta 80/tcp i 443/tcp + 443/udp (HTTP/3) i redirigeix
  HTTP→HTTPS. Demana certificats Let's Encrypt per a `DOMAIN`,
  `SHOWDOWN_DOMAIN` i cada domini de client actiu via HTTP-01; els certificats es guarden a
  `${STATE_DIR}/caddy/data` (persistent, inclòs a restic) i es renoven
  automàticament.
- Renovació i altes: `docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile`
  (l'admin API local de Caddy no està publicat fora del contenidor).
- `caddy-local` té `auto_https disable_redirects`; els llocs LAN declaren `tls internal`
  explícitament. HTTP a `LAN_IP:8080` redirigeix a HTTPS a `LAN_IP:8443`.
  La CA arrel pública s'ha d'instal·lar com a confiança als clients LAN; no
  necessita ACME ni ports públics.
- Si més endavant necessites wildcard o un domini amb DNS que no pugui rebre
  HTTP-01, caldrà una imatge de Caddy amb el mòdul DNS del proveïdor (DNS-01).
  La base actual no ho requereix.

### CGNAT i adreces dinàmiques

- Comprova amb el proveïdor si l'adreça WAN és accessible des d'Internet. Si
  hi ha NAT addicional o CGNAT, el reenviament de ports pot no ser suficient.
- Si l'adreça pública és dinàmica, configura un proveïdor DDNS i desa el seu
  token només al fitxer local protegit indicat a la documentació d'instal·lació.
- Quan hi ha una adreça pública entrant, reenvia només HTTP/HTTPS al proxy.
  No reenviïs ports d'administració, DNS ni bases de dades.
- Amb IPv6, publica només els registres i ports necessaris i aplica un
  tallafocs equivalent. Si no hi ha connectivitat entrant, considera una VPN o
  un túnel gestionat en lloc d'obrir més ports.

## 2. Xarxes Docker i aïllament

| Xarxa | `internal` | Contingut | Per què |
| --- | --- | --- | --- |
| `edge` | sí | Caddy públic, `caddy-local` i serveis publicats/local, inclòs Jellyfin | Ingress només des dels Caddy; sense sortida a Internet per als serveis |
| `egress` | no | Caddy públic + Pokémon Showdown | ACME per Caddy; servidor oficial d'autenticació per Showdown |
| `drawings_backend` | sí | `drawings-app` + `drawings-mysql` | BD inaccessible des de `edge` |
| `captionit_backend` | sí | `captionit-db` + `captionit-api` | PostgreSQL de CaptionIt inaccessible des de `edge`; només l'API hi parla |
| `showdown_backend` | sí | PostgreSQL opcional de Showdown + `showdown` | PostgreSQL d'equips accessible només per Showdown |
| `monitoring` | no | `uptime-kuma` + `homepage` | Sortida per a alertes i comprovacions HTTPS públiques |
| `dns_egress` | no | Només `adguard` | AdGuard consulta resolvers upstream |
| `socket_proxy` | sí | `homepage` + `docker-socket-proxy` | Socket Docker en només lectura, aïllat de `edge` |
| `apache_backend` | sí | Plantilla Apache/PHP + BD opcional | Aïllament per projecte |
| `tomcat_backend` | sí | Plantilla Tomcat + BD opcional | Aïllament per projecte |

Regles d'or:

- Cap servei de projecte no publica `ports:` a l'host. Només el Caddy públic
  (80/443), `caddy-local` (`8080/8443 tcp` enllaçats a `${LAN_IP}`) i AdGuard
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
> ports publicats són el Caddy públic (80/443), `caddy-local` (8080/8443 a
> `${LAN_IP}`) i AdGuard (53 a `${LAN_IP}`). A més,
> `scripts/apply-docker-user.sh` crea la cadena `HOMELAB-DOCKER-USER` dins
> `DOCKER-USER` (permet `RELATED,ESTABLISHED` i `LAN_CIDR` → 53 tcp/udp i 8080/8443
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
- Swap/zram documentat a `scripts/apply-host-tuning.sh`: zram 25 % de la RAM
  (~2 GB amb 8 GB, `zstd`, prioritat 100) + swapfile de 4 GB al NVMe
  (`/swapfile`, prioritat 10); `vm.swappiness=10` i `vm.vfs_cache_pressure=50`.
  Si systemd ja gestiona `zram0`, l'script el deixa intacte; altrament utilitza
  `zram-tools`. Mai swap a la microSD.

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
| CaptionIt web / API | 128 MB / 512 MB | build Vite estàtic i backend Java 25/Spring Boot |
| Jellyfin | 1 GB | perfil opcional `music`; direct play recomanat, cache/transcodificacions excloses del backup |
| Pokémon Showdown | 768 MB | perfil opcional `showdown`, Node 22.24 fixat |
| Showdown PostgreSQL | 384 MB | perfil addicional `showdown-postgres`, només per a equips |
| CaptionIt PostgreSQL | 768 MB | `shared_buffers` baix, `max_connections` limitat |
| AdGuard Home | 256 MB | DNS + panell |
| Uptime Kuma | 256 MB | SQLite local |
| Homepage | 256 MB | panell d'inici |
| docker-socket-proxy | 64 MB | només lectura |
| Apache/PHP client | 256 MB cadascun | |
| Tomcat | 768 MB | WAR Java (plantilla, no engegar amb la resta) |
| SO + Docker + agents | ~0,7 GB | |

Els límits són valors inicials de referència, no mesures de rendiment. Ajusta'ls
al maquinari i a la càrrega real; les plantilles Apache/PHP i Tomcat són
opcionals i no s'han d'aixecar amb la resta sense recursos suficients.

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
  aplicat al domini públic (600 peticions/minut per IP); es pot afegir el mateix
  bloc a FileBrowser o altres llocs si cal.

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

## 5. Serveis nous: AdGuard, Uptime Kuma i Homepage (només LAN), CaptionIt i Jellyfin

AdGuard Home, Uptime Kuma, Homepage i la interfície administrativa completa de
Jellyfin es serveixen per `caddy-local` (`proxy/Caddyfile.local`, contenidor
`homelab-caddy-local`, imatge `homelab/caddy:local`, ports `${LAN_IP}:8080`
(redirecció) i `${LAN_IP}:8443` (HTTPS) enllaçats només a LAN). CaptionIt hi
té només una redirecció a HTTPS. El Caddy
públic importa fitxers de lloc de `proxy/sites/` i només publica els serveis
documentats.

- **AdGuard Home** (`homelab-adguard`, `compose/adguard.yml`, perfil
  `monitoring`): mode bridge a `edge` + `dns_egress`; publica només
  `53/tcp` i `53/udp` a `${LAN_IP}` (el 3000 no es publica mai). Estat a
  `${STATE_DIR}/adguard/conf` (`AdGuardHome.yaml`) i `work` (700). Panell a
  `https://adguard.homelab:8443` (només LAN, login propi d'AdGuard). UFW obre 53
  només a `LAN_CIDR` i la cadena `DOCKER-USER` (`scripts/apply-docker-user.sh`)
  impedeix que Docker se salti UFW. No s'ha de configurar mai el port forwarding
  de 53 al router.
- **Uptime Kuma** (`homelab-uptime-kuma`, `compose/monitoring.yml`): SQLite a
  `${STATE_DIR}/uptime-kuma` (NVMe local), `read_only`, xarxes `edge` +
  `monitoring`, `NODE_OPTIONS=--max-old-space-size=160`. `caddy-local` el
  publica a `https://uptime.homelab:8443` amb `basic_auth`. `backup.sh` l'atura
  breument (`STOP_UPTIME_KUMA_FOR_BACKUP=1`) per copiar SQLite de forma
  consistent. Configura els monitors, canals d'alerta i status pages a la UI
  amb credencials desades només a la configuració local; no documentis comptes,
  destinataris ni estat operatiu actual. La llista de monitors esperats és a
  [monitoratge.md](monitoratge.md).
- **Tailscale** (servei de l'host): `scripts/setup-tailscale.sh`
  instal·la el paquet oficial, activa `tailscaled` i permet només SSH per
  `tailscale0`. Els clients del tailnet no reben subnet routes ni accés als
  panells/DNS; els detalls són a [acces-remot.md](acces-remot.md).
- **Homepage** (`homelab-homepage`, `compose/monitoring.yml`):
  `HOMEPAGE_ALLOWED_HOSTS` obligatori
  (`home.homelab:8080,home.homelab:8443,home.homelab,localhost:8080,localhost,127.0.0.1:8080,127.0.0.1`);
  YAML versionats a `homepage/config/` (es copien a
  `${STATE_DIR}/homepage/config` al bootstrap) i sense secrets: fan servir
  `{{HOMEPAGE_VAR_*}}` (`HOMEPAGE_VAR_DOMAIN` per als enllaços públics
  `/files/`, `/barcodes/`, `/drawings/`, `/captionit/` i `/music/`;
  `HOMEPAGE_VAR_SHOWDOWN_DOMAIN` per al subdomini públic; i els hostnames
  `*.homelab:8443` per
  als panells locals; credencials passades per `.env`). Veu l'estat dels
  contenidors amb `docker-socket-proxy`
  (`ghcr.io/tecnativa/docker-socket-proxy:3.4`, xarxa interna `socket_proxy`,
  socket muntat només a ell en `:ro`, només `CONTAINERS/NETWORKS/INFO/VERSION/PING`).
  `caddy-local` el publica a `https://home.homelab:8443` amb `basic_auth`.
- **Jellyfin** (`homelab-jellyfin`, `compose/apps/jellyfin.yml`, perfil `music`):
  imatge oficial multi-arquitectura fixada a una versió; sense ports publicats,
  només a `edge`. `/config` i `/cache` són estat separat; la biblioteca host
  `JELLYFIN_MUSIC_DIR` es munta a `/media/music:ro`. Caddy públic publica
  `/music/`, limita l'endpoint d'autenticació i bloqueja endpoints
  d'administració des d'IPs no locals. `caddy-local` ofereix la interfície
  completa a `jellyfin.homelab:8443`; l'admin no s'ha d'utilitzar des de
  l'accés públic. Homepage apunta al nom local i Uptime Kuma comprova
  `http://jellyfin:8096/health`. La biblioteca es configura com a Music; els
  usuaris normals no tenen permisos d'administració ni d'escriptura/esborrat.
  Finamp es configura amb el base URL públic `/music`; la cache del client és
  local i Restic exclou `${STATE_DIR}/jellyfin/cache`.
- **Pokémon Showdown** (`homelab-showdown`, `compose/apps/showdown.yml`, perfil
  `showdown`): imatge pròpia basada en `node:22.24.0-bookworm-slim` i el commit
  fixat al Dockerfile; només s'uneix a `edge` i a la xarxa interna
  `showdown_backend` i `egress`, sense publicar ports. La sortida només és
  necessària per contactar el servidor oficial d'autenticació. Caddy serveix
  `https://<SHOWDOWN_DOMAIN>/` i gestiona l'upgrade WebSocket automàticament.
  La llista d'usuaris privilegiats es desa a
  `${STATE_DIR}/showdown/config/usergroups.csv`. Tot el directori
  `${STATE_DIR}/showdown/config` es munta amb escriptura perquè Showdown hi
  desa fitxers mutables dels connectors (com `avatars.json` i la configuració
  de les sales); la resta del sistema de fitxers del contenidor continua en
  només lectura. El directori s'inclou als backups.
  El build fa servir `images/showdown/package-lock.json` i overrides controlats
  al Dockerfile; després dels canvis cal revisar `npm audit --omit=dev` sobre
  la imatge de producció abans de moure el commit upstream.
  `backdoor` i la consola de desenvolupament estan desactivats; la configuració
  conserva la seguretat estàndard del servidor. El perfil addicional
  `showdown-postgres` activa PostgreSQL només per a equips compartits; el rol
  configurat inicialment requereix un compte autoconfirmat. Les dades SQL es
  bolquen amb `pg_dumpall`; el directori de dades cru queda exclòs de restic.
- **CaptionIt** (`compose/apps/captionit.yml`, perfil `apps`, sota
  `https://<DOMAIN>/captionit/`, Opció B):
  - `captionit-db`: `postgres:17.6-bookworm`, només a `captionit_backend`,
    dades a `${STATE_DIR}/captionit/postgres` (exclòs de restic; el backup és
    `pg_dumpall`), `shared_buffers` baix, healthcheck `pg_isready` per TCP.
    `initdb` crea el rol mínim `captionit_app` (sense superusuari ni BYPASSRLS),
    RLS default-deny, funcions i triggers, i elimina els rols antics.
  - `captionit-api`: build de `backend/` (Java 25 + Spring Boot 4.2.1,
    `eclipse-temurin:25-jre`), a `captionit_backend` + `edge`, sense ports
    publicats, healthcheck `/captionit/api/health`. Context path `/captionit`,
    API `/captionit/api/*`, SSE autenticat `/captionit/api/events`, cookie
    `captionit_session` `HttpOnly`/`Secure`/`SameSite=Lax`/`Path=/captionit`
    amb hash SHA-256 a la BD, comprovacions de sala/amfitrió/fase/torn/vot,
    validació, límit de cos 16 KB, rate limit per IP (600/min general i
    60/min en crear sala o unir-s'hi).
  - `captionit-web`: build multi-etapa (`images/captionit/web.Dockerfile`, Node
    22 → `php:8.3-apache-bookworm`) amb `base: '/captionit/'`; només a `edge`,
    sense ports publicats.
  - `proxy/sites/00-homelab.caddy`: `/captionit/api/*` → `captionit-api:8080`
    conservant el context path i amb `flush_interval -1`; `/captionit/*` →
    `captionit-web:80` amb `handle_path`; `redir /captionit /captionit/ 308`;
    CSP, `X-Frame-Options: DENY`, cache immutable a `/captionit/assets/*` i
    `no-cache` per a la resta; sense compressió a l'SSE.
  - `caddy-local` (`proxy/Caddyfile.local`): `http://captionit.homelab:8080`
    només fa `redir 308` a `https://{$DOMAIN}/captionit/` (la cookie `Secure`
    no funciona per HTTP pla). No es despleguen PostgREST, el vell SSE Node,
    `anon`/`authenticator`, JWT, `pgadmin` ni `swagger`.
- **Apache endurit** (tots els serveis Apache): `images/apache/apache-hardening.conf`
  es munta com a `zz-homelab.conf` per carregar-se després de `security.conf`
  de Debian i carrega `mod_headers` condicionalment (`ServerTokens Prod`,
  `ServerSignature Off`, `TraceEnable Off`, bloqueig de `.git`/fitxers sensibles).

## 6. Secrets i configuració

- `.env` al servidor (`/opt/homelab/.env`, `chown root:docker`, `chmod 640`):
  domini `DOMAIN`, rutes, contrasenyes de MySQL/PostgreSQL
  (`CAPTIONIT_DB_PASSWORD` per al superusuari i `CAPTIONIT_APP_PASSWORD` per al
  rol `captionit_app`), admin de FileBrowser, usuaris i hashes `basic_auth` de
  `caddy-local` (Homepage i Uptime Kuma), credencials `HOMEPAGE_VAR_*`,
  UID/GID i rutes. El grup `docker` pot llegir-lo per executar `docker compose`;
  és equivalent a root, per tant no hi ha d'haver usuaris no confiables en
  aquest grup. **Els hashes bcrypt han d'anar entre cometes simples**
  (`'$2a$14$...'`): Compose interpola els `$` si no es protegeixen i el hash
  arribaria trencat. **El token DDNS no va mai a `.env`**.
- `/etc/homelab/restic-password` (o `RESTIC_PASSWORD_FILE`): contrasenya del
  repo restic, `chmod 600`. Guardeu una còpia fora de la Pi (gestor de
  contrasenyes) per poder recuperar si la Pi mor.
- `/etc/homelab/ddns.env` (`chmod 600`): `DUCKDNS_DOMAINS=amartorells`,
  `DUCKDNS_TOKEN=...` i `PUBLIC_IP_URL`; és l'única ubicació al servidor del
  token DuckDNS. Plantilla versionada sense secret a `scripts/ddns.env.example`.
- Cap secret no va al repositori Git; `.gitignore` exclou `.env`,
  `.local-secrets/`, logs i dades.
