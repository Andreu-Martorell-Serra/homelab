# Instal·lació

Guia per preparar un host Linux ARM64 (per exemple, una Raspberry Pi) i
desplegar els serveis d'aquest repositori. Els valors de xarxa dels exemples
pertanyen a rangs reservats per a documentació; substitueix-los abans
d'aplicar cap regla o iniciar serveis.

## 1. Preparar l'host

1. Instal·la una distribució Linux de 64 bits compatible amb el maquinari.
   Crea un usuari administrador no-root, configura una clau SSH i actualitza
   el sistema.
2. Connecta l'host a una xarxa estable i assigna una adreça fixa o una reserva
   DHCP. Defineix el rang local a `LAN_CIDR`, la interfície a `LAN_IFACE` i
   l'adreça de l'host a `LAN_IP`.
3. Si necessites accés des d'Internet, configura DNS/DDNS i reenvia únicament
   els ports web necessaris cap a l'host. No exposis SSH, DNS, bases de dades
   ni panells d'administració.

## 2. Clonar el repositori i les aplicacions

```bash
sudo mkdir -p /opt/homelab /opt/apps
sudo chown "$USER:$USER" /opt/homelab /opt/apps
git clone https://github.com/Andreu-Martorell-Serra/homelab.git /opt/homelab
git clone https://github.com/Andreu-Martorell-Serra/Barcodes.git /opt/apps/Barcodes
git clone https://github.com/Andreu-Martorell-Serra/DRAWINGS.git /opt/apps/DRAWINGS
git clone https://github.com/Andreu-Martorell-Serra/CaptionIt.git /opt/apps/CaptionIt
```

Els noms i rutes es poden canviar, però han de coincidir amb `HOMELAB_DIR` i
`APPS_DIR` a `.env`.

## 3. Configurar l'entorn i els secrets

```bash
cd /opt/homelab
cp .env.example .env
chmod 600 .env
${EDITOR:-nano} .env
```

Substitueix tots els valors `CHANGE_ME_*` i configura el domini, la xarxa, els
UID/GID i les rutes reals. Genera contrasenyes independents i fortes. Genera
els hashes de `basic_auth` amb Caddy, no reutilitzis els valors d'exemple i
protegeix els `$` amb cometes simples al fitxer `.env`.

Desa el token DDNS a `/etc/homelab/ddns.env` amb permisos `600`, no a `.env`.
Qualsevol altra credencial local (per exemple, credencials SMB) ha d'estar
fora del repositori, tenir permisos restrictius i no aparèixer en logs.

Valida abans de continuar:

```bash
docker compose --env-file .env config --quiet
for script in scripts/*.sh; do bash -n "$script"; done
```

## 4. Seguretat de l'host

Instal·la Docker Engine i el connector `docker compose` seguint la
documentació oficial de la distribució. Abans d'instal·lar la configuració
SSH, revisa `security/ssh/99-homelab-hardening.conf` i ajusta `AllowUsers` al
compte administrador que existeix a l'host. Valida la configuració amb
`sudo sshd -t` i conserva una sessió oberta mentre comproves un segon inici de
sessió.

Revisa `LAN_CIDR`, `LAN_IFACE` i `LAN_IP` a `.env`; després aplica les regles:

```bash
sudo bash scripts/apply-ufw.sh
sudo ufw status verbose
sudo iptables -S DOCKER-USER
```

Les regles protegeixen els ports locals publicats per Docker. Habilita
`systemd/homelab-firewall.service` perquè es reapliquin després d'un reinici.
Instal·la Fail2ban segons `security/fail2ban/` si el servei s'utilitza.

Per a accés remot segur des del portàtil o el mòbil, instal·la Tailscale
seguint [acces-remot.md](acces-remot.md). `scripts/apply-ufw.sh` només obre
SSH per `tailscale0`; els panells i el DNS continuen restringits a la LAN.

## 5. Inicialitzar i iniciar els serveis

```bash
sudo bash scripts/bootstrap-host.sh
docker compose config --quiet
docker compose --profile apps up -d --build
docker compose ps
```

Per activar també AdGuard Home, Uptime Kuma i Homepage, defineix
`COMPOSE_PROFILES=apps,monitoring` a `.env`. Jellyfin és opcional: configura
`JELLYFIN_MUSIC_DIR` i inicia'l amb
`docker compose --profile music up -d jellyfin`. El bootstrap ja crea
`STATE_DIR/jellyfin/config` i `STATE_DIR/jellyfin/cache` amb propietari
`PUID:PGID`; si no l'has executat, crea'ls manualment amb aquests permisos.

Pokémon Showdown és opcional. Configura `SHOWDOWN_DOMAIN` i el seu registre
DNS; després inicia el perfil:

```bash
docker compose --profile showdown up -d --build showdown
```

Per activar també els equips compartits emmagatzemats a PostgreSQL, genera
`SHOWDOWN_DB_PASSWORD`, posa `SHOWDOWN_POSTGRES_ENABLED=1` a `.env` i activa
els dos perfils:

```bash
docker compose --profile showdown --profile showdown-postgres up -d --build showdown showdown-db
```

La base de dades no publica cap port i només és accessible des del servei
Showdown. Si PostgreSQL no s'activa, els equips personals continuen desats al
navegador i no hi ha emmagatzematge d'equips al servidor.

Revisa els logs abans de publicar cap ruta.

Caddy necessita que el domini configurat resolgui a l'adreça pública i que el
port HTTP sigui accessible per a la validació ACME HTTP-01. Utilitza un nom
que controlis i actualitza'l amb el mecanisme DDNS triat. Els panells,
administració, DNS i bases de dades han de continuar restringits a la LAN.

## 6. Verificar i mantenir

```bash
sudo bash scripts/healthcheck.sh
docker compose logs --since 15m
sudo systemctl list-timers 'homelab-*'
```

Configura restic i les rutes crítiques a `/etc/homelab/backup.env` a partir de
`scripts/backup.env.example`. Protegeix la contrasenya del repositori fora del
host i prova una restauració periòdicament. Consulta
[backup-restore.md](backup-restore.md).

A la Raspberry Pi amb Pironman 5, la caixa i la pantalla local segueixen un
perfil dia/nit i l'OLED té pàgines personalitzades. Aplica la configuració amb
els scripts i les unitats descrits a [pironman5.md](pironman5.md).

Els monitors esperats d'Uptime Kuma i el criteri per cobrir els contenidors
són a [monitoratge.md](monitoratge.md).

Per configurar Wake-on-LAN i les accions allowlisted del PC, segueix
[control-pc.md](control-pc.md).

## 7. Desplegament automàtic

Per utilitzar GitHub Actions, configura el secret `HOMELAB_DISPATCH_TOKEN` als
repositoris d'aplicació, els environments de publicació/desplegament i un
runner Linux ARM64 dedicat. El workflow de homelab publica tags immutables a
GHCR i desplega el mateix tag a l'host. Mantén els paquets privats si ho
prefereixes i concedeix al workflow accés de lectura. Trobaràs els detalls a
[README.md](../README.md#cicd).
