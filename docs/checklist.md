# Checklist de comprovació i operació

## Salut general

- [ ] `docker compose ps` mostra tots els serveis actius `Up`/`healthy` (o
      `running` on no hi hagi healthcheck).
- [ ] `sudo bash /opt/homelab/scripts/healthcheck.sh` acaba sense errors.
- [ ] `df -h / /var/lib/docker /srv/nas /mnt/backup-sd` amb espai suficient
      (> 20 % lliure a cada volum; especialment a `/` i a la SD).
- [ ] `free -h` i `docker stats --no-stream` dins dels límits previstos.
- [ ] `uptime` i `sudo journalctl -p err -b --no-pager` sense errors greus.
- [ ] Després d'un reinici (`sudo reboot`), tots els serveis tornen a arrencar
      i `healthcheck.sh` passa.

## Seguretat de l'host

- [ ] `sudo ufw status verbose`: incoming `deny`; només 22/tcp des de LAN
      (o limit), 80/tcp, 443/tcp, 443/udp; 445/tcp i 2049/tcp **només** des de
      `LAN_CIDR`.
- [ ] Ports oberts a Internet des de fora (escàner extern o `nmap -Pn <IP>` des
      d'una xarxa externa): només 80 i 443. 22, 445, 2049, 3306, 8080, 8083,
      5432, 3000, 3001, 5173 han de sortir filtrats/tancats.
- [ ] `sudo sshd -T | grep -E 'passwordauthentication|permitrootlogin|pubkeyauthentication'`:
      `passwordauthentication no`, `permitrootlogin no`, `pubkeyauthentication yes`.
- [ ] Prova d'accés amb contrasenya rebutjada; accés amb clau correcte.
- [ ] `sudo fail2ban-client status` llista `sshd` i `caddy-auth`; `status sshd`
      i `status caddy-auth` funcionen.
- [ ] `sudo fail2ban-client -t` sense errors; `sudo fail2ban-regex /var/log/caddy/access.log /etc/fail2ban/filter.d/caddy-auth.conf`
      reconeix línies 401/403 de `/api/login`.
- [ ] `docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile` OK.
- [ ] Cap servei excepte Caddy té ports publicats: `docker compose ps` i
      `ss -lntp` (Samba 445 i NFS 2049 són a l'host, només LAN).
- [ ] Els contenidors tenen `cap_drop`, `no-new-privileges`, límits i, si
      escau, `read_only` (revisa `docker inspect`).
- [ ] `.env` és `root:docker` 640, `/etc/homelab/*` i el repo restic tenen
      permisos 600/700, i res d'això no és al repositori Git (`git status` net
      de secrets).

## Logs i observabilitat

- [ ] `docker compose logs --since 1h <servei>` sense errors repetitius.
- [ ] `/var/log/caddy/access.log` creix i rota (fitxers `access-*.log.gz`,
      límit ~50 MiB × 10).
- [ ] `journalctl -u homelab-backup -u homelab-ddns` mostra execucions correctes.
- [ ] `sudo journalctl -u docker --since today` sense errors de disc/xarxa.
- [ ] Alertes/avisos revisats: espai de disc, temperatura (`vcgencmd measure_temp`),
      salut NVMe (`sudo smartctl -a /dev/nvme0n1`) i SD (`dmesg | grep -i mmc`).

## TLS i renovació

- [ ] Per a cada domini actiu:
      `echo | openssl s_client -servername DOMINI -connect 127.0.0.1:443 2>/dev/null | openssl x509 -noout -subject -issuer -dates`
      (des del mateix servidor, evita dependre de DNS/hairpin NAT) mostra
      emissor Let's Encrypt i més de 30 dies de validesa.
- [ ] `curl -I http://DOMINI` retorna redirecció 308/301 a HTTPS.
- [ ] `docker compose logs caddy | grep -iE 'obtain|renew|certificate'` mostra
      emissió/renovació correcta.
- [ ] El certificat i la configuració de Caddy es guarden a `${STATE_DIR}/caddy`
      (inclòs al backup).
- [ ] Caddy té el port 80 accessible des d'Internet (necessari per HTTP-01).
- [ ] Prova de renovació manual (opcional, sense esperar): revisa logs de Caddy
      i `ls -l /srv/homelab/caddy/data/caddy/certificates/`.

## Backup i recuperació

- [ ] `/mnt/backup-sd` està muntat (`findmnt /mnt/backup-sd`).
- [ ] `sudo systemctl list-timers homelab-backup.timer` actiu i última execució
      recent.
- [ ] `sudo restic -r /mnt/backup-sd/restic/homelab --password-file /etc/homelab/restic-password snapshots`
      mostra l'últim snapshot.
- [ ] `sudo restic ... check` sense errors (mensual).
- [ ] Els dumps SQL existeixen a `/var/backups/homelab/dumps/` i tenen permisos
      600.
- [ ] Tens una còpia de `/etc/homelab/restic-password` i `.env` **fora** de la Pi.
- [ ] Test de restauració trimestral documentat (vegeu `docs/backup-restore.md`).
- [ ] Còpia addicional offsite del repo restic o de les dades crítiques (3-2-1).

## NAS i FileBrowser

- [ ] Des d'un client LAN: `smbclient -L //192.0.2.10 -U nas` o explorador
      Windows/macOS/Android/iOS veu `general` i `clients`.
- [ ] Escriptura/lectura a `/srv/nas` per SMB i NFS (Linux: `mount -t nfs`).
- [ ] Des de fora de la LAN, 445 i 2049 no responen.
- [ ] `https://files.example.com` carrega amb certificat vàlid, redirigeix
      HTTP→HTTPS, demana login i no permet signup.
- [ ] Contrasenya admin de FileBrowser forta i guardada al gestor de
      contrasenyes; usuari `nas` de Samba amb contrasenya forta.
- [ ] Els fitxers creats per FileBrowser/Samba/NFS mantenen propietari
      `PUID:PGID` i permisos coherents.

## Alta d'un nou domini de client

- [ ] DNS del client (`A`/`CNAME`) apunta a la IP pública/DDNS i s'ha propagat
      (`dig +short client.com`).
- [ ] Servei nou en el seu propi `compose/apps/<client>.yml`, xarxa interna
      pròpia, sense `ports:`, amb límits i `cap_drop`.
- [ ] Fitxer `proxy/sites/60-client-<nom>.caddy` amb el domini i l'upstream.
- [ ] `caddy validate` OK i `caddy reload` executat.
- [ ] Certificat emès (`openssl s_client`), redirecció HTTP→HTTPS, logs sans.
- [ ] Prova des de xarxa externa (mòbil amb dades): només el domini nou
      respon; la resta de serveis interns no són accessibles.
- [ ] Si el client té autenticació, comprova Fail2ban/rate limit i documenta
      l'usuari/credencials al gestor de contrasenyes.

## Manteniment periòdic suggerit

| Freqüència | Tasca |
| --- | --- |
| Diària (automàtic) | Backup restic, DDNS, renovació TLS |
| Setmanal | Revisar `healthcheck.sh`, logs, espai a SD/NVMe, `restic forget --prune` |
| Mensual | `apt upgrade`, `docker compose pull && up -d`, `restic check`, revisar usuaris |
| Trimestral | Test de restauració, revisar retenció, còpia offsite, rotació de logs |
| Anual | Revisar contrasenyes/secrets, actualitzar imatges base, revisar pla de recuperació |
