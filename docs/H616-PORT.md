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

**No** descrito a propósito (depende del cableado de la placa y no se inventa): PMIC y sus tensiones (sin DVFS: CPU/GPU a la frecuencia de arranque), GPIO de detección de tarjeta (`broken-cd`, se sondea), interruptores VBUS USB, encendido del Wi-Fi/BT Seekwave, LEDs/VFD. La eMMC interna (Android) está **desactivada** en Linux: EmuELEC no puede tocarla.

## Wi-Fi y Bluetooth (Seekwave)

Android usa el driver del fabricante (`skw_sdio 2.0.240722`). Para EmuELEC se integró el paquete `packages/linux-drivers/seekwave-swt6621s` (fuente GPL de github.com/retro98boy/swt6621s, commit `e49829a`, usado en la KickPi K2B V2 con H618; compatibilidad de kernel hasta 7.3). Módulos: `skw_sdio_lite`, `swt6621s_wifi`, `skwbt` + firmware. Chips reconocidos: SWT6621S (SDIO `1FFE:6621`) y SV6160 (`3607:6160`).

Pendiente: confirmar el ID SDIO del chip de la caja, describir en el DTS el controlador SDIO (mmc1), el pin de encendido y el UART del Bluetooth a partir de `vendor.dtb`, y compilar contra el kernel 7.4 (no compilado todavía).

## Bloqueo actual: parámetros de DRAM

El SPL de U-Boot inicializa la RAM antes que nada. El H616 necesita tipo de DRAM, frecuencia y los valores DX_ODT, DX_DRI, CA_DRI, ODT_EN, TPR0/1/2/6/10/11/12 de **esta** placa. El MD solo da 2 GB y 600 MHz. Sin ellos la compilación de U-Boot se detiene con un mensaje (no se generan valores supuestos). Para obtenerlos (solo lectura):

```bash
adb connect 192.168.1.49
```

```bash
adb pull /sys/firmware/fdt vendor.dtb
```

```bash
tools/vendor-dram-to-uboot.py vendor.dtb > projects/Allwinner/devices/H616/board/disney14/dram.config
```

Si `adb pull` da permiso denegado, primero `adb root`. El mismo `vendor.dtb` sirve para completar PMIC, GPIO de tarjeta y regulador de Wi-Fi en el DTS.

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
