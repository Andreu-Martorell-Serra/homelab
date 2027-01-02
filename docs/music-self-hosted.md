# Música self-hosted: Jellyfin + Finamp

Guia per preparar el servei opcional de música. És una plantilla, no un
desplegament fet: mantén totes les validacions de la Pi i dels clients sense
marcar a [la checklist](checklist.md) fins que les hagis executat.

## 1. Compose i biblioteca

Jellyfin viu a `compose/apps/jellyfin.yml`, inclòs per `compose.yaml` i activat
amb el perfil `music`. La imatge oficial `jellyfin/jellyfin:12.4` és
multi-arquitectura i inclou `linux/arm64`, l'arquitectura de la Pi. No publica
ports a l'host: només és accessible a través dels proxies Caddy.

1. Copia `.env.example` a `.env` i configura `STATE_DIR`, `PUID`, `PGID` i
   `JELLYFIN_MUSIC_DIR` amb els valors de l'host. La ruta d'exemple de música
   és un placeholder; no hi posis un domini, IP o nom de recurs privat al repo.
2. `scripts/bootstrap-host.sh` crea `${STATE_DIR}/jellyfin/config` i
   `${STATE_DIR}/jellyfin/cache` amb propietari `PUID:PGID` i permisos
   d'escriptura per a l'UID/GID de Jellyfin. Si no has executat el bootstrap,
   crea'ls manualment amb aquests permisos; el directori de música només ha de
   ser llegible.
3. Comprova que la biblioteca conté formats compatibles com MP3 i FLAC, i que
   l'usuari del contenidor (`PUID:PGID`) pot llegir els fitxers.
4. Valida Compose i inicia únicament el perfil de música:

   ```bash
   docker compose config --quiet
   docker compose --profile music up -d jellyfin
   docker compose ps jellyfin
   ```

5. Obre el panell complet des de la LAN a
   `https://jellyfin.homelab:8443`. A l'assistent, crea un únic compte
   administrador i una biblioteca de tipus **Music** que apunti a
   `/media/music`. A **Dashboard → Networking**, configura el base URL com
   `/music` i reinicia Jellyfin. Després valida `/music/health` a la xarxa
   Docker (o `/health`, que hi redirigeix) i la ruta pública
   `https://<DOMAIN>/music/`.

El bind mount de la biblioteca és `read_only: true`; el servei també té el root
filesystem en només lectura, capacitats eliminades i `/config` i `/cache`
separats. La reproducció directa (Direct Play) és preferible a transcodificar a
la Pi. La cache i les transcodificacions temporals no s'han de tractar com a
dades d'usuari.

## 2. Proxy, xarxa i comptes

- El Caddy públic serveix Jellyfin només a `https://<DOMAIN>/music/` i conserva
  el prefix `/music` cap al backend, d'acord amb el base URL de Jellyfin. El
  proxy aplica un límit general per IP i un límit específic al login
  `POST /music/Users/AuthenticateByName`; Fail2ban observa els logins fallits
  registrats al Caddy públic.
- Les rutes administratives seleccionades retornen 403 quan la petició no
  prové d'una adreça local. També es bloqueja la UI web pública (`/music/web/`);
  usa Finamp remotament i reserva el panell complet per a
  `https://jellyfin.homelab:8443`, servit pel Caddy local vinculat a la LAN.
  Crea una reescriptura DNS local de `jellyfin.homelab` a `LAN_IP` a AdGuard
  Home; no afegeixis cap adreça de producció a Git.
- Una resposta 403 i el rate limit són capes addicionals, no substitueixen
  l'autenticació ni els permisos correctes. No utilitzis el compte
  administrador per a Finamp ni l'exposis als clients remots. Crea comptes
  individuals no administradors i desactiva permisos de gestionar usuaris,
  esborrar fitxers o modificar la biblioteca. El filesystem read-only és la
  protecció final contra escriptures al contingut muntat.
- Per donar descàrregues offline, habilita només la capacitat de descàrrega
  necessària per als comptes normals; no habilitis permisos de pujada,
  esborrat ni gestió del servidor.
- Si Caddy passa a estar darrere d'un altre proxy, revisa la configuració de
  proxies de confiança abans de confiar en cap IP reenviada. No publiquis el
  port `8096` directament.

## 3. Homepage, Uptime Kuma i DNS

La plantilla `homepage/config/services.yaml` afegeix Jellyfin a Homepage amb
l'enllaç LAN `https://jellyfin.homelab:8443`. Després de modificar aquesta
plantilla, copia-la a `${STATE_DIR}/homepage/config/services.yaml` al host
seguint el procediment de `docs/install.md` i comprova el panell.

A Uptime Kuma, crea un monitor HTTP intern per a
`http://jellyfin:8096/health` (contenidor `uptime-kuma` a la xarxa `edge`).
Espera una resposta HTTP 200 i configura alertes des de la UI amb secrets
locals. A AdGuard Home, afegeix la reescriptura local
`jellyfin.homelab` → `LAN_IP`; comprova que la resolució només funciona a la
LAN. La ruta pública `/music/` no necessita cap registre DNS addicional: usa
el domini públic ja configurat per Caddy.

## 4. Finamp i clients

Instal·la Finamp només des de les fonts oficials:

- **PC Linux:** instal·la Finamp des de
  [Flathub](https://flathub.org/apps/com.unicornsonlsd.finamp) o, si escau,
  l'[AUR](https://aur.archlinux.org/packages/finamp). Revisa les notes de la
  versió per a l'estat del paquet i la plataforma.
- **PC Windows:** instal·la Finamp des de les publicacions oficials. Baixa el
  `.msix` o el `.zip` només des de les
  [publicacions oficials](https://github.com/finamp-app/finamp/releases).
  Segueix les instruccions de signatura del projecte i verifica'n la
  procedència abans d'instal·lar certificats.
- **PC macOS:** instal·la Finamp amb l'aplicació `.app` de les
  [publicacions oficials](https://github.com/finamp-app/finamp/releases).
- **Android:** instal·la Finamp des de [Google Play](https://play.google.com/store/apps/details?id=com.unicornsonlsd.finamp)
  o [F-Droid](https://f-droid.org/packages/com.unicornsonlsd.finamp/). Evita
  APKs de portals de tercers.
- **iPhone/iPad:** instal·la Finamp des de
  [l'App Store](https://apps.apple.com/us/app/finamp/id1574922594).

A cada client, afegeix el servidor amb l'URL HTTPS completa
`https://<DOMAIN>/music` i inicia sessió amb el compte no administrador. A la
LAN també pots obrir la UI web a `https://jellyfin.homelab:8443`. La UI web no
es publica externament; no posis el sufix `/web` ni el port intern `8096` a
l'URL del servidor Finamp.

## 5. Proves reals pendents

Fes les proves a la Pi i als dispositius que s'utilitzaran. Deixa desmarcades a
`docs/checklist.md` les que encara no hagis completat:

1. Confirma que Jellyfin queda healthy a ARM64, el port 8096 no està publicat i
   el contenidor no pot escriure a la biblioteca.
2. Confirma login, llistat, reproducció i descàrrega d'un MP3 i un FLAC des de
   la LAN i des d'una connexió externa. Revisa també un login incorrecte,
   el rate limit i els 403 de la UI web i les rutes administratives externes.
3. Reprodueix música a Android i iOS, bloqueja la pantalla durant uns minuts i
   comprova que l'àudio continua sense interrupcions. Revisa els ajustos
   d'estalvi de bateria i activitat en segon pla del sistema operatiu.
4. Descarrega una pista/àlbum amb Finamp, activa el mode avió i confirma que
   es reprodueix offline. Verifica al servidor que els fitxers originals no
   han canviat.
5. Comprova Homepage, monitor `/health`, DNS local, logs de Caddy/Fail2ban i
   reinici del servei.

## 6. Backups i restauració

Restic inclou `${STATE_DIR}/jellyfin/config`, que conté configuració,
metadades i usuaris. Exclou `${STATE_DIR}/jellyfin/cache`, incloses les
transcodificacions temporals. La biblioteca del NAS no es copia
automàticament: afegeix només les carpetes imprescindibles a
`CRITICAL_NAS_PATHS` si vols una còpia seva i evita duplicar una biblioteca que
ja té una política de backup pròpia. Després d'una restauració, inicia
Jellyfin, valida usuaris i biblioteca, i torna a escanejar si cal.
