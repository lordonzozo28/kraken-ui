/*
 * The way a character walked, as points on the ground about a yalm apart.
 * Whoever follows takes the same way round corners, not a straight line
 * into a wall.
 */
#ifndef MULTIBOX_TRAIL_H
#define MULTIBOX_TRAIL_H

#define TRAIL_POINTS 512

struct trail {
	float x[TRAIL_POINTS], y[TRAIL_POINTS]; /* a ring, oldest at first */
	int first, n;
	int started;
	float last_x, last_y; /* the newest point, reached or not */
	float dx, dy; /* where the walker last headed, of length 1, or 0, 0 */
};

void trail_clear(struct trail *t);
/* Drops the points, but keeps the heading. */
void trail_skip(struct trail *t);
/* Keeps only the newest n points. */
void trail_trim(struct trail *t, int n);
/* The walker is at x, y. */
void trail_add(struct trail *t, float x, float y);
/*
 * The direction to go for someone at x, y, of length 1. Points already
 * reached go. Returns 0 at the end of the trail.
 */
int trail_next(struct trail *t, float x, float y, float *dx, float *dy);

#endif
