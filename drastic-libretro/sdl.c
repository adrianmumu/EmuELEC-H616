/* SPDX-License-Identifier: MIT
 * Stand-in for libSDL2 with only what DraStic calls: pictures, sound and pad go
 * through memory shared with drastic_libretro.so instead of a window. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "comun.h"

#define API __attribute__((visibility("default")))

typedef struct { int x, y, w, h; } Rect;
typedef struct { uint32_t fmt; int w, h, refresh; void *drv; } DisplayMode;
typedef void (*AudioCb)(void *, uint8_t *, int);
typedef struct {
    int freq; uint16_t format; uint8_t channels, silence; uint16_t samples, pad;
    uint32_t size; AudioCb cb; void *user;
} AudioSpec;
typedef union {
    uint32_t type;
    struct { uint32_t type, ts; int32_t which; uint8_t axis, p1, p2, p3; int16_t value; } axis;
    struct { uint32_t type, ts; int32_t which; uint8_t button, state; } button;
    uint8_t pad[56];
} Event;
typedef struct { uint32_t fmt; int w, h, bpp, blend; uint8_t *px; } Texture;

#define FMT_RGB565 0x15151002u
#define DISPLAY_W 512
#define DISPLAY_H 384

static struct shared *S;
static pid_t parent;
static int trace, win_w = DISPLAY_W, win_h = DISPLAY_H, log_w, log_h;
static unsigned back = 1;          /* the core starts with buffer 0, `mid` is 2 */
static uint32_t draw_color;
static char dummy;
static AudioSpec spec;
static atomic_int audio_on;

static void tr(const char *f, ...)
{
    va_list a;
    if (!trace) return;
    va_start(a, f); vfprintf(stderr, f, a); va_end(a);
}

static int quitting(void) { return atomic_load(&S->quit); }

/* RetroArch gone or asking to leave: DraStic gets time to save, never forever. */
static void *watchdog(void *u)
{
    (void)u;
    while (!quitting() && getppid() == parent) usleep(100000);
    atomic_store(&S->quit, 1);
    sleep(4);
    _exit(0);
}

__attribute__((constructor)) static void start(void)
{
    const char *fd = getenv("EE_DRASTIC_FD"), *pp = getenv("EE_DRASTIC_PPID");
    pthread_t t;
    if (!fd || !pp) { fputs("this libSDL2 only works from drastic_libretro.so\n", stderr); _exit(1); }
    S = mmap(NULL, sizeof *S, PROT_READ | PROT_WRITE, MAP_SHARED, atoi(fd), 0);
    if (S == MAP_FAILED) { perror("shared memory"); _exit(1); }
    trace = getenv("EE_SDL_TRACE") != NULL;
    parent = atoi(pp);
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (pthread_create(&t, NULL, watchdog, NULL)) _exit(1);
    atomic_store(&S->attached, 1);
}

/* ---- video ---- */

API int SDL_Init(uint32_t f) { tr("Init %x\n", f); return 0; }
API const char *SDL_GetError(void) { return ""; }
API int SDL_SetHint(const char *n, const char *v) { tr("Hint %s=%s\n", n, v); return 1; }
API int SDL_GetCurrentDisplayMode(int i, DisplayMode *m)
{
    (void)i;
    *m = (DisplayMode){ FMT_RGB565, DISPLAY_W, DISPLAY_H, 60, NULL };
    return 0;
}
API void *SDL_CreateWindow(const char *t, int x, int y, int w, int h, uint32_t f)
{
    tr("Window %s %d,%d %dx%d %x\n", t, x, y, w, h, f);
    win_w = w; win_h = h;
    return &win_w;
}
API void SDL_SetWindowSize(void *w, int x, int y) { (void)w; tr("WindowSize %dx%d\n", x, y); win_w = x; win_h = y; }
API int SDL_SetWindowFullscreen(void *w, uint32_t f) { (void)w; tr("Fullscreen %x\n", f); return 0; }
API void *SDL_CreateRenderer(void *w, int i, uint32_t f) { (void)w; tr("Renderer %d %x\n", i, f); return &log_w; }
API int SDL_RenderSetLogicalSize(void *r, int w, int h) { (void)r; tr("Logical %dx%d\n", w, h); log_w = w; log_h = h; return 0; }
API void SDL_RenderGetLogicalSize(void *r, int *w, int *h) { (void)r; if (w) *w = log_w; if (h) *h = log_h; }
API int SDL_SetRenderDrawBlendMode(void *r, int m) { (void)r; (void)m; return 0; }
API int SDL_SetRenderDrawColor(void *r, uint8_t R, uint8_t G, uint8_t B, uint8_t A)
{
    (void)r; (void)A;
    draw_color = (R >> 3) << 11 | (G >> 2) << 5 | B >> 3;
    return 0;
}
API void *SDL_CreateTexture(void *r, uint32_t fmt, int access, int w, int h)
{
    Texture *t = calloc(1, sizeof *t);
    (void)r;
    if (!t) return NULL;
    t->fmt = fmt; t->w = w; t->h = h; t->bpp = fmt & 0xff;
    t->px = calloc(h, w * t->bpp);
    tr("Texture %p fmt %x access %d %dx%d\n", (void *)t, fmt, access, w, h);
    if (!t->px) { free(t); return NULL; }
    return t;
}
API void SDL_DestroyTexture(Texture *t) { tr("DestroyTexture %p\n", (void *)t); if (t) { free(t->px); free(t); } }
API int SDL_SetTextureBlendMode(Texture *t, int m) { tr("Blend %p %d\n", (void *)t, m); t->blend = m; return 0; }
API int SDL_LockTexture(Texture *t, const Rect *r, void **px, int *pitch)
{
    *pitch = t->w * t->bpp;
    *px = t->px + (r ? r->y * *pitch + r->x * t->bpp : 0);
    if (trace > 0 && atomic_load(&S->presents) % 300 < 2) tr("Lock %p\n", (void *)t);
    return 0;
}
API void SDL_UnlockTexture(Texture *t) { (void)t; }
API int SDL_UpdateTexture(Texture *t, const Rect *r, const void *px, int pitch)
{
    Rect all = { 0, 0, t->w, t->h };
    if (!r) r = &all;
    if (trace && atomic_load(&S->presents) % 300 < 2) tr("Update %p %d,%d %dx%d pitch %d\n", (void *)t, r->x, r->y, r->w, r->h, pitch);
    for (int y = 0; y < r->h; y++)
        memcpy(t->px + ((r->y + y) * t->w + r->x) * t->bpp, (const uint8_t *)px + y * pitch, r->w * t->bpp);
    return 0;
}

/* 32-bit screens: DraStic's own 16-bit mode loses a bit of red */
#define TO565(p) (((p) >> 8 & 0xf800) | ((p) >> 5 & 0x7e0) | ((p) >> 3 & 0x1f))
static void copy_row(uint16_t *restrict o, const uint32_t *restrict in, int n)
{
    for (int x = 0; x < n; x++) o[x] = TO565(in[x]);
}

static void out_size(int *w, int *h)
{
    *w = log_w ? log_w : win_w; *h = log_h ? log_h : win_h;
    if (*w > FB_MAX_W) *w = FB_MAX_W;
    if (*h > FB_MAX_H) *h = FB_MAX_H;
}
API int SDL_RenderClear(void *r)
{
    int w, h;
    (void)r;
    out_size(&w, &h);
    for (int i = 0; i < w * h; i++) S->fb[back][i] = draw_color;
    return 0;
}
API int SDL_RenderCopy(void *r, Texture *t, const Rect *s, const Rect *d)
{
    int W, H;
    (void)r;
    out_size(&W, &H);
    Rect sa = { 0, 0, t->w, t->h }, da = { 0, 0, W, H };
    if (!s) s = &sa;
    if (!d) d = &da;
    if (trace && atomic_load(&S->presents) % 300 < 2)
        tr("Copy %p %d,%d %dx%d -> %d,%d %dx%d blend %d\n", (void *)t, s->x, s->y, s->w, s->h, d->x, d->y, d->w, d->h, t->blend);
    if (d->w <= 0 || d->h <= 0) return 0;
    for (int y = d->y < 0 ? -d->y : 0; y < d->h && d->y + y < H; y++) {
        uint16_t *o = S->fb[back] + (d->y + y) * W;
        const uint8_t *in = t->px + (s->y + y * s->h / d->h) * t->w * t->bpp;
        if (!t->blend && s->w == d->w && d->x >= 0 && d->x + d->w <= W) {   /* the game screens and the menu */
            if (t->bpp == 2) memcpy(o + d->x, in + s->x * 2, d->w * 2);
            else copy_row(o + d->x, (const uint32_t *)in + s->x, d->w);
            continue;
        }
        for (int x = d->x < 0 ? -d->x : 0; x < d->w && d->x + x < W; x++) {
            int sx = s->x + x * s->w / d->w;
            if (t->bpp == 2) o[d->x + x] = ((const uint16_t *)in)[sx];
            else {
                uint32_t p = ((const uint32_t *)in)[sx];
                if (!t->blend || p >> 31) o[d->x + x] = TO565(p);
            }
        }
    }
    return 0;
}
API void SDL_RenderPresent(void *r)
{
    int w, h;
    (void)r;
    out_size(&w, &h);
    S->w[back] = w; S->h[back] = h;
    back = atomic_exchange(&S->mid, back | FB_NEW) & 3;
    if (atomic_fetch_add(&S->presents, 1) == 600 && !trace) {   /* it prints a line per frame forever */
        int null = open("/dev/null", O_WRONLY);
        dup2(null, 1);
        dup2(null, 2);
        close(null);
    }
    /* RetroArch paused or in its menu: hold the game too */
    while (!quitting() && now_ms() - atomic_load(&S->last_run) > 250) usleep(4000);
}

/* ---- time ---- */

API uint32_t SDL_GetTicks(void) { return now_ms(); }
API void SDL_Delay(uint32_t ms) { usleep(ms * 1000); }
API void *SDL_memset(void *d, int c, size_t n) { return memset(d, c, n); }

/* ---- sound ---- */

static void *audio(void *u)
{
    int16_t *buf = malloc(spec.size);
    (void)u;
    if (!buf) return NULL;
    for (;;) {
        unsigned head = atomic_load(&S->head);
        if (quitting()) {   /* nobody listens, but DraStic waits for room in its buffer */
            spec.cb(spec.user, (uint8_t *)buf, spec.size);
            usleep(2000);
            continue;
        }
        if (!atomic_load(&audio_on) || head - atomic_load(&S->tail) > 1024) { usleep(2000); continue; }
        memset(buf, 0, spec.size);
        spec.cb(spec.user, (uint8_t *)buf, spec.size);
        for (unsigned i = 0; i < spec.samples; i++)
            for (int c = 0; c < 2; c++)
                S->ring[(head + i) % RING][c] = buf[spec.channels == 2 ? i * 2 + c : i];
        atomic_store(&S->head, head + spec.samples);
    }
}
API int SDL_OpenAudio(AudioSpec *want, AudioSpec *got)
{
    pthread_t t;
    tr("Audio %d Hz fmt %x ch %d samples %d\n", want->freq, want->format, want->channels, want->samples);
    if (want->format != 0x8010 || want->samples > RING / 2) return -1;
    want->size = want->samples * want->channels * 2;
    spec = *want;
    if (got) *got = spec;
    atomic_store(&S->rate, spec.freq);
    if (pthread_create(&t, NULL, audio, NULL)) return -1;
    return 0;
}
API void SDL_PauseAudio(int p) { tr("PauseAudio %d\n", p); atomic_store(&audio_on, !p); }

/* ---- pad ---- */

API int SDL_NumJoysticks(void) { return 1; }
API void *SDL_JoystickOpen(int i) { (void)i; return &dummy; }
API const char *SDL_JoystickName(void *j) { (void)j; return "RetroPad"; }
API int SDL_JoystickEventState(int s) { (void)s; return 1; }
/* Quit is ignored inside DraStic's menu, so alternate it with B, which leaves the menu. */
static unsigned quit_buttons(void)
{
    static const unsigned step[4] = { 1u << BTN_QUIT, 0, 1u << 0, 0 };
    return step[now_ms() / 40 % 4];
}
API int SDL_PollEvent(Event *e)
{
    static unsigned sent;
    static int sent_axis[2];
    unsigned now = quitting() ? quit_buttons() : atomic_load(&S->buttons), diff = now ^ sent;
    if (!e) return diff != 0;
    memset(e, 0, sizeof *e);
    if (diff) {
        int n = __builtin_ctz(diff), down = now >> n & 1;
        sent ^= 1u << n;
        e->button.type = down ? 0x603 : 0x604;
        e->button.button = n;
        e->button.state = down;
        tr("Button %d %d\n", n, down);
        return 1;
    }
    for (int a = 0; a < 2; a++) {
        int v = atomic_load(&S->axis[a]);
        if (v == sent_axis[a]) continue;
        sent_axis[a] = v;
        e->axis.type = 0x600;
        e->axis.axis = a;
        e->axis.value = v;
        return 1;
    }
    return 0;
}
API int SDL_GetModState(void) { return 0; }
API const char *SDL_GetKeyName(int k) { (void)k; return ""; }
API int SDL_CaptureMouse(int e) { (void)e; return 0; }

API int SDL_NumHaptics(void) { return 0; }
API void *SDL_HapticOpen(int i) { (void)i; return NULL; }
API void *SDL_HapticOpenFromJoystick(void *j) { (void)j; return NULL; }
API int SDL_HapticRumbleSupported(void *h) { (void)h; return 0; }
API int SDL_HapticRumbleInit(void *h) { (void)h; return -1; }
API int SDL_HapticRumblePlay(void *h, float s, uint32_t l) { (void)h; (void)s; (void)l; return -1; }
API int SDL_HapticRumbleStop(void *h) { (void)h; return -1; }
