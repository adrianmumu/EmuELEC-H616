#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port CI: check the finished image and publish it as EmuELEC-H616.img.gz
#  - MBR partition table, FAT boot partition + ext4 storage
#  - U-Boot at 8 KiB with the boot0 header disarmed (eGON.EE0) = boots Android
#  - KERNEL, sun50i-h616-disney14.dtb, extlinux/extlinux.conf selecting it
#  - SYSTEM squashfs containing EmulationStation and RetroArch
#  - android/arm-emuelec.sh on the FAT partition
set -u
OUT=/work/out
R=$OUT/image-report.txt
: >"$R"
bad=0
ok()   { echo "OK   $*" | tee -a "$R"; }
fail() { echo "FAIL $*" | tee -a "$R"; bad=1; }

gz=$(ls /work/target/*.img.gz | head -1)
[ -n "$gz" ] || { fail "no image in /work/target"; exit 1; }
echo "image: $gz ($(stat -c %s "$gz") bytes)" | tee -a "$R"
mkdir -p "$OUT/image"
cp "$gz" "$OUT/image/EmuELEC-H616.img.gz"
( cd "$OUT/image" && sha256sum EmuELEC-H616.img.gz >EmuELEC-H616.img.gz.sha256 )
img=/work/EmuELEC-H616.img
gzip -dc "$gz" >"$img"

echo "--- partition table" | tee -a "$R"
sfdisk -d "$img" | tee -a "$R"
sfdisk -d "$img" | grep -q "label: dos" && ok "MBR (dos) partition table" || fail "not an MBR partition table"
p1=$(sfdisk -d "$img" | awk -F'[=,]' '/start=/{gsub(/ /,"",$2); print $2; exit}')
[ -n "$p1" ] || { fail "partition 1 not found"; exit 1; }
off=$((p1 * 512))

hdr=$(dd if="$img" bs=1 skip=$((8192 + 4)) count=8 2>/dev/null)
[ "$hdr" = "eGON.EE0" ] && ok "U-Boot at 8 KiB, header eGON.EE0 (disarmed: box boots Android)" \
                        || fail "header at 8 KiB+4 is '$hdr', expected eGON.EE0"
spl_end=$(dd if="$img" bs=1 skip=$((8192 + 16)) count=4 2>/dev/null | od -An -tu4 | tr -d ' ')
echo "     SPL length field: $spl_end bytes, partition 1 starts at $off" | tee -a "$R"

export MTOOLS_SKIP_CHECK=1
fat="$img@@$off"
mdir -i "$fat" -/ :: >"$OUT/fat-listing.txt" 2>&1 && ok "FAT partition readable" || fail "FAT partition not readable"
cat "$OUT/fat-listing.txt" | tee -a "$R"
for f in KERNEL SYSTEM sun50i-h616-disney14.dtb extlinux/extlinux.conf android/arm-emuelec.sh; do
  mcopy -n -i "$fat" "::$f" "$OUT/$(basename "$f")" 2>/dev/null && ok "FAT has $f" || fail "FAT lacks $f"
done
if [ -f "$OUT/extlinux.conf" ]; then
  cat "$OUT/extlinux.conf" | tee -a "$R"
  grep -q "FDT /sun50i-h616-disney14.dtb" "$OUT/extlinux.conf" && ok "extlinux.conf selects the disney14 DTB" || fail "extlinux.conf does not select the disney14 DTB"
fi
[ -f "$OUT/KERNEL" ] && echo "     $(file -b "$OUT/KERNEL")" | tee -a "$R"
if [ -f "$OUT/sun50i-h616-disney14.dtb" ]; then
  dtc -I dtb -O dts "$OUT/sun50i-h616-disney14.dtb" 2>/dev/null | grep -m1 "compatible = \"allwinner,athena-p7\"" >/dev/null \
    && ok "DTB is the DISNEY 14 one" || fail "DTB compatible mismatch"
fi
if [ -f "$OUT/SYSTEM" ]; then
  echo "     $(file -b "$OUT/SYSTEM")" | tee -a "$R"
  unsquashfs -l "$OUT/SYSTEM" >"$OUT/system-listing.txt" 2>&1
  for p in usr/bin/emulationstation usr/bin/retroarch; do
    grep -q "squashfs-root/$p\$" "$OUT/system-listing.txt" && ok "SYSTEM has /$p" || fail "SYSTEM lacks /$p"
  done
  echo "     libretro cores: $(grep -c '_libretro.so$' "$OUT/system-listing.txt")" | tee -a "$R"
  grep -qE "/panfrost\.ko" "$OUT/system-listing.txt" && echo "     panfrost: module" | tee -a "$R" \
    || echo "     panfrost: not a module (built in or missing, see kernel config)" | tee -a "$R"
  for m in skw_sdio swt6621s skwbt; do
    grep -qE "/$m[^/]*\.ko(\.[a-z]+)?\$" "$OUT/system-listing.txt" && ok "SYSTEM has module $m" || fail "SYSTEM lacks module $m"
  done
  rm -f "$OUT/SYSTEM"
fi
rm -f "$img"
[ $bad -eq 0 ] && echo "IMAGE CHECK PASSED" | tee -a "$R" || echo "IMAGE CHECK FAILED" | tee -a "$R"
exit $bad
