# Inventari dels projectes de `C:\GIT` i encaix al homelab

Revisió feta sobre els repositoris locals. Cap d'ells és un servei de producció
acabat; cal adaptar secrets, variables d'entorn i exposició segons els fitxers
d'aquest repo.

| Projecte | Stack | Estat local | Encaix al servidor |
| --- | --- | --- | --- |
| **Barcodes** | Java 25, servidor HTTP propi, web estàtica, Dockerfile multietapa, `/health` | Llest per contenidor | Servei `barcodes` a `compose/apps/barcodes.yml`, xarxa `edge`, memòria 512 MB. Domini `BARCODES_DOMAIN`. |
| **DRAWINGS** | Spring Boot + Thymeleaf + MySQL 8.4 + Flyway | Dockerfile i compose de desenvolupament | `drawings-app` + `drawings-mysql` a `compose/apps/drawings.yml`, xarxa interna `drawings_backend`. Cal treure `phpmyadmin` i ports publicats; `SESSION_COOKIE_SECURE=true`. Domini `DRAWINGS_DOMAIN`. |
| **SerraSport** | Web estàtica Vite (Node 20.19+/22.12+) | Build a `dist/` | Servei `serrasport` (Apache de `php:8.3-apache-bookworm`) muntant `dist/` en ro; cal `npm ci && npm run build` abans. Domini `SERRASPORT_DOMAIN`. |
| **Portfolio** | HTML/CSS/JS estàtic | Sense build | Servei opcional `portfolio` amb perfil `sites`, muntant només `index.html`, `script.js` i `styles.css` en ro (no exposem README/LICENSE/.git). Domini `PORTFOLIO_DOMAIN`. |
| **Template-SpringBoot** | Spring Boot + JPA/Hibernate + MySQL 8.4 | Plantilla de desenvolupament | Quan es personalitzi, copiar el patró de DRAWINGS (app + mysql en xarxa interna, sense phpMyAdmin ni ports). |
| **Template-vite** | Vite+ / Tailwind | Plantilla | Igual que SerraSport: `npm run build` i muntar `dist/` en un Apache propi. |
| **CaptionIt** | PostgreSQL 17 + PostgREST + SSE Node + Vite | Compose de desenvolupament amb CORS i URLs `localhost` | Adaptat a `compose/apps/captionit.yml`: build de producció del frontend (`images/captionit/web.Dockerfile`, `/api` i `/sse` mateix origen), PostgreSQL/PostgREST/SSE a `captionit_backend`, CORS restringit i capçaleres CORS eliminades a Caddy, `basic_auth` a `50-captionit.caddy` com a protecció per defecte. Domini `CAPTIONIT_DOMAIN`. |
| **FlappyBird** | Godot (joc) amb export web | `Games/FlappyBird-Web.zip` | Servei `flappybird` (perfil `sites`, Apache estàtic amb MIME wasm/pck) muntant `${APPS_DIR}/FlappyBird/web` generat per `scripts/extract-flappybird.sh`. Domini `FLAPPYBIRD_DOMAIN`. |
| **Andreu-Martorell-Serra** | README de perfil de GitHub | Estàtic | No es desplega. |
| **AdGuard Home** | DNS + bloqueig (servei nou) | Imatge `adguard/adguardhome:v1.0.2` | `compose/adguard.yml` (perfil `monitoring`): bridge `edge`+`dns_egress`, 53 tcp/udp només a `LAN_IP`, panell només LAN via Caddy (`55-adguard.caddy`). Domini `ADGUARD_DOMAIN`. |
| **Uptime Kuma** | Monitoratge (servei nou) | Imatge `louislam/uptime-kuma:2.5.13` | `compose/monitoring.yml` (perfil `monitoring`): SQLite a `${STATE_DIR}/uptime-kuma`, `edge`+`monitoring`, Caddy amb `basic_auth` (`65-uptime-kuma.caddy`). Domini `UPTIME_KUMA_DOMAIN`. |
| **Homepage** | Panell d'inici (servei nou) | Imatge `ghcr.io/gethomepage/homepage:v2.10.0` | `compose/monitoring.yml` + `homepage/config/*.yaml` + `docker-socket-proxy` 3.4; Caddy amb `basic_auth` (`70-homepage.caddy`). Domini `HOMEPAGE_DOMAIN`. |

## Domini/ports per defecte proposats

| Servei | Hostname (`.env`) | Upstream intern | Port públic |
| --- | --- | --- | --- |
| Barcodes | `barcodes.example.com` | `barcodes:8080` | només via Caddy |
| DRAWINGS | `drawings.example.com` | `drawings-app:8080` | només via Caddy |
| SerraSport | `serrasport.example.com` | `serrasport:80` | només via Caddy |
| Portfolio (opcional) | `portfolio.example.com` | `portfolio:80` | només via Caddy |
| FlappyBird | `flappy.example.com` | `flappybird:80` | només via Caddy |
| CaptionIt | `captionit.example.com` | web:80 / postgrest:3000 / sse:3001 | només via Caddy (mateix origen, `basic_auth`) |
| FileBrowser | `files.example.com` | `filebrowser:8080` | només via Caddy |
| Homepage | `home.example.com` | `homepage:3000` | només via Caddy (`basic_auth`) |
| Uptime Kuma | `uptime.example.com` | `uptime-kuma:3001` | només via Caddy (`basic_auth`) |
| AdGuard Home | `adguard.example.com` | `adguard:3000` | només via Caddy i només LAN |
| AdGuard DNS | `192.0.2.10:53` | host (Docker) | només LAN (UFW + DOCKER-USER) |
| Samba | `192.0.2.10:445` | host | només LAN |
| NFS | `192.0.2.10:2049` | host | només LAN |

## Observacions tècniques dels projectes

- **Barcodes**: el `Dockerfile` fa build amb Maven i JDK 25; la imatge runtime
  `eclipse-temurin:25-jre` ha de ser arm64. El compose original publica
  `${BARCODE_PORT}:8080`; al homelab **no** es publica, només `expose`/xarxa
  `edge`. Té `/health` per healthcheck.
- **DRAWINGS**: el compose original publica MySQL 3306 i phpMyAdmin 8083; al
  homelab s'eliminen tots dos ports. El contenidor app necessita
  `SERVER_FORWARD_HEADERS_STRATEGY=framework` per respectar `X-Forwarded-*` de
  Caddy i `SESSION_COOKIE_SECURE=true`. Les migracions Flyway s'apliquen a
  l'arrencada. El build Maven a la Pi pot trigar; es pot preconstruir la imatge
  en una màquina més potent i carregar-la amb `docker save/load` si cal.
- **Barcodes/DRAWINGS/Template-SpringBoot** requereixen JDK 25 al build; els
  Dockerfiles multietapa ho resolen dins del build. Assegura't que les imatges
  base tinguin manifest arm64 (`docker buildx imagetools inspect <imatge>`).
- **SerraSport**: el README indica que el `base` de Vite s'ajusta al nom del
  repo per GitHub Pages; per servir a l'arrel d'un domini propi (`/`) revisa
  `vite.config.js`/`base` i passa `--base=/` si cal en el build.
- **CaptionIt**: adaptat a `compose/apps/captionit.yml`. El frontend es compila
  amb `VITE_API_URL=/api`, `VITE_SSE_URL=/sse/events` i `VITE_BROADCAST_URL=/sse`
  dins `images/captionit/web.Dockerfile`; PostgREST i SSE viuen a
  `captionit_backend` + `edge` i PostgreSQL només a `captionit_backend`. Caddy
  fa de front únic amb `handle_path /api/*` i `/sse/*` (`flush_interval -1`),
  elimina les capçaleres CORS upstream i protegeix tot el lloc amb `basic_auth`
  perquè els endpoints `/broadcast`, `/answers` i `/votes` del SSE no tenen
  autenticació i les RLS són permissives. Els scripts `initdb` donen 49
  plantilles i rols `anon`/`authenticator`/`game_writer`. No es despleguen
  `pgadmin` ni `swagger`.
- **FlappyBird**: l'export web (`Games/FlappyBird-Web.zip`) es copia a
  `${APPS_DIR}/FlappyBird/web` amb `scripts/extract-flappybird.sh` (renombra
  `Flappy Bird.html` → `index.html`, conserva els noms amb espais) i es serveix
  amb Apache estàtic (`images/apache/flappybird.conf` defineix `.wasm` →
  `application/wasm`, `.pck` → `application/octet-stream` i `Cache-Control`).
- Cap projecte necessita Tomcat extern: Barcodes, DRAWINGS i Template-SpringBoot
  són Spring Boot/Java amb servidor embegut (JAR). La plantilla `compose/templates/tomcat.yml`
  queda per a futurs WAR o aplicacions Java que vulguis desplegar en Tomcat
  separat, complint el requisit d'aïllament per projecte.
