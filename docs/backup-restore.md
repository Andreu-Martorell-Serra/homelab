# Backups automatitzats a la microSD i recuperació

## Objectiu i abast

- **Destí**: microSD de 64 GB muntada a `/mnt/backup-sd` (ext4, `noatime`,
  `nofail`), amb un repositori **restic** xifrat a
  `/mnt/backup-sd/restic/homelab`.
- **Què es copia** (configurable a `/etc/homelab/backup.env`):
  - `/opt/homelab` (Compose, Caddyfile, sites, scripts, `.env` inclòs — el repo
    restic és xifrat).
  - `/etc/homelab`, `/etc/ssh/sshd_config.d`, `/etc/ufw`, `/etc/fail2ban`,
    `/etc/systemd/system/homelab-*`, `/etc/fstab`.
  - `/srv/homelab` (estat persistent: Caddy data/certs, FileBrowser
    db/config, Samba state). El directori de dades crues de MySQL s'exclou
    perquè la còpia consistent és el dump SQL.
  - Dumps de bases de dades a `/var/backups/homelab/dumps` (MySQL de DRAWINGS,
    i opcionalment PostgreSQL si més endavant desplegues CaptionIt o un altre
    servei): `mysqldump --single-transaction --routines --triggers --all-databases`
    i `pg_dumpall` segons contenidors actius.
  - Rutes crítiques del NAS que triïs (`CRITICAL_NAS_PATHS`, p. ex.
    `/srv/nas/general/documents`). La microSD no pot contenir tot 1 TB; tria
    carpetes crítiques o activa una còpia externa addicional.
- **Què NO es copia**: `/var/lib/docker` sencer (imatges es reconstrueixen),
  `/proc`, `/sys`, `/dev`, `/tmp`, `/mnt/backup-sd`, cau de restic, i els
  volums grans no crítics del NAS.
- **Retenció**: diària 7, setmanal 4, mensual 3; `--prune` setmanal.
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
   buit a NVMe) i que queda espai lliure.
2. Crea els dumps SQL a `/var/backups/homelab/dumps/<timestamp>`.
   - MySQL: executa `mysqldump` dins del contenidor MySQL si està corrent.
   - PostgreSQL (opcional): `pg_dumpall` per cada contenidor llistat.
   - Els dumps tenen permisos `600`.
3. Atura breument FileBrowser (si està corrent i `STOP_FILEBROWSER_FOR_BACKUP=1`)
   per copiar `filebrowser.db` de forma consistent, i el torna a engegar.
4. Executa `restic backup` amb les rutes i exclusions definides.
5. Un cop per setmana (controlat per estat a `/var/lib/homelab`) executa
   `restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 3 --prune`.
6. Un cop al mes executa `restic check` (llegeix i verifica la integritat).
7. Escriu un resum a syslog/journal (`logger`).

Logs: `journalctl -u homelab-backup`. Estat: `systemctl list-timers homelab-*`.

## Bones pràctiques i límits de la SD

- La microSD és un únic destí local: si la Pi o la SD moren alhora, no tens
  còpia offsite. Per complir 3-2-1, copia periòdicament el repo restic (o
  almenys els snapshots més recents) a un USB xifrat o màquina externa, o
  afegeix un segon repositori restic (p. ex. `restic copy`).
- No facis servir la SD com a swap ni per a logs; només per al repo restic.
- Vigila l'ocupació: `restic stats --mode raw-data`, `df -h /mnt/backup-sd`.
  Si s'omple, baixa la retenció o exclou carpetes grans del NAS.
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

1. Instal·la Raspberry Pi OS Lite 64-bit al NVMe nou amb usuari `deploy` i la
   mateixa clau SSH. Instal·la paquets base:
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

5. Aixeca la base de dades i importa el dump SQL abans d'arrencar l'aplicació:

   ```bash
   cd /opt/homelab
   sudo bash scripts/bootstrap-host.sh
   docker compose up -d drawings-mysql
   # espera que estigui healthy
   docker compose ps drawings-mysql
   cat /var/backups/homelab/dumps/<timestamp>/mysql-homelab-drawings-mysql.sql | \
     docker compose exec -T drawings-mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
   docker compose up -d
   ```

   (El dump és `--all-databases`; si el volum de MySQL és nou, això restaura
   esquema i dades.)

6. Restaura Samba: el directori state ja inclou la base d'usuaris; si no,
   executa `scripts/set-samba-user.sh`. Verifica FileBrowser, Caddy (certs
   restaurats), DDNS i activa els timers:

   ```bash
   sudo cp /opt/homelab/systemd/homelab-*.service /opt/homelab/systemd/homelab-*.timer /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now homelab-backup.timer homelab-ddns.timer
   sudo bash /opt/homelab/scripts/healthcheck.sh
   ```

7. Comprova DNS/ports al router (80/443) i que els certificats es renoven
   (Caddy els té a `/srv/homelab/caddy/data`).

### Cas C — Recuperar només la base de dades

```bash
ls -1 /var/backups/homelab/dumps/ | tail
cat /var/backups/homelab/dumps/<timestamp>/mysql-homelab-drawings-mysql.sql | \
  docker compose exec -T drawings-mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
```

## Test de restauració recomanat

Un cop al trimestre, en una màquina de proves o directori temporal:

```bash
sudo restic restore latest --target /tmp/restore-test --include /opt/homelab --include /srv/homelab
diff -rq /opt/homelab /tmp/restore-test/opt/homelab | head
sudo rm -rf /tmp/restore-test
```

Documenta data, snapshot restaurat i resultat.
