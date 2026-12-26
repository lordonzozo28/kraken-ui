/*
 * (matte) The matte black pad turned: the strip along the foot of a landscape screen (fu_strip.h's layout) as one
 * picture, made from the same painting as the upright pad. The body is the painting's plain plastic; the band sits in
 * the painting's screen (its bezel and glass, nine-sliced to the band's place); the D-pad, Utility, Type and the mode
 * switch are square rubber keys; the stick's well is the painting's own. What moves (the gems, the stick's cap, the
 * names) is drawn over it by touch.c.
 *
 * Pure: pixels in, pixels out (RGBA, straight alpha), so the Mac's test renders the very picture the phone shows.
 */
#pragma once
#include <math.h>
#include <string.h>
#include "fu_matte.h"

typedef struct {
	const unsigned char *px;
	int w, h;
} FmPic;

enum {
	FM_SP_GLASS = 1, /* the band's screen: bezel and glass */
	FM_SP_KEY, /* a blank rubber key */
	FM_SP_KEY_UP,
	FM_SP_KEY_DOWN,
	FM_SP_KEY_LEFT,
	FM_SP_KEY_RIGHT,
	FM_SP_WELL, /* the stick's well (a square place) */
};
typedef struct {
	int kind;
	float x, y, w, h; /* the picture's pixels */
} FmStripPart;

/* the painting's screen, bezel and all, to its bezel's outer edge (plate units), and its corner's size */
#define FM_GL_X0 45.0f
#define FM_GL_Y0 15.0f
#define FM_GL_X1 1491.0f
#define FM_GL_Y1 507.0f
#define FM_GL_C 110.0f
#define FM_GL_CORNER_K 0.24f /* the corner on the strip: this share of the band's height */
/* the painting's left well (centre FM_STICK_LX, FM_STICK_Y, radius FM_WELL_R): its outer part feathered */
#define FM_WELL_FEATHER 10.0f
#define FM_SP_ARROW_K 0.30f /* an arrow's half-size over its key's */

static inline float fm_sp_clamp(float v, float a, float b)
{
	return v < a ? a : v > b ? b : v;
}

/* src (premultiplied on the fly, bilinear) from its rect s onto out's rect d, turned rot quarter turns clockwise,
 * times mask(u, v) when given (u, v 0..1 across d) */
static inline void fm_sp_blit(unsigned char *out, int W, int H, FmPic src, float sx0, float sy0, float sx1, float sy1,
			      float dx0, float dy0, float dx1, float dy1, int rot, float (*mask)(float, float, float),
			      float mk)
{
	if (!src.px || dx1 <= dx0 || dy1 <= dy0)
		return;
	int x0 = (int)floorf(dx0), y0 = (int)floorf(dy0), x1 = (int)ceilf(dx1), y1 = (int)ceilf(dy1);
	if (x0 < 0)
		x0 = 0;
	if (y0 < 0)
		y0 = 0;
	if (x1 > W)
		x1 = W;
	if (y1 > H)
		y1 = H;
	for (int y = y0; y < y1; ++y)
		for (int x = x0; x < x1; ++x) {
			float u = ((float)x + 0.5f - dx0) / (dx1 - dx0), v = ((float)y + 0.5f - dy0) / (dy1 - dy0);
			if (u < 0.0f || u > 1.0f || v < 0.0f || v > 1.0f)
				continue;
			float m = mask ? mask(u, v, mk) : 1.0f;
			if (m <= 0.0f)
				continue;
			float ru = u, rv = v;
			for (int q = 0; q < (rot & 3); ++q) { /* a quarter turn clockwise: where this pixel came from */
				float t = ru;
				ru = rv, rv = 1.0f - t;
			}
			float fx = sx0 + ru * (sx1 - sx0) - 0.5f, fy = sy0 + rv * (sy1 - sy0) - 0.5f;
			fx = fm_sp_clamp(fx, 0.0f, (float)src.w - 1.0f), fy = fm_sp_clamp(fy, 0.0f, (float)src.h - 1.0f);
			int ix = (int)fx, iy = (int)fy, jx = ix + 1 < src.w ? ix + 1 : ix, jy = iy + 1 < src.h ? iy + 1 : iy;
			float ax = fx - (float)ix, ay = fy - (float)iy;
			const unsigned char *p[4] = { src.px + ((size_t)iy * src.w + ix) * 4, src.px + ((size_t)iy * src.w + jx) * 4,
						      src.px + ((size_t)jy * src.w + ix) * 4,
						      src.px + ((size_t)jy * src.w + jx) * 4 };
			float wt[4] = { (1 - ax) * (1 - ay), ax * (1 - ay), (1 - ax) * ay, ax * ay }, c[4] = { 0, 0, 0, 0 };
			for (int k = 0; k < 4; ++k) {
				float a = (float)p[k][3] / 255.0f * wt[k];
				c[0] += (float)p[k][0] * a, c[1] += (float)p[k][1] * a, c[2] += (float)p[k][2] * a, c[3] += a;
			}
			float a = c[3] * m;
			if (a <= 0.0f)
				continue;
			unsigned char *o = out + ((size_t)y * W + x) * 4;
			for (int k = 0; k < 3; ++k) {
				float v2 = c[k] * m + (float)o[k] * (1.0f - a);
				o[k] = (unsigned char)fm_sp_clamp(v2 + 0.5f, 0.0f, 255.0f);
			}
			o[3] = 255;
		}
}

/* a round mask: whole inside, feathered over the last mk of the radius */
static inline float fm_sp_round(float u, float v, float mk)
{
	float r = sqrtf((u - 0.5f) * (u - 0.5f) + (v - 0.5f) * (v - 0.5f)) * 2.0f;
	return fm_sp_clamp((1.0f - r) / mk, 0.0f, 1.0f);
}

/* an arrow pointing up on a key: a soft grey triangle (the painting's D-pad's), drawn straight into the picture */
static inline void fm_sp_arrow(unsigned char *out, int W, int H, float cx, float cy, float r, int rot)
{
	int x0 = (int)floorf(cx - r - 1), y0 = (int)floorf(cy - r - 1), x1 = (int)ceilf(cx + r + 1), y1 = (int)ceilf(cy + r + 1);
	for (int y = y0 < 0 ? 0 : y0; y < y1 && y < H; ++y)
		for (int x = x0 < 0 ? 0 : x0; x < x1 && x < W; ++x) {
			float u = ((float)x + 0.5f - cx) / r, v = ((float)y + 0.5f - cy) / r;
			for (int q = 0; q < (rot & 3); ++q) {
				float t = u;
				u = v, v = -t;
			}
			/* the triangle (0, -0.8) (-0.85, 0.65) (0.85, 0.65): inside by its three edges, a pixel's feather */
			float e0 = v - 0.65f, /* under the base */
			      k = 1.45f / 0.85f, e1 = (-0.8f + k * fabsf(u)) - v, /* above the slanted sides */
			      dist = fmaxf(e0, e1 / sqrtf(1.0f + k * k)) * r;
			float a = fm_sp_clamp(0.5f - dist, 0.0f, 1.0f) * 0.82f;
			if (a <= 0.0f)
				continue;
			unsigned char *o = out + ((size_t)y * W + x) * 4;
			for (int c = 0; c < 3; ++c)
				o[c] = (unsigned char)((float)o[c] * (1.0f - a) + 196.0f * a + 0.5f);
		}
}

/* the strip's picture, W x H pixels: out (W * H * 4). plate: the painting (panel_bg, any size: FM_W x FM_H units);
 * bg: the plain body plastic, tiled mirrored at its own size; key: the square rubber key. */
static inline void fm_strip_compose(unsigned char *out, int W, int H, const FmStripPart *p, int n, FmPic plate, FmPic bg,
				    FmPic key)
{
	for (int y = 0; y < H; ++y) /* the body */
		for (int x = 0; x < W; ++x) {
			unsigned char *o = out + ((size_t)y * W + x) * 4;
			if (bg.px && bg.w > 0 && bg.h > 0) {
				int tx = x % (2 * bg.w), ty = y % (2 * bg.h);
				if (tx >= bg.w)
					tx = 2 * bg.w - 1 - tx;
				if (ty >= bg.h)
					ty = 2 * bg.h - 1 - ty;
				memcpy(o, bg.px + ((size_t)ty * bg.w + tx) * 4, 4);
			} else
				o[0] = o[1] = o[2] = 44;
			o[3] = 255;
		}
	/* its top edge: a fine light line where the body's face turns, a short shadow under the picture above */
	for (int y = 0; y < H && y < 14; ++y) {
		float add = y < 2 ? 26.0f : y < 4 ? 10.0f : -(14.0f - (float)y) * 0.5f;
		for (int x = 0; x < W; ++x) {
			unsigned char *o = out + ((size_t)y * W + x) * 4;
			for (int c = 0; c < 3; ++c)
				o[c] = (unsigned char)fm_sp_clamp((float)o[c] + add, 0.0f, 255.0f);
		}
	}
	const float k = plate.px ? (float)plate.w / FM_W : 1.0f; /* the painting's pixels a plate unit */
	for (int i = 0; i < n; ++i) {
		const FmStripPart *q = &p[i];
		if (q->kind == FM_SP_GLASS && plate.px) {
			float c = floorf(fminf(q->h * FM_GL_CORNER_K, fminf(q->w, q->h) * 0.5f));
			const float sx[4] = { FM_GL_X0 * k, (FM_GL_X0 + FM_GL_C) * k, (FM_GL_X1 - FM_GL_C) * k, FM_GL_X1 * k },
				    sy[4] = { FM_GL_Y0 * k, (FM_GL_Y0 + FM_GL_C) * k, (FM_GL_Y1 - FM_GL_C) * k, FM_GL_Y1 * k },
				    dx[4] = { q->x, q->x + c, q->x + q->w - c, q->x + q->w },
				    dy[4] = { q->y, q->y + c, q->y + q->h - c, q->y + q->h };
			for (int r = 0; r < 3; ++r)
				for (int col = 0; col < 3; ++col)
					fm_sp_blit(out, W, H, plate, sx[col], sy[r], sx[col + 1], sy[r + 1], dx[col], dy[r],
						   dx[col + 1], dy[r + 1], 0, NULL, 0.0f);
		} else if (q->kind >= FM_SP_KEY && q->kind <= FM_SP_KEY_RIGHT) {
			fm_sp_blit(out, W, H, key, 0, 0, (float)key.w, (float)key.h, q->x, q->y, q->x + q->w, q->y + q->h, 0, NULL,
				   0.0f);
			if (q->kind != FM_SP_KEY) {
				static const int ROT[4] = { 0, 2, 3, 1 }; /* up, down, left, right */
				fm_sp_arrow(out, W, H, q->x + q->w * 0.5f, q->y + q->h * 0.5f, fminf(q->w, q->h) * 0.5f * FM_SP_ARROW_K,
					    ROT[q->kind - FM_SP_KEY_UP]);
			}
		} else if (q->kind == FM_SP_WELL && plate.px)
			fm_sp_blit(out, W, H, plate, (FM_STICK_LX - FM_WELL_R) * k, (FM_STICK_Y - FM_WELL_R) * k,
				   (FM_STICK_LX + FM_WELL_R) * k, (FM_STICK_Y + FM_WELL_R) * k, q->x, q->y, q->x + q->w,
				   q->y + q->h, 0, fm_sp_round, FM_WELL_FEATHER / FM_WELL_R);
	}
}

/* The strip's parts from its layout (fu_strip.h's FuStrip, points) at d pixels a point; the picture's top is the
 * strip's top. out: room for 12. Returns their number. well_r (or NULL): the well's half-size, points. */
#ifdef FM_STRIP_WITH_LAYOUT /* (set by a file that has included fu_strip.h) */
static inline int fm_strip_parts(const FuStrip *s, float d, int kraken, FmStripPart *out, float *well_r)
{
	int n = 0;
	const float t = s->top;
#define FM_SP_R(kind_, r_) out[n++] = (FmStripPart){ (kind_), (r_).x * d, ((r_).y - t) * d, (r_).w * d, (r_).h * d }
	out[n++] = (FmStripPart){ FM_SP_GLASS, s->band.x * d, (s->band.y - t) * d, s->band.w * d, s->band.h * d };
	float wr = fminf(s->stick.w, s->stick.h) * 0.5f;
	out[n++] = (FmStripPart){ FM_SP_WELL, (s->stick.x + s->stick.w * 0.5f - wr) * d,
				  (s->stick.y + s->stick.h * 0.5f - wr - t) * d, 2.0f * wr * d, 2.0f * wr * d };
	if (well_r)
		*well_r = wr;
	for (int i = 0; i < 4; ++i)
		FM_SP_R(FM_SP_KEY_UP + i, s->dpad[i]);
	FM_SP_R(FM_SP_KEY, s->util);
	FM_SP_R(FM_SP_KEY, s->type);
	if (kraken)
		FM_SP_R(FM_SP_KEY, s->fullui);
#undef FM_SP_R
	return n;
}
#endif
