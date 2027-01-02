# Checklist operativa

Valida aquests punts a l'host de desplegament. Els resultats depenen de la
configuració local; no comparteixis sortides que continguin adreces, noms
d'usuari, dominis o informació del NAS.

## Desplegament i salut

- [ ] `docker compose config --quiet` acaba correctament.
- [ ] `docker compose ps` mostra els serveis previstos `Up` i healthy quan hi
      ha healthcheck.
- [ ] `sudo bash scripts/healthcheck.sh` no reporta cap `FAIL`.
- [ ] Després d'aplicar `scripts/apply-host-tuning.sh`, l'estat actiu de zram
      (algorisme i mida), swap, `sysctl`, journald i `fstrim.timer` coincideix
      amb la configuració prevista.
- [ ] Després d'un reinici, els serveis i els timers necessaris tornen a estar
      actius.
- [ ] Revisa `docker compose logs --since 1h` i els logs de systemd per detectar
      errors repetitius.

## Xarxa i seguretat

- [ ] UFW aplica una política d'entrada restrictiva; SSH només és accessible
      segons el model d'accés escollit.
- [ ] Tailscale està autenticat i `ufw status verbose` només permet SSH per
      `tailscale0` (a més de la LAN); SSH no està obert a Internet.
- [ ] `DOCKER-USER` limita DNS i panells locals a `LAN_CIDR` per `LAN_IFACE`.
- [ ] Només els ports web necessaris es poden assolir des d'Internet.
- [ ] Cap base de dades, DNS, SSH o panell d'administració està exposat
      públicament.
- [ ] Els secrets locals tenen permisos restrictius i no estan seguits per Git.
- [ ] FileBrowser requereix autenticació i els comptes tenen permisos mínims.
- [ ] `docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile`
      valida la configuració del proxy.

## Aplicacions i persistència

- [ ] Prova login, permisos, rutes i operacions d'escriptura de cada aplicació.
- [ ] Reinicia o recarrega les aplicacions i confirma que les dades persistents
      continuen disponibles.
- [ ] Prova les rutes HTTPS configurades i comprova la renovació dels
      certificats TLS.
- [ ] Els panells locals només són accessibles des de la xarxa local.
- [ ] Els clients LAN confien en la CA interna de Caddy i els panells locals
      es carreguen per HTTPS a `:8443` amb validació TLS activa.
- [ ] Els monitors i les notificacions d'Uptime Kuma reflecteixen l'estat real.
- [ ] Si Pokémon Showdown està activat, el subdomini configurat resol a Caddy,
      WebSockets funcionen i el perfil PostgreSQL s'activa només si es volen
      equips compartits.
- [ ] Uptime Kuma té actius i en verd els 18 monitors de
      [monitoratge.md](monitoratge.md), inclosos Homepage, Uptime Kuma,
      `caddy-local` i la ruta pública `/music/`.

## Accés remot i mòbil

- [ ] `ssh homelab` funciona des del portàtil dins la LAN i, amb Tailscale
      actiu, també fora de la LAN.
- [ ] `tmux new -A -s homelab` manté la sessió després de tallar i reconnectar
      la connexió; `tmux ls` la mostra.
- [ ] Si s'ha configurat el control del PC, Wake-on-LAN i cada acció
      `pc-run` permesa s'han provat; el port SSH del PC només accepta connexions
      de la LAN i no està reenviat al router.
- [ ] Els panells i el DNS no són accessibles des del tailnet sense una
      configuració explícita addicional.

## Backups i recuperació

- [ ] El destí de backup està muntat abans d'iniciar restic.
- [ ] L'últim snapshot és llegible i `restic check` no troba errors.
- [ ] Els dumps de bases de dades es creen amb permisos restrictius.
- [ ] La còpia offsite usa un host configurat explícitament i credencials fora
      del repositori.
- [ ] S'ha provat una restauració de fitxers i de cada base de dades.
- [ ] La restauració conserva `/etc/homelab/pc.env` com a `root:root` 600 i
      els logs de Showdown com a `PUID:PGID`; PostgreSQL es recupera des del
      dump només si s'activen els equips compartits.
- [ ] La contrasenya de restic existeix en una còpia segura fora del host.
- [ ] Els marcadors `/var/lib/homelab/backup-status.json` i
      `/var/lib/homelab/offsite-status.json` reflecteixen l'última còpia.

## Pironman 5 i pantalla local

- [ ] El perfil dia/nit (dia 10:00–21:00, nit 21:00–10:00) deixa la caixa i la
      pantalla local enceses de dia i apagades de nit;
      `homelab-pironman-profile.timer` és actiu.
- [ ] De dia els LEDs WS2812 són blau viu fix, ACT encesa i PWR apagada; de nit
      tots apagats.
- [ ] De dia els ventiladors de caixa giren (GPIO6 alt); de nit s'aturen i
      només arrenquen a ≥60 °C fins que baixa de 55 °C. El ventilador de CPU va
      al mínim de dia i s'atura de nit sense emergència.
- [ ] La pantalla local no fa blanking ni suspensió per inactivitat i
      s'apaga/encén amb el perfil (`homelab-display-always-on`).
- [ ] L'OLED mostra les pàgines `mix,disk,clock,services,mascot` i rota cada
      10 s; `homelab-oled-services.service` és actiu i
      `/run/homelab/docker-status.json`, `/run/homelab/monitor-status.json` i
      `/run/homelab/mascot-status.json` són frescos.
- [ ] La pàgina `services` mostra el total de monitors d'Uptime Kuma
      (`18/18` amb tots els monitors en verd), no el total de contenidors.
- [ ] Després d'actualitzar el paquet `pironman5`, s'han tornat a executar els
      scripts `apply-pironman-oled-*.sh`.
- [ ] Si s'ha fet servir la comprovació post-arrencada,
      `/var/log/homelab-postboot-check.log` acaba en `RESULTAT: OK`.

## CI/CD

- [ ] Les proves de les aplicacions i la validació de la infraestructura passen.
- [ ] `repository_dispatch` arriba amb l'aplicació i el SHA esperats.
- [ ] La publicació GHCR genera el mateix tag immutable per a totes les imatges.
- [ ] El job de desplegament s'executa al runner Linux ARM64 i pot llegir els
      paquets privats.
- [ ] El desplegament usa el tag immutable publicat, i els serveis passen els
      healthchecks després del canvi.
- [ ] No hi ha credencials temporals ni tokens persistits al runner.

## Bloc 4 — Música self-hosted (Jellyfin + Finamp)

- [x] Compose valida i Jellyfin arrenca al host ARM64 sense publicar ports.
- [ ] La biblioteca MP3/FLAC es veu a Jellyfin i el bind mount del host és
      només de lectura.
- [ ] El Caddy públic serveix `/music/` amb HTTPS; el base URL de Jellyfin és
      `/music` i el login/streaming/descàrrega funcionen des de fora de la LAN.
- [ ] El panell complet només és accessible per `jellyfin.homelab:8080` des de
      la LAN; la UI web i els endpoints d'administració públics retornen 403.
- [ ] Caddy limita els intents de login i Fail2ban bloqueja intents repetits
      sense afectar els usuaris legítims.
- [x] DNS local resol `jellyfin.homelab` cap a l'adreça LAN configurada.
- [x] Homepage mostra Jellyfin i Uptime Kuma monitoritza `/health`.
- [ ] Un usuari normal no pot administrar, esborrar ni modificar la biblioteca.
- [ ] Finamp a PC/mòbil reprodueix MP3 i FLAC; es comprova reproducció amb
      pantalla apagada a Android i iOS.
- [ ] Una descàrrega offline es reprodueix en mode avió i no modifica els fitxers
      del servidor.
- [ ] Restic inclou `/config`, exclou cache/transcodificacions i no duplica la
      biblioteca del NAS sense haver-ho configurat expressament.
- [ ] S'ha provat restaurar la configuració de Jellyfin i s'ha verificat que
      els usuaris, permisos i biblioteca continuen correctes.
