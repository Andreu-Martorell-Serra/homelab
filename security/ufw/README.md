# UFW, Docker i DOCKER-USER

## Regla base

`scripts/apply-ufw.sh` deixa:

- Entrada per defecte: `deny` (també routed).
- Sortida per defecte: `allow`.
- `22/tcp` només des de `LAN_CIDR` per la interfície `LAN_IFACE` (posa
  `SSH_ALLOW_WAN=1` al `.env` si necessites SSH extern, millor amb `ufw limit`).
- `80/tcp`, `443/tcp`, `443/udp` oberts (Caddy).
- `445/tcp` i `2049/tcp` només des de `LAN_CIDR` per `LAN_IFACE` (Samba/NFS).
- `53/tcp` i `53/udp` només des de `LAN_CIDR` per `LAN_IFACE` (AdGuard Home).

## Caveat: Docker i iptables

Docker afegeix les seves pròpies regles a la cadena `DOCKER`/`DOCKER-USER` per
publicar els ports declarats a `ports:`. Aquest trànsit pot **saltar-se UFW**.
Per això:

1. Només Caddy publica `80/443` a totes les interfícies.
2. **AdGuard** publica `53/tcp` i `53/udp` només a `LAN_IP` (mai 3000), però
   igualment cal filtrar a `DOCKER-USER` perquè un accés desde WAN a `LAN_IP`
   (si el router reenviés 53, cosa que no s'ha de fer) no passaria per UFW.
3. Tots els altres serveis són a xarxes Docker internes o `network_mode: host`
   (Samba/NFS, que sí passen per UFW INPUT). El panell web d'AdGuard (3000),
   Uptime Kuma (3001), Homepage (3000) i CaptionIt (3000/3001/5432) no es
   publiquen mai.

## Regles `DOCKER-USER` del homelab (obligatòries amb AdGuard bridge)

`scripts/apply-docker-user.sh` crea la cadena `HOMELAB-DOCKER-USER` i la
enganxa a dalt de tot de `DOCKER-USER`:

- Permet `53/tcp` i `53/udp` des de `LAN_CIDR` per `LAN_IFACE` (retorna a
  Docker perquè faci el DNAT cap al contenidor).
- Descarta `53/tcp` i `53/udp` que arribin per `LAN_IFACE` de qualsevol altra
  origen (p. ex. trànsit reenviat des de WAN).
- Permet la resta (retorna) per no afectar altres ports publicats (Caddy).

`apply-ufw.sh` l'executa automàticament si Docker ja ha creat `DOCKER-USER`.
Perquè es reaplici a cada arrencada (les regles iptables no són persistents),
copia i habilita el servei systemd:

```bash
sudo cp /opt/homelab/systemd/homelab-firewall.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now homelab-firewall.service
```

Comprovacions:

```bash
sudo iptables -S DOCKER-USER
sudo iptables -S HOMELAB-DOCKER-USER
# Des d'un client LAN (ha de resoldre):
nslookup example.com 192.0.2.10
# Des de fora de la LAN / WAN (53/tcp i 53/udp NO han de respondre):
nc -zv -w 3 <IP_PUBLICA> 53
```

Notes:

- El `Fail2ban` `caddy-auth` insereix els bans a `DOCKER-USER` posició 1, per
  sobre del salt a `HOMELAB-DOCKER-USER`; els dos mecanismes conviuen.
- Si més endavant publiques un altre servei amb `ports:`, recorda afegir-hi una
  regla equivalent o no publicar-lo.
- Alternativa coneguda: projecte OSS `ufw-docker` (chaifeng/ufw-docker), que
  gestiona aquesta integració automàticament; aquí no es fa servir perquè
  només cal una excepció molt concreta (53 LAN).
- El router **no** ha de reenviar mai 53, 445, 2049, 3000, 3001, 5432, 8080,
  etc. des de WAN; només 80/tcp, 443/tcp i 443/udp.
- Després de tocar regles: `sudo ufw reload` (si escau) i comprova amb
  `sudo iptables -S DOCKER-USER` i un escàner extern.
