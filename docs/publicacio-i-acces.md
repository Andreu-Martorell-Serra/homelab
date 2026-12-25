# Publicació del repositori i accés al NAS

## Objectiu

El repositori es vol poder fer públic com a mostra de les aplicacions i de la
configuració del homelab. Ha de contenir codi, exemples i documentació
reutilitzable, però no secrets, còpies de dades ni detalls que identifiquin o
facilitin atacar la xarxa de casa. Fer públic el codi **no** vol dir fer públic
el contingut del NAS.

## Estat de la revisió

- `.env`, `.local-secrets/` i `CREDENCIALS.txt` són ignorats per Git; a la
  revisió actual no apareixen entre els fitxers versionats. `.env.example` és
  l'únic fitxer d'aquest tipus versionat, però cal treure'n també les
  referències a l'usuari local abans de publicar.
- Abans de publicar, cal revisar l'historial complet de Git, fitxers nous,
  captures, logs, còpies, claus i valors de `.env.example`; ignorar un fitxer
  ara no elimina una còpia que s'hagués afegit a un commit antic.
- **El repositori actual encara no és apte per fer públic:** la documentació
  conté l'adreça IP pública, models i adreces dels routers, noms d'usuari i
  passos operatius específics de la xarxa de casa. Abans de canviar la
  visibilitat, substitueix aquests valors per exemples (`example.com`,
  `192.0.2.0/24`, `<LAN_IP>`, `<USUARI>`) o mou els detalls estrictament
  operatius a documentació privada no versionada. El domini públic es manté als
  enllaços de servei perquè són intencionadament públics; confirma que vols
  divulgar-lo abans de publicar.

## Enllaços dels serveis

Els enllaços públics previstos són:

- [Barcodes](https://example.com/barcodes/)
- [DRAWINGS](https://example.com/drawings/)
- [CaptionIt](https://example.com/captionit/)
- [Fitxers del NAS](https://example.com/files/)

Els enllaços de Barcodes, DRAWINGS i CaptionIt són públics; el NAS no permet
accés anònim. CaptionIt es publica a la ruta de dalt amb backend propi Java 25 +
Spring Boot 4.2.1: cookie de sessió HttpOnly/Secure, API sota `/captionit/api`,
SSE autenticat per sala, rol PostgreSQL `captionit_app` amb permisos mínims i
RLS default-deny. PostgREST, el vell SSE Node i els rols `anon`/`authenticator`
ja no es despleguen. Homepage, Uptime Kuma i AdGuard continuen només a la LAN;
`captionit.homelab:8080` només redirigeix a la URL pública HTTPS. Revisa els
enllaços i les rutes reals abans de publicar el README.

## Accés al NAS

FileBrowser (`/files/`) sempre ha de demanar autenticació. El registre
d'usuaris està desactivat; només l'administrador crea comptes. Dona un compte
individual, amb contrasenya única i forta, únicament a cada persona autoritzada.
Configura per a cada compte només els directoris i permisos que necessita; no
comparteixis el compte d'administrador ni habilitis accés de convidat o anònim.
Revoca el compte quan ja no calgui. Mantén HTTPS i comprova des d'una finestra
privada que sense iniciar sessió no es poden consultar ni descarregar fitxers.

## Llista abans de fer públic el repositori

1. Substitueix o treu els detalls domèstics indicats a «Estat de la revisió».
2. Comprova que els únics fitxers d'entorn versionats són plantilles sense
   secrets; verifica també historial i fitxers ignorats abans d'afegir fitxers.
3. Revisa noms, adreces, captures i exemples a tots els fitxers que es faran
   públics. No hi incloguis dades del NAS, còpies de seguretat, logs, claus ni
   credencials.
4. Confirma que els serveis públics necessiten autenticació quan pertoqui i
   que només les persones autoritzades poden entrar al NAS.
