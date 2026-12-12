#!/usr/bin/env bash
# shellcheck disable=SC2016  # the bash -c checks expand their own $1/$2
# Tests for usb-turbo. No USB hardware needed: drives are faked with a sysfs tree
# (USB_TURBO_SYSFS) and stub lsblk/findmnt/udisksctl/df commands. Run: tests/test.sh
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
UT="$ROOT/usb-turbo"
WORK=$(mktemp -d)
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT
export XDG_CONFIG_HOME="$WORK/xdg"

PASS=0 FAIL=0
pass() { PASS=$((PASS + 1)); printf '  \e[32m✔\e[0m %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  \e[31m✘ %s\e[0m\n' "$1"; [[ -n ${2:-} ]] && printf '%s\n' "$2" | sed 's/^/      /'; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name" "${out:-}"; fi; }
has() { grep -qF -- "$1" <<<"$out"; }
section() { printf '\n\e[1m%s\e[0m\n' "$1"; }
ut() { "$UT" "$@" 2>&1; }

# ---------- stub commands ----------------------------------------------------
BIN="$WORK/bin"
mkdir -p "$BIN"
for c in lsblk findmnt df; do
    printf '#!/bin/bash\nREAL=%q\n' "$(command -v "$c")" >"$BIN/$c"
done
cat >>"$BIN/lsblk" <<'EOF'
if [[ -n ${FAKE_LSBLK:-} ]]; then d=${!#}; cat "$FAKE_LSBLK/${d##*/}" 2>/dev/null; exit 0; fi
exec "$REAL" "$@"
EOF
cat >>"$BIN/findmnt" <<'EOF'
if [[ -n ${FAKE_FS:-} && $* == *FSTYPE* ]]; then echo "$FAKE_FS"; exit 0; fi
if [[ -n ${FAKE_SOURCE:-} && $* == *SOURCE* ]]; then echo "$FAKE_SOURCE"; exit 0; fi
exec "$REAL" "$@"
EOF
cat >>"$BIN/df" <<'EOF'
if [[ -n ${FAKE_AVAIL:-} ]]; then printf 'Filesystem 1-blocks Used Available Capacity Mounted on\nfake 1 0 %s 0%% /\n' "$FAKE_AVAIL"; exit 0; fi
exec "$REAL" "$@"
EOF
printf '#!/bin/bash\necho "udisksctl $*" >>"%s/calls"\n' "$WORK" >"$BIN/udisksctl"
printf '#!/bin/bash\necho "notify-send $*" >>"%s/notified"\n' "$WORK" >"$BIN/notify-send"
chmod +x "$BIN"/*
export PATH="$BIN:$PATH"

# ---------- fake sysfs -------------------------------------------------------
SYSFS="$WORK/sys"
# make_disk <name> <usb port, or "" for a SATA disk> <link Mbps> <drive bcdUSB> <product>
make_disk() {
    local name=$1 port=$2 speed=$3 ver=$4 product=$5 udev dev
    if [[ -n $port ]]; then
        udev="$SYSFS/devices/pci0000:00/0000:00:14.0/usb${port%%-*}/$port"
        mkdir -p "$udev" "$SYSFS/bus/usb/devices"
        echo "$speed" >"$udev/speed"; echo " $ver" >"$udev/version"; echo 0951 >"$udev/idVendor"
        echo Kingston >"$udev/manufacturer"; echo "$product" >"$udev/product"
        ln -sfn "$udev" "$SYSFS/bus/usb/devices/$port"
        dev="$udev/$port:1.0/host6/target6:0:0/6:0:0:0/block/$name"
    else
        dev="$SYSFS/devices/pci0000:00/0000:00:17.0/ata1/host0/target0:0:0/0:0:0:0/block/$name"
    fi
    mkdir -p "$dev/${name}1" "$SYSFS/block" "$SYSFS/class/block"
    echo 120842240 >"$dev/size"; echo 1 >"$dev/${name}1/partition"
    ln -sfn "$dev" "$SYSFS/block/$name"
    ln -sfn "$dev" "$SYSFS/class/block/$name"
    ln -sfn "$dev/${name}1" "$SYSFS/class/block/${name}1"
}
make_disk sda "" "" "" "Internal SSD"
make_disk sdb 2-1 480 3.20 "DataTraveler 3.0"   # USB 3 stick in a USB 2 port
make_disk sdc 4-2 5000 3.20 "Extreme Pro"       # USB 3 at full speed
make_disk sdd 3-1.4 480 2.00 "Old Stick"        # USB 2 stick behind a hub, not mounted

MNT="$WORK/media/BACKUP DRIVE"
mkdir -p "$MNT" "$WORK/lsblk"
printf 'NAME="sdb" FSTYPE="" LABEL="" MOUNTPOINT=""\nNAME="sdb1" FSTYPE="vfat" LABEL="KINGSTON" MOUNTPOINT="/media/u/KINGSTON"\n' >"$WORK/lsblk/sdb"
printf 'NAME="sdc" FSTYPE="" LABEL="" MOUNTPOINT=""\nNAME="sdc1" FSTYPE="exfat" LABEL="BACKUP" MOUNTPOINT="%s"\n' "${MNT// /\\x20}" >"$WORK/lsblk/sdc"
printf 'NAME="sdd" FSTYPE="" LABEL="" MOUNTPOINT=""\nNAME="sdd1" FSTYPE="ext4" LABEL="OLD" MOUNTPOINT=""\n' >"$WORK/lsblk/sdd"
with_fake() { USB_TURBO_SYSFS="$SYSFS" FAKE_LSBLK="$WORK/lsblk" "$@"; }

# Source files
SRC="$WORK/src"
mkdir -p "$SRC/photos/2026" "$SRC/notes"
head -c 1048576 /dev/urandom >"$SRC/photos/a.jpg"
head -c 300000 /dev/urandom >"$SRC/photos/2026/b.jpg"
echo "hello" >"$SRC/notes/my notes.txt"

# ---------------------------------------------------------------------------
section "devices"
out=$(with_fake "$UT" devices 2>&1)
check "lists USB drives" has "/dev/sdb"
check "lists the second USB drive" has "/dev/sdc"
check "skips internal disks" bash -c '! grep -q "/dev/sda" <<<"$1"' _ "$out"
check "shows the model" has "Kingston DataTraveler 3.0"
check "shows the USB 2 link" has "USB 2.0 (480 Mbps)"
check "shows the USB 3 link" has "USB 3.2 Gen 1 (5 Gbps)"
check "shows the port" has "port 2-1"
check "warns a USB 3 drive runs at USB 2 speed" has "This USB 3 drive is running at USB 2 speed"
check "says a USB 2 drive is a USB 2 drive" has "This is a USB 2 drive"
check "warns about FAT32's 4 GB limit" has "FAT32 cannot hold files of 4 GB"
check "decodes spaces in mount paths" has "$MNT"
out=$(USB_TURBO_SYSFS="$WORK/empty" "$UT" devices 2>&1); rc=$?
check "no drives: says so and exits 1" bash -c '[[ $1 == 1 ]] && grep -q "No USB drives found" <<<"$2"' _ "$rc" "$out"

# ---------------------------------------------------------------------------
section "copy"
D="$WORK/usb1"; mkdir -p "$D"
out=$(ut copy "$SRC/photos" "$SRC/notes/my notes.txt" "$D")
check "copies folders and files" diff -r "$SRC/photos" "$D/photos"
check "copies names with spaces" cmp -s "$SRC/notes/my notes.txt" "$D/my notes.txt"
check "reports what it copied" has "Copied 3 file(s)"
out=$(ut copy "$SRC/photos" "$SRC/notes/my notes.txt" "$D")
check "second run copies nothing" has "Copying 0 file(s)"

D="$WORK/usb2"; mkdir -p "$D"
out=$(ut copy "$SRC/photos/" "$D")
check "trailing slash copies the folder itself, like cp -r" test -f "$D/photos/a.jpg"

D="$WORK/usb3"; mkdir -p "$D/photos"
head -c 500000 "$SRC/photos/a.jpg" >"$D/photos/a.jpg"
out=$(ut copy "$SRC/photos" "$D")
check "resumes a half-copied file" cmp -s "$SRC/photos/a.jpg" "$D/photos/a.jpg"

D="$WORK/usb4"; mkdir -p "$D"
out=$(ut copy --dry-run "$SRC/photos" "$D")
check "dry run copies nothing" bash -c '[[ -z $(ls -A "$1") ]]' _ "$D"
check "dry run reports the plan" has "Copying 2 file(s)"

out=$(ut copy --verify --notify "$SRC/photos" "$D")
check "--verify confirms the copy" has "Verified: every file matches"
check "--notify sends a desktop notification" grep -q "Copy finished" "$WORK/notified"

out=$(ut copy "$WORK/nope" "$D"); rc=$?
check "missing source is an error" bash -c '[[ $1 != 0 ]] && grep -q "no such file" <<<"$2"' _ "$rc" "$out"
out=$(ut copy "$SRC/photos" "$WORK/not-there"); rc=$?
check "missing destination is an error" bash -c '[[ $1 != 0 ]] && grep -q "does not exist" <<<"$2"' _ "$rc" "$out"
out=$(ut copy "$SRC/photos"); rc=$?
check "copy needs a destination" bash -c '[[ $1 != 0 ]] && grep -q usage <<<"$2"' _ "$rc" "$out"

D="$WORK/usb5"; mkdir -p "$D"
out=$(FAKE_AVAIL=1000 ut copy "$SRC/photos" "$D"); rc=$?
check "refuses when the drive is too full" bash -c '[[ $1 != 0 ]] && grep -q "not enough space" <<<"$2"' _ "$rc" "$out"
check "copies nothing when too full" bash -c '[[ -z $(ls -A "$1") ]]' _ "$D"

BIG="$WORK/bigsrc"; mkdir -p "$BIG"; truncate -s 5G "$BIG/movie.mkv"; echo x >"$BIG/small.txt"
out=$(FAKE_FS=vfat ut copy "$BIG" "$D"); rc=$?
check "refuses files over 4 GB on FAT32" bash -c '[[ $1 != 0 ]] && grep -q "movie.mkv" <<<"$2"' _ "$rc" "$out"
check "copies nothing on FAT32 refusal" bash -c '[[ -z $(ls -A "$1") ]]' _ "$D"
out=$(FAKE_FS=exfat ut copy --dry-run "$BIG" "$D")
check "allows files over 4 GB on exFAT" has "Copying 2 file(s)"
out=$(FAKE_FS=vfat ut copy "$SRC/photos" "$D")
check "copies small files to FAT32" cmp -s "$SRC/photos/a.jpg" "$D/photos/a.jpg"

# ---------------------------------------------------------------------------
section "eject"
rm -f "$WORK/calls"
out=$(with_fake "$UT" eject /dev/sdb1 2>&1)
check "unmounts the mounted partition" grep -q "unmount -b /dev/sdb1" "$WORK/calls"
check "powers off the whole disk" grep -q "power-off -b /dev/sdb" "$WORK/calls"
check "says it is safe to unplug" has "safe to unplug"
rm -f "$WORK/calls"
out=$(with_fake "$UT" eject /dev/sda 2>&1); rc=$?
check "refuses to power off a non-USB disk" bash -c '[[ $1 != 0 ]] && grep -q "not a USB drive" <<<"$2"' _ "$rc" "$out"
check "touches nothing for a non-USB disk" test ! -e "$WORK/calls"
out=$(FAKE_SOURCE=/dev/sdc1 with_fake "$UT" eject "$WORK" 2>&1)
check "ejects by folder" grep -q "power-off -b /dev/sdc" "$WORK/calls"
out=$(with_fake "$UT" eject /dev/nope 2>&1); rc=$?
check "unknown device is an error" bash -c '[[ $1 != 0 ]]' _ "$rc"

# ---------------------------------------------------------------------------
section "reset"
out=$(with_fake "$UT" reset /dev/sdd --dry-run 2>&1)
check "finds the port behind a hub" has "Would reset USB port 3-1.4"
out=$(with_fake "$UT" reset 3-1.4 --dry-run 2>&1)
check "accepts a port id" has "Would reset USB port 3-1.4"
out=$(with_fake "$UT" reset 2-1 2>&1); rc=$?
check "refuses to reset a port with a mounted drive" bash -c '[[ $1 != 0 ]] && grep -q "is mounted" <<<"$2"' _ "$rc" "$out"
out=$(with_fake "$UT" reset 9-9 2>&1); rc=$?
check "unknown port is an error" bash -c '[[ $1 != 0 ]] && grep -q "no USB device" <<<"$2"' _ "$rc" "$out"
DRV="$SYSFS/bus/usb/drivers/usb"; mkdir -p "$DRV"; : >"$DRV/unbind"; : >"$DRV/bind"
out=$(with_fake "$UT" reset /dev/sdd 2>&1)
check "unbinds the port" grep -qx "3-1.4" "$DRV/unbind"
check "binds it again" grep -qx "3-1.4" "$DRV/bind"
if [[ $EUID -ne 0 ]]; then
    chmod a-w "$DRV/unbind"
    out=$(with_fake "$UT" reset /dev/sdd 2>&1); rc=$?
    check "asks for root when it cannot write to sysfs" bash -c '[[ $1 != 0 ]] && grep -q "needs root" <<<"$2"' _ "$rc" "$out"
fi

# ---------------------------------------------------------------------------
section "bench"
B="$WORK/bench"; mkdir -p "$B"
out=$(ut bench "$B" --size 4)
check "reports write speed" has "write"
check "reports read speed" has "read"
check "removes its test file" bash -c '[[ -z $(ls -A "$1") ]]' _ "$B"
out=$(ut bench "$B" --size abc); rc=$?
check "rejects a bad size" bash -c '[[ $1 != 0 ]]' _ "$rc"

# ---------------------------------------------------------------------------
section "automatic backups"
out=$(ut auto list)
check "empty list says how to add one" has "No automatic backups"
out=$(ut watch --once); rc=$?
check "watch with no jobs is an error" bash -c '[[ $1 != 0 ]]' _ "$rc"
out=$(ut auto add BACKUP "$SRC/photos" "$SRC/notes" --to backups/laptop)
check "adds a job" grep -q "^BACKUP	backups/laptop	$SRC/photos	$SRC/notes$" "$XDG_CONFIG_HOME/usb-turbo/auto.conf"
ut auto add BACKUP "$SRC/photos" "$SRC/notes" --to backups/laptop >/dev/null
check "adding the same label replaces it" test "$(wc -l <"$XDG_CONFIG_HOME/usb-turbo/auto.conf")" -eq 1
out=$(ut auto list)
check "lists the job" has "BACKUP → backups/laptop/"
out=$(ut auto add X "$SRC/photos" --to ../escape); rc=$?
check "rejects --to outside the drive" bash -c '[[ $1 != 0 ]]' _ "$rc"
out=$(ut auto add X "$WORK/nope"); rc=$?
check "rejects a missing source" bash -c '[[ $1 != 0 ]]' _ "$rc"

out=$(with_fake "$UT" watch --once 2>&1)
check "backs up when the labelled drive is mounted" diff -r "$SRC/photos" "$MNT/backups/laptop/photos"
check "backs up every source" test -f "$MNT/backups/laptop/notes/my notes.txt"
check "leaves other drives alone" test ! -e "/media/u/KINGSTON/backups"

out=$(ut auto remove BACKUP)
check "removes a job" has "Removed"
out=$(ut auto remove BACKUP); rc=$?
check "removing an unknown label is an error" bash -c '[[ $1 != 0 ]]' _ "$rc"

# ---------------------------------------------------------------------------
section "command line"
out=$(ut version)
check "version" has "usb-turbo "
out=$(ut help)
check "help lists the commands" has "auto add LABEL"
out=$(ut frobnicate); rc=$?
check "unknown command is an error" bash -c '[[ $1 != 0 ]] && grep -q "unknown command" <<<"$2"' _ "$rc" "$out"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
