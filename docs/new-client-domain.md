# Alta d'un nou domini de client (o d'un projecte nou)

Objectiu: publicar un servei nou amb el seu propi domini, TLS automàtic,
certificat Let's Encrypt i aïllament respecte de la resta.

## 1. Requisits previs

- El client (o tu) ha creat el registre DNS del seu domini:
  - `A @ <IP pública>` i opcionalment `A www <IP pública>`, o
  - `CNAME www <el-teu-ddns>` / `A` cap a la IP pública.
- Els dominis de clients es gestionen al panell del proveïdor corresponent; per
  a SerraSport (només si el client aprova l'app) cal un domini propi contractat
  a IONOS o Hostinger, no un subdomini del teu domini principal.
- El domini apunta a la IP pública correcta: `dig +short client.com` ha de
  retornar la teva IP pública. Cal esperar la propagació del TTL.
- Els ports 80/443 del router ja arriben a Caddy (fase 4).
- Tens un contenidor/servei que escolta en una xarxa Docker compartida amb
  Caddy (`edge`), sense publicar ports a l'host.

## 2. Crear el servei del client (contenidor separat)

Copia una plantilla de `compose/templates/` a `compose/apps/<client>.yml`.
Exemple amb Apache/PHP:

```yaml
services:
  apache-client:
    image: php:8.3-apache-bookworm
    container_name: homelab-client-web
    profiles: ["clients"]
    restart: unless-stopped
    networks:
      - edge
      - client_backend
    volumes:
      - ${HOMELAB_DIR}/images/apache/apache-hardening.conf:/etc/apache2/conf-enabled/zz-homelab.conf:ro
      - ${HOMELAB_DIR}/images/apache/php.ini:/usr/local/etc/php/conf.d/99-homelab.ini:ro
      - /opt/apps/client-web:/var/www/html:ro
    cap_drop: [ALL]
    cap_add: [NET_BIND_SERVICE, CHOWN, SETUID, SETGID, DAC_OVERRIDE]
    security_opt: ["no-new-privileges:true"]
    read_only: true
    tmpfs:
      - /tmp
      - /var/run/apache2
      - /var/lock/apache2
    mem_limit: 256m
    pids_limit: 128
```

- Afegeix la xarxa interna `client_backend` (i `internal: true`) a
  `compose.yaml`, i el servei a la llista `include:`.
- Si el client necessita BD, posa la BD només a `client_backend`, mai a `edge`.
- No afegeixis `ports:` ni reutilitzis contenidors d'un altre client.
- Per activar-lo: `docker compose --profile clients up -d apache-client` o
  afegeix `clients` a `COMPOSE_PROFILES`.

## 3. Crear el bloc de Caddy

Crea `proxy/sites/60-client-<nom>.caddy`:

```caddyfile
# Client <nom> — DNS del client apunta a la IP pública/DDNS
client.com, www.client.com {
	import security_headers
	import log_common
	encode zstd gzip
	reverse_proxy apache-client:80
}
```

- Si és un backend Java/Tomcat: `reverse_proxy tomcat-client:8080`.
- Si necessites capçaleres o límit de cos, afegeix-les dins del bloc. Per a
  streams SSE/WebSocket sense comprimir, treu `encode zstd gzip` d'aquest lloc.
- No cal tocar el `Caddyfile` global: s'importa automàticament
  `sites/*.caddy` (només fitxers `.caddy`, no `.example`/`.disabled`).

## 4. Validar i recarregar Caddy

```bash
cd /opt/homelab
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile
docker compose logs --tail=50 caddy
```

Caddy demanarà el certificat per HTTP-01. Si el DNS encara no apunta bé, Caddy
reintentarà periòdicament; revisa els logs.

## 5. Verificar

```bash
curl -I http://client.com                    # 308 cap a https
curl -Iv https://client.com                  # cadena de certificat vàlida
echo | openssl s_client -servername client.com -connect client.com:443 2>/dev/null | openssl x509 -noout -subject -dates
```

- Comprova el certificat (emissor Let's Encrypt, dates, SNI correcte).
- Accedeix des del navegador i revisa `/var/log/caddy/access.log`.
- Si el client té login, comprova que Fail2ban veu els 401/403 (ajusta el filtre si
  el path de login no és `/api/login`).
- Comprova que el contenidor no publica ports: `docker compose ps` (columna
  PORTS buida) i `ss -lntp` a l'host.

## 6. Baixa / retirada

1. Esborra o renombra el fitxer `.caddy` a `.disabled`.
2. Valida i recarrega Caddy.
3. `docker compose rm -sf apache-client`; esborra el servei del compose i la
   xarxa si ja no cal.
4. Els certificats antics es poden quedar a `${STATE_DIR}/caddy/data` sense
   afectar res.

## Nota sobre wildcard

La configuració base fa servir HTTP-01 per hostname. Si un client necessita
`*.client.com` o no pot obrir el port 80, caldrà DNS-01 amb un Caddy construït
amb el mòdul DNS del proveïdor i el token DNS corresponent; no és part de la
base gratuïta per defecte.
