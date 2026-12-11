#!/usr/bin/env bash
# Remove only the files installed by install-efi.sh.
set -Eeuo pipefail

ESP_MOUNT=${1:-${ESP_MOUNT:-}}
GRUB_SCRIPT=/etc/grub.d/41_snapper-recovery

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[snapper-recovery] %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "Run with sudo."
if [[ -z "$ESP_MOUNT" ]]; then
    for candidate in /boot/efi /efi; do
        if mountpoint -q "$candidate" 2>/dev/null; then
            ESP_MOUNT=$candidate
            break
        fi
    done
fi
[[ -n "$ESP_MOUNT" && -d "$ESP_MOUNT" ]] || die "Specify the mounted ESP: sudo $0 /boot/efi"
mountpoint -q "$ESP_MOUNT" || die "$ESP_MOUNT is not a mount point."
read -r FSTYPE _ < <(findmnt -rn -o FSTYPE,SOURCE --target "$ESP_MOUNT")
[[ "$FSTYPE" == vfat ]] || die "Expected a FAT EFI System Partition."

if [[ -e "$GRUB_SCRIPT" ]]; then
    grep -q 'Managed by GRUB Snapper Recovery' "$GRUB_SCRIPT" ||
        die "Refusing to remove an unrecognized $GRUB_SCRIPT"
elif [[ -e "$ESP_MOUNT/EFI/SnapperRecovery/recovery.iso" ]]; then
    die "Found the ISO but no managed GRUB entry; refusing to remove an unverified file."
else
    log "Snapper Recovery EFI integration is not installed."
    exit 0
fi

rm -f -- "$GRUB_SCRIPT"
rm -f -- "$ESP_MOUNT/EFI/SnapperRecovery/recovery.iso"
rmdir --ignore-fail-on-non-empty "$ESP_MOUNT/EFI/SnapperRecovery" 2>/dev/null || true

if command -v update-grub >/dev/null 2>&1; then
    update-grub
elif command -v grub-mkconfig >/dev/null 2>&1; then
    grub-mkconfig -o /boot/grub/grub.cfg
else
    die "Removed recovery files, but could not regenerate GRUB configuration."
fi
log "Removed Snapper Recovery files and its dedicated GRUB entry."
