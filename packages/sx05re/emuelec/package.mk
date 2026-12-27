# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2019-present Shanti Gilbert (https://github.com/shantigilbert)

PKG_NAME="emuelec"
PKG_LICENSE="GPLv2"
PKG_SITE=""
PKG_URL=""
PKG_DEPENDS_TARGET="toolchain ${OPENGLES} emuelec-emulationstation retroarch"
PKG_SECTION="emuelec"
PKG_LONGDESC="EmuELEC Meta Package"
PKG_TOOLCHAIN="manual"

PKG_EXPERIMENTAL="nestopiaCV quasi88 xmil np2kai hypseus-singe yabasanshiroSA_1_11 yabasanshiroSA_1_5 fbneoSA same_cdi ikemen-go" 
PKG_EMUS="${LIBRETRO_CORES} advancemame PPSSPPSDL amiberry amiberry-lite hatarisa openbor dosbox-staging mupen64plus-nx mupen64plus-nx-alt scummvmsa stellasa solarus dosbox-pure pcsx_rearmed ecwolf potator freej2me duckstation flycastsa fmsx-libretro jzintv mupen64plussa"
PKG_DEPENDS_TARGET+=" emuelec-tools ${PKG_EMUS} ${PKG_EXPERIMENTAL}"


# These packages are only meant for S922x, S905x2 and A311D devices as they run poorly on S905" 
if [ "${DEVICE}" == "Amlogic-ng" ] || [ "${DEVICE}" == "Amlogic-no" ] || [ "${DEVICE}" == "RK356x" ] || [ "${DEVICE}" == "OdroidM1" ]; then
	PKG_DEPENDS_TARGET+=" ${LIBRETRO_S922X_CORES}"
fi

if [ "${DEVICE}" == "OdroidGoAdvance" ] || [ "${DEVICE}" == "GameForce" ]; then
	PKG_DEPENDS_TARGET+=" kmscon odroidgoa-utils"
    
  #we disable some cores that are not working or work poorly on OGA
	for discore in duckstation mesen-s virtualjaguar quicknes MC; do
		PKG_DEPENDS_TARGET=$(echo ${PKG_DEPENDS_TARGET} | sed "s|${discore} | |")
	done
	PKG_DEPENDS_TARGET+=" yabasanshiro"
else
	PKG_DEPENDS_TARGET+=" fbterm"
fi

# These cores do not work, or are not needed on aarch64, this package needs cleanup :) 
if [ "${ARCH}" == "aarch64" ]; then
  for discore in quicknes parallel-n64 pcsx_rearmed; do
		PKG_DEPENDS_TARGET=$(echo ${PKG_DEPENDS_TARGET} | sed "s|${discore}| |")
	done

  PKG_DEPENDS_TARGET+=" swanstation \
                        lib32-essential \
                        lib32-retroarch \
                        emuelec-32bit-info \
                        lib32-flycast \
                        lib32-mupen64plus \
                        lib32-pcsx_rearmed \
                        lib32-uae4arm \
                        lib32-parallel-n64 \
                        lib32-bennugd-monolithic \
                        lib32-droidports \
                        lib32-box86
                        lib32-libusb"

  if [ "${DEVICE}" == "H616" ]; then
    # No 32-bit Mesa in the tree, so no lib32-* packages: use the 64-bit pcsx_rearmed.
    # duckstation and same_cdi (MAME based) are too heavy for its Cortex-A53.
    # Keep in sync with emuelec-emulationstation/h616_es_systems.py
    H616_DEPENDS=""
    for dep in ${PKG_DEPENDS_TARGET}; do
      case "${dep}" in
        lib32-*|emuelec-32bit-info|duckstation|same_cdi) ;;
        *) H616_DEPENDS+=" ${dep}" ;;
      esac
    done
    PKG_DEPENDS_TARGET="${H616_DEPENDS# } pcsx_rearmed"
  fi

  if [ "${DEVICE}" == "Amlogic-ng" ] || [ "${DEVICE}" == "Amlogic-no" ] || [ "${DEVICE}" == "RK356x" ] || [ "${DEVICE}" == "OdroidM1" ]; then
    PKG_DEPENDS_TARGET+=" dolphinSA"
  fi

  if [ "${DEVICE}" == "Amlogic-old" ]; then
    #we disable some cores that are not working or work poorly on Amlogic-old
    for discore in yabasanshiroSA_1_11 yabasanshiroSA_1_5 yabasanshiro same_cdi duckstation; do
      PKG_DEPENDS_TARGET=$(echo ${PKG_DEPENDS_TARGET} | sed "s|${discore} | |")
    done
  fi
fi

# We make sure MAME is the last package from EE to be built.
if [ "${DEVICE}" == "Amlogic-ng" ] || [ "${DEVICE}" == "Amlogic-no" ] || [ "${DEVICE}" == "RK356x" ] || [ "${DEVICE}" == "OdroidM1" ]; then
	PKG_DEPENDS_TARGET+=" mame"
fi

# These packages do not yet compile for OdroidM1
if [ "${DEVICE}" == "RK356x" ] || [ "${DEVICE}" == "OdroidM1" ]; then
 for discore in flycast-dojo; do
		PKG_DEPENDS_TARGET=$(echo ${PKG_DEPENDS_TARGET} | sed "s|${discore}| |")
	done
fi

# H616 parallel CI (.github/workflows/build-h616-parallel.yml): emulators and
# cores are leaves of the build graph. H616_BASE_ONLY=yes builds the image
# without them; fan-out jobs build H616_EMULATORS in parallel; a last job
# merges everything and runs the normal build, which then only packs.
if [ "${DEVICE}" == "H616" ]; then
  H616_EMULATORS=""
  for dep in ${PKG_DEPENDS_TARGET}; do
    case " ${LIBRETRO_CORES} ${PKG_EMUS} ${PKG_EXPERIMENTAL} swanstation pcsx_rearmed yabasanshiro " in
      *" ${dep} "*) H616_EMULATORS+=" ${dep}" ;;
    esac
  done
  if [ "${H616_BASE_ONLY}" == "yes" ]; then
    H616_DEPENDS=""
    for dep in ${PKG_DEPENDS_TARGET}; do
      case " ${H616_EMULATORS} " in
        *" ${dep} "*) ;;
        *) H616_DEPENDS+=" ${dep}" ;;
      esac
    done
    PKG_DEPENDS_TARGET="${H616_DEPENDS# }"
  fi
fi

makeinstall_target() {

	mkdir -p ${INSTALL}/usr/bin
	cp -rf ${PKG_DIR}/bin ${INSTALL}/usr

	mkdir -p ${INSTALL}/usr/config/
  cp -rf ${PKG_DIR}/config/* ${INSTALL}/usr/config/
  ln -sf /storage/.config/emuelec ${INSTALL}/emuelec

  # Added for compatibility with portmaster
  ln -sf /storage/roms ${INSTALL}/roms
  ln -sf /storage/roms/ports/PortMaster ${INSTALL}/PortMaster
  mkdir -p ${INSTALL}/usr/bin/ports
  touch ${INSTALL}/usr/bin/ports/.ports_here

  find ${INSTALL}/usr/config/emuelec/ -type f -exec chmod o+x {} \;

	mkdir -p ${INSTALL}/usr/config/emuelec/logs
	ln -sf /var/log ${INSTALL}/usr/config/emuelec/logs/var-log

  # leave for compatibility
  if [ "${DEVICE}" == "Amlogic-old" ]; then
    echo "s905" > ${INSTALL}/ee_s905
  fi


  echo "${DEVICE}" > ${INSTALL}/ee_arch

  if [ "${DEVICE}" == "H616" ]; then
    # Runtime functions and defaults for this SoC
    mkdir -p ${INSTALL}/usr/lib/emuelec
    cp ${PKG_DIR}/devices/H616/{h616.conf,asound.conf-h616} ${INSTALL}/usr/lib/emuelec
    cat ${PKG_DIR}/devices/H616/retroarch-core-options.cfg >> ${INSTALL}/usr/config/retroarch/retroarch-core-options.cfg
  fi
  
  mkdir -p ${INSTALL}/usr/share/retroarch-overlays
  cp -r ${PKG_DIR}/overlay/* ${INSTALL}/usr/share/retroarch-overlays
  
  mkdir -p ${INSTALL}/usr/share/common-shaders
  cp -r ${PKG_DIR}/shaders/* ${INSTALL}/usr/share/common-shaders
    
  mkdir -p ${INSTALL}/usr/share/libretro-database
  touch ${INSTALL}/usr/share/libretro-database/dummy
}

post_install() {
  for i in borders effects gamepads ipad keyboards misc; do
    rm -rf "${INSTALL}/usr/share/retroarch-overlays/${i}"
  done

  mkdir -p ${INSTALL}/etc/retroarch-joypad-autoconfig
  cp -r ${PKG_DIR}/gamepads/* ${INSTALL}/etc/retroarch-joypad-autoconfig

  # link default.target to emuelec.target
  ln -sf emuelec.target ${INSTALL}/usr/lib/systemd/system/default.target
  enable_service emuelec-autostart.service
  enable_service emuelec-disable_small_cores.service


  # Remove scripts from OdroidGoAdvance build
  if [[ ${DEVICE} == "OdroidGoAdvance" || "${DEVICE}" == "GameForce" ]]; then 
    for i in "wifi" "sselphs_scraper" "skyscraper" "system_info"; do 
    xmlstarlet ed -L -P -d "/gameList/game[name='${i}']" ${INSTALL}/usr/bin/scripts/setup/gamelist.xml
    rm "${INSTALL}/usr/bin/scripts/setup/${i}.sh"
    done
  fi 

  # For automatic updates we use the buildate
	date +"%m%d%Y" > ${INSTALL}/usr/buildate
	
	ln -sf /storage/roms ${INSTALL}/roms
	
  # We make sure all files in /usr/bin are executables
	find ${INSTALL}/usr/bin -type f -exec chmod +x {} \;
} 
