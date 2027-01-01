#!/usr/bin/env bash
# =============================================================================
# Optimitzacions d'host a la Raspberry Pi (idempotent):
#   - zram: 25% de la RAM (~2 GB amb 8 GB), zstd, prioritat 100
#   - swapfile de 4 GB al NVMe (/swapfile), prioritat 10 (MAI a la microSD)
#   - sysctl: vm.swappiness=10, vm.vfs_cache_pressure=50
#   - journald: límit de 500 MB
#   - fstrim.timer actiu per a l'NVMe
# Ús: sudo bash /opt/homelab/scripts/apply-host-tuning.sh
# Variables opcionals: SWAP_SIZE_GB, SWAP_FILE, ZRAM_PERCENT, ZRAM_ALGO,
# ZRAM_PRIORITY, SWAP_PRIORITY, ALLOW_SWAP_ON_NON_NVME=1
# =============================================================================
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi

ZRAM_PERCENT="${ZRAM_PERCENT:-25}"
ZRAM_ALGO="${ZRAM_ALGO:-zstd}"
ZRAM_PRIORITY="${ZRAM_PRIORITY:-100}"
SWAP_SIZE_GB="${SWAP_SIZE_GB:-4}"
SWAP_FILE="${SWAP_FILE:-/swapfile}"
SWAP_PRIORITY="${SWAP_PRIORITY:-10}"
SYSCTL_FILE="/etc/sysctl.d/99-homelab.conf"
JOURNALD_FILE="/etc/systemd/journald.conf.d/size.conf"
ZRAM_CONFIG="/etc/default/zramswap"

if [[ ! "$SWAP_SIZE_GB" =~ ^[0-9]+$ || "$SWAP_SIZE_GB" -lt 1 ]]; then
    echo "ERROR: SWAP_SIZE_GB ha de ser un enter >= 1." >&2
    exit 1
fi
if [[ "$SWAP_FILE" != /* ]]; then
    echo "ERROR: SWAP_FILE ha de ser una ruta absoluta." >&2
    exit 1
fi

# -----------------------------------------------------------------------------
# 1) zram (compressed RAM swap)
# -----------------------------------------------------------------------------
if systemctl is-active --quiet systemd-zram-setup@zram0.service; then
    echo "zram0 ja és gestionat per systemd; no el reinicio ni canvio la configuració activa."
else
    if ! dpkg -s zram-tools >/dev/null 2>&1; then
        echo "Instal·lant zram-tools..."
        apt-get update -qq
        apt-get install -y -qq zram-tools
    fi

    printf -v ZRAM_CONTENT '# homelab-tuning: generat per scripts/apply-host-tuning.sh\nALGO=%s\nPERCENT=%s\nPRIORITY=%s\n' \
        "$ZRAM_ALGO" "$ZRAM_PERCENT" "$ZRAM_PRIORITY"
    ZRAM_CHANGED=0
    if [[ ! -f "$ZRAM_CONFIG" ]] || [[ "$(cat "$ZRAM_CONFIG" 2>/dev/null || true)" != "${ZRAM_CONTENT%$'\n'}" ]]; then
        if [[ -f "$ZRAM_CONFIG" ]] && ! grep -q '^# homelab-tuning' "$ZRAM_CONFIG"; then
            cp -a "$ZRAM_CONFIG" "${ZRAM_CONFIG}.bak.$(date +%Y%m%d%H%M%S)"
        fi
        printf '%s' "$ZRAM_CONTENT" > "$ZRAM_CONFIG"
        ZRAM_CHANGED=1
    fi

    systemctl daemon-reload
    systemctl enable zramswap.service >/dev/null 2>&1 || true
    if [[ "$ZRAM_CHANGED" -eq 1 ]]; then
        # Si el servei ja tenia swap actiu, el reinici pot fallar en intentar
        # alliberar /dev/zram0; en aquest cas es fa swapoff i es reintenta.
        if ! systemctl restart zramswap.service; then
            echo "AVÍS: no s'ha pogut reiniciar zramswap; allibero /dev/zram0 i reintent..."
            swapoff /dev/zram0 2>/dev/null || true
            systemctl restart zramswap.service
        fi
    elif ! systemctl is-active --quiet zramswap.service; then
        systemctl start zramswap.service
    fi
fi

# -----------------------------------------------------------------------------
# 2) Swapfile al NVMe (comprova que l'arrel no és la microSD)
# -----------------------------------------------------------------------------
ROOT_SRC="$(findmnt -n -o SOURCE /)"
if ! lsblk -nsro NAME,TRAN "$ROOT_SRC" 2>/dev/null | grep -qi 'nvme'; then
    echo "ERROR: l'arrel ($ROOT_SRC) no sembla estar en un NVMe; no creo swap a la microSD." >&2
    echo "       Comprova 'findmnt /' i 'lsblk'. Per forçar-ho: ALLOW_SWAP_ON_NON_NVME=1." >&2
    if [[ "${ALLOW_SWAP_ON_NON_NVME:-0}" != "1" ]]; then
        exit 1
    fi
fi

if swapon --show=NAME --noheadings 2>/dev/null | grep -qx "$SWAP_FILE"; then
    echo "Swapfile $SWAP_FILE ja actiu."
else
    if [[ ! -f "$SWAP_FILE" ]]; then
        echo "Creant swapfile de ${SWAP_SIZE_GB} GB a $SWAP_FILE..."
        if ! fallocate -l "${SWAP_SIZE_GB}G" "$SWAP_FILE" 2>/dev/null; then
            dd if=/dev/zero of="$SWAP_FILE" bs=1M count=$((SWAP_SIZE_GB * 1024)) status=progress
        fi
        chmod 600 "$SWAP_FILE"
        mkswap "$SWAP_FILE" >/dev/null
    else
        chmod 600 "$SWAP_FILE"
        if ! blkid -p "$SWAP_FILE" 2>/dev/null | grep -q 'TYPE="swap"'; then
            echo "ERROR: $SWAP_FILE existeix i no sembla un swapfile; esborra'l o canvia SWAP_FILE." >&2
            exit 1
        fi
    fi
    swapon -p "$SWAP_PRIORITY" "$SWAP_FILE"
fi

if ! awk -v f="$SWAP_FILE" '$1 == f { found = 1 } END { exit !found }' /etc/fstab; then
    printf '%s none swap sw,pri=%s 0 0\n' "$SWAP_FILE" "$SWAP_PRIORITY" >> /etc/fstab
fi

# -----------------------------------------------------------------------------
# 3) sysctl (memòria cau i swap)
# -----------------------------------------------------------------------------
cat > "$SYSCTL_FILE" <<'EOF'
# homelab-tuning: generat per scripts/apply-host-tuning.sh
vm.swappiness=10
vm.vfs_cache_pressure=50
EOF
sysctl --system >/dev/null

# -----------------------------------------------------------------------------
# 4) journald amb límit de 500 MB
# -----------------------------------------------------------------------------
install -d -m 755 /etc/systemd/journald.conf.d
cat > "$JOURNALD_FILE" <<'EOF'
# homelab-tuning: generat per scripts/apply-host-tuning.sh
[Journal]
SystemMaxUse=500M
EOF
systemctl restart systemd-journald

# -----------------------------------------------------------------------------
# 5) fstrim periòdic a l'NVMe
# -----------------------------------------------------------------------------
if systemctl cat fstrim.timer >/dev/null 2>&1; then
    systemctl enable --now fstrim.timer
else
    echo "AVÍS: fstrim.timer no existeix; executa 'fstrim -av' manualment." >&2
fi

if ! findmnt -no OPTIONS / | grep -q 'noatime'; then
    echo "AVÍS: l'arrel no està muntada amb noatime; afegeix-hi noatime a /etc/fstab quan puguis." >&2
fi

echo "Tuning d'host aplicat:"
swapon --show
if command -v zramctl >/dev/null 2>&1; then
    zramctl || true
fi
sysctl vm.swappiness vm.vfs_cache_pressure
journalctl --disk-usage 2>/dev/null || true
systemctl is-enabled fstrim.timer 2>/dev/null || true
