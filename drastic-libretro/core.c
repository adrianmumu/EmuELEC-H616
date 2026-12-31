/* SPDX-License-Identifier: MIT
 * libretro core that runs the DraStic program as a child process and exchanges
 * pictures, sound and pad with it through shared memory (see sdl.c). */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>
#include "comun.h"
#include "libretro.h"

#define API __attribute__((visibility("default")))
#define HOME_DIR "/storage/.config/emulationstation/scripts/drastic"
#define FPS (33513982.0 / 560190.0)
#define DEFAULT_RATE 44100
#define NOTHING 65535

extern char **environ;

static retro_environment_t env_cb;
static retro_video_refresh_t video_cb;
static retro_audio_sample_batch_t audio_cb;
static retro_input_poll_t poll_cb;
static retro_input_state_t state_cb;

static struct shared *S;
static pid_t child;
static unsigned front, out_w, out_h, rate;
static double audio_due;

static void message(const char *text)
{
    struct retro_message m = { text, 300 };
    fprintf(stderr, "[drastic] %s\n", text);
    env_cb(RETRO_ENVIRONMENT_SET_MESSAGE, &m);
}

/* ---- config/drastic.cfg ---- */

struct line { const char *key; int value; };
#define B(k, v) { "controls_b[CONTROL_INDEX_" k "]", v }
#define BTN(n) (1024 + RETRO_DEVICE_ID_JOYPAD_##n)
static const struct line pad[] = {
    B("UP", BTN(UP)), B("DOWN", BTN(DOWN)), B("LEFT", BTN(LEFT)), B("RIGHT", BTN(RIGHT)),
    B("A", BTN(A)), B("B", BTN(B)), B("X", BTN(X)), B("Y", BTN(Y)), B("L", BTN(L)), B("R", BTN(R)),
    B("START", BTN(START)), B("SELECT", BTN(SELECT)), B("HINGE", NOTHING),
    B("TOUCH_CURSOR_UP", 1217), B("TOUCH_CURSOR_DOWN", 1153),
    B("TOUCH_CURSOR_LEFT", 1216), B("TOUCH_CURSOR_RIGHT", 1152), B("TOUCH_CURSOR_PRESS", BTN(R2)),
    B("MENU", BTN(L3)), B("SAVE_STATE", NOTHING), B("LOAD_STATE", NOTHING), B("FAST_FORWARD", NOTHING),
    B("SWAP_SCREENS", BTN(L2)), B("SWAP_ORIENTATION_A", NOTHING), B("SWAP_ORIENTATION_B", NOTHING),
    B("LOAD_GAME", NOTHING), B("QUIT", 1024 + BTN_QUIT), B("FAKE_MICROPHONE", BTN(R3)),
    B("UI_UP", BTN(UP)), B("UI_DOWN", BTN(DOWN)), B("UI_LEFT", BTN(LEFT)), B("UI_RIGHT", BTN(RIGHT)),
    B("UI_SELECT", BTN(A)), B("UI_BACK", BTN(X)), B("UI_EXIT", BTN(B)),
    B("UI_PAGE_UP", BTN(L)), B("UI_PAGE_DOWN", BTN(R)), B("UI_SWITCH", BTN(SELECT)),
};
static const struct line defaults[] = {
    { "screen_orientation", 1 }, { "frameskip_type", 2 }, { "frameskip_value", 3 },
    { "enable_sound", 1 }, { "show_frame_counter", 0 }, { "threaded_3d", 1 }, { "hires_3d", 0 },
};
#define COUNT(a) (sizeof(a) / sizeof *(a))

/* Rewrites only the controls_b lines, and the orientation if the core option
 * sets one (not -1). With add, also appends the defaults that are missing.
 * Written aside and renamed so a power cut cannot truncate it. */
static void write_config(const char *path, int add, int orientation)
{
    char tmp[PATH_MAX + 8], text[512], key[128];
    char seen[COUNT(defaults)] = { 0 };
    FILE *in = fopen(path, "r"), *out;
    int ok;

    if (!in && (!add || errno != ENOENT)) return;
    snprintf(tmp, sizeof tmp, "%s.tmp", path);
    if (!(out = fopen(tmp, "w"))) { if (in) fclose(in); return; }
    while (in && fgets(text, sizeof text, in)) {
        if (sscanf(text, " %127[^ =]", key) == 1) {
            if (!strncmp(key, "controls_b[", 11)) {
                size_t i = 0;
                while (i < COUNT(pad) && strcmp(key, pad[i].key)) i++;
                if (i < COUNT(pad)) {
                    if (!add) fprintf(out, "%s = %d\n", key, pad[i].value);
                    continue;
                }
            }
            if (orientation >= 0 && !strcmp(key, "screen_orientation")) {
                fprintf(out, "%s = %d\n", key, orientation);
                seen[0] = 1;
                continue;
            }
            for (size_t i = 0; i < COUNT(defaults); i++)
                if (!strcmp(key, defaults[i].key)) seen[i] = 1;
        }
        fputs(text, out);
        if (!strchr(text, '\n')) fputc('\n', out);
    }
    if (add) {
        for (size_t i = 0; i < COUNT(defaults); i++)
            if (!seen[i]) fprintf(out, "%s = %d\n", defaults[i].key, !i && orientation >= 0 ? orientation : defaults[i].value);
        for (size_t i = 0; i < COUNT(pad); i++) fprintf(out, "%s = %d\n", pad[i].key, pad[i].value);
    }
    ok = !ferror(out) && (!in || !ferror(in));
    if (in) fclose(in);
    if (fclose(out) || !ok || rename(tmp, path)) fprintf(stderr, "[drastic] cannot write %s\n", path);
}

static const char *const layouts[] = { "una encima de otra", "una al lado de otra", "una sola" };

static int option_orientation(void)
{
    struct retro_variable v = { "drastic_pantallas", NULL };
    if (env_cb(RETRO_ENVIRONMENT_GET_VARIABLE, &v) && v.value)
        for (size_t i = 0; i < COUNT(layouts); i++) if (!strcmp(v.value, layouts[i])) return i;
    return -1;
}

/* ---- the DraStic process ---- */

static int child_alive(void)
{
    if (child > 0) {
        pid_t r = waitpid(child, NULL, WNOHANG);
        if (r == child || (r < 0 && errno == ECHILD)) child = 0;
    }
    return child > 0;
}

static void stop_child(void)
{
    if (child > 0) {
        atomic_store(&S->quit, 1);
        for (int i = 0; i < 300 && child_alive(); i++) usleep(10000);
        if (child_alive()) {
            fprintf(stderr, "[drastic] did not exit, killing it\n");
            kill(child, SIGKILL);
            for (int i = 0; i < 100 && child_alive(); i++) usleep(10000);
        }
    }
    if (S) munmap(S, sizeof *S);
    S = NULL;
}

static int start_child(const char *dir, const char *rom)
{
    char exe[PATH_MAX], lib[PATH_MAX], logf[PATH_MAX], fdv[32], ppv[32], *ld;
    const char *old = getenv("LD_LIBRARY_PATH");
    char **envp;
    int n = 0, k = 0, fd, logfd;
    char *argv[] = { exe, "--color-depth=16", (char *)rom, NULL };
    sigset_t none;
    pid_t parent = getpid();

    snprintf(exe, sizeof exe, "%s/drastic", dir);
    snprintf(lib, sizeof lib, "%s/ee-lib/libSDL2-2.0.so.0", dir);
    snprintf(logf, sizeof logf, "%s/ee-lib/drastic.log", dir);
    if (access(exe, R_OK) || access(lib, R_OK)) return 0;
    if (access(exe, X_OK)) chmod(exe, 0755);

    if ((fd = syscall(SYS_memfd_create, "drastic", 0)) < 0) return 0;
    if (ftruncate(fd, sizeof *S)) { close(fd); return 0; }
    S = mmap(NULL, sizeof *S, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (S == MAP_FAILED) { S = NULL; close(fd); return 0; }
    atomic_store(&S->mid, 2);
    atomic_store(&S->last_run, now_ms() + 10000);   /* let it load before the first retro_run */

    while (environ[n]) n++;
    envp = malloc((n + 4) * sizeof *envp);
    if (!envp || asprintf(&ld, "LD_LIBRARY_PATH=%s/ee-lib%s%s", dir, old ? ":" : "", old ? old : "") < 0) {
        free(envp); close(fd); return 0;
    }
    for (int i = 0; i < n; i++)
        if (strncmp(environ[i], "LD_LIBRARY_PATH=", 16) && strncmp(environ[i], "LD_PRELOAD=", 11)) envp[k++] = environ[i];
    snprintf(fdv, sizeof fdv, "EE_DRASTIC_FD=%d", fd);
    snprintf(ppv, sizeof ppv, "EE_DRASTIC_PPID=%d", (int)parent);
    envp[k++] = ld; envp[k++] = fdv; envp[k++] = ppv; envp[k] = NULL;
    logfd = open(logf, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    sigemptyset(&none);

    child = fork();
    if (!child) {   /* only async-signal-safe calls: RetroArch has threads */
        if (logfd >= 0) { dup2(logfd, 1); dup2(logfd, 2); }
        for (int i = 3; i < 1024; i++) if (i != fd) close(i);   /* not RetroArch's screen or sound */
        sigprocmask(SIG_SETMASK, &none, NULL);
        if (chdir(dir)) _exit(127);
        execve(exe, argv, envp);
        _exit(127);
    }
    if (logfd >= 0) close(logfd);
    close(fd);
    free(ld);
    free(envp);
    if (child < 0) child = 0;
    return child > 0;
}

/* ---- libretro ---- */

API void retro_set_environment(retro_environment_t cb)
{
    static const struct retro_variable options[] = {
        { "drastic_pantallas", "Pantallas (al volver a abrir el juego); "
          "como en el menu de DraStic|una al lado de otra|una encima de otra|una sola" },
        { NULL, NULL } };
    bool no = false;
    env_cb = cb;
    cb(RETRO_ENVIRONMENT_SET_VARIABLES, (void *)options);
    cb(RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME, &no);
}
API void retro_set_video_refresh(retro_video_refresh_t cb) { video_cb = cb; }
API void retro_set_audio_sample(retro_audio_sample_t cb) { (void)cb; }
API void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { audio_cb = cb; }
API void retro_set_input_poll(retro_input_poll_t cb) { poll_cb = cb; }
API void retro_set_input_state(retro_input_state_t cb) { state_cb = cb; }
API void retro_set_controller_port_device(unsigned p, unsigned d) { (void)p; (void)d; }
API void retro_init(void) {}
API void retro_deinit(void) { stop_child(); }
API unsigned retro_api_version(void) { return RETRO_API_VERSION; }
API unsigned retro_get_region(void) { return RETRO_REGION_NTSC; }
API void retro_reset(void) {}
API size_t retro_serialize_size(void) { return 0; }
API bool retro_serialize(void *d, size_t n) { (void)d; (void)n; return false; }
API bool retro_unserialize(const void *d, size_t n) { (void)d; (void)n; return false; }
API void retro_cheat_reset(void) {}
API void retro_cheat_set(unsigned i, bool e, const char *c) { (void)i; (void)e; (void)c; }
API bool retro_load_game_special(unsigned t, const struct retro_game_info *g, size_t n) { (void)t; (void)g; (void)n; return false; }
API void *retro_get_memory_data(unsigned id) { (void)id; return NULL; }
API size_t retro_get_memory_size(unsigned id) { (void)id; return 0; }

API void retro_get_system_info(struct retro_system_info *i)
{
    memset(i, 0, sizeof *i);
    i->library_name = "DraStic";
    i->library_version = "r2.5";
    i->valid_extensions = "nds|zip|7z";
    i->need_fullpath = true;
    i->block_extract = true;
}
API void retro_get_system_av_info(struct retro_system_av_info *i)
{
    memset(i, 0, sizeof *i);
    i->geometry.base_width = out_w;
    i->geometry.base_height = out_h;
    i->geometry.max_width = FB_MAX_W;
    i->geometry.max_height = FB_MAX_H;
    i->geometry.aspect_ratio = (float)out_w / out_h;
    i->timing.fps = FPS;
    i->timing.sample_rate = rate;
}

API bool retro_load_game(const struct retro_game_info *g)
{
    enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_RGB565;
    const char *dir = getenv("EE_DRASTIC_DIR");
    char rom[PATH_MAX], cfg[PATH_MAX], *dot;
    const char *name;
    int orientation;

    if (!g || !g->path || !realpath(g->path, rom)) return false;
    if (!env_cb(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt)) return false;
    if (!dir || !*dir) dir = HOME_DIR;
    stop_child();

    snprintf(cfg, sizeof cfg, "%s/config", dir);
    mkdir(cfg, 0755);
    snprintf(cfg, sizeof cfg, "%s/config/drastic.cfg", dir);
    orientation = option_orientation();
    write_config(cfg, 1, orientation);
    name = strrchr(rom, '/') + 1;   /* "save for this game" keeps its own copy of the pad */
    dot = strrchr(name, '.');
    snprintf(cfg, sizeof cfg, "%s/config/%.*s.cfg", dir, dot ? (int)(dot - name) : (int)strlen(name), name);
    write_config(cfg, 0, orientation);

    front = 0; audio_due = 0;
    out_w = 512; out_h = 192; rate = DEFAULT_RATE;
    if (!start_child(dir, rom)) {
        message("Falta DraStic: vuelve a instalarlo");
        stop_child();
        return false;
    }
    /* a missing library or a bad game shows up here instead of as a black screen */
    for (int i = 0; i < 500 && child_alive() && !atomic_load(&S->presents); i++) usleep(10000);
    if (!child_alive()) {
        message("DraStic no pudo abrir el juego (ver ee-lib/drastic.log)");
        stop_child();
        return false;
    }
    if (atomic_load(&S->rate)) rate = atomic_load(&S->rate);
    return true;
}
API void retro_unload_game(void) { stop_child(); }

static void run_audio(void)
{
    static const int16_t silence[1024][2];
    unsigned tail = atomic_load(&S->tail), n, have = atomic_load(&S->head) - tail;

    audio_due += rate / FPS;
    n = audio_due;
    audio_due -= n;
    while (n) {
        unsigned c = n < have ? n : have;
        const int16_t *p = S->ring[tail % RING];
        if (!c) { audio_cb(silence[0], n < 1024 ? n : 1024); break; }
        if (c > RING - tail % RING) c = RING - tail % RING;
        audio_cb(p, c);
        tail += c; have -= c; n -= c;
    }
    atomic_store(&S->tail, tail);
}

API void retro_run(void)
{
    unsigned b = 0;

    poll_cb();
    if (!child_alive()) {
        if (S) { stop_child(); env_cb(RETRO_ENVIRONMENT_SHUTDOWN, NULL); }
        video_cb(NULL, out_w, out_h, 0);
        return;
    }
    for (int i = 0; i < 16; i++)
        if (state_cb(0, RETRO_DEVICE_JOYPAD, 0, i)) b |= 1u << i;
    atomic_store(&S->buttons, b);
    for (int a = 0; a < 2; a++)
        atomic_store(&S->axis[a], state_cb(0, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_RIGHT, a));
    atomic_store(&S->last_run, now_ms());
    atomic_fetch_add(&S->runs, 1);

    /* a frame that is about to arrive: wait a little so 59.83 against 60 Hz does not judder */
    for (int i = 0; i < 8 && !(atomic_load(&S->mid) & FB_NEW); i++) usleep(500);
    if (atomic_load(&S->mid) & FB_NEW) {
        front = atomic_exchange(&S->mid, front) & 3;
        if (S->w[front] != out_w || S->h[front] != out_h) {
            struct retro_system_av_info av;
            out_w = S->w[front]; out_h = S->h[front];
            retro_get_system_av_info(&av);
            env_cb(RETRO_ENVIRONMENT_SET_GEOMETRY, &av.geometry);
        }
        video_cb(S->fb[front], out_w, out_h, out_w * 2);
    } else
        video_cb(NULL, out_w, out_h, 0);
    run_audio();
}
