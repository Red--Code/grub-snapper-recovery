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

# Ubuntu's live-build 3.0~a57-1ubuntu54 can fail with uutils coreutils:
# /bin/cat and /bin/true may be hard links, while lb_chroot_dpkg first creates
# a /bin/true symlink at the merged-/usr start-stop-daemon path and then
# overwrites that same inode with "cat > ...". Temporarily remove only that
# redundant symlink command while building, then restore the host helper.
LIVE_BUILD_HELPER=$(dpkg -L live-build 2>/dev/null | awk '/\/lb_chroot_dpkg$/ { print; exit }')
LIVE_BUILD_HELPER=$(readlink -f "${LIVE_BUILD_HELPER:-/usr/lib/live/build/lb_chroot_dpkg}")
LIVE_BUILD_HELPER_BACKUP=""
restore_live_build_helper() {
    if [[ -n "${LIVE_BUILD_HELPER_BACKUP:-}" && -f "$LIVE_BUILD_HELPER_BACKUP" ]]; then
        cp -a "$LIVE_BUILD_HELPER_BACKUP" "$LIVE_BUILD_HELPER"
        rm -f "$LIVE_BUILD_HELPER_BACKUP"
        LIVE_BUILD_HELPER_BACKUP=""
        log "Restored the original host live-build helper."
    fi
}
trap restore_live_build_helper EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ -f "$LIVE_BUILD_HELPER" ]] &&
   [[ -x /bin/true && -x /bin/cat ]] &&
   [[ $(stat -c '%d:%i' /bin/true) == "$(stat -c '%d:%i' /bin/cat)" ]] &&
   grep -Fq 'ln -fs /bin/true chroot/usr/sbin/start-stop-daemon' "$LIVE_BUILD_HELPER"; then
    LIVE_BUILD_HELPER_BACKUP=$(mktemp "${TMPDIR:-/tmp}/snapper-live-build-dpkg.XXXXXX")
    cp -a "$LIVE_BUILD_HELPER" "$LIVE_BUILD_HELPER_BACKUP"
    sed -i '\\|ln -fs /bin/true chroot/usr/sbin/start-stop-daemon|d' "$LIVE_BUILD_HELPER"
    log "Applied temporary live-build/uutils compatibility workaround."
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
