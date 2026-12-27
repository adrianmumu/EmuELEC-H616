# EmuELEC 4.8 → Allwinner H616 ("DISNEY 14", placa athena-p7)

Base: EmuELEC commit `02b45fe` (4.8 "Nexus"). Hardware de referencia: `ESPECIFICACIONES-TV-BOX.md`.

## Arquitectura del port

| Componente | EmuELEC 4.8 original (Amlogic) | Port H616 |
|---|---|---|
| Proyecto/dispositivo | `Amlogic-ce/Amlogic-ng|no|old` | `Allwinner/H616` (nuevo) |
| Kernel | Amlogic 4.9 / 5.15 vendor | Linux **7.4** mainline + parches LibreELEC master (DE33/HDMI, audio hub, Cedrus, AC200/AC300 EPHY) |
| Bootloader | U-Boot Amlogic de Android (`aml_autoscript`) | **U-Boot 2026.10** mainline + **TF-A 2.15.0** (BL31 `sun50i_h616`), escrito en el byte 8192 de la microSD |
| GPU | `opengl-meson` (blob libMali, fbdev) | **Mesa 23.2.1 Panfrost** (Mali-G31 Bifrost), KMS/GBM |
| Drivers extra | gpu-aml, media_modules-aml, wifi-aml… | ninguno (todo en kernel mainline) |
| DTB | `dtb.img` Amlogic | `sun50i-h616-disney14.dtb` en la partición FAT, seleccionado por `extlinux/extlinux.conf` (`FDT /sun50i-h616-disney14.dtb`) |
| Arranque Android/EmuELEC | app "Reboot to EmuELEC" | `ee-android-first` (ver abajo) |

La interfaz y servicios de EmuELEC (EmulationStation, RetroArch, emuladores, scripts `emuelec-*`) son los del árbol 4.8 sin sustituir; el dispositivo H616 sigue la misma ruta Mesa/KMS que ya usa LibreELEC para Allwinner.

## Archivos del port (todo en el árbol de código)

- `projects/Allwinner/devices/H616/options` — definición del dispositivo.
- `projects/Allwinner/devices/H616/linux/linux.aarch64.conf` — config kernel (LibreELEC master + GreenAsia, ZRAM, NTFS3).
- `projects/Allwinner/devices/H616/dts/sun50i-h616-disney14.dts` y `patches/linux/0001-…disney14.patch` — Device Tree de la caja.
- `projects/Allwinner/devices/H616/board/disney14/` — defconfig y DT de U-Boot; `dram.config` **falta** (ver "Bloqueo").
- `projects/Allwinner/devices/H616/packages/{u-boot,atf}` — versiones nuevas solo para H616.
- `projects/Allwinner/devices/H616/packages/ee-android-first/` — arranque Android por defecto.
- `projects/Allwinner/devices/H616/bootloader/mkimage` — escribe U-Boot y deja la tarjeta en "modo Android".
- `projects/Allwinner/patches/{linux,u-boot,atf}/<versión>/` — los parches antiguos de Allwinner se movieron a carpetas por versión para que H616 (7.4 / 2026.10 / 2.15.0) y los demás dispositivos (6.1.73 / 2022.10 / 2.8) no se mezclen.
- `packages/linux/package.mk` (`LINUX=allwinner-h616`), `packages/linux/patches/allwinner-h616/`, `packages/python/devel/pyelftools/`, `scripts/uboot_helper`, `projects/Allwinner/bootloader/release`.
- `tools/vendor-dram-to-uboot.py` — convierte el DT de Android de la caja en `dram.config`.

Historial completo: `git log` en el árbol (`dd6076b` = fuente original intacta).

## Device Tree: qué se describe y de dónde sale

Habilitado (nivel SoC/paquete, igual en todo H616, o confirmado por el MD): UART0 PH0/PH1, microSD (mmc0, 4 bits), USB 0–3 (EHCI/OHCI + OTG en host), receptor IR, display engine DE33 + HDMI, audio hub + audio HDMI, GPU Mali-G31, EMAC1 + EPHY interno AC200/AC300 (PHY id `0x00441400` del MD; U-Boot elige AC200 o AC300 leyendo el SID).

Añadido desde el DT de Android de la propia caja (`/sys/firmware/fdt`, leído en solo lectura el 2026-12-27) y las tensiones reales de `/sys/class/regulator`:

| Bloque | Dato del fabricante | En el DTS |
|---|---|---|
| PMIC | `x-powers,axp1530` en twi5 = s_twi0 (PL0/PL1), dirección 0x36, sin IRQ | `&r_i2c` → `pmic@36`, `x-powers,axp313a` (mismo mapa de registros y raíles) |
| Raíles | dcdc1 0,96 V (VDD-SYS/GPU), dcdc2 CPU, dcdc3 1,50 V (DRAM DDR3), aldo1 1,8 V, dldo1 3,3 V | fijos a lo medido; dcdc2 0,90–1,16 V (extremos de la tabla OPP del fabricante), rampa 200 µV/µs |
| DVFS CPU | tabla OPP con bins por `speed` del SID | `sun50i-h616-cpu-opp.dtsi` + `cpu-supply = <&reg_dcdc2>` |
| DVFS GPU | OPP 306–600 MHz, tensión nunca cambiada (0,96 V) | `operating-points-v2` solo frecuencia, `mali-supply = <&reg_dcdc1>` |
| microSD | `cd-gpios` PF6, activo bajo + pull-up | `cd-gpios` (adiós `broken-cd`) |
| USB | regulador `usb0-drvvbus`, PH8 activo alto, alimenta los 4 puertos | `reg_usb_vbus` en `usb0..3_vbus-supply` |
| Wi-Fi/BT | sdc1 (PG0-PG5), WL_REG_ON PG18, BT_RST_N PG19 (activo bajo), 32 kHz por PG10 | `&mmc1` + `mmc-pwrseq-simple` |

Sigue sin describirse: LEDs y VFD (no aparecen en el DT del fabricante). La eMMC interna (Android) está **desactivada** en Linux: EmuELEC no puede tocarla.

Los volcados originales (`vendor.dtb`, `vendor.dts` descompilado, `regulators.txt`, `info-caja.txt`) se guardan fuera del árbol, en `../caja/`, porque contienen el número de serie y la MAC de la caja.

## Wi-Fi y Bluetooth (Seekwave)

Android usa el driver del fabricante (`skw_sdio 2.0.240722`). Para EmuELEC se integró el paquete `packages/linux-drivers/seekwave-swt6621s` (fuente GPL de github.com/retro98boy/swt6621s, commit `e49829a`, usado en la KickPi K2B V2 con H618; compatibilidad de kernel hasta 7.3). Módulos: `skw_sdio_lite`, `swt6621s_wifi`, `skwbt` + firmware. Chips reconocidos: SWT6621S (SDIO `1FFE:6621`) y SV6160 (`3607:6160`).

Chip de la caja (leído en Android): **SV6160** (`persist.log.tag.module_info = seekwave:SKW6160:0x1:0x00000000`, dispositivo de plataforma `sv6160_wireless1.5`, driver `skw_sdio 2.0.240722`). Está en el controlador SDIO `4021000` (= `mmc1` en mainline). El driver del fabricante declara los IDs SDIO `abcd:1234` y `3607:6160`, aunque en sysfs la función aparece como `0000:0000` (habrá que comprobar en Linux cómo se asocia el driver).

**El Bluetooth va por SDIO**, no por UART: Android usa `/dev/BTCMD`, `/dev/BTDATA`, `/dev/BTAUDIO` y `/dev/BTBOOT` que crea `skw_sdio`. La UART1 (PG6-PG9) del DT del fabricante es un resto del diseño de referencia y no se usa. En EmuELEC, `skwbt` debe registrar un `hci0` para BlueZ (mandos Bluetooth).

Firmware en la caja (`/vendor/etc/firmware`): `SWT6621_{IRAM,DRAM}_SDIO.bin`, `EXEC_KERNEL_IMAGE.bin`/`wcnmodem.bin`, `OS_ROM.bin`, calibraciones `EA6521Q*`/`EA6621Q*_SEEKWAVE_R00005.{bin,ini}`.

Ajustes del paquete para esta caja (no probados en la caja):

- `patches/0001`: Linux 7.4 cambió las funciones de claves de `cfg80211` (`enum nl80211_key_type` en vez de `bool pairwise`).
- `patches/0002`: el SV6160 de la caja se anuncia como SDIO `0000:0000`, así que se activa la entrada `(0, 0)` que el código del fabricante trae comentada.
- Carga retrasada: `seekwave-load.timer` carga `skw_sdio_lite`, `swt6621s_wifi` y `skwbt` 20 s después del arranque, con la autocarga de udev bloqueada (`modprobe.d`). El autor del driver comprobó que cargarlo en el primer segundo bloquea el chip.
- **Firmware del SV6160**: el driver pide `SWT6621_IRAM_SDIO.bin` y `SWT6621_DRAM_SDIO.bin` (los de la caja, no los `SWT6621S_*` del paquete). Al ser firmware propietario de Seekwave, **no está en el repositorio**: se copia de `/vendor/etc/firmware` de la caja (solo lectura) a la carpeta `seekwave-firmware` de la partición FAT de la microSD. `seekwave-load` lo enlaza antes de cargar los módulos (también acepta `/storage/.config/firmware/seekwave`).

Pendiente: probar en la caja Wi-Fi y emparejado de un mando Bluetooth.

## Parámetros de DRAM (resuelto)

El SPL de U-Boot inicializa la RAM antes que nada. `board/disney14/dram.config` ya existe, generado desde la caja:

- El DT de Android 14 (kernel 5.4) no trae propiedades `dram_*` con nombre, sino el `__dram_para_t` de boot0 en bruto como `dram_para[00]`…`dram_para[31]`. `tools/vendor-dram-to-uboot.py` ahora lo traduce con el orden de campos de la libdram H616 (clk, type, dx_odt, dx_dri, ca_dri, odt_en, para1, para2, 14 MR, tpr0, tpr1, tpr2, tpr3, tpr6, tpr10, tpr11, tpr12, tpr13, tpr14).
- Resultado: DDR3, 600 MHz, DX_ODT 0x03030303, DX_DRI 0x0e0e0e0e, CA_DRI 0x1c1c, ODT_EN 1, TPR0 0xc0001008, TPR1 0x80000000, TPR2 0x100, TPR6 0x33808080, TPR10 0x2f00f6, TPR11 0xddddcccc, TPR12 0xeddc7564 (TPR13 = 0x6041 no tiene símbolo en U-Boot).
- PMIC AXP1530: el DT del fabricante solo da el **rango** de cada raíl (mínimo 0,5 V), así que la herramienta ya no lo usa como tensión (antes habría programado la DRAM a 0,5 V). DCDC1 y DCDC3 salen de las tensiones medidas en la caja (0,96 V y 1,50 V); DCDC2 (CPU), de la tensión más alta de la tabla OPP del fabricante a 1008 MHz (la frecuencia del SPL): 1,02 V.

Para regenerarlo (solo lectura en la caja):

```bash
adb connect 192.168.1.49:5555 && adb root
```

```bash
adb pull /sys/firmware/fdt vendor.dtb
```

```bash
adb shell 'for r in /sys/class/regulator/regulator.*; do echo "$(cat $r/name) $(cat $r/microvolts)"; done' > regulators.txt
```

```bash
tools/vendor-dram-to-uboot.py vendor.dtb regulators.txt > projects/Allwinner/devices/H616/board/disney14/dram.config
```

Tras cambiar el DTS de Linux: `tools/regen-disney14-dts-patch.py` regenera `patches/linux/0001-…disney14.patch`.

## Arranque: siempre Android, EmuELEC solo a petición

La ROM del H616 arranca la microSD solo si encuentra una cabecera `eGON.BT0` válida en el byte 8192; si no, arranca Android desde la eMMC.

- La imagen se genera ya con la cabecera desactivada (`eGON.EE0`): con la tarjeta puesta, la caja enciende en **Android**.
- Para entrar en EmuELEC, Android (como root) ejecuta `android/arm-emuelec.sh --reboot` (está en la partición FAT de la tarjeta). Restaura `eGON.BT0` y reinicia.
- En cuanto EmuELEC arranca, el servicio `ee-android-first` vuelve a poner `eGON.EE0`. El siguiente encendido (o un apagón) vuelve a Android.
- Solo se modifican 2 bytes de la microSD y solo si contienen exactamente el marcador esperado; el script de EmuELEC exige que el disco sea tipo `SD`, nunca la eMMC.
- Para desarrollo: un archivo vacío `keep_sdboot` en la partición FAT desactiva el cambio automático. Con `EE_ANDROID_FIRST=no` en la compilación, la imagen sale en modo EmuELEC.

Desde un PC con adb: `adb shell su -c 'sh /storage/<UUID>/android/arm-emuelec.sh --reboot'` (la ruta exacta depende de dónde monte Android la partición EMUELEC).

## Grabar la microSD

Cuando exista `EmuELEC-H616.img` (con balenaEtcher o, en Linux, sustituyendo `sdX` por la tarjeta verificada con `lsblk`):

```bash
sudo dd if=EmuELEC-H616.img of=/dev/sdX bs=4M conv=fsync status=progress
```

No se escribe nada en la caja: la eMMC interna no se modifica.

## Recuperación

- Quitar la microSD: la caja arranca Android como siempre (la eMMC no se toca en ningún paso).
- Si con la tarjeta puesta no arranca nada: quitarla, encender (Android), reformatear o regrabar la tarjeta en el PC.
- Si la tarjeta quedó "armada" y arranca EmuELEC sin querer: apagar y encender (EmuELEC la desarma al arrancar), o en el PC poner los bytes 8201–8203 a `EE0`.
- El bootloader de la caja está bloqueado (`flash.locked=1`) y no se ha tocado.

## Estado

Ver la sección de estado del informe final; se actualiza tras cada compilación.
