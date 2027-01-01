# Backups automatitzats a la microSD i recuperació

## Objectiu i abast

- **Destí**: microSD de 128 GB (uns 119 GiB visibles) muntada a `/mnt/backup-sd` (ext4, `noatime`,
  `nofail`), amb un repositori **restic** xifrat a
  `/mnt/backup-sd/restic/homelab`.
- **Què es copia** (configurable a `/etc/homelab/backup.env`):
  - `/opt/homelab` (Compose, Caddyfile, sites, scripts, `.env` inclòs — el repo
    restic és xifrat).
  - `/etc/homelab` (inclou `/etc/homelab/pc.env`, fora de Git),
    `/etc/ssh/sshd_config.d`, `/etc/ufw`, `/etc/fail2ban`,
    `/etc/systemd/system/homelab-*`, `/etc/fstab`.
  - `/srv/homelab` (estat persistent: Caddy data/certs, caddy-local
    data/config, FileBrowser db/config, AdGuard Home `conf`/`work`, Uptime Kuma SQLite,
    Homepage YAML, configuració d'usuaris privilegiats i logs de Showdown, i
    configuració de Jellyfin). Els directoris de dades crues de MySQL
    (`drawings/mysql`) i PostgreSQL (`captionit/postgres` i
    `showdown/postgres`) s'exclouen perquè la còpia consistent és el dump SQL.
  - Dumps de bases de dades a `/var/backups/homelab/dumps` (MySQL de DRAWINGS
    i PostgreSQL de CaptionIt i, si s'ha activat el perfil corresponent,
    Showdown; configurats a `MYSQL_CONTAINERS` i
    `POSTGRES_CONTAINERS` de `backup.env`): `mysqldump --single-transaction
    --routines --triggers --events --complete-insert --extended-insert
    --databases "$MYSQL_DATABASE"` (només `drawingsdb`, no tot el sistema
    `mysql`) i `pg_dumpall --clean --if-exists` segons contenidors actius.
  - Rutes crítiques del NAS que triïs (`CRITICAL_NAS_PATHS`, separades per
    espais). La resta de `/srv/nas` no es copia automàticament. Afegeix només
    carpetes crítiques existents i sense espais als noms.
  - **Còpia offsite 3-2-1:** el repositori restic es pot sincronitzar cap a un
    host de confiança mitjançant SMB; vegeu la secció corresponent.
- **Què NO es copia**: `/var/lib/docker` sencer (imatges es reconstrueixen),
  `/proc`, `/sys`, `/dev`, `/tmp`, `/mnt/backup-sd`, cau de restic, i els
  volums grans no crítics del NAS. També s'exclou
  `${STATE_DIR}/jellyfin/cache` (inclou la cau i les transcodificacions
  temporals); la biblioteca de música del NAS no s'inclou automàticament i
  només es copia si es configura expressament a `CRITICAL_NAS_PATHS`.
- **Retenció normal**: diària 7, setmanal 4, mensual 3; `--prune` setmanal.
- **Rotació automàtica per espai** (configurable a `/etc/homelab/backup.env`):
  abans de cada backup es consulta l'espai de `/mnt/backup-sd`. Si l'ús arriba
  a `SPACE_PRUNE_USED_PCT` (85 % per defecte) **o** queden menys de
  `SPACE_PRUNE_MIN_FREE_MB` MiB lliures (10240 per defecte), s'executa
  `restic forget + prune` de forma progressiva:
  1. **Nivell 1 — retenció normal** (`RETENTION_DAILY`/`WEEKLY`/`MONTHLY`).
  2. **Nivell 2 — retenció estricta** (`SPACE_PRUNE_STRICT_DAILY=3`,
     `SPACE_PRUNE_STRICT_WEEKLY=2`, `SPACE_PRUNE_STRICT_MONTHLY=1`) si continua
     baix.
  3. **Nivell 3 — retenció mínima** (`--keep-last SPACE_PRUNE_MIN_KEEP`, per
     defecte `1`) si encara continua baix.
  - **Seguretat:** totes les ordres de retenció inclouen `--keep-last 1` (o el
    mínim configurat, sempre `>= 1`), s'executen amb el lock propi de restic i
    amb el `flock` del script; abans de rotar es comprova que l'últim snapshot
    és llegible i després es verifica que en queda almenys un de vàlid. Si la
    comprovació falla, el backup s'atura amb error. El `restic check` mensual
    continua verificant la integritat completa del repo.
  - Si les retencions apliquen `--tag homelab --group-by host`, perquè les
    polítiques es calculin sobre tots els backups del homelab encara que canviï
    `CRITICAL_NAS_PATHS`.
  - **Dry-run:** `SPACE_PRUNE_DRY_RUN=1` registra què faria la rotació (nivell 1)
    i la retenció setmanal sense esborrar res ni executar `prune`.
  - Els avisos d'espai baix, cada nivell aplicat i l'espai recuperat queden al
    log (`journalctl -u homelab-backup` / syslog amb `logger`).
- **Xifrat**: restic AES-256; la contrasenya és a `/etc/homelab/restic-password`
  (`chmod 600`) i **has de guardar una còpia fora de la Pi** (gestor de
  contrasenyes o paper en lloc segur). Aquesta contrasenya s'exclou del backup
  (no es copia dins del mateix repo). Sense ella les còpies no es poden
  recuperar.
- **Freqüència**: diària a les 03:30 (`homelab-backup.timer`), més una execució
  manual abans d'actualitzacions grans. El servei systemd aplica `Nice` i
  `IOSchedulingClass=best-effort` per no afectar els serveis.

## Posada en marxa

```bash
sudo apt install -y restic
sudo openssl rand -base64 48 | sudo tee /etc/homelab/restic-password >/dev/null
sudo chmod 600 /etc/homelab/restic-password
sudo cp /opt/homelab/scripts/backup.env.example /etc/homelab/backup.env
sudo chmod 600 /etc/homelab/backup.env
sudo nano /etc/homelab/backup.env         # ajusta rutes, contenidors i NAS crític
sudo bash /opt/homelab/scripts/init-backup-target.sh
sudo cp /opt/homelab/systemd/homelab-backup.* /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now homelab-backup.timer
sudo systemctl start homelab-backup.service
journalctl -u homelab-backup -n 80 --no-pager
```

`init-backup-target.sh` comprova el muntatge de `/mnt/backup-sd`, crea el
directori del repo, l'inicialitza amb `restic init` si cal i comprova accés
d'escriptura.

## Script `backup.sh` (resum del flux)

1. Comprova que `/mnt/backup-sd` és un punt de muntatge real (no un directori
   buit a NVMe), el repo restic està inicialitzat i hi ha `flock` per evitar
   execucions simultànies (a més del lock de restic).
2. Comprova l'espai de `/mnt/backup-sd` i, si supera els llindars, executa la
   **rotació progressiva per espai** (nivell 1 normal → nivell 2 estricte →
   nivell 3 mínim) abans de la còpia nova, amb verificació que queda almenys
   un snapshot llegible. Si `SPACE_PRUNE_DRY_RUN=1`, només ho registra.
3. Crea els dumps SQL a `/var/backups/homelab/dumps/<timestamp>`.
   - MySQL: executa `mysqldump` dins del contenidor MySQL si està corrent.
   - PostgreSQL: `pg_dumpall --clean --if-exists` per cada contenidor llistat a
     `POSTGRES_CONTAINERS` (per defecte `homelab-captionit-db` i
     `homelab-showdown-db`; els contenidors inactius s'ometen).
   - Els dumps tenen permisos `600`.
4. Atura breument FileBrowser (si està corrent i `STOP_FILEBROWSER_FOR_BACKUP=1`)
   per copiar `filebrowser.db` de forma consistent, i Uptime Kuma (si està
   corrent i `STOP_UPTIME_KUMA_FOR_BACKUP=1`) per copiar SQLite de forma
   consistent; els torna a engegar tan aviat com acaba la còpia.
5. Executa `restic backup` amb les rutes i exclusions definides (exclou les
   dades crues de MySQL/PostgreSQL, la contrasenya de restic i el directori de
   dumps dins de `/srv/homelab`; els dumps sí que s'inclouen des de
   `/var/backups/homelab/dumps`). Si després del backup l'espai continua baix,
   ho registra com a avís per a la propera execució.
6. Un cop per setmana (controlat per estat a `/var/lib/homelab`) executa
   `restic forget --tag homelab --group-by host --keep-daily 7 --keep-weekly 4
   --keep-monthly 3 --keep-last 1 --prune`, excepte si la rotació per espai ja
   ha executat `prune` en aquesta mateixa execució. En dry-run només ho mostra.
7. Un cop al mes executa `restic check` (llegeix i verifica la integritat).
8. Escriu un resum a syslog/journal (`logger`).
9. Publica l'estat de la còpia a `/var/lib/homelab/backup-status.json`:
   `running` en començar, `success` en acabar i `failed` si l'script surt
   abans d'acabar (l'`EXIT` també executa la neteja). Si el lock ja està
   ocupat, surt sense modificar el marcador.

Logs: `journalctl -u homelab-backup`. Estat: `systemctl list-timers homelab-*`.

## Còpia offsite amb SMB (3-2-1)

- **Destí:** una carpeta en un host Windows o compatible amb SMB, compartida
  amb el nom definit a `OFFSITE_SHARE`. El repositori restic es copia al
  subdirectori `OFFSITE_SUBDIR`.
- **Usuari i seguretat:** usuari local limitat `homelab-backup` amb accés
  només al recurs compartit i ACL NTFS restringida (SYSTEM, Administradors i
  `homelab-backup`). El tallafocs de Windows obre només TCP 445 i ICMPv4 echo
  al perfil `Private` i `LocalSubnet`.
- **Credencials a la Pi:** `/etc/homelab/smb-backup.credentials` (`root:root`
  600) amb `username`, `password` i `domain`; no es versiona ni s'imprimeix.
  El fitxer local del PC és `.local-secrets/smb-backup.credentials` (ignorat
  per Git).
- **Configuració** a `/etc/homelab/backup.env` (plantilla
  `scripts/backup.env.example`): `OFFSITE_ENABLED=1`, `OFFSITE_HOST`,
  `OFFSITE_SHARE`, `OFFSITE_MOUNT=/mnt/homelab-pc-backup`,
  `OFFSITE_SMB_CREDENTIALS`, `OFFSITE_SUBDIR=restic/homelab`.
- **Horari:** `homelab-offsite.timer` s'executa segons la configuració
  instal·lada. `scripts/sync-offsite.sh` comprova ping i TCP 445; si
  el destí està apagat o inaccessible surt amb èxit sense fer fallar el backup
  local. Si respon, munta SMB 3 amb xifrat (`seal`), sincronitza amb `rsync`
  (excloent `locks/`), verifica que els snapshots coincideixin i executa
  `restic check --no-lock` sobre la còpia abans de desmuntar.
- **Configurar Windows:** executar `scripts/setup-windows-backup-share.ps1` en
  una PowerShell d'administrador; crea l'usuari, el recurs, les regles de
  tallafocs i les credencials, i intenta instal·lar-les a la Pi per SSH. La
  carpeta de destinació es pot personalitzar amb els paràmetres de l'script.
- **Recuperar des de la còpia offsite:** muntar el recurs SMB a la Pi amb
  `mount.cifs` i apuntar `RESTIC_REPOSITORY` a
  `/mnt/homelab-pc-backup/restic/homelab`; cal la mateixa contrasenya de restic
  (guardada fora de la Pi, al gestor de contrasenyes).
- **Prova manual:** `sudo /opt/homelab/scripts/sync-offsite.sh` i revisar
  `journalctl -t homelab-offsite -n 40 --no-pager`.
- **Estat:** `/var/lib/homelab/offsite-status.json` val `disabled` si la còpia
  està desactivada, `unreachable` si el PC no respon (surt amb èxit),
  `skipped` si el backup local té el lock, `running` durant la sincronització,
  `success` en verificar-la i `failed` en qualsevol altre error.

### Estat de les còpies

Els scripts `backup.sh` i `sync-offsite.sh` escriuen els marcadors amb
`scripts/homelab-backup-marker.sh` de forma atòmica (fitxer temporal i
`mv`) a `/var/lib/homelab/`:

- `backup-status.json`: `running`, `success` o `failed`.
- `offsite-status.json`: `disabled`, `unreachable`, `skipped`, `running`,
  `success` o `failed`.

Cada fitxer conté `{"state":"...","updated":<epoch>}` i es conserva després
d'un reinici perquè un error no desaparegui fins al pròxim èxit. El servei
`homelab-oled-services` els llegeix per a la pàgina `mascot` de l'OLED; un
estat `running` anterior a l'arrencada actual es tracta com a `failed`.
Consulta [pironman5.md](pironman5.md) per al comportament de la pàgina.

## Bones pràctiques i límits de la SD

- La microSD és un destí local: si l'host o la SD fallen alhora, cal una còpia
  offsite. Configura el host de destinació a `OFFSITE_HOST`; si no és accessible,
  la còpia s'omet segons el comportament descrit anteriorment.
- No facis servir la SD com a swap ni per a logs; només per al repo restic.
- Vigila l'ocupació: `restic stats --mode raw-data`, `df -h /mnt/backup-sd`.
  La rotació per espai allibera snapshots antics segons els llindars, però si
  l'espai continua just, baixa la retenció, exclou carpetes grans del NAS o
  fes servir una SD més gran. Per provar els llindars sense esborrar res, posa
  `SPACE_PRUNE_DRY_RUN=1` a `/etc/homelab/backup.env` i executa
  `sudo systemctl start homelab-backup.service` i revisa el journal.
- Substitueix la SD cada pocs anys o si `dmesg` mostra errors d'I/O.
- Fes un **test de restauració** periòdic (trimestral) en un directori temporal.

## Recuperació

### Cas A — Recuperar fitxers/configs concrets

```bash
export RESTIC_REPOSITORY=/mnt/backup-sd/restic/homelab
export RESTIC_PASSWORD_FILE=/etc/homelab/restic-password
sudo restic snapshots
sudo restic restore latest --target /tmp/restore --include /opt/homelab
# Inspecciona /tmp/restore i copia només el que calgui
```

Per restaurar una sola ruta original sobre el sistema (amb precaució):

```bash
sudo restic restore latest --target / --include /opt/homelab/.env --include /opt/homelab/proxy
```

### Cas B — Recuperació completa en NVMe nou / Pi nova

1. Instal·la Raspberry Pi OS Lite 64-bit al NVMe nou amb un usuari
   administrador i la clau SSH corresponent. Instal·la paquets base:
   `sudo apt update && sudo apt install -y restic ufw fail2ban git curl lvm2`
   i Docker Engine + Compose plugin amb `curl -fsSL https://get.docker.com | sudo sh`.
2. Insereix la microSD de backups i munta-la a `/mnt/backup-sd`:

   ```bash
   sudo mkdir -p /mnt/backup-sd
   UUID=$(sudo blkid -s UUID -o value /dev/mmcblk0p1)
   echo "UUID=$UUID /mnt/backup-sd ext4 defaults,noatime,nofail 0 2" | sudo tee -a /etc/fstab
   sudo systemctl daemon-reload && sudo mount -a
   ```

   (Si el layout LVM també s'ha de reconstruir, repeteix la fase 1 de
   `docs/install.md` abans de restaurar.)

3. Restaura la contrasenya de restic (o copia-la de la teva còpia externa):

   ```bash
   sudo install -d -m 700 /etc/homelab
   sudo nano /etc/homelab/restic-password && sudo chmod 600 /etc/homelab/restic-password
   ```

4. Copia aquesta carpeta `homelab` (la del repo o una còpia externa) a
   `/opt/homelab` per tenir-ne els scripts, i restaura les rutes del sistema i
   de l'aplicació amb `scripts/restore.sh` (fa una confirmació interactiva; si
   vols revisar-ho abans, executa restic a mà):

   ```bash
   sudo mkdir -p /opt/homelab && sudo cp -a /ruta/al/homelab/. /opt/homelab/
   sudo bash /opt/homelab/scripts/restore.sh /mnt/backup-sd/restic/homelab
   ```

   El script restaura `/opt/homelab`, `/etc/homelab`, `/etc/ssh/sshd_config.d`,
   `/etc/ufw`, `/etc/fail2ban`, els fitxers `homelab-*` de
   `/etc/systemd/system`, `/srv/homelab`, `/srv/nas` (només les rutes crítiques
   que hi hagi al snapshot) i els dumps a `/var/backups/homelab/dumps`. Recrea
   directoris de NAS, ajusta propietats a `PUID:PGID` i restaura `.env` com a
   `root:docker` 640. **No** sobreescriu `/etc/fstab` automàticament (en un
   NVMe/LVM reconstruït els UUID canviarien i el sistema no arrencaria); si el
   vols consultar, extreu-lo a mà amb `restic restore ... --include /etc/fstab --target /tmp/restore`.

5. Aixeca la base de dades i importa els dumps SQL abans d'arrencar les
   aplicacions:

   ```bash
   cd /opt/homelab
   sudo bash scripts/bootstrap-host.sh
   docker compose up -d drawings-mysql captionit-db
   # espera que estiguin healthy
   docker compose ps drawings-mysql captionit-db
   # MySQL DRAWINGS (--databases drawingsdb)
   cat /var/backups/homelab/dumps/<timestamp>/mysql-homelab-drawings-mysql.sql | \
     docker compose exec -T drawings-mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
   # PostgreSQL CaptionIt: atura l'API/web mentre importes (el dump és
   # --clean --if-exists: rols, esquema i dades; els avisos benignes de
   # DROP/CREATE del rol 'postgres' són normals)
   docker compose stop captionit-api captionit-web || true
   cat /var/backups/homelab/dumps/<timestamp>/postgres-homelab-captionit-db.sql | \
     docker compose exec -T captionit-db psql -U postgres -d postgres
   docker compose up -d
   ```

   Si s'havia activat PostgreSQL per als equips de Showdown, inicia'n el perfil
   abans d'importar el dump corresponent:

   ```bash
   docker compose --profile showdown --profile showdown-postgres up -d showdown-db
   cat /var/backups/homelab/dumps/<timestamp>/postgres-homelab-showdown-db.sql | \
     docker compose --profile showdown --profile showdown-postgres exec -T showdown-db psql -U showdown -d postgres
   docker compose --profile showdown --profile showdown-postgres up -d showdown
   ```

   La base de dades només es necessita per als equips compartits del servidor;
   si no s'activa `showdown-postgres`, no s'ha de restaurar aquest dump.

   (Si el volum de MySQL o PostgreSQL és nou, això restaura esquema i dades.
   Els scripts `initdb` de CaptionIt només s'executen amb el volum buit; no es
   tornen a executar en restaurar el dump.)

6. Verifica FileBrowser, AdGuard, Uptime Kuma, Homepage, Caddy públic i
   `caddy-local` (certs restaurats) i DDNS; activa els timers i el servei de firewall:

   ```bash
   sudo cp /opt/homelab/systemd/homelab-*.service /opt/homelab/systemd/homelab-*.timer /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now homelab-backup.timer homelab-ddns.timer homelab-firewall.service
   sudo bash /opt/homelab/scripts/healthcheck.sh
   ```

   Comprova els permisos restaurats: `uptime-kuma` i `homepage` són de
   `PUID:PGID` (700), els logs de Showdown són de `PUID:PGID` (750), el
   directori PostgreSQL és root (700), `adguard` i `captionit` són de root
   (700), `.env` és `root:docker` 640 i `pc.env` és `root:root` 600. Si
   AdGuard no resol, revisa `${STATE_DIR}/adguard/conf/AdGuardHome.yaml` i els
   upstreams.

7. Comprova DNS/ports al router (80/443) i que els certificats es renoven
   (Caddy els té a `/srv/homelab/caddy/data`).

### Cas C — Recuperar només una base de dades

```bash
ls -1 /var/backups/homelab/dumps/ | tail
# MySQL DRAWINGS
cat /var/backups/homelab/dumps/<timestamp>/mysql-homelab-drawings-mysql.sql | \
  docker compose exec -T drawings-mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
# PostgreSQL CaptionIt (atura abans l'API)
docker compose stop captionit-api captionit-web || true
cat /var/backups/homelab/dumps/<timestamp>/postgres-homelab-captionit-db.sql | \
  docker compose exec -T captionit-db psql -U postgres -d postgres
docker compose up -d captionit-api captionit-web
# Uptime Kuma / FileBrowser: atura el contenidor, copia el fitxer de
# ${STATE_DIR}/... restaurat i torna'l a engegar (mai copiar en calent).
```

## Test de restauració recomanat

Un cop al trimestre, en una màquina de proves o directori temporal:

```bash
sudo restic restore latest --target /tmp/restore-test --include /opt/homelab --include /srv/homelab
diff -rq /opt/homelab /tmp/restore-test/opt/homelab | head
sudo rm -rf /tmp/restore-test
```

Documenta data, snapshot restaurat i resultat.
