# Homelab Raspberry Pi 5 — servidor domèstic amb enfocament de producció

> **Nou xat o assistent?** Llegeix primer [`AGENTS.md`](AGENTS.md), després
> [`PENDENTS.md`](PENDENTS.md) i el runbook [`docs/pla-25-12.md`](docs/pla-25-12.md).
> No imprimeixis mai secrets a la consola ni al xat.

## 1. Visió general

- **Maquinari:** Raspberry Pi 5 (8 GB RAM), SSD NVMe ~500 GB (sistema, Docker i
  dades) i microSD de 128 GB per als backups restic. Tot el programari és
  gratuït i open source.
- **Xarxa:** IP fixa de la Pi a la LAN `192.0.2.10` (reserva DHCP feta a
  l'AX10 per a la MAC `XX:XX:XX:XX:XX:XX`), hostname `homelab`, usuari `homelab-admin`.
  Ethernet `eth0`; Wi-Fi `wlan0` no s'utilitza.
- **Domini públic:** `example.com` (DuckDNS). Només s'exposen
  quatre rutes sota HTTPS:
  - `https://<DOMAIN>/files/` → FileBrowser (NAS, amb login)
  - `https://<DOMAIN>/barcodes/` → Barcodes
  - `https://<DOMAIN>/drawings/` → DRAWINGS
  - `https://<DOMAIN>/captionit/` → CaptionIt (web + API Java/Spring Boot)
- **Ports publics permesos:** només `80/tcp`, `443/tcp` i `443/udp` (doble
  forwarding HGU → AX10 → Pi). Mai `22`, `53`, `8080`, `3000`, `3001`, `5432`,
  `3306`, etc.
- **Panells només LAN** via `caddy-local` (`http://*.homelab:8080`, només
  `LAN_IP:8080`, HTTP sense ACME):
  - `http://adguard.homelab:8080` → AdGuard Home (login propi)
  - `http://uptime.homelab:8080` → Uptime Kuma (`basic_auth` + login propi)
  - `http://home.homelab:8080` → Homepage (`basic_auth`)
  - `http://captionit.homelab:8080` → redirecció `308` a
    `https://<DOMAIN>/captionit/`

## 2. Serveis i contenidors

| Servei | Tecnologia | Exposició | Fitxers |
| --- | --- | --- | --- |
| Caddy públic | Caddy 2.10.2 + rate limit | `80/443` públic | `compose/proxy.yml`, `proxy/Caddyfile`, `proxy/sites/00-homelab.caddy` |
| Caddy local | Caddy 2.10.2 | `${LAN_IP}:8080` només LAN | `compose/proxy.yml`, `proxy/Caddyfile.local` |
| FileBrowser | FileBrowser | `/files/` (login) | `compose/filebrowser.yml` |
| Barcodes | Barcodes | `/barcodes/` | `compose/apps/barcodes.yml` |
| DRAWINGS | Spring Boot + MySQL 8.4 | `/drawings/` | `compose/apps/drawings.yml` |
| CaptionIt DB | PostgreSQL 17.6 | Només xarxa interna `captionit_backend` | `compose/apps/captionit.yml` |
| CaptionIt API | Java 25 + Spring Boot 4.2.1 | Només xarxa `edge` (Caddy) | `compose/apps/captionit.yml`, build de `backend/` |
| CaptionIt web | Vite multi-pàgina + Apache endurit | Només xarxa `edge` (Caddy) | `compose/apps/captionit.yml`, `images/captionit/web.Dockerfile` |
| AdGuard Home | AdGuard Home | `LAN_IP:53` i panell LAN | `compose/adguard.yml` |
| Uptime Kuma | Uptime Kuma | Només LAN via `caddy-local` | `compose/monitoring.yml` |
| Homepage | Homepage | Només LAN via `caddy-local` | `compose/monitoring.yml`, `homepage/config/` |

No es despleguen PostgREST, el vell servei Node SSE, `anon`/`authenticator`,
JWT, pgAdmin ni Swagger. CaptionIt és l'únic projecte amb backend propi
publicat directament pel Caddy públic.

## 3. CaptionIt (Opció B)

- **Ruta pública:** `https://<DOMAIN>/captionit/`.
- **Backend:** `backend/` (Java 25 + Spring Boot 4.2.1), context path
  `/captionit`, API sota `/captionit/api/*`, SSE autenticat a
  `/captionit/api/events`.
- **Sessió:** cookie `captionit_session` `HttpOnly`, `Secure`, `SameSite=Lax`,
  `Path=/captionit`; a PostgreSQL només es desa el hash SHA-256 del token.
- **Base de dades:** `captionit-db` amb `postgres:17.6-bookworm`, dades a
  `${STATE_DIR}/captionit/postgres` (excloses de restic; el backup és el dump
  SQL). Els scripts `backend/initdb/` creen el rol mínim `captionit_app`
  (sense superusuari, sense BYPASSRLS, RLS default-deny) i eliminen els rols
  antics. `CAPTIONIT_DB_PASSWORD` és del superusuari i
  `CAPTIONIT_APP_PASSWORD` és del rol d'aplicació.
- **Frontend:** build de producció amb `base: '/captionit/'`; totes les crides
  són de mateix origen a `/captionit/api/*`.
- **Caddy públic:** `/captionit/api/*` → `captionit-api:8080` conservant el
  context path i amb `flush_interval -1`; `/captionit/*` → `captionit-web:80`
  amb `handle_path` (treu el prefix). `/captionit` redirigeix `308` a
  `/captionit/`. CSP, `X-Frame-Options: DENY` i cache immutable per a
  `/assets/*`.
- **Caddy local:** `http://captionit.homelab:8080` només fa `redir 308` a la
  URL pública HTTPS; no serveix el joc per HTTP.
- **Seguretat:** validació d'entrades, límit de cos de 16 KB, rate limit
  (600/minut general i 60/minut per crear sala o unir-s'hi), comprovacions de
  sala/amfitrió/fase/torn/vot al servidor, SSE per sala, límit de connexions
  SSE i trigger de defensa en profunditat per als vots.

## 4. Xarxes Docker

| Xarxa | Tipus | Contenidors | Nota |
| --- | --- | --- | --- |
| `edge` | interna | Caddy, caddy-local, FileBrowser, Barcodes, DRAWINGS, CaptionIt web/API, AdGuard, Uptime Kuma, Homepage | Ingress sense egress |
| `egress` | amb sortida | Només Caddy públic | ACME, OCSP i DNS extern |
| `drawings_backend` | interna | `drawings-app`, `drawings-mysql` | MySQL mai a `edge` |
| `captionit_backend` | interna | `captionit-db`, `captionit-api` | PostgreSQL mai a `edge` |
| `apache_backend` | interna | Plantilles Apache/PHP | No s'aixeca per defecte |
| `tomcat_backend` | interna | Plantilles Tomcat | No s'aixeca per defecte |
| `monitoring` | amb sortida | Uptime Kuma, Homepage | Monitoratge |
| `dns_egress` | amb sortida | AdGuard Home | Upstream DNS |
| `socket_proxy` | interna | Homepage, docker-socket-proxy | Només lectura del socket |

## 5. Noms locals

Cal resolució DNS a `LAN_IP` (`192.0.2.10`) per a:

- `adguard.homelab`
- `uptime.homelab`
- `home.homelab`
- `captionit.homelab` (només redirecció a la ruta pública)

No editis `/etc/hosts` del PC: les reescrites DNS es configuren a AdGuard Home
quan la Pi estigui en marxa.

## 6. Posada en marxa

El runbook complet és [`docs/pla-25-12.md`](docs/pla-25-12.md). Resum:

```bash
# A la Pi, amb el repo clonat a /opt/homelab i els secrets copiats
cd /opt/homelab
sudo bash scripts/bootstrap-host.sh
sudo bash scripts/apply-host-tuning.sh
docker compose config --quiet
docker compose --profile apps up -d --build
```

- Copia a la Pi només `.env`, `.local-secrets/ddns.env` i
  `.local-secrets/restic-password`; **mai** `CREDENCIALS.txt`.
- **No executis `scripts/00-partition-nvme.sh`**: l'NVMe ja està gravat i
  verificat.
- `CRITICAL_NAS_PATHS` queda buit fins que hi hagi carpetes amb dades al NAS.

## 7. Estructura de carpetes

```text
homelab/
├── compose.yaml                  # Orquestrador modular
├── compose/
│   ├── proxy.yml                 # Caddy públic + caddy-local
│   ├── filebrowser.yml
│   ├── adguard.yml
│   ├── monitoring.yml
│   ├── apps/
│   │   ├── barcodes.yml
│   │   ├── drawings.yml
│   │   └── captionit.yml         # PostgreSQL + API Java + web
│   └── templates/
├── proxy/
│   ├── Caddyfile                 # Caddy públic
│   ├── Caddyfile.local           # Caddy només LAN
│   └── sites/00-homelab.caddy    # Rutes públiques
├── images/
│   ├── caddy/Dockerfile          # Caddy + rate_limit
│   ├── captionit/web.Dockerfile  # build Vite -> Apache
│   ├── barcodes/Dockerfile
│   ├── drawings/Dockerfile
│   └── apache/apache-hardening.conf
├── homepage/config/              # Serveis de Homepage
├── scripts/                      # bootstrap, backups, restore, DDNS, UFW...
├── systemd/                      # Timers i serveis
├── security/                     # SSH, UFW, Fail2ban
├── backups/restic-excludes.txt
├── docs/
├── .env.example
├── AGENTS.md
└── PENDENTS.md
```

## 8. Documentació

1. [`AGENTS.md`](AGENTS.md): guia de continuïtat per a un xat nou.
2. [`PENDENTS.md`](PENDENTS.md): estat, tasques fetes/pendents i optimitzacions.
3. [`docs/pla-25-12.md`](docs/pla-25-12.md): runbook d'execució per fases.
4. [`docs/install.md`](docs/install.md): detall d'instal·lació.
5. [`docs/checklist.md`](docs/checklist.md): verificacions de salut, seguretat,
   TLS, backups i rutes públiques.
6. [`docs/architecture.md`](docs/architecture.md): arquitectura i decisions.
7. [`docs/backup-restore.md`](docs/backup-restore.md): backups restic i recuperació.
8. [`docs/projects-inventory.md`](docs/projects-inventory.md): encaix dels projectes.
9. [`docs/publicacio-i-acces.md`](docs/publicacio-i-acces.md): publicació del
   repositori i accés al NAS.

## 9. Seguretat

- `.env`, `.local-secrets/` i `CREDENCIALS.txt` són ignorats per Git i mai no
  s'han de versionar ni imprimir.
- Els panells AdGuard, Uptime Kuma i Homepage no tenen cap ruta al Caddy
  públic. CaptionIt només és públic sota `/captionit/` amb el backend propi.
- UFW i la cadena `DOCKER-USER` protegeixen els ports 53 i 8080 perquè només
  responguin a la LAN. Docker pot saltar-se UFW; per això hi ha els scripts de
  `scripts/apply-ufw.sh` i `scripts/apply-docker-user.sh`.
- Els serveis tenen `cap_drop`, `no-new-privileges`, límits de memòria/CPU i
  `read_only` quan és possible.
