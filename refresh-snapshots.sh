#!/usr/bin/env bash
# Manually regenerate the GRUB Snapper recovery list.
set -Eeuo pipefail

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

[[ $EUID -eq 0 ]] || die "Run with sudo: sudo bash ./refresh-snapshots.sh"
command -v update-grub >/dev/null 2>&1 || die "update-grub was not found. Is GRUB installed?"
[[ -x /etc/grub.d/41_grub-snapper-restore ]] ||
    die "The GRUB Snapper recovery generator is not installed. Run ./install.sh first."

printf '%s\n' "Refreshing the Snapper recovery entries in GRUB..."
update-grub
printf '\n%s\n' "Done. The GRUB recovery menu will show the current snapshot list on the next boot."
