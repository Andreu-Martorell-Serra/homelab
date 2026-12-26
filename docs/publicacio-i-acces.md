# Seguretat, privacitat i publicació

## Abast

Aquest repositori descriu infraestructura i serveis autogestionats. La seva
preparació tècnica no canvia la visibilitat de GitHub: només l'amo del
repositori pot decidir si i quan fer-lo públic.

Les adreces de la documentació són exemples reservats. Els valors de producció
han de residir en fitxers locals ignorats per Git o en secrets d'Actions, mai
en fitxers versionats, commits, captures o logs.

## Estat de publicació

Abans de canviar la visibilitat, comprova:

- contingut actual, branques, tags, missatges i blobs de tot l'historial;
- `.env`, `.local-secrets/`, fitxers de credencials, dades, logs i backups;
- captures, exemples, dominis, adreces IP, MAC, noms d'usuari i correus;
- secrets d'Actions, environments, permisos de `GITHUB_TOKEN` i accessos a
  paquets GHCR;
- referències a altres repositoris, dependències i artefactes publicats.

Si es reescriu l'historial per retirar dades, s'ha d'avisar qualsevol persona
amb un clon antic perquè el substitueixi. La reescriptura no revoca una
credencial que ja s'hagi exposat: cal rotar-la si n'hi ha cap de confirmada.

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
del NAS ni snapshots de restic en un repositori públic.
