# Snapper Recovery Linux image

This directory builds a separate Ubuntu live recovery ISO. It is not the installed
system's initramfs and does not depend on the installed system's userspace.

## Build

On an Ubuntu build host, install the build dependencies:

```bash
sudo apt install live-build debootstrap xorriso
sudo bash ./build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. Override with
`DIST=` or `ARCH=` if required. The generated ISO is written to
`recovery-image/snapper-recovery.iso`; it is a build artifact and should not
be committed to Git.

The build configures APT to fetch up to **8 packages in parallel**. APT resolves
and downloads the archives for each install transaction before `dpkg` begins
unpacking and configuring them.

The optional Memtest86+ boot entry is disabled; it is not needed for Snapper
recovery and otherwise triggers a separate binary-stage package installation.

The image builder selects `--bootloader grub2`. The plain `grub` setting in
Ubuntu's packaged live-build selects the obsolete `grub-legacy` package and
fails on current Ubuntu. The GRUB2 path uses `grub-pc` to create the BIOS El
Torito boot image. UEFI boot support has not yet been verified or enabled.
The `grub-pc` package is included in the chroot package list so it is installed
during the chroot package phase, while live-build's temporary
`start-stop-daemon` stub is active. This avoids live-build trying to install
GRUB again in its later binary stage.

Ubuntu's `live-build 3.0~a57-1ubuntu54` adds a redundant `/bin/true`
symlink for the merged-`/usr` alias while the same helper already creates a
functional `start-stop-daemon` shell stub with a heredoc. On merged-`/usr`
systems these paths alias, and the symlink can conflict with the heredoc
writer. The builder applies a narrowly scoped temporary patch that removes
only the redundant symlink line and retains the executable shell stub. The
original host helper is restored automatically when the build script exits.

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
