/*
 * The interface's sheets, drawn at eight times their size. A sheet is known
 * by the hash of the game's image, the same for every client that has it.
 * Servers may ship their own art for a sheet, so one can have more hashes.
 * Each new drawing keeps the sheet's layout, as the game cuts its pieces out
 * by place. A sheet without a drawing of ours is the game's own, enlarged.
 */
#include "hdui.h"

#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "xi_mod.h"

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

enum { SCALE = 8, MAX_W = 128, ALPHA_FULL = 136 };

#define DXT1 0x31545844u
#define DXT3 0x33545844u

static const struct {
	uint64_t hash;
	enum sheet sheet;
} SHEETS[] = {
	{ 0x45cc1c56ad9a8ad2, SHEET_BUTTON },
	{ 0x62246ee7e150d7ba, SHEET_GAUGE },
	{ 0x57018918b1de8c43, SHEET_BALLS },
	{ 0xf805fd1ef8d60f7e, SHEET_MARKS },
	{ 0x02cc29a919b2f926, SHEET_ARROW },
	{ 0xaaa057f0d046a743, SHEET_NET },
	{ 0x7d9fc1e8a2b894d2, SHEET_CHAT },
	{ 0x0412b1903c7ea38a, SHEET_LABEL }, /* and SHEET_NAME */
	{ 0x5aa6bcef1f3cd21c, SHEET_TITLE },
	{ 0x2714e26d683285ac, SHEET_KEY },
	/* HorizonXI's own, laid out as the game's */
	{ 0xfb863c5d784c8099, SHEET_BUTTON },
	{ 0x46984bb3874ab647, SHEET_GAUGE },
	{ 0x4f94ffea5eaee6db, SHEET_ARROW },
	{ 0xc4ca59167c9dbe1b, SHEET_CHAT },
	{ 0x3b1475b34125bce3, SHEET_LABEL },
	/* the eight window types */
	{ 0x1ad52cd341fd7325, SHEET_PANEL },
	{ 0xf629e20cd0483158, SHEET_PANEL },
	{ 0xfe37aba565798725, SHEET_PANEL },
	{ 0xff4b0e76cf7da49a, SHEET_PANEL },
	{ 0xdf6a931c88f00325, SHEET_PANEL },
	{ 0x3556af0c82c3262b, SHEET_PANEL },
	{ 0x79a90a0b1f7ba108, SHEET_PANEL },
	{ 0x8f6fe2b3b6806562, SHEET_PANEL },
	/* the plain line types 1, 3 and 5 share */
	{ 0xbddf780311177735, SHEET_LINE_H },
	{ 0x76bf4a83a6142005, SHEET_LINE_V },
	{ 0x5c07681295d20551, SHEET_LINE_BOX },
	/* the carved frames of the other types: their own art, enlarged */
	{ 0x6e802fc73bab18f1, SHEET_SMOOTH },
	{ 0x9caf807cb1109815, SHEET_SMOOTH },
	{ 0x729f4232775135ba, SHEET_SMOOTH },
	{ 0xe98bf66b05957315, SHEET_SMOOTH },
	{ 0x21903cacff09292f, SHEET_SMOOTH },
	{ 0x8cb69666f3c0cd65, SHEET_SMOOTH },
	{ 0x52c7533a15c01633, SHEET_SMOOTH },
	{ 0x09e77bd90db04a55, SHEET_SMOOTH },
	{ 0x4c7937ab4c262e3a, SHEET_SMOOTH },
	{ 0x8e832c9827ecc407, SHEET_SMOOTH },
	{ 0xcd90fa2baad0f24c, SHEET_SMOOTH },
	{ 0xfe6f0019472634f6, SHEET_SMOOTH },
	/* the compass and its letters */
	{ 0x87ef7baeba97cd9f, SHEET_RING },
	{ 0xa9e3ab56ec2b3c23, SHEET_SMOOTH },
	/* message, cursor and page icons */
	{ 0x3a1f3429ad76f9c9, SHEET_SMOOTH },
	{ 0x348a5f14d224c5d5, SHEET_SMOOTH },
	{ 0x35de6224998a622f, SHEET_SMOOTH },
	{ 0x2fba217ec6f22341, SHEET_SMOOTH },
	{ 0xaec89b91f7b81a66, SHEET_SMOOTH },
	{ 0x5b32e17bdcfff3e8, SHEET_SMOOTH },
	{ 0x60a020616ccd5563, SHEET_SLOT },
};

enum sheet art_sheet(uint64_t hash)
{
	for (size_t i = 0; i < ARRAY_SIZE(SHEETS); ++i)
		if (SHEETS[i].hash == hash)
			return SHEETS[i].sheet;
	return SHEET_NONE;
}

/* ---- the game's image ---------------------------------------------- */

static void color565(uint32_t c, int out[3])
{
	out[0] = (int)((c >> 11) & 31) * 255 / 31;
	out[1] = (int)((c >> 5) & 63) * 255 / 63;
	out[2] = (int)(c & 31) * 255 / 31;
}

/* One 4 x 4 block at out, whose rows are w texels. */
static void block(const uint8_t *b, int dxt1, uint8_t *out, uint32_t w)
{
	const uint8_t *c = dxt1 ? b : b + 8;
	uint32_t c0 = c[0] | (uint32_t)c[1] << 8;
	uint32_t c1 = c[2] | (uint32_t)c[3] << 8;
	int three = dxt1 && c0 <= c1;
	int pal[4][3];

	color565(c0, pal[0]);
	color565(c1, pal[1]);
	for (int k = 0; k < 3; ++k) {
		int p = pal[0][k], q = pal[1][k];

		pal[2][k] = three ? (p + q) / 2 : (2 * p + q) / 3;
		pal[3][k] = three ? 0 : (p + 2 * q) / 3;
	}
	for (int i = 0; i < 16; ++i) {
		int n = (c[4 + i / 4] >> (2 * (i & 3))) & 3;
		uint8_t *o = out + ((uint32_t)(i / 4) * w + (i & 3)) * 4;

		for (int k = 0; k < 3; ++k)
			o[k] = (uint8_t)pal[n][k];
		if (dxt1)
			o[3] = three && n == 3 ? 0 : 255;
		else
			o[3] = (uint8_t)(((b[i / 2] >> (4 * (i & 1))) & 15) *
					 17);
	}
}

static int decode(uint32_t format, const uint8_t *src, uint32_t pitch,
		  uint32_t w, uint8_t *out)
{
	int dxt1 = format == DXT1;

	if (!dxt1 && format != DXT3)
		return 0;
	for (uint32_t y = 0; y < w; y += 4)
		for (uint32_t x = 0; x < w; x += 4)
			block(src + y / 4 * pitch + x / 4 * (dxt1 ? 8 : 16),
			      dxt1, out + (y * w + x) * 4, w);
	return 1;
}

static int max_alpha(const uint8_t *px, uint32_t w)
{
	int a = 0;

	for (uint32_t i = 0; i < w * w; ++i)
		a = px[i * 4 + 3] > a ? px[i * 4 + 3] : a;
	return a;
}

/* ---- enlarging ------------------------------------------------------ */

/* The cubic between p[1] and p[2], at t. */
static float cubic(const float p[4], float t)
{
	return p[1] + 0.5f * t *
			      (p[2] - p[0] +
			       t * (2 * p[0] - 5 * p[1] + 4 * p[2] - p[3] +
				    t * (3 * (p[1] - p[2]) + p[3] - p[0])));
}

/* Rows lo to hi of a sheet, w texels wide, which do not mix with others. */
struct band {
	const uint8_t *px;
	int w, wrap, lo, hi;
};

static int at(int i, int lo, int hi, int wrap)
{
	if (wrap)
		return (i + hi) % hi;
	return i < lo ? lo : i >= hi ? hi - 1 : i;
}

/*
 * One row of the sheet at n columns, its colours weighted by alpha. R, G, B, A,
 * 0 to 255.
 */
static void widen(const struct band *b, int row, float *out, uint32_t n)
{
	const uint8_t *px = b->px + (size_t)row * (size_t)b->w * 4;
	const float k = (float)b->w / (float)n;

	for (uint32_t i = 0; i < n; ++i, out += 4) {
		const float x = ((float)i + 0.5f) * k - 0.5f;
		const int ix = (int)floorf(x);
		float p[4][4];

		for (int c = 0; c < 4; ++c) {
			const uint8_t *t =
				px + at(ix + c - 1, 0, b->w, b->wrap) * 4;

			for (int m = 0; m < 4; ++m)
				p[m][c] = m < 3 ? (float)t[m] * t[3] / 255 :
						  t[3];
		}
		for (int m = 0; m < 4; ++m)
			out[m] = cubic(p[m], x - (float)ix);
	}
}

static uint8_t byte(float v)
{
	return (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v + 0.5f);
}

/*
 * A band of a sheet, in out at n x n. hard: its alpha is on or off, so the
 * curve through it is made a clean edge again. Across first, then down, as a
 * row of the sheet serves many rows of out. 0 without memory.
 */
static int enlarge(const struct band *b, int hard, uint8_t *out, uint32_t n)
{
	const float k = (float)b->w / (float)n;
	const uint32_t scale = n / (uint32_t)b->w;
	const size_t row = (size_t)n * 4;
	float *wide = malloc((size_t)(b->hi - b->lo) * row * sizeof(*wide));

	if (!wide)
		return 0;
	for (int i = b->lo; i < b->hi; ++i)
		widen(b, i, wide + (size_t)(i - b->lo) * row, n);
	for (uint32_t y = (uint32_t)b->lo * scale; y < (uint32_t)b->hi * scale;
	     ++y) {
		const float fy = ((float)y + 0.5f) * k - 0.5f;
		const int iy = (int)floorf(fy);
		uint8_t *o = out + y * row;
		const float *r[4];

		for (int j = 0; j < 4; ++j)
			r[j] = wide +
			       (size_t)(at(iy + j - 1, b->lo, b->hi, b->wrap) -
					b->lo) *
				       row;
		for (uint32_t x = 0; x < n; ++x, o += 4) {
			float c[4], a;

			for (int m = 0; m < 4; ++m) {
				const size_t i = (size_t)x * 4 + (size_t)m;
				const float p[4] = { r[0][i], r[1][i], r[2][i],
						     r[3][i] };

				c[m] = cubic(p, fy - (float)iy);
			}
			a = c[3];
			for (int i = 0; i < 3; ++i)
				o[i] = byte(a > 1 ? c[i] * 255 / a : 0);
			if (hard)
				a = (a - 95) * 4;
			o[3] = byte(a);
		}
	}
	free(wide);
	return 1;
}

/*
 * The gauge sheet's rows of pieces touch, so each is enlarged alone. Else a
 * piece would show the edge of its neighbour.
 */
static int whole(enum sheet s, const uint8_t *px, uint32_t w, int hard,
		 uint8_t *out, uint32_t n)
{
	static const int rows[] = { 0, 16, 32, 64 };
	struct band b = { px, (int)w, s == SHEET_PANEL, 0, (int)w };

	if (s != SHEET_GAUGE)
		return enlarge(&b, hard, out, n);
	for (int i = 0; i < 3; ++i) {
		b.lo = rows[i];
		b.hi = rows[i + 1];
		if (!enlarge(&b, hard, out, n))
			return 0;
	}
	return 1;
}

/* ---- drawings ------------------------------------------------------- */

struct svg {
	char s[16384];
	size_t n;
	int ids;
};

static void add(struct svg *v, const char *fmt, ...)
{
	va_list ap;
	int k;

	va_start(ap, fmt);
	k = vsnprintf(v->s + v->n, sizeof(v->s) - v->n, fmt, ap);
	va_end(ap);
	if (k > 0 && v->n + (size_t)k < sizeof(v->s))
		v->n += (size_t)k;
}

/* unit: how many SVG units a texel of the sheet is. */
static void begin(struct svg *v, float unit)
{
	v->n = 0;
	v->ids = 0;
	add(v,
	    "<svg xmlns='http://www.w3.org/2000/svg' width='64' height='64' viewBox='0 0 64 64'><g transform='scale(%g)'>",
	    unit);
}

/* A gradient from x1, y1 to x2, y2 through three colours. Returns its id. */
static int ramp(struct svg *v, float x1, float y1, float x2, float y2,
		uint32_t a, uint32_t b, uint32_t c)
{
	add(v,
	    "<linearGradient id='g%d' gradientUnits='userSpaceOnUse' x1='%g' y1='%g' x2='%g' y2='%g'><stop offset='0' stop-color='#%06x'/><stop offset='.5' stop-color='#%06x'/><stop offset='1' stop-color='#%06x'/></linearGradient>",
	    ++v->ids, x1, y1, x2, y2, a, b, c);
	return v->ids;
}

static void box(struct svg *v, float x0, float y0, float x1, float y1, float r,
		const char *fill)
{
	add(v, "<rect x='%g' y='%g' width='%g' height='%g' rx='%g' fill='%s'/>",
	    x0, y0, x1 - x0, y1 - y0, r, fill);
}

static void box_ramp(struct svg *v, float x0, float y0, float x1, float y1,
		     float r, int id)
{
	char fill[16];

	snprintf(fill, sizeof(fill), "url(#g%d)", id);
	box(v, x0, y0, x1, y1, r, fill);
}

/* A button in the row of 16 texels at y, grey, to take the game's tint. */
static void pill(struct svg *v, float x0, float x1, float y, int square)
{
	const float top = y + 0.8f, foot = y + 14.4f, rim = 0.65f;
	float r = square ? 2.6f : (foot - top) / 2;

	box(v, x0, top, x1, foot, r, "#5e5e5e");
	box_ramp(v, x0 + rim, top + rim, x1 - rim, foot - rim, r - rim,
		 ramp(v, 0, top, 0, foot, 0xffffff, 0xdcdcdc, 0xb8b8b8));
}

static void draw_button(struct svg *v, int square)
{
	begin(v, 1);
	pill(v, 0.5f, 15.0f, 0, square);
	/* The left end and the right end, which the game draws as one. */
	pill(v, 16.4f, 90, 0, square);
	pill(v, -30, 39.4f, 16, square);
	pill(v, 0.5f, 63.4f, 32, square);
	pill(v, 0.5f, 31.4f, 48, square);
}

static void ball(struct svg *v, float cx, float cy, float r, uint32_t light,
		 uint32_t mid, uint32_t dark, uint32_t rim)
{
	int id = ++v->ids;

	add(v,
	    "<radialGradient id='g%d' gradientUnits='userSpaceOnUse' cx='%g' cy='%g' r='%g'><stop offset='0' stop-color='#%06x'/><stop offset='.45' stop-color='#%06x'/><stop offset='1' stop-color='#%06x'/></radialGradient>",
	    id, cx - r * 0.3f, cy - r * 0.35f, r * 1.35f, light, mid, dark);
	add(v, "<circle cx='%g' cy='%g' r='%g' fill='#%06x'/>", cx, cy, r, rim);
	add(v, "<circle cx='%g' cy='%g' r='%g' fill='url(#g%d)'/>", cx, cy,
	    r - 0.8f, id);
}

static void draw_balls(struct svg *v)
{
	static const uint32_t c[8][3] = {
		{ 0xc0c0ff, 0x5a5ac0, 0x34347c },
		{ 0xc0ffd0, 0x2fa84a, 0x14602a },
		{ 0xffc0b0, 0xc8302c, 0x701410 },
		{ 0xf0ffff, 0x8cc0d4, 0x4a7c94 },
		{ 0xffffff, 0xf0f0e8, 0xb8b8a8 },
		{ 0xffffd0, 0xf0e048, 0xa09010 },
		{ 0xc8b8a8, 0x5c483c, 0x2c2018 },
		{ 0xffe8ff, 0xcc90d0, 0x8c5090 },
	};

	begin(v, 1);
	for (int i = 0; i < 8; ++i)
		ball(v, 7.0f + 16 * (i & 3), i < 4 ? 8.0f : 23.0f, 7, c[i][0],
		     c[i][1], c[i][2], c[i][2]);
	add(v,
	    "<path d='M40.6 36.2 57.4 40.5 40.6 44.8Z' fill='#e83018' stroke='#1a0503' stroke-width='.8' stroke-linejoin='round'/>");
	add(v,
	    "<path d='M40.6 50.4 59.6 55.5 40.6 60.6Z' fill='url(#g%d)' stroke='#1a0503' stroke-width='.8' stroke-linejoin='round'/>",
	    ramp(v, 0, 50, 0, 61, 0xf06030, 0xa02814, 0xd03820));
}

static void draw_marks(struct svg *v)
{
	begin(v, 1);
	ball(v, 7.5f, 8, 7.4f, 0xffffff, 0xf0c8f0, 0xa868a8, 0x100810);
	ball(v, 23.5f, 8, 7.4f, 0xe8a0c8, 0x702050, 0x380828, 0x100810);
	ball(v, 39.5f, 8, 7.4f, 0xffffff, 0xb0f0b0, 0x60b060, 0x081008);
	ball(v, 55.5f, 8, 7.4f, 0xc8ffb0, 0x389820, 0x105808, 0x081008);
	box(v, 0.3f, 16.3f, 15.7f, 31.7f, 1.6f, "#08082c");
	box_ramp(v, 1.2f, 17.2f, 14.8f, 30.8f, 1,
		 ramp(v, 0, 16, 16, 32, 0xb0c8ff, 0x3030b0, 0x8088e8));
	box(v, 16.3f, 16.3f, 31.7f, 31.7f, 1.6f, "#042018");
	box_ramp(v, 17.2f, 17.2f, 30.8f, 30.8f, 1,
		 ramp(v, 16, 16, 32, 32, 0xb0fff0, 0x108078, 0x50c8b0));
	ball(v, 39.5f, 24, 7.6f, 0xffb8a0, 0xd03820, 0x801008, 0x180402);
	ball(v, 51, 24, 2.8f, 0xffa090, 0xff4030, 0xe02818, 0x180402);
	add(v,
	    "<path d='M2 34.5 13 45.5M13 34.5 2 45.5' stroke='#500000' stroke-width='3.6' stroke-linecap='round'/><path d='M2 34.5 13 45.5M13 34.5 2 45.5' stroke='#ff1010' stroke-width='2.2' stroke-linecap='round'/>");
}

/*
 * The selector: a swept head and the small diamond that follows it. The game
 * plays the six frames in turn, so the diamond slides a little and back.
 */
static void draw_arrow(struct svg *v)
{
	static const float slide[6] = { 0, 0.5f, 1, 1.2f, 0.8f, 0.3f };

	begin(v, 1);
	for (int i = 0; i < 6; ++i) {
		float x = 32.0f * (i & 1), y = 11.0f + 21.2f * (float)(i / 2);
		float d = x + 1.2f + slide[i];
		int up = ramp(v, x + 10, y - 9, x + 31, y, 0xfff4e6, 0xf0cca4,
			      0xe2a56c);
		int down = ramp(v, x + 10, y + 9, x + 31, y, 0x8a4f26, 0xa86a38,
				0xc8854c);

		add(v,
		    "<path d='M%g %g %g %gH%gQ%g %g %g %gZ' fill='url(#g%d)'/>",
		    x + 10.5f, y - 8.6f, x + 30.5f, y, x + 16, x + 14.5f, y - 5,
		    x + 10.5f, y - 8.6f, up);
		add(v,
		    "<path d='M%g %g %g %gH%gQ%g %g %g %gZ' fill='url(#g%d)'/>",
		    x + 10.5f, y + 8.6f, x + 30.5f, y, x + 16, x + 14.5f, y + 5,
		    x + 10.5f, y + 8.6f, down);
		add(v,
		    "<path d='M%g %g %g %g %g %gQ%g %g %g %gQ%g %g %g %gZ' fill='none' stroke='#1c0f07' stroke-width='1' stroke-linejoin='round'/>",
		    x + 10.5f, y - 8.6f, x + 30.5f, y, x + 10.5f, y + 8.6f,
		    x + 14.5f, y + 5, x + 16, y, x + 14.5f, y - 5, x + 10.5f,
		    y - 8.6f);
		add(v, "<path d='M%g %g %g %g %g %gZ' fill='url(#g%d)'/>", d, y,
		    d + 4, y - 4, d + 11, y, up);
		add(v, "<path d='M%g %g %g %g %g %gZ' fill='url(#g%d)'/>", d, y,
		    d + 4, y + 4, d + 11, y, down);
		add(v,
		    "<path d='M%g %g %g %g %g %g %g %gZ' fill='none' stroke='#1c0f07' stroke-width='1' stroke-linejoin='round'/>",
		    d, y, d + 4, y - 4, d + 11, y, d + 4, y + 4);
	}
}

/* Four frames of a dash that moves along the tail, and two heads. */
static void draw_net(struct svg *v)
{
	static const float y[4] = { 6, 12, 18, 24 };
	static const float gap[4] = { 11, 8, 6, 9 };

	begin(v, 2);
	for (int i = 0; i < 4; ++i) {
		box(v, 4, y[i] - 1.3f, 16, y[i] + 1.3f, 0, "#101010");
		box(v, 4, y[i] - 0.8f, 16, y[i] + 0.8f, 0, "#e0e0e0");
		box(v, gap[i], y[i] - 0.8f, gap[i] + 1.6f, y[i] + 0.8f, 0,
		    "#707070");
	}
	for (int i = 0; i < 2; ++i) {
		float c = i ? 22 : 8;

		add(v,
		    "<path d='M18.6 %g 29.4 %g 18.6 %gZ' fill='#%s' stroke='#101010' stroke-width='.7' stroke-linejoin='round'/>",
		    c - 3.4f, c, c + 3.4f, i ? "a0a0a0" : "e0e0e0");
	}
}

/*
 * The parts of a sheet that have no drawing: x0, y0, x1, y1 in texels. There
 * the game's own art shows, enlarged.
 */
static int kept(enum sheet s, float x, float y)
{
	if (s == SHEET_BALLS)
		return y >= 31 && x < 40;
	return 0;
}

static int drawing(struct svg *v, enum sheet s, int square)
{
	switch (s) {
	case SHEET_BUTTON:
		draw_button(v, square);
		break;
	case SHEET_BALLS:
		draw_balls(v);
		break;
	case SHEET_MARKS:
		draw_marks(v);
		break;
	case SHEET_ARROW:
		draw_arrow(v);
		break;
	case SHEET_NET:
		draw_net(v);
		break;
	default:
		return 0;
	}
	add(v, "</g></svg>");
	return 1;
}

/* Lays the drawing over out, but for the parts the game's art keeps. */
static int compose(enum sheet s, int square, int amax, uint8_t *out, uint32_t w,
		   uint32_t n)
{
	static struct svg v;
	uint8_t *art;
	float k = (float)w / (float)n;

	if (!drawing(&v, s, square))
		return 1;
	art = skin_svg(v.s, (int)n);
	if (!art)
		return 0;
	for (uint32_t y = 0; y < n; ++y)
		for (uint32_t x = 0; x < n; ++x) {
			size_t i = (size_t)(y * n + x) * 4;

			if (kept(s, (float)x * k, (float)y * k))
				continue;
			art[i + 3] = (uint8_t)(art[i + 3] * amax / 255);
			memcpy(out + i, art + i, 4);
		}
	free(art);
	return 1;
}

/* Whether a sheet's drawing leaves nothing of the game's art. */
static int covered(enum sheet s)
{
	return s == SHEET_BUTTON || s == SHEET_MARKS || s == SHEET_ARROW ||
	       s == SHEET_NET;
}

/* Whether the mod draws all there is on a sheet itself. */
static int drawn(enum sheet s)
{
	return s == SHEET_SLOT || (s >= SHEET_LINE_H && s <= SHEET_LINE_BOX);
}

uint8_t *art_draw(enum sheet s, uint32_t w, uint32_t format, const uint8_t *px,
		  uint32_t pitch, int square, uint32_t *size)
{
	uint32_t n = w * (s == SHEET_PANEL ? SCALE / 2 : SCALE);
	uint8_t *in = NULL, *out = NULL;
	int amax;

	if (w > MAX_W || s >= SHEET_CHAT || drawn(s))
		return NULL;
	in = malloc((size_t)w * w * 4);
	out = malloc((size_t)n * n * 4);
	if (!in || !out || !decode(format, px, pitch, w, in))
		goto fail;
	if (!covered(s) && !whole(s, in, w, format == DXT1, out, n))
		goto fail;
	amax = max_alpha(in, w);
	if (s == SHEET_ARROW) /* the game's is a little clear */
		amax = ALPHA_FULL;
	if (!compose(s, square, amax, out, w, n))
		goto fail;
	for (size_t i = 0; i < (size_t)n * n * 4; i += 4) {
		uint8_t r = out[i];

		out[i] = out[i + 2];
		out[i + 2] = r;
	}
	free(in);
	*size = n;
	return out;
fail:
	free(in);
	free(out);
	return NULL;
}
