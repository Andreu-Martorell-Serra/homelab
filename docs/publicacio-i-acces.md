# Seguretat i privacitat del repositori públic

## Abast

Aquest repositori és públic i descriu infraestructura i serveis
autogestionats. Les plantilles versionades han de continuar sense credencials,
valors de xarxa reals, dades personals ni informació operativa privada.

Les adreces de la documentació són exemples reservats. Els valors de producció
han de residir en fitxers locals ignorats per Git o en secrets d'Actions, mai
en fitxers versionats, commits, captures o logs.

## Revisió contínua

Abans de cada publicació o canvi de configuració, comprova:

- contingut actual, branques, tags, missatges i blobs de l'historial;
- `.env`, `.local-secrets/`, fitxers de credencials, dades, logs i backups;
- captures, exemples, dominis, adreces IP, MAC, noms d'usuari i correus;
- secrets d'Actions, environments, permisos de `GITHUB_TOKEN` i accessos a
  paquets GHCR;
- referències a altres repositoris, dependències i artefactes publicats.

No reescriguis l'historial com a part d'un canvi ordinari. Si una credencial
real s'ha publicat en algun moment, tracta-la com compromesa i rota-la; eliminar
només el fitxer actual no la revoca ni l'esborra dels commits antics.

## CI/CD i paquets

Els workflows de les aplicacions envien `repository_dispatch` mitjançant el
secret `HOMELAB_DISPATCH_TOKEN`, que s'ha de desar a GitHub i mai al codi. El
workflow d'aquest repositori publica imatges ARM64 a GHCR i les desplega a un
runner Linux ARM64 dedicat.

Els paquets poden romandre privats. El job de desplegament usa
`GITHUB_TOKEN` amb permís de lectura i un `DOCKER_CONFIG` temporal; comprova
que el repositori del workflow tingui accés de lectura als paquets. Revisa els
environments `ghcr-production` i `homelab-production` i restringeix-los a la
branca de desplegament.

## Accés als fitxers

FileBrowser sempre ha de requerir autenticació. Desactiva el registre obert,
dona comptes individuals amb permisos mínims i revoca'ls quan deixin de ser
necessaris. No comparteixis l'administrador ni habilitis accés anònim.
Verifica que els fitxers no es poden consultar ni descarregar sense iniciar
sessió.

Els panells d'administració, bases de dades i DNS han de romandre a la xarxa
local; publica únicament les rutes i els ports necessaris. No incloguis dades
del NAS ni snapshots de restic en un repositori públic. Tampoc no versionis
claus d'autenticació de Tailscale, adreces del tailnet ni estat del dispositiu;
fes servir placeholders a la documentació.

Per a Jellyfin, la biblioteca del NAS és read-only al contenidor, el panell
complet només es publica pel Caddy local i els usuaris remots no han de tenir
permisos d'administració ni d'esborrat.
