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
# same ROM with the header of a retail game, so DraStic gives it a save chip instead of a flashcart
python3 - "$rom" "$T/chip.nds" <<'FIN'
import sys
b = bytearray(open(sys.argv[1], 'rb').read())
b[0x0c:0x12] = b'ATSE01'
c = 0xffff
for x in b[:0x15e]:
    c ^= x
    for _ in range(8): c = c >> 1 ^ (0xa001 if c & 1 else 0)
b[0x15e:0x160] = c.to_bytes(2, 'little')
open(sys.argv[2], 'wb').write(b)
FIN
copias() { ls -l "$D/backup"; for f in "$D"/backup/*; do head -c 4 "$f" | xxd; done; }
correr chip1 0 "$T/chip.nds" 400 "$O/chip1" 100:3:4 390:p; copias
correr chip2 0 "$T/chip.nds" 206 "$O/chip2" 190:p 200:3:4; copias   # saved an instant before leaving
correr chip3 0 "$T/chip.nds" 200 "$O/chip3" 190:p
# DraStic's own savestates, from its menu: save at 200, load at 500 of a new run
correr estado1 0 "$rom" 400 "$O/estado1" 200:14:5 220:5:4 230:5:4 240:5:4 250:5:4 260:5:4 270:p 280:8:4 390:p; ls -l "$D/savestates"; [ -n "$(ls "$D/savestates")" ] || mal "no savestate"
correr estado2 0 "$rom" 700 "$O/estado2" 490:p 500:14:5 520:5:4 530:5:4 540:5:4 550:5:4 560:p 570:8:4 690:p
python3 -c "import sys,zipfile; zipfile.ZipFile(sys.argv[2],'w',8).write(sys.argv[1],'prueba.nds')" "$rom" "$T/enzip.zip"
7z a -bd "$T/en7z.7z" "$rom" > /dev/null
correr zip 0 "$T/enzip.zip" 200 "$O/zip" 190:p
correr 7z 0 "$T/en7z.7z" 200 "$O/7z" 190:p
TIMES=3 correr tres_veces 0 "$rom" 200 "$O/tres" 190:p
correr salir_en_menu 0 "$rom" 300 "$O/salir" 200:14:5 290:p
correr exit_drastic 4 "$rom" 600 "$O/exit" 200:14:5 260:4:4 300:p 310:8:4
i=0; for l in "una encima de otra" "una sola" "una al lado de otra"; do i=$((i+1)); LAYOUT=$l correr "pantallas$i" 0 "$rom" 200 "$O/pantallas$i" 190:p; done
grep -c . "$D/config/drastic.cfg"; cp "$D/config/drastic.cfg" "$O/"
EE_DRASTIC_DIR=/nada correr sin_drastic 3 "$rom" 100 "$O/x"
# a file that is not a game: DraStic hangs on it, the core must still leave
head -c 1000 /dev/urandom > "$T/rota.nds"; timeout 60 ./frontend $core "$T/rota.nds" 100 "$O/x"; huerfanos rom_rota
echo "== frontend killed with -9, running and paused"
./frontend $core "$rom" 3000 "$O/x" > /dev/null 2>&1 & p=$!; sleep 3; kill -9 $p; sleep 5; huerfanos kill9
./frontend $core "$rom" 3000 "$O/x" 60:s 61:s 62:s > /dev/null 2>&1 & p=$!; sleep 3; kill -9 $p; sleep 5; huerfanos kill9_paused

echo "== RetroArch"
printf 'video_driver = "gl"\naudio_driver = "null"\nvideo_vsync = "false"\nvrr_runloop_enable = "true"\nmenu_driver = "rgui"\nconfig_save_on_exit = "false"\n' > "$T/ra.cfg"
timeout 90 xvfb-run -a retroarch --verbose --config "$T/ra.cfg" -L "$PWD/drastic_libretro.so" --max-frames=600 --max-frames-ss --max-frames-ss-path="$O/retroarch.png" "$rom" > "$O/retroarch.txt" 2>&1
echo "exit $?"; retroarch --version 2>&1 | head -3; grep -iE 'drastic|core|geometry|error|warn' "$O/retroarch.txt" | head -40; huerfanos retroarch
for f in "$O"/*.ppm; do convert "$f" "${f%.ppm}.png" && mv "$f" "$T/"; done
echo "failures: $fallos"; [ $fallos = 0 ]