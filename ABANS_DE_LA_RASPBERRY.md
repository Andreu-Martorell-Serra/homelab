# Tasques prèvies abans de tenir la Raspberry Pi

> **Data:** 20/12/2026. Llista del que es pot deixar preparat sense tenir encara la Raspberry Pi 5.
> **Estat:** el que es podia fer des del repositori (bloc 3 i builds del bloc 4) ja està **fet i validat amb Docker**; el que depèn de comptes, decisions del usuari o del maquinari real queda marcat com a pendent.

## 1. Comptes, dominis i credencials — PENDENT (requereix el usuari)

- [ ] **Triar domini i subdominis:** `barcodes`, `drawings`, `serrasport`, `files`, `portfolio`, `flappy`, `captionit`, `home`, `uptime` i `adguard` (tots definits a `.env.example`).
- [ ] **Crear la zona a deSEC** (o DuckDNS), generar el **token DDNS** i decidir l'esquema: registres `A` si la IP és fixa o `CNAME` cap al hostname DDNS si és dinàmica.
- [ ] **Comprovar si tens IP pública real** (no CGNAT) i si el router/ISP permet els ports 80 i 443. Es pot provar amb un port forwarding temporal al PC.
- [ ] **Correu per a ACME** i compte **SMTP** (per als formularis de contacte futurs) o canal de notificació **ntfy/Telegram/Discord**.
- [ ] **Generar i guardar totes les contrasenyes** al gestor de contrasenyes: FileBrowser, Samba, MySQL de DRAWINGS, PostgreSQL i JWT de CaptionIt, restic, hashes `basic_auth` de Caddy (CaptionIt, Homepage, Uptime Kuma), admin d'AdGuard i Uptime Kuma, tokens de DDNS i `HOMEPAGE_VAR_*`.

## 2. Decisions — RESOLTES (aplicades al repo)

- [x] **AdGuard:** mode bridge (`edge` + `dns_egress`), 53 només a `LAN_IP`, panell només LAN via Caddy (`remote_ip private_ranges`), `DOCKER-USER` + UFW per al 53.
- [x] **Exposició:** Homepage, Uptime Kuma i CaptionIt amb HTTPS + `basic_auth` de Caddy; AdGuard només LAN; la resta segons el disseny original.
- [x] **Homepage:** estat dels contenidors amb `docker-socket-proxy` (només lectura, xarxa interna `socket_proxy`).
- [x] **Uptime Kuma:** SQLite a `${STATE_DIR}/uptime-kuma`; canal de notificació i status page es configuren al servidor (pendent al usuari).
- [x] **Formularis futurs:** SQLite recomanat per a Portfolio/SerraSport (documentat a `PENDENTS.md` §4.4); pendent d'implementar quan es facin els formularis.
- [ ] **Swap/zram** al NVMe: mida (recomanat zram 1–2 GB + swap 2–4 GB); pendent d'aplicar al servidor (vegeu `OPTIMITSACIO_PENDENT.md`).

## 3. Repositori homelab — FET I VALIDAT

- [x] Compose de **FlappyBird**, **CaptionIt** producció, **AdGuard Home**, **Uptime Kuma**, **Homepage** i **docker-socket-proxy**.
- [x] **Xarxes noves** (`captionit_backend`, `monitoring`, `dns_egress`, `socket_proxy`) i perfils (`apps`, `nfs`, `sites`, `monitoring`, `templates`).
- [x] **Llocs Caddy** nous (`45-flappybird`, `50-captionit`, `55-adguard`, `65-uptime-kuma`, `70-homepage`), timeout per SSE de CaptionIt, allowlist/basic auth, `compose/proxy.yml` i `.env.example` actualitzats (hashes entre cometes simples).
- [x] **YAML de Homepage** (`homepage/config/`) i script `scripts/extract-flappybird.sh`.
- [x] **CaptionIt** adaptat: build de producció amb URLs de mateix origen (`images/captionit/web.Dockerfile`), CORS restringit, capçaleres CORS eliminades a Caddy i `basic_auth` per defecte mentre no s'endureixin RLS/endpoints.
- [x] **Scripts** actualitzats: `bootstrap-host.sh` (directoris nous), `apply-ufw.sh` (53 LAN), `apply-docker-user.sh` + `homelab-firewall.service`, Fail2ban (`caddy-auth`), `backup.sh`/`restore.sh` (PostgreSQL de CaptionIt, aturada breu d'Uptime Kuma, `homelab-firewall.service`), `healthcheck.sh`.
- [x] **Docs/checklist** actualitzats (`README.md`, `docs/*`, `PENDENTS.md`).
- [x] **Validacions**: `docker compose config` (perfil per defecte i tots els perfils), `caddy validate`, `bash -n` de tots els `.sh`, fitxers LF/UTF-8 sense BOM, i proves locals amb Docker (Caddy, CaptionIt, Homepage, AdGuard, Uptime Kuma, FlappyBird, SerraSport, socket-proxy).

## 4. Builds i artefactes — FET (llevat del prebuild arm64 opcional)

- [x] **SerraSport**: `npm ci && npm run build` provat en una còpia temporal; `dist/` amb `/assets/...` servit correctament per l'Apache endurit.
- [x] **CaptionIt frontend**: build multi-etapa provat via `images/captionit/web.Dockerfile`; imatge `homelab/captionit-web:local` i `homelab/captionit-sse:local` construïdes i provades.
- [x] **FlappyBird**: `scripts/extract-flappybird.sh` provat amb el ZIP real en una còpia temporal; `index.html`, `.wasm` (`application/wasm`) i `.pck` (`application/octet-stream`) servits per Apache. Els repos font de `C:\GIT` no s'han modificat.
- [ ] **Opcional — prebuild arm64 amb `docker buildx` i pujada a GHCR**: pendent; requereix compte/token de GHCR i no és imprescindible (els Dockerfiles multi-etapa es construeixen a la Pi).

## 5. Maquinari i mitjans d'instal·lació — PENDENT (requereix el usuari)

- [ ] Descarregar i verificar **Raspberry Pi OS Lite 64-bit** i **Raspberry Pi Imager**.
- [ ] Preparar una **SD/USB live** d'instal·lació, a part de la microSD de 64 GB de backups.
- [ ] Generar una **clau SSH ed25519** dedicada per a la Pi i configurar Imager: hostname `homelab`, usuari `deploy`, clau pública, zona horària, Ethernet.
- [ ] Verificar maquinari: NVMe + HAT/adaptador compatible, refrigeració activa, font d'alimentació oficial 27 W, caixa, Ethernet i microSD high endurance.
- [ ] Tenir accés admin al router per a la reserva DHCP i el port forwarding.

## 6. Què no es pot fer fins tenir la Pi — PENDENT (maquinari)

- [ ] Particionat LVM del NVMe (`scripts/00-partition-nvme.sh`), format de la microSD de backups i `fstab`.
- [ ] UFW, Fail2ban, `DOCKER-USER`/`homelab-firewall.service` i systemd reals; permisos `root:docker` del `.env`.
- [ ] Proves Samba/NFS des de la LAN, emissió real de certificats TLS, mesura real de RAM/CPU, prova de backup/restore i reinici complet.

## Ordre recomanat

1. ~~Decisions (bloc 2)~~ i ~~implementació del repo (bloc 3)~~ — fets.
2. ~~Builds i artefactes (bloc 4)~~ — fets (prebuild GHCR opcional).
3. Comptes i DNS (bloc 1).
4. Preparar maquinari i mitjans (bloc 5).
5. Instal·lació i proves a la Pi (bloc 6).

Vegeu també [`PENDENTS.md`](PENDENTS.md) i [`OPTIMITSACIO_PENDENT.md`](OPTIMITSACIO_PENDENT.md).
