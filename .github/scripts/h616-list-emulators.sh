#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Print the emulator/core packages of the H616 image (H616_EMULATORS from
# packages/sx05re/emuelec/package.mk), one per line, sorted.
cd "${GITHUB_WORKSPACE:-$(pwd)}"
export PROJECT=Allwinner DEVICE=H616 ARCH=aarch64
export BUILD_DIR=/work/build SOURCES_DIR=/work/sources TARGET_DIR=/work/target
( . config/options emuelec >/dev/null 2>&1; echo "${H616_EMULATORS}" ) | tr ' ' '\n' | sed '/^$/d' | sort -u
