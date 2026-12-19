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
> [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md).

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

### RAM (8 GB) — pressupost orientatiu

| Servei | `mem_limit` | Notes |
| --- | --- | --- |
| Sistema + Docker + UFW/Fail2ban | ~0,7 GB | reservat |
| Caddy | 256 MB | ~60–120 MB reals |
| FileBrowser | 256 MB | ~50–120 MB |
| Samba + NFS | 256 MB + 256 MB | càrrega baixa |
| Barcodes (Java) | 512 MB | `MaxRAMPercentage=75` |
| DRAWINGS app + MySQL | 768 MB + 1 GB | pot créixer segons ús |
| Apache/PHP per client | 256 MB cadascun | aïllat per projecte |
| Tomcat (plantilla) | 768 MB | WAR Java |
| Marge lliure | ~3 GB | càrrega, builds, pàgines de cache |

## 2. Projectes en aquest directori (inventari)

Vegeu `docs/projects-inventory.md` per detall. Resum:

| Projecte | Tipus | Desplegament a homelab |
| --- | --- | --- |
| `Barcodes` | Java 25, servidor HTTP propi + web estàtica | `compose/apps/barcodes.yml` (llest) |
| `DRAWINGS` | Spring Boot + MySQL 8.4 | `compose/apps/drawings.yml` (llest) |
| `SerraSport` | Web estàtica Vite | `compose/apps/serrasport.yml` (build previ) |
| `Portfolio` | HTML/CSS/JS estàtic | `compose/apps/portfolio.yml` (opcional) |
| `Template-SpringBoot` | Plantilla Spring Boot + MySQL | Copiar patró de DRAWINGS quan es personalitzi |
| `Template-vite` | Plantilla Vite/Tailwind | Igual que SerraSport quan es personalitzi |
| `CaptionIt` | Postgres/PostgREST/SSE/Vite dev | **No llesta per producció** (CORS i URLs hardcodejades a localhost); no inclosa |
| `FlappyBird` | Joc Godot | No és servei web; no es desplega |
| `Andreu-Martorell-Serra` | README de perfil | No es desplega |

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

## 5. Documentació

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
