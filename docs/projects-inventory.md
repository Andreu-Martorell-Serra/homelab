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
| **CaptionIt** | Postgres/Supabase + PostgREST + SSE Node + Vite dev | Compose de desenvolupament, CORS i URLs `localhost` hardcodejades | **No desplegar tal qual.** Cal build de producció del frontend, URLs públiques, CORS restringit, treure pgAdmin/Swagger públics i adaptar xarxa/volums. No inclòs a la base. |
| **FlappyBird** | Godot (joc) | `project.godot` | No és un servei web; no es desplega al servidor. |
| **Andreu-Martorell-Serra** | README de perfil de GitHub | Estàtic | No es desplega. |

## Domini/ports per defecte proposats

| Servei | Hostname (`.env`) | Upstream intern | Port públic |
| --- | --- | --- | --- |
| Barcodes | `barcodes.example.com` | `barcodes:8080` | només via Caddy |
| DRAWINGS | `drawings.example.com` | `drawings-app:8080` | només via Caddy |
| SerraSport | `serrasport.example.com` | `serrasport:80` | només via Caddy |
| Portfolio (opcional) | `portfolio.example.com` | `portfolio:80` | només via Caddy |
| FileBrowser | `files.example.com` | `filebrowser:8080` | només via Caddy |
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
- **CaptionIt**: a més del CORS, el frontend compila amb `VITE_API_URL` i
  `VITE_SSE_URL`; el compose actual apunta a `localhost`. Si s'adapta, hauria
  de tenir xarxa interna pròpia (`captionit_backend`) amb Postgres/PostgREST/SSE,
  només el frontend a `edge`, i TLS via Caddy.
- Cap projecte necessita Tomcat extern: Barcodes, DRAWINGS i Template-SpringBoot
  són Spring Boot/Java amb servidor embegut (JAR). La plantilla `compose/templates/tomcat.yml`
  queda per a futurs WAR o aplicacions Java que vulguis desplegar en Tomcat
  separat, complint el requisit d'aïllament per projecte.
