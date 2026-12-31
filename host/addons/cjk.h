/*
 * Chinese, Japanese and Korean glyphs for the addons' text (cjk.cpp).
 */
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Whether c is a character the CJK fonts stand in for. */
int xi_cjk_char(uint32_t c);
/*
 * The i-th CJK font, best first for the player's language. The data stays for
 * good. index is the font's place in a .ttc file. Returns 0 past the last.
 */
int xi_cjk_font(int i, const uint8_t **data, int *index);

/*
 * Whether stb_truetype can read the font and it has the character
 * (gdifont_ffi.c). em_factor is its ascent to descent, over its em.
 */
int xi_font_has(const uint8_t *data, int index, uint32_t c, float *em_factor);
/* The font with this PostScript name in a .ttc file, or -1 (gdifont_ffi.c). */
int xi_font_face(const uint8_t *data, const char *name);

#ifdef __cplusplus
}

struct ImFontAtlas;

/* Gives every font in the atlas the CJK glyphs it lacks. */
void xi_cjk_attach(ImFontAtlas *atlas);
#endif
