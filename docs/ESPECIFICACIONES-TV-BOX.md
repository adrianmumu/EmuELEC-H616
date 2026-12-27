# TV Box "DISNEY 14": especificaciones reales

Leído directamente del hardware de la TV Box por ADB el **27-12-2026** (192.168.1.49), solo con comandos de lectura (no se cambió nada).
Cada dato indica de dónde sale. Cuando el sistema dice una cosa y el hardware otra, se indican las dos.

---

## ⚠️ Lo que la caja dice y no es verdad

| Dato | Lo que dice el sistema | **Lo real** | Cómo se comprobó |
|---|---|---|---|
| **Memoria RAM** | 4 GB | **2 GB** | `/proc/meminfo` marca justo 4.194.304 kB (número redondo inventado). El árbol de hardware (device tree) declara 0x80000000 = 2048 MB, el arranque dice `ro.boot.dramsize=2048` y las zonas de memoria del kernel suman 2048 MB (1965 MB usables). |
| **Almacenamiento** | 64 GB | **16 GB** | Android informa 64 GB de datos (`diskstats`), pero el chip eMMC tiene 30.777.344 sectores = 15,8 GB, y la partición de datos real es de 11 GB. |
| **Versión de Android** | 14.0 | **Android 12** (API 31) | La huella del sistema, del vendor y del arranque dicen 12 (`SP1A.211105.004`). Solo la propiedad visible se cambió a "14.0". |
| **Procesador** | "IK318" (`ro.soc.model`) | **Allwinner H616** | El device tree dice `allwinner,h616` / `sun50iw9p1`. "IK318" es un nombre comercial del fabricante de la caja. |
| **Cámara / pantalla táctil** | Declaradas | **No tiene** | 0 cámaras detectadas y ningún dispositivo táctil conectado. |

---

## Procesador (CPU)

| | |
|---|---|
| Chip (SoC) | **Allwinner H616** (familia sun50iw9, `sunxi_chiptype 0x2100`) |
| Núcleos | **4 × ARM Cortex-A53** (CPU part 0xd03, rev 4) |
| Frecuencia | 480 MHz mín. – **1,416 GHz** máx. (pasos: 480, 720, 1032, 1104, 1200, 1296, 1416 MHz) |
| Arquitectura | ARMv8-A, pero **Android funciona solo en 32 bits** (`armeabi-v7a`, sin ABI de 64 bits) |
| Extensiones | NEON, VFPv4, AES, SHA1/SHA2, CRC32 |
| Temperatura (al leer) | CPU 63,6 °C · GPU 65,3 °C · RAM 64,5 °C · vídeo 62,7 °C (carga media ~1,1) |

## Gráficos (GPU)

| | |
|---|---|
| GPU | **ARM Mali-G31 MP1** (1 núcleo, r0p0) |
| Frecuencia | 306 – **600 MHz** |
| APIs | OpenGL ES 3.2 (driver r20p0), **Vulkan 1.1**, EGL 1.4 |

## Memoria

| | |
|---|---|
| RAM física | **2 GB** (DDR, a 600 MHz según `ro.boot.dramfreq`) |
| RAM usable por el sistema | ~1965 MB |
| Swap (zram, RAM comprimida) | 1,44 GB |
| Límite por app (heap) | 512 MB |

## Almacenamiento interno

| | |
|---|---|
| Chip | **eMMC SK hynix "HAG4a2"** (fabricante 0x90), fabricado **02/2018** |
| Capacidad real | **16 GB** (15,8 GB) |
| Partición de datos (apps y archivos) | 11 GB — 4,9 GB usados, 5,9 GB libres |
| Desgaste | Indicador de vida 0x01 = 0–10 % usado (en buen estado) |
| Velocidad de escritura reciente | ~11,6 MB/s (medida del propio Android) |
| Cifrado | No soportado |

## Sistema

| | |
|---|---|
| Android real | **12** (API 31), compilación `SP1A.211105.004`, del 24-04-2025 |
| Parche de seguridad | 05-02-2022 |
| Kernel | Linux **5.4.125** (compilado 24-04-2025) |
| Tipo de compilación | `userdebug` / `test-keys` (firma de pruebas, no oficial de Google) |
| Modelo | DISNEY 14 · placa `athena-p7` (exdroid / apollo) · marca Allwinner |
| Treble / actualización A/B | Sí / Sí |
| Bootloader | Bloqueado (`flash.locked=1`), no se ha tocado |
| Número de serie | 3c001031774447a1c13 |

## Vídeo y pantalla

| | |
|---|---|
| Salida HDMI | **1080p a 60 Hz** (YUV444, 8 bits, BT.709) hacia un **televisor LG** |
| Resolución de la interfaz de Android | 1280 × 720 a 213 dpi (se escala a 1080p en la salida) |
| HDR | HDR10 y HLG |
| HDMI-CEC | El hardware lo declara, pero está apagado en ajustes |
| Decodificación por hardware | **H.265/HEVC, H.264/AVC, VP9**, VP8, MPEG-1/2/4, VC-1, WMV, DivX/Xvid, MJPEG (+ versiones seguras para Netflix y similares de AVC, HEVC y VP9) |
| Codificación por hardware | H.264/AVC |

## Audio

| | |
|---|---|
| Salidas | HDMI (activa), S/PDIF (óptica/coaxial), códec analógico, I2S |
| Al leer | 44,1 kHz, 16 bits por HDMI |

## Red

| | |
|---|---|
| Wi-Fi | Chip **Seekwave** (driver `skw_sdio` 2.0.240722, firmware rev31114-rev31184), **Wi-Fi 6 (802.11ax)** |
| Conexión al leer | Señal -49 dBm (buena), 286 Mbps de enlace, máximo soportado 600 Mbps |
| Ethernet | Allwinner GMAC por RMII con PHY interno (id 0x00441400) → **máximo 100 Mbps**. Cable desconectado al leer. |
| MAC Ethernet | 58:eb:81:f2:3f:24 |

## Bluetooth

| | |
|---|---|
| Chip | **Seekwave** (el mismo combo que el Wi-Fi, por UART `/dev/ttyAS1`) |
| Tipo | Bluetooth clásico + **Bluetooth LE** |
| Nombre / dirección | DISNEY 14 · BC:9A:98:65:74:CE |
| Dispositivos emparejados | 3 dispositivos de entrada (mando MG4 y otros) |

## USB y periféricos

| | |
|---|---|
| Puertos USB | **USB 2.0** (4 controladores EHCI a 480 Mbps). No hay USB 3.0. |
| Conectado al leer | Mando "Twin USB Joystick" (USB 1.1) |
| Mandos | MG4 por Bluetooth (con micrófono, teclado y ratón), receptor infrarrojo (`sunxi-ir`) |
| Otros | Modo host USB, accesorio USB, Wi-Fi Direct, Picture-in-Picture, Leanback (Android TV) |

---

## En resumen

Es una TV Box de **gama de entrada**: procesador **Allwinner H616 de 4 núcleos a 1,4 GHz**, **2 GB de RAM** y **16 GB de almacenamiento**, con Android 12 en 32 bits.
El fabricante la anuncia como 4 GB / 64 GB / Android 14, pero esos números están **falseados por software**: el hardware real es la mitad de RAM y la cuarta parte de almacenamiento.

Lo bueno: decodifica vídeo H.265, H.264 y VP9 por hardware (YouTube, Netflix), tiene Wi-Fi 6 y su memoria interna está casi sin desgaste.
Lo flojo: con 2 GB de RAM y 32 bits no conviene tener muchas apps abiertas a la vez, y los juegos pesados van justos (la GPU tiene un solo núcleo).
