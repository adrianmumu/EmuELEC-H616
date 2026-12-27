# SPDX-License-Identifier: GPL-2.0-or-later

PKG_NAME="ee-android-first"
PKG_VERSION="1.0"
PKG_LICENSE="GPL"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain"
PKG_LONGDESC="H616: every power-on boots Android; EmuELEC only when armed from Android"
PKG_TOOLCHAIN="manual"

makeinstall_target() {
  mkdir -p ${INSTALL}/usr/bin ${INSTALL}/usr/lib/systemd/system ${INSTALL}/usr/share/ee-android-first
  install -m 0755 ${PKG_DIR}/scripts/ee-android-first ${INSTALL}/usr/bin/
  install -m 0644 ${PKG_DIR}/system.d/ee-android-first.service ${INSTALL}/usr/lib/systemd/system/
  install -m 0755 ${PKG_DIR}/android/arm-emuelec.sh ${INSTALL}/usr/share/ee-android-first/
}

post_install() {
  enable_service ee-android-first.service
}
