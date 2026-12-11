#!/usr/bin/env bash
set -Eeuo pipefail

cat >&2 <<'MESSAGE'
The legacy initramfs/per-snapshot installer has been retired.

The project is moving to a standalone Snapper Recovery Linux image.
Build instructions:
  sudo apt install live-build debootstrap xorriso
  sudo bash ./recovery-image/build-recovery-iso.sh

GRUB installation is intentionally not enabled until the generated ISO has
been boot-tested and its storage location can be selected safely.
No system configuration has been changed.
MESSAGE
exit 2
