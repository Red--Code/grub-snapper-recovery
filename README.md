# GRUB + Snapper destructive recovery for Ubuntu

This project adds a **Snapper recovery** submenu for Ubuntu systems whose root filesystem is Btrfs and managed by Snapper. It provides read-only emergency inspection entries and initramfs-time restore entries.

> **Status: early/experimental.** Shell syntax and systemd-unit checks pass in GitHub Actions, but the scripts have not yet been validated against your machine or a representative range of Ubuntu 26 installations. Do not use the destructive entries on your only copy of important data until you have tested them and verified independent backups.

## What it currently does

- Detects the active Btrfs root subvolume, its filesystem UUID, the filesystem containing `/boot`, the current GRUB kernel/initramfs path convention, and the Snapper configuration for `/`.
- Adds a **Snapper recovery** submenu to GRUB.
- Generates a read-only emergency-shell entry for each root Snapper snapshot. This is for inspecting files and diagnosing a failed update; it is not a normal graphical desktop boot.
- Generates one destructive root-restore entry for each root Snapper snapshot.
- Adds a root + separate `/home` restore entry only when a `/home` Snapper config exists and it contains the **same snapshot number** as the root config. It does not guess a matching snapshot by date.
- Runs the restore engine from initramfs before the real root filesystem is mounted.
- Stages the chosen snapshot outside the subvolume being replaced, then replaces the target subvolume. The current root is **not preserved**.
- Requires typing `RESTORE` at the initramfs prompt before making changes.
- Watches the Snapper snapshot directories with a systemd path unit and runs `update-grub` when they change.
- Leaves the EFI System Partition and the filesystem containing `/boot` untouched.

If `/home` is part of the root subvolume, a root restore naturally restores it too. If `/home` is a separate Btrfs subvolume and no matching Snapper home snapshot is available, the root-only entry leaves it alone.

## Requirements

- Ubuntu 26.x with GRUB and systemd.
- Btrfs root filesystem mounted as a named subvolume (for example `@`).
- `btrfs-progs`, `snapper`, `initramfs-tools`, `util-linux`, and working `update-grub`.
- A Snapper configuration whose `SUBVOLUME` is `/`.
- A working initramfs that can see the Btrfs block device by UUID.

The installer does **not** create or configure Snapper snapshots. Configure Snapper and create at least one root snapshot before installing this project.

## Install

Download the repository and run:

```bash
git clone https://github.com/Red--Code/grub_snapper_auto_install.git
cd grub_snapper_auto_install
chmod +x install.sh
sudo ./install.sh
```

The installer intentionally stops if it cannot identify the active root Btrfs subvolume, the `/boot` filesystem UUID, a kernel/initramfs path from the existing GRUB configuration, or the root Snapper config. Review its output and inspect the generated menu:

```bash
sudo cat /etc/grub-snapper-restore.conf
grep -n -A8 -B2 'Snapper recovery' /boot/grub/grub.cfg
systemctl status grub-snapper-restore-update.path
```

Reboot and choose **Snapper recovery** in GRUB. Choose **Inspect root snapshot** to enter a read-only emergency shell, or choose a restore entry to replace a subvolume. Read the initramfs warning carefully; type `RESTORE` only if you intend to permanently replace the selected subvolume.

## Separate /home behavior

There are two restore modes:

1. **Restore root:** replaces the root subvolume. A separate sibling `/home` subvolume is not touched. If `/home` is part of the root subvolume, it is restored as part of root.
2. **Restore root + /home:** replaces both subvolumes, but is offered only when a separate Snapper `/home` config contains the same numeric snapshot ID as the root snapshot.

The numeric-ID match is deliberately conservative. Snapper configs created independently often have different numbering. This project will omit the combined entry rather than pair unrelated snapshots. Create coordinated snapshots with matching IDs only if you have a process that guarantees they represent the same point in time.

## Safety limits

The restore engine validates both snapshots before changing anything and stages the selected snapshot at the Btrfs top level first. It removes nested Snapper snapshot subvolumes under the selected target's `.snapshots` tree because Btrfs will not delete a parent subvolume while child subvolumes remain.

It refuses targets containing nested subvolumes outside that Snapper tree (for example a separate `@var`). It also refuses a `/home` subvolume nested inside the root subvolume. Those layouts need a more specific rollback policy and must not be handled by deleting the parent blindly.

**The restore is destructive.** There is no automatic backup of the current root or home, and a failure after the old subvolume has been deleted may require manual recovery from the initramfs shell. Keep a separate backup and test on a non-critical installation first.

The read-only entry boots the selected snapshot into systemd's emergency target and masks the normal root-remount service. It is intended for inspection, not a fully operational desktop session. This early version is not yet validated for multi-device Btrfs RAID, encrypted-root configurations, unusual mount layouts, or systems with separate nested subvolumes other than Snapper's `.snapshots` tree. It does not install a separate rescue operating system.

## Files

- `install.sh` — detects the current layout, installs the scripts, rebuilds initramfs and GRUB, and enables the watcher.
- `grub.d/41_grub-snapper-restore` — generates read-only inspection and destructive restore entries.
- `initramfs/grub-snapper-restore` — performs the selected restore before mounting root.
- `systemd/grub-snapper-restore-update.path` and `.service` — refresh GRUB when snapshot directories change.
- `.github/workflows/validate.yml` — checks shell syntax and systemd unit syntax on pushes and pull requests.

## Uninstall

There is no automated uninstaller yet. To disable the feature:

```bash
sudo systemctl disable --now grub-snapper-restore-update.path
sudo rm -f /etc/systemd/system/grub-snapper-restore-update.path
sudo rm -f /etc/systemd/system/grub-snapper-restore-update.service
sudo rm -f /etc/grub.d/41_grub-snapper-restore
sudo rm -f /etc/initramfs-tools/scripts/local-premount/grub-snapper-restore
sudo rm -f /etc/initramfs-tools/hooks/zz-grub-snapper-restore
sudo rm -f /etc/grub-snapper-restore.conf
sudo systemctl daemon-reload
sudo update-initramfs -u -k all
sudo update-grub
```

This does not remove Snapper, its configurations, or any snapshots.

## License

No license has been selected yet. Until one is added, normal copyright restrictions apply.
