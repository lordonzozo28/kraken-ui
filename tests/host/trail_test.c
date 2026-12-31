/* The way a follower walks (mods/multibox/src/trail.c). */
#include <math.h>
#include <stdio.h>

#include "../../mods/multibox/src/trail.h"

static int g_fail;

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "trail_test: %s\n", what);
		g_fail = 1;
	}
}

/*
 * Walks from 0, 0 to the trail's end. Returns the farthest it got from the
 * corner's two sides: along x to 20, 0, then along y to 20, 20.
 */
static float walk(struct trail *t, float step, float *x, float *y)
{
	float dx, dy, off = 0;
	int n = 0;

	while (trail_next(t, *x, *y, &dx, &dy) && ++n < 10000) {
		*x += dx * step;
		*y += dy * step;
		off = fmaxf(off, fminf(fabsf(*y), fabsf(*x - 20)));
	}
	need(n < 10000, "it never arrived");
	return off;
}

int main(void)
{
	static struct trail t;
	float x, y, dx, dy;

	need(!trail_next(&t, 0, 0, &dx, &dy), "an empty trail has a way");
	for (int fps = 10; fps <= 240; fps *= 2) {
		trail_clear(&t);
		for (int i = 0; i <= 200; ++i)
			trail_add(&t, (float)i / 10, 0);
		for (int i = 0; i <= 200; ++i)
			trail_add(&t, 20, (float)i / 10);
		x = y = 0;
		need(walk(&t, 10.0f / (float)fps, &x, &y) < 1.1f,
		     "it cut the corner");
		need(hypotf(x - 20, y - 20) < 2.5f, "it stopped short");
		need(t.dx == 0 && t.dy == 1, "the last heading");
	}

	/* a follower far behind: the oldest points go, not the newest */
	trail_clear(&t);
	for (int i = 0; i < 2 * TRAIL_POINTS; ++i)
		trail_add(&t, (float)i, 0);
	need(t.n == TRAIL_POINTS, "a full trail");
	x = TRAIL_POINTS;
	y = 0;
	while (trail_next(&t, x, y, &dx, &dy))
		x += dx;
	need(x >= 2 * TRAIL_POINTS - 2.5f, "the end of a full trail");

	/* only the newest points stay */
	trail_clear(&t);
	for (int i = 0; i < 50; ++i)
		trail_add(&t, (float)i, 0);
	trail_trim(&t, 100);
	need(t.n == 50, "a short trail was cut");
	trail_trim(&t, 5);
	need(t.n == 5 && t.x[t.first] == 45, "the wrong points went");

	/* reached or skipped, the walker's heading stays */
	trail_add(&t, 49, 5);
	trail_skip(&t);
	need(!t.n && t.dx == 0 && t.dy == 1, "the heading was lost");

	/* a warp starts anew */
	trail_add(&t, -500, 300);
	need(t.n == 1 && t.dx == 0 && t.dy == 0, "a warp left a trail");

	/* back over a point it passes again at once */
	trail_clear(&t);
	for (int i = 0; i < 40; ++i)
		trail_add(&t, (float)(i % 2) * 1.5f, 0);
	need(!trail_next(&t, 0.75f, 0, &dx, &dy) || dx == dx,
	     "a direction that is no number");
	if (!g_fail)
		printf("trail_test: ok\n");
	return g_fail;
}
