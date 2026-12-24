# Inventari dels projectes de `C:\GIT` i encaix al homelab

Revisió feta sobre els repositoris locals. Cap d'ells és un servei de producció
acabat; cal adaptar secrets, variables d'entorn i exposició segons els fitxers
d'aquest repo.

| Projecte | Stack | Estat local | Encaix al servidor |
| --- | --- | --- | --- |
| **Barcodes** | Java 25, servidor HTTP propi, web estàtica, Dockerfile multietapa, `/health` | Llest per contenidor | Servei `barcodes` a `compose/apps/barcodes.yml`, xarxa `edge`, memòria 512 MB. Imatge pròpia `images/barcodes/Dockerfile` que adapta els recursos estàtics i `/api/*` al prefix públic `/barcodes` (repositori font intacte). Públic a `https://<DOMAIN>/barcodes/`. |
| **DRAWINGS** | Spring Boot + Thymeleaf + MySQL 8.4 + Flyway | Dockerfile i compose de desenvolupament; pendent afegir SSE per actualitzacions en temps real | `drawings-app` + `drawings-mysql` a `compose/apps/drawings.yml`, xarxa interna `drawings_backend`. Cal treure `phpmyadmin` i ports publicats; `SESSION_COOKIE_SECURE=true`. Imatge pròpia `images/drawings/Dockerfile` que adapta les rutes JS al prefix públic `/drawings`; Caddy hi afegeix `X-Forwarded-Prefix: /drawings`. Abans d'implementar les actualitzacions en viu, afegir SSE al backend Spring Boot i al client, respectant els permisos dels dibuixos. Després, públic a `https://<DOMAIN>/drawings/`. |
| **CaptionIt** | PostgreSQL 17 + PostgREST + SSE Node + Vite | Compose de desenvolupament amb CORS i URLs `localhost`; pendent un backend segur Java + Spring Boot abans d'exposar-lo a Internet | Adaptat a `compose/apps/captionit.yml`: build de producció del frontend (`images/captionit/web.Dockerfile`, `/api` i `/sse` mateix origen), PostgreSQL/PostgREST/SSE a `captionit_backend`, CORS restringit a `http://captionit.homelab:8080` i capçaleres CORS eliminades a `caddy-local`, `basic_auth` + rate limit a `proxy/Caddyfile.local` com a protecció per defecte. **Només LAN** a `http://captionit.homelab:8080`, sense ruta pública. Abans d'afegir una ruta pública, implementar un backend Java + Spring Boot amb autenticació/autorització i revisar la seguretat dels endpoints; no exposar directament els endpoints actuals de PostgREST/SSE. |
| **AdGuard Home** | DNS + bloqueig (servei nou) | Imatge `adguard/adguardhome:v1.0.2` | `compose/adguard.yml` (perfil `monitoring`): bridge `edge`+`dns_egress`, 53 tcp/udp només a `LAN_IP`, panell només LAN via `caddy-local` (`http://adguard.homelab:8080`). No es publica a Internet. |
| **Uptime Kuma** | Monitoratge (servei nou) | Imatge `louislam/uptime-kuma:2.5.13` | `compose/monitoring.yml` (perfil `monitoring`): SQLite a `${STATE_DIR}/uptime-kuma`, `edge`+`monitoring`, `caddy-local` amb `basic_auth` (`http://uptime.homelab:8080`). Només LAN. |
| **Homepage** | Panell d'inici (servei nou) | Imatge `ghcr.io/gethomepage/homepage:v2.10.0` | `compose/monitoring.yml` + `homepage/config/*.yaml` + `docker-socket-proxy` 3.4; `caddy-local` amb `basic_auth` (`http://home.homelab:8080`). Només LAN; els enllaços públics surten de `HOMEPAGE_VAR_DOMAIN` (`DOMAIN`). |

## Domini/ports per defecte proposats

Domini públic únic: `DOMAIN` (`example.com` a DuckDNS). Els serveis
públics pengen de rutes sota aquest domini; la resta són noms només LAN servits
per `caddy-local` a `LAN_IP:8080`.

| Servei | URL / hostname | Upstream intern | Exposició |
| --- | --- | --- | --- |
| Barcodes | `https://<DOMAIN>/barcodes/` | `barcodes:8080` (prefix `/barcodes`) | només via Caddy públic |
| DRAWINGS | `https://<DOMAIN>/drawings/` | `drawings-app:8080` (prefix `/drawings`) | només via Caddy públic |
| FileBrowser | `https://<DOMAIN>/files/` | `filebrowser:8080` (baseURL `/files`) | només via Caddy públic |
| CaptionIt | `http://captionit.homelab:8080` | web:80 / postgrest:3000 / sse:3001 | només LAN (`caddy-local`, `basic_auth` + rate limit) |
| Homepage | `http://home.homelab:8080` | `homepage:3000` | només LAN (`caddy-local`, `basic_auth`) |
| Uptime Kuma | `http://uptime.homelab:8080` | `uptime-kuma:3001` | només LAN (`caddy-local`, `basic_auth`) |
| AdGuard Home | `http://adguard.homelab:8080` | `adguard:3000` | només LAN (`caddy-local`, login propi) |
| AdGuard DNS | `192.0.2.10:53` | host (Docker) | només LAN (UFW + DOCKER-USER) |
| Caddy local (panells) | `192.0.2.10:8080` | `caddy-local:8080` | només LAN (UFW + DOCKER-USER) |

Qualsevol altra ruta del domini públic retorna 404. Els panells
`*.homelab:8080` requereixen que aquests noms resolguin a `LAN_IP` a la xarxa
local (reescriptura DNS a AdGuard Home, router o `/etc/hosts`). Per a accés
remot cal túnels SSH o VPN, que no formen part de la configuració base.

## Observacions tècniques dels projectes

- **Barcodes**: el `Dockerfile` fa build amb Maven i JDK 25; la imatge runtime
  `eclipse-temurin:25-jre` ha de ser arm64. El compose original publica
  `${BARCODE_PORT}:8080`; al homelab **no** es publica, només `expose`/xarxa
  `edge`. Té `/health` per healthcheck. La imatge pròpia
  (`images/barcodes/Dockerfile`) construeix des de `APPS_DIR/Barcodes`, reescriu
  `index.html` (`/styles.css`, `/app.js`, `/`) i `app.js` (`/api/encode`,
  `/api/decode`) cap a `/barcodes/...` i falla el build si els patrons esperats
  no hi són.
- **DRAWINGS**: el compose original publica MySQL 3306 i phpMyAdmin 8083; al
  homelab s'eliminen tots dos ports. El contenidor app necessita
  `SERVER_FORWARD_HEADERS_STRATEGY=framework` per respectar `X-Forwarded-*` de
  Caddy i `SESSION_COOKIE_SECURE=true`. Les migracions Flyway s'apliquen a
  l'arrencada. La imatge pròpia (`images/drawings/Dockerfile`) reescriu només
  els tres literals JS de `/drawings` (`editor-state.js` i
  `editor-persistence.js`) a `/drawings/drawings/...` i falla el build si els
  patrons no hi són; la resta d'enllaços els genera Thymeleaf/Spring amb
  `X-Forwarded-Prefix: /drawings`. El build Maven a la Pi pot trigar; es pot
  preconstruir la imatge en una màquina més potent i carregar-la amb
  `docker save/load` si cal. Per a actualitzacions en temps real entre usuaris,
  falta implementar SSE al backend Spring Boot i al client, amb permisos per
  dibuix i un proxy que no bufferitzi els esdeveniments.
- **Barcodes/DRAWINGS** requereixen JDK 25 al build; els
  Dockerfiles multietapa ho resolen dins del build. Assegura't que les imatges
  base tinguin manifest arm64 (`docker buildx imagetools inspect <imatge>`).
- **CaptionIt**: adaptat a `compose/apps/captionit.yml`. El frontend es compila
  amb `VITE_API_URL=/api`, `VITE_SSE_URL=/sse/events` i `VITE_BROADCAST_URL=/sse`
  dins `images/captionit/web.Dockerfile`; PostgREST i SSE viuen a
  `captionit_backend` + `edge` i PostgreSQL només a `captionit_backend`.
  `caddy-local` fa de front únic (només LAN) amb `handle_path /api/*` i
  `/sse/*` (`flush_interval -1`), elimina les capçaleres CORS upstream i
  protegeix tot el lloc amb `basic_auth` perquè els endpoints `/broadcast`,
  `/answers` i `/votes` del SSE no tenen autenticació i les RLS són permissives.
  Els scripts `initdb` donen 49 plantilles i rols
  `anon`/`authenticator`/`game_writer`. No es despleguen `pgadmin` ni `swagger`.
  CaptionIt ha de continuar només a la LAN fins que tingui un backend Java +
  Spring Boot amb autenticació/autorització i els endpoints actuals hagin estat
  revisats; no s'han d'exposar directament a Internet.
- Cap projecte necessita Tomcat extern: Barcodes i DRAWINGS
  són Spring Boot/Java amb servidor embegut (JAR). La plantilla `compose/templates/tomcat.yml`
  queda per a futurs WAR o aplicacions Java que vulguis desplegar en Tomcat
  separat, complint el requisit d'aïllament per projecte.
