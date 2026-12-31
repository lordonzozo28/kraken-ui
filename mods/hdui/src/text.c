/*
 * The game's text. It draws a line one character at a time, each a cell of a
 * font sheet. The characters are read back from the cells, and the line is
 * set again in our own fonts, in the same place, colour and height.
 */
#include "draw.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

struct cell {
	int ch;
	float x0, x1;
};

struct row {
	enum sheet sheet;
	float base, cap;
	const struct cell *cells;
	int n;
};

#include "cells.inc"

/* The picked button's words, and the design's colour for them. */
#define GAME_GOLD 0xffa040u
#define GOLD 0xffc262u

enum { MAX_LINE = 256 };

/* A character as the game placed it, in pixels: its ink and its cell. */
struct ink {
	int ch;
	float x0, x1;
	float left, right;
};

/* The line being read. The game may draw its characters in any order. */
static struct line {
	int n;
	struct ink ink[MAX_LINE];
	float base, cap;
	enum sheet sheet;
	uint32_t color;
	struct place at;
	enum d3d8_skin_blend blend;
	unsigned int from; /* what of it is held, once set */
	unsigned int to;
} g_line, g_prev;

/* A piece of the line with no wide gap in it. */
struct run {
	int n;
	int ch[2 * MAX_LINE];
	float x0, x1; /* the ink's ends */
};

/* The game sheet a row is on. Names and labels share one. */
static enum sheet font_of(enum sheet s)
{
	return s == SHEET_NAME ? SHEET_LABEL : s;
}

static const struct cell *
find_cell(enum sheet s, const struct d3d8_skin_quad *q, const struct row **row)
{
	float mid = (q->u[0] + q->u[1]) / 2, best = 1e9f;
	const struct cell *found = NULL;

	for (size_t i = 0; i < ARRAY_SIZE(ROWS); ++i) {
		const struct row *r = &ROWS[i];
		float up = r->base - (q->v[0] + q->v[2]) / 2;

		if (font_of(r->sheet) != s || up > r->cap * 1.1f ||
		    up < r->cap * -0.3f)
			continue;
		for (int k = 0; k < r->n; ++k) {
			const struct cell *c = &r->cells[k];
			float d = fabsf((c->x0 + c->x1) / 2 - mid);

			/* Most of its ink must be in the piece. */
			if (d < best && c->x0 > q->u[0] - 2.5f &&
			    c->x1 < q->u[1] + 2.5f) {
				best = d;
				found = c;
				*row = r;
			}
		}
	}
	return found;
}

/* find_cell, remembering its answers: a sheet has few pieces, drawn often. */
static const struct cell *
read_cell(enum sheet s, const struct d3d8_skin_quad *q, const struct row **row)
{
	static struct known {
		float at[4];
		enum sheet sheet;
		const struct cell *cell;
		const struct row *row;
	} seen[1024];
	const float at[4] = { q->u[0], q->u[1], q->v[0], q->v[2] };
	uint32_t bits[4], key = (uint32_t)s;
	struct known *k;

	memcpy(bits, at, sizeof(bits));
	for (int i = 0; i < 4; ++i)
		key = (key ^ bits[i]) * 0x9e3779b1u;
	k = &seen[key >> 22];
	if (k->sheet != s || memcmp(k->at, at, sizeof(at)) != 0) {
		k->row = NULL;
		k->cell = find_cell(s, q, &k->row);
		k->sheet = s;
		memcpy(k->at, at, sizeof(at));
	}
	*row = k->row;
	return k->cell;
}

/* The dark rim, and a soft shadow below, for a glyph with pad around it. */
static uint8_t rim_at(const struct skin_glyph *g, int x, int y, float r)
{
	const int n = (int)ceilf(r);
	float best = 0;

	for (int j = -n; j <= n + 2; ++j)
		for (int i = -n; i <= n + 1; ++i) {
			int px = x - i, py = y - j;
			float c, d, w;

			if (px < 0 || py < 0 || px >= g->w || py >= g->h)
				continue;
			c = (float)g->cover[py * g->w + px];
			if (c <= best)
				continue;
			d = hypotf((float)i, (float)j);
			w = fminf(fmaxf(r + 0.5f - d, 0), 1);
			d = hypotf((float)i - 0.6f, (float)j - 1.4f);
			w = fmaxf(w, 0.55f * fminf(fmaxf(r + 0.5f - d, 0), 1));
			best = fmaxf(best, c * w);
		}
	return (uint8_t)(best + 0.5f);
}

/* A character's fill, or its rim when r is not 0. Both are kept. */
static const struct sprite *glyph(int font, float em, int ch, int quarter,
				  float r)
{
	const uint64_t key = 1ull << 62 | (uint64_t)font << 48 |
			     (uint64_t)(em * 4 + 0.5f) << 36 |
			     (uint64_t)(r * 4 + 0.5f) << 28 |
			     (uint64_t)quarter << 24 | (uint64_t)ch;
	const struct sprite *old = sprite_find(key);
	const int pad = r > 0 ? (int)ceilf(r) + 2 : 1;
	struct sprite s = { 0 };
	struct skin_glyph g;
	uint8_t *px = NULL;

	if (old)
		return old;
	if (!skin_glyph(font, em, ch, (float)quarter / 4, &g))
		return NULL;
	s.advance = g.advance;
	if (g.cover) {
		s.w = g.w + 2 * pad;
		s.h = g.h + 2 * pad;
		s.left = g.left - pad;
		s.top = g.top - pad;
		px = malloc((size_t)s.w * (size_t)s.h * 4);
	}
	for (int y = 0; px && y < s.h; ++y)
		for (int x = 0; x < s.w; ++x) {
			uint8_t *o = px + (y * s.w + x) * 4;
			int gx = x - pad, gy = y - pad;

			memset(o, r > 0 ? 0 : 255, 3);
			if (r > 0)
				o[3] = rim_at(&g, gx, gy, r);
			else
				o[3] = gx < 0 || gy < 0 || gx >= g.w ||
						       gy >= g.h ?
					       0 :
					       g.cover[gy * g.w + gx];
		}
	free(g.cover);
	if (s.w && !px)
		return NULL;
	old = sprite_add(key, &s, px);
	free(px);
	return old;
}

static int is_number(const struct run *l)
{
	for (int i = 0; i < l->n; ++i)
		if (!strchr("0123456789%/.,:+- ", l->ch[i]))
			return 0;
	return 1;
}

/* How a kind of text is set. */
struct face {
	const char *file;
	float size; /* against the game's */
	float rim; /* for a capital of 1 */
	float spread; /* the most room between letters, for an em of 1 */
};

/*
 * The game centres a line, or puts an icon beside a name, by the width of its
 * own letters. Those are wider than ours, so chat text and names over
 * heads are spread out to fill the same width.
 */
static const struct face CHAT = { "Inter-Bold.ttf", 1, 0.12f, 0.12f };
static const struct face TITLE = { "Arvo-BoldItalic.ttf", 0.82f, 0.12f, 0.03f };
static const struct face LABEL = { "XIOALabel-BoldItalic.ttf", 0.86f, 0.12f,
				   0.03f };
static const struct face NAME = { "XIOALabel-BoldItalic.ttf", 1, 0.12f, 0.03f };
static const struct face PLATE = { "XIOAButton-SemiBoldItalic.ttf", 1.15f,
				   0.12f, 0.12f };
static const struct face KEY = { "XIOALabel-BoldItalic.ttf", 0.68f, 0.12f,
				 0.03f };
static const struct face BUTTON = { "XIOAButton-SemiBoldItalic.ttf", 0.8f, 0,
				    0.03f };

static const struct face *face(const struct line *l, const struct run *u,
			       float *middle)
{
	float x = (u->x0 + u->x1) / 2, y = l->base - l->cap / 2;

	switch (l->sheet) {
	case SHEET_CHAT:
		return &CHAT;
	case SHEET_TITLE:
		return &TITLE;
	case SHEET_NAME:
		/* Windows are drawn at depth 0, names over heads are not. */
		return l->at.z > 0 ? &PLATE : &NAME;
	case SHEET_KEY:
		return &KEY;
	default:
		return on_button(x, y, middle) ? &BUTTON : &LABEL;
	}
}

/* Whether p is the same words just below l: the game's own drop shadow. */
static int is_shadow(const struct line *p, const struct line *l)
{
	const float far = l->cap * 0.45f, dy = p->base - l->base;
	float dx;

	if (p->n != l->n || p->sheet != l->sheet || p->to <= p->from ||
	    (p->color >> 24) >= (l->color >> 24) || dy <= 0 || dy > far)
		return 0;
	for (int i = 0; i < l->n; ++i) {
		dx = p->ink[i].x0 - l->ink[i].x0;
		if (p->ink[i].ch != l->ink[i].ch || dx <= 0 || dx > far)
			return 0;
	}
	return 1;
}

/* The run set last: where the game ended it, and where it ends here. */
static struct last {
	float x1, end, y, base, cap;
} g_last, g_before; /* and the one from before the last line */

/* Whether u is a number right after the last run, such as the 1 of Ring 1. */
static int follows(const struct line *l, const struct run *u)
{
	const float gap = u->x0 - g_last.x1, cap = g_last.cap;

	return cap > 0 && u->ch[0] >= '0' && u->ch[0] <= '9' && is_number(u) &&
	       fabsf(l->base - g_last.base) < cap * 0.5f && gap > cap * -0.3f &&
	       gap < cap * 1.2f;
}

static void set_run(const struct line *l, const struct run *u)
{
	/* Faint text the game adds as light. A rim would only darken it. */
	const int light = l->blend == D3D8_SKIN_ADD && l->color >> 24 < 0xc0;
	float adv[2 * MAX_LINE], wide = 0, track = 0, middle = 0;
	const struct face *f = face(l, u, &middle);
	const int font = skin_font(f->file);
	const float cap = l->cap * f->size;
	float rim = f->rim * cap, em, x, y;
	uint32_t color = l->color;
	const int still = l->sheet != SHEET_NAME;
	int gaps = u->n - 1;

	if (font < 0)
		return;
	em = roundf(cap / skin_font_cap(font) * 2) / 2;
	for (int i = 0; i < u->n; ++i) {
		const struct sprite *s = glyph(font, em, u->ch[i], 0, 0);

		adv[i] = s ? s->advance : 0;
		wide += adv[i];
	}
	if (gaps > 0) {
		track = (u->x1 - u->x0 - wide) / (float)gaps;
		track = fminf(fmaxf(track, -0.06f * em), f->spread * em);
		wide += track * (float)gaps;
	}
	x = u->x0;
	if (l->sheet == SHEET_TITLE || l->sheet == SHEET_NAME)
		x = (u->x0 + u->x1 - wide) / 2;
	else if (is_number(u))
		x = u->x1 - wide;
	y = l->base;
	if (f == &BUTTON)
		y = middle + cap / 2;
	else if (f == &TITLE) /* centred on the window's line */
		y -= (l->cap - cap) / 2;
	y = still ? roundf(y) : y;
	if ((f == &BUTTON || f == &KEY) && (color & 0xffffffu) == GAME_GOLD)
		color = (color & 0xff000000u) | GOLD;
	if (light) /* the letters of the game's own art are a dim grey */
		color = (color >> 24) * 5 / 8 << 24 | (color & 0xffffffu);
	if (follows(l, u)) {
		x = g_last.end +
		    fminf(fmaxf(u->x0 - g_last.x1, 0.3f * cap), 0.6f * cap);
		y = g_last.y;
	}
	g_last.x1 = u->x1;
	g_last.end = x + wide;
	g_last.y = y;
	g_last.base = l->base;
	g_last.cap = l->cap;
	if (rim > 0 && rim < 1.25f)
		rim = 1.25f;
	for (int pass = rim > 0 && !light ? 0 : 1; pass < 2; ++pass) {
		uint32_t c = pass ? color : color & 0xff000000u;
		float at = x;

		for (int i = 0; i < u->n; ++i) {
			float left = floorf(at * 4 + 0.5f) / 4;
			int q = (int)((left - floorf(left)) * 4);
			const struct sprite *s = glyph(font, em, u->ch[i],
						       still ? q : 0,
						       pass ? 0 : rim);

			if (s)
				hold(s, &l->at, still ? floorf(left) : at, y, c,
				     light ? D3D8_SKIN_ADD : D3D8_SKIN_OVER);
			at += adv[i] + track;
		}
	}
}

static int by_place(const void *a, const void *b)
{
	const struct ink *p = a, *q = b;

	return (p->x0 > q->x0) - (p->x0 < q->x0);
}

static int by_size(const void *a, const void *b)
{
	const float *p = a, *q = b;

	return (*p > *q) - (*p < *q);
}

/* The usual gap between cells. Words set wide have one all through. */
static float usual_gap(const struct line *l)
{
	float gap[MAX_LINE];
	int n = 0;

	for (int i = 1; i < l->n; ++i)
		gap[n++] = l->ink[i].left - l->ink[i - 1].right;
	if (!n)
		return 0;
	qsort(gap, (size_t)n, sizeof(gap[0]), by_size);
	return fmaxf(gap[(n - 1) / 2], 0);
}

/* Marks the game takes from its small font, among digits of the large. */
static int is_mark(int ch)
{
	return ch == ',' || ch == '/' || ch == ':' || ch == '%';
}

static int in_number(int ch)
{
	return (ch >= '0' && ch <= '9') || is_mark(ch);
}

static void set_line(const struct line *l)
{
	/* Names on macro buttons sit close to each other. */
	const float far = l->sheet == SHEET_KEY ? 0.9f : 2.2f;
	const float usual = usual_gap(l);
	struct run u = { 0 };
	int blank = 0;

	for (int i = 0; i < l->n; ++i) {
		const struct ink *k = &l->ink[i];
		float gap = i ? k->left - l->ink[i - 1].right - usual : 0;

		if (k->ch == ' ') {
			blank = 1;
			continue;
		}
		if (u.n && k->x0 - u.x1 > l->cap * far) {
			set_run(l, &u);
			u.n = 0;
		}
		if (!u.n)
			u.x0 = k->x0;
		else if (blank ||
			 (l->sheet != SHEET_CHAT && gap > l->cap * 0.15f &&
			  (gap > l->cap * 0.6f || !in_number(k->ch) ||
			   !in_number(u.ch[u.n - 1]))))
			u.ch[u.n++] = ' ';
		blank = 0;
		u.ch[u.n++] = k->ch;
		u.x1 = k->x1;
	}
	if (u.n)
		set_run(l, &u);
}

void text_forget(void)
{
	g_prev.n = 0;
	g_last.cap = g_before.cap = 0;
	g_prev.from = g_prev.to = 0;
}

void text_end(void)
{
	struct line *l = &g_line;

	if (!l->n)
		return;
	qsort(l->ink, (size_t)l->n, sizeof(l->ink[0]), by_place);
	if (is_shadow(&g_prev, l) && g_prev.to <= held()) {
		hold_cut(g_prev.from, g_prev.to);
		g_last = g_before;
	}
	g_before = g_last;
	l->from = held();
	set_line(l);
	l->to = held();
	g_prev = *l;
	l->n = 0;
}

static int only_marks(const struct line *l)
{
	for (int i = 0; i < l->n; ++i)
		if (!is_mark(l->ink[i].ch))
			return 0;
	return l->n > 0;
}

/* Whether a character with this ink belongs to the line being read. */
static int same_line(const struct line *l, const struct row *r,
		     const struct d3d8_skin_quad *q, const struct ink *k,
		     float base)
{
	const float far = l->cap * 9;
	/* The game hangs commas low, and the odd letter a little. */
	const float low = l->cap * (k->ch == ',' ? 0.6f : 0.3f);
	int near = 0;

	if (l->n && l->sheet != r->sheet &&
	    (font_of(l->sheet) != font_of(r->sheet) ||
	     (!is_mark(k->ch) && !only_marks(l))))
		return 0;
	if (!l->n || l->n == MAX_LINE || l->color != q->color ||
	    fabsf(l->base - base) > low || l->at.z != q->z)
		return 0;
	for (int i = l->n - 1; i >= 0; --i) {
		const struct ink *o = &l->ink[i];

		/* The same place again is a line drawn over this one. */
		if (o->ch != ' ' && fabsf(k->left - o->left) < l->cap * 0.1f)
			return 0;
		near |= k->x0 < o->x1 + far && k->x1 > o->x0 - far;
	}
	return near;
}

/* Whether every font is there. Without one, the game's own text stays. */
static int fonts_ready(void)
{
	static const struct face *const all[] = { &CHAT,  &TITLE, &LABEL, &NAME,
						  &PLATE, &KEY,	  &BUTTON };
	static int ready = -1;

	if (ready < 0) {
		ready = 1;
		for (size_t i = 0; i < ARRAY_SIZE(all); ++i)
			ready &= skin_font(all[i]->file) >= 0;
	}
	return ready;
}

int text_quad(enum sheet s, const struct d3d8_skin_quad *q)
{
	struct line *l = &g_line;
	const struct row *r = NULL;
	const struct cell *c = read_cell(s, q, &r);
	struct ink k = { ' ' };
	float kx, ky, base;

	if (!fonts_ready())
		return 0;
	k.left = k.x0 = k.x1 = (q->x[0] + 0.5f) * q->sx;
	k.right = (q->x[1] + 0.5f) * q->sx;
	/* The first cell of the chat and menu fonts is a space. */
	if (!c && s != SHEET_TITLE && s != SHEET_KEY && q->u[0] < 1 &&
	    q->v[0] < 1 && q->u[1] < 17) {
		base = l->base - l->cap / 2;
		if (l->n && l->n < MAX_LINE &&
		    (q->y[0] + 0.5f) * q->sy < base &&
		    (q->y[2] + 0.5f) * q->sy > base)
			l->ink[l->n++] = k;
		return l->n ? D3D8_SKIN_LATER : D3D8_SKIN_DROP;
	}
	if (!c || q->u[1] <= q->u[0] || q->v[2] <= q->v[0]) {
		text_end();
		return 0;
	}
	kx = (q->x[1] - q->x[0]) / (q->u[1] - q->u[0]) * q->sx;
	ky = (q->y[2] - q->y[0]) / (q->v[2] - q->v[0]) * q->sy;
	k.ch = c->ch;
	k.x0 += (c->x0 - q->u[0]) * kx;
	k.x1 = k.x0 + (c->x1 - c->x0) * kx;
	base = (q->y[0] + 0.5f) * q->sy + (r->base - q->v[0]) * ky;
	if (!same_line(l, r, q, &k, base)) {
		text_end();
		l->base = base;
		l->cap = r->cap * ky;
		l->sheet = r->sheet;
		l->color = q->color;
		l->blend = q->blend;
		l->at = (struct place){ q->sx, q->sy, q->z, q->rhw };
	} else if (only_marks(l) && !is_mark(k.ch)) {
		l->sheet = r->sheet;
		l->cap = r->cap * ky;
	}
	l->base = fminf(l->base, base);
	l->ink[l->n++] = k;
	return D3D8_SKIN_LATER;
}
