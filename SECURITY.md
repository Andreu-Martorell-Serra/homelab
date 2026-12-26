# Política de seguretat

Aquest repositori conté la configuració, els scripts i la documentació del
homelab (Raspberry Pi 5, Docker Compose, Caddy, integracions CI/CD i les
aplicacions que s'hi despleguen). És un projecte personal mantingut per
[@Andreu-Martorell-Serra](https://github.com/Andreu-Martorell-Serra).

## Com reportar una vulnerabilitat

**No obris cap issue pública, pull request ni discussió** per descriure una
vulnerabilitat o un possible secret exposat.

Fes servir el **report privat de vulnerabilitats de GitHub** (Security
Advisories):

1. Ves a la pestanya **Security** del repositori.
2. Obre **Report a vulnerability** i descriu el problema.

Aquest canal és privat entre qui reporta i el manteniment. Abans de fer públic
el repositori, el manteniment ha d'activar *Private vulnerability reporting* a
la configuració de seguretat de GitHub; si el formulari no estigués disponible,
contacta directament amb el manteniment per GitHub de forma privada i sense
publicar detalls.

Inclou al report, si és possible:

- Descripció del problema i impacte potencial.
- Passos per reproduir-lo o prova de concepte mínima.
- Components afectats (fitxer, servei, imatge o workflow).
- Versió, commit o branca afectada.
- Mesures de mitigació proposades, si en coneixes.

**Mai incloguis credencials, secrets, tokens, claus privades, contrasenyes,
dades del NAS, adreces o inventaris interns, logs amb informació sensible ni
cap dada personal** al report, a les issues o als pull requests. Si cal
referenciar un valor, indica només el nom de la variable o el fitxer i
redacta'n el contingut. Si un secret s'ha filtrat, avisa'n de seguida pel canal
privat i revoca'l o regenera'l.

## Abast

Són dins de l'abast:

- Configuració del homelab versionada: `compose.yaml`, `compose/`, `proxy/`,
  `security/`, `systemd/`, `homepage/`, `backups/` i `scripts/`.
- Definició d'imatges Docker i enduriment associat (`images/`, Dockerfiles i
  configuracions d'Apache/Caddy).
- Configuració de Caddy, rutes públiques, capçaleres de seguretat, rate limit
  i autenticació/sessió de les aplicacions exposades (inclòs CaptionIt).
- Pipelines de CI/CD i publicació d'imatges (`.github/workflows/`), inclosa la
  seguretat de les credencials i dels permisos del workflow.
- Errors de configuració que puguin exposar serveis, dades o secrets.

Fora de l'abast (reporta-ho, si escau, al projecte corresponent):

- Vulnerabilitats conegudes de dependències o serveis de tercers sense un
  impacte específic en aquesta configuració (AdGuard Home, Uptime Kuma,
  FileBrowser, Homepage, imatges base, GitHub Actions, DuckDNS, etc.).
- Atacs de denegació de servei voluminosos, enginyeria social o accés físic.
- Proves contra serveis públics o infraestructura de tercers sense
  autorització expressa.

## Versions i suport

Aquest és un projecte personal sense versions estables etiquetades ni SLA
formal. Només la branca `main` (i els darrers commits desplegats) rep
correccions de seguretat. Les correccions s'apliquen a `main` i, si afecten les
imatges, es publiquen amb una etiqueta immutable nova.

## Terminis orientatius de resposta

Els terminis són orientatius i de bona fe, segons disponibilitat del
manteniment:

- **Acusament de recepció:** 3–5 dies laborables.
- **Avaluació inicial i classificació:** fins a 7 dies laborables.
- **Correcció:** segons la gravetat; orientativament, fins a 7 dies per a
  crítiques, 30 dies per a altes i més temps per a la resta, coordinant la
  divulgació amb qui hagi reportat.

Si el report afecta un secret o un servei exposat, prioritza'n la revocació i
la mitigació immediates per damunt dels terminis anteriors.

## Bones pràctiques per a contribucions

- No pugis `.env`, `.local-secrets/`, `CREDENCIALS.txt`, còpies de seguretat,
  logs, claus SSH, certificats privats ni dades reals del NAS.
- Fes servir només les plantilles i valors d'exemple (`example.com`,
  `192.0.2.0/24`, etc.) als fitxers versionats.
- Revisa `git status` i el diff abans de fer commit per assegurar que no hi
  entra cap secret.
