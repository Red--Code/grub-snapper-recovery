# GRUB + Snapper destructive recovery for Ubuntu

This project adds an organized **Snapper Recovery** submenu to GRUB for Ubuntu systems using Btrfs and Snapper. It provides read-only snapshot inspection entries and explicit destructive restore entries.

> **Experimental and destructive.** Test on a non-critical installation first and keep independent backups. A restore permanently replaces the selected Btrfs subvolume(s); this tool does not preserve the current root or home.

## Components are separate

There are two independent components:

- **GRUB recovery installer** — installs the GRUB menu generator and initramfs restore engine. It does not install a snapshot watcher or the `inotify-tools` package.
- **Snapshot list updater** — optional, separately installed service that watches Snapper snapshot directories and runs `update-grub` after snapshots are created or removed.

You can install, update, or uninstall the updater without reinstalling the GRUB recovery component.

## Features

- Detects the active Btrfs root subvolume, filesystem UUID, filesystem containing `/boot`, and root Snapper configuration.
- Organizes GRUB recovery choices into separate **Inspect**, **Restore root only**, and **Restore root + /home** submenus.
- Shows each snapshot's number, date, and description in the menu.
- Provides read-only emergency-shell entries for root snapshots.
- Provides destructive root-only restore entries that leave a separate `/home` subvolume untouched.
- When `/home` is a separate Btrfs subvolume, creates a Snapper configuration for it if needed and supports coordinated root + home snapshot pairs.
- Uses the exact root and home snapshot numbers recorded in the pair manifest; the two numbers do not need to match.
- Runs the restore engine from initramfs before the real root filesystem is mounted.

If `/home` is part of the root subvolume, restoring root naturally restores `/home` too; a separate combined entry is unnecessary.

## Requirements

- Ubuntu with GRUB, systemd, and initramfs-tools.
- Btrfs root mounted as a named subvolume (for example `@`).
- `btrfs-progs`, `snapper`, and `util-linux`.
- An existing Snapper configuration with `SUBVOLUME="/"`.
- A working initramfs that can access the Btrfs block device by UUID.

The recovery installer does not create the root Snapper configuration. Configure Snapper for `/` and create at least one root snapshot first.

## 1. Install GRUB recovery

```bash
git clone https://github.com/Red--Code/grub_snapper_auto_install.git
cd grub_snapper_auto_install
sudo bash ./install.sh
```

When `/home` is a separate Btrfs subvolume, the installer creates a Snapper config named `<root-config>_home` unless a suitable `/home` config already exists. It also creates an initial coordinated snapshot pair and records the two snapshot numbers in `/etc/grub-snapper-restore-pairs`.

The recovery installer refreshes initramfs and GRUB. It does **not** install or enable the optional automatic snapshot updater.

## 2. Install automatic snapshot-list updates (optional)

From the repository directory:

```bash
sudo bash ./snapshot-updater/install.sh
```

This separate installer installs `inotify-tools`, adds a systemd service, and starts watching `/.snapshots` and `/home/.snapshots` when present.

Check it with:

```bash
systemctl status grub-snapper-snapshot-updater.service
```

The updater refreshes the GRUB configuration after snapshot creation or deletion, so the next time GRUB opens it has the latest list. **GRUB cannot regenerate its menu while the menu is already open or precisely when a submenu is selected.**

To remove only the updater:

```bash
sudo bash ./snapshot-updater/uninstall.sh
```

This does not remove Snapper, snapshots, or the GRUB recovery component.

## Create future coordinated snapshots

When `/home` is a separate Btrfs subvolume, create a coordinated root + home recovery point with:

```bash
sudo grub-snapper-create-pair
```

It creates a Snapper snapshot for each configured subvolume, records the pair (root snapshot number and home snapshot number), and refreshes GRUB. The two numbers can differ. The snapshots are created sequentially, not as one atomic cross-subvolume transaction.

Ordinary Snapper snapshots are listed for root-only recovery. They do not produce a combined root + home entry unless they are recorded as a coordinated pair.

## GRUB recovery menu

The menu is organized as:

- **1. Inspect snapshots (read-only)** — boots the selected root snapshot into a read-only emergency shell for inspection.
- **2. Restore root only (keep separate /home)** — permanently replaces the root subvolume and leaves a separate `/home` subvolume untouched.
- **3. Restore root + /home (DESTRUCTIVE)** — permanently replaces both subvolumes using the exact pair recorded in `/etc/grub-snapper-restore-pairs`.

The combined entry shows both snapshot numbers and dates. The destructive entries are explicitly labeled. Select them only when you intend to replace the corresponding live subvolume(s).

## Safety limits

- The current root and home are **not preserved** and no automatic backup is made.
- The restore engine validates and stages the selected snapshots before deleting the current target subvolumes.
- Nested Snapper snapshot subvolumes under each target's `.snapshots` tree are removed as required to delete the parent subvolume.
- The restore engine refuses nested subvolumes outside the Snapper `.snapshots` tree.
- A failure after deleting a current subvolume may require recovery from external media.
- Multi-device Btrfs RAID, encrypted-root configurations, and unusual nested-subvolume layouts are not validated.

Keep independent backups and verify the selected snapshot(s) before choosing a destructive entry.

## Uninstall GRUB recovery

There is no automated recovery-component uninstaller yet. To disable the recovery entries and restore hook:

```bash
sudo rm -f /etc/grub.d/41_grub-snapper-restore
sudo rm -f /etc/initramfs-tools/scripts/local-premount/grub-snapper-restore
sudo rm -f /etc/initramfs-tools/hooks/zz-grub-snapper-restore
sudo rm -f /usr/local/sbin/grub-snapper-create-pair
sudo rm -f /etc/grub-snapper-restore.conf
sudo rm -f /etc/grub-snapper-restore-pairs
sudo update-initramfs -u -k all
sudo update-grub
```

This does not remove Snapper, its configurations, or any snapshots. It also does not remove the optional snapshot updater; use its own uninstaller if you installed it. Review the automatically created `/home` Snapper configuration separately before deleting it.

## License

No license has been selected yet. Until one is added, normal copyright restrictions apply.
