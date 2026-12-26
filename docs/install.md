# Pla d'instal·lació per fases

Ordre recomanat. Cada fase acaba amb una comprovació abans de passar a la
següent. Tots els comandaments s'executen a la Raspberry Pi (via SSH local o
consola), amb un usuari amb `sudo` (exemple: `homelab-admin`).

Variables d'exemple usades als comandaments:

```bash
HOMELAB=/opt/homelab
APPS=/opt/apps
PI_IP=192.0.2.10
LAN_IFACE=eth0
LAN_CIDR=192.0.2.10/24
DOMAIN=example.com
```

> **Runbook del dia 25/12/2026:** [`pla-25-12.md`](pla-25-12.md), amb l'ordre
> exacte i les comandes SSH per posar la Pi en marxa.

## Fase 0 — Preparació prèvia (router, DNS, SSH)

1. **Reserva DHCP** al TP-Link Archer AX10 (`192.0.2.10`): `192.0.2.10` →
   MAC de la interfície Ethernet de la Pi 5 (activa per a la MAC
   `XX:XX:XX:XX:XX:XX`; o IP estàtica a l'host).
2. **Port forwarding** (doble forwarding: Movistar HGU → TP-Link Archer AX10 →
   Pi):
   - El Movistar HGU (`192.0.2.10`, WAN `203.0.113.81`, PPPoE, sense CGNAT)
     ja té actives `Caddy-80` (`80/TCP` → `192.0.2.10`) i `Caddy-443`
     (`443/TCP+UDP` → `192.0.2.10`), on `192.0.2.10` és la WAN de l'AX10.
   - La reserva DHCP de `192.0.2.10` (WAN de l'AX10) a l'HGU ja està feta
     (23/12/2026).
   - A l'AX10 (`192.0.2.10`, WAN `192.0.2.10`, LAN `192.0.2.10/24`) ja
     hi ha actives des del 24/12/2026 `Caddy-80` (`80/TCP` → `192.0.2.10`) i
     `Caddy-443` (`443/TCP+UDP` → `192.0.2.10`). No reenviïs SSH, DNS, 8080,
     bases de dades ni altres serveis.
   - La reserva DHCP de `192.0.2.10` per a la MAC de la Pi a l'AX10 està
     activa (pas 1).
3. **DNS**:
   - El domini públic és `example.com` (DuckDNS, gratuït). No hi ha
     subdominis: només s'exposen les rutes `/files/`, `/barcodes/`, `/drawings/`
     i `/captionit/` sota aquest domini.
   - El token de DuckDNS es desa **només** a `/etc/homelab/ddns.env` (`chmod
     600`) o, en preparació local, a `.local-secrets/ddns.env` (ignorat per
     Git). Mai a `.env` ni a fitxers versionats. `scripts/ddns-update.sh` i el
     timer `homelab-ddns.timer` actualitzen l'`A` del domini.
   - Clients: que apuntin el seu domini a la IP pública/DDNS (vegeu
     `docs/new-client-domain.md`).
   - **Mai** no reenviïs el port 53 al router: AdGuard només escolta a la LAN.
   - Per als panells locals caldrà que `adguard.homelab`, `uptime.homelab`,
     `home.homelab` i `captionit.homelab` resolguin a `192.0.2.10` a la xarxa
     local (es pot fer amb reescriptures DNS a AdGuard Home, al router o a
     `/etc/hosts`; vegeu la Fase 5b). `captionit.homelab:8080` només redirigeix
     a `https://example.com/captionit/`.
4. **Claus SSH**: al teu PC, `ssh-keygen -t ed25519 -C "homelab"` i copia la
   clau pública a la Pi (`~/.ssh/authorized_keys` de l'usuari `homelab-admin`).
5. Comprova que l'IP pública que veu Internet coincideix amb la WAN del
   Movistar HGU (`192.0.2.10`): `curl -4 https://ifconfig.me/ip` des de dins
   la LAN. Si no coincideix, o la WAN és `100.64.0.0/10` o privada, tens CGNAT
   (vegeu `docs/architecture.md#cgnat`).

## Fase 1 — NVMe, SO i microSD de backups

1. Al PC, instal·la **Raspberry Pi Imager**
   (https://www.raspberrypi.com/software/). Si baixes la imatge a part,
   descarrega **Raspberry Pi OS Lite 64-bit** de
   https://www.raspberrypi.com/software/operating-systems/ i verifica'n el
   SHA256 publicat allà. Grava-la al NVMe (amb lector USB o xarxa) o prepara
   una SD/USB live amb Imager: hostname `homelab`, usuari `homelab-admin`, clau SSH
   pública, sense serveis extra. Habilita l'arrencada des de NVMe
   (EEPROM/boot order) si cal amb `sudo raspi-config` o `rpi-eeprom-config`.

   > **Nota (Imager 2.0.12 + Raspberry Pi OS Trixie):** si fas servir
   > `rpi-imager --cli --first-run-script ...`, l'Imager afegeix
   > `systemd.run=/boot/firstrun.sh` a `cmdline.txt`, però a Trixie la partició
   > de boot es munta a `/boot/firmware`. Cal deixar el camí com
   > `systemd.run=/boot/firmware/firstrun.sh` (i que `firstrun.sh` esborri
   > `/boot/firmware/firstrun.sh` en acabar); el `firstrun.sh` local ja es va
   > preparar així.
2. Primer arrencat des del NVMe, actualitza i instal·la utilitats de disc:

   ```bash
   sudo apt update && sudo apt full-upgrade -y
   sudo apt install -y lvm2 parted e2fsprogs smartmontools
   ```

3. **Layout LVM** (opció recomanada; el script és destructiu i demana
   confirmació explícita). Si ja has gravat una única partició root i no vols
   reparticionar, salta-ho i crea simplement `/srv/nas` i `/srv/homelab` a `/`
   (documenta-ho a `.env`). Per fer el layout LVM cal arrencar des d'una SD/USB
   live diferent de la SD de backups (Raspberry Pi OS) i executar:

   ```bash
   lsblk -o NAME,SIZE,MODEL,TRAN
   sudo bash /media/$USER/bootfs/homelab/scripts/00-partition-nvme.sh /dev/nvme0n1
   ```

   El script crea:
   - `p1` 512 MB vfat `/boot/firmware`
   - `p2` LVM `vg0`: `lv_root` 64G (`/`), `lv_docker` 128G (`/var/lib/docker`),
     `lv_nas` resta (`/srv/nas`)

   Després cal reinstal·lar el SO a `lv_root` o migrar-hi el sistema; si no
   vols aquesta complexitat, fes servir una sola partició ext4 i munta-hi
   `/srv/nas`, `/srv/homelab` i `/var/lib/docker` al mateix disc.

4. **MicroSD 128 GB (uns 119 GiB visibles) com a destí de backups** (partició ext4, sense partició de
   boot; la recuperació es fa reinstal·lant Pi OS i restaurant amb restic).
   Fes-ho **arrencat ja des del NVMe** i amb la SD de backups inserida (no la
   live); comprova abans que `findmnt /` mostra el NVMe/LVM i no la SD:

   ```bash
   findmnt /                         # ha de ser /dev/nvme0n1p2 o /dev/vg0/root
   lsblk -o NAME,SIZE,MODEL,TRAN   # identifica la SD, p.ex. /dev/mmcblk0
   sudo wipefs -a /dev/mmcblk0
   sudo parted -s /dev/mmcblk0 mklabel gpt mkpart backup ext4 1MiB 100%
   sudo mkfs.ext4 -L HOMELAB_BACKUP /dev/mmcblk0p1
   sudo mkdir -p /mnt/backup-sd
   UUID=$(sudo blkid -s UUID -o value /dev/mmcblk0p1)
   echo "UUID=$UUID /mnt/backup-sd ext4 defaults,noatime,nofail 0 2" | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount -a
   df -h /mnt/backup-sd
   ```

   Comprova que el muntatge `/srv/nas` i `/var/lib/docker` (si LVM) també són a
   `/etc/fstab` i que `mount -a` no dona errors.

5. **Optimitzacions bàsiques de l'host** (zram, swapfile al NVMe, sysctl,
   journald i fstrim). El script és idempotent i comprova que l'arrel és al NVMe
   abans de crear cap swapfile (mai swap a la microSD). Executa'l des de la
   còpia del repo (a la Fase 2 el tindràs a `/opt/homelab`):

   ```bash
   sudo bash /media/$USER/bootfs/homelab/scripts/apply-host-tuning.sh
   # o, després de copiar el repo: sudo bash /opt/homelab/scripts/apply-host-tuning.sh
   swapon --show
   zramctl
   sysctl vm.swappiness vm.vfs_cache_pressure
   systemctl is-enabled fstrim.timer
   ```

   Aplica: zram del 25 % de la RAM (~2 GB amb 8 GB, `lz4`, prioritat 100) via
   `zram-tools`; `/swapfile` de 4 GB al NVMe (prioritat 10, afegit a
   `/etc/fstab`); `vm.swappiness=10` i `vm.vfs_cache_pressure=50`
   (`/etc/sysctl.d/99-homelab.conf`); journald amb `SystemMaxUse=500M`
   (`/etc/systemd/journald.conf.d/size.conf`); i `fstrim.timer`. Variables
   opcionals: `SWAP_SIZE_GB`, `SWAP_FILE`, `ZRAM_PERCENT`, `ZRAM_ALGO`,
   `ZRAM_PRIORITY`, `SWAP_PRIORITY`. Si l'arrel no és NVMe el script s'atura;
   per forçar-ho (no recomanat) `ALLOW_SWAP_ON_NON_NVME=1`.

## Fase 2 — Seguretat de l'host (SSH, UFW, Fail2ban)

1. Copia el repo a `/opt/homelab` i els projectes a `/opt/apps` (git clone o
   rsync; no copiïs `.env` de Windows ni `.local-secrets/`).

   ```bash
   sudo mkdir -p /opt/homelab /opt/apps
   sudo cp -a /ruta/al/homelab/. /opt/homelab/
   sudo chown -R homelab-admin:homelab-admin /opt/homelab /opt/apps
   git clone https://github.com/Andreu-Martorell-Serra/Barcodes.git /opt/apps/Barcodes
   git clone https://github.com/Andreu-Martorell-Serra/DRAWINGS.git /opt/apps/DRAWINGS
   git clone https://github.com/Andreu-Martorell-Serra/CaptionIt.git /opt/apps/CaptionIt
   ```

2. **SSH només claus**:

   ```bash
   sudo install -d -m 755 /etc/ssh/sshd_config.d
   sudo install -m 644 /opt/homelab/security/ssh/99-homelab-hardening.conf /etc/ssh/sshd_config.d/99-homelab-hardening.conf
   # Edita AllowUsers si el teu usuari no és homelab-admin
   sudo sshd -t && sudo systemctl reload ssh
   ```

   Comprova-ho **sense tancar la sessió actual** obrint una altra terminal:
   `ssh homelab-admin@192.0.2.10 true`. Si falla, corregeix abans de tancar.

3. **UFW** (revisa primer l'script; usa `LAN_IFACE` i `LAN_CIDR` de `.env`):

   ```bash
   sudo cp /opt/homelab/.env.example /opt/homelab/.env
   sudo chown root:docker /opt/homelab/.env
   sudo chmod 640 /opt/homelab/.env
   sudo nano /opt/homelab/.env          # posa els TEUS valors (LAN_IFACE, LAN_CIDR, LAN_IP, DOMAIN...)
   sudo bash /opt/homelab/scripts/apply-ufw.sh
   sudo ufw status verbose
   ```

   Resultat esperat: entrada per defecte `deny`, sortida `allow`; 22/tcp només
   des de LAN (o `limit` si necessites SSH extern), 80/tcp i 443/tcp/443udp
   oberts, i 53/tcp+53/udp i 8080/tcp només des de LAN.

   `apply-ufw.sh` també aplica la cadena `DOCKER-USER` (`scripts/apply-docker-user.sh`)
   que limita el 53 d'AdGuard i el 8080 de `caddy-local` a `LAN_CIDR` per
   `LAN_IFACE`. Perquè es reapliqui a cada arrencada (Docker la buida en
   reiniciar-se):

   ```bash
   sudo cp /opt/homelab/systemd/homelab-firewall.service /etc/systemd/system/
   sudo systemctl daemon-reload && sudo systemctl enable --now homelab-firewall.service
   sudo iptables -S DOCKER-USER
   ```

4. **Fail2ban**:

   ```bash
   sudo apt install -y fail2ban
   sudo install -m 644 /opt/homelab/security/fail2ban/jail.local /etc/fail2ban/jail.local
   sudo install -m 644 /opt/homelab/security/fail2ban/filter.d/caddy-auth.conf /etc/fail2ban/filter.d/caddy-auth.conf
   sudo install -m 644 /opt/homelab/security/fail2ban/action.d/docker-user.conf /etc/fail2ban/action.d/docker-user.conf
   # Ajusta ignoreip/LAN_CIDR a jail.local
   # Crea els logs buits de Caddy perquè les jails tinguin logpath des del primer moment
   sudo install -d -m 755 /var/log/caddy
   sudo touch /var/log/caddy/access.log /var/log/caddy/local-access.log
   sudo chmod 644 /var/log/caddy/access.log /var/log/caddy/local-access.log
   sudo fail2ban-client -t && sudo systemctl enable --now fail2ban
   sudo fail2ban-client status sshd
   ```

5. Desactiva serveis innecessàries (opcional): `sudo systemctl disable --now bluetooth hciuart avahi-daemon`
   si no els uses (Avahi pot ajudar a descobrir el NAS; decideix-ho).

## Fase 3 — Docker, directoris i `.env`

1. Instal·la Docker Engine + Compose plugin (script oficial de Docker, gratuït):

   ```bash
   curl -fsSL https://get.docker.com | sudo sh
   sudo usermod -aG docker homelab-admin
   newgrp docker   # o tanca/obre sessió
   docker version && docker compose version
   ```

   Si prefereixes paquets de Debian: `sudo apt install docker.io docker-compose-plugin`
   (comprova que `docker compose version` sigui ≥ 2.20 per `include`/profiles).

2. **`.env`** (ja creat a la fase 2; revisa'l sencer):

   ```bash
   sudo nano /opt/homelab/.env
   ```

   Valors obligatoris: `HOMELAB_DIR=/opt/homelab`, `APPS_DIR=/opt/apps`,
   `STATE_DIR=/srv/homelab`, `NAS_DATA_DIR=/srv/nas`, `PUID`/`PGID` (1000),
   `TZ`, `LAN_CIDR`, `LAN_IFACE`, `LAN_IP`, `ACME_EMAIL`, `DOMAIN`,
   `CADDY_LOG_DIR=/var/log/caddy`, contrasenyes úniques de MySQL, PostgreSQL de
   CaptionIt (`CAPTIONIT_DB_PASSWORD` per al superusuari i
   `CAPTIONIT_APP_PASSWORD` per al rol `captionit_app`, totes dues diferents) i
   FileBrowser. Genera contrasenyes amb `openssl rand -hex 32` (o
   `openssl rand -base64 32 | tr -d '/+='` per a les que no van a una URI) i
   per als hashes `basic_auth` de `caddy-local`
   (`HOMEPAGE_BASIC_AUTH_HASH` i `UPTIME_KUMA_BASIC_AUTH_HASH`) genera'ls amb
   `docker run --rm caddy:2.10.2 caddy hash-password` i posa'ls **entre
   cometes simples** (`'$2a$14$...'`) perquè Compose no interpoli els `$`.
   CaptionIt ja no necessita `CAPTIONIT_JWT_SECRET` ni `CAPTIONIT_BASIC_AUTH_*`
   (si són al `.env`, es poden esborrar).
   `COMPOSE_PROFILES` per defecte és `apps`; afegeix-hi `monitoring` per
   activar AdGuard, Uptime Kuma i Homepage. **No posis cap token DDNS a `.env`.**

3. **Token DuckDNS** (fora del repo i de `.env`): crea `/etc/homelab/ddns.env`
   amb `DUCKDNS_DOMAINS=amartorells`, `DUCKDNS_TOKEN=<token real>` i
   `PUBLIC_IP_URL=https://api.ipify.org`, permisos `600` (vegeu Fase 7).

4. **Bootstrap de directoris i permisos**:

   ```bash
   sudo bash /opt/homelab/scripts/bootstrap-host.sh
   ```

   Crea `/srv/homelab/*`, `/srv/nas/{general,clients}`, logs de Caddy,
   copia `settings.json` de FileBrowser (amb `baseURL: /files`) si no existeix,
   ajusta propietaris a `PUID:PGID` i dona permisos d'execució als scripts
   (necessari per a systemd).

5. Comprova la configuració Compose sense aixecar res:

   ```bash
   cd /opt/homelab && docker compose config --quiet && echo OK
   ```

## Fase 4 — Proxy invers Caddy + TLS

1. Aixeca només els Caddy (el perfil `apps` vindrà després):

   ```bash
   cd /opt/homelab
   docker compose up -d --build caddy caddy-local
   docker compose logs -f caddy
   ```

   El primer `up` construeix la imatge pròpia `homelab/caddy:local`
   (`images/caddy/Dockerfile`: Caddy 2.10.2 + `caddy-ratelimit` amb `xcaddy`),
   que pot trigar uns minuts a la Pi i necessita Internet. Hauries de veure
   l'obtenció del certificat de `DOMAIN`. Cal que el registre DNS de DuckDNS ja
   apunti a la IP pública i que els ports 80/443 arribin a la Pi (el Movistar
   HGU i l'AX10 ja reenvien cap a la Pi `192.0.2.10`; cal que la reserva DHCP
   de la Pi a l'AX10 estigui feta).

2. Comprovacions:

   ```bash
   curl -I http://example.com          # 308/301 -> https
   curl -Iv https://example.com        # certificat Let's Encrypt vàlid
   docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
   docker compose exec caddy-local caddy validate --config /etc/caddy/Caddyfile.local
   ```

   Si els backends encara no estan aixecats donarà 502 a les rutes públiques,
   però el certificat i el handshake TLS han de funcionar; la resta de rutes
   han de retornar 404. Revisa logs:

   ```bash
   tail -n 50 /var/log/caddy/access.log
   docker compose logs caddy caddy-local | tail -n 50
   ```

3. **Reload després de canvis**:

   ```bash
   docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile && \
   docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
   docker compose exec caddy-local caddy validate --config /etc/caddy/Caddyfile.local && \
   docker compose exec caddy-local caddy reload --config /etc/caddy/Caddyfile.local
   ```

## Fase 5 — Projectes web: Barcodes, DRAWINGS, CaptionIt i plantilles

Activa els perfils al `.env`: `COMPOSE_PROFILES=apps` per defecte; afegeix-hi
`monitoring` (AdGuard, Uptime Kuma i Homepage) quan els vulguis. Les plantilles
Apache/Tomcat queden al perfil `templates` i no s'aixequen soles.

1. **Barcodes** (Java 25, contenidor propi, prefix públic `/barcodes`):

   ```bash
   cd /opt/homelab && docker compose up -d --build barcodes
   curl -fsS https://example.com/barcodes/health
   curl -I https://example.com/barcodes/
   ```

   La imatge es construeix amb `images/barcodes/Dockerfile` des de
   `/opt/apps/Barcodes`; adapta `index.html` i `app.js` al prefix `/barcodes` i
   falla si els patrons esperats canvien. Revisa que els recursos estàtics i les
   crides `/barcodes/api/*` funcionin des del navegador.

2. **DRAWINGS** (Spring Boot + MySQL 8.4, prefix públic `/drawings`):

   ```bash
   docker compose up -d --build drawings-mysql drawings-app
   docker compose ps
   curl -I https://example.com/drawings/
   ```

   La imatge es construeix amb `images/drawings/Dockerfile` des de
   `/opt/apps/DRAWINGS`; adapta els tres literals JS de `/drawings` i Caddy
   envia `X-Forwarded-Prefix: /drawings` perquè Thymeleaf/Spring generin la
   resta d'enllaços amb el prefix. Després del login és normal veure rutes com
   `/drawings/drawings/editor`.

   La BD només és a `drawings_backend`; no té ports publicats. Els secrets surten
   de `.env` (`DRAWINGS_DB_PASSWORD`, `DRAWINGS_ROOT_PASSWORD`). No despleguis
   `phpmyadmin` en producció; si el necessites, fes-ho amb perfil temporal i
   publicat només a `127.0.0.1`.

3. **CaptionIt** (Opció B: PostgreSQL 17 + API Java 25/Spring Boot 4.2.1 + web
   estàtica, perfil `apps`, públic a `https://example.com/captionit/`):

   ```bash
   cd /opt/homelab
   docker compose --profile apps up -d --build captionit-db captionit-api captionit-web
   docker compose ps
   curl -fsS --resolve example.com:443:127.0.0.1 \
     https://example.com/captionit/api/health   # {"status":"ok"}
   curl -s -o /dev/null -w '%{http_code}\n' --resolve example.com:443:127.0.0.1 \
     https://example.com/captionit/              # 200
   ```

   - `backend/` conté l'API Java (context path `/captionit`, REST
     `/captionit/api/*`, SSE autenticat `/captionit/api/events`) i els scripts
     `initdb` (rol mínim `captionit_app`, RLS default-deny, sense
     `anon`/`authenticator`/JWT). `CAPTIONIT_DB_PASSWORD` és del superusuari i
     `CAPTIONIT_APP_PASSWORD` del rol d'aplicació.
   - `images/captionit/web.Dockerfile` compila el frontend Vite (Node 22 →
     Apache endurit) amb `base: '/captionit/'`; no cal compilar res a mà.
   - `captionit-db` només és a `captionit_backend`; els scripts `initdb` de la
     imatge s'executen amb el volum buit (`${STATE_DIR}/captionit/postgres`).
   - El Caddy públic (`proxy/sites/00-homelab.caddy`) enruta `/captionit/api/*`
     cap a `captionit-api:8080` amb `flush_interval -1` i `/captionit/*` cap a
     `captionit-web:80` amb `handle_path`. `caddy-local` només fa `redir 308` de
     `http://captionit.homelab:8080` a la URL pública HTTPS (la cookie de sessió
     és `Secure`).
   - Prova el joc amb dos navegadors, comprova `Set-Cookie: captionit_session`
     (`HttpOnly; Secure; SameSite=Lax; Path=/captionit`), que un cos > 16 KB
     retorna 413, que superar 60 peticions/minut a `POST /captionit/api/rooms*`
     retorna 429 i que l'SSE aguanta > 2 minuts sense `Content-Encoding`.

4. **Plantilla Apache + PHP** (per a un client/projecte PHP):

   ```bash
   # Copia la carpeta del projecte a sites/template o munta'n una de pròpia
   docker compose --profile templates up -d apache-php
   ```

   Per publicar-la, copia `proxy/sites/80-apache-template.caddy.example` a
   `proxy/sites/80-apache-template.caddy`, posa el domini, valida i recarrega
   Caddy (com a `docs/new-client-domain.md`).

5. **Plantilla Tomcat** (WAR Java):

   ```bash
   cp /ruta/app.war /opt/homelab/tomcat/webapps/app.war
   docker compose --profile templates up -d tomcat
   # Copia proxy/sites/81-tomcat.caddy.example -> .caddy amb el domini i recarrega
   ```

   Per a un client nou, copia el servei de `compose/templates/` a
   `compose/apps/<client>.yml`, canvia noms, xarxa i upstream; no reutilitzis el
   mateix contenidor entre clients.

## Fase 5b — AdGuard Home, Uptime Kuma i Homepage (perfil `monitoring`, només LAN)

1. Afegeix `monitoring` a `COMPOSE_PROFILES` (o usa `--profile monitoring`) i
   aixeca els serveis:

   ```bash
   cd /opt/homelab
   docker compose --profile monitoring up -d adguard uptime-kuma homepage docker-socket-proxy
   docker compose ps
   ```

2. **Noms DNS locals**: els panells es serveixen per `caddy-local` a
   `http://*.homelab:8080`. Cal que `adguard.homelab`, `uptime.homelab`,
   `home.homelab` i `captionit.homelab` resolguin a `LAN_IP`
   (`192.0.2.10`). Opcions: reescriptures DNS a AdGuard Home (un cop
   configurat), regla DNS al router o `/etc/hosts` als clients. Aquests noms
   només funcionen dins la LAN; no es publiquen a Internet.
   `captionit.homelab:8080` només redirigeix 308 a
   `https://example.com/captionit/`.

3. **AdGuard Home** (DNS LAN + bloqueig):

   - Obre el panell **només des de la LAN**: `http://adguard.homelab:8080` o per
     túnel SSH. Completa l'assistent inicial: usuari/contrasenya forts, upstream
     DNS (p. ex. Quad9/Cloudflare), bootstrap DNS, llistes de bloqueig, retenció
     del query log curta (24–72 h), **DHCP desactivat** (el router continua
     fent DHCP).
   - Crea les reescriptures DNS dels quatre noms `*.homelab` cap a `LAN_IP`.
   - Comprova que l'host no depèn només d'AdGuard per resoldre (mantén un
     resolver alternatiu) i que `sudo ss -lntup | grep ':53 '` mostra el bind a
     `${LAN_IP}:53` (Docker) sense conflicte amb `systemd-resolved`
     (`127.0.0.53`). Si cal, `DNSStubListener=no` i apunta `/etc/resolv.conf`
     a `/run/systemd/resolve/resolv.conf`.
   - Al router, posa el DNS del DHCP a `LAN_IP` (i revisa IPv6 perquè no
     bypassi AdGuard). Des de fora de la LAN, 53/tcp i 53/udp no han de
     respondre; comprova-ho. El panell 3000 no es publica mai i no té ruta al
     domini públic.
   - Guarda les credencials al gestor de contrasenyes i posa-les també a
     `.env` (`HOMEPAGE_VAR_ADGUARD_USER` / `HOMEPAGE_VAR_ADGUARD_PASSWORD`).

4. **Uptime Kuma** (fet i verificat el 26/12/2026):

   - Obre `http://uptime.homelab:8080` (basic_auth de `caddy-local`; usuari/hash
     a `.env`), crea l'admin i tria **SQLite** (volum `${STATE_DIR}/uptime-kuma`).
   - Crea els monitors: HTTP interns (`barcodes:8080/health`, `drawings-app:8080`,
     `captionit-web:80`, `captionit-api:8080/captionit/api/health`,
     `filebrowser:8080`), DNS/TCP 53 a `LAN_IP` i HTTPS públics de les rutes
     `/files/`, `/barcodes/`, `/drawings/` i `/captionit/` sota
     `example.com` (i dominis de clients actius).
   - Configura el canal de notificació (Gmail SMTP; 2FA verificada activa;
     contrasenya d'aplicació "Homelab Uptime Kuma" regenerada el 23/12/2026 i
     guardada al gestor de contrasenyes; host `smtp.gmail.com`, port `587` amb
     STARTTLS, usuari i destinatari iguals a `ACME_EMAIL`) i crea una status
     page (slug a `HOMEPAGE_VAR_UPTIME_KUMA_SLUG`). No guardis la contrasenya
     SMTP al repo.
   - Resultat verificat: 11 monitors actius a 60 s tots en verd (codis acceptats
     `200-299`), notificació `Gmail Homelab` activa i aplicada als 11 monitors
     amb prova manual d'enviament verificada, i status page `homelab` publicada
     amb el grup `Homelab`; widget de Homepage amb 11 actius, 0 caiguts i 100 %.
   - Comprova el login i les actualitzacions en temps real (WebSocket) a través
     de `caddy-local`; mantén `UPTIME_KUMA_WS_ORIGIN_CHECK` per defecte
     (`cors-like`), sense bypass.

5. **Homepage**:

   - Els YAML versionats a `homepage/config/` es copien a
     `${STATE_DIR}/homepage/config` al `bootstrap-host.sh` (només si no
     existeixen). Edita els de `${STATE_DIR}/homepage/config` si vols canvis.
   - Obre `http://home.homelab:8080` (basic_auth de `caddy-local`). Comprova que
     els enllaços públics surten de `HOMEPAGE_VAR_DOMAIN` (`/files/`,
     `/barcodes/`, `/drawings/`, `/captionit/`) i que els panells locals apunten a
     `http://*.homelab:8080`. Comprova que els widgets d'AdGuard, FileBrowser i
     Uptime Kuma carreguen (credencials `HOMEPAGE_VAR_*` a `.env`) i que l'estat
     dels contenidors surt pel `docker-socket-proxy` (només lectura;
     `/images/json` ha de retornar 403).
   - Revisa que `HOMEPAGE_ALLOWED_HOSTS` inclogui `home.homelab:8080` (ja es
     passa des del compose).

## Fase 6 — Accés als fitxers amb FileBrowser

1. **FileBrowser** (només HTTPS darrere Caddy, ruta `/files/`):

   ```bash
   docker compose up -d filebrowser
   docker compose logs -f filebrowser
   sudo bash /opt/homelab/scripts/init-filebrowser.sh   # contrasenya forta, signup off
   ```

   Obre `https://example.com/files/`, inicia sessió amb l'usuari
   admin i la contrasenya generada. Comprova que des de la LAN el port 80/8080
   del contenidor no està publicat (`ss -lntp | grep -E '8080|80'` només ha de
   mostrar el Caddy públic, `caddy-local` a `LAN_IP:8080` i els serveis
   esperats) i que `http://` redirigeix a `https://`. El `settings.json` de
   FileBrowser ha de tenir `"baseURL": "/files"` (el bootstrap el copia).

2. Comprova Fail2ban amb el log del Caddy públic:

   ```bash
   sudo fail2ban-regex /var/log/caddy/access.log /etc/fail2ban/filter.d/caddy-auth.conf
   sudo fail2ban-client status caddy-auth
   ```

## Fase 7 — Automatització: DDNS, backups i timers

1. **DDNS DuckDNS**: crea `/etc/homelab/ddns.env` (plantilla a
   `scripts/ddns.env.example`), permisos `600`, i activa el timer. El token mai
   no va al repo ni a `.env`:

   ```bash
   sudo install -d -m 700 /etc/homelab
   sudo cp /opt/homelab/scripts/ddns.env.example /etc/homelab/ddns.env
   sudo chmod 600 /etc/homelab/ddns.env && sudo nano /etc/homelab/ddns.env
   # DUCKDNS_DOMAINS=amartorells
   # DUCKDNS_TOKEN=<token real de DuckDNS>
   sudo cp /opt/homelab/systemd/homelab-ddns.* /etc/systemd/system/
   sudo systemctl daemon-reload && sudo systemctl enable --now homelab-ddns.timer
   sudo systemctl start homelab-ddns.service && journalctl -u homelab-ddns -n 20 --no-pager
   ```

2. **Backups restic a microSD**:

   ```bash
   sudo apt install -y restic
   sudo openssl rand -base64 48 | sudo tee /etc/homelab/restic-password >/dev/null
   sudo chmod 600 /etc/homelab/restic-password
   # Guarda una còpia d'aquesta contrasenya FORA de la Raspberry!
   sudo cp /opt/homelab/scripts/backup.env.example /etc/homelab/backup.env
   sudo chmod 600 /etc/homelab/backup.env && sudo nano /etc/homelab/backup.env
   # Revisa MYSQL_CONTAINERS, POSTGRES_CONTAINERS (homelab-captionit-db),
   # STOP_UPTIME_KUMA_FOR_BACKUP=1, CRITICAL_NAS_PATHS (buit fins que hi hagi
   # carpetes al NAS) i els llindars SPACE_PRUNE_* (rotació per espai)
   sudo bash /opt/homelab/scripts/init-backup-target.sh
   sudo cp /opt/homelab/systemd/homelab-backup.* /etc/systemd/system/
   sudo cp /opt/homelab/systemd/homelab-firewall.service /etc/systemd/system/ 2>/dev/null || true
   sudo systemctl daemon-reload && sudo systemctl enable --now homelab-backup.timer
   sudo systemctl start homelab-backup.service
   journalctl -u homelab-backup -n 50 --no-pager
   ```

   El backup fa `mysqldump` de DRAWINGS, `pg_dumpall --clean --if-exists` de
   CaptionIt, atura breument FileBrowser i Uptime Kuma per copiar les seves BD
   (bbolt/SQLite) de forma consistent i exclou les dades crues de
   `${STATE_DIR}/drawings/mysql` i `${STATE_DIR}/captionit/postgres`. Abans de
   cada còpia comprova l'espai de `/mnt/backup-sd` i, si supera els llindars
   (`SPACE_PRUNE_USED_PCT` o `SPACE_PRUNE_MIN_FREE_MB`), aplica la rotació
   progressiva normal → estricta → mínima amb `restic forget + prune`, sempre
   conservant com a mínim l'últim snapshot verificat; `SPACE_PRUNE_DRY_RUN=1`
   permet provar-ho sense esborrar res. Detall i recuperació a
   [`docs/backup-restore.md`](backup-restore.md).

3. **Comprovació final global**:

   ```bash
   sudo bash /opt/homelab/scripts/healthcheck.sh
   ```

   Segueix la checklist de [`docs/checklist.md`](checklist.md).

## Notes d'operació

- **Actualitzacions**: `sudo apt update && sudo apt upgrade` periòdicament;
  imatges: `cd /opt/homelab && docker compose pull && docker compose up -d`
  (després valida i reinicia). Abans d'actualitzar, força un backup manual:
  `sudo systemctl start homelab-backup.service`.
- **Canvis de configuració**: edita fitxers, valida (`docker compose config --quiet`,
  `caddy validate`), aplica (`docker compose up -d` o `caddy reload`).
- **Logs**: `docker compose logs -f <servei>`, `/var/log/caddy/access.log` i
  `/var/log/caddy/local-access.log`, `journalctl -u homelab-backup -u homelab-ddns`.
- **Reinici**: tots els serveis tenen `restart: unless-stopped`; els contenidors
  tornen a arrencar amb Docker. Comprova després del reinici amb
  `healthcheck.sh`.
