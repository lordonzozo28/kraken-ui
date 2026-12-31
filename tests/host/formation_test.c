/* Where followers walk in a formation (mods/multibox/src/formation.c). */
#include <math.h>
#include <stdio.h>

#include "../../mods/multibox/src/formation.h"

#define FOLLOWERS 5
#define SPEED 5.0f

static int g_fail;

static void need(int ok, const char *what, int formation, int slot)
{
	if (!ok) {
		fprintf(stderr, "formation_test: %s (%d, %d)\n", what,
			formation, slot);
		g_fail = 1;
	}
}

/* No two share a place, nor the leader's. */
static void places(int formation)
{
	float x[17] = { 0 }, y[17] = { 0 };

	for (int i = 1; i < 17; ++i) {
		need(formation_place(formation, i - 1, &x[i], &y[i]),
		     "no place", formation, i - 1);
		for (int k = 0; k < i; ++k)
			need(hypotf(x[i] - x[k], y[i] - y[k]) >= 1,
			     "two in one place", formation, i - 1);
	}
}

/*
 * The leader walks north for ten seconds, then stands. Each follower ends
 * near its place, and starts and stops only a few times on the way.
 */
static void walk(int formation, int slot, int fps)
{
	float across, back, x = 3, y = -6, ly = 0, dx, dy, dt = 1.0f / fps;
	int running = 0, turns = 0;

	formation_place(formation, slot, &across, &back);
	for (int i = 0; i < 20 * fps; ++i) {
		int moving = i < 10 * fps, was = running;

		if (moving)
			ly += SPEED * dt;
		running = formation_step(across * 2 - x, ly - back * 2 - y, 0,
					 1, moving, running, &dx, &dy);
		turns += running != was;
		if (running) {
			x += dx * SPEED * dt;
			y += dy * SPEED * dt;
		}
	}
	need(hypotf(across * 2 - x, ly - back * 2 - y) < 1, "not in its place",
	     formation, slot);
	need(turns < 12, "it stops and starts", formation, slot);
}

int main(void)
{
	float across, back;

	need(!formation_place(FORMATION_BEHIND, 0, &across, &back) &&
		     !formation_place(FORMATION_LINE, 0, &across, &back),
	     "a fixed place behind the leader", 0, 0);
	formation_place(FORMATION_TRIANGLE, 4, &across, &back);
	need(across == 0 && back > 0, "none straight behind",
	     FORMATION_TRIANGLE, 4);
	for (int f = FORMATION_TRIANGLE; f <= FORMATION_ROWS; ++f) {
		places(f);
		for (int i = 0; i < FOLLOWERS; ++i)
			for (int fps = 30; fps <= 240; fps *= 2)
				walk(f, i, fps);
	}
	if (!g_fail)
		printf("formation_test: ok\n");
	return g_fail;
}
