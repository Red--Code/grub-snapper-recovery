#!/usr/bin/env bash
# GRUB + Snapper destructive rollback installer for Ubuntu 26.x / Btrfs.
set -Eeuo pipefail

APP=grub-snapper-restore
CONF=/etc/grub-snapper-restore.conf
GEN=/etc/grub.d/41_grub-snapper-restore
HOOK=/etc/initramfs-tools/scripts/local-premount/grub-snapper-restore
HOOKSCRIPT="$(dirname "$0")/initramfs/grub-snapper-restore"
GENSCRIPT="$(dirname "$0")/grub.d/41_grub-snapper-restore"
PAIR_SCRIPT="$(dirname "$0")/scripts/grub-snapper-create-pair"
PAIR_BIN=/usr/local/sbin/grub-snapper-create-pair
WATCH_SCRIPT="$(dirname "$0")/scripts/grub-snapper-watch"
WATCH_BIN=/usr/local/sbin/grub-snapper-restore-watch
SYSTEMD_DIR="$(dirname "$0")/systemd"

die(){ echo "ERROR: $*" >&2; exit 1; }
log(){ printf '[%s] %s\n' "$APP" "$*"; }
valid_subvol(){
    local path="${1:-}"
    path="${path#/}"

    [[ -n $path ]] || return 1
    [[ $path != *..* ]] || return 1
    [[ $path != *//* ]] || return 1
    [[ $path =~ ^[A-Za-z0-9@._/-]+$ ]] || return 1

    return 0
}

[[ $EUID -eq 0 ]] || die "Run with sudo: sudo ./install.sh"
[[ -r /etc/os-release ]] || die "Cannot identify operating system."
. /etc/os-release
[[ ${ID:-} == ubuntu ]] || die "This installer currently targets Ubuntu. Detected: ${PRETTY_NAME:-unknown}"
command -v findmnt >/dev/null || die "util-linux/findmnt is required."
command -v btrfs >/dev/null || die "btrfs-progs is required."
command -v blkid >/dev/null || die "util-linux/blkid is required."
command -v snapper >/dev/null || die "Snapper is required. Install/configure Snapper first."
command -v update-grub >/dev/null || die "GRUB is not installed (update-grub missing)."
command -v systemctl >/dev/null || die "systemd is required."
if ! command -v inotifywait >/dev/null 2>&1; then
    command -v apt-get >/dev/null || die "inotify-tools is required (install it with your package manager)."
    log "Installing inotify-tools for reliable snapshot-change detection..."
    apt-get update
    apt-get install -y inotify-tools
fi
[[ -f "$GENSCRIPT" && -f "$HOOKSCRIPT" && -f "$PAIR_SCRIPT" && -f "$WATCH_SCRIPT" ]] || die "Run this installer from the extracted project directory."

ROOT_FSTYPE=$(findmnt -nro FSTYPE /)
[[ $ROOT_FSTYPE == btrfs ]] || die "The active / filesystem is '$ROOT_FSTYPE', not Btrfs."
ROOT_SOURCE=$(findmnt -nro SOURCE / | sed 's/\[.*$//')
ROOT_UUID=$(blkid -s UUID -o value "$ROOT_SOURCE" 2>/dev/null || true)
[[ -n $ROOT_UUID ]] || die "Could not determine the Btrfs UUID for $ROOT_SOURCE."
ROOT_FSROOT=$(findmnt -nro FSROOT /)
ROOT_SUBVOL=${ROOT_FSROOT#/}
valid_subvol "$ROOT_SUBVOL" || die "Unsafe or unsupported root subvolume path: '$ROOT_FSROOT'."

BOOT_SOURCE=$(findmnt -nro SOURCE -T /boot | sed 's/\[.*$//')
BOOT_UUID=$(blkid -s UUID -o value "$BOOT_SOURCE" 2>/dev/null || true)
[[ -n $BOOT_UUID ]] || die "Could not determine the filesystem UUID containing /boot."
GRUB_CFG=/boot/grub/grub.cfg
[[ -r $GRUB_CFG ]] || die "Cannot read existing $GRUB_CFG to determine kernel paths."
KERNEL_SAMPLE=$(awk '$1=="linux" || $1=="linuxefi" {print $2; exit}' "$GRUB_CFG")
INITRD_SAMPLE=$(awk '$1=="initrd" || $1=="initrdefi" {print $2; exit}' "$GRUB_CFG")
case "$KERNEL_SAMPLE" in */vmlinuz-*) KERNEL_PATH="${KERNEL_SAMPLE%vmlinuz-*}vmlinuz";; *) die "Cannot derive the kernel path from existing GRUB configuration: '$KERNEL_SAMPLE'";; esac
case "$INITRD_SAMPLE" in */initrd.img-*) INITRD_PATH="${INITRD_SAMPLE%initrd.img-*}initrd.img";; *) die "Cannot derive the initramfs path from existing GRUB configuration: '$INITRD_SAMPLE'";; esac

ROOT_CONFIG=""
while IFS= read -r cfg; do
    [[ -f /etc/snapper/configs/"$cfg" ]] || continue
    subvol=$(awk -F= '/^[[:space:]]*SUBVOLUME=/{gsub(/"/,"",$2); gsub(/\047/,"",$2); print $2; exit}' "/etc/snapper/configs/$cfg")
    if [[ $subvol == "/" ]]; then ROOT_CONFIG=$cfg; break; fi
done < <(snapper list-configs 2>/dev/null | awk 'NR>2 && NF {print $1}')
[[ -n $ROOT_CONFIG ]] || die "No Snapper config with SUBVOLUME='/' found. Configure Snapper for / first."

HOME_FSTYPE=$(findmnt -nro FSTYPE /home 2>/dev/null || true)
HOME_SOURCE="" HOME_UUID="" HOME_SUBVOL="" HOME_CONFIG=""
if [[ $HOME_FSTYPE == btrfs ]]; then
    HOME_FSROOT=$(findmnt -nro FSROOT /home)
    if [[ $HOME_FSROOT != "$ROOT_FSROOT" ]]; then
        HOME_SUBVOL=${HOME_FSROOT#/}
        valid_subvol "$HOME_SUBVOL" || die "Unsafe or unsupported /home subvolume path: '$HOME_FSROOT'."
        [[ $HOME_SUBVOL != "$ROOT_SUBVOL/"* ]] || die "/home is nested inside the root subvolume. This layout is not supported safely."
        HOME_SOURCE=$(findmnt -nro SOURCE /home | sed 's/\[.*$//')
        HOME_UUID=$(blkid -s UUID -o value "$HOME_SOURCE" 2>/dev/null || true)
        [[ -n $HOME_UUID ]] || die "Could not determine the Btrfs UUID for /home."
        while IFS= read -r cfg; do
            [[ -f /etc/snapper/configs/"$cfg" ]] || continue
            subvol=$(awk -F= '/^[[:space:]]*SUBVOLUME=/{gsub(/"/,"",$2); gsub(/\047/,"",$2); print $2; exit}' "/etc/snapper/configs/$cfg")
            if [[ $subvol == "/home" ]]; then HOME_CONFIG=$cfg; break; fi
        done < <(snapper list-configs 2>/dev/null | awk 'NR>2 && NF {print $1}')

        # Automatically configure Snapper for a separate /home when needed.
        if [[ -z $HOME_CONFIG ]]; then
            HOME_CONFIG="${ROOT_CONFIG}_home"
            [[ ! -e "/etc/snapper/configs/$HOME_CONFIG" ]] ||
                die "Snapper config name '$HOME_CONFIG' already exists but is not configured for /home. Resolve it manually."
            log "Creating Snapper configuration '$HOME_CONFIG' for separate /home..."
            snapper -c "$HOME_CONFIG" create-config /home ||
                die "Could not create a Snapper configuration for /home."
            home_cfg_subvol=$(awk -F= '/^[[:space:]]*SUBVOLUME=/{gsub(/"/,"",$2); print $2; exit}' "/etc/snapper/configs/$HOME_CONFIG")
            [[ $home_cfg_subvol == "/home" ]] ||
                die "New /home Snapper config has unexpected SUBVOLUME='$home_cfg_subvol'."
        fi
    else
        HOME_FSTYPE="" # /home is part of the root subvolume, not a separate subvolume.
    fi
fi

install -d -m 0755 /etc/initramfs-tools/scripts/local-premount /etc/grub.d /etc/systemd/system /usr/local/sbin
install -m 0755 "$GENSCRIPT" "$GEN"
install -m 0755 "$PAIR_SCRIPT" "$PAIR_BIN"
install -m 0755 "$WATCH_SCRIPT" "$WATCH_BIN"
install -m 0755 "$HOOKSCRIPT" "$HOOK"
install -m 0644 "$SYSTEMD_DIR/grub-snapper-restore-watch.service" /etc/systemd/system/
systemctl disable --now grub-snapper-restore-update.path >/dev/null 2>&1 || true
rm -f /etc/systemd/system/grub-snapper-restore-update.path /etc/systemd/system/grub-snapper-restore-update.service

tmp=$(mktemp)
{
    printf 'ROOT_UUID=%q\n' "$ROOT_UUID"
    printf 'ROOT_SUBVOL=%q\n' "$ROOT_SUBVOL"
    printf 'ROOT_CONFIG=%q\n' "$ROOT_CONFIG"
    printf 'BOOT_UUID=%q\n' "$BOOT_UUID"
    printf 'KERNEL_PATH=%q\n' "$KERNEL_PATH"
    printf 'INITRD_PATH=%q\n' "$INITRD_PATH"
    printf 'HOME_UUID=%q\n' "$HOME_UUID"
    printf 'HOME_SUBVOL=%q\n' "$HOME_SUBVOL"
    printf 'HOME_CONFIG=%q\n' "$HOME_CONFIG"
} > "$tmp"
install -m 0600 "$tmp" "$CONF"
rm -f "$tmp"

# Keep the pairing manifest across installer upgrades. On first setup, create
# one initial coordinated pair so the combined restore entry is immediately
# available. Future pairs are created with grub-snapper-create-pair.
if [[ -n $HOME_CONFIG ]]; then
    touch /etc/grub-snapper-restore-pairs
    chmod 0600 /etc/grub-snapper-restore-pairs
    if [[ ! -s /etc/grub-snapper-restore-pairs ]]; then
        "$PAIR_BIN"
    fi
fi

cat > /etc/initramfs-tools/hooks/zz-grub-snapper-restore <<'EOF'
#!/bin/sh

PREREQ=""

prereqs() {
    echo "$PREREQ"
}

case "$1" in
    prereqs)
        prereqs
        exit 0
        ;;
esac

. /usr/share/initramfs-tools/hook-functions

for binary in btrfs blkid; do
    binary_path=$(command -v "$binary") || {
        echo "ERROR: Required binary not found: $binary" >&2
        exit 1
    }

    copy_exec "$binary_path" || exit 1
done
EOF
chmod 0755 /etc/initramfs-tools/hooks/zz-grub-snapper-restore

update-initramfs -u -k all
update-grub
systemctl daemon-reload
systemctl enable --now grub-snapper-restore-watch.service

log "Installation complete."
log "Root config: $ROOT_CONFIG ; UUID: $ROOT_UUID ; subvolume: $ROOT_SUBVOL"
log "Boot UUID: $BOOT_UUID ; kernel: $KERNEL_PATH ; initramfs: $INITRD_PATH"
if [[ -n $HOME_CONFIG ]]; then
    log "Separate /home Snapper config configured: $HOME_CONFIG"
    log "Create future coordinated pairs with: sudo grub-snapper-create-pair"
elif [[ $HOME_FSTYPE == btrfs ]]; then
    log "Separate Btrfs /home found without a Snapper config; combined restore entries are unavailable."
else
    log "/home is part of the root subvolume; root rollback also restores /home."
fi
log "A filesystem watcher refreshes GRUB when Snapper creates or removes snapshots."
log "Reboot and inspect the 'Snapper recovery' GRUB submenu."
log "Destructive restore requires selecting the explicit CONFIRM entry in the GRUB recovery submenu; no initramfs typing is required."
log "SUCCESS: GRUB + Snapper recovery has been installed and configured successfully."
