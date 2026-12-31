/*
 * The loading screen's picture (platforms/wii/load_draw.c), drawn on a PC and
 * saved as PPM files for a look. The font's file is argv[1] and a folder for
 * the pictures argv[2].
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "load_draw.h"

static int g_checks, g_bad;

static void check(int ok, const char *what)
{
	++g_checks;
	if (!ok) {
		++g_bad;
		printf("FAIL %s\n", what);
	}
}

static uint32_t fb[720 / 2 * 576 + 64];

static int clamp(int v)
{
	return v < 0 ? 0 : v > 255 ? 255 : v;
}

static void save(const char *dir, const char *name, int w, int h)
{
	char path[512];

	snprintf(path, sizeof(path), "%s/%s.ppm", dir, name);
	FILE *f = fopen(path, "wb");

	if (!f)
		return;
	fprintf(f, "P6\n%d %d\n255\n", w, h);
	for (int i = 0; i < w * h; ++i) {
		const uint32_t p = fb[i / 2];
		const int y = (int)((i & 1) ? p >> 8 & 255u : p >> 24) - 16,
			  u = (int)(p >> 16 & 255u) - 128,
			  v = (int)(p & 255u) - 128;

		fputc(clamp((298 * y + 409 * v + 128) >> 8), f);
		fputc(clamp((298 * y - 100 * u - 208 * v + 128) >> 8), f);
		fputc(clamp((298 * y + 516 * u + 128) >> 8), f);
	}
	fclose(f);
}

int main(int argc, char **argv)
{
	static uint8_t bin[16384], cover[XI_LOAD_COVER];
	static uint32_t was[sizeof(fb) / 4];
	struct XiLoadArt art;
	struct XiLoadView v = { .step = "Signing in to play.horizonxi.com",
				.at = 4,
				.of = 9 };
	const char *dir = argc > 2 ? argv[2] : ".", *s;
	FILE *f = argc > 1 ? fopen(argv[1], "rb") : NULL;
	const size_t n = f ? fread(bin, 1, sizeof(bin), f) : 0;

	if (f)
		fclose(f);
	check(xi_load_art(&art, cover, bin, (uint32_t)n), "the font is read");
	check(!xi_load_art(&art, cover, bin, 100), "a cut font is refused");
	if (!xi_load_art(&art, cover, bin, (uint32_t)n))
		return 1;

	/* nothing past the picture, at each height the Wii has */
	for (int h = 448; h <= 576; h += 32) {
		memset(fb, 0xAB, sizeof(fb));
		xi_load_paint(&art, &v, fb, 640, h, XI_LOAD_ALL);
		check(fb[320 * h] == 0xABABABABu, "it stays in the picture");
		check(fb[320 * h - 1] != 0xABABABABu, "it fills the picture");
	}
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	save(dir, "load-step", 640, 480);

	/* the mark alone gives the same picture as all of it */
	v.beat = 2;
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_MARK);
	memcpy(was, fb, sizeof(fb));
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	check(!memcmp(was, fb, 640 * 480 * 2), "the mark is drawn on its own");

	/* the panel over another step's */
	v.at = 5;
	snprintf(v.step, sizeof(v.step), "Preparing memory");
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_PANEL);
	memcpy(was, fb, sizeof(fb));
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	check(!memcmp(was, fb, 640 * 480 * 2), "and so does the panel");

	v.at = 8;
	snprintf(v.step, sizeof(v.step), "Loading game files");
	snprintf(v.detail, sizeof(v.detail), "ROM/0/114.DAT");
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	save(dir, "load-files", 640, 480);

	/* and so does the small print, over a longer one */
	snprintf(v.detail, sizeof(v.detail), "sound/win/music/data/x.bgw");
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	snprintf(v.detail, sizeof(v.detail), "ROM/1/5.DAT");
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_DETAIL);
	memcpy(was, fb, sizeof(fb));
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	check(!memcmp(was, fb, 640 * 480 * 2), "the small print is too");

	xi_load_reason("--server: cannot resolve play.horizonxi.com", v.why,
		       sizeof(v.why));
	xi_load_paint(&art, &v, fb, 640, 480, XI_LOAD_ALL);
	save(dir, "load-why", 640, 480);

	/* lines: whole words, all of the text, none too wide */
	char back[400] = "";
	int k, i;

	for (i = 0; (k = xi_load_line(&art, v.why, 300, i, &s)); ++i) {
		strncat(back, s, (size_t)k);
		strcat(back, " ");
	}
	back[strlen(back) - 1] = 0;
	check(i > 1 && !strcmp(back, v.why), "the lines hold all the words");
	check(!xi_load_line(&art, "   ", 300, 0, &s), "spaces are no line");
	check(xi_load_line(&art, "WWWWWWWWWWWWWWWWWWWWWWWWWW", 60, 0, &s) > 0,
	      "a long word is cut, not lost");
	check(xi_load_line(&art, "WW", 1, 0, &s) == 1, "a letter at least");
	char out[200];

	check(!xi_load_reason("[lsb] signed in", out, sizeof(out)) &&
		      !xi_load_reason("  [--pass p]", out, sizeof(out)) &&
		      !xi_load_reason("", out, sizeof(out)),
	      "the log's chatter is no reason");
	static const char *const said[][2] = {
		{ "--server: cannot resolve a.example",
		  "Couldn't find the server \"a.example\". Check your Wii's internet connection and try again." },
		{ "sign-in failed: cannot reach 10.0.0.1:54231",
		  "Couldn't connect to the server. Check your Wii's internet connection and try again." },
		{ "sign-in failed: the server says: Wrong password.",
		  "Couldn't sign in. The server said: Wrong password." },
		{ "sign-in failed: this account is already signed in",
		  "Couldn't sign in: this account is already signed in" },
		{ "out of memory", "Out of memory" },
	};
	for (i = 0; i < 5; ++i)
		check(xi_load_reason(said[i][0], out, sizeof(out)) &&
			      !strcmp(out, said[i][1]),
		      said[i][0]);
	printf("load: %d checks, %d failed\n", g_checks, g_bad);
	return g_bad != 0;
}
