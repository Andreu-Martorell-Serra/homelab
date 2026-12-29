# Pironman 5

Font oficial verificada:

- Repositori: https://github.com/sunfounder/pironman5
- Documentació oficial: https://docs.sunfounder.com/projects/pironman5/en/latest/
- Branch d’instal·lació usada: `v1`

L’enllaç imprès `piroman5.rtfd.io` no és vàlid i no s’ha fet servir.

## Estat verificat

S’ha instal·lat la versió 1.4.3 de la branca `v1` amb l’instal·lador oficial
Sense el dashboard. El servei `pironman5.service` està habilitat i actiu i la
seva configuració viu a `/opt/pironman5/config.json`.

I2C està actiu i `/dev/i2c-1` detecta el dispositiu OLED habitual a `0x3c`.
El servei informa `OLEDAddon service started`. Això confirma detecció/software,
no garantia que el panell físic estigui connectat correctament o que no tingui
un problema de cablejat/connector.

El ventilador PWM de la CPU és gestionat pel govern tèrmic del kernel de
Raspberry Pi OS: la unitat tèrmica és `pwm-fan`, amb estats de 0 a 4; el perfil
n'assegura almenys l'estat 1 durant el dia o una emergència tèrmica. El perfil
dia/nit decideix si el ventilador de la CPU està aturat o cedit al govern
tèrmic, tal com es descriu a continuació.

## Perfil dia/nit

L’horari és local i el mateix per a la caixa i la pantalla de l’host:

- **Dia:** 10:00–21:00.
- **Nit:** 21:00–10:00.

| Element | Dia | Nit |
| --- | --- | --- |
| LEDs WS2812 de la caixa | Blau viu fix (`0a1aff`, brillantor 100, `solid`) | Apagats |
| OLED | Encesa | Apagada |
| Pantalla local (consola/HDMI) | Encesa | Apagada |
| LEDs de placa ACT (verd) / PWR (vermell) | ACT encesa, PWR apagada | Tots dos apagats |
| Ventilador de CPU | Mínim cedit al govern tèrmic del kernel | Aturat |
| Ventiladors de caixa (GPIO6) | En marxa | Aturats, amb emergència tèrmica |

Detalls del comportament:

- **Ventiladors de caixa:** només tenen marxa/aturada (no PWM). El perfil els
  controla directament amb el GPIO6: de dia sempre estan en marxa; de nit
  s’engeguen quan la temperatura arriba a **60 °C** i es mantenen fins que
  baixa de **55 °C** (histèresi, marcador `/run/homelab-pironman-case-fans`).
  Els LEDs RGB no controlables d’aquests ventiladors també s’encenen quan
  giren.
- **Ventilador de CPU:** el pin PWM és el GPIO45. De dia (o en emergència
  tèrmica nocturna) es restaura la funció PWM i s’assegura l’estat tèrmic
  mínim (nivell 1); el govern tèrmic del kernel el pot apujar segons la
  temperatura. De nit, sense emergència, es força sortida alta per aturar-lo.
- **Pironman i GPIO6:** Pironman es configura sempre amb el pin de ventilador
  inactiu `gpio_fan_pin=27` i `gpio_fan_mode=1` perquè no toqui el GPIO6 dels
  ventiladors de caixa. El perfil controla directament el GPIO6 i el PWM de la
  CPU; així s’eviten canvis de pin en calent.
- **Configuració de Pironman:** el perfil només crida `pironman5` si la
  configuració difereix de la desitjada (RGB, OLED, `oled_sleep_timeout=0`,
  `gpio_fan_pin=27`). Després d’un canvi espera 2 s perquè Pironman alliberi
  el GPIO abans de tocar-lo.
- **LEDs de placa:** s’escull el trigger `none` i es fixa la brillantor; de dia
  ACT queda encesa i PWR apagada, i de nit totes dues apagades.

Proves manuals del perfil (sense esperar l’hora o la temperatura real):

```bash
sudo HOMELAB_PIRONMAN_PERIOD=night HOMELAB_PIRONMAN_TEMP_RAW=61000 \
    /usr/local/bin/homelab-pironman-profile
sudo HOMELAB_PIRONMAN_PERIOD=day /usr/local/bin/homelab-pironman-profile
```

Components:

- `scripts/pironman-profile.sh` (instal·lat com a
  `/usr/local/bin/homelab-pironman-profile`)
- `systemd/homelab-pironman-profile.service`
- `systemd/homelab-pironman-profile.timer`

El timer comprova el perfil cada minut i no crida Pironman5 si la configuració
ja coincideix. El servei també es pot executar a mà o en arrencar.

## Pantalla local

La consola local de la Raspberry Pi segueix el mateix horari que la caixa:
s’encén de dia i s’apaga de nit, i no ha d’entrar mai en blanking, DPMS ni
suspensió per inactivitat.

- `scripts/display-always-on.sh` (instal·lat com a
  `/usr/local/bin/homelab-display-always-on`) accepta `on`, `off` o `auto`
  (per defecte `auto`, que decideix segons l’hora). El perfil Pironman el crida
  amb `on`/`off` a cada cicle del timer, de manera que els canvis d’horari
  s’apliquen en un minut com a màxim.
- En `on`: DPMS On als connectors DRM connectats, framebuffer sense blanking i
  `tty1` desemmascarada (`setterm --blank 0 --powerdown 0 --powersave off`).
- En `off`: DPMS Off, framebuffer en blanc i `tty1` forçada a blanc
  (`setterm --blank force`).
- `scripts/display-power.py` (instal·lat com a
  `/usr/local/bin/homelab-display-power`) és l’eina que escriu la propietat
  DPMS On/Off a cada connector connectat de `/dev/dri/card*` amb `libdrm`. Si
  no hi ha cap pantalla connectada no fa res.
- `systemd/homelab-display-always-on.service` executa el script en arrencar.
- `scripts/apply-display-always-on.sh` instal·la els dos scripts i el servei,
  afegeix `consoleblank=0` a `/boot/firmware/cmdline.txt` (amb còpia de
  seguretat), crea `/etc/systemd/logind.conf.d/99-homelab-no-idle.conf` amb
  `IdleAction=ignore` i mascara `sleep.target`, `suspend.target`,
  `hibernate.target`, `hybrid-sleep.target` i `suspend-then-hibernate.target`.
- Si existeix `/etc/X11`, també crea
  `/etc/X11/xorg.conf.d/99-homelab-no-blank.conf` amb els temps de blanking i
  DPMS de X11 a zero.

Reaplicació idempotent: `sudo bash /opt/homelab/scripts/apply-display-always-on.sh`.

## OLED

I2C detecta el panell a `0x3c` i `OLEDAddon` inicia sense error. La revisió
física ha confirmat que el cable havia de recol·locar-se i el panell ara mostra
dades.

Si el panell torna a quedar buit:

1. alimentació i connexió del cable FFC/cable OLED;
2. bloqueig, orientació i clips del connector;
3. que el cable no estigui mig introduït o invertit;
4. que no hi hagi pines doblegades o contaminació a la placa.

Comprovacions sense obrir el panell:

```bash
sudo i2cdetect -y 1
sudo systemctl status pironman5.service --no-pager -l
sudo journalctl -u pironman5.service -n 100 --no-pager
pironman5 -c
```

Una aparició a `0x3c` és bona senyal però no descarta un panell amb una falla
física. Si no apareix a `0x3c`, el problema és probablement cablejat, alimentació
o configuració I2C abans que software Pironman5.

### Pàgines personalitzades i rotació

A més de les pàgines `mix` i `disk` (amb versions millorades), s’instal·len les
pàgines `clock`, `services` i `mascot`. L’ordre habitual a `oled_pages` és
`mix,disk,clock,services,mascot`, amb una rotació automàtica cada **10 s**
(`HOMELAB_OLED_PAGE_INTERVAL=10`). Cada pàgina pot declarar un
`refresh_interval` propi; el moix es refresca a 8 fps (0,125 s) mentre és
visible.

- **`mix`:** IP de la interfície física (ethernet/Wi-Fi, sense bridges),
  CPU %, temperatura i RAM amb barra.
- **`disk`:** fins a 3 discs per pantalla, amb ús/total, percentatge i barra;
  si n’hi ha més, va rotant.
- **`clock`:** hora i data en català.
- **`services`:** monitors publicats a la status page d’Uptime Kuma en marxa
  sobre el total (p. ex. `16/16`), i quants n’hi ha caiguts, pendents o en
  manteniment.
- **`mascot`:** el moix animat i reactiu segons l’estat de la màquina. Els
  estats principals, per ordre de prioritat, són: arrencant (primers 75 s),
  sense dades, servei caigut, còpia local fallida (persisteix fins al pròxim
  èxit), calor crítica (≥70 °C, surt per sota de 65 °C), disc crític (≥95 % o
  menys del 5 % lliure, surt per sota de 92 %), calor (≥60 °C, surt per sota
  de 55 °C), disc alt (≥85 %, surt per sota de 82 %), servei no saludable,
  còpies en curs, PC inaccessible (avís de 5 min), sense xarxa, CPU alta
  (≥85 % durant 10 s, surt per sota del 70 % durant 5 s), activitat
  sostinguda dels serveis, còpia acabada fa poc (15 s) i tot OK.

Instal·lació i reaplicació (després d’una actualització del paquet `pironman5`
cal tornar-los a executar perquè sobreescriu els fitxers pedaçats):

```bash
sudo bash /opt/homelab/scripts/apply-pironman-oled-autorotate.sh
sudo bash /opt/homelab/scripts/apply-pironman-oled-custom-pages.sh
```

- **`apply-pironman-oled-autorotate.sh`** pedaça el bucle OLED de Pironman per
  afegir la rotació automàtica de pàgines i el refresc per pàgina, i instal·la
  el drop-in `systemd/pironman5.service.d/10-homelab-oled-autorotate.conf` a
  `/etc/systemd/system/pironman5.service.d/`. Si el drop-in canvia, recarrega
  systemd, i reinicia `pironman5.service` si està actiu perquè carregui els
  pedaços i l'interval.
- **`apply-pironman-oled-custom-pages.sh`** copia `scripts/pironman-oled-pages/`
  a les pàgines d’OLED de Pironman, registra `clock`, `services` i `mascot` a
  `pages/__init__.py` i als peripherals del mòdul OLED, afegeix `mascot` al
  final de `oled_pages` (sense tocar la resta de configuració), i instal·la i
  reinicia el servei `homelab-oled-services`. La resta de pàgines
  personalitzades han de ser a `oled_pages` perquè es mostrin.

### Estat dels serveis i de les còpies

`scripts/homelab-oled-services.py` (instal·lat com a
`/usr/local/bin/homelab-oled-services` pel servei
`systemd/homelab-oled-services.service`) s’executa com a root per poder llegir
el socket de Docker i els marcadors de còpia, i escriu cada 2 s fitxers
llegibles per l’usuari `pironman5` a `/run/homelab/`:

- `/run/homelab/docker-status.json`: `running`, `total`, `down`, `unhealthy` i
  `updated` dels contenidors del projecte `homelab`. Els serveis esperats
  s’obtenen de `docker compose ... config --services` i es refresquen cada
  300 s. El moix continua fent servir aquest fitxer per detectar contenidors
  caiguts o no saludables.
- `/run/homelab/monitor-status.json`: `up`, `total`, `down`, `pending`,
  `maintenance` i `updated` dels monitors actius de la status page pública
  d’Uptime Kuma (slug `homelab` per defecte). Es llegeix en mode només lectura
  de `/srv/homelab/uptime-kuma/kuma.db`; es pot canviar amb `UPTIME_KUMA_DB` i
  `UPTIME_KUMA_STATUS_SLUG`. Els estats 0 (caigut), 1 (amunt), 2 (pendent) i
  3 (manteniment) es tradueixen a la pàgina `services` de l’OLED.
- `/run/homelab/mascot-status.json`: `updated`, `activity`, mètriques
  (`container_cpu`, `network_bps`, `disk_bps`), i l’estat dels marcadors
  `backup` i `offsite`. L’activitat es considera sostinguda quan durant 5 s es
  supera un dels llindars (CPU dels contenidors ≥15 % d’un nucli, xarxa
  ≥2 MiB/s o disc ≥5 MiB/s) i es neteja al cap de 4 s per sota.

Els marcadors de còpia són a `/var/lib/homelab/backup-status.json` i
`/var/lib/homelab/offsite-status.json` i els escriuen `backup.sh` i
`sync-offsite.sh` amb `scripts/homelab-backup-marker.sh`. Si un marcador queda
en estat `running` d’abans de l’arrencada actual (tall de llum o reinici
forçat), el servei el tracta com a `failed`. Consulta
[backup-restore.md](backup-restore.md) per als estats.

## Comprovació única després d’arrencar

`scripts/postboot-check.sh` i `systemd/homelab-postboot-check.service` són una
comprovació opcional d’un sol ús després d’un reinici programat:

```bash
sudo install -m 755 /opt/homelab/scripts/postboot-check.sh \
    /usr/local/bin/homelab-postboot-check
sudo install -m 644 /opt/homelab/systemd/homelab-postboot-check.service \
    /etc/systemd/system/homelab-postboot-check.service
sudo systemctl daemon-reload
sudo systemctl enable homelab-postboot-check.service
sudo touch /etc/homelab-postboot-check.pending
sudo reboot
# després de l'arrencada:
sudo cat /var/log/homelab-postboot-check.log
```

El servei només s’activa si existeix `/etc/homelab-postboot-check.pending`,
espera 45 s i comprova l’estat de systemd, unitats crítiques i fallides,
configuració de Pironman (RGB blau viu fix), pàgines OLED i fitxers d’estat,
temperatura, ventiladors, GPIO6/45 i LEDs de placa, i el resultat de l’última
execució del perfil. Escriu el resultat a `/var/log/homelab-postboot-check.log`,
esborra el fitxer `.pending` i es deshabilita tot sol; no és un timer permanent.
