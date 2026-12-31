# SPDX-License-Identifier: MIT
CFLAGS = -O3 -mcpu=cortex-a53 -Wall -Wextra -Werror -fPIC -fvisibility=hidden
all: drastic_libretro.so libSDL2-2.0.so.0 frontend
drastic_libretro.so: core.c comun.h libretro.h
	$(CC) $(CFLAGS) -shared -s -Wl,--no-undefined -o $@ core.c
libSDL2-2.0.so.0: sdl.c comun.h
	$(CC) $(CFLAGS) -shared -s -Wl,--no-undefined -Wl,-soname,$@ -o $@ sdl.c -pthread
frontend: prueba/frontend.c libretro.h
	$(CC) -O2 -Wall -o $@ prueba/frontend.c -ldl -lm