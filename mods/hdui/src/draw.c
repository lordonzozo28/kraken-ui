/* The atlas the mod's own glyphs and shapes are kept in, and its queue. */
#include "draw.h"

#include <string.h>

enum { SLOTS = 8192, MAX_HELD = 4096, GAP = 1 };

static struct {
	uint64_t key[SLOTS];
	struct sprite s[SLOTS];
	int n, x, y, row;
	int ready;
} g_atlas;

static struct d3d8_skin_quad g_held[MAX_HELD];
static unsigned int g_nheld;

static unsigned int slot(uint64_t key)
{
	unsigned int i = (unsigned int)((key * 0x9e3779b97f4a7c15ull) >> 51);

	while (g_atlas.key[i % SLOTS] && g_atlas.key[i % SLOTS] != key)
		++i;
	return i % SLOTS;
}

const struct sprite *sprite_find(uint64_t key)
{
	unsigned int i = slot(key);

	return g_atlas.key[i] ? &g_atlas.s[i] : NULL;
}

/* A new empty atlas. What is held points into the old one, so it goes first. */
static int restart(void)
{
	hold_send();
	memset(&g_atlas, 0, sizeof(g_atlas));
	g_atlas.ready = d3d8_skin_atlas(0, 0, 0, 0, NULL);
	return g_atlas.ready;
}

const struct sprite *sprite_add(uint64_t key, const struct sprite *s,
				uint8_t *bgra)
{
	const int size = D3D8_SKIN_ATLAS;
	unsigned int i;

	if (s->w + GAP > size || s->h + GAP > size)
		return NULL;
	if (!g_atlas.ready && !restart())
		return NULL;
	if (g_atlas.x + s->w + GAP > size) {
		g_atlas.x = 0;
		g_atlas.y += g_atlas.row;
		g_atlas.row = 0;
	}
	if ((g_atlas.y + s->h + GAP > size || g_atlas.n > SLOTS / 2) &&
	    !restart())
		return NULL;
	i = slot(key);
	g_atlas.key[i] = key;
	g_atlas.s[i] = *s;
	g_atlas.s[i].x = g_atlas.x;
	g_atlas.s[i].y = g_atlas.y;
	++g_atlas.n;
	if (s->w && s->h) {
		for (int k = 0; k < s->w * s->h * 4; ++k)
			if ((k & 3) != 3)
				bgra[k] =
					(uint8_t)(bgra[k] * bgra[k | 3] / 255);
		d3d8_skin_atlas((uint32_t)g_atlas.x, (uint32_t)g_atlas.y,
				(uint32_t)s->w, (uint32_t)s->h, bgra);
		g_atlas.x += s->w + GAP;
		if (s->h + GAP > g_atlas.row)
			g_atlas.row = s->h + GAP;
	}
	return &g_atlas.s[i];
}

/* argb with its colour multiplied by its alpha. */
static uint32_t ready(uint32_t argb, enum d3d8_skin_blend blend)
{
	const uint32_t a = argb >> 24;
	uint32_t out = blend == D3D8_SKIN_OVER ? a << 24 : 0;

	for (int i = 0; i < 24; i += 8)
		out |= (argb >> i & 0xff) * a / 255 << i;
	return out;
}

void hold_box(const struct sprite *s, const struct place *at,
	      const struct box *b, const uint32_t argb[4],
	      enum d3d8_skin_blend blend)
{
	static const uint64_t WHITE = 1ull << 61;
	struct d3d8_skin_quad *q;
	float du, dv;

	if (g_nheld == MAX_HELD)
		hold_send();
	if (!s)
		s = sprite_find(WHITE);
	if (!s) {
		uint8_t px[4] = { 255, 255, 255, 255 };
		struct sprite one = { .w = 1, .h = 1 };

		s = sprite_add(WHITE, &one, px);
	}
	if (!s || !s->w || !s->h || b->x1 <= b->x0 || b->y1 <= b->y0)
		return;
	du = s->w == 1 ? 0.5f : 0;
	dv = s->h == 1 ? 0.5f : 0;
	q = &g_held[g_nheld++];
	for (int i = 0; i < 4; ++i) {
		int r = i & 1, d = i >> 1;

		/* Whole numbers are the middles of units, not their edges. */
		q->x[i] = (r ? b->x1 : b->x0) / at->sx - 0.5f;
		q->y[i] = (d ? b->y1 : b->y0) / at->sy - 0.5f;
		q->u[i] = (float)(s->x + r * s->w) + (r ? -du : du);
		q->v[i] = (float)(s->y + d * s->h) + (d ? -dv : dv);
		q->argb[i] = i && argb[i] == argb[i - 1] ?
				     q->argb[i - 1] :
				     ready(argb[i], blend);
	}
	q->blend = blend;
	q->z = at->z;
	q->rhw = at->rhw;
}

void hold_plain(const struct sprite *s, const struct place *at,
		const struct box *b, uint32_t argb, enum d3d8_skin_blend blend)
{
	const uint32_t c[4] = { argb, argb, argb, argb };

	hold_box(s, at, b, c, blend);
}

void hold(const struct sprite *s, const struct place *at, float x, float y,
	  uint32_t argb, enum d3d8_skin_blend blend)
{
	struct box b = { x + (float)s->left, y + (float)s->top, 0, 0 };

	b.x1 = b.x0 + (float)s->w;
	b.y1 = b.y0 + (float)s->h;
	hold_plain(s, at, &b, argb, blend);
}

struct box quad_box(const struct d3d8_skin_quad *q)
{
	struct box b = { (q->x[0] + 0.5f) * q->sx, (q->y[0] + 0.5f) * q->sy,
			 (q->x[3] + 0.5f) * q->sx, (q->y[3] + 0.5f) * q->sy };

	return b;
}

struct place quad_place(const struct d3d8_skin_quad *q)
{
	struct place at = { q->sx, q->sy, q->z, q->rhw };

	return at;
}

uint32_t quad_shown(uint32_t argb)
{
	uint32_t out = 0;

	/* The interface draws everything at twice its colour. */
	for (int i = 0; i < 32; i += 8) {
		uint32_t v = (argb >> i & 0xff) * 2;

		out |= (v > 255 ? 255 : v) << i;
	}
	return out;
}

unsigned int held(void)
{
	return g_nheld;
}

void hold_cut(unsigned int from, unsigned int to)
{
	if (from >= to || to > g_nheld)
		return;
	memmove(g_held + from, g_held + to, (g_nheld - to) * sizeof(g_held[0]));
	g_nheld -= to - from;
}

void hold_send(void)
{
	d3d8_skin_emit(g_held, g_nheld);
	g_nheld = 0;
}
