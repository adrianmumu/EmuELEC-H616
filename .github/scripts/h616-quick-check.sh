#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port CI, fast checks before the long image build (~30 min):
#  1. Linux 7.4 + all patches: build sun50i-h616-disney14.dtb (fatal),
#     dtbs_check against the bindings (report only), driver/config report.
#  2. Seekwave SV6160 driver built as external modules against that kernel.
#  3. TF-A 2.15 BL31 + U-Boot 2026.10 disney14 with dram.config (fatal),
#     every dram.config symbol must survive Kconfig.
# Uses the EmuELEC scripts only to unpack+patch (same sources and patches as
# the real build) and the distro aarch64 cross compiler for speed.
set -u
cd "${GITHUB_WORKSPACE:-$(pwd)}"
ROOT=$(pwd)
export PROJECT=Allwinner DEVICE=H616 ARCH=aarch64
export BUILD_DIR=/work/build SOURCES_DIR=/work/sources TARGET_DIR=/work/target
X="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-"
OUT=/work/out
REPORT=$OUT/check-report.txt
: >"$REPORT"
fatal=0
log() { echo "$*" | tee -a "$REPORT"; }
section() { log ""; log "===== $* ====="; }
pkgdir() { find /work/build -mindepth 3 -maxdepth 3 -type d -path "*/build/$1*" | head -1; }

section "unpack linux"
if ! scripts/unpack linux >"$OUT/unpack-linux.log" 2>&1; then
  log "FAIL: scripts/unpack linux (see unpack-linux.log)"; tail -40 "$OUT/unpack-linux.log"; exit 1
fi
KSRC=$(pkgdir linux-)
log "kernel tree: $KSRC"

section "kernel config"
cp "$ROOT/projects/Allwinner/devices/H616/linux/linux.aarch64.conf" "$KSRC/.config"
make -C "$KSRC" $X olddefconfig >"$OUT/olddefconfig.log" 2>&1 || { log "FAIL: olddefconfig"; fatal=1; }
for s in MFD_AXP20X_I2C REGULATOR_AXP20X ARM_ALLWINNER_SUN50I_CPUFREQ_NVMEM CPUFREQ_DT \
         PWRSEQ_SIMPLE MMC_SUNXI RTC_DRV_SUN6I DRM_PANFROST PM_DEVFREQ DEVFREQ_GOV_SIMPLE_ONDEMAND \
         CFG80211 MAC80211 BT BT_HCIUART BT_HIDP HID_GENERIC UINPUT IR_SUNXI SUN50I_H6_PRCM_PPU \
         DRM_SUN4I DRM_SUN8I_DW_HDMI SND_SUN50I_DMIC; do
  v=$(grep -E "^(# )?CONFIG_${s}[= ]" "$KSRC/.config" | head -1)
  log "  ${v:-CONFIG_${s} (not in Kconfig of this tree)}"
done

section "drivers for the compatibles used by the DTS"
for c in x-powers,axp313a x-powers,axp1530 allwinner,sun50i-h616-operating-points \
         allwinner,sun50i-h616-mali mmc-pwrseq-simple allwinner,sun50i-h616-rtc; do
  hits=$(grep -rl --include=*.c "\"$c\"" "$KSRC/drivers" 2>/dev/null | sed "s|$KSRC/||" | tr '\n' ' ')
  log "  $c: ${hits:-NO DRIVER}"
done
log "  axp20x optional IRQ handling:"
grep -n "irq" "$KSRC/drivers/mfd/axp20x-i2c.c" | head -5 | sed 's/^/    /' | tee -a "$REPORT"
grep -n "AXP313A_ID\|axp313a_cells\|if (axp20x->irq" "$KSRC/drivers/mfd/axp20x.c" | head -12 | sed 's/^/    /' | tee -a "$REPORT"

section "disney14 dtb"
if make -C "$KSRC" $X allwinner/sun50i-h616-disney14.dtb >"$OUT/dtb.log" 2>&1; then
  log "OK: dtb built"; cp "$KSRC/arch/arm64/boot/dts/allwinner/sun50i-h616-disney14.dtb" "$OUT/"
  dtc -I dtb -O dts -o "$OUT/sun50i-h616-disney14.decompiled.dts" "$OUT/sun50i-h616-disney14.dtb" 2>/dev/null
  grep -i "warning" "$OUT/dtb.log" | sed 's/^/  /' | tee -a "$REPORT"
else
  log "FAIL: dtb"; cat "$OUT/dtb.log" | tee -a "$REPORT"; fatal=1
fi

section "dtbs_check (bindings, report only)"
python3 -m venv /work/dtschema-venv >"$OUT/dtschema-install.log" 2>&1 && \
  /work/dtschema-venv/bin/pip install --quiet --upgrade pip dtschema yamllint >>"$OUT/dtschema-install.log" 2>&1
if [ -x /work/dtschema-venv/bin/dt-doc-validate ]; then
  PATH="/work/dtschema-venv/bin:$PATH" make -C "$KSRC" $X CHECK_DTBS=y allwinner/sun50i-h616-disney14.dtb >"$OUT/dtbs-check.log" 2>&1
  grep -E "disney14.*(warning|error)|failed|Error" "$OUT/dtbs-check.log" | head -80 | sed 's/^/  /' | tee -a "$REPORT"
  log "  (dtbs_check finished, $(grep -c 'disney14' "$OUT/dtbs-check.log") disney14 lines)"
else
  log "  dtschema could not be installed (see dtschema-install.log)"; tail -5 "$OUT/dtschema-install.log" | tee -a "$REPORT"
fi

section "kernel modules_prepare"
make -C "$KSRC" $X -j"$(nproc)" modules_prepare >"$OUT/modules_prepare.log" 2>&1 || { log "FAIL: modules_prepare"; tail -30 "$OUT/modules_prepare.log"; fatal=1; }

section "seekwave-swt6621s"
if scripts/unpack seekwave-swt6621s >"$OUT/unpack-seekwave.log" 2>&1; then
  SW=$(pkgdir seekwave-swt6621s)
  log "source: $SW"
  log "  SDIO id tables:"
  grep -rn "SDIO_DEVICE\|sdio_device_id" "$SW/src" | head -20 | sed "s|$SW/||;s/^/    /" | tee -a "$REPORT"
  log "  firmware shipped:"; ls -l "$SW/firmware" 2>&1 | sed 's/^/    /' | tee -a "$REPORT"
  log "  device tree / gpio handling:"
  grep -rn "of_get_named_gpio\|gpiod_get\|of_match\|compatible\|mmc_pwrseq\|wifi_power\|sunxi_wlan" "$SW/src" | head -30 | sed "s|$SW/||;s/^/    /" | tee -a "$REPORT"
  ls "$SW" | sed 's/^/    /' | tee -a "$REPORT"
  [ -f "$SW/README.md" ] && cp "$SW/README.md" "$OUT/seekwave-README.md"
  chmod 755 "$SW/src/cc-wrapper.sh" 2>/dev/null
  # only modules_prepare was run (no vmlinux/Module.symvers): unresolved
  # kernel symbols at modpost are expected here, compile errors are not
  if make -C "$KSRC" M="$SW/src" $X CC="$SW/src/cc-wrapper.sh" KBUILD_MODPOST_WARN=1 -j"$(nproc)" modules >"$OUT/seekwave-build.log" 2>&1; then
    log "OK: seekwave modules:"; find "$SW/src" -name '*.ko' | sed "s|$SW/||;s/^/    /" | tee -a "$REPORT"
  else
    log "FAIL: seekwave modules (see seekwave-build.log)"; grep -E "error|Error" "$OUT/seekwave-build.log" | head -40 | tee -a "$REPORT"; fatal=1
  fi
else
  log "FAIL: unpack seekwave-swt6621s"; tail -30 "$OUT/unpack-seekwave.log" | tee -a "$REPORT"; fatal=1
fi

section "u-boot disney14 + dram.config"
if UBOOT_SYSTEM=disney14 scripts/unpack u-boot >"$OUT/unpack-uboot.log" 2>&1; then
  UB=$(pkgdir u-boot-); ATF=$(pkgdir atf-)
  log "u-boot: $UB  atf: $ATF"
  make -C "$UB" CROSS_COMPILE=aarch64-linux-gnu- disney14_h616_defconfig >"$OUT/uboot-defconfig.log" 2>&1 || { log "FAIL: defconfig"; fatal=1; }
  log "  dram.config / defconfig symbols after Kconfig:"
  for f in projects/Allwinner/devices/H616/board/disney14/dram.config \
           projects/Allwinner/devices/H616/board/disney14/disney14_h616_defconfig; do
    grep -E "^CONFIG_" "$f" | while IFS= read -r line; do
      sym=${line%%=*}; want=${line#*=}
      got=$(grep -E "^${sym}=" "$UB/.config" | head -1); got=${got#*=}
      if [ -z "$got" ]; then log "    MISSING $line"
      elif [ "$(printf '%s' "$got" | tr -d '"' | tr 'A-F' 'a-f')" != "$(printf '%s' "$want" | tr -d '"' | tr 'A-F' 'a-f')" ] && \
           [ "$((got))" != "$((want))" ] 2>/dev/null; then log "    DIFFERENT $sym want=$want got=$got"
      else log "    ok $line"; fi
    done
  done
  log "  other DRAM/AXP symbols in .config:"
  grep -E "^CONFIG_(DRAM|AXP|SUNXI_DRAM)" "$UB/.config" | sed 's/^/    /' | tee -a "$REPORT"
  if make -C "$ATF" CROSS_COMPILE=aarch64-linux-gnu- PLAT=sun50i_h616 DEBUG=0 -j"$(nproc)" bl31 >"$OUT/atf.log" 2>&1; then
    BL31=$(find "$ATF/build" -name bl31.bin | head -1); log "OK: bl31 $BL31"
    if make -C "$UB" CROSS_COMPILE=aarch64-linux-gnu- BL31="$BL31" SCP=/dev/null -j"$(nproc)" >"$OUT/uboot.log" 2>&1; then
      cp "$UB/u-boot-sunxi-with-spl.bin" "$OUT/"
      sig=$(dd if="$UB/u-boot-sunxi-with-spl.bin" bs=1 skip=4 count=8 2>/dev/null)
      log "OK: u-boot-sunxi-with-spl.bin $(stat -c %s "$UB/u-boot-sunxi-with-spl.bin") bytes, header '$sig'"
      grep -i "warning" "$OUT/uboot.log" | head -20 | sed 's/^/  /' | tee -a "$REPORT"
    else
      log "FAIL: u-boot build"; grep -E "error|Error" "$OUT/uboot.log" | head -40 | tee -a "$REPORT"; fatal=1
    fi
  else
    log "FAIL: atf bl31"; tail -30 "$OUT/atf.log" | tee -a "$REPORT"; fatal=1
  fi
else
  log "FAIL: unpack u-boot"; tail -30 "$OUT/unpack-uboot.log" | tee -a "$REPORT"; fatal=1
fi

section "result"
[ $fatal -eq 0 ] && log "QUICK CHECK PASSED" || log "QUICK CHECK FAILED"
exit $fatal
