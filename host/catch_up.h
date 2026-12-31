/*
 * The Wii's step after a long frame. The world is owed the frame's time. Paid
 * at once, it throws the character and the camera forward, which the player
 * sees as rubberbanding. So a step is at most half again the usual one, and
 * the rest follows over the next frames. FFXI_CATCHUP=0: all at once.
 */
#pragma once

#define CATCH_UP_OWED 30.0 /* sixtieths: more than this is let go */

/*
 * One frame's step, in sixtieths. median is the usual frame's length, *owed
 * the time the world is behind the clock, this frame's included.
 */
static inline double catch_up_step(double median, double *owed)
{
	double most = median * 1.5, dt;

	if (most < 3.0)
		most = 3.0;
	if (*owed > CATCH_UP_OWED)
		*owed = CATCH_UP_OWED;
	dt = median + (*owed - median) * 0.15;
	if (dt > most)
		dt = most;
	if (dt < median * 0.75)
		dt = median * 0.75;
	*owed -= dt;
	return dt;
}
