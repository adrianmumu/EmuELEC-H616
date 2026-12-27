#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# H616 port CI: run `make image` until the job's time budget is used up.
#   h616-build-stage.sh <deadline-epoch>
# Writes status=done|continue|failed to $GITHUB_OUTPUT.
#  done     -> image in /work/target, verified by h616-verify-image.sh
#  continue -> out of time, state saved to /work/out/state/ for the next stage
#  failed   -> a package failed; state is saved too, so a fixed commit can
#              resume from it (workflow input resume_run_id/resume_artifact)
set -u
cd "${GITHUB_WORKSPACE:-$(pwd)}"
DEADLINE=$1
SAVE_MARGIN=$((40 * 60))   # time kept for packing + uploading the state

export PROJECT=Allwinner DEVICE=H616 ARCH=aarch64
export BUILD_DIR=/work/build SOURCES_DIR=/work/sources TARGET_DIR=/work/target
export AUTOREMOVE=yes          # drop each package's build dir once installed
export CCACHE_DISABLE=1        # every package is built once: ccache only eats disk
export MTPROGRESS=no
export THREADCOUNT=$(nproc)
OUT=/work/out
LOG=$OUT/build.log
mkdir -p "$OUT"

budget=$((DEADLINE - $(date +%s) - SAVE_MARGIN))
echo "build budget: $((budget / 60)) min, $(nproc) threads"
if [ "$budget" -lt 600 ]; then
  echo "less than 10 min left, only saving state"; status=continue
else
  setsid bash -c 'exec make image' >>"$LOG" 2>&1 &
  pid=$!
  start=$(date +%s); last=0
  while kill -0 "$pid" 2>/dev/null; do
    sleep 30
    now=$(date +%s)
    if [ $((now - start)) -ge "$budget" ]; then
      echo "time budget reached: stopping the build (process group $pid)"
      kill -TERM -- "-$pid" 2>/dev/null; sleep 60; kill -KILL -- "-$pid" 2>/dev/null
      break
    fi
    if [ $((now - last)) -ge 600 ]; then
      last=$now
      echo "---- $(date -u +%H:%M) $(df -h --output=used,avail /work | tail -1) ----"
      grep -aE "^\s*\[[ 0-9]+/[ 0-9]+\]|BUILD|INSTALL|FAILURE" "$LOG" | tail -5
    fi
  done
  wait "$pid"; rc=$?
  echo "make image exit code: $rc"
  if ls /work/target/*.img.gz >/dev/null 2>&1 && [ "$rc" -eq 0 ]; then
    status=done
  elif grep -aqE "FAILURE|failed to build|^make: \*\*\*" "$LOG" && [ $(( $(date +%s) - start )) -lt "$budget" ]; then
    status=failed
  else
    status=continue
  fi
fi
echo "status=$status"
echo "status=$status" >>"${GITHUB_OUTPUT:-/dev/null}"

# logs (small): last 3000 lines and the per-package thread logs. Artifact
# names may not contain ':' (package names like "foo:host"), so rename.
tail -n 3000 "$LOG" >"$OUT/build-tail.log" 2>/dev/null
mkdir -p "$OUT/logs"
for b in /work/build/build.*; do
  [ -d "$b/.threads/logs" ] || continue
  for f in "$b"/.threads/logs/* "$b"/.threads/plan "$b"/.threads/joblog "$b"/.threads/history; do
    [ -f "$f" ] && cp "$f" "$OUT/logs/$(basename "$f" | tr ':' '_')"
  done
done
if [ "$status" = "failed" ]; then
  echo "::group::build error (last 150 lines of build.log)"
  tail -n 150 "$LOG"
  echo "::endgroup::"
  for f in $(grep -l -E "FAILURE|Error [0-9]|error:" "$OUT"/logs/* 2>/dev/null | head -3); do
    echo "::group::failed package log $(basename "$f")"; tail -n 120 "$f"; echo "::endgroup::"
  done
fi

# base-only build (parallel CI): the finished tree is the input of the
# fan-out workers, so keep it even when done
if [ "$status" != "done" ] || [ "${H616_BASE_ONLY:-no}" = "yes" ]; then
  echo "::group::save state"
  du -sh /work/build /work/sources 2>/dev/null
  mkdir -p "$OUT/state"
  # build tree (absolute paths stay valid: /work is the same in every stage)
  tar -C /work --exclude='build/build.*/.ccache*' -cf - build sources \
    | zstd -T0 -3 -q \
    | split -b 1900m - "$OUT/state/state.tar.zst."
  ls -l "$OUT/state"
  echo "::endgroup::"
fi
