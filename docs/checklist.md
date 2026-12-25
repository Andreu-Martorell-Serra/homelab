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
      (o limit), 80/tcp, 443/tcp, 443/udp; 53/tcp+53/udp i 8080/tcp **només**
      des de `LAN_CIDR`.
- [ ] `sudo iptables -S DOCKER-USER` mostra la cadena `HOMELAB-DOCKER-USER`
      (53 i 8080 només des de `LAN_CIDR` per `LAN_IFACE`) i
      `systemctl is-enabled homelab-firewall.service` està actiu.
- [ ] Ports oberts a Internet des de fora (escàner extern o `nmap -Pn <IP>` des
      d'una xarxa externa): només 80 i 443. 22, 53, 3306, 8080, 8083,
      5432, 3000, 3001, 5173 han de sortir filtrats/tancats.
- [ ] `sudo sshd -T | grep -E 'passwordauthentication|permitrootlogin|pubkeyauthentication'`:
      `passwordauthentication no`, `permitrootlogin no`, `pubkeyauthentication yes`.
- [ ] Prova d'accés amb contrasenya rebutjada; accés amb clau correcte.
- [ ] `sudo fail2ban-client status` llista `sshd` i `caddy-auth`; `status sshd`
      i `status caddy-auth` funcionen.
- [ ] `sudo fail2ban-client -t` sense errors; `sudo fail2ban-regex /var/log/caddy/access.log /etc/fail2ban/filter.d/caddy-auth.conf`
      reconeix línies 401/403 de `/files/api/login`.
- [ ] `docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile` OK
      i `docker compose exec caddy-local caddy validate --config /etc/caddy/Caddyfile.local` OK.
- [ ] Cap servei excepte el Caddy públic (80/443), `caddy-local` (8080 a
      `LAN_IP`) i AdGuard (53 a `LAN_IP`) té ports publicats:
      `docker compose ps` i `ss -lntp`; el 3000 d'AdGuard no es publica mai.
- [ ] Els contenidors tenen `cap_drop`, `no-new-privileges`, límits i, si
      escau, `read_only` (revisa `docker inspect`).
- [ ] `.env` és `root:docker` 640, `/etc/homelab/*` i el repo restic tenen
      permisos 600/700, i res d'això no és al repositori Git (`git status` net
      de secrets).

## Logs i observabilitat

- [ ] `docker compose logs --since 1h <servei>` sense errors repetitius.
- [ ] Límit de logs Docker actiu a tots els serveis:
      `docker inspect --format '{{.Name}} {{.HostConfig.LogConfig.Options}}' $(docker ps -q)`
      mostra `map[max-file:3 max-size:10m]` (o `max-file:3`/`max-size:10m`).
- [ ] `/var/log/caddy/access.log` (Caddy públic) creix i rota (fitxers
      `access-*.log.gz`, límit ~50 MiB × 10); `local-access.log`
      (caddy-local) també creix i rota (20 MiB × 5).
- [ ] `journalctl -u homelab-backup -u homelab-ddns` mostra execucions correctes.
- [ ] `sudo journalctl -u docker --since today` sense errors de disc/xarxa.
- [ ] Alertes/avisos revisats: espai de disc, temperatura (`vcgencmd measure_temp`),
      salut NVMe (`sudo smartctl -a /dev/nvme0n1`) i SD (`dmesg | grep -i mmc`).

## Optimitzacions i memòria de l'host

- [ ] `swapon --show` mostra `/dev/zram0` (prioritat 100) i `/swapfile`
      (prioritat 10, al NVMe, mai a la microSD).
- [ ] `zramctl` mostra ~2 GB (25 % de 8 GB) amb algorisme `lz4`.
- [ ] `sysctl vm.swappiness vm.vfs_cache_pressure` retorna `10` i `50`.
- [ ] `journalctl --disk-usage` és ≤ 500 MB.
- [ ] `systemctl is-enabled fstrim.timer` retorna `enabled`; `findmnt -no OPTIONS /`
      inclou `noatime` (si no, afegir-lo a `/etc/fstab`).
- [ ] Caddy és `homelab/caddy:local` amb el mòdul de rate limit:
      `docker compose exec caddy caddy list-modules | grep rate_limit`.
- [ ] CaptionIt: cache i compressió: un asset (`/captionit/assets/...`) retorna
      `Cache-Control: public, max-age=31536000, immutable` i `Content-Encoding: gzip`
      o `zstd`; l'HTML retorna `Cache-Control: no-cache`.
- [ ] CaptionIt (públic, `https://<DOMAIN>/captionit/`): `/captionit/api/health`
      retorna `{"status":"ok"}`; `/captionit/api/events` **no** retorna
      `Content-Encoding` (SSE sense comprimir); un cos > 16 KB retorna `413`;
      superar 60 peticions/minut per IP a `POST /captionit/api/rooms*` retorna
      `429`.
- [ ] Després d'un build, `docker builder prune` i `docker image prune` (o
      `docker system df` per revisar l'espai).

## TLS i renovació

- [ ] Per al domini públic (`DOMAIN`, p. ex. `example.com`) i
      cada domini de client actiu:
      `echo | openssl s_client -servername DOMINI -connect 127.0.0.1:443 2>/dev/null | openssl x509 -noout -subject -issuer -dates`
      (des del mateix servidor, evita dependre de DNS/hairpin NAT) mostra
      emissor Let's Encrypt i més de 30 dies de validesa.
- [ ] `curl -I http://DOMINI` retorna redirecció 308/301 a HTTPS.
- [ ] `https://DOMINI/` i qualsevol ruta no llistada retornen **404**; només
      responen 200/302/401 `/files/`, `/barcodes/`, `/drawings/` i `/captionit/`
      (i els dominis de clients actius).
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
      600, inclòs `postgres-homelab-captionit-db.sql` (`pg_dumpall --clean
      --if-exists`).
- [ ] El backup atura i rearrenca FileBrowser i Uptime Kuma (SQLite/bbolt
      consistents) i exclou `${STATE_DIR}/drawings/mysql` i
      `${STATE_DIR}/captionit/postgres` del restic.
- [ ] Tens una còpia de `/etc/homelab/restic-password` i `.env` **fora** de la Pi.
- [ ] Test de restauració trimestral documentat (vegeu `docs/backup-restore.md`).
- [ ] Còpia addicional offsite del repo restic o de les dades crítiques (3-2-1).

## Emmagatzematge i FileBrowser

- [ ] `general` i `clients` existeixen sota `/srv/nas` i FileBrowser hi pot
      llegir i escriure amb permisos `PUID:PGID` coherents.
- [ ] `https://example.com/files/` carrega amb certificat vàlid,
      redirigeix HTTP→HTTPS, demana login i no permet signup;
      `https://example.com/files` redirigeix 308 a `/files/`.
- [ ] Contrasenya admin de FileBrowser forta i guardada al gestor de
      contrasenyes.

## Rutes públiques (domini únic)

- [ ] `https://example.com/barcodes/` carrega l'aplicació, els
      recursos estàtics i les crides `/barcodes/api/*` funcionen.
- [ ] `https://example.com/drawings/` redirigeix al login, el login
      funciona i les operacions de desar/carregar dibuixos arriben a
      `/drawings/drawings/*` (prefix públic + ruta interna de DRAWINGS).
- [ ] `https://example.com/captionit/` carrega el joc, els recursos
      estàtics surten sota `/captionit/assets/` i totes les crides van a
      `/captionit/api/*`; `/captionit` redirigeix 308 a `/captionit/`.
- [ ] `https://example.com/`, `/files`, `/barcodes`, `/drawings` i
      `/captionit` (redirigeixen a la forma amb `/`) i qualsevol altra ruta com
      `/adguard/`, `/uptime/`, `/home/`, `/api/`, `/postgrest/` o `/sse/`
      retornen 404.
- [ ] Els panells locals (`http://adguard.homelab:8080`,
      `http://uptime.homelab:8080`, `http://home.homelab:8080`) només responen
      des de `LAN_CIDR`; `http://captionit.homelab:8080` només redirigeix a
      `https://example.com/captionit/`; el port 8080 no és
      accessible des d'Internet.

## Serveis nous (AdGuard, Uptime Kuma, Homepage i CaptionIt)

- [ ] **AdGuard**: `http://adguard.homelab:8080` (només LAN, resolt a
      `LAN_IP`) obre el panell; des d'Internet no hi ha cap ruta (404 al domini
      públic); `dig @192.0.2.10 example.com` resol i un domini
      de la llista de bloqueig retorna bloqueig; el panell no és accessible per
      `http://LAN_IP:3000`; el DHCP del router apunta a `LAN_IP`;
      `dig @<IP pública> example.com` **no** respon.
- [ ] AdGuard té upstreams/bootstrap alternatius i l'host pot resoldre DNS si
      AdGuard cau; retenció del query log limitada (24–72 h).
- [ ] **Uptime Kuma**: `http://uptime.homelab:8080` (només LAN) demana
      `basic_auth` de `caddy-local`, el login i les actualitzacions en temps real
      funcionen, hi ha monitors dels serveis (intervals de 60 s i retenció
      curta) i el canal de notificació per correu (SMTP) provat, i la status
      page existeix (slug a `HOMEPAGE_VAR_UPTIME_KUMA_SLUG`). Des d'Internet no
      és accessible.
- [ ] **Homepage**: `http://home.homelab:8080` (només LAN) demana
      `basic_auth`; es veuen tots els serveis (enllaços públics
      `https://example.com/{files,barcodes,drawings,captionit}/` i
      enllaços locals `*.homelab:8080`) i els widgets d'AdGuard/FileBrowser/Uptime Kuma
      carreguen (a v2.10.0 aquests widgets no auto-refresquen periòdicament:
      actualitzen en carregar o recuperar el focus); l'estat dels contenidors surt
      pel `docker-socket-proxy` (prova que `/images/json` retorna 403);
      `HOMEPAGE_ALLOWED_HOSTS` inclou `home.homelab:8080`.
- [ ] **CaptionIt**: `https://example.com/captionit/` és públic;
      `GET /captionit/api/state` sense cookie retorna `401`; `POST
      /captionit/api/rooms` retorna `201` i `Set-Cookie: captionit_session`
      amb `HttpOnly; Secure; SameSite=Lax; Path=/captionit`; el joc complet
      (crear sala, unir-se amb 2 navegadors, respondre, votar, rànquing, podi,
      sortir i nova partida) funciona; un altre usuari no pot veure respostes
      abans de votar ni votar la seva pròpia; un cos > 16 KB retorna 413;
      superar 60 peticions/minut per IP a `POST /rooms*` retorna 429; SSE
      `/captionit/api/events` aguanta > 2 minuts sense `Content-Encoding` i
      només envia esdeveniments de la sala pròpia; `http://captionit.homelab:8080`
      només redirigeix 308 a HTTPS.
- [ ] **CaptionIt DB**: `captionit-db` només és a `captionit_backend` (mai a
      `edge`); el rol `captionit_app` no és superusuari ni té BYPASSRLS i no
      existeixen `anon`/`authenticator`/`game_writer`; `pg_dumpall` del backup
      es pot restaurar en un volum nou; els scripts `initdb` no es re-executen
      amb el volum ple.
- [ ] **RAM**: `docker stats --no-stream` amb tots els serveis actius dins dels
      límits i amb marge suficient (vegeu el pressupost del `README.md`).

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
| Setmanal | Revisar `healthcheck.sh`, logs (inclosos avisos de rotació per espai), espai a SD/NVMe, `restic forget --prune` |
| Mensual | `apt upgrade`, `docker compose pull && up -d`, `restic check`, revisar usuaris |
| Trimestral | Test de restauració, revisar retenció, còpia offsite, rotació de logs |
| Anual | Revisar contrasenyes/secrets, actualitzar imatges base, revisar pla de recuperació |
