# Optimitzacions pendents

> **Data:** 20/12/2026. Aquest fitxer recull les optimitzacions proposades per reduir RAM, CPU i I/O del homelab (Raspberry Pi 5, 8 GB RAM, NVMe 1 TB).
> **Estat:** una part ja està aplicada al compose (marcada com a ✅); la resta continua sent feina pendent per al servidor real (marcada com a ⏳).

Objectiu: mantenir tots els serveis actius (inclosos Portfolio, FlappyBird, CaptionIt, AdGuard Home, Uptime Kuma i Homepage) amb marge suficient per a pics de build i per a un escenari de fins a ~10 usuaris simultanis per aplicació.

---

## 1. Guany ràpid (configuració, sense tocar codi)

| Estat | Optimització | On es faria | Estalvi orientatiu |
| --- | --- | --- | --- |
| ⏳ | Servir Portfolio/FlappyBird/SerraSport directament amb Caddy (`file_server` + volum `:ro`) en lloc de 3 contenidors Apache | `proxy/sites/*.caddy`, `compose/apps/*.yml` | ~300–500 MB de RAM i menys CPU |
| ⏳ | JVM de Barcodes i DRAWINGS: `-XX:+UseSerialGC`, `-XX:MaxRAMPercentage=60`, `-XX:ActiveProcessorCount=2`, `-XX:MaxMetaspaceSize=128m`, `-Xss512k` | `compose/apps/barcodes.yml`, `compose/apps/drawings.yml` | ~100–250 MB |
| ⏳ | MySQL (DRAWINGS): `performance_schema=OFF`, `innodb_buffer_pool_size=256M`, `max_connections=40`, `table_open_cache=256`, `innodb_buffer_pool_instances=1` | `compose/apps/drawings.yml` (command/conf) i documentació | ~150–300 MB |
| ✅ | PostgreSQL (CaptionIt): `shared_buffers=128MB`, `work_mem=2MB`, `maintenance_work_mem=64MB`, `effective_cache_size=384MB`, `max_connections=40`, `jit=off`, `max_parallel_workers_per_gather=1` | `compose/apps/captionit.yml` | ~100–200 MB |
| ✅ | PostgREST: `PGRST_DB_POOL=5` | `compose/apps/captionit.yml` | ~30–50 MB |
| ✅ | Node (SSE de CaptionIt, Uptime Kuma, Homepage): `NODE_OPTIONS=--max-old-space-size=160` | `compose/apps/captionit.yml`, `compose/monitoring.yml` | Evita inflades de memòria |
| ⏳ | Límit de logs Docker: `max-size: 10m`, `max-file: 3` (o driver `local`) | `compose.yaml` / cada compose | Menys disc i memòria cau |

> Nota: servir els webs estàtics amb Caddy elimina contenidors Apache, però per als formularis de contacte futurs caldrà mantenir PHP (o un petit contenidor PHP-FPM/backend) per a Portfolio i SerraSport.

---

## 2. Coixí de memòria (important per a pics) — ⏳ PENDENT AL SERVIDOR

- **zram d'1–2 GB** (compressió a RAM, paquet `zram-tools`) + **swapfile de 2–4 GB al NVMe**, amb `vm.swappiness=10–20` i `vm.vfs_cache_pressure=50`.
- Mai swap a la microSD.
- Això evita que un pic de 10 usuaris o un build mati un contenidor, a costa d'algunes escriptures al NVMe.
- Confirmar `noatime` al NVMe (ja previst) i activar `fstrim.timer`.
- No engegar mai les plantilles Apache/PHP i Tomcat alhora que la resta de serveis.

Fitxers afectats: `scripts/bootstrap-host.sh`, `docs/install.md`, possiblement un `sysctl` dins `images/` o `scripts/`.

---

## 3. CPU i xarxa (el coll d'ampolla real amb 10 usuaris)

- **FlappyBird**: `Cache-Control: public, max-age=31536000, immutable` ja aplicat a `.wasm`/`.pck` (`images/apache/flappybird.conf`). ⏳ Pendent: precomprimir `Flappy Bird.wasm` (~40 MB) amb gzip/brotli i servir-lo precomprimit, i activar `encode zstd gzip` a Caddy.
- ⏳ **Cache llarga** per a tots els assets estàtics (SerraSport, Portfolio, CaptionIt web) amb noms amb hash.
- **Caddy**: HTTP/2 i HTTP/3, keepalive i timeouts ajustats; ✅ per SSE de CaptionIt `flush_interval -1` (i no hi ha `encode` global, així que no es comprimeix el stream).
- **CaptionIt** (el més sensible):
  - ⏳ Afegir índexs a `room_id` i `token` i evitar polling massiu; aprofitar SSE per a les actualitzacions.
  - ⏳ Netejar sales/partides antigues periòdicament i limitar la mida de les respostes.
  - ⏳ Limitar connexions simultànies i aplicar rate limit a Caddy.
- ⏳ **DRAWINGS i Barcodes**: reduir `max-threads` de Tomcat (p. ex. 30–40), `open-in-view=false` i paginació a les consultes.
- ⏳ **Uptime Kuma**: intervals de 60 s en lloc de 10–20 s; retenció d'historial curta.
- ⏳ **AdGuard Home**: limitar query log a 24–72 h, cache DNS moderada i poques llistes ben triades.
- ⏳ **Homepage**: refresc de widgets més lent (30–60 s) i treure widgets que no es facin servir.

---

## 4. Contenidors i disc

- ✅ Imatges fixes i el més lleugeres possible; ⏳ després de cada build, `docker builder prune` i `docker image prune`.
- ✅ No es despleguen `pgadmin` ni `swagger` de CaptionIt.
- ✅ Mantenir `read_only`, `cap_drop`, `tmpfs` i `no-new-privileges` on es pugui (aplicat a Caddy, FileBrowser, Barcodes, DRAWINGS MySQL, SerraSport, Portfolio, FlappyBird, CaptionIt web/PostgREST/SSE, AdGuard, Uptime Kuma, Homepage, socket-proxy i plantilles).
- ✅ Backups restic amb `Nice=10`/`IOSchedulingClass=best-effort` (`systemd/homelab-backup.service`); programats de nit.
- ⏳ Revisar límits de memòria després de mesurar amb `docker stats` (no apujar límits si la RAM real ja és alta).

---

## 5. Si el trànsit de 10 usuaris per aplicació és sostingut

Amb aquestes optimitzacions el consum real podria baixar d'uns 5–5,5 GB a uns **3,5–4,5 GB** i es guanyaria CPU per als pics. Però si de veritat hi ha 10 usuaris simultanis a *cada* aplicació de forma habitual, el límit serà la CPU de 4 nuclis i l'amplada de banda de casa, no la RAM. En aquest cas:
- Separar càrrega (p. ex. CaptionIt o les bases de dades en un segon mini PC/Pi), o
- Limitar CaptionIt a LAN/VPN i mantenir la resta per a Internet.

---

## 6. Ordre suggerit quan s'implementi

1. Mesurar l'estat actual: `docker stats`, `free -h`, `htop`, `iostat`.
2. Configurar zram + swap al NVMe i `sysctl`.
3. Aplicar tuning de JVM i MySQL (PostgreSQL, PostgREST i Node ja estan aplicats).
4. Precomprimir i cachejar els estàtics (FlappyBird, SerraSport, Portfolio, CaptionIt).
5. Optimitzar CaptionIt (índexs, polling/SSE, neteja de sales) i Uptime Kuma/Homepage.
6. Opcionalment, passar els webs estàtics a `file_server` de Caddy.
7. Tornar a mesurar i ajustar límits; provar un cicle de backup/restauració i un reinici complet.
