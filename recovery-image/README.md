# Snapper Recovery Linux image

This directory builds a standalone Ubuntu Casper live recovery ISO. It does
**not** use `live-build`: the builder creates a minimal root filesystem with
`mmdebstrap`, installs packages inside that chroot, creates a SquashFS
filesystem, and assembles a hybrid GRUB2 ISO with `grub-mkrescue`.

## Build host dependencies

On an Ubuntu amd64 build host:

```bash
sudo apt update
sudo apt install mmdebstrap xorriso squashfs-tools grub-common grub-pc-bin grub-efi-amd64-bin mtools
sudo bash ./build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. Override the release or
mirror with environment variables, for example:

```bash
sudo DIST=resolute MIRROR=http://archive.ubuntu.com/ubuntu bash ./build-recovery-iso.sh
```

The build downloads and installs packages inside an isolated root filesystem.
APT is configured for up to **8 parallel downloads**. Downloaded packages are
retained in `build/apt-cache` and reused on subsequent builds. The builder does
not patch or modify the host's dpkg or live-build files.

Generated files:

- `recovery-image/snapper-recovery.iso`
- `recovery-image/snapper-recovery.iso.sha256`

Intermediate root filesystem and ISO staging files are kept under
`recovery-image/build/`. Re-running the script recreates only its generated
`build/rootfs`, `build/iso`, and ISO output; the package cache and source
configuration are preserved.

## Boot support

The ISO is assembled with GRUB2 for legacy BIOS and x86_64 UEFI. The build
requires both `/usr/lib/grub/i386-pc` and
`/usr/lib/grub/x86_64-efi` on the build host. The ISO has been booted in
VirtualBox from virtual optical media.

The repository also provides an EFI-partition installer:
`sudo bash ./scripts/install-efi.sh` from the repository root. It copies the ISO
to `EFI/SnapperRecovery/recovery.iso`, adds a separate GRUB menu generator,
and regenerates GRUB. The ESP must already be mounted and have enough free
space. See the root README for installation and removal instructions.

**Important:** booting this ISO as a file through GRUB loopback is not yet
validated end-to-end. The installer labels the entry experimental until
physical-hardware testing confirms the complete GRUB → ISO → Casper → live
system path.

## Current functionality

- Boots as a standalone Ubuntu live environment using Casper.
- Includes its own kernel, Snapper, Btrfs tools and dialog UI.
- Scans Btrfs filesystems and discovers installed roots containing Snapper
  configuration files.
- Lists snapshots using each installed root's existing configuration.
- Offers a guarded destructive Btrfs-root restore from a selected snapshot.
- Stages the selected snapshot outside the root, then deletes the old root and
  all nested subvolumes before activating the staged snapshot. It retains no backup.
- Does not create, edit or delete Snapper configuration.

## Not implemented yet

Temporary boot from a selected snapshot and combined root + `/home` restore
are not implemented. The destructive root restore path is new and has not yet been validated on a
disposable Btrfs test filesystem. Test it in a VM with
disposable virtual disks before using it on real data.

The restore confirmation requires typing `ERASE ROOT`. It deletes the old
root, nested subvolumes (including nested `/home`) and old Snapper history.
The EFI partition, partition table and partitions outside the selected Btrfs
filesystem remain untouched. No old-root backup is retained. If activation
fails after deletion, the staged snapshot is left at the Btrfs top-level for
manual recovery; do not reboot until it is activated.

Do not use this experimental image as the only recovery mechanism. Test it
with independent backups on a disposable Btrfs VM before relying on it.
