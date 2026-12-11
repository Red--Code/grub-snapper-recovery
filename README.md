# GRUB Snapper Recovery

**GRUB Snapper Recovery** is evolving into a standalone Linux recovery environment
for Ubuntu systems using Btrfs and Snapper.

The design separates recovery from the installed operating system:

- **GRUB** provides one entry that boots the recovery ISO.
- **Snapper Recovery Linux** runs its own kernel and Ubuntu live userspace.
- The recovery UI discovers Btrfs filesystems, installed roots and Snapper
  configurations at boot time.
- Snapshot lists are queried at runtime; no GRUB snapshot list refresh or
  background watcher is needed.
- Existing Snapper configurations remain owned by Btrfs Assistant or the
  administrator. This project does not create, edit or delete them.

> **Experimental:** the standalone image builder and inspection UI are an
> initial implementation. The ISO has not yet been boot-tested on a target
> machine. Snapshot inspection is read-only. Temporary snapshot boot and
> permanent restore are not enabled.

## Build the recovery image

See [recovery-image/README.md](recovery-image/README.md).

On an Ubuntu build host:

```bash
sudo apt install live-build debootstrap xorriso
sudo bash ./recovery-image/build-recovery-iso.sh
```

The default target is Ubuntu 26.04 (Resolute), amd64. The generated ISO is
written to `recovery-image/snapper-recovery.iso` and is intentionally not
tracked by Git.

## Current status

| Component | Status |
|---|---|
| Standalone Ubuntu live image definition | Initial implementation |
| Own kernel and recovery userspace | Provided by live-build/Casper |
| Runtime Btrfs and Snapper root discovery | Initial implementation; needs hardware testing |
| Snapshot listing | Read-only UI |
| GRUB ISO boot integration | Not implemented yet |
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
