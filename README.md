# GRUB + Snapper destructive recovery for Ubuntu

This project adds a **Snapper recovery** submenu to GRUB for Ubuntu systems using Btrfs and Snapper. It provides read-only inspection entries and explicit destructive restore entries that run from initramfs.

> **Experimental and destructive.** Test on a non-critical installation first and keep independent backups. A restore permanently replaces the selected Btrfs subvolume(s); the current root/home is not backed up by this tool.

## Features

- Detects the active Btrfs root subvolume, its filesystem UUID, the filesystem containing /boot, and the root Snapper configuration.
- Generates read-only emergency-shell entries for root snapshots.
- Generates destructive root-only restore entries that leave a separate /home untouched.
- When /home is a separate Btrfs subvolume, automatically creates a Snapper configuration for it if one does not already exist.
- Creates an initial coordinated root + /home snapshot pair during installation.
- Generates combined destructive restore entries from an explicit pair manifest. Root and home snapshot numbers do not need to match.
- Installs grub-snapper-create-pair for creating future coordinated pairs.
- Runs the restore engine from initramfs before the real root filesystem is mounted.
- Stages selected snapshots outside the subvolumes being replaced before deleting either current target.
- Runs an inotify watcher that detects snapshot creation/removal and refreshes GRUB automatically. It debounces bursts of filesystem events before running `update-grub`.

If /home is part of the root subvolume, restoring root naturally restores /home too; a separate combined entry is unnecessary.

## Requirements

- Ubuntu 26.x with GRUB, systemd, and initramfs-tools.
- Btrfs root mounted as a named subvolume (for example @).
- btrfs-progs, snapper, util-linux, `inotify-tools`, and working `update-grub`. The installer installs `inotify-tools` automatically on Ubuntu if it is missing.
- An existing Snapper configuration with SUBVOLUME="/".
- A working initramfs that can access the Btrfs block device by UUID.

The installer does not create the root Snapper configuration. Configure Snapper for / and create at least one root snapshot before installing.

## Install

```bash
git clone https://github.com/Red--Code/grub_snapper_auto_install.git
cd grub_snapper_auto_install
chmod +x install.sh
sudo ./install.sh
```

When /home is a separate Btrfs subvolume, the installer creates a Snapper config named <root-config>_home (unless a suitable /home config already exists). It then creates one initial coordinated snapshot pair and records the two independent snapshot numbers in /etc/grub-snapper-restore-pairs.

Inspect the detected configuration and generated menu:

```bash
sudo cat /etc/grub-snapper-restore.conf
sudo cat /etc/grub-snapper-restore-pairs
grep -n -A8 -B2 'Snapper recovery' /boot/grub/grub.cfg
systemctl status grub-snapper-restore-watch.service
```

## Create future coordinated snapshots

Use this command whenever you want a matching recovery point for both root and home:

```bash
sudo grub-snapper-create-pair
```

It creates a Snapper snapshot for each configured subvolume, records the pair (root snapshot number and home snapshot number), and refreshes GRUB. The two numbers can differ. The snapshots are created sequentially, not as one atomic cross-subvolume transaction.

Ordinary Snapper timeline snapshots are not automatically paired. They will still appear in the root-only menu, but will not produce a combined root + home restore entry unless they are recorded as a coordinated pair.

## Restore choices

1. **Inspect root snapshot** — boots the selected root snapshot into a read-only emergency shell. It is for inspection, not a normal desktop boot.
2. **Restore root (KEEP /home)** — permanently replaces the root subvolume and leaves a separate /home subvolume untouched.
3. **Restore root + /home** — permanently replaces both subvolumes using the exact pair recorded in /etc/grub-snapper-restore-pairs.

The combined entry names both snapshot numbers so you can verify the pair before selecting it. Restore requires the explicit GRUB CONFIRM entry; there is no interactive initramfs confirmation prompt.

## Safety limits

- The current root and home are **not preserved** and no automatic backup is made.
- Both selected snapshots are validated and staged before the current target subvolumes are deleted.
- Snapper child snapshot subvolumes under each target's .snapshots tree are removed as required to delete the parent subvolume.
- The restore engine refuses nested subvolumes outside the Snapper .snapshots tree.
- A failure after deleting a current subvolume may require manual recovery from the initramfs shell.
- The early version is not validated for multi-device Btrfs RAID, encrypted-root configurations, or unusual nested-subvolume layouts.

Keep independent backups and verify the selected snapshot pair before choosing a destructive entry.

## Uninstall

There is no automated uninstaller yet. To disable the feature:

```bash
sudo systemctl disable --now grub-snapper-restore-watch.service
sudo rm -f /etc/systemd/system/grub-snapper-restore-watch.service
sudo rm -f /usr/local/sbin/grub-snapper-restore-watch
sudo systemctl disable --now grub-snapper-restore-update.path 2>/dev/null || true
sudo rm -f /etc/systemd/system/grub-snapper-restore-update.path
sudo rm -f /etc/systemd/system/grub-snapper-restore-update.service
sudo rm -f /etc/grub.d/41_grub-snapper-restore
sudo rm -f /etc/initramfs-tools/scripts/local-premount/grub-snapper-restore
sudo rm -f /etc/initramfs-tools/hooks/zz-grub-snapper-restore
sudo rm -f /usr/local/sbin/grub-snapper-create-pair
sudo rm -f /etc/grub-snapper-restore.conf
sudo rm -f /etc/grub-snapper-restore-pairs
sudo systemctl daemon-reload
sudo update-initramfs -u -k all
sudo update-grub
```

This does not remove Snapper, its configurations, or any snapshots. In particular, it does not remove the automatically created /home Snapper config or its snapshots; review those separately before deleting them.

## License

No license has been selected yet. Until one is added, normal copyright restrictions apply.
