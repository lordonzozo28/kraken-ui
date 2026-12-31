/* The loading screen's picture. See load_draw.h. */
#include "load_draw.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

/* The launcher's colours (launcher_app.h), 0xRRGGBB. */
#define C_TOP 0x101C33u
#define C_BOTTOM 0x05080Fu
#define C_PANEL 0x16243Fu
#define C_TRACK 0x0A1224u
#define C_GOLD 0xE8C877u
#define C_WHITE 0xF2F0E8u
#define C_GREY 0x8C96AAu
#define C_DIM 0x3A4766u
#define C_RED 0xE0705Au

/* The layout, on the launcher's 640 x 480. */
#define LEFT 36
#define RIGHT 604
#define PANEL_Y 160
#define PANEL_H 168
#define INNER (LEFT + 24)
#define INNER_W (RIGHT - LEFT - 48)
#define BAR_Y 254
#define BAR_H 14
#define MARK_X (RIGHT - 24 - 4 * 14)
#define MARK_Y 185
#define WHY_LINES 4

#define WIDEST 720

struct put {
	uint8_t *cover;
	int w;
};

static void put_cover(void *user, int x, int y, unsigned int v)
{
	const struct put *p = user;

	p->cover[y * p->w + x] = (uint8_t)(v * 17u);
}

int xi_load_art(struct XiLoadArt *a, uint8_t *cover, const uint8_t *bin,
		uint32_t n)
{
	if (!xi_lfont_parse(&a->font, bin, n) ||
	    (uint32_t)(a->font.atlas_w * a->font.atlas_h) > XI_LOAD_COVER)
		return 0;
	struct put p = { cover, a->font.atlas_w };

	memset(cover, 0, (size_t)(a->font.atlas_w * a->font.atlas_h));
	for (int i = 0; i < XI_LFONT_COUNT + 2; ++i)
		if (!xi_lfont_glyph(&a->font, i, put_cover, &p))
			return 0;
	a->cover = cover;
	return 1;
}

static const struct XiLGlyph *glyph(const struct XiLoadArt *a, char ch)
{
	int c = (unsigned char)ch - XI_LFONT_FIRST;

	return &a->font.glyphs[c < 0 || c >= XI_LFONT_COUNT ?
				       '?' - XI_LFONT_FIRST :
				       c];
}

static int width_of(const struct XiLoadArt *a, const char *s, int n)
{
	int w = 0;

	for (int i = 0; i < n && s[i]; ++i)
		w += glyph(a, s[i])->advance;
	return w;
}

int xi_load_line(const struct XiLoadArt *a, const char *s, int width, int at,
		 const char **start)
{
	for (;;) {
		int n = 0, w = 0, space = 0;

		while (*s == ' ')
			++s;
		if (!*s)
			return 0;
		for (; s[n]; ++n) {
			w += glyph(a, s[n])->advance;
			if (w > width)
				break;
			if (s[n] == ' ')
				space = n;
		}
		if (s[n] && space)
			n = space;
		if (!n)
			n = 1; /* wider than the line on its own */
		if (!at--) {
			*start = s;
			return n;
		}
		s += n;
	}
}

int xi_load_reason(const char *line, char *out, uint32_t n)
{
	static const char lost[] = "--server: cannot resolve ",
			  no[] = "sign-in failed: ",
			  says[] = "the server says: ",
			  reach[] = "cannot reach ";
	static const char check[] =
		"Check your Wii's internet connection and try again.";

	line += strspn(line, " \t");
	/* "[part] ..." is the log's chatter */
	if (!line[0] || line[0] == '[')
		return 0;
	if (!strncmp(line, lost, sizeof(lost) - 1)) {
		snprintf(out, n, "Couldn't find the server \"%s\". %s",
			 line + sizeof(lost) - 1, check);
		return 1;
	}
	if (!strncmp(line, no, sizeof(no) - 1)) {
		line += sizeof(no) - 1;
		if (!strncmp(line, reach, sizeof(reach) - 1))
			snprintf(out, n, "Couldn't connect to the server. %s",
				 check);
		else if (!strncmp(line, says, sizeof(says) - 1))
			snprintf(out, n,
				 "Couldn't sign in. The server said: %s",
				 line + sizeof(says) - 1);
		else
			snprintf(out, n, "Couldn't sign in: %s", line);
		return 1;
	}
	snprintf(out, n, "%s", line);
	out[0] = (char)toupper((unsigned char)out[0]);
	return 1;
}

static uint32_t mix(uint32_t a, uint32_t b, uint32_t k)
{
	uint32_t rb = ((a & 0xFF00FFu) * (256u - k) + (b & 0xFF00FFu) * k) >> 8,
		 g = ((a & 0x00FF00u) * (256u - k) + (b & 0x00FF00u) * k) >> 8;

	return (rb & 0xFF00FFu) | (g & 0x00FF00u);
}

/* One row of the picture: its colours, and which y it is. */
struct row {
	uint32_t c[WIDEST];
	int w, y;
};

static void bar(struct row *r, int x, int y, int w, int h, uint32_t c)
{
	if (r->y < y || r->y >= y + h)
		return;
	for (int i = x < 0 ? 0 : x; i < x + w && i < r->w; ++i)
		r->c[i] = c;
}

/* The font's coverage at x, y in half texels. */
static uint32_t cover_at(const struct XiLoadArt *a, const struct XiLGlyph *g,
			 int x, int y)
{
	return x < 0 || y < 0 || x >= g->w || y >= g->h ?
		       0 :
		       a->cover[(g->y + y) * a->font.atlas_w + g->x + x];
}

/* A line of text. big: half as large again, smoothed. */
static void text(const struct XiLoadArt *a, struct row *r, int x, int y,
		 uint32_t c, const char *s, int n, int big)
{
	const int num = big ? 3 : 2; /* the scale, in halves */

	if (r->y < y - 4 || r->y > y + 24 * num / 2 + 4)
		return;
	int pen = x * 2;

	for (int i = 0; i < n && s[i]; ++i) {
		const struct XiLGlyph *g = glyph(a, s[i]);
		const int gx = (pen + g->left * num) / 2,
			  gy = y + g->top * num / 2, gh = g->h * num / 2,
			  gw = g->w * num / 2;

		pen += g->advance * num;
		if (r->y < gy || r->y >= gy + gh)
			continue;
		for (int k = 0; k < gw; ++k) {
			uint32_t v;

			if (gx + k < 0 || gx + k >= r->w)
				continue;
			if (!big) {
				v = cover_at(a, g, k, r->y - gy);
			} else {
				/* the texel under the pixel, in 1/256 */
				const int u = (2 * k + 1) * 256 / 3 - 128,
					  t = (2 * (r->y - gy) + 1) * 256 / 3 -
					      128,
					  ui = u >> 8, ti = t >> 8;
				const uint32_t uf = (uint32_t)u & 255u,
					       tf = (uint32_t)t & 255u;

				v = ((cover_at(a, g, ui, ti) * (256u - uf) +
				      cover_at(a, g, ui + 1, ti) * uf) *
					     (256u - tf) +
				     (cover_at(a, g, ui, ti + 1) * (256u - uf) +
				      cover_at(a, g, ui + 1, ti + 1) * uf) *
					     tf) >>
				    16;
			}
			if (v)
				r->c[gx + k] =
					mix(r->c[gx + k], c, v + v / 128u);
		}
	}
}

static void words(const struct XiLoadArt *a, struct row *r, int x, int y,
		  uint32_t c, const char *s)
{
	text(a, r, x, y, c, s, (int)strlen(s), 0);
}

/* s cut at its end to fit the panel. */
static void words_fit(const struct XiLoadArt *a, struct row *r, int x, int y,
		      uint32_t c, const char *s, int width)
{
	int n = (int)strlen(s);

	while (n && width_of(a, s, n) > width)
		--n;
	text(a, r, x, y, c, s, n, 0);
}

static void compose(const struct XiLoadArt *a, const struct XiLoadView *v,
		    struct row *r)
{
	const int y = r->y < 0 ? 0 : r->y > 479 ? 479 : r->y;
	const uint32_t back = mix(C_TOP, C_BOTTOM, (uint32_t)y * 256u / 480u);
	const char *right = "FINAL FANTASY XI on the Wii";
	char count[32];

	for (int i = 0; i < r->w; ++i)
		r->c[i] = back;
	text(a, r, LEFT, 22, C_GOLD, "XI on Anything", 14, 1);
	words(a, r, RIGHT - width_of(a, right, 99), 34, C_GREY, right);
	bar(r, LEFT, 66, RIGHT - LEFT, 2, C_GOLD);
	bar(r, LEFT, PANEL_Y, RIGHT - LEFT, PANEL_H, C_PANEL);
	if (v->why[0]) {
		words(a, r, INNER, PANEL_Y + 18, C_RED,
		      "The game couldn't start");
		for (int i = 0; i < WHY_LINES; ++i) {
			const char *s;
			const int n = xi_load_line(a, v->why, INNER_W, i, &s);

			if (!n)
				break;
			text(a, r, INNER, PANEL_Y + 52 + i * 26, C_WHITE, s, n,
			     0);
		}
		words(a, r, LEFT, 446, C_GREY, "Press A to close");
		return;
	}
	words(a, r, INNER, PANEL_Y + 18, C_WHITE, "Starting the game");
	for (uint32_t i = 0; i < 4; ++i)
		bar(r, MARK_X + (int)i * 14, MARK_Y, 8, 8,
		    i == (v->beat & 3u) ? C_GOLD : C_DIM);
	words_fit(a, r, INNER, PANEL_Y + 54, C_GOLD, v->step, INNER_W);
	bar(r, INNER, BAR_Y, INNER_W, BAR_H, C_TRACK);
	if (v->of > 0)
		bar(r, INNER + 2, BAR_Y + 2,
		    (INNER_W - 4) * (v->at < v->of ? v->at : v->of) / v->of,
		    BAR_H - 4, C_GOLD);
	words_fit(a, r, INNER, BAR_Y + 28, C_GREY, v->detail, INNER_W - 60);
	snprintf(count, sizeof(count), "%d / %d",
		 v->at + 1 < v->of ? v->at + 1 : v->of, v->of);
	words(a, r, INNER + INNER_W - width_of(a, count, 31), BAR_Y + 28,
	      C_GREY, count);
	words(a, r, LEFT, 446, C_GREY, "Hold HOME to exit");
}

/* Two pixels a word, Y U Y V, in the TV's range. */
static uint32_t yuyv(uint32_t a, uint32_t b)
{
	const int r0 = (int)(a >> 16 & 255u), g0 = (int)(a >> 8 & 255u),
		  b0 = (int)(a & 255u), r1 = (int)(b >> 16 & 255u),
		  g1 = (int)(b >> 8 & 255u), b1 = (int)(b & 255u);
	const int y0 = 16 + ((66 * r0 + 129 * g0 + 25 * b0 + 128) >> 8),
		  y1 = 16 + ((66 * r1 + 129 * g1 + 25 * b1 + 128) >> 8);
	const int r = (r0 + r1) / 2, g = (g0 + g1) / 2, bb = (b0 + b1) / 2;
	const int u = 128 + ((-38 * r - 74 * g + 112 * bb + 128) >> 8),
		  v = 128 + ((112 * r - 94 * g - 18 * bb + 128) >> 8);

	return (uint32_t)y0 << 24 | (uint32_t)u << 16 | (uint32_t)y1 << 8 |
	       (uint32_t)v;
}

void xi_load_paint(const struct XiLoadArt *a, const struct XiLoadView *v,
		   uint32_t *fb, int w, int h, int what)
{
	/* only the thread that holds load_screen.c's lock is here */
	static struct row r;
	static const struct {
		int x0, x1, y0, y1;
	} part[] = {
		[XI_LOAD_PANEL] = { LEFT, RIGHT, PANEL_Y, PANEL_Y + PANEL_H },
		[XI_LOAD_MARK] = { MARK_X, MARK_X + 50, MARK_Y, MARK_Y + 8 },
		[XI_LOAD_DETAIL] = { INNER, INNER + INNER_W, BAR_Y + 24,
				     PANEL_Y + PANEL_H },
	};
	const int over = (h - 480) / 2, all = what == XI_LOAD_ALL;
	const int x0 = all ? 0 : part[what].x0, x1 = all ? w : part[what].x1,
		  y0 = all ? 0 : part[what].y0 + over,
		  y1 = all ? h : part[what].y1 + over;

	if (w > WIDEST || w < 640 || (!all && v->why[0]))
		return;
	r.w = w;
	for (int y = y0; y < y1; ++y) {
		r.y = y - over;
		compose(a, v, &r);
		for (int x = x0; x < x1; x += 2)
			fb[y * (w / 2) + x / 2] = yuyv(r.c[x], r.c[x + 1]);
	}
}
