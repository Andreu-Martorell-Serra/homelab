# Homelab Raspberry Pi 5 — servidor domèstic amb enfocament de producció

Base declarativa (Docker Compose + Caddy + FileBrowser + Apache/Tomcat)
per a una Raspberry Pi 5 (8 GB RAM), SSD NVMe d'uns 500 GB i microSD de 128 GB per a
backups/recuperació. Tot el programari és gratuït i open source.

> **Important:** els fitxers són plantilles llestes per adaptar. Tots els valors
> que has de canviar són a `.env` (copia `.env.example` a `.env` al servidor) i
> als llocs marcats amb `CHANGE_ME` o `example.com`.

> **Estat:** els serveis del pla estan implementats al repositori
> (Barcodes, DRAWINGS, SerraSport —pendent de confirmació del client—,
> CaptionIt, AdGuard Home, Uptime Kuma, Homepage i NAS). El que falta és posar
> dominis/DNS, secrets reals, comptes, maquinari i activar perfils al servidor: tot el que
> queda pendent (tasques prèvies, proves a la Pi i optimitzacions) és a
> [`PENDENTS.md`](PENDENTS.md).
> **SerraSport no s'ha de desplegar fins que el client confirmi que vol l'app**;
> si l'aprova, es publicarà amb un domini propi contractat a IONOS o Hostinger
> (no un subdomini del domini principal); si la rebutja, s'eliminarà del homelab.

## 0. Assumpcions i valors a inserir

| Variable / assumpte | Valor assumit | On es canvia |
| --- | --- | --- |
| Sistema operatiu | Raspberry Pi OS Lite 64-bit (Bookworm/Trixie) — [descàrrega oficial](https://www.raspberrypi.com/software/operating-systems/) i [Raspberry Pi Imager](https://www.raspberrypi.com/software/) | Instal·lació |
| Accés públic | IPv4 pública + port forwarding 80/443/tcp i 443/udp al router | Router |
| IP local de la Pi | `192.0.2.10` (reserva DHCP al router) | Router / `LAN_CIDR` |
| Interfície LAN | `end0` (Pi 5; comprova-ho amb `ip -br link`) | `.env` (`LAN_IFACE`) |
| Xarxa local | `192.0.2.10/24` | `.env` (`LAN_CIDR`) |
| Domini propi | `example.com` (subdominis per servei; SerraSport a part, si s'aprova) | `.env` (`DOMAIN`, `*_DOMAIN`) |
| DDNS gratuït | deSEC (`*.dedyn.io`) i/o DuckDNS (`*.duckdns.org`); a deSEC pot ser el `DOMAIN` base amb subdominis `CNAME` | `.env` + `scripts/ddns-update.sh` |
| Dominis de clients | DNS del client apuntant (A/CNAME) a la IP pública / DDNS | `proxy/sites/` + `scripts/add-client-domain.sh` |
| Domini de SerraSport (si s'aprova) | Domini propi contractat a IONOS o Hostinger, amb DNS cap a la IP pública/DDNS | Panell IONOS/Hostinger + `.env` (`SERRASPORT_DOMAIN`) |
| Proxy invers | Caddy 2 (TLS automàtic Let's Encrypt via HTTP-01) | `proxy/` |
| Emmagatzematge de fitxers | `/srv/nas`, accessible amb FileBrowser només per HTTPS darrere Caddy | `compose/filebrowser.yml` |
| Usuari servei | UID/GID `1000` (host `homelab-admin`; FileBrowser) | `.env` (`PUID`, `PGID`) |
| Zona horària | `Europe/Madrid` | `.env` (`TZ`) |
| Ports oberts a Internet | Només 80/tcp, 443/tcp, 443/udp (53 mai!) | UFW + router |
| AdGuard Home | DNS LAN a `LAN_IP:53` (tcp/udp) i panell només LAN via Caddy | `compose/adguard.yml`, `proxy/sites/55-adguard.caddy` |
| Uptime Kuma / Homepage | HTTPS amb `basic_auth` de Caddy | `compose/monitoring.yml`, `65-uptime-kuma.caddy`, `70-homepage.caddy` |
| Alertes d'Uptime Kuma | Correu per SMTP (p. ex. Gmail amb contrasenya d'aplicació); paràmetres a la UI i al gestor de contrasenyes | UI d'Uptime Kuma |
| CaptionIt | Mateix origen `/api` + `/sse`; `basic_auth` a Caddy (fins endureix RLS) | `compose/apps/captionit.yml`, `50-captionit.caddy` |
| SSH | Només claus, només des de LAN (recomanat) | `security/ssh/` + UFW |
| CGNAT | **No** (supòsit; comprova-ho a la Fase 0; si n'hi ha, vegeu `docs/architecture.md#cgnat`) | — |

Si el teu proveïdor et dona IPv4 dinàmica, el bloc IPv4 pública continua sent
vàlid: cal actualitzar el DNS amb DDNS (inclòs) i Caddy renova/emissió els
certificats amb normalitat.

## 1. Arquitectura lògica

```text
                         Internet
                            │  TCP 80/443 + UDP 443 (només aquests!)
                            ▼
                 Router (port forward) ── IPv4 pública / DDNS
                            │
        ┌───────────────────▼──────────────────────────────────────────┐
        │ Raspberry Pi 5 · NVMe ~500 GB · Raspberry Pi OS Lite 64-bit  │
        │                                                              │
        │  UFW + Fail2ban + SSH només claus (host)                     │
        │                                                              │
        │  Docker network "edge" (internal)                            │
        │  ┌────────────────────────────────────────────────────────┐  │
        │  │ caddy  (ports 80/443; també connectat a "egress")      │  │
        │  │  ├─ barcodes.example.com  → barcodes:8080             │  │
        │  │  ├─ drawings.example.com  → drawings-app:8080         │  │
        │  │  ├─ serrasport.example  → serrasport:80 (si s'aprova) │  │
        │  │  ├─ captionit.example.com → web / PostgREST / SSE     │  │
        │  │  ├─ files.example.com     → filebrowser:8080          │  │
        │  │  ├─ home.example.com      → homepage:3000 (auth)      │  │
        │  │  ├─ uptime.example.com    → uptime-kuma:3001 (auth)   │  │
        │  │  ├─ adguard.example.com   → adguard:3000 (només LAN)  │  │
        │  │  └─ cliente.com           → apache-cliente:80         │  │
        │  └────────────────────────────────────────────────────────┘  │
        │       │ edge (internal)                  │ egress (només Caddy)│
        │       ▼                                  ▼                     │
        │  Xarxes internes per projecte (internal: true)                │
        │   drawings_backend  : drawings-app ↔ drawings-mysql           │
        │   captionit_backend : postgrest/sse ↔ captionit-db            │
        │   socket_proxy      : homepage ↔ docker-socket-proxy (ro)     │
        │   <client>_backend  : contenidors del client aïllats          │
        │  monitoring (sortida): uptime-kuma + homepage                 │
        │  dns_egress (sortida): només adguard (upstream DNS)           │
        │                                                              │
        │  filebrowser (edge) ─────────── /srv/nas (NVMe)                │
        │   adguard :53 (LAN_IP, LAN + DOCKER-USER; mai des de WAN)      │
        │                                                              │
        │  Volums/estat persistent a /srv/homelab (NVMe)                │
        │  Backups xifrats restic → /mnt/backup-sd (microSD 128 GB)     │
        └──────────────────────────────────────────────────────────────┘
```

### Xarxes Docker

| Xarxa | Tipus | Membres | Motiu |
| --- | --- | --- | --- |
| `edge` | bridge `internal: true` | Caddy + contenidors publicats | Els contenidors web no tenen sortida a Internet |
| `egress` | bridge normal | Només Caddy | Caddy necessita sortida per ACME/Let's Encrypt |
| `drawings_backend` | internal | `drawings-app`, `drawings-mysql` | La BD mai no és a `edge` |
| `captionit_backend` | internal | `captionit-db`, `captionit-postgrest`, `captionit-sse` | PostgreSQL de CaptionIt mai a `edge` |
| `apache_backend` / `tomcat_backend` | internal | Plantilles | Aïllament de backend/BD per projecte |
| `monitoring` | bridge normal | `uptime-kuma`, `homepage` | Sortida per a alertes i comprovacions HTTPS públiques |
| `dns_egress` | bridge normal | Només `adguard` | AdGuard necessita consultar resolvers upstream |
| `socket_proxy` | internal | `homepage`, `docker-socket-proxy` | Socket Docker en només lectura, aïllat de `edge` |
| `<client>_backend` | internal | Projecte/client nou | Cada client amb la seva xarxa interna |

Només Caddy publica `ports:` a Internet. L'única excepció és **AdGuard Home**,
que publica `53/tcp` i `53/udp` enllaçats a `${LAN_IP}` (mai el 3000) i es
filtra amb UFW i la cadena `DOCKER-USER` (`scripts/apply-docker-user.sh` +
`systemd/homelab-firewall.service`). La resta de serveis no publiquen ports;
es comuniquen per nom de servei dins de les xarxes Docker. FileBrowser accedeix
a les dades de `/srv/nas` des de la xarxa `edge`; AdGuard publica DNS només a
`${LAN_IP}` i UFW/`DOCKER-USER` en limiten l'accés a la LAN.

### Disc (NVMe ~500 GB)

Esquema recomanat amb LVM (script destructiu d'exemple a `scripts/00-partition-nvme.sh`):

| Volum | Mida aprox. | Muntatge | Contingut |
| --- | --- | --- | --- |
| `/dev/nvme0n1p1` | 512 MB | `/boot/firmware` | firmware/boot |
| `vg0/lv_root` | 64 GB | `/` | SO, `/opt/homelab`, `/opt/apps`, `/srv/homelab` |
| `vg0/lv_docker` | 128 GB | `/var/lib/docker` | imatges, build cache, volums Docker |
| `vg0/lv_nas` | la resta (~275 GB) | `/srv/nas` | dades accessibles amb FileBrowser |

`/srv/homelab` (estat de contenidors) pot viure a `lv_root` o, si vols, moure's
a `lv_docker`/un LV propi. La microSD de 128 GB (uns 119 GiB visibles) es munta
a `/mnt/backup-sd`
(`ext4`, `noatime`, `nofail`) per a restic. No es fan servir particions de swap
a la SD: el coixí de memòria és zram (25 % de la RAM, `lz4`, prioritat 100) +
swapfile de 4 GB al NVMe (`/swapfile`, prioritat 10), implementat a
`scripts/apply-host-tuning.sh` (mai swap a la microSD).

### RAM (8 GB) — pressupost amb tots els serveis

Els valors són **límits** (`mem_limit`) i **consum real estimat**; el consum
normal és inferior als límits. Tots els serveis del pla ja estan implementats
al compose i s'activen amb els perfils `apps` i `monitoring` (i `serrasport`
a part, només si el client aprova l'app; les plantilles queden a `templates`).

| Component | Estat | `mem_limit` | Consum real ~0 trànsit |
| --- | --- | --- | --- |
| Sistema + Docker + UFW/Fail2ban | ara | ~0,7 GB (reservat) | 0,45–0,6 GB |
| Caddy | ara | 256 MB | 30–50 MB |
| FileBrowser | ara | 256 MB | 15–30 MB |
| Barcodes (Java) | ara | 512 MB | 250–400 MB |
| DRAWINGS app | ara | 768 MB | 300–450 MB |
| DRAWINGS MySQL | ara | 1 GB | 350–550 MB |
| SerraSport | pendent de confirmació del client | 256 MB | 10–25 MB |
| CaptionIt web | implementat | 128 MB | 10–25 MB |
| CaptionIt PostgREST | implementat | 128 MB | 15–30 MB |
| CaptionIt SSE | implementat | 256 MB | 40–80 MB |
| CaptionIt PostgreSQL | implementat | 768 MB | 100–180 MB |
| AdGuard Home | implementat | 256 MB | 40–80 MB |
| Uptime Kuma | implementat | 256 MB | 120–200 MB |
| Homepage | implementat | 256 MB | 120–220 MB |
| docker-socket-proxy | implementat | 64 MB | 10–20 MB |
| Plantilles Apache/PHP i Tomcat | opcional | 256 MB + 768 MB | no engegar amb la resta |

**Totals orientatius (amb SerraSport si el client l'aprova):**

| Escenari | RAM |
| --- | --- |
| Límits totals (incl. SO ~0,7 GB) | ~5,7–6,1 GB |
| Consum real amb **0 trànsit** | ~1,8–3,1 GB (típic ~2,5 GB) |
| Consum real amb **poc trànsit** | ~2,6–4,4 GB (típic ~3,6 GB) |
| Consum real amb **10 usuaris simultanis per app** | ~3,7–5,9 GB (típic ~4,5–5 GB) |

- Amb 10 usuaris simultanis per aplicació el límit real serà la CPU (4 nuclis)
  i la xarxa, no la RAM; els serveis més pesats (DRAWINGS+MySQL, CaptionIt) poden
  tocar els límits.
- Els **pics de build** (npm/Maven/Docker build) són puntuals i només passen en
  desplegar o actualitzar; no es recompila en reiniciar. Fer els builds d'un a un.
- Les optimitzacions del **bloc 1** ja estan aplicades al repositori (límits de
  logs Docker, tuning de JVM/MySQL/Spring, compressió i cache a Caddy
  i rate limit amb una imatge pròpia de Caddy) i poden
  baixar el consum real a ~3,5–4,5 GB en l'escenari de 10 usuaris. El que queda
  pendent (executar `scripts/apply-host-tuning.sh` a la Pi, ajustos
  d'interfície d'Uptime Kuma/AdGuard/Homepage i millores de codi de projecte)
  és a [`PENDENTS.md`](PENDENTS.md) (§7).
- Coixí de memòria: zram + swapfile de 4 GB al NVMe (mai a la microSD) via
  `scripts/apply-host-tuning.sh`, amb `vm.swappiness=10` i `journald` limitat a
  500 MB.

## 2. Projectes en aquest directori (inventari)

Vegeu `docs/projects-inventory.md` per detall. Resum:

| Projecte | Tipus | Desplegament a homelab |
| --- | --- | --- |
| `Barcodes` | Java 25, servidor HTTP propi + web estàtica | `compose/apps/barcodes.yml` (llest) |
| `DRAWINGS` | Spring Boot + MySQL 8.4 | `compose/apps/drawings.yml` (llest) |
| `SerraSport` | Web estàtica Vite | Pendent de confirmació del client; desplegar només si l'aprova, amb un domini propi de IONOS o Hostinger. Si la rebutja, eliminar-la del homelab. |
| `CaptionIt` | PostgreSQL 17 + PostgREST + SSE Node + frontend Vite (build de producció) | `compose/apps/captionit.yml` + `50-captionit.caddy` (mateix origen `/api` i `/sse`, `basic_auth` a Caddy) |
| AdGuard Home | DNS/bloqueig LAN (servei nou) | `compose/adguard.yml` + `55-adguard.caddy` (53 LAN + panell només LAN) |
| Uptime Kuma | Monitoratge i alertes (servei nou) | `compose/monitoring.yml` + `65-uptime-kuma.caddy` |
| Homepage | Panell d'inici (servei nou) | `compose/monitoring.yml` + `70-homepage.caddy` + `homepage/config/` |

## 3. Estructura de carpetes

```text
homelab/
├── compose.yaml                  # orquestrador (include de mòduls)
├── compose/
│   ├── proxy.yml                 # Caddy
│   ├── filebrowser.yml           # FileBrowser (HTTPS darrere Caddy)
│   ├── adguard.yml               # AdGuard Home (perfil "monitoring")
│   ├── monitoring.yml            # Uptime Kuma, Homepage i docker-socket-proxy
│   ├── apps/                     # Un fitxer per projecte/client
│   │   ├── barcodes.yml
│   │   ├── drawings.yml
│   │   ├── serrasport.yml
│   │   └── captionit.yml
│   └── templates/                # Plantilles per nous projectes
│       ├── apache-php.yml
│       └── tomcat.yml
├── proxy/
│   ├── Caddyfile
│   └── sites/                    # Un fitxer .caddy per domini
├── homepage/config/              # Plantilles YAML de Homepage ({{HOMEPAGE_VAR_*}})
├── images/
│   ├── apache/                   # php.ini i hardening Apache
│   ├── caddy/Dockerfile          # Caddy 2.10.2 + caddy-ratelimit (rate_limit)
│   ├── captionit/web.Dockerfile  # build de producció del frontend (Node -> Apache)
├── nas/
│   └── filebrowser/settings.json
├── security/
│   ├── ssh/99-homelab-hardening.conf
│   ├── ufw/README.md             # UFW + DOCKER-USER (AdGuard 53 només LAN)
│   └── fail2ban/                 # jail.local + filtre Caddy + acció DOCKER-USER
├── sites/template/index.php      # Pàgina de prova Apache/PHP
├── tomcat/webapps/               # WAR per a la plantilla Tomcat
├── systemd/                      # Timers backups + DDNS + homelab-firewall
├── scripts/                      # Bootstrap, secrets, alta domini, backup, restore, check
├── backups/restic-excludes.txt
├── docs/                         # Arquitectura, instal·lació, backups, checklist
├── PENDENTS.md                   # Fitxer únic: tasques prèvies, pendents al servidor i optimitzacions
└── .env.example
```

## 4. Posada en marxa ràpida (resum; detall a `docs/install.md`)

```bash
# Al servidor (usuari amb sudo), repo copiat a /opt/homelab
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y ufw fail2ban restic git curl
curl -fsSL https://get.docker.com | sudo sh   # Docker Engine + Compose plugin
sudo cp /opt/homelab/.env.example /opt/homelab/.env && sudo chown root:docker /opt/homelab/.env && sudo chmod 640 /opt/homelab/.env
sudo nano /opt/homelab/.env                 # posa els TEUS valors i secrets
sudo /opt/homelab/scripts/bootstrap-host.sh # crea directoris i permisos
sudo /opt/homelab/scripts/apply-host-tuning.sh # zram + swapfile NVMe + sysctl + fstrim
sudo /opt/homelab/scripts/apply-ufw.sh      # UFW + cadena DOCKER-USER (53 només LAN)
# Per a tots els serveis: COMPOSE_PROFILES=apps,monitoring a .env
cd /opt/homelab && sudo docker compose up -d --build
sudo /opt/homelab/scripts/init-filebrowser.sh
sudo /opt/homelab/scripts/healthcheck.sh
```

Apliqueu després seguretat d'host (`docs/install.md` fases 2–3) i activeu els
timers de DDNS i backups (`systemd/`).

> **Nota:** els `build` de les imatges pròpies es fan una vegada en desplegar o
> quan s'actualitza codi/imatges; reiniciar contenidors o la Pi no recompila res.
> No engegueu les plantilles Apache/PHP i Tomcat alhora que la resta de serveis.

## 5. Documentació

- [`PENDENTS.md`](PENDENTS.md) — fitxer únic amb tot el que queda pendent: tasques prèvies, activació al servidor, proves a la Pi i optimitzacions.
- [`docs/architecture.md`](docs/architecture.md) — flux multidomini, DDNS, xarxes, disc i RAM, CGNAT.
- [`docs/install.md`](docs/install.md) — pla per fases (NVMe, seguretat, Docker, proxy+TLS, projectes i FileBrowser).
- [`docs/backup-restore.md`](docs/backup-restore.md) — restic a microSD, retenció i recuperació.
- [`docs/checklist.md`](docs/checklist.md) — comprovacions de salut, logs, TLS, nou domini de client.
- [`docs/new-client-domain.md`](docs/new-client-domain.md) — alta pas a pas d'un domini de client.
- [`docs/projects-inventory.md`](docs/projects-inventory.md) — anàlisi dels projectes de `C:\GIT`.

## Verificacions fetes en generar aquests fitxers

- `docker compose config --quiet` amb `.env.example` (perfils `apps` i tots
  els perfils actius): OK.
- `caddy validate` amb la imatge pròpia `homelab/caddy:local` (Caddy 2.10.2 +
  `caddy-ratelimit`, `images/caddy/Dockerfile`) i els 7 llocs actius (amb
  `30-serrasport.caddy.disabled` pendent del client): `Valid configuration`;
  `caddy list-modules` inclou `http.handlers.rate_limit`.
  Prova de fum amb el `Caddyfile` de prova: `429 Too Many Requests` en superar
  el límit, `encode zstd gzip` comprimeix HTML/JSON i respecta les respostes
  que ja arriben comprimides (no les recomprimeix).
- **Bloc 1 d'optimitzacions**: límits de logs Docker (`10m` × 3) als 16 serveis
  dels 10 mòduls compose; flags de JVM de Barcodes/DRAWINGS validats amb
  `eclipse-temurin:25-jre`; flags de MySQL validats amb
  `mysqld --validate-config`; `Cache-Control` i `encode` a Caddy validats
  (SerraSport/CaptionIt: `/assets/*` immutable i HTML `no-cache`; CaptionIt
  sense `encode` a `/sse/*`); script
  `apply-host-tuning.sh` validat amb `bash -n` (zram, swapfile NVMe, sysctl,
  journald i fstrim); YAML de Homepage validat i nota de refresc verificada al
  codi de v2.10.0.
- Sintaxi de tots els scripts `.sh` (`bash -n`): OK; finals de línia LF.
- FileBrowser `v2.31.2` provat amb `settings.json`: login correcte `200`,
  contrasenya incorrecta `403`, i el filtre `caddy-auth` coincideix amb el log
  JSON de Caddy per a `401/403` a `/api/login`.
- Apache (`php:8.3-apache-bookworm`) i Tomcat (`tomcat:11-jdk21-temurin`)
  provats en mode `read_only` amb les capacitats indicades; `.git` bloquejat
  per Apache; WAR servit per Tomcat des de `webapps` en només lectura.
- Manifest multi-arch/arm64 comprovat per a `caddy`, `filebrowser`,
  `php:8.3-apache-bookworm`, `mysql:8.4`, `tomcat:11-jdk21-temurin`,
  `debian:bookworm-slim`, `eclipse-temurin:25-jre`, `adguard/adguardhome:v1.0.2`,
  `louislam/uptime-kuma:2.5.13`, `ghcr.io/gethomepage/homepage:v2.10.0`,
  `ghcr.io/tecnativa/docker-socket-proxy:3.4`, `postgres:17.6-bookworm` i
  `postgrest/postgrest:v16.8`.
- **CaptionIt** (prova de fum amb Docker): imatges `homelab/captionit-web:local`
  i `homelab/captionit-sse:local` construïdes; pila completa (PostgreSQL 17.6,
  PostgREST v16.8, SSE i web) provada a través de Caddy: `401` sense auth o amb
  contrasenya incorrecta, `200` amb auth, `/` i `/room/` `200`, `/api/templates`
  JSON sense capçaleres CORS, preflight `OPTIONS` sense `Access-Control-Allow-Origin`,
  cos > 256 KB → `413`, `/sse/health` `200` i `/sse/events` obert més de 2 minuts
  amb keepalives. Els scripts `initdb` (49 plantilles) i rols `anon`/`authenticator`/
  `game_writer` verificats.
- **Homepage** v2.10.0: `200` amb `Host` permès i `400` amb Host no permès;
  plantilles YAML carregades amb substitució `{{HOMEPAGE_VAR_*}}` (cap placeholder
  literal); `docker-socket-proxy` 3.4: `/version` i `/containers/json` `200`,
  `/images/json` `403`.
- **AdGuard Home** v1.0.2: primera execució i instal·lació via API provades;
  resolució DNS real per `127.0.0.1:53` (port publicat a `LAN_IP`), `AdGuardHome.yaml`
  persistent a `${STATE_DIR}/adguard/conf` i panell servit via Caddy (allowlist
  `private_ranges`).
- **Uptime Kuma** 2.5.13: arrenca en mode assistent amb SQLite a
  `${STATE_DIR}/uptime-kuma` (volum local NVMe), `read_only` i healthcheck OK.
- **SerraSport** (prova temporal, no desplegada; pendent de confirmació del
  client; si s'aprova, amb domini propi contractat a IONOS o Hostinger):
  `npm ci && npm run build` provat en una còpia temporal; `dist/` amb
  rutes `/assets/...` (base `/`) servit correctament per l'Apache endurit.
- **Apache endurit**: `mod_headers` carregat condicionalment i configuració
  muntada com a `zz-homelab.conf` (després de `security.conf`) perquè
  `ServerTokens Prod` i les capçaleres `Cache-Control` tinguin efecte.
- **Hashes bcrypt al `.env`**: comprovat que Compose interpola `$` als valors
  del `.env`; els hashes de `basic_auth` han d'anar entre cometes simples (tal
  com mostra `.env.example`) perquè arribin intactes al contenidor.
- **Fail2ban `caddy-auth`**: regex verificada contra una línia real del log
  JSON de Caddy (`"remote_ip"`, `"remote_port"`, `"status":401`).

## Notes de seguretat

- Docker publica ports via iptables i pot saltar-se UFW. Per això **només**
  Caddy té `ports:` públics (80/443) i AdGuard publica `53/tcp` i `53/udp`
  enllaçats a `${LAN_IP}`, filtrats per UFW i per la cadena `DOCKER-USER`
  (`scripts/apply-docker-user.sh`, reaplicada al boot per
  `systemd/homelab-firewall.service`). Vegeu `security/ufw/README.md`.
- Els contenidors corren amb `cap_drop: ALL`, `no-new-privileges`, límits de
  memòria/PID i, quan és possible, `read_only: true`.
- Els secrets (`.env`, contrasenyes de restic) no es committegen; `.gitignore`
  els exclou.
- FileBrowser no publica cap port: només és accessible per HTTPS a través de
  Caddy, amb contrasenya forta i Fail2ban vigilant els 401/403 de `/api/login`.
- CaptionIt, Homepage i Uptime Kuma estan protegits amb `basic_auth` de Caddy
  (els 401 repetits entren al filtre `caddy-auth`). CaptionIt **no** és apte per
  exposició oberta sense auth: els endpoints `/broadcast`, `/answers` i `/votes`
  del SSE no tenen autenticació i les RLS són permissives; el `basic_auth` i el
  `rate_limit` de Caddy (120 peticions/minut per IP) són la protecció per defecte
  fins que s'endureixi l'aplicació.
- El panell d'AdGuard només és accessible des d'IPs privades (`private_ranges` a
  Caddy); el port 3000 no es publica mai i el 53 no s'ha de reenviar mai al router.
