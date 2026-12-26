/* fu_matte_stick.h - (matte) a stick drawn as layers that slide over each
 * other, so it reads as a cap on a stem in its well (header only, no SDL).
 *
 * The well is in the plate. From the well's floor up: the cap's shadow, the
 * rubber boot and the stem's rings, the cap's skirt, the cap, its sheen. Each
 * layer moves a share of the cap's travel, the lower ones less.
 */
#pragma once
#include <math.h>

enum {
	FM_SL_SHADOW,
	FM_SL_NECK,
	FM_SL_CAP,
	FM_SL_GLOSS,
};
#define FM_SL_MAX 9

/* shares of the well's radius */
#define FM_SL_TRAVEL 0.30f /* the cap's centre at full tilt */
#define FM_SL_CAP_R 0.773f
#define FM_SL_SQUASH 0.08f /* the cap seen edge on, at full tilt */

typedef struct {
	int what; /* FM_SL_* */
	float x, y, hw, hh, a;
} FmStickLayer;

/* The layers for a stick in a well of radius r at cx, cy, tilted nx, ny
 * (each -1..1, no longer than 1 together). Bottom layer first. */
static inline int fm_stick_layers(float cx, float cy, float r, float nx,
				  float ny, FmStickLayer *o)
{
	static const float RING[4] = { 0.56f, 0.47f, 0.42f, 0.38f };
	float tx = nx * FM_SL_TRAVEL * r, ty = ny * FM_SL_TRAVEL * r;
	float cap = FM_SL_CAP_R * r;
	int n = 0;

	o[n++] = (FmStickLayer){ FM_SL_SHADOW, cx + tx * 0.8f + 0.05f * r,
				 cy + ty * 0.8f + 0.09f * r, 0.90f * r,
				 0.90f * r, 0.9f };
	for (int k = 0; k < 4; ++k)
		o[n++] = (FmStickLayer){ FM_SL_NECK, cx + tx * 0.25f * k,
					 cy + ty * 0.25f * k, RING[k] * r,
					 RING[k] * r, 1.0f };
	o[n++] = (FmStickLayer){ FM_SL_NECK, cx + tx * 0.9f, cy + ty * 0.9f,
				 0.70f * r, 0.70f * r, 1.0f };
	o[n++] = (FmStickLayer){ FM_SL_CAP, cx + tx, cy + ty,
				 cap * (1.0f - FM_SL_SQUASH * nx * nx),
				 cap * (1.0f - FM_SL_SQUASH * ny * ny), 1.0f };
	o[n++] = (FmStickLayer){ FM_SL_GLOSS,
				 cx + tx - (0.20f + 0.12f * nx) * r,
				 cy + ty - (0.24f + 0.12f * ny) * r, 0.46f * r,
				 0.46f * r, 1.0f };
	return n;
}

/* The cap's tilt as drawn. Under a thumb it is the thumb's, at once. Let go,
 * it springs back to the middle with a small overshoot. */
typedef struct {
	float x, y, vx, vy;
} FmSpring;

#define FM_SPRING_HZ 8.0f
#define FM_SPRING_DAMP 0.55f

static inline void fm_spring_step(FmSpring *s, float tx, float ty, int held,
				  float dt)
{
	if (held) {
		s->x = tx, s->y = ty, s->vx = s->vy = 0.0f;
		return;
	}
	if (dt > 0.1f)
		dt = 0.1f;
	const float w = 6.2831853f * FM_SPRING_HZ;
	while (dt > 0.0f) {
		float h = dt > 0.004f ? 0.004f : dt;
		s->vx += (-w * w * s->x - 2.0f * FM_SPRING_DAMP * w * s->vx) * h;
		s->vy += (-w * w * s->y - 2.0f * FM_SPRING_DAMP * w * s->vy) * h;
		s->x += s->vx * h, s->y += s->vy * h;
		dt -= h;
	}
	if (fabsf(s->x) + fabsf(s->y) < 0.002f &&
	    fabsf(s->vx) + fabsf(s->vy) < 0.05f)
		s->x = s->y = s->vx = s->vy = 0.0f;
}
