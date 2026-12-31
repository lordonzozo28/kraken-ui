/*
 * Where each follower walks. In a line it is behind the one before it, and
 * in the shapes at a place beside or behind the leader.
 */
#ifndef MULTIBOX_FORMATION_H
#define MULTIBOX_FORMATION_H

enum formation {
	FORMATION_BEHIND, /* all behind the leader */
	FORMATION_LINE,
	FORMATION_TRIANGLE,
	FORMATION_ROWS,
	FORMATION_COUNT,
};

/*
 * A follower's place in steps: across to the leader's right, and back.
 * slot is 0 for the first follower. Returns 0 where the formation has no
 * fixed places.
 */
int formation_place(int formation, int slot, float *across, float *back);

/*
 * How to walk, of length 1, for someone (dx, dy) away from a place that
 * goes toward (hx, hy) while moving. running is whether they walk already.
 * Returns 0 to stand.
 */
int formation_step(float dx, float dy, float hx, float hy, int moving,
		   int running, float *out_x, float *out_y);

#endif
