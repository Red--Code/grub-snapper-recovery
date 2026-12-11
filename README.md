# GRUB Snapper Recovery

**GRUB Snapper Recovery** is a standalone Linux recovery environment for systems
using Btrfs and Snapper.

- GRUB2 boots a standalone Ubuntu Casper live ISO.
- The recovery environment runs its own kernel and userspace.
- The recovery UI discovers Btrfs filesystems, installed roots and Snapper
  configurations at boot time.
- Snapshot lists are queried at runtime; no GRUB snapshot-list refresh or
  background watcher is needed.
- Existing Snapper configurations remain owned by Btrfs Assistant or the
  administrator. This project does not create, edit or delete them.

> **Experimental:** the ISO has booted in VirtualBox from virtual optical media.
> Booting the ISO as a file through GRUB loopback, and booting on physical
> hardware, still require validation. A guarded root-only restore action is
> now implemented but has not yet been validated on a disposable Btrfs test
> system or physical hardware.

## Build the recovery image

On an Ubuntu amd64 build host:

```bash
sudo apt update
sudo apt install mmdebstrap xorriso squashfs-tools grub-common grub-pc-bin grub-efi-amd64-bin mtools
sudo bash ./recovery-image/build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. The builder uses
mmdebstrap, package installation inside the target chroot, Casper, SquashFS and
`grub-mkrescue`. A persistent package cache is kept in
`recovery-image/build/apt-cache`. The generated ISO and SHA256 file are written
under `recovery-image/` and are intentionally not tracked by Git.

## Install the ISO on the EFI System Partition

The installer stores the ISO at:

```text
EFI/SnapperRecovery/recovery.iso
```

The EFI System Partition (ESP) must already be mounted. The installer does not
format, resize, or mount partitions automatically. It checks that the target
is FAT and has room for the ISO plus 64 MiB of headroom. FAT32's per-file limit
also applies.

From the repository root, after building the ISO:

```bash
sudo bash ./scripts/install-efi.sh
```

If the ESP is mounted somewhere other than `/boot/efi` or `/efi`, pass its
mount point explicitly:

```bash
sudo bash ./scripts/install-efi.sh /path/to/efi
```

The installer creates a separate `/etc/grub.d/41_snapper-recovery` script and
regenerates GRUB. It does not edit `/etc/default/grub` or existing GRUB menu
scripts. It refuses to overwrite an existing recovery installation.

To remove the integration:

```bash
sudo bash ./scripts/uninstall-efi.sh
```

The uninstaller removes only the dedicated GRUB script and
`EFI/SnapperRecovery/recovery.iso`; it leaves unrelated ESP contents intact.
If needed, pass the ESP mount point as the first argument here too.

### Loopback boot test status

The generated entry uses GRUB loopback to read `casper/vmlinuz` and
`casper/initrd` from the ISO, then passes Casper
`iso-scan/filename=/EFI/SnapperRecovery/recovery.iso` so the initramfs can
locate the ISO and mount its SquashFS. This is the intended Ubuntu Casper
loopback method, but it is **not yet validated on this project's image or
target hardware**. Treat the entry as experimental until tested end-to-end.

## Current status

| Component | Status |
|---|---|
| Standalone Ubuntu live root filesystem | Built |
| Own kernel and Casper initramfs | Included |
| BIOS and x86_64 UEFI ISO boot | Built; VirtualBox optical boot verified |
| Runtime Btrfs and Snapper root discovery | Initial implementation; hardware testing pending |
| Snapshot listing | Implemented |
| Destructive Btrfs root restore | Implemented; deletes old root and nested subvolumes; requires disposable-filesystem testing |
| Root + /home restore | Not implemented; requires a matching /home Snapper configuration |
| EFI ISO installer and uninstaller | Added; loopback boot validation pending |
| Temporary boot from snapshot | Not implemented |

## Safety

The destructive Btrfs-root restore requires typing `ERASE ROOT`. It first
creates a writable staging snapshot at the Btrfs top-level, outside the
installed root. It then deletes every nested subvolume under the current root
(including the old `.snapshots` history and any nested `/home`) and deletes
the old root subvolume itself. Finally, it renames the staged selected snapshot
into the original root's place. No old-root backup is retained.

Only the selected Btrfs root is modified. The partition table, EFI system
partition, and partitions outside this Btrfs filesystem are not touched. A
separate `/home` partition or subvolume outside the selected root is not
deleted.

This operation is intentionally destructive and **must be tested on a
disposable Btrfs VM first**. If an error occurs after the old root has been
deleted, the staged snapshot is deliberately left at the Btrfs top-level for
manual recovery; do not reboot until the root has been reactivated. Keep an
independent backup and do not rely on this experimental image as your only
recovery mechanism.

Do not experiment with destructive Btrfs operations on your only copy of
important data. Keep an independent backup and test the recovery medium before
relying on it.

## Legacy files

The earlier initramfs-based recovery implementation remains in the repository
for reference only. The legacy per-snapshot GRUB entries and restore scripts
are not used by the standalone ISO installer.

## Credits

- **Project owner and maintainer:** [Red--Code](https://github.com/Red--Code).
- **AI-assisted design and implementation:** [ChatGPT by OpenAI](https://openai.com/)
  assisted with the recovery architecture, build scripts, UI and documentation.

The repository owner remains responsible for review, testing, maintenance and
releases. AI assistance is not a substitute for testing on target hardware and
filesystems.
