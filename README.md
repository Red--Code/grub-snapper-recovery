# GRUB + Snapper recovery for Ubuntu on Btrfs

This project adds a **Snapper Recovery** submenu to GRUB and a small Snapper-capable recovery shell inside the Ubuntu initramfs.

> **Experimental.** The recovery console is intended for inspection and manual Snapper operations. The old permanent-restore engine is not exposed in GRUB because it does not yet satisfy the project's backup-first safety requirement. Do not manually invoke its legacy destructive modes.

## What is included

- A GRUB menu entry that boots the existing initramfs into a BusyBox recovery console.
- The Snapper executable and its required shared libraries embedded in that initramfs.
- The existing root Snapper configuration copied into the initramfs at update time.
- A target-aware `snapper` shell function that automatically supplies `--no-dbus`, `--root`, and the detected root configuration.
- Snapshot inspection entries generated from the existing Snapper configuration.
- Manual GRUB menu refresh; no systemd watcher, service, timer, cron job, or background daemon is installed.

## How the recovery console works

GRUB boots the installed kernel and initramfs with a dedicated recovery parameter. Before the installed root is mounted, the initramfs:

1. Mounts the Btrfs filesystem top-level read-only? **No** — it mounts the top-level with the normal Btrfs mount defaults so Snapper can perform explicitly requested operations.
2. Locates the configured root subvolume.
3. Runs Snapper without D-Bus against that target.
4. Opens an interactive BusyBox shell.

The existing Snapper configuration is copied into the initramfs; the installer does not create, edit, or delete Snapper configurations.

Snapper supports `--no-dbus` and `--root` for operating on an alternate root. See the [Snapper command reference](https://snapper.io/manpages/snapper.html).

## Requirements

- Ubuntu with GRUB and `initramfs-tools`.
- Btrfs root mounted as a named subvolume (for example `@`).
- `btrfs-progs`, `snapper`, and `util-linux`.
- An existing Snapper configuration for `/` with `SUBVOLUME="/"`.
- A working initramfs that can access the Btrfs block device by UUID.

No systemd service or watcher is required by this project.

## Install

```bash
git clone https://github.com/Red--Code/grub_snapper_auto_install.git
cd grub_snapper_auto_install
sudo bash ./install.sh
```

The installer detects the existing root Snapper configuration, installs the GRUB menu generator and initramfs scripts, then rebuilds initramfs and GRUB.

It does not create a Snapper configuration for `/home`. Btrfs Assistant or the administrator remains responsible for Snapper configuration management.

## Boot the Snapper recovery console

At GRUB, open **Snapper Recovery → Inspect snapshots (read-only) → Snapper recovery console (BusyBox initramfs)**.

The shell provides a `snapper` function preconfigured for the detected root subvolume and root Snapper configuration:

```bash
snapper list
snapper list --columns number,date,description
snapper create --description "Recovery console test point"
snapper delete 123
```

The function is equivalent to:

```bash
snapper --no-dbus --root "$GSR_ROOT" -c "$GSR_CONFIG" <command>
```

The recovery shell is independent of the installed Ubuntu userspace. Type `exit` to reboot.

**Be careful:** Snapper commands that create or delete snapshots modify the actual Snapper repository. The shell does not silently create snapshots or alter Snapper configuration.

## Refresh the GRUB snapshot list

After creating or deleting snapshots, run:

```bash
sudo bash ./refresh-snapshots.sh
```

This runs `update-grub` from the installed OS. The next GRUB boot will show the updated list. There is no automatic background refresh.

## Safety status

- The recovery console and Snapper binary are included in initramfs.
- Existing Snapper configuration is copied, not modified.
- The `.snapshots` repository is not deleted by the recovery-console path.
- **Permanent restore entries are intentionally disabled.** The legacy restore engine deletes the active root without first preserving it as a bootable backup and can remove nested Snapper subvolumes. It does not meet the project's agreed safety requirements.
- A future permanent restore implementation must first preserve the current root as a bootable top-level Btrfs subvolume, restore the selected snapshot without destroying Snapper's managed `.snapshots` repository, validate the result, and provide recovery entries for preserved backups.

Keep independent backups. Do not treat this experimental recovery console as a substitute for a tested external recovery medium.

## Uninstall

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

This does not remove Snapper, its configurations, or any snapshots.

## License

No license has been selected yet. Until one is added, normal copyright restrictions apply.
