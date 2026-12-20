# Homelab Raspberry Pi 5 — servidor domèstic amb enfocament de producció

Base declarativa (Docker Compose + Caddy + Samba/NFS + FileBrowser + Apache/Tomcat)
per a una Raspberry Pi 5 (8 GB RAM), SSD NVMe d'1 TB i microSD de 64 GB per a
backups/recuperació. Tot el programari és gratuït i open source.

> **Important:** els fitxers són plantilles llestes per adaptar. Tots els valors
> que has de canviar són a `.env` (copia `.env.example` a `.env` al servidor) i
> als llocs marcats amb `CHANGE_ME` o `example.com`.

> **Estat:** tots els serveis del pla ja estan implementats al repositori
> (Barcodes, DRAWINGS, SerraSport, Portfolio, FlappyBird, CaptionIt, AdGuard
> Home, Uptime Kuma, Homepage i NAS). El que falta és posar dominis/DNS,
> secrets reals i activar perfils al servidor: vegeu [`PENDENTS.md`](PENDENTS.md).
> Les optimitzacions proposades (encara no aplicades) són a
> [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md). El que es pot deixar
> preparat abans de tenir la Raspberry Pi és a
> [`ABANS_DE_LA_RASPBERRY.md`](ABANS_DE_LA_RASPBERRY.md).

## 0. Assumpcions i valors a inserir

| Variable / assumpte | Valor assumit | On es canvia |
| --- | --- | --- |
| Sistema operatiu | Raspberry Pi OS Lite 64-bit (Bookworm/Trixie) | Instal·lació |
| Accés públic | IPv4 pública + port forwarding 80/443/tcp i 443/udp al router | Router |
| IP local de la Pi | `192.0.2.10` (reserva DHCP al router) | Router / `LAN_CIDR` |
| Interfície LAN | `end0` (Pi 5; comprova-ho amb `ip -br link`) | `.env` (`LAN_IFACE`) |
| Xarxa local | `192.0.2.10/24` | `.env` (`LAN_CIDR`) |
| Domini propi | `example.com` (subdominis per servei) | `.env` (`DOMAIN`, `*_DOMAIN`) |
| DDNS gratuït | deSEC (`*.dedyn.io`) i/o DuckDNS (`*.duckdns.org`) | `.env` + `scripts/ddns-update.sh` |
| Dominis de clients | DNS del client apuntant (A/CNAME) a la IP pública / DDNS | `proxy/sites/` + `scripts/add-client-domain.sh` |
| Proxy invers | Caddy 2 (TLS automàtic Let's Encrypt via HTTP-01) | `proxy/` |
| NAS | Samba (SMB2/3, només TCP 445) + NFSv4, només LAN | `compose/nas-*.yml` |
| Accés web al NAS | FileBrowser només per HTTPS darrere Caddy | `compose/filebrowser.yml` |
| Usuari servei | UID/GID `1000` (host `deploy`; dins Samba/NFS es diu `nas`) | `.env` (`PUID`, `PGID`) |
| Zona horària | `Europe/Madrid` | `.env` (`TZ`) |
| Ports oberts a Internet | Només 80/tcp, 443/tcp, 443/udp (53 mai!) | UFW + router |
| AdGuard Home | DNS LAN a `LAN_IP:53` (tcp/udp) i panell només LAN via Caddy | `compose/adguard.yml`, `proxy/sites/55-adguard.caddy` |
| Uptime Kuma / Homepage | HTTPS amb `basic_auth` de Caddy | `compose/monitoring.yml`, `65-uptime-kuma.caddy`, `70-homepage.caddy` |
| CaptionIt | Mateix origen `/api` + `/sse`; `basic_auth` a Caddy (fins endureix RLS) | `compose/apps/captionit.yml`, `50-captionit.caddy` |
| FlappyBird | Export web estàtic extret amb `scripts/extract-flappybird.sh` | `compose/apps/flappybird.yml`, `45-flappybird.caddy` |
| SSH | Només claus, només des de LAN (recomanat) | `security/ssh/` + UFW |
| CGNAT | **No** (si canvia, vegeu `docs/architecture.md#cgnat`) | — |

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
        │ Raspberry Pi 5 · NVMe 1 TB · Raspberry Pi OS Lite 64-bit     │
        │                                                              │
        │  UFW + Fail2ban + SSH només claus (host)                     │
        │                                                              │
        │  Docker network "edge" (internal)                            │
        │  ┌────────────────────────────────────────────────────────┐  │
        │  │ caddy  (ports 80/443; també connectat a "egress")      │  │
        │  │  ├─ barcodes.example.com  → barcodes:8080             │  │
        │  │  ├─ drawings.example.com  → drawings-app:8080         │  │
        │  │  ├─ serrasport.example.com→ serrasport:80             │  │
        │  │  ├─ portfolio.example.com → portfolio:80 (opcional)   │  │
        │  │  ├─ flappy.example.com    → flappybird:80             │  │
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
        │  Host network (només LAN, filtrat per UFW):                    │
        │   samba  :445  (SMB2/3)     ─┐                                │
        │   nfs    :2049              ─┼─ /srv/nas  (NVMe)               │
        │   filebrowser (edge)        ─┘   (bind mount mateix directori) │
        │   adguard :53 (LAN_IP, LAN + DOCKER-USER; mai des de WAN)      │
        │                                                              │
        │  Volums/estat persistent a /srv/homelab (NVMe)                │
        │  Backups xifrats restic → /mnt/backup-sd (microSD 64 GB)      │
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
es comuniquen per nom de servei dins de les xarxes Docker. Samba i NFS usen
`network_mode: host` perquè SMB/NFS necessiten el stack de xarxa de l'host; UFW
bloqueja qualsevol accés fora de `LAN_CIDR`.

### Disc (NVMe 1 TB)

Esquema recomanat amb LVM (script destructiu d'exemple a `scripts/00-partition-nvme.sh`):

| Volum | Mida aprox. | Muntatge | Contingut |
| --- | --- | --- | --- |
| `/dev/nvme0n1p1` | 512 MB | `/boot/firmware` | firmware/boot |
| `vg0/lv_root` | 64 GB | `/` | SO, `/opt/homelab`, `/opt/apps`, `/srv/homelab` |
| `vg0/lv_docker` | 128 GB | `/var/lib/docker` | imatges, build cache, volums Docker |
| `vg0/lv_nas` | ~800 GB | `/srv/nas` | dades NAS (Samba/NFS/FileBrowser) |

`/srv/homelab` (estat de contenidors) pot viure a `lv_root` o, si vols, moure's
a `lv_docker`/un LV propi. La microSD de 64 GB es munta a `/mnt/backup-sd`
(`ext4`, `noatime`, `nofail`) per a restic. No es fan servir particions de swap
a la SD; swap opcional a NVMe o zram.

### RAM (8 GB) — pressupost amb tots els serveis

Els valors són **límits** (`mem_limit`) i **consum real estimat**; el consum
normal és inferior als límits. Tots els serveis del pla ja estan implementats
al compose (Portfolio i FlappyBird depenen del perfil `sites`; la resta,
d'`apps`/`nfs`/`monitoring`).

| Component | Estat | `mem_limit` | Consum real ~0 trànsit |
| --- | --- | --- | --- |
| Sistema + Docker + UFW/Fail2ban | ara | ~0,7 GB (reservat) | 0,45–0,6 GB |
| Caddy | ara | 256 MB | 30–50 MB |
| FileBrowser | ara | 256 MB | 15–30 MB |
| Samba | ara | 256 MB | 25–40 MB |
| NFS | ara | 256 MB | 15–30 MB |
| Barcodes (Java) | ara | 512 MB | 250–400 MB |
| DRAWINGS app | ara | 768 MB | 300–450 MB |
| DRAWINGS MySQL | ara | 1 GB | 350–550 MB |
| SerraSport | ara | 256 MB | 10–25 MB |
| Portfolio | implementat (`sites`) | 128 MB | 10–25 MB |
| FlappyBird | implementat (`sites`) | 128 MB | 15–35 MB |
| CaptionIt web | implementat | 128 MB | 10–25 MB |
| CaptionIt PostgREST | implementat | 128 MB | 15–30 MB |
| CaptionIt SSE | implementat | 128–256 MB | 40–80 MB |
| CaptionIt PostgreSQL | implementat | 768 MB–1 GB | 100–180 MB |
| AdGuard Home | implementat | 256 MB | 40–80 MB |
| Uptime Kuma | implementat | 256 MB | 120–200 MB |
| Homepage | implementat | 256 MB | 120–220 MB |
| docker-socket-proxy | implementat | 64 MB | 10–20 MB |
| Plantilles Apache/PHP i Tomcat | opcional | 256 MB + 768 MB | no engegar amb la resta |

**Totals orientatius (amb tots els serveis nous i Portfolio/FlappyBird):**

| Escenari | RAM |
| --- | --- |
| Límits totals (incl. SO ~0,7 GB) | ~6,4–6,8 GB |
| Consum real amb **0 trànsit** | ~2,0–3,1 GB (típic ~2,5 GB) |
| Consum real amb **poc trànsit** | ~2,8–4,4 GB (típic ~3,6 GB) |
| Consum real amb **10 usuaris simultanis per app** | ~3,9–5,9 GB (típic ~4,5–5 GB) |

- Amb 10 usuaris simultanis per aplicació el límit real serà la CPU (4 nuclis)
  i la xarxa, no la RAM; els serveis més pesats (DRAWINGS+MySQL, CaptionIt) poden
  tocar els límits.
- Els **pics de build** (npm/Maven/Docker build) són puntuals i només passen en
  desplegar o actualitzar; no es recompila en reiniciar. Fer els builds d'un a un.
- Les optimitzacions pendents (poden baixar el consum real a ~3,5–4,5 GB en
  l'escenari de 10 usuaris) són a
  [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md).
- Recomanat: zram/swap al NVMe (mai a la microSD) com a coixí davant pics.

## 2. Projectes en aquest directori (inventari)

Vegeu `docs/projects-inventory.md` per detall. Resum:

| Projecte | Tipus | Desplegament a homelab |
| --- | --- | --- |
| `Barcodes` | Java 25, servidor HTTP propi + web estàtica | `compose/apps/barcodes.yml` (llest) |
| `DRAWINGS` | Spring Boot + MySQL 8.4 | `compose/apps/drawings.yml` (llest) |
| `SerraSport` | Web estàtica Vite | `compose/apps/serrasport.yml` (build previ) |
| `Portfolio` | HTML/CSS/JS estàtic | `compose/apps/portfolio.yml` + `35-portfolio.caddy.disabled` (preparat; cal activar perfil `sites` i renombrar el `.caddy`) |
| `Template-SpringBoot` | Plantilla Spring Boot + MySQL | Copiar patró de DRAWINGS quan es personalitzi |
| `Template-vite` | Plantilla Vite/Tailwind | Igual que SerraSport quan es personalitzi |
| `CaptionIt` | PostgreSQL 17 + PostgREST + SSE Node + frontend Vite (build de producció) | `compose/apps/captionit.yml` + `50-captionit.caddy` (mateix origen `/api` i `/sse`, `basic_auth` a Caddy) |
| `FlappyBird` | Joc Godot amb export web estàtic | `compose/apps/flappybird.yml` + `45-flappybird.caddy`; extreure amb `scripts/extract-flappybird.sh` |
| `Andreu-Martorell-Serra` | README de perfil | No es desplega |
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
│   ├── nas-samba.yml             # Samba (host network, LAN)
│   ├── nas-nfs.yml               # NFS (perfil "nfs")
│   ├── adguard.yml               # AdGuard Home (perfil "monitoring")
│   ├── monitoring.yml            # Uptime Kuma, Homepage i docker-socket-proxy
│   ├── apps/                     # Un fitxer per projecte/client
│   │   ├── barcodes.yml
│   │   ├── drawings.yml
│   │   ├── serrasport.yml
│   │   ├── portfolio.yml
│   │   ├── flappybird.yml
│   │   └── captionit.yml
│   └── templates/                # Plantilles per nous projectes
│       ├── apache-php.yml
│       └── tomcat.yml
├── proxy/
│   ├── Caddyfile
│   └── sites/                    # Un fitxer .caddy per domini
├── homepage/config/              # Plantilles YAML de Homepage ({{HOMEPAGE_VAR_*}})
├── images/
│   ├── apache/                   # php.ini, hardening Apache, flappybird.conf
│   ├── captionit/web.Dockerfile  # build de producció del frontend (Node -> Apache)
│   ├── samba/                    # Dockerfile + entrypoint
│   └── nfs/                      # Dockerfile + entrypoint + exports (arm64)
├── nas/
│   ├── samba/smb.conf.template
│   ├── nfs/exports.host          # Fallback NFS natiu a l'host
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
├── PENDENTS.md                   # Requisits i decisions per activar tots els serveis
├── OPTIMITSACIO_PENDENT.md       # Optimitzacions proposades (encara no aplicades)
├── ABANS_DE_LA_RASPBERRY.md      # Tasques possibles abans de tenir la Raspberry Pi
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
sudo /opt/homelab/scripts/apply-ufw.sh      # UFW + cadena DOCKER-USER (53 només LAN)
# Per a tots els serveis: COMPOSE_PROFILES=apps,nfs,sites,monitoring a .env
# (abans cal executar scripts/extract-flappybird.sh per generar FlappyBird/web)
cd /opt/homelab && sudo docker compose up -d --build
sudo /opt/homelab/scripts/init-filebrowser.sh
sudo /opt/homelab/scripts/set-samba-user.sh
sudo /opt/homelab/scripts/healthcheck.sh
```

Apliqueu després seguretat d'host (`docs/install.md` fases 2–3) i activeu els
timers de DDNS i backups (`systemd/`).

> **Nota:** els `build` de les imatges pròpies es fan una vegada en desplegar o
> quan s'actualitza codi/imatges; reiniciar contenidors o la Pi no recompila res.
> No engegueu les plantilles Apache/PHP i Tomcat alhora que la resta de serveis.

## 5. Documentació

- [`PENDENTS.md`](PENDENTS.md) — estat i requisits per tenir tots els serveis actius.
- [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md) — optimitzacions pendents de RAM, CPU i I/O.
- [`ABANS_DE_LA_RASPBERRY.md`](ABANS_DE_LA_RASPBERRY.md) — què es pot deixar preparat abans de tenir la Raspberry Pi.
- [`docs/architecture.md`](docs/architecture.md) — flux multidomini, DDNS, xarxes, disc i RAM, CGNAT.
- [`docs/install.md`](docs/install.md) — pla per fases (NVMe, seguretat, Docker, proxy+TLS, Apache/Tomcat, NAS).
- [`docs/backup-restore.md`](docs/backup-restore.md) — restic a microSD, retenció i recuperació.
- [`docs/checklist.md`](docs/checklist.md) — comprovacions de salut, logs, TLS, nou domini de client.
- [`docs/new-client-domain.md`](docs/new-client-domain.md) — alta pas a pas d'un domini de client.
- [`docs/projects-inventory.md`](docs/projects-inventory.md) — anàlisi dels projectes de `C:\GIT`.

## Verificacions fetes en generar aquests fitxers

- `docker compose config --quiet` amb `.env.example` (perfils `apps,nfs` i tots
  els perfils actius): OK.
- `caddy validate` (imatge `caddy:2.10.2`) amb el `Caddyfile` i els llocs
  actius: `Valid configuration`.
- Sintaxi de tots els scripts `.sh` (`bash -n`): OK; finals de línia LF.
- FileBrowser `v2.31.2` provat amb `settings.json`: login correcte `200`,
  contrasenya incorrecta `403`, i el filtre `caddy-auth` coincideix amb el log
  JSON de Caddy per a `401/403` a `/api/login`.
- Apache (`php:8.3-apache-bookworm`) i Tomcat (`tomcat:11-jdk21-temurin`)
  provats en mode `read_only` amb les capacitats indicades; `.git` bloquejat
  per Apache; WAR servit per Tomcat des de `webapps` en només lectura.
- Imatge NFS pròpia construïda i provada (exportació NFSv4 generada);
  `testparm` valida el `smb.conf` renderitzat de Samba.
- Manifest multi-arch/arm64 comprovat per a `caddy`, `filebrowser`,
  `php:8.3-apache-bookworm`, `mysql:8.4`, `tomcat:11-jdk21-temurin`,
  `debian:bookworm-slim`, `eclipse-temurin:25-jre`, `adguard/adguardhome:v1.0.2`,
  `louislam/uptime-kuma:2.5.13`, `ghcr.io/gethomepage/homepage:v2.10.0`,
  `ghcr.io/tecnativa/docker-socket-proxy:3.4`, `postgres:17.6-bookworm` i
  `postgrest/postgrest:v16.8`. El servidor NFS és imatge propi arm64 (no es fa
  servir cap imatge antic només-amd64).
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
- **FlappyBird**: `scripts/extract-flappybird.sh` extreu el ZIP i renombra
  `Flappy Bird.html` → `index.html`; Apache serveix `.wasm` com `application/wasm`,
  `.pck` com `application/octet-stream`, JS com `text/javascript` i aplica
  `Cache-Control`; `Server: Apache` (sense versió).
- **SerraSport**: `npm ci && npm run build` provat en una còpia temporal;
  `dist/` amb rutes `/assets/...` (base `/`) servit correctament per l'Apache
  endurit.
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
  del SSE no tenen autenticació i les RLS són permissives; el `basic_auth` és la
  protecció per defecte fins que s'endureixi l'aplicació.
- El panell d'AdGuard només és accessible des d'IPs privades (`private_ranges` a
  Caddy); el port 3000 no es publica mai i el 53 no s'ha de reenviar mai al router.
