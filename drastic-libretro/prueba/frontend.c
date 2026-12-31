/* SPDX-License-Identifier: MIT
 * Minimal frontend for the tests: frontend core rom frames prefix [frame:id:length | frame:p]...
 * id 0-15 RetroPad button, 16/17 right stick right/down, 18/19 left/up; `p` saves a picture,
 * `s` sleeps 2 s like RetroArch's menu. */
#include <dlfcn.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../libretro.h"

static unsigned frame, width, height, fresh, changed, lit;
static uint16_t shot[1024 * 768];
static uint64_t last_hash;
static double energy;
static unsigned long samples;
static int argc_, down, late;
static char **argv_;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

static bool env(unsigned cmd, void *data)
{
    switch (cmd) {
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: return *(enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_RGB565;
    case RETRO_ENVIRONMENT_SET_MESSAGE: printf("message: %s\n", ((struct retro_message *)data)->msg); return true;
    case RETRO_ENVIRONMENT_SHUTDOWN: printf("SHUTDOWN at frame %u\n", frame); down = 1; return true;
    case RETRO_ENVIRONMENT_SET_GEOMETRY: {
        struct retro_game_geometry *g = data;
        printf("frame %u: geometry %ux%u\n", frame, g->base_width, g->base_height);
        return true; }
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        struct retro_variable *v = data;
        v->value = getenv("LAYOUT");
        return v->value != NULL; }
    case RETRO_ENVIRONMENT_SET_VARIABLES: return true;
    }
    return false;
}
static void video(const void *d, unsigned w, unsigned h, size_t pitch)
{
    uint64_t hash = 1469598103934665603ull;
    unsigned on = 0;
    if (!d) return;
    fresh++; width = w; height = h;
    for (unsigned y = 0; y < h; y++) memcpy(shot + y * w, (const char *)d + y * pitch, w * 2);
    for (unsigned i = 0; i < w * h; i++) { hash = (hash ^ shot[i]) * 1099511628211ull; on += shot[i] != 0; }
    changed += hash != last_hash; last_hash = hash; lit += on > w * h / 100;
}
static size_t audio(const int16_t *d, size_t n)
{
    for (size_t i = 0; i < n * 2; i++) energy += (double)d[i] * d[i];
    samples += n;
    return n;
}
static void sample(int16_t l, int16_t r) { (void)l; (void)r; }
static void poll(void) {}
static int held(int id)
{
    for (int i = 5; i < argc_; i++) {
        unsigned at, len; int k;
        if (sscanf(argv_[i], "%u:%d:%u", &at, &k, &len) == 3 && k == id && frame >= at && frame < at + len) return 1;
    }
    return 0;
}
static int16_t state(unsigned port, unsigned dev, unsigned idx, unsigned id)
{
    if (port) return 0;
    if (dev == RETRO_DEVICE_JOYPAD) return held(id);
    if (dev == RETRO_DEVICE_ANALOG && idx == RETRO_DEVICE_INDEX_ANALOG_RIGHT) return held(16 + id) * 32767 - held(18 + id) * 32767;
    return 0;
}
static void save(const char *prefix)
{
    char name[512];
    FILE *f;
    snprintf(name, sizeof name, "%s-%05u.ppm", prefix, frame);
    if (!(f = fopen(name, "wb"))) return;
    fprintf(f, "P6 %u %u 255\n", width, height);
    for (unsigned i = 0; i < width * height; i++) {
        fputc((shot[i] >> 11) * 255 / 31, f); fputc((shot[i] >> 5 & 63) * 255 / 63, f); fputc((shot[i] & 31) * 255 / 31, f);
    }
    fclose(f);
}
int main(int argc, char **argv)
{
    struct retro_game_info game = { 0 };
    struct retro_system_av_info av;
    void *so = dlopen(argv[1], RTLD_NOW);
    unsigned total = atoi(argv[3]);
    double t0, t, worst;
    int times = getenv("TIMES") ? atoi(getenv("TIMES")) : 1;

    setvbuf(stdout, NULL, _IOLBF, 0);
    argc_ = argc; argv_ = argv;
    if (!so) { puts(dlerror()); return 1; }
#define SYM(r, n, a) r (*n) a = (r (*) a)dlsym(so, "retro_" #n)
    SYM(void, set_environment, (retro_environment_t)); SYM(void, set_video_refresh, (retro_video_refresh_t));
    SYM(void, set_audio_sample, (retro_audio_sample_t)); SYM(void, set_audio_sample_batch, (retro_audio_sample_batch_t));
    SYM(void, set_input_poll, (retro_input_poll_t)); SYM(void, set_input_state, (retro_input_state_t));
    SYM(void, init, (void)); SYM(void, deinit, (void)); SYM(void, run, (void)); SYM(void, unload_game, (void));
    SYM(bool, load_game, (const struct retro_game_info *)); SYM(void, get_system_av_info, (struct retro_system_av_info *));

    set_environment(env); set_video_refresh(video); set_audio_sample(sample); set_audio_sample_batch(audio);
    set_input_poll(poll); set_input_state(state);
    init();
    game.path = argv[2];
again:
    worst = 0; fresh = changed = lit = late = 0; samples = 0; energy = 0;
    t = now();
    if (!load_game(&game)) { printf("load_game: false after %.2f s\n", now() - t); deinit(); return 3; }
    printf("load_game: true after %.2f s\n", now() - t);
    get_system_av_info(&av);
    printf("av: %ux%u %.3f fps %.0f Hz\n", av.geometry.base_width, av.geometry.base_height, av.timing.fps, av.timing.sample_rate);
    t0 = now();
    for (frame = 0; frame < total && !down; frame++) {
        double a = now(), wait;
        run();
        a = now() - a;
        if (a > worst) worst = a;
        for (int i = 5; i < argc; i++) {
            unsigned at; char c;
            if (sscanf(argv[i], "%u:%c", &at, &c) != 2 || at != frame) continue;
            if (c == 'p') save(argv[4]);
            if (c == 's') { struct timespec s = { 2, 0 }; printf("frame %u: pause, fresh %u\n", frame, fresh); nanosleep(&s, NULL); t0 += 2; }
        }
        if (frame % 300 == 299) printf("frame %u: fresh %u changed %u lit %u rms %.0f\n", frame, fresh, changed, lit, samples ? sqrt(energy / samples / 2) : 0);
        wait = t0 + (frame + 1) / av.timing.fps - now();
        if (wait > 0) { struct timespec s = { 0, wait * 1e9 }; nanosleep(&s, NULL); } else late++;
    }
    t = now() - t0;
    printf("RESULT frames %u in %.2f s, fresh %u (%.1f fps), changed %u, lit %u, audio %lu rms %.0f, worst retro_run %.1f ms, late %d\n",
           frame, t, fresh, fresh / t, changed, lit, samples, samples ? sqrt(energy / samples / 2) : 0, worst * 1e3, late);
    t = now();
    unload_game();
    printf("unload: %.2f s\n", now() - t);
    if (--times > 0) goto again;
    deinit();
    return down ? 4 : 0;
}
