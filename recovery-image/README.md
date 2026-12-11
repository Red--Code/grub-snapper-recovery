# Snapper Recovery Linux image

This directory builds a standalone Ubuntu Casper live recovery ISO. It does
**not** use `live-build`: the builder creates a minimal root filesystem with
`debootstrap`, installs packages inside that chroot, creates a SquashFS
filesystem, and assembles a hybrid GRUB2 ISO with `grub-mkrescue`.

## Build host dependencies

On an Ubuntu amd64 build host:

```bash
sudo apt update
sudo apt install debootstrap xorriso squashfs-tools grub-common grub-pc-bin grub-efi-amd64-bin
sudo bash ./build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. Override the release or
architecture mirror with environment variables, for example:

```bash
sudo DIST=resolute MIRROR=http://archive.ubuntu.com/ubuntu bash ./build-recovery-iso.sh
```

The build downloads and installs packages inside an isolated root filesystem.
APT is configured for up to **8 parallel downloads**. It does not patch or
modify the host's dpkg or live-build files.

Generated files:

- `recovery-image/snapper-recovery.iso`
- `recovery-image/snapper-recovery.iso.sha256`

Intermediate root filesystem and ISO staging files are kept under
`recovery-image/build/`. Re-running the script recreates only its generated
`build/rootfs`, `build/iso`, and ISO output; it does not alter source
configuration.

## Boot support

The ISO is assembled with GRUB2 for legacy BIOS and x86_64 UEFI. The build
requires both `/usr/lib/grub/i386-pc` and
`/usr/lib/grub/x86_64-efi` on the build host. This produces a hybrid ISO,
but actual booting still needs to be tested on physical BIOS and UEFI systems.

## Current functionality

- Boots as a standalone Ubuntu live environment using Casper.
- Includes its own kernel, Snapper, Btrfs tools and dialog UI.
- Scans Btrfs filesystems and discovers installed roots containing Snapper
  configuration files.
- Lists snapshots using each installed root's existing configuration.
- Does not create, edit or delete Snapper configuration.
- Does not modify snapshots or perform a restore.

## Not implemented yet

Temporary boot from a selected snapshot and permanent restore are deliberately
not offered. Permanent restore requires a verified backup-first transaction,
including explicit handling of nested Btrfs subvolumes such as
`@/.snapshots`. The current UI is inspection-only.

The image must be built and boot-tested before an installer or GRUB entry is
enabled. Do not use this experimental image as the only recovery mechanism.
