#!/bin/bash
# SPDX-License-Identifier: MIT
# probar.sh <folder with drastic/ and delve.nds>
cd "$(dirname "$0")/.." || exit 1
T=$1; O=$PWD/salida; mkdir -p "$O"
export EE_DRASTIC_DIR=$T/drastic EE_SDL_TRACE=1
mkdir -p "$EE_DRASTIC_DIR/ee-lib"; cp libSDL2-2.0.so.0 "$EE_DRASTIC_DIR/ee-lib/"
rom=$PWD/prueba/rom/prueba.nds
nproc; getconf PAGESIZE
for f in drastic_libretro.so libSDL2-2.0.so.0; do
  readelf -d $f | grep NEEDED; objdump -T $f | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1
done
correr() { local n=$1; shift; echo "== $n"; timeout 120 ./frontend ./drastic_libretro.so "$@" > "$O/$n.txt" 2>&1; echo "exit $?"; cat "$O/$n.txt"
  cp "$EE_DRASTIC_DIR/ee-lib/drastic.log" "$O/$n.log"; pgrep -a drastic && echo "ORPHAN after $n"; }
correr rom "$rom" 1500 "$O/rom" 60:p 300:p 320:8:20 330:p 360:0:20 370:p 400:4:20 410:p 440:16:30 480:13:20 490:p 520:12:5 560:p 600:14:5 660:p 700:5:5 760:p 800:0:5 860:p 1000:p
correr delve "$T/delve.nds" 1200 "$O/delve" 120:p 300:p 400:3:10 500:p 600:8:10 800:p 1100:p
head -c 6000 "$O/rom.log"
cat "$EE_DRASTIC_DIR/config/drastic.cfg" > "$O/drastic.cfg"; ls -R "$EE_DRASTIC_DIR" | head -60
for f in "$O"/*.ppm; do convert "$f" "${f%.ppm}.png" && mv "$f" "$T/"; done
true