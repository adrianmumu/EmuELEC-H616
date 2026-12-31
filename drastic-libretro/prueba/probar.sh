#!/bin/bash
# SPDX-License-Identifier: MIT
# probar.sh <folder with drastic/, prueba.nds and the free games>
cd "$(dirname "$0")/.." || exit 1
T=$1; O=$PWD/salida; mkdir -p "$O"; fallos=0
export EE_DRASTIC_DIR=$T/drastic
D=$EE_DRASTIC_DIR
mkdir -p "$D/ee-lib"; cp libSDL2-2.0.so.0 "$D/ee-lib/"
rom=$T/prueba.nds; core=./drastic_libretro.so
for f in drastic_libretro.so libSDL2-2.0.so.0; do
  readelf -d $f | grep NEEDED; objdump -T $f | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1
done
mal() { echo "FAIL: $*"; fallos=$((fallos+1)); }
huerfanos() { pgrep -a drastic && mal "$1 left DraStic running"; }
correr() { local n=$1 q=$2; shift 2; echo "== $n"; timeout 120 ./frontend $core "$@" > "$O/$n.txt" 2>&1; local e=$?
  cat "$O/$n.txt"; [ $e = "$q" ] || mal "$n exit $e, expected $q"; grep -q 'killing it' "$O/$n.txt" && mal "$n had to be killed"
  cp "$D/ee-lib/drastic.log" "$O/$n.log"; huerfanos "$n"; }

EE_SDL_TRACE=1 correr rom 0 "$rom" 1500 "$O/rom" 60:p 300:p 320:8:20 330:p 360:0:20 370:p 400:4:20 410:p 415:3:4 440:16:30 480:13:20 490:p 520:12:5 560:p 600:14:5 660:p 700:5:5 760:p 800:0:5 860:p 900:s 1000:p
# every button: B Y SELECT START UP DOWN LEFT RIGHT A X L R; START last, 6 frames before leaving
correr botones 0 "$rom" 380 "$O/botones" 100:0:4 110:1:4 120:2:4 130:4:4 140:5:4 150:6:4 160:7:4 170:8:4 180:9:4 190:10:4 200:11:4 220:p 374:3:4
correr guardado 0 "$rom" 200 "$O/guardado" 190:p
ls -l "$D/backup"; for f in "$D"/backup/*; do head -c 4 "$f" | xxd; done
TIMES=3 correr tres_veces 0 "$rom" 200 "$O/tres" 190:p
correr salir_en_menu 0 "$rom" 300 "$O/salir" 200:14:5 290:p
correr exit_drastic 4 "$rom" 600 "$O/exit" 200:14:5 260:4:4 300:p 310:8:4
i=0; for l in "una encima de otra" "una sola" "una al lado de otra"; do i=$((i+1)); LAYOUT=$l correr "pantallas$i" 0 "$rom" 200 "$O/pantallas$i" 190:p; done
grep -c . "$D/config/drastic.cfg"; cp "$D/config/drastic.cfg" "$O/"
for g in "$T"/juegos/*.nds; do n=$(basename "$g" .nds); correr "$n" 0 "$g" 1500 "$O/$n" 300:p 400:3:10 600:p 700:8:10 900:p 1000:8:10 1400:p; done
EE_DRASTIC_DIR=/nada correr sin_drastic 3 "$rom" 100 "$O/x"
head -c 1000 /dev/urandom > "$T/rota.nds"; correr rom_rota 3 "$T/rota.nds" 100 "$O/x"
echo "== frontend killed with -9, running and paused"
./frontend $core "$rom" 3000 "$O/x" > /dev/null 2>&1 & p=$!; sleep 3; kill -9 $p; sleep 5; huerfanos kill9
./frontend $core "$rom" 3000 "$O/x" 60:s 61:s 62:s > /dev/null 2>&1 & p=$!; sleep 3; kill -9 $p; sleep 5; huerfanos kill9_paused

echo "== RetroArch"
printf 'video_driver = "gl"\naudio_driver = "null"\nvideo_vsync = "false"\nmenu_driver = "rgui"\nconfig_save_on_exit = "false"\n' > "$T/ra.cfg"
timeout 90 xvfb-run -a retroarch --verbose --config "$T/ra.cfg" -L "$PWD/drastic_libretro.so" --max-frames=600 --max-frames-ss --max-frames-ss-path="$O/retroarch.png" "$rom" > "$O/retroarch.txt" 2>&1
echo "exit $?"; retroarch --version 2>&1 | head -3; grep -iE 'drastic|core|geometry|error|warn' "$O/retroarch.txt" | head -40; huerfanos retroarch
for f in "$O"/*.ppm; do convert "$f" "${f%.ppm}.png" && mv "$f" "$T/"; done
echo "failures: $fallos"; [ $fallos = 0 ]