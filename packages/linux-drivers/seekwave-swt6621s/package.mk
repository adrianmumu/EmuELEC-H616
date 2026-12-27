# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port: Seekwave SWT6621S / SV6160 SDIO Wi-Fi 6 + Bluetooth (skw_sdio).
# Source: GPL vendor stack as maintained for the KickPi K2B V2 (Allwinner
# H618), kernel compat up to 7.3 upstream; patches/ adds Linux 7.4 cfg80211
# and the SDIO id 0000:0000 reported by the DISNEY 14's SV6160.
# Bluetooth goes over SDIO (skwbt registers an HCI device for BlueZ).

PKG_NAME="seekwave-swt6621s"
PKG_VERSION="e49829a8919391af5d564245b3292544480bbb16" # 1.1.0+
PKG_SHA256="b8c8b0b10b142cf101a0852f31c1123660bf47687528178d3ee71dcac52dd626"
PKG_LICENSE="GPL-2.0"
PKG_SITE="https://github.com/retro98boy/swt6621s"
PKG_URL="https://github.com/retro98boy/swt6621s/archive/${PKG_VERSION}.tar.gz"
PKG_LONGDESC="Seekwave SWT6621S/SV6160 SDIO Wi-Fi and Bluetooth driver + firmware"
PKG_IS_KERNEL_PKG="yes"
PKG_TOOLCHAIN="manual"

make_target() {
  unset LDFLAGS
  chmod 755 ${PKG_BUILD}/src/cc-wrapper.sh
  make -C $(kernel_path) M=${PKG_BUILD}/src \
       ARCH=${TARGET_KERNEL_ARCH} \
       CROSS_COMPILE=${TARGET_KERNEL_PREFIX} \
       CC=${PKG_BUILD}/src/cc-wrapper.sh \
       modules
}

makeinstall_target() {
  mkdir -p ${INSTALL}/$(get_full_module_dir)/${PKG_NAME}
  find ${PKG_BUILD}/src -name '*.ko' -exec cp {} ${INSTALL}/$(get_full_module_dir)/${PKG_NAME} \;

  mkdir -p ${INSTALL}/$(get_full_firmware_dir)
  find ${PKG_BUILD}/firmware -maxdepth 1 -type f ! -name SHA256SUMS \
       -exec cp {} ${INSTALL}/$(get_full_firmware_dir) \;

  # delayed loader (upstream contrib/boot-load-order) + SV6160 firmware
  # from the microSD, see scripts/seekwave-load
  mkdir -p ${INSTALL}/usr/bin
  cp ${PKG_DIR}/scripts/seekwave-load ${INSTALL}/usr/bin/
  chmod 755 ${INSTALL}/usr/bin/seekwave-load
}

post_install() {
  enable_service seekwave-load.timer
}
