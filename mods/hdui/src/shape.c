/*
 * Buttons. The game draws one as a left and a right piece, some with a middle
 * between. They are joined here and drawn as one shape, made at the size it
 * shows at.
 */
#include "draw.h"

#include <math.h>
#include <stdlib.h>

#define RGB 0xffffffu
#define TINT_SHADOW 0x010101u
#define TINT_BUTTON 0x616180u
#define TINT_PICKED 0x613c20u

enum { MARGIN = 4 }; /* room for the shadow, in pixels */

struct look {
	uint32_t top, bottom, edge;
};

static const struct look PLAIN = { 0x7577bc, 0x505298, 0x34366a };
static const struct look PICKED = { 0x99612f, 0x5c3616, 0x3a200c };

static struct {
	int open, square;
	uint32_t argb;
	float x0, x1, y0, y1; /* pixels */
	float left, right, top; /* the pieces so far, in units */
	int ends; /* 1 has its left end, 2 its right */
	struct place at;
} g_btn;
static float g_last[4]; /* the button drawn last: x0, y0, x1, y1 */

static float mix(uint32_t a, uint32_t b, int shift, float t)
{
	float p = (float)(a >> shift & 0xff), q = (float)(b >> shift & 0xff);

	return p + (q - p) * t;
}

static float clamp01(float v)
{
	return v < 0 ? 0 : v > 1 ? 1 : v;
}

float outside(float x, float y, float w, float h, float r)
{
	float dx = fabsf(x - w / 2) - w / 2 + r;
	float dy = fabsf(y - h / 2) - h / 2 + r;

	return hypotf(fmaxf(dx, 0), fmaxf(dy, 0)) + fminf(fmaxf(dx, dy), 0) - r;
}

static const struct sprite *shape(int w, int h, int square,
				  const struct look *c)
{
	const uint64_t key = 1ull << 63 | (uint64_t)w << 32 |
			     (uint64_t)h << 16 | (uint64_t)square << 1 |
			     (c == &PICKED);
	const struct sprite *old = sprite_find(key);
	struct sprite s = { .w = w + 2 * MARGIN,
			    .h = h + 2 * MARGIN,
			    .left = -MARGIN,
			    .top = -MARGIN };
	const float r = square ? (float)h * 0.19f : (float)h / 2;
	uint8_t *px, *o;

	if (old)
		return old;
	px = o = malloc((size_t)s.w * (size_t)s.h * 4);
	if (!px)
		return NULL;
	for (int j = 0; j < s.h; ++j)
		for (int i = 0; i < s.w; ++i, o += 4) {
			float x = (float)(i - MARGIN) + 0.5f;
			float y = (float)(j - MARGIN) + 0.5f;
			float d = outside(x, y, (float)w, (float)h, r);
			float in = clamp01(0.5f - d);
			float body = clamp01(-0.6f - d);
			float shine = clamp01(1 - fabsf(d + 2.1f)) *
				      clamp01(1 - y / ((float)h * 0.4f));
			float low = outside(x, y - 1.5f, (float)w, (float)h, r);
			float dark = 0.4f * clamp01(0.7f - low / 3);
			float a = in + dark * (1 - in);

			for (int k = 0; k < 3; ++k) {
				float v = mix(c->top, c->bottom, k * 8,
					      clamp01(y / (float)h));

				v += (255 - v) * 0.22f * shine;
				v = v * body +
				    (float)(c->edge >> k * 8 & 0xff) *
					    (1 - body);
				o[k] = (uint8_t)(a > 0 ? v * in / a + 0.5f : 0);
			}
			o[3] = (uint8_t)(a * 255 + 0.5f);
		}
	old = sprite_add(key, &s, px);
	free(px);
	return old;
}

void button_end(void)
{
	const struct look *c = (g_btn.argb & RGB) == TINT_PICKED ? &PICKED :
								   &PLAIN;
	const struct sprite *s;
	uint32_t a = g_btn.argb >> 24;
	float x = roundf(g_btn.x0), y = roundf(g_btn.y0);

	if (!g_btn.open)
		return;
	g_btn.open = 0;
	s = shape((int)(roundf(g_btn.x1) - x), (int)(roundf(g_btn.y1) - y),
		  g_btn.square, c);
	if (!s)
		return;
	a = a >= 0x80 ? 255 : a * 2;
	hold(s, &g_btn.at, x, y, a << 24 | RGB, D3D8_SKIN_OVER);
	g_last[0] = x;
	g_last[1] = y;
	g_last[2] = roundf(g_btn.x1);
	g_last[3] = roundf(g_btn.y1);
}

int on_button(float x, float y, float *middle)
{
	*middle = (g_last[1] + g_last[3]) / 2;
	return x > g_last[0] && x < g_last[2] && y > g_last[1] && y < g_last[3];
}

int button_quad(const struct d3d8_skin_quad *q, int square)
{
	const uint32_t tint = q->argb[0] & RGB;
	const int row = (int)(q->v[0] + 0.5f) / 16;
	const float k = (q->x[1] - q->x[0]) / (q->u[1] - q->u[0]);
	const float ky = (q->y[2] - q->y[0]) / (q->v[2] - q->v[0]);
	float x0 = q->x[0], x1 = q->x[1];
	int ends = 0;

	/* The shape has its own shadow. */
	if (tint == TINT_SHADOW)
		return D3D8_SKIN_DROP;
	if (tint != TINT_BUTTON && tint != TINT_PICKED)
		return 0;
	/* The body starts and ends a little inside the end pieces. */
	if (row != 1 && q->u[0] < 17) {
		x0 += 0.4f * k;
		ends |= 1;
	}
	if (row != 0 && (row != 1 || q->u[1] > 39)) {
		x1 -= 0.6f * k;
		ends |= 2;
	}
	x0 = (x0 + 0.5f) * q->sx;
	x1 = (x1 + 0.5f) * q->sx;
	if (g_btn.open && !(g_btn.ends & ends) && g_btn.argb == q->argb[0] &&
	    fabsf(g_btn.top - q->y[0]) < 0.6f &&
	    fabsf(g_btn.right - q->x[0]) < 0.6f) {
		g_btn.x1 = x1;
		g_btn.right = q->x[1];
	} else if (g_btn.open && !(g_btn.ends & ends) &&
		   g_btn.argb == q->argb[0] &&
		   fabsf(g_btn.top - q->y[0]) < 0.6f &&
		   fabsf(g_btn.left - q->x[1]) < 0.6f) {
		g_btn.x0 = x0;
		g_btn.left = q->x[0];
	} else {
		button_end();
		g_btn.open = 1;
		g_btn.square = square;
		g_btn.argb = q->argb[0];
		g_btn.ends = 0;
		g_btn.x0 = x0;
		g_btn.x1 = x1;
		g_btn.y0 = (q->y[0] + 0.8f * ky + 0.5f) * q->sy;
		g_btn.y1 = (q->y[0] + 14.4f * ky + 0.5f) * q->sy;
		g_btn.left = q->x[0];
		g_btn.right = q->x[1];
		g_btn.top = q->y[0];
		g_btn.at = (struct place){ q->sx, q->sy, q->z, q->rhw };
	}
	g_btn.ends |= ends;
	if (g_btn.ends == 3)
		button_end();
	return D3D8_SKIN_LATER;
}
