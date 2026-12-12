#!/usr/bin/env bash
# Install usb-turbo system-wide (/usr/local/bin) or for your user only (--user → ~/.local/bin).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

if [[ ${1:-} == --user ]]; then
    dest="$HOME/.local/bin"; sudo=()
else
    dest=/usr/local/bin; sudo=(sudo); [[ $EUID -eq 0 ]] && sudo=()
fi

missing=()
command -v rsync >/dev/null || missing+=(rsync)
command -v udisksctl >/dev/null || missing+=(udisks2)
if ((${#missing[@]})); then
    echo "Installing ${missing[*]}…"
    if [[ $EUID -eq 0 ]]; then apt-get install -y "${missing[@]}"; else sudo apt-get install -y "${missing[@]}"; fi
fi

"${sudo[@]}" install -D -m 0755 usb-turbo "$dest/usb-turbo"
echo "Installed: $dest/usb-turbo"

case ":$PATH:" in
    *":$dest:"*) ;;
    *) echo "Note: $dest is not on your PATH. Add it with:  echo 'export PATH=\"$dest:\$PATH\"' >> ~/.bashrc" ;;
esac

cat <<'NEXT'

Next steps:
  usb-turbo devices                          # plugged-in drives, link speed, warnings
  usb-turbo copy ~/Videos /media/$USER/STICK # copy with progress; rerun to resume
  usb-turbo eject /media/$USER/STICK         # flush, unmount, power off
  usb-turbo auto add BACKUP ~/Documents      # back up whenever the BACKUP drive is plugged in
  usb-turbo auto enable
NEXT
