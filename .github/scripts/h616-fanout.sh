#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 parallel CI, fan-out worker:
#   h616-fanout.sh <index> <workers> <deadline-epoch>
# On top of the restored base build tree, build every <workers>-th emulator
# package (starting at <index>) with the normal EmuELEC multithread builder,
# then pack only what changed since the restore (install_pkg, stamps,
# sysroot additions) as /work/out/delta/. The merge job lays all deltas over
# the base tree, so every worker uses the same toolchain, sysroot, kernel,
# patches and configuration.
set -u
cd "${GITHUB_WORKSPACE:-$(pwd)}"
IDX=$1; N=$2; DEADLINE=$3
export PROJECT=Allwinner DEVICE=H616 ARCH=aarch64
export BUILD_DIR=/work/build SOURCES_DIR=/work/sources TARGET_DIR=/work/target
export AUTOREMOVE=yes CCACHE_DISABLE=1 THREADCOUNT=$(nproc)
OUT=/work/out; mkdir -p "$OUT/delta" "$OUT/logs"

mapfile -t ALL < <(bash .github/scripts/h616-list-emulators.sh)
MINE=()
for i in "${!ALL[@]}"; do [ $((i % N)) -eq "$IDX" ] && MINE+=("${ALL[$i]}"); done
echo "worker $IDX/$N: ${#ALL[@]} emulator packages in total, mine: ${MINE[*]:-none}"
printf '%s\n' "${MINE[@]}" >"$OUT/worker-$IDX-packages.txt"
[ ${#MINE[@]} -gt 0 ] || { echo "status=done" >>"${GITHUB_OUTPUT:-/dev/null}"; exit 0; }

touch /work/restore.marker; sleep 2
budget=$((DEADLINE - $(date +%s) - 25 * 60))
setsid bash -c 'exec scripts/build_mt "$@"' _ "${MINE[@]}" >"$OUT/worker-$IDX.log" 2>&1 &
pid=$!; start=$(date +%s)
while kill -0 "$pid" 2>/dev/null; do
  sleep 30
  if [ $(( $(date +%s) - start )) -ge "$budget" ]; then
    echo "time budget reached"; kill -TERM -- "-$pid"; sleep 60; kill -KILL -- "-$pid"; break
  fi
done
wait "$pid"; rc=$?
echo "build_mt exit code: $rc"
tail -n 60 "$OUT/worker-$IDX.log"
for b in /work/build/build.*; do
  for f in "$b"/.threads/logs/*; do [ -f "$f" ] && cp "$f" "$OUT/logs/$(basename "$f" | tr ':' '_')"; done
done

# delta: everything created or changed after the restore, without logs/locks
( cd /work && find build -newer /work/restore.marker \( -type f -o -type l \) \
      ! -path '*/.threads/*' ! -path '*/.ccache*' -print0 ) >"$OUT/delta.list"
echo "delta files: $(tr -cd '\0' <"$OUT/delta.list" | wc -c)"
tar -C /work --null -T "$OUT/delta.list" -cf - | zstd -T0 -3 -q | split -b 1900m - "$OUT/delta/delta-$IDX.tar.zst."
ls -l "$OUT/delta"
[ "$rc" -eq 0 ] && st=done || st=failed
echo "status=$st" >>"${GITHUB_OUTPUT:-/dev/null}"
exit "$rc"
