# Homelab

Infraestructura autocontinguda per desplegar serveis personals amb Docker
Compose, pensada per a un host ARM64 com una Raspberry Pi. El repositori conté
plantilles i codi: no inclou cap adreça de desplegament real, dades del NAS ni
credencials.

> Les adreces d'exemple dels documents fan servir rangs reservats per a
> documentació. Substitueix-les pels valors de la teva xarxa abans d'aplicar
> cap configuració. La visibilitat d'aquest repositori es gestiona a GitHub i
> no es canvia des d'aquest projecte.

## Serveis

| Servei | Tecnologia | Descripció |
| --- | --- | --- |
| Caddy | Caddy + mòdul de rate limit | Proxy invers i TLS per als serveis publicats |
| FileBrowser | FileBrowser | Accés autenticat als fitxers seleccionats del NAS |
| Barcodes | Aplicació pròpia | Generació i lectura de codis |
| DRAWINGS | Spring Boot + MySQL | Dibuix col·laboratiu amb persistència |
| CaptionIt | Java/Spring Boot + PostgreSQL i frontend web | Joc web amb API i SSE autenticats |
| Jellyfin + Finamp | Jellyfin + clients Finamp | Música self-hosted; servei opcional del perfil `music` |
| Pokémon Showdown | Node.js + PostgreSQL opcional | Servidor de batalles i emmagatzematge opcional d'equips |
| AdGuard Home | AdGuard Home | DNS i filtratge per a la xarxa local |
| Uptime Kuma | Uptime Kuma | Monitoratge dels serveis |
| Homepage | Homepage | Panell d'estat i accessos |

Jellyfin és opcional i no s'inicia per defecte. La biblioteca de música es
munta en només lectura; el Caddy públic la publica sota `/music/` i el Caddy
local ofereix la interfície web completa a `jellyfin.homelab:8080`; la UI web
pública queda bloquejada i l'accés remot és per a clients com Finamp. Consulta
[docs/music-self-hosted.md](docs/music-self-hosted.md) i marca el checklist
només després de validar-ho a la Pi i als clients reals.

Els serveis opcionals Apache/PHP i Tomcat són plantilles i no s'inicien per
defecte. Les bases de dades no publiquen ports a l'host.

Pokémon Showdown és opcional (`--profile showdown`), usa una revisió fixa del
servidor oficial i es publica a `SHOWDOWN_DOMAIN` mitjançant Caddy. El perfil
`showdown-postgres` activa opcionalment la base de dades per als equips
compartits. Consulta [docs/install.md](docs/install.md) i
[docs/architecture.md](docs/architecture.md).

## Requisits

- Host Linux ARM64 (o una màquina Linux equivalent per a proves).
- Docker Engine amb el connector `docker compose`.
- `.env` local, creat a partir de [.env.example](.env.example) i configurat
  abans d'iniciar els serveis.
- Secrets operatius fora del repositori, en fitxers amb permisos restrictius.

## Inici ràpid

```bash
cp .env.example .env
chmod 600 .env
# Edita .env: especialment xarxa, domini, rutes i contrasenyes úniques.
docker compose config --quiet
sudo bash scripts/bootstrap-host.sh
docker compose --profile apps up -d --build
```

Per activar també DNS i monitoratge, defineix `COMPOSE_PROFILES=apps,monitoring`
a `.env`. Consulta [docs/install.md](docs/install.md) per a la instal·lació
completa i [docs/architecture.md](docs/architecture.md) per a les decisions
d'arquitectura.

Per controlar un PC de la LAN amb accions allowlisted, configura
[docs/control-pc.md](docs/control-pc.md); els valors locals viuen a
`/etc/homelab/pc.env`.

## CI/CD

El workflow
[`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) valida Compose i
els scripts, construeix imatges Linux/ARM64 i, quan rep
`repository_dispatch` amb l'esdeveniment `homelab-app-push`, les publica a
GHCR després de fixar les revisions de totes les aplicacions a SHA. Genera un
tag immutable únic per execució i desplega aquest mateix tag al runner ARM64.
L'autenticació de lectura a GHCR durant el desplegament utilitza un
`GITHUB_TOKEN` de durada limitada i es desa només en una configuració Docker
temporal.

Per habilitar el flux:

1. Configura `HOMELAB_DISPATCH_TOKEN` com a secret als repositoris de les
   aplicacions que envien els esdeveniments.
2. Mantén els environments `ghcr-production` i `homelab-production`
   restringits a la branca de desplegament.
3. Registra el runner de la Pi amb les etiquetes `self-hosted`, `linux` i
   `ARM64`. Mantén a `/opt/homelab` el `.env` i els fitxers d'host referenciats
   per aquest entorn. El workflow executa el script i els fitxers Compose del
   commit exacte que s'està desplegant, evitant configuració obsoleta a la Pi.
4. Comprova que la Pi pot llegir els paquets GHCR vinculats a aquest repositori.

El workflow manual permet validar o publicar imatges i desplegar un tag
immutable. Els paquets poden continuar sent privats; no cal publicar-los per
fer funcionar el desplegament autenticat.

## Seguretat i dades

- No versionis `.env`, `.local-secrets/`, `CREDENCIALS.txt`, dades, logs ni
  còpies de seguretat.
- Canvia totes les contrasenyes d'exemple i crea secrets independents per a
  cada servei.
- Restringeix els panells d'administració i els ports DNS a la xarxa local.
- Per a accés remot, fes servir Tailscale o un túnel SSH; no publiquis SSH,
  DNS ni panells a Internet.
- Revisa els permisos dels paquets GHCR, secrets i environments abans de
  modificar la visibilitat del repositori.
- Aquest repositori és públic: només versiona plantilles i exemples. Revisa
  cada canvi i no hi afegeixis valors operatius, credencials ni dades personals.

## Documentació

- [Instal·lació](docs/install.md)
- [Arquitectura](docs/architecture.md)
- [Accés remot, Tailscale i tmux](docs/acces-remot.md)
- [Control del PC i Wake-on-LAN](docs/control-pc.md)
- [Monitoratge i Uptime Kuma](docs/monitoratge.md)
- [Checklist operativa](docs/checklist.md)
- [Backups i recuperació](docs/backup-restore.md)
- [Pironman 5 i pantalla local](docs/pironman5.md)
- [Música self-hosted: Jellyfin + Finamp](docs/music-self-hosted.md)
- [Inventari de projectes](docs/projects-inventory.md)
- [Seguretat, privacitat i publicació](docs/publicacio-i-acces.md)
- [Guia de contribució](AGENTS.md)
