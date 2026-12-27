#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Regenerate the kernel patch that adds the DISNEY 14 DTS from the
canonical copy in projects/Allwinner/devices/H616/dts/.

  tools/regen-disney14-dts-patch.py

Keeps the Makefile hunk of the existing patch and rewrites the new-file hunk.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEV = os.path.join(ROOT, "projects", "Allwinner", "devices", "H616")
DTS = os.path.join(DEV, "dts", "sun50i-h616-disney14.dts")
PATCH = os.path.join(DEV, "patches", "linux",
                     "0001-arm64-dts-allwinner-h616-add-disney14.patch")
MARK = "diff -Nur a/arch/arm64/boot/dts/allwinner/sun50i-h616-disney14.dts"


def main():
    old = open(PATCH, encoding="utf-8", newline="").read().replace("\r\n", "\n")
    head = old.split(MARK)[0]
    if head == old:
        raise SystemExit("unexpected patch layout: DTS hunk not found")
    lines = open(DTS, encoding="utf-8", newline="").read().replace("\r\n", "\n").split("\n")
    if lines[-1] == "":
        lines.pop()
    path = "arch/arm64/boot/dts/allwinner/sun50i-h616-disney14.dts"
    out = [head + MARK + " b/" + path,
           "--- a/%s\t1970-01-01 00:00:00.000000000 +0000" % path,
           "+++ b/%s\t2026-12-27 00:00:00.000000000 +0000" % path,
           "@@ -0,0 +1,%d @@" % len(lines)]
    out += ["+" + l for l in lines]
    with open(PATCH, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    print("%s: %d DTS lines" % (os.path.relpath(PATCH, ROOT), len(lines)))


if __name__ == "__main__":
    sys.exit(main())
