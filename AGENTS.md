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
- **Data de referència d'aquest estat:** 25/12/2026. La Pi 5 ja està engegada
  i accessible per SSH a `192.0.2.10` (`ssh homelab`); Docker i `/opt/apps`
  encara no estan instal·lats (fases 2–9 del runbook pendents).
- **Regla d'or:** no imprimir mai secrets a la consola ni al xat. No fer
  `Get-Content .env` / `cat .env`; si cal comprovar una variable, filtrar només
  el nom, si existeix o la longitud, mai el valor.

## 2. Ordre de lectura recomanat

1. **Aquest fitxer** (`AGENTS.md`).
2. [`PENDENTS.md`](PENDENTS.md): estat, tasques fetes/pendents i optimitzacions.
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

## 3. Estat actual (25/12/2026)

### Fet i verificat

- **Repositori:** tots els serveis implementats i validats estàticament amb
  Docker: `docker compose config` OK amb `.env` (perfils `apps` i `monitoring`),
  `bash -n` OK als scripts, cap `CHANGE_ME` al `.env` local, escaneig de
  secrets sense coincidències. CaptionIt ja està migrat a l'**Opció B** (backend
  Java 25/Spring Boot 4.2.1, cookie HttpOnly, SSE per sala, RLS i rol
  `captionit_app`; sense PostgREST/SSE Node/JWT/`basic_auth` a `caddy-local`):
  `mvn test`, `npm run lint` i `npm run build` passen al PC.
- **Pi 5 en marxa (25/12/2026):** accessible a `192.0.2.10` (`ssh homelab`
  amb la clau `.local-secrets/homelab_ed25519`), hostname `homelab`, `eth0`
  activa, `sudo -n` sense contrasenya. Encara **no** hi ha Docker Engine,
  Compose plugin ni `/opt/apps`; les fases 2–9 del runbook estan pendents.
  El `CAPTIONIT_APP_PASSWORD` ja s'ha afegit al `.env` local (el `.env` encara
  conté `CAPTIONIT_JWT_SECRET` i `CAPTIONIT_BASIC_AUTH_*` antics, que ja no es
  fan servir i es poden treure en copiar-lo a la Pi).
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
  - **Pendent a l'AX10 (25/12):** només la reserva DHCP `192.0.2.10` per a
    la MAC de la Pi.
- **Domini i DDNS (Bloc 2, fet):** `example.com` apunta a
  `203.0.113.81` (comprovat; sense AAAA antic). El token DuckDNS és només a
  `.local-secrets/ddns.env` (local) i, al servidor, a `/etc/homelab/ddns.env`
  (`chmod 600`); mai a `.env` ni a Git.
- **SMTP / credencials (Bloc 3, fet):** Gmail SMTP amb 2FA verificada activa.
  La contrasenya d'aplicació "Homelab Uptime Kuma" es va regenerar el 23/12/2026
  i és al gestor de contrasenyes i a `CREDENCIALS.txt` (ignorat). Pendent només
  aplicar-la a la UI d'Uptime Kuma el 25/12.
- **Configuració local:** `.env` local (ignorat) complet amb secrets reals,
  `LAN_IP=192.0.2.10`, `LAN_CIDR=192.0.2.10/24`, `LAN_IFACE=eth0`,
  `COMPOSE_PROFILES=apps`. Els secrets i el `.env` real encara no són a la Pi:
  es copien a la Fase 2 del runbook.
- **Backups restic:** `scripts/backup.sh` i `scripts/backup.env.example`
  inclouen **rotació automàtica progressiva per espai** a `/mnt/backup-sd`
  (nivells normal → estricte → mínim, amb `--keep-last >= 1`, verificació de
  l'últim snapshot i `SPACE_PRUNE_DRY_RUN` configurable). `CRITICAL_NAS_PATHS`
  queda **buit** fins que es creïn carpetes a FileBrowser. Vegeu §6.

### Pendent

1. **25/12/2026 — continuar la posada en marxa de la Pi:** seguir
   [`docs/pla-25-12.md`](docs/pla-25-12.md) des de la **Fase 2** (repo, Docker,
   secrets, seguretat host, TLS, apps, AdGuard/Uptime Kuma/Homepage, microSD de
   backups, verificació i reinici complet).
   - Reserva DHCP `192.0.2.10` → MAC de la Pi a l'AX10 (únic pas de router
     pendent; el forwarding HGU i AX10 ja és actiu).
   - Copiar a la Pi només `.env`, `.local-secrets/ddns.env` i
     `.local-secrets/restic-password`; **mai** `CREDENCIALS.txt`.
   - **No executar `scripts/00-partition-nvme.sh`**: l'NVMe ja està gravat i
     verificat.
2. **Decisió `CRITICAL_NAS_PATHS` (Fase 8):** de moment queda **buit** perquè
   encara no hi ha dades pujades al NAS; els fitxers de `/srv/nas` **no** es
   copien. Quan es creïn carpetes a FileBrowser, afegir-hi només les crítiques
   (la primera candidata és `/srv/nas/general/documents`; després carpetes de
   clients/projectes petits). Mantenir `SPACE_PRUNE_ENABLED=1` amb els llindars
   per defecte. Vegeu §6.
3. **Post-desplegament:** actualitzar `PENDENTS.md` amb resultats reals, proves
   de backup/restore, publicar enllaços públics `/files/`, `/barcodes/`,
   `/drawings/` als repositoris/perfil/portafoli i opcionalment CI/CD.
4. **Opcional no imprescindible:** prebuild arm64 amb `docker buildx` i GHCR.

## 4. Topologia i decisions fixes

```text
Internet
  └─ Movistar HGU GPT-2742GX4X5v6 · 192.0.2.10 · WAN 203.0.113.81 (PPPoE, sense CGNAT)
       │  ACTIU: 80/tcp, 443/tcp, 443/udp → 192.0.2.10 (WAN de l'AX10, reservada a l'HGU)
       └─ TP-Link Archer AX10 / AX1500 · 192.0.2.10 · WAN 192.0.2.10
            │  ACTIU: 80/tcp, 443/tcp, 443/udp → 192.0.2.10
            └─ Raspberry Pi 5 · 192.0.2.10 (reserva DHCP PENDENT amb la MAC)
```

- **No cal bridge ni DMZ:** es manté el doble forwarding HGU → AX10 → Pi.
- **No tocar mai `/etc/hosts` del PC.** Els noms `*.homelab` es resolen dins
  AdGuard Home a la Pi (`adguard.homelab`, `uptime.homelab`, `home.homelab`,
  `captionit.homelab` → `192.0.2.10`). Les reescritures DNS les configura
  l'assistent a AdGuard Home quan la Pi estigui en marxa.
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
- **De moment queda buida (`CRITICAL_NAS_PATHS=""`) i `/srv/nas` no es copia**,
  perquè encara no hi ha dades pujades al NAS. restic sí que copia
  `/opt/homelab`, `/srv/homelab`, `/etc/homelab`, configuració de seguretat,
  `/etc/fstab` i els dumps SQL de MySQL/PostgreSQL.
- Els fitxers que es pugin a FileBrowser viuran a `/srv/nas/general` i
  `/srv/nas/clients`. Quan es creïn carpetes, afegir-hi **només** les crítiques
  o projectes petits existents; la primera candidata és
  `/srv/nas/general/documents`. No inventar rutes que no existeixin.
- La microSD de 128 GB no pot contenir tot el NVMe (~500 GB). Cal vigilar
  l'espai amb `df -h /mnt/backup-sd` i `restic stats`.
- Format: rutes existents separades per espais, sense espais als noms. Exemple:
  `CRITICAL_NAS_PATHS="/srv/nas/general/documents /srv/nas/clients/acme"`.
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
2. Comprovar `git status --short` i `git log -3 --oneline` (hauria d'estar net i
   actualitzat a `origin/main`).
3. La Pi ja és en marxa: continuar el runbook des de la **Fase 2** (repo,
   Docker, secrets, seguretat host, TLS, CaptionIt, resta d'apps, backups i
   verificació). No executar mai `scripts/00-partition-nvme.sh`.
4. Durant el desplegament, demanar a l'usuari els resultats reals de les
   comprovacions, actualitzar `PENDENTS.md` i la documentació, i no inventar
   proves no executades.
