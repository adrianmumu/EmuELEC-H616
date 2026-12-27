# Prompt para continuar el port en local

Copia todo lo que está debajo de la línea en el chat nuevo (Claude Code en tu PC, con el zip descomprimido en la carpeta de trabajo y la TV Box encendida en la misma red).

---

Continuamos el port de **EmuELEC 4.8 (commit `02b45fe`) a mi TV Box Allwinner H616** ("DISNEY 14", placa athena-p7). Ahora estás en local: puedes usar `adb` contra la caja en `192.168.1.49:5555`.

## Estado del trabajo (está en esta carpeta, con historial git)

- Árbol: `EmuELEC/`. El primer commit (`dd6076b`) es el código original intacto; los siguientes son el port. Lee primero `EmuELEC/docs/H616-PORT.md` y `git log`.
- Dispositivo nuevo: `projects/Allwinner/devices/H616/` (kernel Linux 7.4 + parches LibreELEC master para H616, U-Boot 2026.10 + TF-A 2.15.0, Mesa Panfrost para Mali-G31). Los parches antiguos de Allwinner están en carpetas por versión (`projects/Allwinner/patches/{linux/6.1.73,linux/7.4,u-boot/2022.10,u-boot/5508406…,atf/2.8,atf/2.15.0}`).
- Device Tree de la caja: `projects/Allwinner/devices/H616/dts/sun50i-h616-disney14.dts` (+ `patches/linux/0001-…disney14.patch`). Compila contra el 7.4 parcheado. Solo describe bloques del SoC y lo confirmado en `docs/ESPECIFICACIONES-TV-BOX.md`; faltan PMIC, regulador de CPU/GPU, GPIO de detección de tarjeta y Wi-Fi/BT. La eMMC interna está desactivada a propósito.
- DTB integrado: va en la partición FAT y `extlinux/extlinux.conf` lo selecciona (`FDT /sun50i-h616-disney14.dtb`).
- U-Boot: placa `disney14` (`board/disney14/`). La compilación se detiene a propósito hasta que exista `board/disney14/dram.config`, que se genera con `tools/vendor-dram-to-uboot.py vendor.dtb`.
- Wi-Fi/BT Seekwave: paquete `packages/linux-drivers/seekwave-swt6621s` (GPL, retro98boy/swt6621s `e49829a`; chips SDIO `1FFE:6621` y `3607:6160`). Sin compilar ni confirmar el chip.
- Arranque "siempre Android": paquete `packages/ee-android-first` del dispositivo + `bootloader/mkimage`. La imagen sale con la cabecera boot0 de la microSD desactivada (`eGON.EE0`); `android/arm-emuelec.sh --reboot` (como root en Android) la activa para un solo arranque y EmuELEC la vuelve a desactivar al iniciar. Probado solo en imagen simulada. **Debe conservarse.**
- Nada se ha compilado todavía: en la nube no había disco suficiente (4 núcleos, 57 GB libres).

## Lo que tienes que hacer

1. **Leer datos de la caja, SOLO LECTURA.** Nunca escribas, borres ni flashees nada en la TV Box (ni eMMC, ni particiones, ni bootloader). Con `adb connect 192.168.1.49` (y `adb root` si hace falta):
   - `adb pull /sys/firmware/fdt vendor.dtb` y descompilarlo con `dtc`.
   - ID del chip Wi-Fi: `cat /sys/bus/sdio/devices/*/vendor /sys/bus/sdio/devices/*/device`, `lsmod`, firmware en `/vendor/etc/firmware` y `/vendor/firmware`, `dmesg | grep -i skw`.
   - Si `vendor.dtb` no trae los parámetros de DRAM, leer boot0 de la eMMC con `dd` hacia un archivo (solo lectura) y analizarlo con sunxi-fw.
2. **Generar `dram.config`** con `tools/vendor-dram-to-uboot.py` (no inventar ningún valor; si falta uno, parar y decírmelo).
3. **Completar el DTS** con lo que diga `vendor.dtb`: PMIC y tensiones (para activar DVFS de CPU y GPU), GPIO de detección de la microSD, Wi-Fi en mmc1 (pin de encendido, reloj 32 kHz) y Bluetooth en su UART. Regenerar el parche del kernel y comprobar que compila.
4. **Compilar** en Linux (WSL2 si es Windows), con usuario normal (no root), unos 150 GB libres o más (estimación):
   `PROJECT=Allwinner DEVICE=H616 ARCH=aarch64 make image`
   Arreglar los fallos de compilación en el código, documentándolos en commits. Si el driver Seekwave no compila contra 7.4, adaptarlo.
5. **Entregar `EmuELEC-H616.img`** y verificar: tabla de particiones MBR, U-Boot en 8 KiB con `eGON.EE0`, kernel, DTB, `extlinux.conf`, SYSTEM squashfs con EmulationStation y RetroArch, `android/arm-emuelec.sh` en la FAT.
6. **Prueba en la caja** (yo grabo la microSD): armar con `arm-emuelec.sh` desde Android, comprobar el arranque por HDMI, Panfrost, mando USB, IR, Ethernet, Wi-Fi y Bluetooth, y que el siguiente encendido vuelva a Android. Decirme claramente qué funcionó y qué no.

Reglas: base EmuELEC 4.8 (no Batocera ni Lakka), no inventar GPIO/voltajes/direcciones/DRAM, no declarar nada funcionando sin probarlo, conservar la imagen y el firmware originales de la caja.
