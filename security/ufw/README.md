# UFW i Docker — nota important

## Regla base

`scripts/apply-ufw.sh` deixa:

- Entrada per defecte: `deny` (també routed).
- Sortida per defecte: `allow`.
- `22/tcp` només des de `LAN_CIDR` per la interfície `LAN_IFACE` (posa
  `SSH_ALLOW_WAN=1` al `.env` si necessites SSH extern, millor amb `ufw limit`).
- `80/tcp`, `443/tcp`, `443/udp` oberts (Caddy).
- `445/tcp` i `2049/tcp` només des de `LAN_CIDR` per `LAN_IFACE` (Samba/NFS).

## Caveat: Docker i iptables

Docker afegeix les seves pròpies regles a la cadena `DOCKER`/`DOCKER-USER` per
publicar els ports declarats a `ports:`. Aquest trànsit pot **saltar-se UFW**.
Per això la configuració del homelab:

1. Només publica `80/443` al contenidor Caddy.
2. Tots els altres serveis són a xarxes Docker internes o `network_mode: host`
   (Samba/NFS, que sí passen per UFW INPUT).

## Defensa addicional opcional (`DOCKER-USER`)

Si vols que, fins i tot amb un `ports:` accidental, Docker només accepti trànsit
d'entrada de 80/443 des de fora i la resta quedi bloquejat, afegeix aquest bloc
a `/etc/ufw/after.rules` **abans** de l'última línia `COMMIT` del bloc `*filter`
(adapta `WAN_IFACE`, p. ex. `end0`), i reinicia UFW:

```text
# BEGIN HOMELAB DOCKER-USER
:DOCKER-USER - [0:0]
-A DOCKER-USER -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
-A DOCKER-USER -i end0 -p tcp -m multiport --dports 80,443 -j RETURN
-A DOCKER-USER -i end0 -j DROP
# END HOMELAB DOCKER-USER
```

Tingues en compte que:

- Els contenidors necessiten sortida (connexió establerta o NEW de dins a fora);
  aquest bloc només filtra el trànsit entrant per la interfície `end0`.
- Si més endavant publiques algun servei que hagi de ser accessible des de la
  LAN però no des de WAN, no n'hi ha prou amb això: caldrà una regla específica
  o no publicar-lo.
- Alternativa coneguda: projecte OSS `ufw-docker` (chaifeng/ufw-docker), que
  gestiona aquesta integració automàticament.
- Després de tocar `after.rules`: `sudo ufw reload` i comprova amb
  `sudo iptables -S DOCKER-USER` i un escàner extern.
