/*
 * Gauges, slots and window lines, in the game's own proportions and colours
 * but drawn at the size they show at.
 */
#include "draw.h"

#include <math.h>
#include <stdlib.h>

#define RGB 0xffffffu
#define OPAQUE 0xff000000u
#define GLASS 0x4e6062u /* what the game adds over a whole gauge */

/* Keys for sprite_find. Glyphs and buttons use the top two bits. */
#define KEY(kind, w, h)                                              \
	(1ull << 60 | (uint64_t)(kind) << 40 | (uint64_t)(w) << 20 | \
	 (uint64_t)(h))

enum kind { CAP_LEFT, CAP_RIGHT, SLOT, MACRO, COIN, LINE_ACROSS, LINE_DOWN };

/* Colours a pixel of a w x h shape at x, y: r, g, b and alpha, 0 to 1. */
typedef void (*paint)(float x, float y, float w, float h, float out[4]);

static float clamp01(float v)
{
	return v < 0 ? 0 : v > 1 ? 1 : v;
}

static void set(float out[4], uint32_t rgb, float a)
{
	for (int i = 0; i < 3; ++i)
		out[i] = (float)(rgb >> (16 - i * 8) & 0xff) / 255;
	out[3] = a;
}

/* From a to b, by t. */
static uint32_t between(uint32_t a, uint32_t b, float t)
{
	uint32_t out = 0;

	for (int i = 0; i < 32; i += 8) {
		float p = (float)(a >> i & 0xff), q = (float)(b >> i & 0xff);

		out |= (uint32_t)(p + (q - p) * t + 0.5f) << i;
	}
	return out;
}

static const struct sprite *painted(enum kind kind, int w, int h, paint fn)
{
	enum { FINE = 4 };
	const uint64_t key = KEY(kind, w, h);
	const struct sprite *old = sprite_find(key);
	struct sprite s = { .w = w, .h = h };
	uint8_t *px, *o;

	if (old || w < 1 || h < 1)
		return old;
	px = o = malloc((size_t)w * (size_t)h * 4);
	if (!px)
		return NULL;
	for (int i = 0; i < w * h; ++i, o += 4) {
		float sum[4] = { 0 };

		for (int k = 0; k < FINE * FINE; ++k) {
			float x = ((float)(k % FINE) + 0.5f) / FINE;
			float y = ((float)(k / FINE) + 0.5f) / FINE;
			float c[4] = { 0 };

			fn((float)(i % w) + x, (float)(i / w) + y, (float)w,
			   (float)h, c);
			for (int n = 0; n < 3; ++n)
				sum[n] += c[n] * c[3];
			sum[3] += c[3];
		}
		for (int n = 0; n < 3; ++n)
			o[2 - n] = (uint8_t)(sum[3] > 0 ?
						     clamp01(sum[n] / sum[3]) *
								     255 +
							     0.5f :
						     0);
		o[3] = (uint8_t)(sum[3] / (FINE * FINE) * 255 + 0.5f);
	}
	old = sprite_add(key, &s, px);
	free(px);
	return old;
}

/* ---- gauges --------------------------------------------------------- */

/* A brass end, green in the light and brown below as the game has it. */
static void cap(float x, float y, float w, float h, float out[4], int right)
{
	const float from = right ? x : w - x;
	const float half = h / 2;
	const float dx = from / w, dy = (y - half) / half;
	const float in = 1 - sqrtf(dx * dx + dy * dy);
	const float edge = in * fminf(w, half);
	uint32_t c =
		between(0xceebad, 0x737f56, clamp01(y / half * 1.2f - 0.3f));

	if (in <= 0)
		return;
	if (y > half)
		c = between(0xb5a26b, 0x4a3a22, clamp01(y / half - 1));
	if (right)
		c = between(c, 0x3c4424, 0.55f);
	if (edge < 1.1f)
		c = 0x181408;
	set(out, c, 1);
}

static void cap_left(float x, float y, float w, float h, float out[4])
{
	cap(x, y, w, h, out, 0);
}

static void cap_right(float x, float y, float w, float h, float out[4])
{
	cap(x, y, w, h, out, 1);
}

/* The full part drawn last. The white over the whole gauge comes after it. */
static struct box g_full;

static struct box whole(struct box b)
{
	b.x0 = roundf(b.x0);
	b.x1 = roundf(b.x1);
	b.y0 = roundf(b.y0);
	b.y1 = roundf(b.y1);
	return b;
}

static void full(const struct place *at, struct box b, uint32_t tint)
{
	const uint32_t shown = quad_shown(tint);
	uint32_t c = OPAQUE;
	struct box half = b;

	/* The tint, with what the game adds over the whole gauge. */
	for (int i = 0; i < 24; i += 8) {
		uint32_t v =
			(shown >> i & 0xff) * 15 / 16 + (GLASS >> i & 0xff);

		c |= (v > 255 ? 255 : v) << i;
	}
	half.y1 = b.y0 + roundf((b.y1 - b.y0) * 0.45f);
	hold_box(NULL, at, &half,
		 (const uint32_t[]){ between(c, ~0u, 0.3f),
				     between(c, ~0u, 0.3f), c, c },
		 D3D8_SKIN_OVER);
	half.y0 = half.y1;
	half.y1 = b.y1;
	hold_box(NULL, at, &half,
		 (const uint32_t[]){ c, c, between(c, OPAQUE, 0.15f),
				     between(c, OPAQUE, 0.15f) },
		 D3D8_SKIN_OVER);
	g_full = b;
}

/* The white over the whole gauge: its empty part, and an edge all along. */
static void glass(const struct place *at, struct box b, float edge)
{
	const uint32_t c = OPAQUE | GLASS;
	struct box part = b;

	part.y1 = b.y0 + edge;
	hold_plain(NULL, at, &part, c, D3D8_SKIN_ADD);
	part.y0 = b.y1 - edge;
	part.y1 = b.y1;
	hold_plain(NULL, at, &part, c, D3D8_SKIN_ADD);
	part.y0 = b.y0 + edge;
	part.y1 = b.y1 - edge;
	if (fabsf(g_full.y0 - part.y0) < 2 &&
	    fabsf(g_full.x0 - b.x0) < 2 * edge && g_full.x1 > b.x0) {
		part.x1 = g_full.x0;
		hold_plain(NULL, at, &part, c, D3D8_SKIN_ADD);
		part.x0 = g_full.x1;
		part.x1 = b.x1;
	}
	hold_plain(NULL, at, &part, c, D3D8_SKIN_ADD);
	g_full = (struct box){ 0 };
}

/* The gil coin. */
static void coin(float x, float y, float w, float h, float out[4])
{
	const float dx = x / w * 2 - 1, dy = y / h * 2 - 1;
	const float r = sqrtf(dx * dx + dy * dy) / 0.94f;
	const float lit = hypotf(dx + 0.3f, dy + 0.35f);
	uint32_t c = lit < 0.6f ? between(0xf0e694, 0xc8b41c, lit / 0.6f) :
				  between(0xc8b41c, 0x8c7000, lit - 0.6f);

	if (r > 1)
		return;
	/* A raised edge, then the dark line round it. */
	if (r > 0.7f && r < 0.78f)
		c = between(c, dx + dy < 0 ? 0x6c5600 : 0xf0e080, 0.45f);
	if (r > 0.88f)
		c = 0x181000;
	set(out, c, 1);
}

static void macro(float x, float y, float w, float h, float out[4])
{
	const float d = -outside(x, y, w, h, w / 16);
	const float t = (x / w + y / h) / 2, rim = w / 32;
	uint32_t c;

	if (d <= 0)
		return;
	if (d < rim)
		c = t < 0.5f ? between(0xffffff, 0xa8aae0, t * 2) :
			       between(0xa8aae0, 0xe6e8ff, t * 2 - 1);
	else
		c = t < 0.5f ? between(0xa9abdc, 0x5f60a0, t * 2) :
			       between(0x5f60a0, 0x46447a, t * 2 - 1);
	set(out, c, 1);
}

/* A corner of the frame round the picked slot, bright at the corner. */
static void picked(const struct d3d8_skin_quad *q)
{
	const struct place at = quad_place(q);
	const struct box b = whole(quad_box(q));
	const float wide = roundf(2 * q->sx), high = roundf(2 * q->sy);
	const uint32_t a = quad_shown(q->argb[0]) & OPAQUE;
	const uint32_t on = a | 0xf0681c, off = a | 0x58280c;
	const int right = q->u[0] > q->u[1], low = q->v[0] > q->v[2];
	struct box arm = b;

	if (low)
		arm.y0 = b.y1 - high;
	else
		arm.y1 = b.y0 + high;
	hold_box(NULL, &at, &arm,
		 right ? (const uint32_t[]){ off, on, off, on } :
			 (const uint32_t[]){ on, off, on, off },
		 q->blend);
	arm = b;
	if (low)
		arm.y1 -= high;
	else
		arm.y0 += high;
	if (right)
		arm.x0 = b.x1 - wide;
	else
		arm.x1 = b.x0 + wide;
	hold_box(NULL, &at, &arm,
		 low ? (const uint32_t[]){ off, off, on, on } :
		       (const uint32_t[]){ on, on, off, off },
		 q->blend);
}

int gauge_quad(const struct d3d8_skin_quad *q)
{
	const struct place at = quad_place(q);
	const struct box b = whole(quad_box(q));
	const int w = (int)(b.x1 - b.x0), h = (int)(b.y1 - b.y0);
	const float u0 = q->u[0], v0 = q->v[0], v1 = q->v[2];
	const float tall = q->y[2] - q->y[0];
	const uint32_t shown = quad_shown(q->argb[0]);
	const struct sprite *s;

	if (fminf(v0, v1) > 31) {
		if (fminf(u0, q->u[1]) < 31) {
			picked(q);
			return D3D8_SKIN_LATER;
		}
		s = painted(MACRO, w, h, macro);
		if (s)
			hold_plain(s, &at, &b, shown, D3D8_SKIN_OVER);
		return D3D8_SKIN_LATER;
	}
	if (v0 > 15 && u0 > 31 && q->u[1] < 49) {
		s = painted(COIN, w, h, coin);
		if (s)
			hold_plain(s, &at, &b, shown | OPAQUE, D3D8_SKIN_OVER);
		return D3D8_SKIN_LATER;
	}
	if (v1 > 16.5f || v1 <= v0)
		return 0;
	if (q->u[1] - u0 < 5 && v0 > 7) {
		int right = u0 > 3 && (u0 < 8 || u0 > 50);

		s = painted(right ? CAP_RIGHT : CAP_LEFT, w, h,
			    right ? cap_right : cap_left);
		if (s)
			hold_plain(s, &at, &b, OPAQUE | RGB, D3D8_SKIN_OVER);
		return D3D8_SKIN_LATER;
	}
	if ((v0 > 0.5f && v1 < 7.5f) || (v0 > 9.5f && v1 < 14.5f)) {
		full(&at, b, q->argb[0] & RGB);
		return D3D8_SKIN_LATER;
	}
	/* The same art, stretched taller, is a list's heading. */
	if (tall > v1 - v0 + 1) {
		uint32_t c[4];

		for (int i = 0; i < 4; ++i)
			c[i] = quad_shown(q->argb[i]) & (OPAQUE | 0xe0fbff);
		hold_box(NULL, &at, &b, c, q->blend);
	} else {
		glass(&at, b, roundf(q->sy));
	}
	return D3D8_SKIN_LATER;
}

/* ---- slots ---------------------------------------------------------- */

/* The game's bevel: an eighth of the side, dark above and left. */
static void bevel(float x, float y, float w, float h, float out[4])
{
	const float l = x / w, t = y / h, r = 1 - l, b = 1 - t;
	const float near = fminf(fminf(l, t), fminf(r, b));
	uint32_t c = between(0x8a8a8a, 0x7e7e7e, t);

	if (near < 0.125f)
		c = near == t ? 0x434343 :
		    near == l ? 0x4a4a4a :
		    near == r ? 0xb6b6b6 :
				0x969696;
	set(out, c, 1);
}

int slot_quad(const struct d3d8_skin_quad *q)
{
	const struct place at = quad_place(q);
	const struct box b = whole(quad_box(q));
	const struct sprite *s =
		painted(SLOT, (int)(b.x1 - b.x0), (int)(b.y1 - b.y0), bevel);

	if (s)
		hold_plain(s, &at, &b, quad_shown(q->argb[0]), q->blend);
	return D3D8_SKIN_LATER;
}

/* ---- window lines --------------------------------------------------- */

/*
 * A line is three units across: bright in the middle one, half as bright on
 * both sides. d is how far from its middle, in units.
 */
static float line_at(float d)
{
	return d < 0.5f ? 0.92f : fmaxf(0.5f - (d - 0.5f) * 0.34f, 0);
}

static void across(float x, float y, float w, float h, float out[4])
{
	(void)x;
	(void)w;
	set(out, RGB, line_at(fabsf(y / h - 0.5f) * 3));
}

static void down(float x, float y, float w, float h, float out[4])
{
	(void)y;
	(void)h;
	set(out, RGB, line_at(fabsf(x / w - 0.5f) * 3));
}

int line_quad(enum sheet s, const struct d3d8_skin_quad *q)
{
	const struct place at = quad_place(q);
	const struct box b = quad_box(q);
	const int wide = (int)roundf(3 * q->sx), high = (int)roundf(3 * q->sy);
	const float ku = (b.x1 - b.x0) / (q->u[1] - q->u[0]);
	const float kv = (b.y1 - b.y0) / (q->v[2] - q->v[0]);
	uint32_t c[4];

	if (b.x1 - b.x0 < 1 || b.y1 - b.y0 < 1)
		return D3D8_SKIN_DROP;
	for (int i = 0; i < 4; ++i)
		c[i] = quad_shown(q->argb[i]);
	/* The art has a line one texel in from each edge it has one on. */
	for (int i = 0; i < 2; ++i) {
		const float from = i ? 28 : 1;
		const struct sprite *p;
		struct box arm = b;
		float t;

		if (s != SHEET_LINE_V && q->v[0] < from + 1 &&
		    q->v[2] > from + 2) {
			p = painted(LINE_ACROSS, 1, high, across);
			t = (from + 1.5f - q->v[0]) / (q->v[2] - q->v[0]);
			arm.y0 = roundf(b.y0 + (from - q->v[0]) * kv);
			arm.y1 = arm.y0 + (float)high;
			hold_box(p, &at, &arm,
				 (const uint32_t[]){ between(c[0], c[2], t),
						     between(c[1], c[3], t),
						     between(c[0], c[2], t),
						     between(c[1], c[3], t) },
				 q->blend);
		}
		if (s != SHEET_LINE_H && q->u[0] < from + 1 &&
		    q->u[1] > from + 2) {
			p = painted(LINE_DOWN, wide, 1, down);
			t = (from + 1.5f - q->u[0]) / (q->u[1] - q->u[0]);
			arm = b;
			arm.x0 = roundf(b.x0 + (from - q->u[0]) * ku);
			arm.x1 = arm.x0 + (float)wide;
			hold_box(p, &at, &arm,
				 (const uint32_t[]){ between(c[0], c[1], t),
						     between(c[0], c[1], t),
						     between(c[2], c[3], t),
						     between(c[2], c[3], t) },
				 q->blend);
		}
	}
	return D3D8_SKIN_LATER;
}
