/* fullui_text.h (fullui-model, route B): the game's own lettering read back from what it drew into the menus'
 * target. Each letter of the menu font ("font    font", datui.h's table) is a sprite quad whose texture
 * coordinates start where that letter starts in the sheet: the quad's texel box names the letter. Quads on the same
 * texture that name no letter are letters this table does not know (auto-translate brackets, inline icons, kana): a
 * U+FFFD (never left out), so the router can tell a whole caption from a guessed one. Nothing here reads guest memory or keeps
 * state: host/modern.c gives it the frame's quads and the window's rects, tests/fullui_text_test.c gives it dumps.
 *
 *   fut_glyphs  quads -> letters (shadows dropped)
 *   fut_lines   letters -> lines (spaces by the gaps, a line split where its gap is a column's)
 *   fut_assign  lines -> each item's text, the rest of the window's words (title, question, body)
 */
#ifndef FULLUI_TEXT_H
#define FULLUI_TEXT_H

#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../runtime/portable/winapi/d3d8.h"

/* a letter of the sheet: c at u (its left), its line's top `top`, its ink v..v+h (texels) */
typedef struct FutCell {
	char c;
	uint16_t u, v, w, h, top;
} FutCell; /* (r17i) 16-bit: a sheet past 256 texels (the 1024x2048 dialog sheet) fits a table too */

#define FUT_UNKNOWN \
	'\x01' /* a letter of the font's sheet no cell names: U+FFFD in the text */
#define FUT_REPL \
	"\xef\xbf\xbd" /* U+FFFD: the router reads a row with it as one without text */

typedef struct FutGlyph {
	float x0, y0, x1, y1;
	char c;
	uint32_t col, tex;
	float s;
	int grid;
} FutGlyph; /* grid: a cell of the 1024x2048 dialog sheet (whole 16-texel cells, its spaces drawn) */
typedef struct FutLine {
	float x0, y0, x1, y1;
	char s[160];
	uint32_t col;
	int unknown, used;
	float lx0;
	int grid;
} FutLine;

static inline float fut_lum(uint32_t col)
{
	return 0.299f * (float)((col >> 16) & 0xff) +
	       0.587f * (float)((col >> 8) & 0xff) +
	       0.114f * (float)(col & 0xff);
}

/* the cell q's texel box starts in: its left within 1.5 texels of the cell's, its top between the line's top and the
 * ink's top (the game cuts a cell from its line's top, or from the ink: either names it); NULL none */
/* (r17i) the dialog font's sheet (1024x2048, an NPC's query rows and its talk window): a regular grid of 16x16 cells, 64
 * to a row, the code's cell at 0x20 + row * 64 + column (the phone's log: "Rasd" at (50,0) (1,1) (19,1) (4,1)). ASCII
 * alone is named; the rest of the sheet (kana, kanji, symbols) stays unknown. NULL: not this sheet, or not a letter. */
#define FUT_GRID_W 1024u
#define FUT_GRID_H 2048u
static inline const FutCell *fut_grid_cell(const D3d8FuQuad *q)
{
	static FutCell grid[0x7f - 0x20];
	static int made;
	if (q->tw != FUT_GRID_W || q->th != FUT_GRID_H)
		return NULL;
	if (!made) {
		for (int c = 0x20; c < 0x7f; ++c) {
			int i = c - 0x20;
			grid[i].c = (char)c, grid[i].u = 0, grid[i].v = 0,
			grid[i].w = 16, grid[i].h = 16, grid[i].top = 0;
		}
		made = 1;
	}
	float u = q->u0 * (float)q->tw, v = q->v0 * (float)q->th,
	      w = (q->u1 - q->u0) * (float)q->tw,
	      h = (q->v1 - q->v0) * (float)q->th;
	if (w < 3.0f || w > 17.5f || h < 3.0f || h > 17.5f)
		return NULL;
	int col = (int)(u / 16.0f + 0.5f), row = (int)(v / 16.0f + 0.5f);
	float du = u - (float)col * 16.0f, dv = v - (float)row * 16.0f;
	if (du < -1.5f || du > 1.5f || dv < -1.5f || dv > 1.5f || col < 0 ||
	    col >= 64 || row < 0)
		return NULL;
	int code = 0x20 + row * 64 + col;
	return code >= 0x20 && code < 0x7f ? &grid[code - 0x20] : NULL;
}

static inline const FutCell *fut_cell(const FutCell *tab, int nt,
				      const D3d8FuQuad *q)
{
	if (!q->tw || !q->th)
		return NULL;
	if (q->tw == FUT_GRID_W && q->th == FUT_GRID_H)
		return fut_grid_cell(q);
	float u = q->u0 * (float)q->tw, v = q->v0 * (float)q->th,
	      th = (q->v1 - q->v0) * (float)q->th;
	if (th < 3.0f || th > 20.0f)
		return NULL;
	const FutCell *best = NULL;
	float bd = 1.51f;
	for (int i = 0; i < nt; ++i) {
		float du = u - (float)tab[i].u;
		du = du < 0 ? -du : du;
		if (du < bd && v >= (float)tab[i].top - 1.5f &&
		    v <= (float)tab[i].v + 1.5f)
			bd = du, best = &tab[i];
	}
	return best;
}

/* the frame's quads -> letters. A texture is the font's when at least 2 of its quads name a letter; its other quads of
 * a letter's size are unknown letters. A letter drawn twice within 2 pixels (a drop shadow, or drawn again) keeps the brighter. */
static inline int fut_glyphs(const FutCell *tab, int nt, const D3d8FuQuad *q,
			     int nq, FutGlyph *out, int max)
{
	uint32_t fonts[8];
	int nf = 0, hits[8] = { 0 };
	for (int i = 0; i < nq; ++i)
		if (fut_cell(tab, nt, &q[i])) {
			int k = 0;
			while (k < nf && fonts[k] != q[i].tex)
				++k;
			if (k == nf && nf < 8)
				fonts[nf++] = q[i].tex;
			if (k < nf)
				++hits[k];
		}
	int n = 0;
	for (int i = 0; i < nq && n < max; ++i) {
		int k = 0;
		while (k < nf && (fonts[k] != q[i].tex || hits[k] < 2))
			++k;
		if (k == nf)
			continue;
		float w = (float)(q[i].x1 - q[i].x0),
		      h = (float)(q[i].y1 - q[i].y0);
		if (w < 1.0f || h < 3.0f || h > 40.0f || w > 40.0f)
			continue;
		const FutCell *c = fut_cell(tab, nt, &q[i]);
		int grid = q[i].tw == FUT_GRID_W && q[i].th == FUT_GRID_H;
		if (c && c->c == ' ' && !grid)
			continue;
		float th = (q[i].v1 - q[i].v0) * (float)q[i].th;
		if (!c && (th < 3.0f || th > 20.0f))
			continue; /* (not a letter's size: a piece of frame, a cursor) */
		FutGlyph g = { (float)q[i].x0,
			       (float)q[i].y0,
			       (float)q[i].x1,
			       (float)q[i].y1,
			       c ? c->c : FUT_UNKNOWN,
			       q[i].col,
			       q[i].tex,
			       th > 0.0f ? h / th : 1.0f,
			       grid };
		int dup = -1;
		for (int j = n > 12 ? n - 12 : 0; j < n;
		     ++j) /* (a shadow is drawn just before or after its letter) */
		{
			float dx = out[j].x0 - g.x0, dy = out[j].y0 - g.y0;
			if (out[j].c == g.c && dx <= 2.0f && dx >= -2.0f &&
			    dy <= 2.0f && dy >= -2.0f) {
				dup = j;
				break;
			}
		}
		if (dup >= 0) {
			if (fut_lum(g.col) > fut_lum(out[dup].col))
				out[dup] = g;
			continue;
		}
		out[n++] = g;
	}
	return n;
}

/* letters -> lines: a letter joins the line its middle is within (vertically) and that it follows; a gap of 2.5
 * texels (a space is 4, letters overlap by 1) is a space, one of 10 starts a new line (a column: a count, a price) */
static inline int fut_lines(FutGlyph *g, int ng, FutLine *out, int max)
{
	/* by x, so each line is made left to right */
	for (int i = 1; i < ng; ++i)
		for (int j = i; j > 0 && g[j].x0 < g[j - 1].x0; --j) {
			FutGlyph t = g[j];
			g[j] = g[j - 1], g[j - 1] = t;
		}
	int n = 0;
	for (int i = 0; i < ng; ++i) {
		float mid = (g[i].y0 + g[i].y1) * 0.5f,
		      s = g[i].s > 0.0f ? g[i].s : 1.0f;
		int at = -1;
		for (int k = n - 1; k >= 0; --k) {
			float lm = (out[k].y0 + out[k].y1) * 0.5f,
			      lh = out[k].y1 - out[k].y0;
			float gap = g[i].x0 - out[k].x1;
			int join = gap > -4.0f * s && gap < 10.0f * s;
			if (g[i].grid ||
			    out[k].grid) /* (r17j) whole 16-texel cells about 7 apart: a cell's right edge says nothing, its start does */
			{
				float step = g[i].x0 - out[k].lx0;
				join = g[i].grid && out[k].grid &&
				       step > 0.5f * s && step < 20.0f * s;
			}
			if (mid >= out[k].y0 - 1.0f &&
			    mid <= out[k].y1 + 1.0f &&
			    (lm - mid) * (lm - mid) <= lh * lh && join) {
				at = k;
				break;
			}
		}
		if (at < 0) {
			if (n >= max)
				continue;
			at = n++;
			memset(&out[at], 0, sizeof out[at]);
			out[at].x0 = g[i].x0, out[at].y0 = g[i].y0,
			out[at].x1 = g[i].x0, out[at].y1 = g[i].y1,
			out[at].col = g[i].col;
			out[at].grid = g[i].grid;
		}
		FutLine *l = &out[at];
		size_t len = strlen(l->s);
		l->lx0 = g[i].x0;
		if (l->grid) /* (the dialog sheet draws its spaces: one between words, none leading) */
		{
			if (g[i].c == ' ') {
				if (len && l->s[len - 1] != ' ' &&
				    len + 1 < sizeof l->s)
					l->s[len++] = ' ', l->s[len] = 0;
				continue;
			}
		} else if (len && g[i].x0 - l->x1 >= 2.5f * s &&
			   len + 1 < sizeof l->s)
			l->s[len++] = ' ', l->s[len] = 0;
		const char *put = g[i].c == FUT_UNKNOWN ? FUT_REPL : NULL;
		char one[2] = { g[i].c, 0 };
		put = put ? put : one;
		if (g[i].c == FUT_UNKNOWN && len >= 3 &&
		    !strcmp(l->s + len - 3, FUT_REPL) &&
		    g[i].x0 - l->x1 < 2.5f * s)
			put = ""; /* (an icon or a phrase of several touching unknown cells: one U+FFFD) */
		if (len + strlen(put) < sizeof l->s)
			strcat(l->s, put);
		l->unknown += g[i].c == FUT_UNKNOWN;
		l->x1 = g[i].x1 > l->x1 ? g[i].x1 : l->x1;
		l->y0 = g[i].y0 < l->y0 ? g[i].y0 : l->y0,
		l->y1 = g[i].y1 > l->y1 ? g[i].y1 : l->y1;
		if (fut_lum(g[i].col) > fut_lum(l->col))
			l->col = g[i].col;
	}
	for (int k = 0; k < n; ++k) {
		size_t len = strlen(out[k].s);
		while (len && out[k].s[len - 1] == ' ')
			out[k].s[--len] = 0;
	}
	return n;
}

/* lines -> each item's text (its lines left to right, top to bottom, joined by a space; "" none), whether it is grey
 * (dimmer than 0.7 of the window's brightest item), and the window's other lines (inside c, its title above it
 * too: 16 pixels) marked unused for the caller to list. Lines outside the window are another window's: left alone. */
static inline void fut_assign(FutLine *l, int nl, const int c[4],
			      const int (*rects)[4], int n, char (*text)[160],
			      int *grey, int *unknown)
{
	float bright[64] = { 0 }, top = 0.0f;
	for (int i = 0; i < n; ++i)
		text[i][0] = 0, grey[i] = 0, unknown[i] = 0;
	for (int k = 0; k < nl; ++k) {
		float mx = (l[k].x0 + l[k].x1) * 0.5f,
		      my = (l[k].y0 + l[k].y1) * 0.5f;
		l[k].used = 0;
		if (!l[k].s[0]) {
			l[k].used =
				2; /* (a line of the dialog sheet's spaces alone) */
			continue;
		}
		for (int i = 0; i < n; ++i)
			if (mx >= (float)rects[i][0] &&
			    mx <= (float)rects[i][2] &&
			    my >= (float)rects[i][1] &&
			    my <= (float)rects[i][3]) {
				size_t len = strlen(text[i]);
				if (len && len + 1 < 160)
					strcat(text[i], " ");
				strncat(text[i], l[k].s, 159 - strlen(text[i]));
				unknown[i] += l[k].unknown;
				float b = fut_lum(l[k].col);
				if (i < 64 && b > bright[i])
					bright[i] = b;
				top = b > top ? b : top;
				l[k].used = 1;
				break;
			}
		if (!l[k].used &&
		    !(mx >= (float)c[0] && mx <= (float)c[2] &&
		      my >= (float)c[1] - 16.0f && my <= (float)c[3]))
			l[k].used = 2; /* (not this window's) */
	}
	for (int i = 0; i < n && i < 64; ++i)
		grey[i] = text[i][0] && top > 0.0f && bright[i] < 0.7f * top;
}

/* the window's model as xi.ui.model() gives it (host/modern.c fills it each frame) */
#define FUT_NT 40
#define FUT_TEXTS 24
typedef struct FutModel {
	int ok;
	char name[9];
	int n, cursor;
	int item[FUT_NT], rect[FUT_NT][4], grey[FUT_NT], src[FUT_NT];
	char text[FUT_NT][160], drawn[FUT_NT][160];
	int nt;
	int tx[FUT_TEXTS], ty[FUT_TEXTS];
	uint32_t tcol[FUT_TEXTS];
	char ts[FUT_TEXTS][160];
} FutModel;

/* a string as a Lua literal: "..." with \\ and \" escaped, control bytes as \ddd (UTF-8 kept as it is) */
static inline void fut_q(char *out, size_t cap, size_t *at, const char *s)
{
	if (*at + 2 >= cap)
		return;
	out[(*at)++] = '"';
	for (; *s && *at + 6 < cap; ++s) {
		unsigned char c = (unsigned char)*s;
		if (c == '"' || c == '\\')
			out[(*at)++] = '\\', out[(*at)++] = (char)c;
		else if (c < 32 || c == 127)
			*at += (size_t)snprintf(out + *at, cap - *at, "\\%03u",
						c);
		else
			out[(*at)++] = (char)c;
	}
	out[(*at)++] = '"';
	out[*at] = 0;
}
/* the model as one Lua table literal, a window of xi.ui.model()'s list: the record a gallery replays with
 * load("return " .. line) */
static inline void fut_record(const FutModel *m, char *rec, size_t cap)
{
	size_t at = 0;
#define FUT_PUT(...) \
	(at += at < cap ? (size_t)snprintf(rec + at, cap - at, __VA_ARGS__) : 0)
	rec[0] = 0;
	FUT_PUT("{name=");
	fut_q(rec, cap, &at, m->name);
	FUT_PUT(",n=%d,", m->n);
	if (m->cursor > 0)
		FUT_PUT("cursor=%d,", m->cursor);
	FUT_PUT("items={");
	for (int i = 0; i < m->n && i < FUT_NT && at < cap; ++i) {
		FUT_PUT("{item=%d,x0=%d,y0=%d,x1=%d,y1=%d,", m->item[i],
			m->rect[i][0], m->rect[i][1], m->rect[i][2],
			m->rect[i][3]);
		if (m->text[i][0]) {
			FUT_PUT("text=");
			fut_q(rec, cap, &at, m->text[i]);
			FUT_PUT(",src=%d,", m->src[i]);
		}
		if (m->drawn[i][0] && strcmp(m->drawn[i], m->text[i])) {
			FUT_PUT("drawn=");
			fut_q(rec, cap, &at, m->drawn[i]);
			FUT_PUT(",");
		}
		FUT_PUT("grey=%s,cursor=%s},", m->grey[i] ? "true" : "false",
			m->item[i] == m->cursor ? "true" : "false");
	}
	FUT_PUT("},texts={");
	for (int i = 0; i < m->nt && i < FUT_TEXTS && at < cap; ++i) {
		FUT_PUT("{x=%d,y=%d,colour=0x%08x,s=", m->tx[i], m->ty[i],
			(unsigned)m->tcol[i]);
		fut_q(rec, cap, &at, m->ts[i]);
		FUT_PUT("},");
	}
	FUT_PUT("}}");
#undef FUT_PUT
}

#endif
