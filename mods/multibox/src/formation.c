#include "formation.h"

#include <math.h>

#define REAR 4 /* the triangle's one straight behind the leader */
#define NEAR 0.4f
#define SLACK 1.0f /* standing, how far off a place is still fine */
#define LEAD 1.5f /* how far ahead of a moving place to aim */

int formation_place(int formation, int slot, float *across, float *back)
{
	static const float COLUMN[] = { 0, -1, 1 };
	int side = slot % 2 ? 1 : -1;

	switch (formation) {
	case FORMATION_TRIANGLE:
		if (slot == REAR) {
			*across = 0;
			*back = 1;
			return 1;
		}
		if (slot > REAR) {
			slot--;
			side = -side;
		}
		*back = (float)(slot / 2 + 1);
		*across = *back * (float)side;
		return 1;
	case FORMATION_ROWS:
		if (slot < 2) {
			*across = (float)side;
			*back = 0;
			return 1;
		}
		*across = COLUMN[(slot - 2) % 3];
		*back = (float)((slot - 2) / 3 + 1);
		return 1;
	default:
		return 0;
	}
}

int formation_step(float dx, float dy, float hx, float hy, int moving,
		   int running, float *out_x, float *out_y)
{
	float d = hypotf(dx, dy);

	if (moving) {
		/* Ahead of its place: let the place catch up. */
		if (dx * hx + dy * hy < -NEAR && d < 2 * LEAD)
			return 0;
		dx += hx * LEAD;
		dy += hy * LEAD;
	} else if (d < (running ? NEAR : SLACK)) {
		return 0;
	}
	d = hypotf(dx, dy);
	if (!(d > 0))
		return 0;
	*out_x = dx / d;
	*out_y = dy / d;
	return 1;
}
