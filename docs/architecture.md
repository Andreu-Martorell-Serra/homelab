# Arquitectura lògica i decisions de disseny

## 1. Flux multidomini

```text
Client (navegador) ──HTTPS──► Router :443 ──► Caddy (container)
                                              │
                 Host header + SNI ───────────┤
                                              ├─ barcodes.example.com   → barcodes:8080
                                              ├─ drawings.example.com   → drawings-app:8080
                                              ├─ serrasport.example.com → serrasport:80
                                              ├─ portfolio.example.com  → portfolio:80
                                              ├─ files.example.com      → filebrowser:8080
                                              └─ cliente.com            → apache-cliente:80

Client (SMB/NFS, només LAN) ──► Samba :445 / NFS :2049 ──► /srv/nas (NVMe)
```

### Tipus de domini suportats

1. **Domini propi** (`example.com`): registres DNS `A` (IP pública) o `CNAME`
   cap a un DDNS. Un bloc de lloc Caddy per subdomini/servei. Certificat
   Let's Encrypt obtingut automàticament per HTTP-01 (cal port 80 obert).
2. **DDNS gratuït** (`algo.dedyn.io`, `algo.duckdns.org`): el DNS apunta a la
   IP pública; `scripts/ddns-update.sh` + timer systemd actualitzen el registre
   quan canvia la IP. Caddy emet i renova el certificat igualment per HTTP-01.
3. **Dominis de clients**: el client crea un `A` (o `CNAME`) del seu domini cap
   a la teva IP pública (o cap al teu DDNS); tu crees un fitxer a
   `proxy/sites/` amb el domini i l'upstream del contenidor del client i
   recarregues Caddy. Cada domini rep el seu propi certificat. Vegeu
   `docs/new-client-domain.md`.

Per a comoditat, els noms dels serveis propis són variables a `.env`
(`BARCODES_DOMAIN`, `DRAWINGS_DOMAIN`, `FILES_DOMAIN`, `SERRASPORT_DOMAIN`,
`PORTFOLIO_DOMAIN`) i el `Caddyfile` els interpola amb `{$VAR}`. Els dominis de
clients es poden escriure directament al seu fitxer `.caddy`.

### TLS / ACME

- Caddy escolta 80/tcp i 443/tcp + 443/udp (HTTP/3) i redirigeix HTTP→HTTPS.
- Cada bloc de lloc demana el seu certificat Let's Encrypt per HTTP-01; els
  certificats es guarden a `${STATE_DIR}/caddy/data` (persistent, inclòs a
  restic) i es renoven automàticament (Caddy gestiona la renovació ~30 dies
  abans de caducar).
- Renovació i altes: `docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile`
  (l'admin API local de Caddy no està publicat fora del contenidor).
- Si més endavant necessites wildcard (`*.example.com`) o domini amb DNS que no
  pugui rebre HTTP-01, caldrà una imatge de Caddy amb el mòdul DNS del
  proveïdor (DNS-01). La base actual no ho requereix.

### CGNAT / IPv4 dinàmica

- **IPv4 pública (cas actual)**: port forward al router de 80/tcp, 443/tcp i
  443/udp cap a la IP fixa de la Pi. Si la IPv4 és dinàmica, activa el timer
  DDNS (`systemd/homelab-ddns.timer`) i posa els registres `A`/`CNAME` apuntant
  al nom DDNS.
- **CGNAT amb IPv6 pública** (alternativa futura): publica `AAAA` al DDNS i obre
  només IPv6 al router; Let's Encrypt pot validar per IPv6 si el port 80 hi és
  accessible. Si no hi ha IPv6 entrant, caldrà túnel.
- **CGNAT sense IPv6 entrant** (alternativa futura): Cloudflare Tunnel
  (`cloudflared`, gratuït; el dimoni és OSS) o una VPN (WireGuard/Tailscale
  free tier). En aquest cas Caddy pot continuar fent de proxy intern i el túnel
  publica només els hostnames necessaris. No és la configuració base.

## 2. Xarxes Docker i aïllament

| Xarxa | `internal` | Contingut | Per què |
| --- | --- | --- | --- |
| `edge` | sí | Caddy + serveis publicats | Ingress només des de Caddy; sense sortida a Internet per als serveis |
| `egress` | no | Només Caddy | ACME, OCSP, resolució DNS de Let's Encrypt |
| `drawings_backend` | sí | `drawings-app` + `drawings-mysql` | BD inaccessible des de `edge` |
| `apache_backend` | sí | Plantilla Apache/PHP + BD opcional | Aïllament per projecte |
| `tomcat_backend` | sí | Plantilla Tomcat + BD opcional | Aïllament per projecte |

Regles d'or:

- Cap servei de projecte no publica `ports:` a l'host. Només Caddy.
- Cap base de dades no es connecta a `edge`.
- Cada client/projecte nou té el seu propi fitxer Compose i la seva pròpia
  xarxa interna (`<client>_backend`), el seu propi volum/estat i límits de
  memòria/PID separats.
- Tots els serveis: `cap_drop: [ALL]` (+ capacitats mínimes), `no-new-privileges`,
  `pids_limit`, `mem_limit`, i `read_only` quan l'aplicació ho permet.
- No es fan servir imatges `:latest` sense fixar; reviseu i fixeu digest/tag
  abans de producció.

> **Caveat UFW + Docker**: Docker afegeix regles DNAT/iptables pròpies que
> poden ignorar UFW per als ports publicats amb `ports:`. La defensa principal
> és no publicar cap port que no sigui Caddy; a `security/ufw/README.md` tens
> un bloc `DOCKER-USER` opcional per reforçar-ho.

## 3. Disc i RAM

### NVMe 1 TB (OS + Docker + NAS)

Layout LVM recomanat (destructiu; vegeu `scripts/00-partition-nvme.sh`):

```text
/dev/nvme0n1
├─ p1  512M  vfat  /boot/firmware
└─ p2  resta LVM  vg0
   ├─ lv_root    64G  ext4  /
   ├─ lv_docker 128G  ext4  /var/lib/docker
   └─ lv_nas   ~800G  ext4  /srv/nas
```

- `/srv/homelab` (estat persistent dels contenidors) viu a `lv_root`; els
  contenidors no guarden dades crítiques en volums anònims.
- `lv_nas` és muntat amb `noatime`; els usuaris SMB/NFS i FileBrowser comparteixen
  UID/GID `1000` (`PUID`/`PGID`) per evitar problemes de propietat.
- `lv_docker` separat evita que imatges/builds omplin el sistema o el NAS.
- Swap opcional: fitxer/zram a NVMe; `vm.swappiness=10`. No swap a la microSD.

### MicroSD 64 GB

- Particionada en ext4, muntada a `/mnt/backup-sd` amb `noatime,nofail`.
- Conté el repositori restic xifrat (`/mnt/backup-sd/restic/homelab`), mai les
  dades originals.
- Bo per a backup/recuperació, no per executar-hi serveis (desgast i velocitat).
- Recomanació 3-2-1: la SD és una còpia local; periòdicament copieu el repo
  restic o exposeu-ne un segon destí (USB xifrat, màquina externa) perquè la SD
  no és una còpia offsite.

### RAM (8 GB)

Límits definits als fitxers Compose (`mem_limit`). Pressupost:

| Component | Límit | Comentari |
| --- | --- | --- |
| Caddy | 256 MB | pot baixar-se a 128 MB amb pocs certs |
| FileBrowser | 256 MB | puja un poc amb transferències grans |
| Samba | 256 MB | |
| NFS | 256 MB | contenidor privilegiat; vegeu nota |
| Barcodes | 512 MB | Java `-XX:MaxRAMPercentage=75.0` |
| DRAWINGS app | 768 MB | Spring Boot + Thymeleaf |
| DRAWINGS MySQL | 1 GB | ajusteu `innodb_buffer_pool_size` si cal |
| Apache/PHP client | 256 MB cadascun | |
| Tomcat | 768 MB | WAR Java |
| SO + Docker + agents | ~0,7 GB | |

Total amb tots els serveis actius ~4,8 GB; queden ~3 GB de marge per a builds,
càrrega i cache de pàgines.

## 4. NAS: Samba, NFS i FileBrowser

- **Samba** (`homelab-samba`): imatge propi Debian + Samba, `network_mode: host`,
  només TCP 445, SMB2/SMB3, `hosts allow` limitat a `LAN_CIDR`, sense impressores
  ni NetBIOS. Usuari `nas` ∈ grup `nas` amb UID/GID de `.env`. Contrasenya amb
  `scripts/set-samba-user.sh` (es desa a `${STATE_DIR}/samba`, persistent).
- **NFS** (`homelab-nfs`): imatge propi arm64 basat en `nfs-kernel-server`
  (Debian bookworm), contenidor privilegiat amb `network_mode: host`, NFSv4
  (`fsid=0`), `root_squash`/`all_squash` i exportació limitada a `LAN_CIDR`.
  Requereix el mòdul `nfsd` carregat a l'host. Si el contenidor privilegiat o
  el kernel donen problemes a Pi OS, hi ha el fallback natiu
  `nas/nfs/exports.host` (nfs-kernel-server a l'host); en tots dos casos el port
  2049 queda filtrat per UFW fora de LAN.
- **FileBrowser** (`homelab-filebrowser`): munta `/srv/nas` (mateixa carpeta) i
  només és a la xarxa `edge`; Caddy el publica a `files.example.com` amb TLS.
  No té cap port publicat a l'host. Contrasenya d'admin forta generada amb
  `scripts/init-filebrowser.sh`; `signup` desactivat. Fail2ban bloqueja IPs amb
  401/403 repetits a `/api/login` (rate limit passiu) i Caddy afegeix capçaleres de
  seguretat. Si vols rate limit actiu a Caddy, es pot reconstruir amb
  `xcaddy` + `github.com/mholt/caddy-ratelimit`; no s'inclou per no dependre
  d'un build extra.

## 5. Secrets i configuració

- `.env` al servidor (`/opt/homelab/.env`, `chown root:docker`, `chmod 640`):
  dominis, contrasenyes de MySQL, admin de FileBrowser, UID/GID, rutes. El grup
  `docker` pot llegir-lo per executar `docker compose`; és equivalent a root,
  per tant no hi ha d'haver usuaris no confiables en aquest grup.
- `/etc/homelab/restic-password` (o `RESTIC_PASSWORD_FILE`): contrasenya del
  repo restic, `chmod 600`. Guardeu una còpia fora de la Pi (gestor de
  contrasenyes) per poder recuperar si la Pi mor.
- `/etc/homelab/ddns.env`: tokens de deSEC/DuckDNS, `chmod 600`.
- Cap secret no va al repositori Git; `.gitignore` exclou `.env`, logs i dades.
