/* fu_session.h (12-11h, Onzozo 20:23: "instead of all this fancy bullshit with the menu buttons and what not we just pop that
 * horizontal touch controller up, stop masking all the menus ... can we make the transition from the fullui to touch
 * controller a smooth one") - the game-menu session's switch, pure (tests/fullui_safebox_test.c, tests/fullui_session_test.c).
 *
 * (hot-flap, Onzozo's 18:15 phone: "Shut down? Yes/No" flipped Full UI <-> Touch Controller every second; "things need to be
 * solid on the flashing of menus appearing and reappearing as needed. we need stability") THE one state machine that
 * owns the mode while the game's own windows are up. Nothing else switches for a session; the transition is cosmetic,
 * drawn on top of the state (fu_k, strip_k), and never feeds back into it.
 *
 * A game menu session: a window the game owns and takes the cursor in is in front (Full UI on: the host leaves it to the
 * game, g_fu_pass_win; Full UI off: the window in front is not the HUD, or is one this session has already had):
 *
 *   idle  -- a window FU_SS_ENTER_S in front -->  out   Full UI zooms out (fu_k 1 -> 0, half the transition)
 *   out   -- done (never turned round) ------->  pad   Touch Controller (Full UI off), the strip zooms in
 *   pad   -- no window FU_SS_LEAVE_S, still -->  back  the strip zooms out
 *   back  -- done (never turned round) ------->  in    Full UI again, zooming in
 *   in    -- done ---------------------------->  idle
 *
 * Stability by construction:
 *  - a transition always finishes (no turning round mid-way: a window closing while Full UI zooms out still gets the
 *    pad; the session's end then waits FU_SS_LEAVE_S as any other);
 *  - no mode change within FU_SS_DWELL_S of the last (so nothing of ours appears, disappears and reappears within 1 s);
 *  - the window SET (names, never rects: a window whose rect moves while it opens is the same window) hysteresis: a
 *    session that has ended is not entered again until the set of the game's open windows is a different one;
 *  - the blink detector: any mode change back within FU_SS_BLINK_S of the one before (whoever made it) is a violation,
 *    reported (o.blink); on the second the session pins the mode it has until every game window has closed;
 *  - (guard) a window counts only while the game draws it (the host's test), and with no game window IN FRONT for
 *    FU_SS_GUARD_S and no transition running the session ends anyway (o.guard: the host logs what is still listed).
 * The player choosing a mode himself (the Kraken button, the sheet, /ui) ends the automatic part: nothing switches again
 * until the session is over. The pad entered by the session is not the player's choice: never saved. */
#pragma once
#include <stdint.h>

#define FU_SS_ENTER_S \
	0.25 /* a game window this long in front before Touch Controller (a window that flashes: no switch) */
#define FU_SS_LEAVE_S 0.5 /* no game window this long before Full UI again */
#define FU_SS_DWELL_S \
	1.0 /* no mode change of the session's within this long of the last mode change */
#define FU_SS_BLINK_S \
	1.0 /* a mode change back within this long: a blink (the detector) */
#define FU_SS_GUARD_S \
	2.0 /* (hot-flap guard) no game window IN FRONT this long, no transition running: the session ends,
                            * whatever is still listed (a window the game keeps in its list but no longer draws must never
                            * keep the player on the Touch Controller) */
/* fu_sess_step's menu: 0 none; FU_SS_FRONT a game window in front (the game's own state: in front, not hidden - no draw
 * test, so a wrong draw test can never block a session); FU_SS_BEHIND only one this session has had, still
 * drawn, behind another (a HUD window in front of it): the session lasts, but the 2 s guard runs */
#define FU_SS_FRONT 1
#define FU_SS_BEHIND 3

/* the transition's look (Customize > Transition; the host's file transition.txt) */
enum {
	FU_TR_ZOOM =
		0, /* (default, Onzozo: "like a zoom in and zoom out animation", iOS's app open) */
	FU_TR_FADE = 1,
	FU_TR_NONE = 2,
};
/* the whole transition's length (each piece is half: Full UI out, then the strip in) */
static inline double fu_tr_len(int style)
{
	return style == FU_TR_NONE ? 0.0 : style == FU_TR_FADE ? 0.15 : 0.22;
}
static inline const char *fu_tr_name(int style)
{
	return style == FU_TR_NONE ? "none" :
	       style == FU_TR_FADE ? "fade" :
				     "zoom";
}
static inline int fu_tr_parse(const char *s)
{
	if (!s)
		return FU_TR_ZOOM;
	while (*s == ' ' || *s == '\t')
		++s;
	if (s[0] == 'f' || s[0] == 'F')
		return FU_TR_FADE;
	if (s[0] == 'n' || s[0] == 'N')
		return FU_TR_NONE;
	return FU_TR_ZOOM;
}
/* ease-out (cubic) */
static inline float fu_ss_ease(double t)
{
	t = t < 0 ? 0 : t > 1 ? 1 : t;
	double u = 1.0 - t;
	return (float)(1.0 - u * u * u);
}
/* a layer's look at visibility k (0 gone, 1 in place): its scale about its own centre and its alpha. Full UI's layer
 * leaves to 0.94, the strip arrives from 0.90 (Onzozo: iOS's app open); Fade: alpha only; None never draws in between */
static inline void fu_tr_look(int style, int strip, float k, float *scale,
			      float *alpha)
{
	k = k < 0 ? 0.0f : k > 1 ? 1.0f : k;
	*alpha = style == FU_TR_NONE ? (k >= 1.0f ? 1.0f : 0.0f) : k;
	*scale = style == FU_TR_ZOOM ?
			 (strip ? 0.90f + 0.10f * k : 0.94f + 0.06f * k) :
			 1.0f;
}

enum {
	FU_SS_IDLE = 0,
	FU_SS_OUT,
	FU_SS_PAD,
	FU_SS_BACK,
	FU_SS_IN,
};

#define FU_SS_LATCH 8
typedef struct {
	int phase;
	double t0; /* the phase's start (its transition's) */
	double seen; /* a game window in front since (0 none) */
	double gone; /* none in front since (0: one is) */
	int held; /* the player chose a mode in this session: no automatic switch until it is over */
	int pinned; /* the blink detector's second violation: no automatic switch until every game window closed */
	int style; /* FU_TR_* */
	uint32_t set_end; /* the window set when the last session ended (not entered again on it) */
	int ended; /* set_end holds */
	double changed; /* the last mode change (anyone's), seconds; 0 none */
	double changed_prev; /* the one before */
	int mode_seen; /* the mode last frame (-1 not yet) */
	int blinks; /* violations this session */
	uint32_t latch
		[FU_SS_LATCH]; /* the windows this session has had in front (names' hashes): still the game's in the pad */
	int nlatch;
	double front_at; /* (guard) a game window last drawn in front (0 never) */
	int by_guard; /* (guard) this session is ending by the guard: no set hysteresis after it (the window, in front
                         * again, gets a session; nothing in front could start one) */
} FuSess;

typedef struct {
	int to_pad, to_touch; /* switch now (the host does it, nothing else) */
	float fu_k; /* Full UI's layer: 1 in place, 0 gone (fu_tr_look); below 1 only while it zooms out / in */
	float strip_k; /* the strip: 1 in place, 0 gone; below 1 only while it zooms in / out */
	int auto_pad; /* in Touch Controller for the session (not the player's choice) */
	int busy; /* a transition running: taps ignored, nothing switches */
	int open; /* a session open (out .. in): one box for all of it (display_fit_set_session) */
	int blink; /* a blink this frame: 1 the first, 2 or more (pinned) */
	int guard; /* (guard) the session ended (or the player's hold / the pin let go) by FU_SS_GUARD_S this frame */
} FuSessOut;

static inline void fu_sess_init(FuSess *s, int style)
{
	const FuSess z = { 0 };
	*s = z;
	s->style = style;
	s->mode_seen = -1;
}

static inline int fu_sess_latched(const FuSess *s, uint32_t h)
{
	for (int i = 0; h && i < s->nlatch; ++i)
		if (s->latch[i] == h)
			return 1;
	return 0;
}
static inline void fu_sess_latch(FuSess *s, uint32_t h)
{
	if (!h || fu_sess_latched(s, h))
		return;
	if (s->nlatch < FU_SS_LATCH)
		s->latch[s->nlatch++] = h;
}

/* now: seconds; mode: the host's now (0 Full UI, 1 Touch Controller / anything else); menu: a game window in front this
 * frame (fu_sess_menu); set: the game's open windows (names, order-free; 0 none) */
static inline FuSessOut fu_sess_step(FuSess *s, double now, int mode, int menu,
				     uint32_t set)
{
	FuSessOut o = {
		0, 0, 1.0f, 1.0f, 0, 0, 0, 0, 0
	}; /* (at rest both drawn whole: only a transition draws less) */
	const double half = fu_tr_len(s->style) * 0.5;
	if (menu)
		s->gone = 0, s->seen = s->seen > 0 ? s->seen : now;
	else
		s->seen = 0, s->gone = s->gone > 0 ? s->gone : now;
	const int over = !menu && s->gone > 0 && now - s->gone >= FU_SS_LEAVE_S;
	if (menu && menu != FU_SS_BEHIND)
		s->front_at = now;
	/* (guard) nothing of the game's drawn in front for FU_SS_GUARD_S: whatever its list says, no session holds on to it */
	const int guard = !over && s->front_at > 0 &&
			  now - s->front_at >= FU_SS_GUARD_S;
	/* the blink detector: any mode change (the session's or anyone's) back within FU_SS_BLINK_S */
	if (s->mode_seen >= 0 && mode != s->mode_seen) {
		if (s->changed > 0 && now - s->changed < FU_SS_BLINK_S) {
			++s->blinks, o.blink = s->blinks;
			if (s->blinks >= 2)
				s->pinned = 1;
		}
		s->changed_prev = s->changed, s->changed = now;
	}
	s->mode_seen = mode;
	if (s->ended && set != s->set_end)
		s->ended =
			0; /* (a different set of windows: a session may start on it) */
	if (s->phase == FU_SS_IDLE && guard && (s->held || s->pinned))
		s->held = 0, s->pinned = 0, s->blinks = 0, s->nlatch = 0,
		o.guard = 1;
	if (s->phase == FU_SS_IDLE && over) {
		if (s->held)
			s->held = 0;
		if (s->pinned && !set)
			s->pinned = 0, s->blinks = 0;
		if (!s->held)
			s->nlatch = 0;
	}
	/* the player's own choice of mode mid-way: the automatic part ends where it is (no transition left half drawn) */
	int mine = (s->phase == FU_SS_OUT || s->phase == FU_SS_IN) ? mode != 0 :
		   (s->phase == FU_SS_PAD || s->phase == FU_SS_BACK) ?
								     mode != 1 :
								     0;
	if (mine) {
		s->phase = FU_SS_IDLE, s->held = !over;
		o.open = s->held && mode != 0;
		return o;
	}
	const double e = half > 0 ? (now - s->t0) / half : 1.0;
	switch (s->phase) {
	case FU_SS_IDLE:
		o.open =
			s->held &&
			mode != 0; /* (the player's pad in a session: the session's box until it is over) */
		if (mode == 0 && menu && !s->held && !s->pinned &&
		    now - s->seen >= FU_SS_ENTER_S && !s->ended &&
		    (s->changed <= 0 || now - s->changed >= FU_SS_DWELL_S)) {
			s->phase = FU_SS_OUT, s->t0 = now, s->front_at = now,
			s->by_guard = 0;
			o.open = 1, o.busy = half > 0;
			if (half > 0)
				return o;
			/* (no transition: the switch this frame) */
			o.to_pad = 1, s->phase = FU_SS_PAD, s->t0 = now,
			o.auto_pad = 1, o.busy = 0;
		}
		return o;
	case FU_SS_OUT:
		o.open = 1, o.busy = 1;
		o.fu_k = 1.0f - fu_ss_ease(e);
		if (e >= 1.0)
			o.to_pad = 1, s->phase = FU_SS_PAD, s->t0 = now,
			o.fu_k = 1.0f, o.strip_k = 0.0f, o.auto_pad = 1;
		return o;
	case FU_SS_PAD:
		o.open = 1, o.auto_pad = 1;
		o.strip_k = fu_ss_ease(e), o.busy = e < 1.0;
		if ((over || guard) && e >= 1.0 &&
		    now - s->changed >= FU_SS_DWELL_S) {
			o.guard = guard, s->by_guard = guard;
			s->phase = FU_SS_BACK, s->t0 = now, o.busy = half > 0;
			if (half <= 0) {
				o.to_touch = 1, s->phase = FU_SS_IDLE,
				s->ended = !s->by_guard, s->set_end = set,
				o.auto_pad = 0;
				o.open = 0, s->nlatch = 0;
			}
		}
		return o;
	case FU_SS_BACK:
		o.open = 1, o.auto_pad = 1, o.busy = 1;
		o.strip_k = 1.0f - fu_ss_ease(e);
		if (e >= 1.0) {
			o.to_touch = 1, s->phase = FU_SS_IN, s->t0 = now,
			o.auto_pad = 0, o.strip_k = 0.0f, o.fu_k = 0.0f;
			s->ended = !s->by_guard, s->set_end = set,
			s->nlatch = 0;
		}
		return o;
	case FU_SS_IN:
		o.open = 1, o.busy = 1;
		o.fu_k = fu_ss_ease(e);
		if (e >= 1.0)
			s->phase = FU_SS_IDLE, o.fu_k = 1.0f, o.busy = 0,
			o.open = 0;
		return o;
	}
	return o;
}

/* the player picked a mode himself (the Kraken button, the sheet, /ui - modern_ui_mode_set), whichever it is, even the one
 * the session has up: the automatic part ends where it is; nothing switches until the session is over */
static inline void fu_sess_pick(FuSess *s)
{
	if (s->phase != FU_SS_IDLE || s->seen > 0)
		s->phase = FU_SS_IDLE, s->held = 1;
}

/* (guard) the drawn test's own check (modern.c fu_win_drawn): unproven on the phone, so if, while the game's menu draws
 * are recorded, not one of them lands inside ANY listed window's frame for FU_DRAWN_OFF_FRAMES frames running, its
 * coordinates are taken to be wrong: off for the run (the list's hidden flag alone). Returns 1 on the frame it goes off */
#define FU_DRAWN_OFF_FRAMES 60
typedef struct {
	int miss; /* frames running with draws recorded and none inside any window */
	int off; /* the drawn test off for the run */
} FuDrawnCheck;
static inline int fu_drawn_check(FuDrawnCheck *d, int recording, int any_inside)
{
	if (d->off || !recording)
		return 0;
	d->miss = any_inside ? 0 : d->miss + 1;
	if (d->miss >= FU_DRAWN_OFF_FRAMES) {
		d->off = 1;
		return 1;
	}
	return 0;
}

/* a window's short name's hash (the layout's name, "menu    " cut, space padded or not); 0 for none */
static inline uint32_t fu_sess_hash(const char *name)
{
	uint32_t h = 2166136261u;
	int n = 0;
	for (; n < 8 && name[n] && name[n] != ' '; ++n)
		h = (h ^ (unsigned char)name[n]) * 16777619u;
	return n ? (h ? h : 1u) : 0u;
}

/* the game's HUD windows: never a menu session's (the layout's short name, space padded or not). (hot-flap) "comyn" is
 * NOT here: it is the game's Yes/No prompt ("Shut down?", Onzozo's 18:15 phone), the cursor in it; with it in this list the
 * pad saw no game window, ended the session after 0.5 s, Full UI saw the game's own window again: the 1 s flap */
static inline int fu_sess_hud(const char *name)
{
	static const char *const hud[] = { "logwindo", "logwin2",  "buff",
					   "helpwind", "titlewin", "partywin",
					   "netstat",  "targetwi", "gaugewin",
					   "casttime", "party2",   "party3",
					   "inline",   "compass",  "resynus",
					   "mapframe", NULL };
	char s[9];
	int n = 0;
	for (; n < 8 && name[n] && name[n] != ' '; ++n)
		s[n] = name[n];
	s[n] = 0;
	if (!n)
		return 1;
	for (int i = 0; hud[i]; ++i) {
		const char *a = s, *b = hud[i];
		while (*a && *a == *b)
			++a, ++b;
		if (!*a && !*b)
			return 1;
	}
	return 0;
}
