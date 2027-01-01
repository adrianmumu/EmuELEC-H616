#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Small EmuELEC changes for ScummVM's own libretro backend (commit 0d62e946).

1. A .scummvm file may hold the name of the game folder next to it: that game is
   detected and started, as scummvm.start does with the standalone ScummVM.
2. Use the data files and themes installed with the standalone ScummVM. They are
   from the same commit; the ones in the bios folder are from an older release.
3. Build Escape from Monkey Island too, like the standalone package.
"""
import sys

ROOT = sys.argv[1] + "/"


def change(path, old, new):
    with open(ROOT + path, encoding="utf-8") as f:
        text = f.read()
    assert text.count(old) == 1, (path, old, text.count(old))
    with open(ROOT + path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text.replace(old, new))


change("backends/platform/libretro/src/libretro-core.cpp",
       "\t\t\ttest_game_status = LIBRETRO_G_SYSTEM->testGame(target_id, false);\n",
       """\t\t\tCommon::FSNode game_dir = parent_dir.getChild(target_id);
\t\t\tif (game_dir.exists() && game_dir.isDirectory()) {
\t\t\t\tparent_dir = game_dir;
\t\t\t\ttest_game_status = LIBRETRO_G_SYSTEM->testGame(parent_dir.getPath().toString().c_str(), true);
\t\t\t} else
\t\t\t\ttest_game_status = LIBRETRO_G_SYSTEM->testGame(target_id, false);
""")
change("backends/platform/libretro/src/libretro-os-utils.cpp",
       "\tCommon::String s_soundfontPath(s_extraDir",
       """\tCommon::String s_dataDir("/usr/local/share/scummvm");
\tif (LibRetroFilesystemNode(s_dataDir).isDirectory()) {
\t\ts_themeDir = s_extraDir = s_dataDir;
\t\tConfMan.removeKey("themepath", Common::ConfigManager::kApplicationDomain);
\t\tConfMan.removeKey("extrapath", Common::ConfigManager::kApplicationDomain);
\t}
\tCommon::String s_soundfontPath(s_extraDir""")
change("engines/grim/configure.engine", '"Escape from Monkey Island" no', '"Escape from Monkey Island" yes')