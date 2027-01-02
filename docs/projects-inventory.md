# Inventari dels projectes i encaix al homelab

Aquest inventari resumeix els repositoris d'aplicació i com s'integren en
aquesta infraestructura. Revisa les versions i variables d'entorn de cada
aplicació abans de desplegar-la.

Les adreces `192.0.2.0/24` de les taules són exemples reservats per a
documentació; substitueix-les pels valors de la teva LAN.

| Projecte | Stack | Build / capacitats | Encaix en aquesta infraestructura |
| --- | --- | --- | --- |
| **Barcodes** | Java 25, servidor HTTP propi, web estàtica, Dockerfile multietapa, `/health` | Llest per contenidor | Servei `barcodes` a `compose/apps/barcodes.yml`, xarxa `edge`, memòria 512 MB. Imatge pròpia `images/barcodes/Dockerfile` que adapta els recursos estàtics i `/api/*` al prefix públic `/barcodes` (repositori font intacte). Públic a `https://<DOMAIN>/barcodes/`. |
| **DRAWINGS** | Spring Boot + Thymeleaf + MySQL 8.4 + Flyway | Aplicació amb autenticació per sessió, permisos de lectura/escriptura, versions amb control optimista de concurrència, SSE amb heartbeat i sincronització familiar de versions, gestos multitouch i i18n CA/EN | `drawings-app` + `drawings-mysql` a `compose/apps/drawings.yml`, xarxa interna `drawings_backend`; `SESSION_COOKIE_SECURE=true`. Imatge pròpia `images/drawings/Dockerfile` adapta les rutes JS i l'historial del navegador al prefix públic `/drawings`; Caddy hi afegeix `X-Forwarded-Prefix: /drawings`. Públic a `https://<DOMAIN>/drawings/`. |
| **CaptionIt** | PostgreSQL 17 + backend Java 25/Spring Boot 4.2.1 + Vite | Backend propi (Opció B) amb cookie HttpOnly, API `/captionit/api`, SSE per sala, RLS i rol `captionit_app` | Adaptat a `compose/apps/captionit.yml`: `captionit-db` només a `captionit_backend`; `captionit-api` (build de `backend/`) i `captionit-web` (build Vite multi-pàgina) a `edge`; Caddy públic serveix `/captionit/` (web) i `/captionit/api/*` (API/SSE amb `flush_interval -1`). `caddy-local` només redirigeix `captionit.homelab:8080` a la URL pública HTTPS. Sense PostgREST, SSE Node, `anon`/`authenticator`, JWT, pgAdmin ni Swagger. Públic a `https://<DOMAIN>/captionit/`. |
| **Pokémon Showdown** | Node.js 22.24 + PostgreSQL 17 opcional | Servidor oficial fixat a una revisió immutable; base de dades nativa opcional per als equips compartits | `compose/apps/showdown.yml` (perfil `showdown`) i `images/showdown/Dockerfile`; només `edge` + `showdown_backend`, sense port host. Caddy publica `https://<SHOWDOWN_DOMAIN>/` amb WebSockets; `showdown-postgres` habilita PostgreSQL intern. |
| **AdGuard Home** | DNS + bloqueig (servei nou) | Imatge `adguard/adguardhome:v1.0.2` | `compose/adguard.yml` (perfil `monitoring`): bridge `edge`+`dns_egress`, 53 tcp/udp només a `LAN_IP`, panell només LAN via `caddy-local` (`https://adguard.homelab:8443`, CA interna). No es publica a Internet. |
| **Uptime Kuma** | Monitoratge (servei nou) | Imatge `louislam/uptime-kuma:2.5.13` | `compose/monitoring.yml` (perfil `monitoring`): SQLite a `${STATE_DIR}/uptime-kuma`, `edge`+`monitoring`, `caddy-local` amb `basic_auth` (`https://uptime.homelab:8443`, CA interna). Només LAN. |
| **Homepage** | Panell d'inici (servei nou) | Imatge `ghcr.io/gethomepage/homepage:v2.10.0` | `compose/monitoring.yml` + `homepage/config/*.yaml` + `docker-socket-proxy` 3.4; `caddy-local` amb `basic_auth` (`https://home.homelab:8443`, CA interna). Només LAN; els enllaços públics surten de `HOMEPAGE_VAR_DOMAIN` (`DOMAIN`). |

## Domini/ports per defecte proposats

Defineix `DOMAIN` i, si actives Showdown, `SHOWDOWN_DOMAIN` amb el teu proveïdor
DNS. Els serveis públics pengen de rutes sota el domini principal o del
subdomini de Showdown; la resta són noms només LAN servits per `caddy-local` a
`LAN_IP:8080` (redirecció HTTP) i `LAN_IP:8443` (HTTPS amb CA interna).

| Servei | URL / hostname | Upstream intern | Exposició |
| --- | --- | --- | --- |
| Barcodes | `https://<DOMAIN>/barcodes/` | `barcodes:8080` (prefix `/barcodes`) | només via Caddy públic |
| DRAWINGS | `https://<DOMAIN>/drawings/` | `drawings-app:8080` (prefix `/drawings`) | només via Caddy públic |
| FileBrowser | `https://<DOMAIN>/files/` | `filebrowser:8080` (baseURL `/files`) | només via Caddy públic |
| CaptionIt | `https://<DOMAIN>/captionit/` | `captionit-web:80` / `captionit-api:8080` (prefix `/captionit`) | només via Caddy públic; `captionit.homelab:8080` redirigeix a HTTPS |
| Pokémon Showdown | `https://<SHOWDOWN_DOMAIN>/` | `showdown:8000` | perfil opcional, només via Caddy públic; WebSockets automàtics |
| Homepage | `https://home.homelab:8443` | `homepage:3000` | només LAN (`caddy-local`, `basic_auth`, CA interna) |
| Uptime Kuma | `https://uptime.homelab:8443` | `uptime-kuma:3001` | només LAN (`caddy-local`, `basic_auth`, CA interna) |
| AdGuard Home | `https://adguard.homelab:8443` | `adguard:3000` | només LAN (`caddy-local`, login propi, CA interna) |
| AdGuard DNS | `192.0.2.10:53` | host (Docker) | només LAN (UFW + DOCKER-USER) |
| Caddy local (HTTP redirect / HTTPS) | `192.0.2.10:8080/8443` | `caddy-local:8080/8443` | només LAN (UFW + DOCKER-USER) |

Qualsevol altra ruta del domini públic retorna 404. Els panells
`*.homelab:8443` requereixen que aquests noms resolguin a `LAN_IP` a la xarxa
local (reescriptura DNS a AdGuard Home; no editis `/etc/hosts`). CaptionIt ja
no es serveix per HTTP a la LAN: `captionit.homelab:8080` només redirigeix a la
ruta pública HTTPS. Per a accés remot cal túnels SSH o VPN, que no formen part
de la configuració base.

## Observacions tècniques dels projectes

- **Barcodes**: el `Dockerfile` fa build amb Maven i JDK 25; la imatge runtime
  `eclipse-temurin:25-jre` ha de ser arm64. El compose original publica
  `${BARCODE_PORT}:8080`; al homelab **no** es publica, només `expose`/xarxa
  `edge`. Té `/health` per healthcheck. La imatge pròpia
  (`images/barcodes/Dockerfile`) construeix des de `APPS_DIR/Barcodes`, reescriu
  `index.html` (`/styles.css`, `/app.js`, `/`) i `app.js` (`/api/encode`,
  `/api/decode`) cap a `/barcodes/...` i falla el build si els patrons esperats
  no hi són.
- **DRAWINGS**: el compose de producció manté MySQL només a la xarxa interna i
  no publica phpMyAdmin. El contenidor app necessita
  `SERVER_FORWARD_HEADERS_STRATEGY=framework` i `SESSION_COOKIE_SECURE=true`.
  Flyway aplica les migracions a l'arrencada. La imatge pròpia
  (`images/drawings/Dockerfile`) adapta les rutes JS i l'historial del navegador
  a `/drawings/drawings/...`, i falla el build si els patrons esperats no hi
  són; la resta d'enllaços els genera Thymeleaf/Spring amb
  `X-Forwarded-Prefix: /drawings`. La sincronització entre versions utilitza
  SSE autenticat, heartbeats i dades de la versió més recent. Els conflictes
  simultanis es rebutgen sense descartar els canvis locals.
- **Barcodes/DRAWINGS** requereixen JDK 25 al build; els
  Dockerfiles multietapa ho resolen dins del build. Assegura't que les imatges
  base tinguin manifest arm64 (`docker buildx imagetools inspect <imatge>`).
- **CaptionIt**: adaptat a `compose/apps/captionit.yml` amb l'Opció B.
  `captionit-db` (`postgres:17.6-bookworm`) viu només a `captionit_backend`, amb
  dades a `${STATE_DIR}/captionit/postgres` i scripts `initdb` que creen el rol
  mínim `captionit_app` (sense superusuari, sense BYPASSRLS, RLS default-deny) i
  eliminen `anon`/`authenticator`/`game_writer`. `captionit-api` (Java 25 +
  Spring Boot 4.2.1, build de `backend/`) i `captionit-web` (build Vite
  multi-pàgina amb `base: '/captionit/'`, servit per Apache endurit) són a
  `edge`, sense ports publicats. Caddy públic (`proxy/sites/00-homelab.caddy`)
  enruta `/captionit/api/*` cap a `captionit-api:8080` conservant el context
  path i amb `flush_interval -1`, i `/captionit/*` cap a `captionit-web:80` amb
  `handle_path`; `/captionit` redirigeix a `/captionit/`. La sessió és una
  cookie `HttpOnly`/`Secure`/`SameSite=Lax` amb `Path=/captionit`; el servidor
  comprova sala, amfitrió, fase, torn i vot, i l'SSE està autenticat i filtrat
  per sala. El frontend ja no fa servir localStorage per al token ni crides
  directes a PostgREST. No es despleguen `pgadmin` ni `swagger`.
- Cap projecte necessita Tomcat extern: Barcodes i DRAWINGS
  són Spring Boot/Java amb servidor embegut (JAR). La plantilla `compose/templates/tomcat.yml`
  queda per a futurs WAR o aplicacions Java que vulguis desplegar en Tomcat
  separat, complint el requisit d'aïllament per projecte.
