#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Adapts the generated es_systems.cfg to the Allwinner H616 (4x A53, Mali-G31).

Called by package.mk only when DEVICE=H616. Keep the lists in sync with the
H616 block of packages/sx05re/emuelec/package.mk.
"""

import sys
import xml.etree.ElementTree as ET

# Emulators/cores that are not built for H616 (any core ending in _32b is dropped too:
# there is no 32-bit Mesa in the tree).
DROP_EMULATORS = {"Duckstation", "dolphin", "gmloader"}
DROP_CORES = {
    "mame", "mame2016", "mesen", "mesen-s", "quicknes",
    "virtualjaguar", "mednafen_saturn", "same_cdi",
}

# system: (emulator, core). Systems not listed keep the EmuELEC default.
DEFAULTS = {
    # FCEUmm costs clearly less CPU than the cycle-accurate Nestopia
    "nes": ("libretro", "fceumm"),
    "nesh": ("libretro", "fceumm"),
    "famicom": ("libretro", "fceumm"),
    "fds": ("libretro", "fceumm"),
    # snes9x2010 leaves headroom on A53 for SuperFX/SA-1; current snes9x stays selectable
    "snes": ("libretro", "snes9x2010"),
    "sfc": ("libretro", "snes9x2010"),
    "snesh": ("libretro", "snes9x2010"),
    # only core with a 32X; upstream has no default set
    "sega32x": ("libretro", "picodrive"),
    # 64-bit build: NEON GPU + ari64 dynarec (the _32b one does not exist here)
    "psx": ("libretro", "pcsx_rearmed"),
    # AdvanceMAME draws on fbdev/software; mame2003-plus runs through RetroArch on KMS
    "mame": ("libretro", "mame2003_plus"),
}


def main(path):
    tree = ET.parse(path)
    root = tree.getroot()

    for system in list(root.findall("system")):
        name = system.findtext("name")
        emulators = system.find("emulators")
        if emulators is None or len(emulators) == 0:
            continue

        for emulator in list(emulators):
            cores = emulator.find("cores")
            for core in list(cores) if cores is not None else []:
                if core.text in DROP_CORES or core.text.endswith("_32b"):
                    cores.remove(core)
            if emulator.get("name") in DROP_EMULATORS or cores is None or len(cores) == 0:
                emulators.remove(emulator)

        if len(emulators) == 0:
            print(f"H616: {name} removed, no emulator is built for it")
            root.remove(system)
            continue

        if name in DEFAULTS:
            wanted = DEFAULTS[name]
            found = False
            for emulator in emulators:
                for core in emulator.find("cores"):
                    core.attrib.pop("default", None)
                    if (emulator.get("name"), core.text) == wanted:
                        core.set("default", "true")
                        found = True
            if not found:
                sys.exit(f"H616: {name} has no {wanted[0]}/{wanted[1]} core")

    tree.write(path, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    main(sys.argv[1])
