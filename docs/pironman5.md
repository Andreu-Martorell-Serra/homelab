# Pironman 5

Font oficial verificada:

- Repositori: https://github.com/sunfounder/pironman5
- Documentació oficial: https://docs.sunfounder.com/projects/pironman5/en/latest/
- Branch d’instal·lació usada: `v1`

L’enllaç imprès `piroman5.rtfd.io` no és vàlid i no s’ha fet servir.

## Estat verificat

S’ha instal·lat la versió 1.4.3 de la branca `v1` amb l’instal·lador oficial
Sense el dashboard. El servei `pironman5.service` està habilitat i actiu.

I2C està actiu i `/dev/i2c-1` detecta el dispositiu OLED habitual a `0x3c`.
El servei informa `OLEDAddon service started`. Això confirma detecció/software,
no garantia que el panell físic estigui connectat correctament o que no tingui
un problema de cablejat/connector.

El ventilador PWM és gestionat pel govern tèrmic del kernel de Raspberry Pi OS:
la unitat tèrmica és `pwm-fan`, amb estat actual 0 i màxim 4 a temperatures
baixes. Pironman5 detecta PWM i sincronitza altres ventiladors; aturada a baixa
temperatura és compatible amb aquest comportament normal.

## Perfil dia/nit

El perfil local usa:

- Nit: 21:00–09:00.
- Dia: 09:00–21:00.
- Mínim nocturn: mode fan 4 («Quiet») i LEDs desactivats.
- Límite segur: 65 °C.
- Per sobre o igual a 65 °C: mode fan 1 («Performance») i govern tèrmic PWM
  del kernel segueix sent autoritari.
- LEDs nocturns: apagats fins que baixa de 65 °C; per sota del límit es restaura
  el perfil nocturn.

Els components estan a:

- `scripts/pironman-profile.sh`
- `systemd/homelab-pironman-profile.service`
- `systemd/homelab-pironman-profile.timer`

El timer comprova el perfil cada minut i no crida Pironman5 si la configuració
ja coincideix.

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
