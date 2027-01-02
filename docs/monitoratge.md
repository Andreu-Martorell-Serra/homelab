# Monitoratge i Uptime Kuma

Uptime Kuma (`homelab-uptime-kuma`) escolta a les xarxes `edge` i `monitoring`
i el panell només es publica a la LAN a través de `caddy-local`. Les
credencials, el canal d'alerta i la configuració operativa viuen a la
instància local; el repositori només documenta els monitors esperats.

## Monitors esperats

La instància té **18 monitors actius** agrupats a la status page local
(`<slug>`), amb interval de 60 s, reintent de 60 s i 0 reintents. Els HTTP
accepten `200-299` excepte on s'indiqui una altra resposta.

| Monitor | Tipus | Destí | Resposta esperada |
| --- | --- | --- | --- |
| Barcodes /health (intern) | HTTP | `http://barcodes:8080/health` | `200-299` |
| DRAWINGS (intern) | HTTP | `http://drawings-app:8080/` | `200-299` |
| CaptionIt web (intern) | HTTP | `http://captionit-web:80/` | `200-299` |
| CaptionIt API /health (intern) | HTTP | `http://captionit-api:8080/captionit/api/health` | `200-299` |
| FileBrowser (intern) | HTTP | `http://filebrowser:8080/` | `200-299` |
| Jellyfin /health (intern) | HTTP | `http://jellyfin:8096/health` | `200-299` |
| Pokémon Showdown (intern) | HTTP | `http://showdown:8000/` | `200-299` |
| Homepage (intern) | HTTP | `http://homepage:3000/` amb `Host: home.homelab:8080` | `200-299` |
| Uptime Kuma (intern) | HTTP | `http://uptime-kuma:3001/dashboard` | `200-299` |
| AdGuard DNS (LAN) | DNS | consulta `<DOMAIN>` contra `LAN_IP:53` | Resolució correcta |
| AdGuard TCP 53 (LAN) | Port | `LAN_IP:53` | Port obert |
| Caddy local (panells LAN) | HTTP | `http://caddy-local:8080/` amb `Host: home.homelab:8080` | `308` (redirecció obligatòria a HTTPS; desactiva el seguiment de redireccions) |
| Públic /files/ | HTTP | `https://<DOMAIN>/files/` | `200-299` |
| Públic /barcodes/ | HTTP | `https://<DOMAIN>/barcodes/` | `200-299` |
| Públic /drawings/ | HTTP | `https://<DOMAIN>/drawings/` | `200-299` |
| Públic /captionit/ | HTTP | `https://<DOMAIN>/captionit/` | `200-299` |
| Públic /music/ | HTTP | `https://<DOMAIN>/music/` | `200-299` (segueix la redirecció) |
| Públic Showdown HTTPS | HTTP | `https://<SHOWDOWN_DOMAIN>/` | `200-299` |

La pàgina `services` de l'OLED de la Pironman llegeix l'estat d'aquests
mateixos monitors publicats a la status page i mostra el recompte `18/18`
(vegeu [pironman5.md](pironman5.md)).

Els monitors interns de Homepage i de `caddy-local` envien la capçalera
`Host: home.homelab:8080` perquè els contenidors només accepten aquest host
i `caddy-local` respon `308` al port HTTP per exigir TLS. El monitor de
Homepage comprova el contenidor directament; el de `caddy-local` comprova que
el proxy local redirigeix a HTTPS. `scripts/healthcheck.sh` valida a més el
certificat amb la CA local i que Homepage respongui `401` sense credencials.

## Per què hi ha més monitors que contenidors

Els monitors no són una comprovació 1:1 dels contenidors:

- Hi ha comprovacions internes i públiques del mateix servei (per exemple
  Barcodes o FileBrowser) per detectar tant una fallada del contenidor com una
  fallada de Caddy o de la ruta pública.
- `captionit-db`, `drawings-mysql` i `docker-socket-proxy` són a xarxes
  internes i no es monitoritzen des d'Uptime Kuma; els seus healthchecks de
  Compose i la integració Docker de Homepage en mostren l'estat.
- `caddy` queda cobert pels monitors públics, que passen per ell.

## En afegir un servei nou

1. Afegeix el monitor intern corresponent (i el públic si el servei es publica
   a Internet) a Uptime Kuma, dins del grup de la status page.
2. Assigna-hi els canals d'alerta aplicables: els monitors nous no els
   hereten automàticament dels existents.
3. Envia una notificació de prova des de la UI de Kuma i confirma'n la
   recepció. Això comprova el canal; revisa també que el canal estigui assignat
   al monitor.
4. Actualitza la taula anterior i el checklist operatiu.
5. Comprova que el monitor queda verd després del primer cicle i que no
   afegeixes credencials, dominis reals ni adreces internes al repositori.
