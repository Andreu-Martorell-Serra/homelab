# Accés remot, Tailscale i tmux

Aquesta guia cobreix com connectar-se a la Raspberry Pi des del portàtil i
des del mòbil sense exposar SSH, DNS ni els panells d'administració a
Internet. Els valors entre claudàtors són placeholders.

## 1. Accés dins la LAN

Des de la mateixa xarxa local, el portàtil pot tenir un alias a
`~/.ssh/config` apuntant a `LAN_IP`:

```text
Host homelab
    HostName <LAN_IP>
    User <usuari>
```

Comprova la connexió i els panells locals:

```bash
ssh homelab 'hostname && uptime'
```

- Homepage: `https://home.homelab:8443`
- Uptime Kuma: `https://uptime.homelab:8443`
- AdGuard Home: `https://adguard.homelab:8443`
- Jellyfin (interfície completa): `https://jellyfin.homelab:8443`

Aquests noms els resol AdGuard Home cap a `LAN_IP` i els serveix
`caddy-local`. El port 8080 només redirigeix a HTTPS pel 8443. La CA interna
de Caddy no és reconeguda automàticament pels dispositius: exporta el certificat
arrel públic amb `docker cp homelab-caddy-local:/data/caddy/pki/authorities/local/root.crt ./homelab-caddy-root.crt`,
transfereix-lo de manera segura i instal·la'l com a CA de confiança al
dispositiu. No copiïs la clau privada de la CA ni desactivis la validació TLS.
Abans d'importar-lo, compara'n l'empremta SHA-256 amb la que mostra
`ssh homelab 'sudo openssl x509 -in /srv/homelab/caddy-local/data/caddy/pki/authorities/local/root.crt -noout -fingerprint -sha256'`.
A Windows, importa'l al magatzem de l'usuari actual amb
`certutil.exe -user -addstore Root <fitxer-root.crt>` i torna a obrir el
navegador. Això evita confiar en certificats diferents dels emesos per la CA
local verificada.
No s'han de reenviar al router els ports `22`, `53`, `8080` ni `8443`. El port
`22` només s'obre a la LAN (`LAN_CIDR`) i, si s'instal·la Tailscale, per la
interfície `tailscale0`.

Els panells no ofereixen MFA a través d'aquest proxy: Homepage i Uptime Kuma
tenen Basic Auth addicional, mentre AdGuard Home i Jellyfin gestionen el seu
propi login. L'accés administratiu queda limitat per binding a `LAN_IP`, UFW,
`DOCKER-USER` i l'absència de reenviament al router; tracta la LAN com a xarxa
de confiança i no donis accés a dispositius no fiables.

## 2. Tailscale (accés remot)

Tailscale crea una xarxa privada xifrada entre els dispositius autenticats
amb el mateix compte. A la Pi només cal exposar-hi SSH; la resta de serveis
continuen a la LAN.

### Instal·lar i autenticar el node

L'script del repositori instal·la el paquet oficial, activa `tailscaled` i
afegeix la regla UFW d'SSH per `tailscale0`:

```bash
sudo bash scripts/setup-tailscale.sh
sudo tailscale up --hostname=<nom-tailnet>
```

`tailscale up` mostra una URL d'autenticació: obre-la al navegador, inicia
sessió amb el compte de Tailscale i autoritza el node. No desis cap auth key
ni cap token al repositori; si en fas servir una, guarda-la fora del repo.

Comprova l'estat:

```bash
tailscale status
sudo ufw status verbose
```

`ufw status verbose` ha de mostrar `22/tcp on tailscale0 ... # SSH Tailscale`.
Per defecte no s'activa cap subnet router ni exit node: el tailnet només pot
arribar a la IP de Tailscale de la Pi (SSH), no a `LAN_IP`, al DNS ni als
panells.

### Configurar els clients

- **Portàtil**: instal·la l'aplicació de Tailscale, inicia sessió amb el
  mateix compte i comprova que la Pi surt a `tailscale status`. Després
  connecta amb `ssh <usuari>@<IP-Tailscale>` o amb el nom MagicDNS
  `ssh <usuari>@<nom-tailnet>`.
- **Mòbil**: instal·la l'aplicació de Tailscale i un client SSH. Activa
  Tailscale i connecta a la mateixa `<IP-Tailscale>` o `<nom-tailnet>` amb
  l'usuari administrador i la clau SSH.

### Seguretat

- Activa l'autenticació en dos factors al compte de Tailscale i revisa
  periòdicament dispositius i ACL a la consola de Tailscale.
- No publiquis el port `22`, `53`, `8080` ni `8443` al router. Tailscale només obre
  SSH per `tailscale0`; els panells i el DNS continuen sent només LAN.
- Si algun dia cal accedir als panells locals per Tailscale, fes-ho de manera
  explícita amb Tailscale Serve o un subnet router, revisant UFW,
  `DOCKER-USER` i [publicacio-i-acces.md](publicacio-i-acces.md).
- L'estat de Tailscale (`/var/lib/tailscale`) és local; si es reinstal·la la
  Pi, cal autenticar el node de nou.

## 3. tmux per a connexions mòbils

La connexió d'un mòbil pot canviar de Wi-Fi a dades mòbils i tallar-se. Amb
`tmux`, la sessió continua a la Pi i s'hi pots tornar a enganxar:

```bash
sudo apt-get update
sudo apt-get install -y tmux
tmux new -A -s homelab
```

`new -A` crea la sessió `homelab` si no existeix o s'hi enganxa si ja existeix.
Dins de tmux:

- `Ctrl-b` seguit de `d`: desenganxa la sessió i torna a la shell local.
- `tmux ls`: llista les sessions.
- `tmux attach -t homelab`: s'enganxa a la sessió existent.
- `tmux kill-session -t homelab`: tanca la sessió quan ja no calgui.

## 4. Comprovacions ràpides

```bash
# Des del portàtil, dins la LAN o connectat a Tailscale:
ssh homelab 'hostname && uptime'
ssh homelab 'tmux ls'
ssh homelab 'tailscale status | head'
```

Si `ssh homelab` deixa de respondre fora de la LAN, comprova que Tailscale
està actiu al portàtil/mòbil i que la regla `SSH Tailscale` apareix a
`sudo ufw status verbose` de la Pi.

Per controlar un PC Windows de la LAN amb Wake-on-LAN i operacions allowlisted,
consulta [control-pc.md](control-pc.md).
