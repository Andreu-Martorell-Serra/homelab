# Guia de contribució

Aquest fitxer recull convencions generals del repositori; no és un inventari
de l'estat del desplegament ni una font de valors de configuració reals.

## Canvis

- Mantén la documentació en català i els noms de codi coherents amb els
  fitxers existents.
- Abans de modificar Compose o els scripts, valida la configuració amb
  `docker compose --env-file .env.example config --quiet` i executa `bash -n`
  sobre els scripts Bash afectats.
- Per a canvis de l'aplicació, executa les proves pertinents al projecte
  afectat; no despleguis canvis a un host real sense autorització.
- Fes canvis petits i revisa `git diff --check` abans de crear un commit.

## Configuració i secrets

- `.env.example` només conté valors d'exemple. Crea `.env` local i substitueix
  tots els marcadors abans d'iniciar serveis.
- No afegeixis secrets, claus, tokens, adreces internes reals, dades personals,
  còpies de seguretat ni logs al repositori o a l'historial de Git.
- Desa els secrets de GitHub com a Actions secrets/environments; no els
  imprimeixis en logs ni els copiïs a fitxers versionats.
- Les adreces de xarxa de la documentació són exemples reservats i no són
  valors de desplegament.

## CI/CD

Els canvis de workflow han de conservar el comportament manual i el flux
automàtic d'imatges ARM64. Les imatges es despleguen amb tags immutables; no
utilitzis `latest` com a tag de desplegament. Mantén les credencials de GHCR
temporals i elimina-les en acabar el job.
