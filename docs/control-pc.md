# Control del PC des de la Pi

Els scripts `scripts/pc-wake` i `scripts/pc-run` permeten despertar, executar
un conjunt tancat d'accions i obrir una sessió SSH interactiva en un PC Windows
de la xarxa local. No publiquen
cap servei ni creen una connexió entrant al PC des d'Internet. La Pi inicia
una connexió SSH sortint només després de comprovar que `PC_HOST` resol a
adreces privades.

## Preparar el PC

1. Activa Wake-on-LAN al firmware i a l'adaptador de xarxa. Perquè WoL
   funcioni amb el PC apagat, comprova també el comportament de la targeta en
   estat S5 i desactiva l'estalvi d'energia que talli l'alimentació.
2. Instal·la i activa OpenSSH Server a Windows amb el compte de control que
   triïs. Configura l'autenticació amb clau pública i comprova que la Pi pot
   verificar la clau d'amfitrió.
3. Limita la regla del tallafocs de Windows del port SSH a la IP LAN de la Pi
   o a una regla equivalent que només permeti aquest origen. No creïs cap
   reenviament del port SSH al router.
4. A l'usuari amb què s'executaran els scripts a la Pi (normalment `root`, ja
   que la configuració queda a `/etc/homelab`), configura un alias a
   `~/.ssh/config`. La clau privada i `known_hosts` són locals i no es
   versionen:

   ```text
   Host pc-lan
       HostName <PC_HOST>
       User <USUARI_WINDOWS>
       Port <PC_PORT>
       IdentityFile <RUTA_CLAU_PRIVADA>
       IdentitiesOnly yes
       StrictHostKeyChecking yes
   ```

   `pc-run` fixa `HostName` a `PC_HOST`, el port a `PC_PORT` i desactiva
   forwarding i ordres proxy. L'alias només aporta les credencials SSH.

## Configurar la Pi

El bootstrap copia `scripts/pc.env.example` a `/etc/homelab/pc.env` si encara
no existeix, sense sobreescriure una configuració existent. Edita el fitxer
local i posa-hi els valors reals; no els copiïs al repositori:

```bash
sudoedit /etc/homelab/pc.env
sudo chmod 600 /etc/homelab/pc.env
```

- `PC_MAC`: adreça MAC de la interfície del PC que rep WoL.
- `PC_HOST`: nom o adreça de LAN del PC; ha de resoldre només a adreces
  privades.
- `PC_PORT`: port SSH del PC.
- `PC_SSH_ALIAS`: alias `pc-lan` de `~/.ssh/config` per a l'autenticació.
- `PC_RUN_LOG`: ruta absoluta del registre local de les accions.

Cal tenir `python3` a la Pi. `pc-wake` és idempotent: si el port configurat ja
respon, no envia cap paquet; altrament envia el paquet màgic i espera fins a
110 segons, comprovant periòdicament si el servei SSH està disponible. Usa
`wakeonlan` si està instal·lat i, si no, envia el paquet amb la biblioteca
estàndard de Python.

## Estat operatiu

La reserva DHCP del PC i Wake-on-LAN al firmware i a Windows consten com a
configurats: ErP està desactivat; a Windows, l'adaptador Realtek 2.5 GbE té
Magic Packet activat i la coincidència de patrons desactivada. No s'hi
documenten la MAC ni l'adreça reservada.

A la Pi, `/etc/homelab/pc.env` té permisos `600`, les variables passen les
validacions i `PC_HOST` resol a una adreça privada. L'àlies `pc-lan` és a
`/root/.ssh/config`, amb la clau privada fora de Git; la clau pública està
instal·lada al perfil Windows i la clau d'amfitrió està verificada a
`known_hosts`. Windows OpenSSH Server està actiu i configurat per iniciar-se
automàticament. `pc-wake` ha retornat codi `0` quan el port SSH ja responia,
però això no prova que WoL desperti el PC des de S5.

La regla d'entrada del tallafocs de Windows està limitada a l'origen de la Pi.
L'autenticació per clau pública ja funciona: `C:\Users\Andreu\.ssh` i
`authorized_keys` tenen accés complet només per a `Andreu` i `SYSTEM` (a
l'OpenSSH de Windows cal que `SYSTEM` figuri a l'ACL) i `pc-run status` retorna
l'estat del PC sense contrasenya. La prova de WoL des de S5 encara està
pendent.

## Accions disponibles

```bash
sudo /opt/homelab/scripts/pc-wake
sudo /opt/homelab/scripts/pc-run status
sudo /opt/homelab/scripts/pc-run backup-status
sudo /opt/homelab/scripts/pc-run wake-only
sudo /opt/homelab/scripts/pc-run resume
sudo /opt/homelab/scripts/pc-run sleep
sudo /opt/homelab/scripts/pc-run shutdown
sudo /opt/homelab/scripts/pc-run reboot
sudo /opt/homelab/scripts/pc-run connect
sudo /opt/homelab/scripts/pc-run setup
sudo /opt/homelab/scripts/pc-run exec backup-share-status
sudo /opt/homelab/scripts/pc-run exec disk-status
sudo /opt/homelab/scripts/pc-run exec os-version
```

`status`, `backup-status`, `sleep` i `shutdown` són comandes PowerShell
definides dins de l'script. `exec` només accepta els noms fixos
`backup-share-status`, `disk-status` i `os-version`; no accepta ordres,
arguments ni cadenes aportades per l'usuari. `wake-only` i `resume` només
desperten el PC. `reboot` programa un reinici. L'apagada i el reinici es
programen amb un retard perquè es puguin cancel·lar des del PC; la suspensió
depèn de la configuració d'energia de Windows.

El bootstrap instal·la les ordres `pc-on`, `pc-off`, `pc-reboot`, `pc-status`,
`pc-ssh`, `pc-connect`, `pc-setup` i `pc-help` a `/usr/local/bin`. `pc-on`
desperta el PC, `pc-off` i `pc-reboot` criden accions fixes de `pc-run`,
`pc-status` comprova l'estat, `pc-ssh` fa la mateixa comprovació SSH sense
obrir una shell interactiva, `pc-connect` obre una sessió SSH interactiva només
si el PC ja està en marxa (no envia cap paquet WoL) i `pc-setup` desperta el PC
amb WoL i després obre la sessió SSH interactiva amb el compte Windows
configurat. `pc-help` mostra el resum. En un shell nou, `pc-` seguit de Tab
dues vegades mostra les ordres disponibles.

```bash
pc-on
pc-off
pc-reboot
pc-status
pc-ssh
pc-connect
pc-setup
pc-help
```

Si el PC està apagat, `pc-connect` acaba amb error i un missatge que indica de
fer servir `pc-setup`. Tant `connect`/`pc-connect` com `setup`/`pc-setup` fan
servir les mateixes opcions de connexió que la resta d'accions (`PC_HOST`
privat, clau pública, verificació de clau d'amfitrió, sense forwarding) i no
accepten ordres ni paràmetres. Obren una shell completa amb el compte Windows
de l'alias `PC_SSH_ALIAS`, que si és administrador té control total del PC:
feu-les servir només des de la Pi i manteniu el tallafocs del PC limitat a
l'origen de la Pi. `pc-off`, `pc-reboot`, `pc-connect` i `pc-setup` s'han
d'executar només quan l'usuari ho demani explícitament. `pc-ssh` no accepta
ordres ni obre una sessió interactiva.

La skill Copilot del repositori, `.github/skills/control-pc/SKILL.md`, només
invoca `pc-wake` i `pc-run` per `ssh homelab`. No hi ha cap servidor MCP ni
execució de shell arbitrària. Revisa les accions disponibles abans d'afegir
cap operació nova i mantén el tallafocs del PC limitat a la LAN.
