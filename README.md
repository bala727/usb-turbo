# usb-turbo

[![CI](https://github.com/bala727/usb-turbo/actions/workflows/ci.yml/badge.svg)](https://github.com/bala727/usb-turbo/actions/workflows/ci.yml)
![Bash](https://img.shields.io/badge/Bash-121011?logo=gnu-bash&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-FCC624?logo=linux&logoColor=black)

**Fast, safe copies to USB drives, and automatic backups when a drive is plugged in.**

usb-turbo tells you why a copy is slow (a USB 3 stick in a USB 2 port, a bad cable), copies
with progress and resumes where it stopped, waits until the data has really reached the drive,
checks it, and powers the drive off so it is safe to unplug. You can also name a drive once and
have your folders backed up to it every time you plug it in.

```text
$ usb-turbo devices
/dev/sdb  Kingston DataTraveler 3.0  57.7GB
  port 2-1   link USB 2.0 (480 Mbps)   drive USB 3.2
  sdb1       vfat   KINGSTON       /media/me/KINGSTON
  ! This USB 3 drive is running at USB 2 speed (about 40 MB/s at most). Plug it into a USB 3 port (often blue or marked SS) or use a USB 3 cable.
  ! FAT32 cannot hold files of 4 GB or more. Reformat as exFAT if you need to copy big files.

$ usb-turbo copy ~/Videos/trip /media/me/KINGSTON --verify
Copying 214 file(s), 9.8GB to /media/me/KINGSTON (vfat), link USB 2.0 (480 Mbps)
✔ Copied 214 file(s), 9.8GB in 0:04:31 (37.0MB/s, flush included)
Verifying: re-reading the copies from the drive…
✔ Verified: every file matches the source.
To unplug safely: usb-turbo eject "/media/me/KINGSTON"
```

## Features

- **Finds the slow link.** `devices` reads each drive's real link speed from the kernel and warns when a USB 3 drive is stuck at USB 2 speed.
- **Resumable copies.** Run the same `copy` again after an interruption or an unplug: finished files are skipped and half-copied ones continue from where they stopped.
- **Honest progress and speed.** At the end it waits until the write cache has actually been flushed to the drive and shows how much is left. The speed it reports includes the flush.
- **Checks before copying:**
  - free space, counting only what still needs copying
  - files over 4 GB on a FAT32 drive, listed by name, before anything is written
- **Real verification.** `--verify` drops the copies from the page cache and re-reads them from the drive, so checksums are not served from memory.
- **Safe eject.** `eject` flushes, unmounts every partition and powers the drive off. It refuses to touch drives that are not on USB.
- **Port reset.** `reset` revives a drive that stopped responding by resetting its USB port. It refuses while a drive on that port is mounted.
- **Speed test.** `bench` measures real write and read speed, bypassing the cache.
- **Automatic backups.** `auto add BACKUP ~/Documents` copies your folders to the drive labelled `BACKUP` whenever it is mounted, with a desktop notification when done.
- **One file, few dependencies.** Bash, rsync, udisks2 and standard tools. Tested in CI without USB hardware.

## Install

```bash
git clone https://github.com/bala727/usb-turbo.git
cd usb-turbo
./install.sh            # → /usr/local/bin  (or: ./install.sh --user → ~/.local/bin)
```

## Commands

| Command | What it does |
|---|---|
| `devices` | List USB drives with port, link speed, filesystems and warnings (the default). Exits `1` if none are plugged in. |
| `copy SOURCE... DEST` | Copy files and folders into `DEST`, like `cp -r`. Options: `-n/--dry-run`, `--verify`, `--notify`. |
| `eject DEVICE\|FOLDER` | Flush, unmount and power off, e.g. `eject /dev/sdb` or `eject /media/me/STICK`. |
| `bench FOLDER [--size MB]` | Write and read a test file (default 256 MB) on the drive and report the speeds. |
| `reset DEVICE\|PORT` | Reset a USB port (needs root). `--dry-run` shows the port; `--force` resets even if mounted. |
| `auto add LABEL SOURCE... [--to FOLDER]` | Back up the sources into `FOLDER` (default `usb-turbo-backup`) on the drive labelled `LABEL`. |
| `auto list` / `auto remove LABEL` | Show or remove automatic backups. |
| `auto enable` / `auto disable` | Start or stop the background watcher (a systemd user service). |
| `watch [--once] [--interval S]` | Run the watcher in the foreground. |

Exit codes: `0` success, `1` error, `3` verification found differences, `130` interrupted.

## Automatic backups

```bash
usb-turbo auto add BACKUP ~/Documents ~/Pictures --to laptop
usb-turbo auto enable
```

From then on, whenever a drive whose filesystem label is `BACKUP` is mounted (your desktop
mounts it when you plug it in), usb-turbo copies `Documents` and `Pictures` into
`laptop/` on it and shows a notification. A drive is backed up once each time it is plugged in.

- Jobs are stored in `~/.config/usb-turbo/auto.conf`, one per line, tab-separated.
- Watcher logs: `journalctl --user -u usb-turbo -f`
- Find or set a drive's label with `usb-turbo devices`, or in the Disks app.

The backup only adds and updates files. It never deletes anything on the drive.

## How it copies

- `rsync` with `--partial --append-verify`: an interrupted file is continued, then checked against the source, and copied again if it differs.
- On FAT, exFAT and NTFS, timestamps are compared with a 2-second tolerance so that files already copied are not copied again. Symlinks and permissions are skipped there, because those filesystems cannot store them.
- On Linux filesystems such as ext4, symlinks and permissions are kept.

## Testing

```bash
bash tests/test.sh
```

The suite fakes USB drives with a sysfs tree (`USB_TURBO_SYSFS`) and stub `lsblk`, `findmnt`,
`df` and `udisksctl` commands. It checks:
- speed detection and warnings
- copy, resume, dry run, verification and the free-space and FAT32 checks
- that eject and reset refuse internal disks and mounted drives
- benchmarks
- automatic backups and the command-line interface

## License

[MIT](LICENSE)
