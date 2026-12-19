# Tasques prèvies abans de tenir la Raspberry Pi

> **Data:** 19/12/2026. Llista del que es pot deixar preparat sense tenir encara la Raspberry Pi 5. El que depèn del maquinari real (particions, xarxa, TLS, permisos, proves) es fa en arribar-la.

## 1. Comptes, dominis i credencials

- **Triar domini i subdominis:** `barcodes`, `drawings`, `serrasport`, `files`, `portfolio`, `flappy`, `captionit`, `homepage`, `uptime` i `adguard` (els dos darrers cal decidir si públics o només LAN).
- **Crear la zona a deSEC** (o DuckDNS), generar el **token DDNS** i decidir l'esquema: registres `A` si la IP és fixa o `CNAME` cap al hostname DDNS si és dinàmica.
- **Comprovar si tens IP pública real** (no CGNAT) i si el router/ISP permet els ports 80 i 443. Es pot provar amb un port forwarding temporal al PC.
- **Correu per a ACME** i compte **SMTP** (per als formularis de contacte futurs) o canal de notificació **ntfy/Telegram/Discord**.
- **Generar i guardar totes les contrasenyes** al gestor de contrasenyes: FileBrowser, Samba, MySQL de DRAWINGS, PostgreSQL i JWT de CaptionIt, restic, tokens de DDNS i d'AdGuard/Homepage.

## 2. Decisions pendents

Per poder deixar els fitxers tancats cal decidir:
- **AdGuard:** mode bridge (`edge` + `dns_egress`) o `network_mode: host`; panell només LAN/VPN o HTTPS protegit; DNS del router; IPv6.
- **Exposició** de Homepage, Uptime Kuma, CaptionIt i AdGuard: LAN/VPN vs Internet amb basic auth/allowlist.
- **Homepage:** mètode per veure l'estat dels contenidors (recomanat `docker-socket-proxy`).
- **Uptime Kuma:** canal de notificacions i status page.
- **Formularis futurs:** SQLite (recomanat) o una BD compartida per a Portfolio/SerraSport.
- **Swap/zram** al NVMe: mida (recomanat zram 1–2 GB + swap 2–4 GB).

## 3. Repositori homelab (es pot fer ja)

- Crear els **compose pendents**: FlappyBird, CaptionIt producció, AdGuard Home, Uptime Kuma, Homepage i `docker-socket-proxy`.
- Afegir **xarxes noves** (`captionit_backend`, `monitoring`, `dns_egress`, `socket_proxy`) i perfils.
- Crear els **llocs Caddy** nous, ajustar el timeout per SSE de CaptionIt i afegir allowlist/basic auth on calgui; actualitzar `compose/proxy.yml` i `.env.example`.
- Preparar els **YAML de Homepage** i l'script d'extracció de FlappyBird.
- Adaptar **CaptionIt**: build de producció amb URLs de mateix origen, CORS restringit, revisió d'autenticació/RLS abans d'exposar-lo.
- Actualitzar **scripts**: directoris a `bootstrap-host.sh`, UFW (53 LAN), Fail2ban, backup/restore de PostgreSQL i SQLite, `healthcheck.sh`.
- Actualitzar **docs/checklist** i validar-ho tot amb `docker compose config`, `caddy validate`, `bash -n` i proves locals amb Docker (Caddy/Homepage/FileBrowser).

## 4. Builds i artefactes (sense tocar els repos font)

- Construir **SerraSport** (`npm ci && npm run build`) i el frontend de **CaptionIt** en una còpia temporal, amb URLs de producció (`/api`, `/sse`), i comprovar que `dist/` funciona.
- Opcional: preconstruir les imatges **arm64** amb `docker buildx` al PC i desar-les/pujar-les a GHCR per no compilar a la Pi.
- Extreure `FlappyBird-Web.zip` i deixar `web/` amb `index.html` preparat; provar el joc en local amb WebGL2.

## 5. Maquinari i mitjans d'instal·lació

- Descarregar i verificar **Raspberry Pi OS Lite 64-bit** i **Raspberry Pi Imager**.
- Preparar una **SD/USB live** d'instal·lació, a part de la microSD de 64 GB de backups.
- Generar una **clau SSH ed25519** dedicada per a la Pi i configurar Imager: hostname `homelab`, usuari `deploy`, clau pública, zona horària, Ethernet.
- Verificar maquinari: NVMe + HAT/adaptador compatible, refrigeració activa, font d'alimentació oficial 27 W, caixa, Ethernet i microSD high endurance.
- Tenir accés admin al router per a la reserva DHCP i el port forwarding.

## 6. Què no es pot fer fins tenir la Pi

- Particionat LVM del NVMe, format de la microSD de backups i `fstab`.
- UFW, Fail2ban i systemd reals; permisos `root:docker` del `.env`.
- Proves Samba/NFS des de la LAN, emissió real de certificats TLS, mesura real de RAM/CPU, prova de backup/restore i reinici complet.

## Ordre recomanat

1. Decisions (bloc 2).
2. Implementar fitxers pendents al repo (bloc 3).
3. Builds i artefactes (bloc 4).
4. Comptes i DNS (bloc 1).
5. Preparar maquinari i mitjans (bloc 5).

Vegeu també [`PENDENTS.md`](PENDENTS.md) i [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md).
