/*
 * New art for the game's own interface. The game draws every window from a
 * few small sheets, tinted a quad at a time. A skin gives the renderer a
 * larger drawing of a sheet, and may change each quad drawn with it. The
 * game's layout, text and input stay as they are.
 *
 * One skin at a time. Turning its mod off brings the game's art back.
 */
#ifndef XI_SVC_SKIN_H
#define XI_SVC_SKIN_H

#include <stdint.h>

#include "../../runtime/portable/winapi/d3d8.h"

#ifdef __cplusplus
extern "C" {
#endif

/* s must stay valid while it is set. 0, or -1 if another skin is set. */
int skin_set(const struct d3d8_skin *s);
/* Asks for every sheet again, after a setting changed how they are drawn. */
void skin_refresh(void);
/*
 * An SVG 64 units wide and high, drawn at size x size as R, G, B, A bytes
 * with straight alpha. The caller frees it. NULL on failure.
 */
uint8_t *skin_svg(const char *svg, int size);

/*
 * A font from assets/fonts by file name, loaded once and kept. Its number,
 * or -1 if it cannot be read.
 */
int skin_font(const char *file);
/* The height of a capital, for an em of 1. */
float skin_font_cap(int font);
struct skin_glyph {
	uint8_t *cover; /* w x h, 0 to 255. The caller frees it. NULL: blank */
	int w, h;
	int left, top; /* from the pen on the baseline, in pixels, y down */
	float advance;
};
/*
 * A character at em pixels, shift (0 to 1) of a pixel to the right. 0 if the
 * font lacks it.
 */
int skin_glyph(int font, float em, int ch, float shift, struct skin_glyph *g);
/* Where the fonts are. host64 sets it before the mods start. */
void skin_fonts_dir(const char *dir);

#ifdef __cplusplus
}
#endif

#endif
