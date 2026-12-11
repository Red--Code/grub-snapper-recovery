#!/usr/bin/env bash
# Build a standalone Ubuntu Casper recovery ISO without live-build.
set -Eeuo pipefail

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
WORK_DIR=${WORK_DIR:-"$ROOT_DIR/build"}
DIST=${DIST:-resolute}
ARCH=${ARCH:-amd64}
MIRROR=${MIRROR:-http://archive.ubuntu.com/ubuntu}
ROOTFS="$WORK_DIR/rootfs"
ISO_ROOT="$WORK_DIR/iso"
ISO="$WORK_DIR/snapper-recovery.iso"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[snapper-recovery-build] %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "Run with sudo."
[[ "$ARCH" == amd64 ]] || die "This builder currently supports amd64 only."
[[ "$WORK_DIR" != "/" ]] || die "Unsafe WORK_DIR."
for cmd in mmdebstrap chroot mount umount mksquashfs grub-mkrescue xorriso mformat; do
    command -v "$cmd" >/dev/null 2>&1 || die "Missing build dependency: $cmd (install mmdebstrap and the required build tools; mformat is provided by mtools)."
done
[[ -d "$ROOT_DIR/config/includes.chroot" ]] || die "Missing config/includes.chroot."
[[ -d /usr/lib/grub/i386-pc ]] || die "Missing BIOS GRUB modules; install grub-pc-bin."
[[ -d /usr/lib/grub/x86_64-efi ]] || die "Missing UEFI GRUB modules; install grub-efi-amd64-bin."

mkdir -p "$WORK_DIR"
WORK_DIR=$(realpath "$WORK_DIR")
ROOTFS="$WORK_DIR/rootfs"
ISO_ROOT="$WORK_DIR/iso"
ISO="$WORK_DIR/snapper-recovery.iso"
APT_CACHE="$WORK_DIR/apt-cache"
[[ "$ROOTFS" == "$WORK_DIR/rootfs" && "$ISO_ROOT" == "$WORK_DIR/iso" ]] || die "Unsafe build paths."

mounted=()
cleanup_mounts() {
    local i
    for ((i=${#mounted[@]}-1; i>=0; i--)); do
        umount -R "${mounted[i]}" 2>/dev/null || true
    done
}
trap cleanup_mounts EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Only generated build directories are removed. Source configuration is untouched.
rm -rf -- "$ROOTFS" "$ISO_ROOT" "$ISO"
mkdir -p "$ROOTFS" "$ISO_ROOT/casper" "$ISO_ROOT/boot/grub" "$APT_CACHE"

log "Creating minimal Ubuntu $DIST ($ARCH) root filesystem with mmdebstrap (8 parallel downloads; reusing $APT_CACHE)."
mmdebstrap --mode=root --variant=minbase --architectures="$ARCH" \
    --components=main,universe \
    --aptopt='APT::Get::Max-Parallel-Downloads "8"' \
    --aptopt='APT::Keep-Downloaded-Packages "true"' \
    --skip=essential/unlink --skip=cleanup/apt/cache \
    --setup-hook="mkdir -p \"\$1/var/cache/apt/archives\" && cp -a \"$APT_CACHE/.\" \"\$1/var/cache/apt/archives/\"" \
    --customize-hook="mkdir -p \"$APT_CACHE\" && cp -a \"\$1/var/cache/apt/archives/.\" \"$APT_CACHE/\"" \
    "$DIST" "$ROOTFS" "$MIRROR"

cat > "$ROOTFS/etc/apt/sources.list" <<EOF
deb $MIRROR $DIST main universe
deb $MIRROR $DIST-updates main universe
deb http://security.ubuntu.com/ubuntu $DIST-security main universe
EOF
cat > "$ROOTFS/etc/apt/apt.conf.d/99snapper-recovery" <<'EOF'
APT::Get::Max-Parallel-Downloads "8";
APT::Keep-Downloaded-Packages "true";
Acquire::Retries "3";
Acquire::Languages "none";
EOF

# Provide the chroot with working device, proc and sys filesystems.
for fs in dev proc sys; do
    mount --rbind "/$fs" "$ROOTFS/$fs"
    mount --make-rslave "$ROOTFS/$fs"
    mounted+=("$ROOTFS/$fs")
done
rm -f "$ROOTFS/etc/resolv.conf"
cp -L /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

log "Installing the live system, kernel, Casper, Snapper and Btrfs tools."
DEBIAN_FRONTEND=noninteractive chroot "$ROOTFS" apt-get update
DEBIAN_FRONTEND=noninteractive chroot "$ROOTFS" apt-get install -y --no-install-recommends \
    systemd systemd-sysv casper initramfs-tools linux-image-generic \
    snapper btrfs-progs dialog whiptail util-linux udev sudo kmod dbus

log "Adding the recovery UI and its tty1 startup configuration."
cp -a "$ROOT_DIR/config/includes.chroot/." "$ROOTFS/"
chmod 0755 "$ROOTFS/usr/local/sbin/snapper-recovery-ui"
chmod 0755 "$ROOTFS/usr/local/sbin/snapper-recovery-restore"
printf '%s\n' "snapper-recovery" > "$ROOTFS/etc/hostname"
: > "$ROOTFS/etc/machine-id"
mkdir -p "$ROOTFS/var/lib/dbus"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
ln -s /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
chroot "$ROOTFS" systemctl set-default multi-user.target

kernel=$(find "$ROOTFS/boot" -maxdepth 1 -type f -name 'vmlinuz-*' -printf '%f\n' | sort -V | tail -n1)
[[ -n "$kernel" ]] || die "No kernel was installed in the target root."
kernel_version=${kernel#vmlinuz-}
initrd="initrd.img-$kernel_version"
[[ -s "$ROOTFS/boot/$initrd" ]] || die "Missing initramfs for kernel $kernel_version."
chroot "$ROOTFS" update-initramfs -u -k "$kernel_version"

cp "$ROOTFS/boot/$kernel" "$ISO_ROOT/casper/vmlinuz"
cp "$ROOTFS/boot/$initrd" "$ISO_ROOT/casper/initrd"

log "Saving downloaded packages to the persistent cache."
cp -a "$ROOTFS/var/cache/apt/archives/." "$APT_CACHE/"
log "Cleaning the live root and generating the compressed filesystem."
chroot "$ROOTFS" apt-get clean
rm -rf "$ROOTFS/var/lib/apt/lists/"*
rm -f "$ROOTFS/etc/resolv.conf"
cleanup_mounts
mounted=()
mksquashfs "$ROOTFS" "$ISO_ROOT/casper/filesystem.squashfs" \
    -noappend -comp xz -b 1M -e boot

cat > "$ISO_ROOT/boot/grub/grub.cfg" <<'EOF'
set timeout=8
set default=0

menuentry "Snapper Recovery Linux" {
    search --no-floppy --file --set=root /casper/filesystem.squashfs
    linux /casper/vmlinuz boot=casper hostname=snapper-recovery username=recovery quiet ---
    initrd /casper/initrd
}

menuentry "Snapper Recovery Linux (safe graphics)" {
    search --no-floppy --file --set=root /casper/filesystem.squashfs
    linux /casper/vmlinuz boot=casper hostname=snapper-recovery username=recovery nomodeset ---
    initrd /casper/initrd
}
EOF

log "Creating a hybrid BIOS + UEFI bootable ISO with GRUB2."
grub-mkrescue -o "$ISO" "$ISO_ROOT" -- -volid SNAPPER_RECOVERY
[[ -s "$ISO" ]] || die "GRUB did not produce an ISO."
install -D -m 0644 "$ISO" "$ROOT_DIR/snapper-recovery.iso"
sha256sum "$ROOT_DIR/snapper-recovery.iso" | tee "$ROOT_DIR/snapper-recovery.iso.sha256"
log "Created $ROOT_DIR/snapper-recovery.iso"
