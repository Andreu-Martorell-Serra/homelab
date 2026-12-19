# Homelab Raspberry Pi 5 — servidor domèstic amb enfocament de producció

Base declarativa (Docker Compose + Caddy + Samba/NFS + FileBrowser + Apache/Tomcat)
per a una Raspberry Pi 5 (8 GB RAM), SSD NVMe d'1 TB i microSD de 64 GB per a
backups/recuperació. Tot el programari és gratuït i open source.

> **Important:** els fitxers són plantilles llestes per adaptar. Tots els valors
> que has de canviar són a `.env` (copia `.env.example` a `.env` al servidor) i
> als llocs marcats amb `CHANGE_ME` o `example.com`.

> **Pendents:** la llista actualitzada del que falta per activar tots els
> serveis (Portfolio, FlappyBird, CaptionIt, AdGuard Home, Uptime Kuma,
> Homepage i els existents) és a [`PENDENTS.md`](PENDENTS.md). Les
> optimitzacions proposades (encara no aplicades) són a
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
| Ports oberts a Internet | Només 80/tcp, 443/tcp, 443/udp | UFW + router |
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
        │  │  ├─ portfolio.example.com → portfolio:80              │  │
        │  │  ├─ files.example.com     → filebrowser:8080          │  │
        │  │  └─ cliente.com           → apache-cliente:80         │  │
        │  └────────────────────────────────────────────────────────┘  │
        │       │ edge (internal)                  │ egress (només Caddy)│
        │       ▼                                  ▼                     │
        │  Xarxes internes per projecte (internal: true)                │
        │   drawings_backend : drawings-app ↔ drawings-mysql            │
        │   <client>_backend : contenidors del client aïllats           │
        │                                                              │
        │  Host network (només LAN, filtrat per UFW):                    │
        │   samba  :445  (SMB2/3)     ─┐                                │
        │   nfs    :2049              ─┼─ /srv/nas  (NVMe)               │
        │   filebrowser (edge)        ─┘   (bind mount mateix directori) │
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
| `apache_backend` / `tomcat_backend` | internal | Plantilles | Aïllament de backend/BD per projecte |
| `<client>_backend` | internal | Projecte/client nou | Cada client amb la seva xarxa interna |

Només Caddy publica `ports:` a l'host. La resta de serveis no publiquen ports;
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

### RAM (8 GB) — pressupost actualitzat (ara + futur)

Els valors són **límits** (`mem_limit`) i **consum real estimat**; el consum
normal és inferior als límits. Els serveis marcats com a *futur* encara no
estan implementats al compose (vegeu [`PENDENTS.md`](PENDENTS.md)).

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
| Portfolio | futur (preparat) | 128 MB | 10–25 MB |
| FlappyBird | futur | 128 MB | 15–35 MB |
| CaptionIt web | futur | 128 MB | 10–25 MB |
| CaptionIt PostgREST | futur | 128 MB | 15–30 MB |
| CaptionIt SSE | futur | 128–256 MB | 40–80 MB |
| CaptionIt PostgreSQL | futur | 768 MB–1 GB | 100–180 MB |
| AdGuard Home | futur | 256 MB | 40–80 MB |
| Uptime Kuma | futur | 256 MB | 120–200 MB |
| Homepage | futur | 256 MB | 120–220 MB |
| docker-socket-proxy (opcional) | futur | 32–64 MB | 10–20 MB |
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
| `CaptionIt` | Postgres/PostgREST/SSE/Vite dev | **No llesta per producció** (CORS i URLs hardcodejades a localhost); pendent d'adaptar (vegeu `PENDENTS.md`) |
| `FlappyBird` | Joc Godot amb export web estàtic | Export a `Games/FlappyBird-Web.zip`; pendent de servir-lo com a web estàtica |
| `Andreu-Martorell-Serra` | README de perfil | No es desplega |
| AdGuard Home | DNS/bloqueig LAN (servei nou) | Pendent d'implementar |
| Uptime Kuma | Monitoratge i alertes (servei nou) | Pendent d'implementar |
| Homepage | Panell d'inici (servei nou) | Pendent d'implementar |

## 3. Estructura de carpetes

```text
homelab/
├── compose.yaml                  # orquestrador (include de mòduls)
├── compose/
│   ├── proxy.yml                 # Caddy
│   ├── filebrowser.yml           # FileBrowser (HTTPS darrere Caddy)
│   ├── nas-samba.yml             # Samba (host network, LAN)
│   ├── nas-nfs.yml               # NFS (perfil "nfs")
│   ├── apps/                     # Un fitxer per projecte/client
│   │   ├── barcodes.yml
│   │   ├── drawings.yml
│   │   ├── serrasport.yml
│   │   └── portfolio.yml
│   └── templates/                # Plantilles per nous projectes
│       ├── apache-php.yml
│       └── tomcat.yml
├── proxy/
│   ├── Caddyfile
│   └── sites/                    # Un fitxer .caddy per domini
├── images/
│   ├── apache/                   # php.ini + hardening Apache
│   ├── samba/                    # Dockerfile + entrypoint
│   └── nfs/                      # Dockerfile + entrypoint + exports (arm64)
├── nas/
│   ├── samba/smb.conf.template
│   ├── nfs/exports.host          # Fallback NFS natiu a l'host
│   └── filebrowser/settings.json
├── security/
│   ├── ssh/99-homelab-hardening.conf
│   ├── ufw/README.md             # Nota UFW+Docker (regles a scripts/apply-ufw.sh)
│   └── fail2ban/                 # jail.local + filtre Caddy + acció DOCKER-USER
├── sites/template/index.php      # Pàgina de prova Apache/PHP
├── tomcat/webapps/               # WAR per a la plantilla Tomcat
├── systemd/                      # Timers backups + DDNS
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
  `debian:bookworm-slim` i `eclipse-temurin:25-jre`. El servidor NFS és imatge
  propi arm64 (no es fa servir cap imatge antic només-amd64).

## Notes de seguretat

- Docker publica ports via iptables i pot saltar-se UFW. Per això **només**
  Caddy té `ports:`; la resta de serveis no en tenen. Vegeu `security/ufw/README.md`
  per reforçar `DOCKER-USER` si vols una defensa addicional.
- Els contenidors corren amb `cap_drop: ALL`, `no-new-privileges`, límits de
  memòria/PID i, quan és possible, `read_only: true`.
- Els secrets (`.env`, contrasenyes de restic) no es committegen; `.gitignore`
  els exclou.
- FileBrowser no publica cap port: només és accessible per HTTPS a través de
  Caddy, amb contrasenya forta i Fail2ban vigilant els 401/403 de `/api/login`.
