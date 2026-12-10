#!/usr/bin/env bash
# GRUB + Snapper destructive rollback installer for Ubuntu 26.0x / Btrfs.
set -Eeuo pipefail

APP=grub-snapper-restore
CONF=/etc/grub-snapper-restore.conf
GEN=/etc/grub.d/41_grub-snapper-restore
HOOK=/etc/initramfs-tools/scripts/local-premount/grub-snapper-restore
HOOKSCRIPT="$(dirname "$0")/initramfs/grub-snapper-restore"
GENSCRIPT="$(dirname "$0")/grub.d/41_grub-snapper-restore"

die(){ echo "ERROR: $*" >&2; exit 1; }
log(){ printf '[%s] %s\n' "$APP" "$*"; }
[[ $EUID -eq 0 ]] || die "Run with sudo: sudo ./install.sh"
[[ -r /etc/os-release ]] || die "Cannot identify operating system."
. /etc/os-release
[[ ${ID:-} == ubuntu ]] || die "This installer currently targets Ubuntu. Detected: ${PRETTY_NAME:-unknown}"
command -v findmnt >/dev/null || die "util-linux/findmnt is required."
command -v btrfs >/dev/null || die "btrfs-progs is required."
command -v snapper >/dev/null || die "Snapper is required. Install/configure Snapper first."
command -v update-grub >/dev/null || die "GRUB is not installed (update-grub missing)."
[[ -f "$GENSCRIPT" && -f "$HOOKSCRIPT" ]] || die "Run this installer from the extracted project directory."

ROOT_FSTYPE=$(findmnt -nro FSTYPE /)
[[ $ROOT_FSTYPE == btrfs ]] || die "The active / filesystem is '$ROOT_FSTYPE', not Btrfs."
ROOT_SOURCE=$(findmnt -nro SOURCE / | sed 's/\[.*$//')
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_SOURCE" 2>/dev/null || true)
[[ -n $ROOT_UUID ]] || die "Could not determine the Btrfs UUID for $ROOT_SOURCE."
ROOT_FSROOT=$(findmnt -nro FSROOT /)
ROOT_SUBVOL=${ROOT_FSROOT#/}
[[ -n $ROOT_SUBVOL && $ROOT_SUBVOL != "/" ]] || die "Could not safely determine the root subvolume path (findmnt FSROOT: $ROOT_FSROOT)."

ROOT_CONFIG=""
while IFS= read -r cfg; do
    [[ -f /etc/snapper/configs/"$cfg" ]] || continue
    subvol=$(awk -F= '/^[[:space:]]*SUBVOLUME=/{gsub(/["'"']/,"",$2); print $2; exit}' "/etc/snapper/configs/$cfg")
    if [[ $subvol == "/" ]]; then ROOT_CONFIG=$cfg; break; fi
done < <(snapper list-configs 2>/dev/null | awk 'NR>2 && NF {print $1}')
[[ -n $ROOT_CONFIG ]] || die "No Snapper config with SUBVOLUME='/' found. Configure Snapper for / first."

HOME_FSTYPE=$(findmnt -nro FSTYPE /home 2>/dev/null || true)
HOME_SOURCE=""
HOME_UUID=""
HOME_SUBVOL=""
HOME_CONFIG=""
if [[ $HOME_FSTYPE == btrfs ]]; then
    HOME_SOURCE=$(findmnt -nro SOURCE /home | sed 's/\[.*$//')
    HOME_UUID=$(blkid -s UUID -o value "$HOME_SOURCE" 2>/dev/null || true)
    HOME_FSROOT=$(findmnt -nro FSROOT /home)
    HOME_SUBVOL=${HOME_FSROOT#/}
    while IFS= read -r cfg; do
        [[ -f /etc/snapper/configs/"$cfg" ]] || continue
        subvol=$(awk -F= '/^[[:space:]]*SUBVOLUME=/{gsub(/["'"']/,"",$2); print $2; exit}' "/etc/snapper/configs/$cfg")
        if [[ $subvol == "/home" ]]; then HOME_CONFIG=$cfg; break; fi
    done < <(snapper list-configs 2>/dev/null | awk 'NR>2 && NF {print $1}')
fi

install -d -m 0755 /etc/initramfs-tools/scripts/local-premount /etc/grub.d
install -m 0755 "$GENSCRIPT" "$GEN"
install -m 0755 "$HOOKSCRIPT" "$HOOK"

tmp=$(mktemp)
{
    printf 'ROOT_UUID=%q\n' "$ROOT_UUID"
    printf 'ROOT_SUBVOL=%q\n' "$ROOT_SUBVOL"
    printf 'ROOT_CONFIG=%q\n' "$ROOT_CONFIG"
    printf 'HOME_UUID=%q\n' "$HOME_UUID"
    printf 'HOME_SUBVOL=%q\n' "$HOME_SUBVOL"
    printf 'HOME_CONFIG=%q\n' "$HOME_CONFIG"
} > "$tmp"
install -m 0600 "$tmp" "$CONF"
rm -f "$tmp"

# Ensure the initramfs contains Btrfs tools needed before the real root is mounted.
if ! grep -qE '^[[:space:]]* btrfs-progs([[:space:]]|$)' /etc/initramfs-tools/hooks/zz-grub-snapper-restore 2>/dev/null; then
cat > /etc/initramfs-tools/hooks/zz-grub-snapper-restore <<'EOF'
#!/bin/sh
PREREQ=""
prereqs(){ echo "$PREREQ"; }
case "$1" in prereqs) prereqs; exit 0;; esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/bin/btrfs
copy_exec /usr/sbin/btrfs
copy_exec /usr/bin/blkid
EOF
chmod 0755 /etc/initramfs-tools/hooks/zz-grub-snapper-restore
fi

update-initramfs -u -k all
update-grub

log "Installation complete."
log "Root config: $ROOT_CONFIG ; Btrfs UUID: $ROOT_UUID ; subvolume: $ROOT_SUBVOL"
if [[ -n $HOME_CONFIG ]]; then
    log "Separate /home Snapper config detected: $HOME_CONFIG"
elif [[ $HOME_FSTYPE == btrfs ]]; then
    log "Separate Btrfs /home found, but no Snapper config for /home; combined restore entries will be omitted."
else
    log "/home is not a separate Btrfs mount; it is included in root rollback."
fi
log "Reboot and inspect the 'Snapper recovery' GRUB submenu."
log "Destructive entries require typing RESTORE in the initramfs before any subvolume is changed."
