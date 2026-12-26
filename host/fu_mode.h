/* fu_mode.h - (modes) the three ways to play, the host's half (header only: tests/fullui_mode_test.c).
 *
 * Onzozo: "touch mode, which is the current full UI, and then touch controller mode, which is the one that we originally
 * built ... and also a mode that is just the game, the original normal game menus, for if someone wants to hook up like
 * a Bluetooth controller". Full UI's Lua keeps the choice (mode.txt, /ui touch|pad|game); the host does what Lua cannot:
 *
 *   touch  Full UI on (g_fu 1), our layers up
 *   pad    Full UI off (exactly /fullui off: the classic pad and bands, the game's menus)
 *   game   Full UI off and nothing of ours drawn: no pad, no bands, no Full UI layer, no network bars or echo pill;
 *          touches are the game's own (as before the game); the addons keep running
 *
 * Ways to change it that need no Lua (a broken Full UI must never trap anyone):
 *   - three fingers held still on the picture (FU_HOLD_S) opens iOS's own sheet of the three (in the game only)
 *   - a real controller connecting (not ours) offers Game mode once a connection
 *   - Full UI's addon given up by the watchdog in touch mode: pad mode, and a one-time note saying how to choose
 */
#pragma once

enum {
	FU_MODE_TOUCH = 0,
	FU_MODE_PAD = 1,
	FU_MODE_GAME = 2,
};
#define FU_HOLD_S 0.8 /* three fingers held this long */
#define FU_HOLD_LAND_S \
	0.30 /* ... that landed within this of each other (a thumb on the stick, then two more: no) */
#define FU_HOLD_TRAVEL 24.0f /* ... none moving further than this (points) */

static inline const char *fu_mode_name(int m)
{
	return m == FU_MODE_GAME ? "game" : m == FU_MODE_PAD ? "pad" : "touch";
}
static inline int fu_mode_parse(const char *s)
{
	if (!s)
		return -1;
	if (s[0] == 't' && s[1] == 'o')
		return FU_MODE_TOUCH;
	if (s[0] == 'p')
		return FU_MODE_PAD;
	if (s[0] == 'g')
		return FU_MODE_GAME;
	return -1;
}

/* what a mode asks of the host: Full UI (g_fu) and whether our layers are hidden */
static inline void fu_mode_apply(int m, int *fullui, int *hide)
{
	*fullui = m == FU_MODE_TOUCH ? 1 : 0;
	*hide = m == FU_MODE_GAME;
}
/* the mode the host is in now (Full UI on: touch; off: pad or game) */
static inline int fu_mode_now(int fu, int hide)
{
	return hide ? FU_MODE_GAME : fu > 0 ? FU_MODE_TOUCH : FU_MODE_PAD;
}

/* ---- three fingers held: the mode sheet ---- */
typedef struct {
	long long id[3];
	float x0[3], y0[3];
	double at[3];
	int n; /* fingers down (the first three count) */
	int extra; /* more than three: not this gesture */
	int moved; /* one went past FU_HOLD_TRAVEL */
	int fired; /* the sheet asked for this hold */
} FuHold;

static inline void fu_hold_reset(FuHold *h)
{
	h->n = 0, h->extra = 0, h->moved = 0, h->fired = 0;
}
static inline void fu_hold_down(FuHold *h, long long id, float x, float y,
				double now)
{
	if (h->n >= 3) {
		h->extra = 1;
		return;
	}
	h->id[h->n] = id, h->x0[h->n] = x, h->y0[h->n] = y, h->at[h->n] = now;
	h->n++;
}
static inline void fu_hold_move(FuHold *h, long long id, float x, float y)
{
	for (int i = 0; i < h->n; ++i)
		if (h->id[i] == id) {
			float dx = x - h->x0[i], dy = y - h->y0[i];
			if (dx * dx + dy * dy > FU_HOLD_TRAVEL * FU_HOLD_TRAVEL)
				h->moved = 1;
		}
}
/* a finger up: the gesture is over (all fingers must lift before another) */
static inline void fu_hold_up(FuHold *h, long long id)
{
	int k = -1;
	for (int i = 0; i < h->n; ++i)
		if (h->id[i] == id)
			k = i;
	if (k < 0) {
		if (h->extra && h->n == 0)
			h->extra = 0;
		return;
	}
	for (int i = k; i + 1 < h->n; ++i)
		h->id[i] = h->id[i + 1], h->x0[i] = h->x0[i + 1],
		h->y0[i] = h->y0[i + 1], h->at[i] = h->at[i + 1];
	h->n--;
	if (h->n == 0)
		h->extra = 0, h->moved = 0, h->fired = 0;
	else
		h->moved =
			1; /* one lifted: this hold is spent until all are up */
}
/* 1 once: three fingers, landed together, still, held FU_HOLD_S */
static inline int fu_hold_check(FuHold *h, double now)
{
	if (h->fired || h->n != 3 || h->extra || h->moved)
		return 0;
	double first = h->at[0], last = h->at[0];
	for (int i = 1; i < 3; ++i) {
		if (h->at[i] < first)
			first = h->at[i];
		if (h->at[i] > last)
			last = h->at[i];
	}
	if (last - first > FU_HOLD_LAND_S || now - last < FU_HOLD_S)
		return 0;
	h->fired = 1;
	return 1;
}

/* ---- a controller connecting: offer Game mode once a connection (not ours, not in Game mode, in the game) ---- */
typedef struct {
	unsigned offered[8];
	int n;
} FuPadOffer;
static inline int fu_offer_should(FuPadOffer *o, unsigned pad_id, int is_ours,
				  int mode, int in_game)
{
	if (is_ours || mode == FU_MODE_GAME || !in_game)
		return 0;
	for (int i = 0; i < o->n; ++i)
		if (o->offered[i] == pad_id)
			return 0;
	if (o->n < 8)
		o->offered[o->n++] = pad_id;
	return 1;
}
static inline void fu_offer_gone(FuPadOffer *o, unsigned pad_id)
{
	for (int i = 0; i < o->n; ++i)
		if (o->offered[i] == pad_id) {
			o->offered[i] = o->offered[--o->n];
			return;
		}
}

/* ---- Full UI's addon given up: pad mode, the note once a session ---- */
static inline int fu_crash_note(int *noted, int mode_was)
{
	if (*noted || mode_was != FU_MODE_TOUCH)
		return 0;
	*noted = 1;
	return 1;
}
