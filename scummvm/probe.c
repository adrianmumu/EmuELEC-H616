/* SPDX-License-Identifier: GPL-2.0-or-later
 * Runs a libretro core without a screen and checks that the game draws.
 * probe CORE CONTENT SYSTEM_DIR SAVE_DIR SECONDS [PICTURE.bmp] */
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#define dlopen(f, m) ((void *)LoadLibraryExA(f, 0, LOAD_WITH_ALTERED_SEARCH_PATH))
#define dlsym(h, s) ((void *)GetProcAddress((HMODULE)(h), s))
#define dlerror() "LoadLibrary"
#define nap() Sleep(15)
#else
#include <dlfcn.h>
#include <unistd.h>
#define nap() usleep(16000)
#endif

struct game { const char *path; const void *data; size_t size; const char *meta; };
struct var { const char *key, *value; };
static const char *sysdir, *savedir;
static int fmt, width, height, drawn, held;
static uint8_t *frame;

static void logcb(int level, const char *f, ...) {
	va_list a;
	va_start(a, f);
	if (level) vprintf(f, a);
	va_end(a);
}

/* the two options that matter here, with EmuELEC's values */
static bool option(struct var *o) {
	o->value = !strcmp(o->key, "scummvm_video_hw_acceleration") ? "disabled" : !strcmp(o->key, "scummvm_mapper_x") ? "RETROK_ESCAPE" : NULL;
	return o->value != NULL;
}

static bool env(unsigned cmd, void *d) {
	switch (cmd & 0xffff) {
	case 9: *(const char **)d = sysdir; return true;
	case 31: *(const char **)d = savedir; return true;
	case 10: fmt = *(int *)d; return true;
	case 27: *(void (**)(int, const char *, ...))d = logcb; return true;
	case 47: *(int *)d = 3; return true; /* video and audio on, as RetroArch answers */
	case 15:((struct var *)d)->value = NULL; return false;
	}
	return false;
}

static void video(const void *p, unsigned w, unsigned h, size_t pitch) {
	if (!p) return;
	frame = realloc(frame, w * h * 3);
	for (unsigned y = 0; y < h; y++)
		for (unsigned x = 0; x < w; x++) {
			uint8_t *o = frame + (y * w + x) * 3;
			const uint8_t *q = (const uint8_t *)p + y * pitch;
			if (fmt == 1) memcpy(o, q + x * 4, 3);
			else {
				unsigned c = ((const uint16_t *)q)[x];
				o[0] = (c & 31) << 3; o[1] = (c >> 5 & 63) << 2; o[2] = c >> 11 << 3;
			}
		}
	width = w; height = h; drawn++;
}
static void sample(int16_t l, int16_t r) { (void)l; (void)r; }
static size_t batch(const int16_t *d, size_t n) { (void)d; return n; }
static void poll(void) {}
/* every 4 seconds hold X, mapped to Escape, to get past the intros */
static int16_t input(unsigned p, unsigned dev, unsigned i, unsigned id) { (void)i; return !p && dev == 1 && id == 9 && held; }

static int colors(void) {
	static uint8_t seen[4096];
	int n = 0;
	memset(seen, 0, sizeof seen);
	for (int i = 0; i < width * height; i++) {
		unsigned c = frame[i * 3] >> 4 | frame[i * 3 + 1] >> 4 << 4 | frame[i * 3 + 2] >> 4 << 8;
		n += !seen[c];
		seen[c] = 1;
	}
	return n;
}

static void picture(const char *f) {
	int row = (width * 3 + 3) & ~3, size = row * height;
	uint8_t h[54] = {'B', 'M'}, pad[4] = {0};
	*(uint32_t *)(h + 2) = 54 + size; h[10] = 54; h[14] = 40;
	*(int32_t *)(h + 18) = width; *(int32_t *)(h + 22) = -height; h[26] = 1; h[28] = 24;
	FILE *o = fopen(f, "wb");
	fwrite(h, 54, 1, o);
	for (int y = 0; y < height; y++) { fwrite(frame + y * width * 3, width * 3, 1, o); fwrite(pad, row - width * 3, 1, o); }
	fclose(o);
}

#define S(n) void *n = dlsym(so, "retro_" #n)
int main(int n, char **v) {
	if (n < 6) return 2;
	setvbuf(stdout, NULL, _IONBF, 0);
	void *so = dlopen(v[1], RTLD_NOW);
	if (!so) { puts(dlerror()); return 2; }
	sysdir = v[3]; savedir = v[4];
	S(set_environment); S(set_video_refresh); S(set_audio_sample); S(set_audio_sample_batch);
	S(set_input_poll); S(set_input_state); S(init); S(load_game); S(run);
	((void (*)(void *))set_environment)(env);
	((void (*)(void *))set_video_refresh)(video);
	((void (*)(void *))set_audio_sample)(sample);
	((void (*)(void *))set_audio_sample_batch)(batch);
	((void (*)(void *))set_input_poll)(poll);
	((void (*)(void *))set_input_state)(input);
	((void (*)(void))init)();
	struct game g = {v[2], NULL, 0, NULL};
	if (!((bool (*)(struct game *))load_game)(&g)) { puts("RESULT not loaded"); return 1; }
	int best = 0;
	for (int i = 0; i < atoi(v[5]) * 60; i++) {
		held = i % 240 > 230;
		((void (*)(void))run)();
		if (frame && i % 30 == 29) {
			int c = colors();
			if (c >= best) { best = c; if (n > 6) picture(v[6]); }
		}
		nap();
	}
	printf("RESULT %dx%d frames %d colors %d\n", width, height, drawn, best);
	fflush(stdout);
	_Exit(best < 12);
}