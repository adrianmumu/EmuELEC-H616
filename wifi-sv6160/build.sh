#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# SV6160 (EA6621Q) Wi-Fi + Bluetooth modules for the H616 image.
#  skw.ko            Wi-Fi driver for the SV6160 firmware interface
#                    (joilg/ea6x21-dkms + kortgat 6.18 port), bound to the
#                    skw_sdio_lite platform layer that already boots the chip
#  skw_sdio_lite.ko  same as in the image, Bluetooth command port fixed
#  skwbt.ko, swt6621s_wifi.ko  rebuilt unchanged (ABI comparison)
set -u
cd "${GITHUB_WORKSPACE:-$(pwd)}"
ROOT=$(pwd); HERE=$ROOT/wifi-sv6160
export PROJECT=Allwinner DEVICE=H616 ARCH=aarch64
export BUILD_DIR=/work/build SOURCES_DIR=/work/sources TARGET_DIR=/work/target
OUT=/work/out; mkdir -p "$OUT/ko"
die() { echo "::error::$*"; exit 1; }
pkgdir() { find /work/build -mindepth 3 -maxdepth 3 -type d -path "*/build/$1*" | head -1; }
sudo apt-get install -y -q gcc-12-aarch64-linux-gnu dwarves >/dev/null || die "gcc-12"
# plain "aarch64-linux-gnu-gcc" = gcc 12, the compiler series of the image
mkdir -p /work/ccbin; ln -sf "$(command -v aarch64-linux-gnu-gcc-12)" /work/ccbin/aarch64-linux-gnu-gcc
export PATH="/work/ccbin:$PATH"
X="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LOCALVERSION="
aarch64-linux-gnu-gcc --version | head -1

scripts/unpack linux >"$OUT/unpack-linux.log" 2>&1 || { tail -30 "$OUT/unpack-linux.log"; die "unpack linux"; }
K=$(pkgdir linux-); echo "kernel: $K"
cp "$HERE/kernel-7.4.0.config" "$K/.config"
make -C "$K" $X olddefconfig >"$OUT/olddefconfig.log" 2>&1 || die olddefconfig
diff "$HERE/kernel-7.4.0.config" "$K/.config" >"$OUT/config.diff"; echo "== config diff"; cat "$OUT/config.diff"
make -C "$K" $X -j"$(nproc)" modules_prepare >"$OUT/prepare.log" 2>&1 || { tail -30 "$OUT/prepare.log"; die modules_prepare; }
echo "release: $(cat "$K/include/config/kernel.release")"
rc=0

echo "== platform layer + bluetooth"
scripts/unpack seekwave-swt6621s >"$OUT/unpack-seekwave.log" 2>&1 || { tail -30 "$OUT/unpack-seekwave.log"; die "unpack seekwave"; }
SW=$(pkgdir seekwave-swt6621s); cp -a "$SW/src" /work/src-orig
python3 "$HERE/fix.py" lite "$SW/src" || die "fix lite"
diff -ru /work/src-orig "$SW/src" >"$OUT/lite.diff"; cat "$OUT/lite.diff"
chmod 755 "$SW/src/cc-wrapper.sh"
if make -C "$K" M="$SW/src" $X CC="$SW/src/cc-wrapper.sh" KBUILD_MODPOST_WARN=1 -j"$(nproc)" modules >"$OUT/lite-build.log" 2>&1
then echo OK; else grep -E "error|Error" "$OUT/lite-build.log" | head -40; rc=1; fi

echo "== wifi sv6160"
git clone -q https://github.com/joilg/ea6x21-dkms /work/ea && git -C /work/ea checkout -q b193d8b41e || die "clone ea6x21"
git clone -q https://github.com/kortgat/allwinner-tvbox-armbian /work/kg && git -C /work/kg checkout -q a731b672edcffd10beaba786026ed72b52cb0e3b || die "clone port"
E=/work/ea/ea6x21q-1.0
patch -d "$E" -p1 --forward <"/work/kg/patches/sv6160-ea6x21-ophub-6.18.patch" || die "port patch"
cp -a "$E" /work/ea-port
python3 "$HERE/fix.py" wifi "$E" "$SW/src" || die "fix wifi"
diff -ru /work/ea-port "$E" >"$OUT/wifi.diff"; cat "$OUT/wifi.diff"
if make -k -C "$K" M="$E" $X KBUILD_MODPOST_WARN=1 -j"$(nproc)" modules >"$OUT/wifi-build.log" 2>&1
then echo OK; else grep -E "error|Error" -A6 "$OUT/wifi-build.log" | head -200; rc=1; fi

for f in $(find "$SW/src" "$E" -name '*.ko'); do
  n=$(basename "$f"); cp "$f" "$OUT/ko/$n"; aarch64-linux-gnu-strip --strip-debug "$OUT/ko/$n"
  /sbin/modinfo "$f" | grep -E '^(filename|vermagic|version|depends|parm|import_ns)'
done
# structure sizes, to compare with the modules shipped in the image
for s in wiphy wireless_dev net_device sk_buff cfg80211_ops sdio_func mmc_card mmc_host hci_dev module platform_device; do
  for f in $(find "$SW/src" -name '*.ko'); do
    n=$(pahole -s -C $s "$f" 2>/dev/null | head -1); [ -n "$n" ] && echo "$(basename "$f") $n"
  done
done | tee "$OUT/tamanos.txt"
tar -C /work -czf "$OUT/wifi-src.tgz" --exclude='*.o' --exclude='*.ko' --exclude='.*.cmd' ea/ea6x21q-1.0
cd "$OUT/ko" && sha256sum ./*.ko | tee "$OUT/SHA256SUMS"
exit $rc
