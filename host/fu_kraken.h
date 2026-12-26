/* fu_kraken.h - (hot-host) the Kraken button: Touch Controller back to Touch in one tap (header only, no SDL:
 * tests/fullui_kraken_test.c).
 *
 * Onzozo: "when someone presses the game pad button in the touch mode just expose the old ui and let those buttons do the
 * talking". Full UI's pad button puts the player in Touch Controller (Full UI off: the classic pad and bands), whose
 * panel never hands a tap to Lua; so the way back is the host's: one small button, the Kraken's emblem
 * (ashita/addons/fullui/art/brand_kraken.png; a "Touch" pill without it), that does what the three-finger sheet's
 * Touch does (modern.c modern_ui_mode_set).
 *
 * It shows only (fu_kraken_show):
 *   - in the game (never on the title or the sign-in screens, never before a character is loaded),
 *   - in Touch Controller entered from Touch: Full UI off now, having been on this session (a player who never turns
 *     Full UI on never sees it: the screen draws as before),
 *   - with the pad up (not put away, no real controller in use, not Game mode, not the layout being edited).
 *
 * Where (fu_kraken_place): the toggle's mirror. A phone turned: the right black bar, BAR_TOP down (the toggle sits in
 * the left one); else the safe area's top-right corner. Then down that edge, a few points at a time, to the safe
 * area's middle, until it meets nothing the caller says is taken (the pad's controls, its discs and sticks, the band,
 * the strip, the portrait panel, the connection bars) and lies inside the window. Nowhere free: no button.
 */
#pragma once
#include "fu_strip.h" /* FuRect */

enum {
	FU_KRAKEN_SIDE =
		44, /* Apple's smallest touch target, points (as the toggle) */
	FU_KRAKEN_MARGIN =
		16, /* from the safe area's corner (touch.c TOGGLE_MARGIN) */
	FU_KRAKEN_BAR_TOP =
		44, /* down a phone's bar, clear of its rounded corner (touch.c BAR_TOP) */
	FU_KRAKEN_GAP = 4, /* kept clear around it */
	FU_KRAKEN_STEP = 4, /* down the edge, a try each */
};

static inline int fu_kraken_show(int in_game, int pregame, int fullui,
				 int left_touch, int away, int game_mode,
				 int shown, int editing)
{
	return in_game && !pregame && fullui <= 0 && left_touch && !away &&
	       !game_mode && shown && !editing;
}

static inline int fu_kraken_meet(const FuRect *a, const FuRect *b, float gap)
{
	return a->x - gap < b->x + b->w && b->x < a->x + a->w + gap &&
	       a->y - gap < b->y + b->h && b->y < a->y + a->h + gap;
}

/* r inside the window W x H, meeting none of busy (n) within FU_KRAKEN_GAP */
static inline int fu_kraken_free(const FuRect *r, float W, float H,
				 const FuRect *busy, int n)
{
	if (r->x < 0.0f || r->y < 0.0f || r->x + r->w > W || r->y + r->h > H)
		return 0;
	for (int i = 0; i < n; ++i)
		if (busy[i].w > 0.0f && busy[i].h > 0.0f &&
		    fu_kraken_meet(r, &busy[i], (float)FU_KRAKEN_GAP))
			return 0;
	return 1;
}

/* the button's rect for a window W x H points, its safe area sx, sy, sw, sh; 1 found, 0 nowhere free */
static inline int fu_kraken_place(float W, float H, float sx, float sy,
				  float sw, float sh, const FuRect *busy, int n,
				  FuRect *out)
{
	const float S = (float)FU_KRAKEN_SIDE, bar = W - (sx + sw),
		    stop = sy + sh * 0.5f;
	FuRect r = { 0, 0, S, S };
	if (bar >=
	    S + 8.0f) /* a phone turned: the right bar (touch.c puts the toggle in the left one when it is as wide) */
	{
		r.x = sx + sw + (bar - S) * 0.5f;
		for (r.y = sy + (float)FU_KRAKEN_BAR_TOP; r.y <= stop;
		     r.y += (float)FU_KRAKEN_STEP)
			if (fu_kraken_free(&r, W, H, busy, n))
				return *out = r, 1;
	}
	r.x = sx + sw - (float)FU_KRAKEN_MARGIN - S;
	for (r.y = sy + (float)FU_KRAKEN_MARGIN; r.y <= stop;
	     r.y += (float)FU_KRAKEN_STEP)
		if (fu_kraken_free(&r, W, H, busy, n))
			return *out = r, 1;
	return 0;
}
