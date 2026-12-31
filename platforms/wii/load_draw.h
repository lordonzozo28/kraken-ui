/*
 * The loading screen's picture, drawn by the CPU straight into a framebuffer
 * the TV shows: GX is not up for most of the start. No libogc calls, so
 * tests/wii/wii_load_test.c draws it on a PC. load_screen.c has the rest.
 */
#pragma once

#include <stdint.h>

#include "launcher/launcher_font.h"

struct XiLoadView {
	char step[64]; /* what it does now */
	char detail[64]; /* a part of that, in small print; may be empty */
	char why[320]; /* it cannot start: the reason, else empty */
	int at, of; /* the steps done, of how many */
	uint32_t beat; /* the moving mark's place, 0 to 3 */
};

struct XiLoadArt {
	struct XiLFont font;
	uint8_t *cover; /* the font's atlas, a byte a texel, 0 to 255 */
};

/* What xi_load_paint draws. */
enum {
	XI_LOAD_ALL,
	/* the rest is there: the panel, the mark or the small print alone */
	XI_LOAD_PANEL,
	XI_LOAD_MARK,
	XI_LOAD_DETAIL,
};

/*
 * The font's bytes into a, whose atlas is at cover (atlas_w * atlas_h bytes,
 * XI_LOAD_COVER at most). Returns 0 when they are not a font.
 */
#define XI_LOAD_COVER (256u * 128u)
int xi_load_art(struct XiLoadArt *a, uint8_t *cover, const uint8_t *bin,
		uint32_t n);
/* Into fb, w x h pixels of YUYV words, w at most 720. */
void xi_load_paint(const struct XiLoadArt *a, const struct XiLoadView *v,
		   uint32_t *fb, int w, int h, int what);
/*
 * Where line at of s starts and how many characters it has, broken at spaces
 * to fit width. Returns 0 past the last.
 */
int xi_load_line(const struct XiLoadArt *a, const char *s, int width, int at,
		 const char **start);
/*
 * The host's line on why it stopped, in the player's words, into out. Returns
 * 0 for a line that gives no reason.
 */
int xi_load_reason(const char *line, char *out, uint32_t n);
