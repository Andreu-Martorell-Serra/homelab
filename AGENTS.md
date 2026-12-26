# AGENTS.md — Guia de continuïtat per a un xat nou

> **Llegeix això primer.** Aquest fitxer permet continuar el projecte en un xat
> nou sense context previ. No conté cap secret. Els valors reals són als fitxers
> ignorats locals (`.env`, `.local-secrets/`, `CREDENCIALS.txt`) i al gestor de
> contrasenyes de l'usuari.

## 1. Context bàsic

- **Projecte:** homelab domèstic de producció sobre Raspberry Pi 5 (8 GB RAM),
  SSD NVMe ~500 GB i microSD de 128 GB per a backups. Tot el programari és
  gratuït i open source.
- **Directori de treball:** `%HOMELAB_REPO%` (Windows, PowerShell). No modifiquis
  res fora d'aquest directori.
- **Remot Git:** `origin` → `https://github.com/Andreu-Martorell-Serra/homelab.git`
  (branca `main`). Els canvis es committen i es pugen a `origin/main`.
- **Idioma:** documentació i respostes en **català**.
- **Data de referència d'aquest estat:** 26/12/2026, després del primer
  desplegament, de la verificació remota i del tancament d'Uptime Kuma. La Pi
  és accessible per SSH a `192.0.2.10` (`ssh homelab`); Docker i els serveis
  principals ja estan desplegats. Els únics pendents vigents són els indicats a
  `PENDENTS.md` (Git/CI-CD/publicació i proves funcionals/manuals).
- **Regla d'or:** no imprimir mai secrets a la consola ni al xat. No fer
  `Get-Content .env` / `cat .env`; si cal comprovar una variable, filtrar només
  el nom, si existeix o la longitud, mai el valor.

## 2. Ordre de lectura recomanat

1. **Aquest fitxer** (`AGENTS.md`).
2. [`PENDENTS.md`](PENDENTS.md): llista única de pendents vigents.
3. [`docs/pla-25-12.md`](docs/pla-25-12.md): **runbook d'execució del 25/12**, en
   ordre exacte i amb comandes SSH. És la guia principal per posar la Pi en marxa.
4. [`docs/install.md`](docs/install.md): detall de cada fase d'instal·lació.
5. [`docs/checklist.md`](docs/checklist.md): comprovacions finals de salut,
   seguretat, logs, TLS i nous dominis de client.
6. [`docs/architecture.md`](docs/architecture.md): arquitectura, xarxes Docker,
   topologia del router, CGNAT/DDNS, disc i RAM.
7. [`docs/backup-restore.md`](docs/backup-restore.md): backups restic a microSD i
   recuperació.
8. [`README.md`](README.md): visió general, inventari i estructura.

## 3. Estat actual (26/12/2026)

### Fet i verificat

- **Repositori:** tots els serveis implementats i validats estàticament amb
  Docker: `docker compose config` OK amb `.env` (perfils `apps` i `monitoring`),
  `bash -n` OK als scripts, cap `CHANGE_ME` al `.env` local, escaneig de
  secrets sense coincidències. CaptionIt ja està migrat a l'**Opció B** (backend
  Java 25/Spring Boot 4.2.1, cookie HttpOnly, SSE per sala, RLS i rol
  `captionit_app`; sense PostgREST/SSE Node/JWT/`basic_auth` a `caddy-local`):
  `mvn test`, `npm run lint` i `npm run build` passen al PC.
- **Pi 5 en marxa (25/12/2026):** accessible a `192.0.2.10` (`ssh homelab`),
  hostname `homelab`, `eth0` activa i `sudo -n` disponible. Docker 29.10.2,
  Compose i cgroup v2 funcionen; `docker info` mostra 7.869 GiB i no dona
  avisos de memòria/swap. Tots els serveis principals (Caddy, FileBrowser,
  Barcodes, DRAWINGS, CaptionIt, AdGuard, Uptime Kuma, Homepage i socket-proxy)
  estan healthy. Les quatre rutes públiques provades retornen 200 i `/` i
  `/uptime/` retornen 404.
- **Firewall (25/12/2026):** `homelab-firewall.service` habilitat; reiniciat
  durant la verificació amb `status=0/SUCCESS`, sense error de permisos, i
  `HOMELAB-DOCKER-USER` limita els ports 53/8080 a `eth0` i
  `192.0.2.10/24`.
- **FileBrowser/Homepage:** `init-filebrowser.sh` executat correctament:
  admin inicialitzat, `baseURL=/files` i Command Runner desactivat. Homepage
  està healthy, `HOMEPAGE_ALLOWED_HOSTS` inclou `home.homelab:8080`, el socket
  proxy retorna 403 a `/images/json` i els widgets d'AdGuard, FileBrowser i
  Uptime Kuma carreguen; el d'Uptime Kuma mostra 11 actius, 0 caiguts i 100 %.
- **Reinici complet (26/12/2026):** Pi reiniciada, tots els contenidors
  principals tornen `Up/healthy` i `healthcheck.sh` dona 40 OK, 2 WARN
  (plantilles opcionals Apache/PHP i Tomcat) i 0 FAIL.
- **Xarxa externa (26/12/2026):** verificat des de dades mòbils que les 4
  rutes públiques funcionen, la resta retorna 404 i només `80/tcp`, `443/tcp`
  i `443/udp` són oberts.
- **CaptionIt (26/12/2026):** prova funcional completa superada amb dos
  navegadors (cookie, SSE, aïllament entre sales, 413 >16 KB, 429 i 308 a
  `captionit.homelab:8080`) i revisió visual/funcional CA/EN; funciona
  perfectament.
- **Uptime Kuma (26/12/2026):** 1 usuari, SQLite i **11 monitors actius a
  60 s** tots en verd (5 HTTP interns: Barcodes `/health`, DRAWINGS, CaptionIt
  web, CaptionIt API `/health` i FileBrowser; DNS i TCP 53 a AdGuard a
  `192.0.2.10`; 4 rutes HTTPS públiques `/files/`, `/barcodes/`,
  `/drawings/` i `/captionit/`; codis acceptats `200-299`). Notificació
  `Gmail Homelab` (SMTP `smtp.gmail.com:587`, STARTTLS, App Password del
  gestor) activa i aplicada als 11 monitors amb prova manual verificada.
  Status page `homelab` publicada amb el grup `Homelab` i els 11 monitors
  (slug alineat amb `HOMEPAGE_VAR_UPTIME_KUMA_SLUG=homelab`).
  `UPTIME_KUMA_WS_ORIGIN_CHECK` queda per defecte (`cors-like`, no bypass).
- **Backups:** `/etc/homelab/backup.env` és mode 600 i coherent amb
  `scripts/backup.env.example` (`CRITICAL_NAS_PATHS="/srv/nas/IMG"`, rotació
  activa, offsite activat cap al PC `192.0.2.10` SMB `HomelabBackups`).
  `/dev/mmcblk0p1` és ext4 muntada a `/mnt/backup-sd`; el repo restic té
  10 snapshots, `restic check` no troba errors, el test de restauració
  MySQL/PostgreSQL ha passat i `homelab-backup.timer` i
  `homelab-offsite.timer` (11:30) estan habilitats. La contrasenya restic és a
  `.local-secrets/restic-password` i `/etc/homelab/restic-password`; còpia al
  gestor de contrasenyes donada per tancada.
- **Maquinari:** Raspberry Pi 5 8 GB, font 27 W, caixa amb refrigeració activa,
  Ethernet, SSD NVMe ~500 GB i HAT/adaptador M.2 comprovats. La imatge Raspberry
  Pi OS Lite 64-bit ja és gravada i verificada a l'SSD amb `firstrun.sh`
  (hostname `homelab`, usuari `homelab-admin`, SSH només amb clau, zona `Europe/Madrid`,
  teclat `es`). No cal repetir el particionat.
- **Clau SSH:** parell ed25519 a `.local-secrets/homelab_ed25519` i
  `.local-secrets/homelab_ed25519.pub`; la pública ja és dins `firstrun.sh`.
- **Xarxa i router (Bloc 1, quasi fet):**
  - Movistar HGU `GPT-2742GX4X5v6` a `192.0.2.10`, WAN pública `203.0.113.81`
    (PPPoE, sense CGNAT).
  - TP-Link Archer AX10 / AX1500 a `192.0.2.10`, WAN `192.0.2.10`, LAN
    `192.0.2.10/24`, DHCP `192.0.2.10–192.0.2.10`.
  - Reserva DHCP de `192.0.2.10` (WAN de l'AX10) a l'HGU **feta** el
    23/12/2026.
  - Regles de forwarding **actives a l'HGU**: `Caddy-80` (`80/TCP` →
    `192.0.2.10`) i `Caddy-443` (`443/TCP+UDP` → `192.0.2.10`).
  - Regles de forwarding **actives a l'AX10** (24/12/2026): `Caddy-80`
    (`80/TCP` → `192.0.2.10`) i `Caddy-443` (`443/TCP+UDP` →
    `192.0.2.10`).
  - **Reserva DHCP a l'AX10:** `192.0.2.10` activa per a la MAC Ethernet
    `XX:XX:XX:XX:XX:XX` de la Pi.
- **Domini i DDNS (Bloc 2, fet):** `example.com` apunta a
  `203.0.113.81` (comprovat; sense AAAA antic). El token DuckDNS és només a
  `.local-secrets/ddns.env` (local) i, al servidor, a `/etc/homelab/ddns.env`
  (`chmod 600`); mai a `.env` ni a Git.
- **SMTP / credencials (Bloc 3, fet i aplicat):** Gmail SMTP amb 2FA
  verificada activa; notificació `Gmail Homelab` configurada a Uptime Kuma
  (`smtp.gmail.com`, port `587` STARTTLS, usuari i destinatari `ACME_EMAIL`) i
  prova manual d'enviament verificada el 26/12/2026. La contrasenya
  d'aplicació "Homelab Uptime Kuma" es va regenerar el 23/12/2026 i és al
  gestor de contrasenyes i a `CREDENCIALS.txt` (ignorat), mai al repo.
- **Configuració:** `.env` local (ignorat) i còpia protegida a la Pi amb
  `LAN_IP=192.0.2.10`, `LAN_CIDR=192.0.2.10/24`, `LAN_IFACE=eth0` i els
  perfils `apps,monitoring`. Secrets no impresos.
- **Backups restic:** `scripts/backup.sh` i `scripts/backup.env.example`
  inclouen **rotació automàtica progressiva per espai** a `/mnt/backup-sd`
  (nivells normal → estricte → mínim, amb `--keep-last >= 1`, verificació de
  l'últim snapshot i `SPACE_PRUNE_DRY_RUN` configurable).
  `CRITICAL_NAS_PATHS="/srv/nas/IMG"`; la resta de `/srv/nas` no es copia fins
  que hi hagi carpetes crítiques. Vegeu §6.

### Pendent (exclusivament els de `PENDENTS.md`)

**Git, CI/CD i publicació:**

- Revisar canvis locals i fer `commit`/`push` només amb aprovació explícita,
  sense cap coautor.
- Opcional: prebuild arm64 amb `docker buildx` i pujada a GHCR.
- Preparar CI/CD: workflows, secret `HOMELAB_DISPATCH_TOKEN`, environments,
  runner ARM64 i proves de desplegament.
- Si es fa públic el repo: auditar secrets i historial Git abans de canviar la
  visibilitat.
- Revisar el perfil de GitHub i tots els repositoris.
- Publicar els enllaços als perfils/repositoris si es vol.

**Proves funcionals i manuals:**

- DRAWINGS: login autenticat, permisos, persistència real, dues sessions/SSE en
  temps real, visual/responsive i i18n.

## 4. Topologia i decisions fixes

```text
Internet
  └─ Movistar HGU GPT-2742GX4X5v6 · 192.0.2.10 · WAN 203.0.113.81 (PPPoE, sense CGNAT)
       │  ACTIU: 80/tcp, 443/tcp, 443/udp → 192.0.2.10 (WAN de l'AX10, reservada a l'HGU)
       └─ TP-Link Archer AX10 / AX1500 · 192.0.2.10 · WAN 192.0.2.10
            │  ACTIU: 80/tcp, 443/tcp, 443/udp → 192.0.2.10
            └─ Raspberry Pi 5 · 192.0.2.10 (reserva DHCP activa a l'AX10)
```

- **No cal bridge ni DMZ:** es manté el doble forwarding HGU → AX10 → Pi.
- **No tocar mai `/etc/hosts` del PC.** Els noms `*.homelab` es resolen dins
  AdGuard Home a la Pi (`adguard.homelab`, `uptime.homelab`, `home.homelab`,
  `captionit.homelab` → `192.0.2.10`). Les reescritures DNS les configura
  l'assistent (configuració feta; resolució i bloqueig verificats a la Pi).
- **Exposició pública:** només el domini únic `example.com` i només
  les rutes `/files/`, `/barcodes/`, `/drawings/` i `/captionit/`; la resta
  retorna 404. Ports públics permesos: **només `80/tcp`, `443/tcp` i
  `443/udp`**. Mai `22`, `53`, `3000`, `3001`, `5432`, `8080`, `3306`, etc.
- **Només LAN via `caddy-local` (`http://*.homelab:8080`):** AdGuard Home,
  Uptime Kuma i Homepage. No tenen cap ruta al Caddy públic. CaptionIt es
  publica a `https://example.com/captionit/` amb backend propi
  (Java 25 + Spring Boot 4.2.1); `http://captionit.homelab:8080` només fa
  `redir 308` a la URL pública HTTPS perquè la cookie de sessió és `Secure`.
- **AdGuard Home:** `53/tcp` i `53/udp` només a `LAN_IP`; el port 3000 no es
  publica mai. El router continua fent DHCP (AdGuard DHCP desactivat).
- **Docker pot saltar-se UFW:** els ports 53 i 8080 es protegeixen també amb la
  cadena `DOCKER-USER` (`scripts/apply-docker-user.sh` +
  `systemd/homelab-firewall.service`).
- **Variables clau:** `PI=homelab-admin@192.0.2.10`, `DOMAIN=example.com`,
  `LAN_IP=192.0.2.10`, `LAN_CIDR=192.0.2.10/24`, `LAN_IFACE=eth0`.
- **No executar mai `scripts/00-partition-nvme.sh`:** l'SSD ja està gravat i
  verificat amb una única partició root. Verificar abans que `/` és al NVMe.
- **MicroSD:** només per al repo restic (`/mnt/backup-sd`), mai swap, logs ni
  dades; formatar-la des de la Pi seguint la Fase 8 del runbook.

## 5. Regles de seguretat i secretisme

- Fitxers **ignorats per Git** que mai s'han de versionar, copiar a la Pi sense
  necessitat ni mostrar contingut: `.env`, `.local-secrets/` (clau SSH, token
  DuckDNS, `firstrun.sh`, contrasenya restic, credencials), `CREDENCIALS.txt`.
- No fer servir `git add -f` amb aquests fitxers. Abans de cada commit comprovar
  `git status --short` i que no hi hagi secrets en fitxers versionats.
- A la Pi, els secrets es copien només seguint la Fase 2 del runbook
  (`scp` a `/tmp`, instal·lació amb permisos `root:docker 640` o `root:root 600`
  i esborrat segur de les còpies temporals). Mai copiar `CREDENCIALS.txt` a la
  Pi.
- Contrasenyes del gestor: no demanar-les ni repetir-les al xat; si cal una
  credencial, indicar a l'usuari que la prengui del gestor de contrasenyes.
- Si algun secret s'exposa accidentalment al xat, avisar l'usuari perquè el
  revoqui/regeneri i actualitzi el gestor de contrasenyes i `CREDENCIALS.txt`.

## 6. Backups: `CRITICAL_NAS_PATHS` i rotació per espai

### 6.1 `CRITICAL_NAS_PATHS`

- És una variable de `/etc/homelab/backup.env` (plantilla:
  `scripts/backup.env.example`) que llegeix `scripts/backup.sh`.
- **Actualment `CRITICAL_NAS_PATHS="/srv/nas/IMG"`**: restic copia aquesta
  carpeta del NAS, a més de `/opt/homelab`, `/srv/homelab`, `/etc/homelab`,
  configuració de seguretat, `/etc/fstab` i els dumps SQL de
  MySQL/PostgreSQL. `/srv/nas/general` i `/srv/nas/clients` encara no tenen
  dades crítiques i no es copien.
- Els fitxers que es pugin a FileBrowser viuran a `/srv/nas/general` i
  `/srv/nas/clients`. Quan es creïn carpetes amb dades crítiques, afegir-hi
  **només** les crítiques o projectes petits existents (p. ex.
  `/srv/nas/general/documents`). No inventar rutes que no existeixin.
- La microSD de 128 GB no pot contenir tot el NVMe (~500 GB). Cal vigilar
  l'espai amb `df -h /mnt/backup-sd` i `restic stats`.
- Format: rutes existents separades per espais, sense espais als noms. Exemple:
  `CRITICAL_NAS_PATHS="/srv/nas/IMG /srv/nas/general/documents"`.
  Si una ruta no existeix, el backup avisa i la omet.
- `restore.sh` inclou `/srv/nas` només si el snapshot conté alguna ruta crítica
  del NAS.

### 6.2 Rotació automàtica per espai (`/mnt/backup-sd`)

- Configurada a `scripts/backup.env.example` i implementada a
  `scripts/backup.sh`; s'executa **abans de cada backup**.
- **Llindars:** `SPACE_PRUNE_USED_PCT=85` (ús >= 85 %) o
  `SPACE_PRUNE_MIN_FREE_MB=10240` (menys de 10 GiB lliures). Si es compleix
  qualsevol dels dos, s'activa la rotació progressiva:
  1. **Nivell 1:** retenció normal (`RETENTION_DAILY=7`, `WEEKLY=4`,
     `MONTHLY=3`).
  2. **Nivell 2:** retenció estricta (`SPACE_PRUNE_STRICT_DAILY=3`,
     `WEEKLY=2`, `MONTHLY=1`) si l'espai continua baix.
  3. **Nivell 3:** retenció mínima (`--keep-last SPACE_PRUNE_MIN_KEEP=1`) si
     encara continua baix.
- **Seguretat obligatòria:** totes les retencions porten `--keep-last >= 1`
  (mai s'esborra l'últim snapshot), `--tag homelab --group-by host`, lock propi
  de restic dins del `flock` del script, comprovació prèvia que l'últim
  snapshot és llegible i verificació posterior que en queda almenys un de
  llegible; si falla, el backup s'atura amb error. El `restic check` mensual es
  manté.
- **Logs:** cada avís d'espai baix, nivell aplicat, espai recuperat i error
  queda a `journalctl -u homelab-backup` / syslog (`logger`).
- **Dry-run:** `SPACE_PRUNE_DRY_RUN=1` no esborra res ni fa `prune`; registra
  què faria la rotació per espai (nivell 1) i la retenció setmanal. Útil per
  provar els llindars a la Pi.
- Si després del nivell 3 l'espai continua baix, el log ho avisa; cal alliberar
  espai manualment, reduir `CRITICAL_NAS_PATHS` o ampliar el destí.
- Detall complet del flux i recuperació a `docs/backup-restore.md`.

## 7. Validacions abans de commit

Des de `%HOMELAB_REPO%` (els canvis de codi/config només es proven de veritat a
la Pi; al PC es fan comprovacions estàtiques):

```powershell
docker compose -f compose.yaml --env-file .env config --quiet
# Amb tots dos perfils:
$env:COMPOSE_PROFILES='apps,monitoring'; docker compose -f compose.yaml --env-file .env config --quiet; Remove-Item Env:COMPOSE_PROFILES
git diff --check
git status --short
```

- `bash -n` a tots els scripts de `scripts/` (Git Bash o Python + bash).
- Comprovar que `.env` no té cap `CHANGE_ME` i que no hi ha `example.com`
  (excepte `.env.example`).
- Escaneig de secrets: comparar valors de `.env`, `.local-secrets/*` i
  `CREDENCIALS.txt` contra fitxers versionats i historial de Git **sense
  imprimir els valors**; resultat esperat: 0 coincidències.
- Els canvis de documentació es committen i es pugen a `origin/main`.

## 8. Proper pas recomanat en un xat nou

1. Llegir `AGENTS.md`, `PENDENTS.md` i `docs/pla-25-12.md`.
2. Comprovar `git status --short` i `git log -3 --oneline`; preservar sempre
   els canvis locals que ja hi hagi.
3. Continuar pels únics pendents vigents de `PENDENTS.md`: Git/CI-CD/
   publicació i proves funcionals/manuals (DRAWINGS).
4. No executar mai `scripts/00-partition-nvme.sh`; no esborrar la microSD sense
   confirmar-ho. Actualitzar documentació només amb resultats observats.
