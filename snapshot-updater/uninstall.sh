#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
systemctl disable --now grub-snapper-snapshot-updater.service 2>/dev/null || true
rm -f /etc/systemd/system/grub-snapper-snapshot-updater.service
rm -f /usr/local/sbin/grub-snapper-snapshot-watch
systemctl daemon-reload
echo "Snapshot updater removed. Snapper snapshots and GRUB recovery entries were not changed."
