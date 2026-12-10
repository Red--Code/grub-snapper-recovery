#!/usr/bin/env bash
set -Eeuo pipefail

APP=grub-snapper-snapshot-updater
DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WATCH_SOURCE="$DIR/watch"
UNIT_SOURCE="$DIR/grub-snapper-snapshot-updater.service"
WATCH_BIN=/usr/local/sbin/grub-snapper-snapshot-watch
UNIT=/etc/systemd/system/grub-snapper-snapshot-updater.service

die() { echo "ERROR: $*" >&2; exit 1; }
log() { printf '[%s] %s\n' "$APP" "$*"; }

[[ $EUID -eq 0 ]] || die "Run with sudo: sudo ./snapshot-updater/install.sh"
command -v systemctl >/dev/null || die "systemd is required."
command -v update-grub >/dev/null || die "GRUB is not installed (update-grub missing)."
[[ -x "$WATCH_SOURCE" || -f "$WATCH_SOURCE" ]] || die "Missing watcher script: $WATCH_SOURCE"
[[ -f "$UNIT_SOURCE" ]] || die "Missing systemd service: $UNIT_SOURCE"

if ! command -v inotifywait >/dev/null 2>&1; then
    command -v apt-get >/dev/null || die "Install inotify-tools with your package manager."
    log "Installing inotify-tools..."
    apt-get update
    apt-get install -y inotify-tools
fi

[[ -d /.snapshots || -d /home/.snapshots ]] ||
    die "No /.snapshots or /home/.snapshots directory found. Configure Snapper first."

install -m 0755 "$WATCH_SOURCE" "$WATCH_BIN"
install -m 0644 "$UNIT_SOURCE" "$UNIT"
systemctl daemon-reload
systemctl enable --now grub-snapper-snapshot-updater.service
log "Installed and started."
log "Check status with: systemctl status grub-snapper-snapshot-updater.service"
log "GRUB is refreshed after snapshot creation/deletion; it cannot refresh while the GRUB menu is already open."
