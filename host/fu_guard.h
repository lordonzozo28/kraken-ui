/* fu_guard.h - (r17g, after the Drop crash) the checks every Lua-reachable call that writes into a game window makes
 * before it is queued and again when it is carried out: pure, no game state, unit tested (tests/fullui_guard_test.c).
 *
 *   fu_short_ok(s)            a window's short name as Lua gives it: 1 to 8 of a-z 0-9 _
 *   fu_item_in(items, n, it)  it is one of the window's own items (never an id the window does not have)
 *   fu_pick_check(...)        a pick (or a row tap) asked by Lua: NULL to queue it, else why not
 *   fu_bound_ok(asked, front) a queued write still meant for the window in front (0: unbound, any front)
 *   fu_hold_tick(...)         a hold's end: its time, its window gone, or its window never shown
 */
#ifndef FU_GUARD_H
#define FU_GUARD_H

#include <stdint.h>
#include <string.h>

static inline int fu_short_ok(const char *s)
{
	if (!s || !s[0])
		return 0;
	size_t n = 0;
	for (const char *c = s; *c; ++c, ++n)
		if (n >= 8 || !((*c >= 'a' && *c <= 'z') ||
				(*c >= '0' && *c <= '9') || *c == '_'))
			return 0;
	return 1;
}
static inline int fu_item_in(const int *items, int n, int it)
{
	if (!items || it <= 0)
		return 0;
	for (int i = 0; i < n; ++i)
		if (items[i] == it)
			return 1;
	return 0;
}
/* front_short: the window in front's short name ("" none); asked: the name the caller gave (NULL: none given) */
static inline const char *fu_pick_check(const char *front_short,
					const int *items, int n, int it,
					const char *asked)
{
	if (!front_short || !front_short[0])
		return "no game window in front";
	if (asked && strcmp(asked, front_short))
		return "another window is in front";
	if (!fu_item_in(items, n, it))
		return "not one of the window's items";
	return NULL;
}
/* a hold's tick (modern.c fu_hold_frame): 0 kept, 1 released (its time), 2 released (its window gone 1 s), 3 released
 * (its window never showed within 2 s of the hold) */
static inline int fu_hold_tick(int *seen, uint64_t *gone_at, uint64_t since,
			       uint64_t until, uint64_t now, int found)
{
	if (now >= until)
		return 1;
	if (found) {
		*seen = 1, *gone_at = 0;
		return 0;
	}
	if (!*seen)
		return now - since >= 2000 ? 3 : 0;
	if (!*gone_at) {
		*gone_at = now;
		return 0;
	}
	return now - *gone_at >= 1000 ? 2 : 0;
}
static inline int fu_bound_ok(uint32_t asked, uint32_t front)
{
	return front != 0 && (asked == 0 || asked == front);
}

/* (heal) Full UI's host side after a fault in one of its calls into the game (modern.c fu_tc, the guarded frame): the
 * fault is recovered where it happened; then Full UI is turned off (the game's own windows back, nothing of ours
 * hiding them) and on again FU_HEAL_DELAY_MS later in the mode it had. FU_HEAL_MAX faults in a session: left off (a
 * player's own switch still turns it on; one more fault then turns it off with no restart). The player turning it on
 * or off meanwhile wins. fu_heal_tick, once a frame: 0 nothing, -1 turn it off now (a restart follows), -2 turn it off
 * and leave it off, 1 or 2 turn it on again in that mode. */
#define FU_HEAL_MAX 3
#define FU_HEAL_DELAY_MS 3000u
typedef struct FuHeal {
	int faults; /* this session */
	int pending; /* a fault not yet acted on */
	int waiting; /* turned off by us, a restart due */
	int mode; /* the mode to restart in */
	int gave_up;
	uint64_t off_at;
} FuHeal;
static inline void fu_heal_fault(FuHeal *h)
{
	h->faults++;
	h->pending = 1;
}
static inline int fu_heal_tick(FuHeal *h, int mode, uint64_t now)
{
	if (h->pending) {
		h->pending = 0;
		if (mode > 0)
			h->mode = mode;
		if (h->faults >= FU_HEAL_MAX) {
			h->gave_up = 1, h->waiting = 0;
			return mode > 0 ? -2 : 0;
		}
		if (mode <= 0)
			return 0; /* (already off: nothing to turn back on) */
		h->waiting = 1, h->off_at = now;
		return -1;
	}
	if (h->waiting) {
		if (mode > 0) /* (the player turned it on meanwhile) */
			h->waiting = 0;
		else if (now - h->off_at >= FU_HEAL_DELAY_MS) {
			h->waiting = 0;
			return h->mode > 0 ? h->mode : 1;
		}
	}
	return 0;
}

#endif
