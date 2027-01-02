---
name: control-pc
description: Controla el PC de la LAN només amb les accions permeses pels scripts pc-wake i pc-run.
---

# Control del PC

Fes servir només els scripts de control de la Pi via `ssh homelab`. No obris
una sessió interactiva al PC, no executis `ssh` directament cap al PC i no
construeixis ni passis ordres de shell o PowerShell.

Ordres disponibles:

- `ssh homelab 'pc-on'`
- `ssh homelab 'pc-off'`
- `ssh homelab 'pc-reboot'`
- `ssh homelab 'pc-status'`
- `ssh homelab 'pc-ssh'`
- `ssh homelab 'pc-help'`
- `sudo /opt/homelab/scripts/pc-wake`
- `sudo /opt/homelab/scripts/pc-run status`
- `sudo /opt/homelab/scripts/pc-run backup-status`
- `sudo /opt/homelab/scripts/pc-run wake-only`
- `sudo /opt/homelab/scripts/pc-run resume`
- `sudo /opt/homelab/scripts/pc-run exec backup-share-status`
- `sudo /opt/homelab/scripts/pc-run exec disk-status`
- `sudo /opt/homelab/scripts/pc-run exec os-version`
- `sudo /opt/homelab/scripts/pc-run sleep`
- `sudo /opt/homelab/scripts/pc-run shutdown`
- `sudo /opt/homelab/scripts/pc-run reboot`

`pc-ssh` és només una comprovació `status`; no obre una shell. Les ordres
`pc-connect` (només si el PC ja està en marxa) i `pc-setup` (desperta el PC i
connecta), o les accions equivalents `pc-run connect` i `pc-run setup`, obren
una sessió interactiva al PC i són només per a ús directe de l'usuari des de la
Pi; no les invoquis des d'aquesta skill.
Executa `sleep`, `shutdown`, `reboot`, `pc-off` o `pc-reboot` només quan
l'usuari ho demani explícitament i confirma abans si el context no deixa clar
que vol apagar, reiniciar o suspendre el PC.
`pc-run` valida cada acció contra una allowlist fixa; no hi afegeixis cap
paràmetre arbitrari ni provis d'evitar-la.

Invocació remota:

```bash
ssh homelab 'sudo /opt/homelab/scripts/pc-run status'
```

Si una ordre falla, comunica l'error retornat i no la substitueixis per una
connexió SSH directa. El PC ha de continuar accessible només des de la LAN;
no obris ni reenviïs el seu port SSH a Internet.
