#!/usr/bin/env bash
# =============================================================================
# DESTRUCTIU! Recrea la taula de particions del NVMe amb LVM:
#   p1 512M vfat  (boot/firmware)
#   p2 LVM vg0 -> lv_root 64G, lv_docker 128G, lv_nas resta
# Executa'l NOMÉS des d'un sistema live (SD/USB) amb el NVMe desmuntat.
# Ús: sudo bash scripts/00-partition-nvme.sh /dev/nvme0n1
# =============================================================================
set -euo pipefail

DEV="${1:-/dev/nvme0n1}"

if [[ ${EUID} -ne 0 ]]; then
    echo "Executa-ho com a root (sudo)." >&2
    exit 1
fi
if [[ ! -b "$DEV" ]]; then
    echo "No existeix el dispositiu de bloc: $DEV" >&2
    exit 1
fi
if lsblk -nr -o MOUNTPOINT "$DEV" 2>/dev/null | grep -q '[^[:space:]]'; then
    echo "ERROR: $DEV (o una partició) està muntat. Desmunta'l o arrenca des d'una SD live." >&2
    exit 1
fi
if lsblk -nr -o TYPE "$DEV" 2>/dev/null | grep -q '^lvm$'; then
    echo "ERROR: $DEV té volums LVM actius. Desactiva'ls (vgchange -an) o arrenca des d'una SD live." >&2
    exit 1
fi

command -v parted >/dev/null || { echo "Falta parted: sudo apt install -y parted lvm2"; exit 1; }
command -v pvcreate >/dev/null || { echo "Falta lvm2: sudo apt install -y lvm2"; exit 1; }

echo "ATENCIÓ: s'esborrarà COMPLETAMENT $DEV i totes les seves dades."
lsblk -o NAME,SIZE,MODEL,TRAN "$DEV"
read -r -p "Escriu exactament ERASE per continuar: " CONFIRM
if [[ "$CONFIRM" != "ERASE" ]]; then
    echo "Cancel·lat."
    exit 1
fi

# Desactiva i elimina qualsevol VG/LV/PV antic que visqui al disc (abans de wipefs)
for old_pv in $(pvs --noheadings -o pv_name 2>/dev/null | awk '{print $1}'); do
    case "$old_pv" in
        "$DEV"|"${DEV}"p*|"${DEV}"[0-9]*)
            old_vg="$(pvs --noheadings -o vg_name "$old_pv" 2>/dev/null | awk '{print $1}')"
            if [[ -n "$old_vg" ]]; then
                vgchange -an "$old_vg" || true
                vgremove -ff -y "$old_vg" || true
            fi
            pvremove -ff -y "$old_pv" || true
            ;;
    esac
done

wipefs -a "$DEV"
for part in "${DEV}"p* "${DEV}"[0-9]*; do
    [[ -b "$part" ]] && wipefs -a "$part" || true
done

parted -s "$DEV" mklabel gpt
parted -s "$DEV" mkpart bootpart fat32 1MiB 513MiB
parted -s "$DEV" set 1 esp on
parted -s "$DEV" mkpart lvmpart ext4 513MiB 100%
partprobe "$DEV"
sleep 2

BOOT="${DEV}p1"
PV="${DEV}p2"

mkfs.vfat -F 32 -n BOOTFS "$BOOT"

pvcreate -ff -y "$PV"
vgcreate vg0 "$PV"
lvcreate -y -L 64G -n root vg0
lvcreate -y -L 128G -n docker vg0
lvcreate -y -l 100%FREE -n nas vg0

mkfs.ext4 -F -L root /dev/vg0/root
mkfs.ext4 -F -L docker /dev/vg0/docker
mkfs.ext4 -F -L nas /dev/vg0/nas

cat <<'EOF'

Layout creat correctament:
  /dev/<nvme>p1        vfat  -> /boot/firmware
  /dev/vg0/root  (64G) ext4  -> /
  /dev/vg0/docker (128G) ext4 -> /var/lib/docker
  /dev/vg0/nas   (resta) ext4 -> /srv/nas

Ara has d'instal·lar Raspberry Pi OS Lite 64-bit a /dev/vg0/root (o migrar-hi
el sistema) i afegir els muntatges a /etc/fstab. No arrenquis el sistema amb
aquests volums buits sense instal·lar-hi el SO.
EOF
