#!/system/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Run on the Android side, as root, to boot EmuELEC from the microSD ONCE.
#   su -c 'sh /path/to/arm-emuelec.sh --reboot'
#
# It looks for the SD card whose boot0 magic is "eGON.EE0" (the marker that
# EmuELEC's ee-android-first service writes), restores "eGON.BT0" and, with
# --reboot, restarts the box. Any card without that exact marker is left
# untouched, and the internal eMMC is never written (type must be "SD").
# When EmuELEC starts it writes the marker again, so the power-on after that
# goes back to Android.

EGON_MAGIC_OFF=8196
EGON_TAIL_OFF=8201

read_magic() {
  dd if="$1" bs=1 skip=$EGON_MAGIC_OFF count=8 2>/dev/null
}

found=""
for t in /sys/block/mmcblk*/device/type; do
  [ -e "$t" ] || continue
  [ "$(cat "$t")" = "SD" ] || continue
  name="${t#/sys/block/}"; name="${name%%/*}"
  dev="/dev/block/$name"
  [ -b "$dev" ] || continue
  case "$(read_magic "$dev")" in
    eGON.EE0) found="$dev"; break ;;
    eGON.BT0) echo "$dev already armed"; found="$dev"; armed=1; break ;;
  esac
done

if [ -z "$found" ]; then
  echo "no EmuELEC microSD with the Android-first marker found" >&2
  exit 1
fi

if [ -z "$armed" ]; then
  printf 'BT0' | dd of="$found" bs=1 seek=$EGON_TAIL_OFF count=3 conv=notrunc 2>/dev/null
  sync
  blockdev --flushbufs "$found" 2>/dev/null
  if [ "$(read_magic "$found")" != "eGON.BT0" ]; then
    echo "write to $found failed (root and SELinux permissions?)" >&2
    exit 1
  fi
  echo "$found armed: next boot starts EmuELEC"
fi

[ "$1" = "--reboot" ] && reboot
exit 0
