/* SPDX-License-Identifier: MIT
 * Memory shared between the libretro core and the SDL2 stand-in inside DraStic. */
#pragma once
#include <stdatomic.h>
#include <stdint.h>
#include <time.h>

#define FB_MAX_W 1024
#define FB_MAX_H 768
#define FB_NEW 4u           /* set in `mid` while the core has not taken that frame */
#define RING 16384u         /* stereo frames, power of two */
#define BTN_QUIT 16         /* virtual button after the 16 RetroPad ones */

struct shared {
    atomic_uint attached;   /* the stand-in is loaded */
    atomic_uint quit;       /* the core asks for a clean exit */
    atomic_uint runs;       /* retro_run calls */
    atomic_ullong last_run; /* ms, CLOCK_MONOTONIC */
    atomic_uint presents;
    atomic_uint layout;
    atomic_uint buttons;    /* bit n = RETRO_DEVICE_ID_JOYPAD n */
    atomic_int axis[2];     /* right stick */
    atomic_uint rate;
    atomic_uint head, tail; /* frames written / read */
    atomic_uint mid;        /* triple buffer: index | FB_NEW */
    uint32_t w[3], h[3];
    int16_t ring[RING][2];
    uint16_t fb[3][FB_MAX_W * FB_MAX_H];
};

static inline unsigned long long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000ull + t.tv_nsec / 1000000;
}
