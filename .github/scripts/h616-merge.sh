#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 parallel CI, merge: lay every worker delta over the restored base
# tree. Afterwards h616-build-stage.sh runs the normal `make image`, which
# finds the emulator packages already built (stamps + install_pkg) and only
# builds what is still missing before packing the single image.
set -eu
DIR=${1:-/work/deltas}
R=/work/out/workers-report.txt
mkdir -p /work/out
: >"$R"
for w in $(ls "$DIR" 2>/dev/null | sort -V); do
  parts=$(ls "$DIR/$w"/delta-*.tar.zst.* 2>/dev/null | sort)
  if [ -z "$parts" ]; then echo "$w: no delta" | tee -a "$R"; continue; fi
  size=$(cat $parts | wc -c)
  cat $parts | zstd -d -T0 -q | tar -C /work -xf -
  echo "$w: merged $((size / 1024 / 1024)) MiB" | tee -a "$R"
  rm -rf "${DIR:?}/$w"
done
echo "stamps now: $(ls /work/build/build.*/.stamps 2>/dev/null | wc -l)" | tee -a "$R"
