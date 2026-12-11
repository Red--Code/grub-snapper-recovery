#!/usr/bin/env bash
# Build the standalone Snapper Recovery live ISO.
set -Eeuo pipefail

# dpkg maintainer scripts require the administrative sbin directories in PATH.
# Preserve this environment for live-build and its chroot package operations.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
WORK_DIR=${WORK_DIR:-"$ROOT_DIR/build"}
DIST=${DIST:-resolute}
ARCH=${ARCH:-amd64}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[snapper-recovery-build] %s\n' "$*"; }

[[ $EUID -eq 0 ]] || die "Run with sudo."
for cmd in lb debootstrap xorriso; do
    command -v "$cmd" >/dev/null 2>&1 || die "Missing build dependency: $cmd (install live-build, debootstrap and xorriso)."
done
[[ -d "$ROOT_DIR/config" ]] || die "Missing recovery-image/config directory."

# Ubuntu live-build 3.0~a57-1ubuntu54 creates a /bin/true symlink and then
# overwrites the same path with a heredoc script. On merged-/usr systems those
# paths alias; with uutils, /bin/cat and /bin/true may share an inode, causing
# "Text file busy". Keep the executable /bin/true symlink and remove only the
# conflicting heredoc writer for this build. Restore the host helper on exit.
LIVE_BUILD_HELPER=$(dpkg-query -L live-build 2>/dev/null | grep -m1 '/lb_chroot_dpkg$' || true)
[[ -n "$LIVE_BUILD_HELPER" && -f "$LIVE_BUILD_HELPER" ]] ||
    die "Cannot locate live-build's lb_chroot_dpkg helper (package live-build)."
LIVE_BUILD_HELPER_BACKUP=""
restore_live_build_helper() {
    if [[ -n "${LIVE_BUILD_HELPER_BACKUP:-}" && -f "$LIVE_BUILD_HELPER_BACKUP" ]]; then
        cp -a "$LIVE_BUILD_HELPER_BACKUP" "$LIVE_BUILD_HELPER"
        rm -f "$LIVE_BUILD_HELPER_BACKUP"
        LIVE_BUILD_HELPER_BACKUP=""
        log "Restored original live-build helper."
    fi
}
trap restore_live_build_helper EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if grep -Fq 'ln -fs /bin/true chroot/usr/sbin/start-stop-daemon' "$LIVE_BUILD_HELPER" &&
   grep -Fq 'cat > chroot/sbin/start-stop-daemon << EOF' "$LIVE_BUILD_HELPER"; then
    LIVE_BUILD_HELPER_BACKUP=$(mktemp "${TMPDIR:-/tmp}/snapper-live-build-dpkg.XXXXXX")
    cp -a "$LIVE_BUILD_HELPER" "$LIVE_BUILD_HELPER_BACKUP"
    sed -i '/^cat > chroot\/sbin\/start-stop-daemon << EOF$/,/^chmod 755 chroot\/sbin\/start-stop-daemon$/d' "$LIVE_BUILD_HELPER"
    log "Patched $LIVE_BUILD_HELPER: retained the /bin/true stub and removed the conflicting heredoc writer."
else
    log "No duplicate start-stop-daemon symlink/heredoc sequence found in $LIVE_BUILD_HELPER; leaving it unchanged."
fi
mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

# Keep the build definition in source control; only generated live-build state
# lives under build/ and can be safely deleted and regenerated.
cp -a "$ROOT_DIR/config/." "$WORK_DIR/"
lb config \
    --mode ubuntu \
    --distribution "$DIST" \
    --architectures "$ARCH" \
    --binary-images iso-hybrid \
    --bootloader grub \
    --initramfs casper \
    --archive-areas "main universe" \
    --apt-recommends false \
    --apt-options "--yes -oAPT::Get::Max-Parallel-Downloads=8" \
    --debian-installer false \
    --iso-application "Snapper Recovery Linux" \
    --iso-volume "SNAPPER_RECOVERY" \
    --bootappend-live "boot=casper hostname=snapper-recovery username=recovery quiet"

log "Resolving and downloading packages first (up to 8 parallel downloads), then building Ubuntu $DIST ($ARCH) recovery ISO."
lb build

ISO=$(find "$WORK_DIR" -maxdepth 1 -type f -name '*.iso' -print -quit)
[[ -n "$ISO" && -s "$ISO" ]] || die "live-build finished without producing an ISO."
install -D -m 0644 "$ISO" "$ROOT_DIR/snapper-recovery.iso"
log "Created $ROOT_DIR/snapper-recovery.iso"
