#!/usr/bin/env bash
# Install the standalone recovery ISO on an already-mounted EFI System Partition.
set -Eeuo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd -- "$SCRIPT_DIR/.." && pwd)
ISO=${SNAPPER_RECOVERY_ISO:-"$REPO_ROOT/recovery-image/snapper-recovery.iso"}
ESP_MOUNT=${1:-${ESP_MOUNT:-}}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[snapper-recovery] %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "Run with sudo."
[[ -s "$ISO" ]] || die "ISO not found or empty: $ISO"
command -v findmnt >/dev/null || die "findmnt is required."
command -v blkid >/dev/null || die "blkid is required."
command -v df >/dev/null || die "df is required."

if [[ -z "$ESP_MOUNT" ]]; then
    for candidate in /boot/efi /efi; do
        if mountpoint -q "$candidate" 2>/dev/null; then
            ESP_MOUNT=$candidate
            break
        fi
    done
fi
[[ -n "$ESP_MOUNT" ]] || die "No mounted ESP found. Usage: sudo $0 /boot/efi"
[[ -d "$ESP_MOUNT" ]] || die "ESP mount path does not exist: $ESP_MOUNT"
mountpoint -q "$ESP_MOUNT" || die "$ESP_MOUNT is not a mount point."

read -r FSTYPE SOURCE < <(findmnt -rn -o FSTYPE,SOURCE --target "$ESP_MOUNT")
[[ "$FSTYPE" == vfat ]] || die "Expected a FAT EFI System Partition; found $FSTYPE."
UUID=$(blkid -s UUID -o value "$SOURCE" 2>/dev/null || true)
[[ -n "$UUID" ]] || die "Could not determine the ESP filesystem UUID."
[[ "$UUID" =~ ^[A-Fa-f0-9-]+$ ]] || die "Unexpected ESP UUID format."

ISO_SIZE=$(stat -c '%s' "$ISO")
(( ISO_SIZE < 4294967295 )) || die "FAT32 cannot store a file this large."
AVAILABLE=$(df -B1 --output=avail "$ESP_MOUNT" | tail -n1 | tr -d ' ')
REQUIRED=$((ISO_SIZE + 64 * 1024 * 1024))
(( AVAILABLE >= REQUIRED )) || die "ESP has insufficient free space. Need $((REQUIRED / 1024 / 1024)) MiB; available $((AVAILABLE / 1024 / 1024)) MiB."

REL_DIR=EFI/SnapperRecovery
REL_ISO=$REL_DIR/recovery.iso
DEST="$ESP_MOUNT/$REL_ISO"
GRUB_SCRIPT=/etc/grub.d/41_snapper-recovery

[[ ! -e "$DEST" ]] || die "$DEST already exists; remove the existing installation first."
[[ ! -e "$GRUB_SCRIPT" ]] || die "$GRUB_SCRIPT already exists; refusing to overwrite it."

mkdir -p "$ESP_MOUNT/$REL_DIR"
TMP_ISO="$DEST.tmp.$$"
TMP_GRUB="$GRUB_SCRIPT.tmp.$$"
cleanup() {
    rm -f -- "$TMP_ISO" "$TMP_GRUB"
}
trap cleanup EXIT

log "Copying $(basename "$ISO") to the EFI System Partition."
cp -- "$ISO" "$TMP_ISO"
sync "$TMP_ISO"
mv -- "$TMP_ISO" "$DEST"

cat > "$TMP_GRUB" <<GRUB
#!/bin/sh
# Managed by GRUB Snapper Recovery. Do not edit.
cat <<'SNAPPER_RECOVERY_GRUB'
menuentry 'Snapper Recovery (EFI ISO)' --class recovery --class gnu-linux --class os {
    insmod part_gpt
    insmod fat
    insmod loopback
    insmod iso9660
    search --no-floppy --fs-uuid --set=esp $UUID
    loopback loop (\$esp)/$REL_ISO
    linux (loop)/casper/vmlinuz boot=casper iso-scan/filename=/$REL_ISO hostname=snapper-recovery username=recovery quiet ---
    initrd (loop)/casper/initrd
}

menuentry 'Snapper Recovery (safe graphics)' --class recovery --class gnu-linux --class os {
    insmod part_gpt
    insmod fat
    insmod loopback
    insmod iso9660
    search --no-floppy --fs-uuid --set=esp $UUID
    loopback loop (\$esp)/$REL_ISO
    linux (loop)/casper/vmlinuz boot=casper iso-scan/filename=/$REL_ISO hostname=snapper-recovery username=recovery nomodeset ---
    initrd (loop)/casper/initrd
}
SNAPPER_RECOVERY_GRUB
GRUB
chmod 0755 "$TMP_GRUB"
mv -- "$TMP_GRUB" "$GRUB_SCRIPT"

if command -v update-grub >/dev/null 2>&1; then
    update-grub
elif command -v grub-mkconfig >/dev/null 2>&1; then
    grub-mkconfig -o /boot/grub/grub.cfg
else
    rm -f -- "$GRUB_SCRIPT" "$DEST"
    die "Neither update-grub nor grub-mkconfig is available; installation rolled back."
fi

log "Installed successfully."
log "ISO: $DEST"
log "GRUB entry: Snapper Recovery (EFI ISO)"
log "Reboot and select the recovery entry. Loopback boot still needs physical-hardware validation."
