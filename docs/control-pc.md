# Control del PC des de la Pi

Els scripts `scripts/pc-wake` i `scripts/pc-run` permeten despertar i executar
un conjunt tancat d'accions en un PC Windows de la xarxa local. No publiquen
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
       User <USUARI_LIMITAT>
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

## Accions disponibles

```bash
sudo /opt/homelab/scripts/pc-wake
sudo /opt/homelab/scripts/pc-run status
sudo /opt/homelab/scripts/pc-run backup-status
sudo /opt/homelab/scripts/pc-run wake-only
sudo /opt/homelab/scripts/pc-run resume
sudo /opt/homelab/scripts/pc-run sleep
sudo /opt/homelab/scripts/pc-run shutdown
sudo /opt/homelab/scripts/pc-run exec backup-share-status
sudo /opt/homelab/scripts/pc-run exec disk-status
sudo /opt/homelab/scripts/pc-run exec os-version
```

`status`, `backup-status`, `sleep` i `shutdown` són comandes PowerShell
definides dins de l'script. `exec` només accepta els noms fixos
`backup-share-status`, `disk-status` i `os-version`; no accepta ordres,
arguments ni cadenes aportades per l'usuari. `wake-only` i `resume` només
desperten el PC. L'apagada es programa amb un retard perquè es pugui cancel·lar
des del PC; la suspensió depèn de la configuració d'energia de Windows.

La skill Copilot del repositori, `.github/skills/control-pc/SKILL.md`, només
invoca `pc-wake` i `pc-run` per `ssh homelab`. No hi ha cap servidor MCP ni
execució de shell arbitrària. Revisa les accions disponibles abans d'afegir
cap operació nova i mantén el tallafocs del PC limitat a la LAN.
