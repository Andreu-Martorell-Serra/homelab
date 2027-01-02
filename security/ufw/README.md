# UFW, Docker i DOCKER-USER

## Regla base

`scripts/apply-ufw.sh` deixa:

- Entrada per defecte: `deny` (també routed).
- Sortida per defecte: `allow`.
- `22/tcp` només des de `LAN_CIDR` per la interfície `LAN_IFACE` (posa
  `SSH_ALLOW_WAN=1` al `.env` si necessites SSH extern, millor amb `ufw limit`).
- `22/tcp` per la interfície `tailscale0` (SSH remot via Tailscale; només
  peers autenticats al tailnet, no obre SSH a Internet). Els panells i el DNS
  continuen restringits a LAN; si s'activa un subnet router o Tailscale Serve,
  cal revisar també `DOCKER-USER` i la política de seguretat.
- `80/tcp`, `443/tcp`, `443/udp` oberts (Caddy públic).
- `53/tcp` i `53/udp` només des de `LAN_CIDR` per `LAN_IFACE` (AdGuard Home).
- `8080/tcp` només des de `LAN_CIDR` per `LAN_IFACE` (redirecció HTTP local).
- `8443/tcp` només des de `LAN_CIDR` per `LAN_IFACE` (HTTPS dels panells locals).

## Ports LAN via caddy-local

`caddy-local` publica `8080/tcp` i `8443/tcp` només a `LAN_IP`. El port
`8080` redirigeix a HTTPS i `8443` serveix els panells `*.homelab` amb la CA
interna de Caddy (AdGuard Home, Uptime Kuma, Homepage, Jellyfin i Barcodes).
`captionit.homelab:8080` redirigeix a la ruta pública HTTPS de CaptionIt. Aquests panells
**no** són al Caddy públic ni al domini DuckDNS; CaptionIt sí que és públic a
`https://example.com/captionit/` amb backend propi.

## Caveat: Docker i iptables

Docker afegeix les seves pròpies regles a la cadena `DOCKER`/`DOCKER-USER` per
publicar els ports declarats a `ports:`. Aquest trànsit pot **saltar-se UFW**.
Per això:

1. Només el Caddy públic publica `80/443` a totes les interfícies.
2. **`caddy-local`** publica `8080/tcp` i `8443/tcp` només a `LAN_IP`.
3. **AdGuard** publica `53/tcp` i `53/udp` només a `LAN_IP` (mai 3000).
   Igualment cal filtrar a `DOCKER-USER` perquè un accés des de WAN a `LAN_IP`
   (si el router reenviés 53, 8080 o 8443, cosa que no s'ha de fer) no passaria per
   UFW.
4. Tots els altres serveis són a xarxes Docker internes. El panell web
   d'AdGuard (3000), Uptime Kuma (3001), Homepage (3000), CaptionIt
(`captionit-api:8080`, `captionit-web:80`; només via Caddy) o PostgreSQL/MySQL
   (3000/3001/5432) no es publiquen mai.

## Regles `DOCKER-USER` del homelab (obligatòries amb AdGuard i caddy-local)

`scripts/apply-docker-user.sh` crea la cadena `HOMELAB-DOCKER-USER` i la
enganxa a dalt de tot de `DOCKER-USER`:

- Permet `53/tcp`, `53/udp`, `8080/tcp` i `8443/tcp` des de `LAN_CIDR` per `LAN_IFACE`
  (retorna a Docker perquè faci el DNAT cap al contenidor).
- Descarta `53/tcp`, `53/udp`, `8080/tcp` i `8443/tcp` que arribin per `LAN_IFACE` de
  qualsevol altre origen (inclòs el trànsit reenviat des de WAN pel router, que
  entra per la mateixa interfície LAN de la Pi). Els bridges Docker no es veuen
  afectats.
- Permet la resta (retorna) per no afectar altres ports publicats (Caddy).

`apply-ufw.sh` l'executa automàticament si Docker ja ha creat `DOCKER-USER`.
Perquè es reapliqui a cada arrencada (les regles iptables no són persistents),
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
# Amb els valors reals de .env, des d'un client LAN:
nslookup "$DOMAIN" "$LAN_IP"
# Des de fora de la LAN / WAN (53/tcp, 53/udp, 8080/tcp i 8443/tcp NO han de respondre):
nc -zv -w 3 <IP_PUBLICA> 53
nc -zv -w 3 <IP_PUBLICA> 8080
nc -zv -w 3 <IP_PUBLICA> 8443
```

Notes:

- El `Fail2ban` `caddy-auth` insereix els bans a `DOCKER-USER` posició 1, per
  sobre del salt a `HOMELAB-DOCKER-USER`; els dos mecanismes conviuen.
- Si més endavant publiques un altre servei amb `ports:`, recorda afegir-hi una
  regla equivalent o no publicar-lo.
- Alternativa coneguda: projecte OSS `ufw-docker` (chaifeng/ufw-docker), que
  gestiona aquesta integració automàticament; aquí no es fa servir perquè
  només calen excepcions molt concretes (53, 8080 i 8443 LAN).
- El router **no** ha de reenviar mai 53, 3000, 3001, 5432, 8080, 8443, etc. des de
  WAN; només 80/tcp, 443/tcp i 443/udp.
- Després de tocar regles: `sudo ufw reload` (si escau) i comprova amb
  `sudo iptables -S DOCKER-USER` i un escàner extern.
