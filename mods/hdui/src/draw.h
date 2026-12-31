/* What the mod draws itself, at the size of the screen's own pixels. */
#ifndef HDUI_DRAW_H
#define HDUI_DRAW_H

#include "hdui.h"
#include "xi_mod.h"

/* A picture in the atlas, with where it goes from its origin. */
struct sprite {
	int x, y, w, h;
	int left, top;
	float advance;
};

/* The sprite of this key, or NULL if it is not in the atlas yet. */
const struct sprite *sprite_find(uint64_t key);
/*
 * Adds one from B, G, R, A bytes, which it multiplies by their alpha. NULL if
 * it cannot.
 */
const struct sprite *sprite_add(uint64_t key, const struct sprite *s,
				uint8_t *bgra);

/* Where held drawing goes: pixels of the target to a unit, and the depth. */
struct place {
	float sx, sy, z, rhw;
};

/*
 * Holds a sprite, its origin at x, y in pixels, until the game draws
 * something else.
 */
void hold(const struct sprite *s, const struct place *at, float x, float y,
	  uint32_t argb, enum d3d8_skin_blend blend);
/* A box in pixels. */
struct box {
	float x0, y0, x1, y1;
};

/*
 * Holds a sprite stretched over a box, with a colour for each corner: top
 * left, top right, bottom left, bottom right. A sprite one pixel wide or high
 * stays even along that side. s NULL is plain white.
 */
void hold_box(const struct sprite *s, const struct place *at,
	      const struct box *b, const uint32_t argb[4],
	      enum d3d8_skin_blend blend);
/* The same in one colour. */
void hold_plain(const struct sprite *s, const struct place *at,
		const struct box *b, uint32_t argb, enum d3d8_skin_blend blend);
/* Where a quad of the game's goes, and a colour of it as the game shows it. */
struct box quad_box(const struct d3d8_skin_quad *q);
struct place quad_place(const struct d3d8_skin_quad *q);
uint32_t quad_shown(uint32_t argb);
/* How far x, y is outside a w x h box with corners of r. */
float outside(float x, float y, float w, float h, float r);

/* How much is held, and dropping what was held after a point. */
unsigned int held(void);
void hold_cut(unsigned int from, unsigned int to);
void hold_send(void);

/* The game's text. Each returns D3D8_SKIN_* flags. */
int text_quad(enum sheet s, const struct d3d8_skin_quad *q);
/* Lays out the line being read. */
void text_end(void);
/* Called once what is held has been sent. */
void text_forget(void);

int button_quad(const struct d3d8_skin_quad *q, int square);
void button_end(void);
/* The game's gauges, slots and window lines. As text_quad. */
int gauge_quad(const struct d3d8_skin_quad *q);
int slot_quad(const struct d3d8_skin_quad *q);
int line_quad(enum sheet s, const struct d3d8_skin_quad *q);

/*
 * Whether a place in pixels is on the button drawn last, and that button's
 * middle row.
 */
int on_button(float x, float y, float *middle);

#endif
