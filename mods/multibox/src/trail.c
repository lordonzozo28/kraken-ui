#include "trail.h"

#include <math.h>
#include <string.h>

#define SPACING 1.0f
#define REACHED 1.0f
/* Farther than this in one step is a warp, not a walk. */
#define WARP 30.0f
/* How far along the trail to look for a point already reached. */
#define AHEAD 8

static int at(const struct trail *t, int i)
{
	return (t->first + i) % TRAIL_POINTS;
}

void trail_clear(struct trail *t)
{
	memset(t, 0, sizeof(*t));
}

void trail_skip(struct trail *t)
{
	t->n = 0;
}

void trail_trim(struct trail *t, int n)
{
	if (t->n <= n)
		return;
	t->first = at(t, t->n - n);
	t->n = n;
}

void trail_add(struct trail *t, float x, float y)
{
	int i;

	if (t->started) {
		float dx = x - t->last_x, dy = y - t->last_y;
		float d = hypotf(dx, dy);

		if (d < SPACING)
			return;
		if (d > WARP) {
			trail_clear(t);
		} else {
			t->dx = dx / d;
			t->dy = dy / d;
		}
	}
	if (t->n == TRAIL_POINTS) {
		t->first = at(t, 1);
		t->n--;
	}
	t->started = 1;
	t->last_x = x;
	t->last_y = y;
	i = at(t, t->n++);
	t->x[i] = x;
	t->y[i] = y;
}

int trail_next(struct trail *t, float x, float y, float *dx, float *dy)
{
	int look = t->n < AHEAD ? t->n : AHEAD, i;
	float d;

	for (i = look - 1; i >= 0; --i)
		if (hypotf(t->x[at(t, i)] - x, t->y[at(t, i)] - y) < REACHED)
			break;
	t->first = at(t, i + 1);
	t->n -= i + 1;
	if (!t->n)
		return 0;
	*dx = t->x[t->first] - x;
	*dy = t->y[t->first] - y;
	d = hypotf(*dx, *dy);
	if (d > 0) {
		*dx /= d;
		*dy /= d;
	}
	return 1;
}
