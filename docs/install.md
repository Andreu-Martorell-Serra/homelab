# Pla d'instal·lació per fases

Ordre recomanat. Cada fase acaba amb una comprovació abans de passar a la
següent. Tots els comandaments s'executen a la Raspberry Pi (via SSH local o
consola), amb un usuari amb `sudo` (exemple: `deploy`).

Variables d'exemple usades als comandaments:

```bash
HOMELAB=/opt/homelab
APPS=/opt/apps
PI_IP=192.0.2.10
LAN_IFACE=end0
LAN_CIDR=192.0.2.10/24
```

## Fase 0 — Preparació prèvia (router, DNS, SSH)

1. **Reserva DHCP** al router: `192.0.2.10` → MAC de la interfície Ethernet de
   la Pi 5 (o configura IP estàtica a l'host).
2. **Port forwarding** al router: només `80/tcp`, `443/tcp`, `443/udp` cap a
   `192.0.2.10`. No reenviïs SSH, SMB, NFS, MySQL ni res més.
3. **DNS**:
   - Domini propi: `A` dels subdominis (`barcodes`, `drawings`, `files`,
     `serrasport`, `portfolio`, `flappy`, `captionit`, `homepage`, `uptime`,
     `adguard`) → IP pública actual, o `CNAME` cap al teu nom DDNS.
   - deSEC/DuckDNS: crea el hostname i anota el token; l'actualitzarà
     `scripts/ddns-update.sh`.
   - Clients: que apuntin el seu domini a la IP pública/DDNS (vegeu
     `docs/new-client-domain.md`).
   - **Mai** no reenviïs el port 53 al router: AdGuard només escolta a la LAN.
4. **Claus SSH**: al teu PC, `ssh-keygen -t ed25519 -C "homelab"` i copia la
   clau pública a la Pi (`~/.ssh/authorized_keys` de l'usuari `deploy`).
5. Comprova que l'IP pública que veu Internet coincideix amb la del router:
   `curl -4 https://ifconfig.me/ip` des de dins la LAN i compara-la amb la WAN
   del router. Si són diferents i la WAN és `100.64.0.0/10` o privada, tens
   CGNAT (vegeu `docs/architecture.md#cgnat`).

## Fase 1 — NVMe, SO i microSD de backups

1. Grava **Raspberry Pi OS Lite 64-bit** al NVMe (amb lector USB o xarxa) amb
   Raspberry Pi Imager: hostname `homelab`, usuari `deploy`, clau SSH pública,
   sense serveis extra. Habilita l'arrencada des de NVMe (EEPROM/boot order) si
   cal amb `sudo raspi-config` o `rpi-eeprom-config`.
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

4. **MicroSD 64 GB com a destí de backups** (partició ext4, sense partició de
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

5. **Optimitzacions bàsiques**:

   ```bash
   sudo sed -i 's/^#*vm.swappiness=.*/vm.swappiness=10/' /etc/sysctl.conf
   echo 'vm.swappiness=10' | sudo tee /etc/sysctl.d/99-homelab.conf
   sudo sysctl --system
   # Evita que el journal faci créixer sense límit
   sudo mkdir -p /etc/systemd/journald.conf.d
   printf '[Journal]\nSystemMaxUse=500M\n' | sudo tee /etc/systemd/journald.conf.d/size.conf
   sudo systemctl restart systemd-journald
   ```

## Fase 2 — Seguretat de l'host (SSH, UFW, Fail2ban)

1. Copia el repo a `/opt/homelab` i els projectes a `/opt/apps` (git clone o
   rsync; no copiïs `.env` de Windows).

   ```bash
   sudo mkdir -p /opt/homelab /opt/apps
   sudo cp -a /ruta/al/homelab/. /opt/homelab/
   sudo chown -R deploy:deploy /opt/homelab /opt/apps
   git clone https://github.com/Andreu-Martorell-Serra/Barcodes.git /opt/apps/Barcodes
   git clone https://github.com/Andreu-Martorell-Serra/DRAWINGS.git /opt/apps/DRAWINGS
   git clone https://github.com/Andreu-Martorell-Serra/SerraSport.git /opt/apps/SerraSport
   git clone https://github.com/Andreu-Martorell-Serra/Portfolio.git /opt/apps/Portfolio
   git clone https://github.com/Andreu-Martorell-Serra/FlappyBird.git /opt/apps/FlappyBird
   git clone https://github.com/Andreu-Martorell-Serra/CaptionIt.git /opt/apps/CaptionIt
   ```

2. **SSH només claus**:

   ```bash
   sudo install -d -m 755 /etc/ssh/sshd_config.d
   sudo install -m 644 /opt/homelab/security/ssh/99-homelab-hardening.conf /etc/ssh/sshd_config.d/99-homelab-hardening.conf
   # Edita AllowUsers si el teu usuari no és deploy
   sudo sshd -t && sudo systemctl reload ssh
   ```

   Comprova-ho **sense tancar la sessió actual** obrint una altra terminal:
   `ssh deploy@192.0.2.10 true`. Si falla, corregeix abans de tancar.

3. **UFW** (revisa primer l'script; usa `LAN_IFACE` i `LAN_CIDR` de `.env`):

   ```bash
   sudo cp /opt/homelab/.env.example /opt/homelab/.env
   sudo chown root:docker /opt/homelab/.env
   sudo chmod 640 /opt/homelab/.env
   sudo nano /opt/homelab/.env          # posa els TEUS valors (LAN_IFACE, LAN_CIDR, LAN_IP...)
   sudo bash /opt/homelab/scripts/apply-ufw.sh
   sudo ufw status verbose
   ```

   Resultat esperat: entrada per defecte `deny`, sortida `allow`; 22/tcp només
   des de LAN (o `limit` si necessites SSH extern), 80/tcp i 443/tcp/443udp
   oberts, 445/tcp, 2049/tcp i 53/tcp+53/udp només des de LAN.

   `apply-ufw.sh` també aplica la cadena `DOCKER-USER` (`scripts/apply-docker-user.sh`)
   que limita el 53 publicat per AdGuard a `LAN_CIDR` per `LAN_IFACE`. Perquè
   es reapliqui a cada arrencada (Docker la buida en reiniciar-se):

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
   # Crea el log buit de Caddy perquè la jail caddy-auth tingui logpath des del primer moment
   sudo install -d -m 755 /var/log/caddy
   sudo touch /var/log/caddy/access.log && sudo chmod 644 /var/log/caddy/access.log
   sudo fail2ban-client -t && sudo systemctl enable --now fail2ban
   sudo fail2ban-client status sshd
   ```

5. Desactiva serveis innecessàries (opcional): `sudo systemctl disable --now bluetooth hciuart avahi-daemon`
   si no els uses (Avahi pot ajudar a descobrir el NAS; decideix-ho).

## Fase 3 — Docker, directoris i `.env`

1. Instal·la Docker Engine + Compose plugin (script oficial de Docker, gratuït):

   ```bash
   curl -fsSL https://get.docker.com | sudo sh
   sudo usermod -aG docker deploy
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
   `TZ`, `LAN_CIDR`, `LAN_IFACE`, `LAN_IP`, `ACME_EMAIL`, `DOMAIN`, `*_DOMAIN`,
   `CADDY_LOG_DIR=/var/log/caddy`, contrasenyes úniques de MySQL, PostgreSQL de
   CaptionIt, JWT de CaptionIt i FileBrowser. Genera contrasenyes amb
   `openssl rand -base64 32 | tr -d '/+='`; per a `CAPTIONIT_DB_PASSWORD` fes
   servir `openssl rand -hex 32` (URL-safe) i per als hashes `basic_auth` de
   Caddy (`CAPTIONIT/HOMEPAGE/UPTIME_KUMA_BASIC_AUTH_HASH`) genera'ls amb
   `docker run --rm caddy:2.10.2 caddy hash-password` i posa'ls **entre
   cometes simples** (`'$2a$14$...'`) perquè Compose no interpoli els `$`.
   `COMPOSE_PROFILES` per defecte és `apps,nfs`; afegeix-hi `sites` i
   `monitoring` quan vulguis Portfolio/FlappyBird, AdGuard, Uptime Kuma i
   Homepage.

3. **Bootstrap de directoris i permisos**:

   ```bash
   sudo bash /opt/homelab/scripts/bootstrap-host.sh
   ```

   Crea `/srv/homelab/*`, `/srv/nas/{general,clients}`, logs de Caddy/Samba,
   copia `settings.json` de FileBrowser si no existeix, ajusta propietaris a
   `PUID:PGID` i dona permisos d'execució als scripts (necessari per a systemd).

4. Comprova la configuració Compose sense aixecar res:

   ```bash
   cd /opt/homelab && docker compose config --quiet && echo OK
   ```

## Fase 4 — Proxy invers Caddy + TLS

1. Aixeca només Caddy (els perfils `apps,nfs` vindran després):

   ```bash
   cd /opt/homelab
   docker compose up -d caddy
   docker compose logs -f caddy
   ```

   Hauries de veure l'obtenció de certificats per als dominis actius. Cal que
   els registres DNS ja apuntin a la IP pública i que els ports 80/443 arribin a
   la Pi.

2. Comprovacions:

   ```bash
   curl -I http://barcodes.example.com          # 308 -> https
   curl -Iv https://barcodes.example.com         # certificat Let's Encrypt vàlid
   docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
   ```

   Si els backends encara no estan aixecats donarà 502, però el certificat i el
   handshake TLS han de funcionar. Revisa logs:

   ```bash
   tail -n 50 /var/log/caddy/access.log
   docker compose logs caddy | tail -n 50
   ```

3. **Reload després de canvis**:

   ```bash
   docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile && \
   docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
   ```

## Fase 5 — Projectes web: Barcodes, DRAWINGS, SerraSport, Portfolio, FlappyBird, CaptionIt i plantilles

Activa els perfils al `.env`: `COMPOSE_PROFILES=apps,nfs` per defecte; afegeix-hi
`sites` (Portfolio i FlappyBird) i `monitoring` (AdGuard, Uptime Kuma i Homepage)
quan els vulguis. Les plantilles Apache/Tomcat queden al perfil `templates` i no
s'aixequen soles.

1. **Barcodes** (Java 25, contenidor propi):

   ```bash
   cd /opt/homelab && docker compose up -d --build barcodes
   curl -fsS https://barcodes.example.com/health
   ```

2. **DRAWINGS** (Spring Boot + MySQL 8.4):

   ```bash
   docker compose up -d --build drawings-mysql drawings-app
   docker compose ps
   curl -I https://drawings.example.com
   ```

   La BD només és a `drawings_backend`; no té ports publicats. Els secrets surten
   de `.env` (`DRAWINGS_DB_PASSWORD`, `DRAWINGS_ROOT_PASSWORD`). No despleguis
   `phpmyadmin` en producció; si el necessites, fes-ho amb perfil temporal i
   publicat només a `127.0.0.1`.

3. **SerraSport** (web estàtica Vite servida per Apache):

   ```bash
   cd /opt/apps/SerraSport && npm ci && npm run build
   cd /opt/homelab && docker compose up -d serrasport
   curl -I https://serrasport.example.com
   ```

   El contenidor munta `${APPS_DIR}/SerraSport/dist` en només lectura. Cada
   vegada que canviïs el projecte, `npm run build` i `docker compose restart serrasport`.

4. **Portfolio** (opcional, estàtic): per defecte està amb perfil `sites`. Si el
   vols, afegeix `sites` a `COMPOSE_PROFILES` o aixeca'l amb
   `docker compose --profile sites up -d portfolio` i renombra
   `proxy/sites/35-portfolio.caddy.disabled` a `.caddy`.

5. **FlappyBird** (export web estàtic de Godot, perfil `sites`):

   ```bash
   sudo bash /opt/homelab/scripts/extract-flappybird.sh   # llegeix ${APPS_DIR}/FlappyBird/Games/FlappyBird-Web.zip
   ls -lh /opt/apps/FlappyBird/web                        # index.html, Flappy Bird.wasm, Flappy Bird.pck...
   cd /opt/homelab && docker compose --profile sites up -d flappybird
   ```

   El script extreu el ZIP a `${APPS_DIR}/FlappyBird/web`, renombra
   `Flappy Bird.html` → `index.html` i deixa la resta de noms amb espais tal
   qual. Apache serveix `.wasm` com `application/wasm` i `.pck` com
   `application/octet-stream` (`images/apache/flappybird.conf`). Caddy:
   `45-flappybird.caddy` → `flappybird:80`. Cal WebGL2 al navegador.

6. **CaptionIt** (PostgreSQL + PostgREST + SSE + web, perfil `apps`):

   ```bash
   cd /opt/homelab
   docker compose --profile apps up -d --build captionit-db captionit-postgrest captionit-sse captionit-web
   docker compose ps
   curl -I https://captionit.example.com           # 401 (basic_auth) -> amb credencials, 200
   ```

   - El build del frontend el fa `images/captionit/web.Dockerfile` (Node 22 →
     Apache) amb `VITE_API_URL=/api`, `VITE_SSE_URL=/sse/events` i
     `VITE_BROADCAST_URL=/sse`; no cal compilar res a mà.
   - `captionit-db` només és a `captionit_backend`; els scripts `initdb` de la
     imatge s'executen amb el volum buit (`${STATE_DIR}/captionit/postgres`).
   - Caddy (`50-captionit.caddy`) serveix web, `/api/*` (PostgREST) i `/sse/*`
     (SSE amb `flush_interval -1`) al mateix domini, amb `basic_auth` a tot el
     lloc. **No treguis el `basic_auth`** fins que s'endureixin els rols/RLS i
     els endpoints `/broadcast`, `/answers` i `/votes` del SSE.
   - Prova el stream SSE més de 2 minuts (`curl -N -u ... https://captionit.example.com/sse/events`)
     i comprova `/sse/health` i `/api/templates` (sense capçaleres CORS).

7. **Plantilla Apache + PHP** (per a un client/projecte PHP):

   ```bash
   # Copia la carpeta del projecte a sites/template o munta'n una de pròpia
   docker compose --profile templates up -d apache-php
   ```

   Per publicar-la, copia `proxy/sites/80-apache-template.caddy.example` a
   `proxy/sites/80-apache-template.caddy`, posa el domini, valida i recarrega
   Caddy (com a `docs/new-client-domain.md`).

8. **Plantilla Tomcat** (WAR Java):

   ```bash
   cp /ruta/app.war /opt/homelab/tomcat/webapps/app.war
   docker compose --profile templates up -d tomcat
   # Copia proxy/sites/81-tomcat.caddy.example -> .caddy amb el domini i recarrega
   ```

   Per a un client nou, copia el servei de `compose/templates/` a
   `compose/apps/<client>.yml`, canvia noms, xarxa i upstream; no reutilitzis el
   mateix contenidor entre clients.

## Fase 5b — AdGuard Home, Uptime Kuma i Homepage (perfil `monitoring`)

1. Afegeix `monitoring` a `COMPOSE_PROFILES` (o usa `--profile monitoring`) i
   aixeca els serveis:

   ```bash
   cd /opt/homelab
   docker compose --profile monitoring up -d adguard uptime-kuma homepage docker-socket-proxy
   docker compose ps
   ```

2. **AdGuard Home** (DNS LAN + bloqueig):

   - Obre el panell **només des de la LAN**: `https://adguard.example.com`
     (Caddy permet `private_ranges` i retorna 404 a la resta) o per túnel SSH.
   - Completa l'assistent inicial: usuari/contrasenya forts, upstream DNS
     (p. ex. Quad9/Cloudflare), bootstrap DNS, llistes de bloqueig, retenció
     del query log curta (24–72 h), **DHCP desactivat** (el router continua
     fent DHCP).
   - Comprova que l'host no depèn només d'AdGuard per resoldre (mantén un
     resolver alternatiu) i que `sudo ss -lntup | grep ':53 '` mostra el bind a
     `${LAN_IP}:53` (Docker) sense conflicte amb `systemd-resolved`
     (`127.0.0.53`). Si cal, `DNSStubListener=no` i apunta `/etc/resolv.conf`
     a `/run/systemd/resolve/resolv.conf`.
   - Al router, posa el DNS del DHCP a `LAN_IP` (i revisa IPv6 perquè no
     bypassi AdGuard). Des de fora de la LAN, 53/tcp i 53/udp no han de
     respondre; comprova-ho.
   - Guarda les credencials al gestor de contrasenyes i posa-les també a
     `.env` (`HOMEPAGE_VAR_ADGUARD_USER` / `HOMEPAGE_VAR_ADGUARD_PASSWORD`).

3. **Uptime Kuma**:

   - Obre `https://uptime.example.com` (basic_auth de Caddy; usuari/hash a
     `.env`), crea l'admin i tria **SQLite** (volum `${STATE_DIR}/uptime-kuma`).
   - Crea els monitors: HTTP interns (`barcodes:8080/health`, `drawings-app:8080`,
     `serrasport:80`, `portfolio:80`, `flappybird:80`, `captionit-web:80`,
     `captionit-sse:3001/health`, `captionit-postgrest:3000`, `filebrowser:8080`),
     DNS/TCP 53 a `LAN_IP`, Samba 445, NFS 2049, HTTPS públics de cada domini.
   - Configura almenys un canal de notificació (ntfy/Telegram/Discord/SMTP) i
     crea una status page (slug a `HOMEPAGE_VAR_UPTIME_KUMA_SLUG`).
   - Prova el login i les actualitzacions en temps real (WebSocket) a través de
     Caddy.

4. **Homepage**:

   - Els YAML versionats a `homepage/config/` es copien a
     `${STATE_DIR}/homepage/config` al `bootstrap-host.sh` (només si no
     existeixen). Edita els de `${STATE_DIR}/homepage/config` si vols canvis.
   - Obre `https://home.example.com` (basic_auth de Caddy). Comprova que els
     widgets d'AdGuard, FileBrowser i Uptime Kuma carreguen (credencials
     `HOMEPAGE_VAR_*` a `.env`) i que l'estat dels contenidors surt pel
     `docker-socket-proxy` (només lectura; `/images/json` ha de retornar 403).
   - Revisa que `HOMEPAGE_ALLOWED_HOSTS` inclogui `${HOMEPAGE_DOMAIN}` (ja es
     passa des del compose).

## Fase 6 — NAS: Samba, NFS i FileBrowser

1. **Samba** (host network, només LAN):

   ```bash
   cd /opt/homelab && docker compose up -d --build samba
   docker compose logs -f samba
   sudo bash /opt/homelab/scripts/set-samba-user.sh   # defineix contrasenya de 'nas'
   ```

   Prova des d'un client LAN:

   ```bash
   smbclient -L //192.0.2.10 -U nas
   # Windows: \\192.0.2.10\general o \\homelab\general
   # macOS: smb://192.0.2.10/general
   # Android/iOS: app compatible SMB amb el mateix host i usuari
   ```

   Comprova que des de fora de la LAN el port 445 no respon.

2. **NFS** (perfil `nfs`, inclòs a `COMPOSE_PROFILES=apps,nfs`). És una
   imatge pròpia arm64 basada en `nfs-kernel-server` que requereix el mòdul
   `nfsd` carregat a l'host (el contenidor és privilegiat i usa host network):

   ```bash
   echo nfsd | sudo tee /etc/modules-load.d/homelab-nfs.conf
   sudo modprobe nfsd
   cd /opt/homelab && docker compose up -d --build nfs
   docker compose logs -f nfs
   sudo apt install -y nfs-common   # només al client de prova (Linux)
   sudo mkdir -p /mnt/nas-test && sudo mount -t nfs4 192.0.2.10:/ /mnt/nas-test
   ls /mnt/nas-test
   ```

   Si el contenidor no arrenca bé amb el teu kernel (per exemple, el mòdul
   `nfsd` no es pot carregar o el contenidor privilegiat et dona problemes),
   treu `nfs` de `COMPOSE_PROFILES` i fes servir el fallback natiu de
   `nas/nfs/exports.host` (nfs-kernel-server + `/etc/exports` a l'host). En tots
   dos casos és NFSv4 amb `root_squash`/`all_squash`, i el tallafoc només obre
   2049/tcp a la LAN.

3. **FileBrowser** (només HTTPS darrere Caddy):

   ```bash
   docker compose up -d filebrowser
   docker compose logs -f filebrowser
   sudo bash /opt/homelab/scripts/init-filebrowser.sh   # contrasenya forta, signup off
   ```

   Obre `https://files.example.com`, inicia sessió amb l'usuari admin i la
   contrasenya generada. Comprova que des de la LAN el port 80/8080 del
   contenidor no està publicat (`ss -lntp | grep -E '8080|80'` només ha de
   mostrar Caddy/altres serveis esperats) i que `http://` redirigeix a `https://`.

4. Comprova Fail2ban amb el log de Caddy:

   ```bash
   sudo fail2ban-regex /var/log/caddy/access.log /etc/fail2ban/filter.d/caddy-auth.conf
   sudo fail2ban-client status caddy-auth
   ```

## Fase 7 — Automatització: DDNS, backups i timers

1. **DDNS** (deSEC i/o DuckDNS): crea `/etc/homelab/ddns.env` (plantilla a
   `scripts/ddns.env.example`), permisos `600`, i activa el timer:

   ```bash
   sudo install -d -m 700 /etc/homelab
   sudo cp /opt/homelab/scripts/ddns.env.example /etc/homelab/ddns.env
   sudo chmod 600 /etc/homelab/ddns.env && sudo nano /etc/homelab/ddns.env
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
   # STOP_UPTIME_KUMA_FOR_BACKUP=1 i CRITICAL_NAS_PATHS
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
   `${STATE_DIR}/drawings/mysql` i `${STATE_DIR}/captionit/postgres`. Detall i
   recuperació a [`docs/backup-restore.md`](backup-restore.md).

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
- **Logs**: `docker compose logs -f <servei>`, `/var/log/caddy/access.log`,
  `journalctl -u homelab-backup -u homelab-ddns`.
- **Reinici**: tots els serveis tenen `restart: unless-stopped`; els contenidors
  amb `network_mode: host` (Samba/NFS) arrenquen amb Docker. Comprova després
  del reinici amb `healthcheck.sh`.
