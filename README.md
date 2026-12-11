# GRUB Snapper Recovery

**GRUB Snapper Recovery** is evolving into a standalone Linux recovery environment
for Ubuntu systems using Btrfs and Snapper.

The design separates recovery from the installed operating system:

- **GRUB2** boots the standalone recovery ISO.
- **Snapper Recovery Linux** runs its own kernel and Ubuntu Casper live userspace.
- The recovery UI discovers Btrfs filesystems, installed roots and Snapper
  configurations at boot time.
- Snapshot lists are queried at runtime; no GRUB snapshot list refresh or
  background watcher is needed.
- Existing Snapper configurations remain owned by Btrfs Assistant or the
  administrator. This project does not create, edit or delete them.

> **Experimental:** the standalone image builder and inspection UI are an
> initial implementation. BIOS and UEFI ISO boot support is configured but has
> not yet been verified on target hardware. Snapshot inspection is read-only.
> Temporary snapshot boot and permanent restore are not enabled.

## Build the recovery image

See [recovery-image/README.md](recovery-image/README.md).

On an Ubuntu amd64 build host:

```bash
sudo apt update
sudo apt install debootstrap xorriso squashfs-tools grub-common grub-pc-bin grub-efi-amd64-bin
sudo bash ./recovery-image/build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. The builder uses
`debootstrap`, a package installation inside the target chroot, Casper,
SquashFS and `grub-mkrescue`; it no longer uses live-build. The generated ISO
and SHA256 file are written under `recovery-image/` and are intentionally not
tracked by Git.

## Current status

| Component | Status |
|---|---|
| Standalone Ubuntu live root filesystem | Built with debootstrap |
| Own kernel and Casper initramfs | Included by the builder; boot test pending |
| BIOS GRUB2 boot image | Configured; boot test pending |
| x86_64 UEFI GRUB2 boot image | Configured; boot test pending |
| Runtime Btrfs and Snapper root discovery | Initial implementation; needs hardware testing |
| Snapshot listing | Read-only UI |
| Temporary boot from snapshot | Not implemented |
| Backup-first permanent restore | Not implemented |

## Safety

No permanent restore option is exposed. A safe implementation must preserve the
current root as an independently bootable backup, verify the backup, handle
nested subvolumes such as `@/.snapshots`, and validate the restored system
before changing the boot configuration.

Do not experiment with destructive Btrfs operations on your only copy of
important data. Keep an independent backup and test the recovery medium before
relying on it.

## Legacy files

The earlier initramfs-based recovery implementation remains in the repository
for reference only. The old installer is disabled; do not use its legacy
per-snapshot GRUB entries or restore scripts.

## Credits

- **Project owner and maintainer:** [Red--Code](https://github.com/Red--Code).
- **AI-assisted design and implementation:** [ChatGPT by OpenAI](https://openai.com/)
  (GPT-6) assisted with the recovery architecture, build scripts, UI and
  documentation.

The repository owner remains responsible for review, testing, maintenance and
releases. AI assistance is not a substitute for testing on the target hardware
and filesystem.
