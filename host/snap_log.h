/*
 * [snap] lines: the player's place moved further in one frame than running
 * takes it, which the player sees as rubberbanding. A line has how far and
 * which way against the run so far, the frame's time, the longest frame of the
 * second before, and how long ago the server last set the place (WPOS, 0x05B
 * and 0x065). FFXI_SNAPLOG=0 off. Included by frame.c alone.
 */
#pragma once
#include <math.h>

#include "svc/packets.h"

#define SNAP_SPEED 6.5f /* yalms a second: a run is 5 */
#define SNAP_SLACK 0.4f
#define SNAP_LINES 200u

static uint32_t snap_ago(uint16_t id, uint64_t now_ms)
{
	uint64_t when = 0;
	uint8_t b[4];

	if (!xi_packet_last(0, id, b, sizeof(b), &when) || when > now_ms)
		return 999999u;
	return now_ms - when > 999999u ? 999999u : (uint32_t)(now_ms - when);
}

static void snap_log(void)
{
	static int on = -1;
	static float was[3], run[2]; /* the place, the run in yalms a second */
	static uint64_t last, long_at;
	static uint32_t long_ms, lines;
	float at[3], cam[6];

	if (on < 0) {
		const char *e = getenv("FFXI_SNAPLOG");

		on = !e || strcmp(e, "0") != 0;
	}
	if (!on || lines >= SNAP_LINES)
		return;
	const uint64_t now = rt_monotonic_ns() / 1000000u;
	const uint32_t ms = last ? (uint32_t)(now - last) : 0;

	last = now;
	frame_motion(at, cam);
	const float x = at[0] - was[0], y = at[1] - was[1], z = at[2] - was[2];
	const int known = (was[0] != 0.0f || was[2] != 0.0f) &&
			  (at[0] != 0.0f || at[2] != 0.0f);

	memcpy(was, at, sizeof(was));
	if (!known || !ms || snap_ago(0x00A, now) < 10000u) {
		run[0] = run[1] = 0.0f;
		return;
	}
	const float s = (float)ms / 1000.0f, far = hypotf(x, z),
		    v = hypotf(run[0], run[1]);
	/* the world moves a third of a second a frame at most */
	const float most = fmaxf(SNAP_SPEED, 1.4f * v) * fminf(s, 0.34f);

	if (far > most + SNAP_SLACK || fabsf(y) > 6.0f) {
		const float ahead = v > 0.5f ? (x * run[0] + z * run[1]) / v :
					       0.0f;

		++lines;
		rt_log("[snap] moved %.1f yalms (%.1f ahead, %.1f up) in a frame of %u ms, at most %.1f by running; the longest frame of the last second %u ms; the server set the place %u ms and %u ms ago\n",
		       (double)far, (double)ahead, (double)-y, ms, (double)most,
		       now - long_at < 1000u ? long_ms : 0,
		       snap_ago(0x05B, now), snap_ago(0x065, now));
	} else {
		const float k = fminf(1.0f, 4.0f * s);

		run[0] += (x / s - run[0]) * k;
		run[1] += (z / s - run[1]) * k;
	}
	if (now - long_at >= 1000u || ms >= long_ms) {
		long_at = now;
		long_ms = ms;
	}
}
