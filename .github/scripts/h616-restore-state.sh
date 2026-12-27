#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port CI: unpack the state saved by the previous stage into /work.
set -eu
dir=${1:-/work/restore}
ls -l "$dir"
cat "$dir"/state.tar.zst.* | zstd -d -T0 -q | tar -C /work -xf -
rm -rf "$dir"
du -sh /work/build /work/sources
