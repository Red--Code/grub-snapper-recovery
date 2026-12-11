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

Ubuntu's `live-build 3.0~a57-1ubuntu54` can create a `/bin/true` symlink
for the temporary `start-stop-daemon` stub and then overwrite that same path
with a heredoc. On merged-`/usr` systems using uutils, `/bin/cat` and
`/bin/true` may share an inode, causing a `Text file busy` failure. The
builder applies a narrowly scoped temporary patch that keeps the executable
`/bin/true` symlink and removes the conflicting heredoc writer. The original
host helper is restored automatically when the build script exits.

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
