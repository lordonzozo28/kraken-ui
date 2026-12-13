/* fu_offer.h - (typing lane) xi.ui.offer_item: an item put into the open trade or the delivery box's send side the way
 * a player does it, through the game's own windows. Full UI never sends a packet: the driver picks the empty slot (the
 * game opens its item list), walks the list's cursor to the item with Up / Down, checking where the cursor is every
 * step (the list's scroll bar top + the cursor's row), presses Enter on it, answers the number window if one comes
 * (Up from 1, or one Down for the whole stack: the game's list wraps 1 -> most), and stops when the trade / send window
 * is in front again - or, for the delivery box, when the game opens its input line for the name (the iOS bar comes up
 * for it in line mode, host64.c). Any surprise stops it at once (fail fast) with the reason, and Escape takes the game
 * back to its window when the driver was inside its list; the game's own windows are then shown as they are.
 * Pure (no game, no SDL): modern.c feeds it the window in front each frame and carries out what it asks.
 * Tests: tests/fullui_offer_test.c. Phone checks: docs/fullui-typing-handoff.md. */
#pragma once
#include <stdio.h>
#include <string.h>

enum {
	FU_OFFER_IDLE = 0,
	FU_OFFER_PICK, /* the empty slot to pick (the game opens its item list) */
	FU_OFFER_LIST, /* waiting for the list to come up */
	FU_OFFER_WALK, /* the cursor walked to the item's row */
	FU_OFFER_AFTER, /* Enter on the item: the number window, the trade window again, or the name line */
	FU_OFFER_QTY, /* the number window: its keys, then Enter */
	FU_OFFER_BACK, /* waiting for the trade / send window again (or the name line) */
	FU_OFFER_DONE,
	FU_OFFER_FAIL,
};
enum /* what the driver asks for this frame */
{
	FU_OA_NONE = 0,
	FU_OA_PICK =
		1, /* arg: the item of the window in front to pick (cursor + Enter) */
	FU_OA_KEY = 2, /* arg: the DIK to press */
};
enum {
	FU_DIK_ENTER = 0x1c,
	FU_DIK_ESCAPE = 0x01,
	FU_DIK_UP = 0xc8,
	FU_DIK_DOWN = 0xd0,
	FU_OFFER_WAIT_MS = 2000, /* a window that should come within this */
	FU_OFFER_STEP_MS =
		600, /* a key whose answer (the cursor moved) should come within this */
};

/* the window in front as fullui_frame saw it */
typedef struct {
	char front[9]; /* short name, "" none */
	int n; /* its items */
	int cursor_pos; /* the cursor's place among them (0-based), -1 none */
	int top; /* the list's scroll top (its scroll bar), 0 without one, -1 unreadable */
	int keys_busy; /* a key still being pressed or waiting */
	int line_open; /* the game's input line typed in (the delivery name) */
} FuOfferView;

typedef struct {
	int stage;
	int which; /* 1 trade, 2 post */
	char home[9]; /* "trade" / "post" */
	char list[9]; /* the list window's name, once seen */
	int slot_item; /* the empty slot's item in the home window */
	int row; /* the item's row in the game's list (bag order, empties skipped) */
	int count, held; /* how many to offer, how many the slot holds */
	int qty_keys, qty_key, presses, last_abs;
	unsigned long long t; /* when the stage began, or the last key */
	const char *why; /* FU_OFFER_FAIL's reason; DONE's note */
	int escape; /* FAIL: an Escape owed to take the game back to its window */
} FuOffer;

/* the item's row in the game's list: the occupied slots of the bag before it (slot 0, the gil, is never listed).
 * ids[0..80]; -1 when the slot is empty */
static inline int fu_offer_row(const unsigned short ids[81], int index)
{
	if (index < 1 || index > 80 || !ids[index] || ids[index] == 0xFFFF)
		return -1;
	int r = 0;
	for (int i = 1; i < index; ++i)
		if (ids[i] && ids[i] != 0xFFFF)
			++r;
	return r;
}

/* the number window's keys from its first number (1): Up count-1 times, or a single Down (1 wraps to the most, the
 * whole stack) when all of it goes. *key the DIK, returns how many */
static inline int fu_offer_qty_keys(int count, int held, int *key)
{
	if (count <= 1)
		return *key = 0, 0;
	if (count >= held)
		return *key = FU_DIK_DOWN, 1;
	return *key = FU_DIK_UP, count - 1;
}

static inline const char *fu_offer_stage_name(int s)
{
	static const char *N[] = { "idle", "pick", "list", "walk", "after",
				   "qty",  "back", "done", "fail" };
	return s >= 0 && s <= FU_OFFER_FAIL ? N[s] : "?";
}

/* starts it; NULL or why not */
static inline const char *fu_offer_begin(FuOffer *o, int which, int slot_item,
					 int row, int count, int held,
					 const char *front,
					 unsigned long long now)
{
	if (o->stage > FU_OFFER_IDLE && o->stage < FU_OFFER_DONE)
		return "another item is being put in: one at a time";
	const char *home = which == 1 ? "trade" : which == 2 ? "post" : NULL;
	if (!home)
		return "which: 'trade' or 'post'";
	if (strcmp(front ? front : "", home))
		return which == 1 ?
			       "the trade window is not in front" :
			       "the delivery box's send side is not in front";
	if (slot_item < 1 || slot_item > 8)
		return "the slot: 1 to 8 (the window's empty one)";
	if (row < 0)
		return "nothing in that bag slot";
	if (count < 1 || count > held)
		return "more than the slot holds";
	memset(o, 0, sizeof *o);
	o->stage = FU_OFFER_PICK, o->which = which, o->slot_item = slot_item,
	o->row = row, o->count = count, o->held = held;
	snprintf(o->home, sizeof o->home, "%s", home);
	o->t = now, o->last_abs = -1;
	return NULL;
}

static inline int fu_offer_fail(FuOffer *o, const char *why, int escape)
{
	o->stage = FU_OFFER_FAIL, o->why = why, o->escape = escape;
	return FU_OA_NONE;
}

/* one frame: what to do (FU_OA_*, *arg). Escape owed on a failure is asked here too (FU_OA_KEY, once) */
static inline int fu_offer_step(FuOffer *o, const FuOfferView *v,
				unsigned long long now, int *arg)
{
	*arg = 0;
	if (o->stage == FU_OFFER_FAIL && o->escape && !v->keys_busy) {
		o->escape = 0, *arg = FU_DIK_ESCAPE;
		return FU_OA_KEY;
	}
	if (o->stage <= FU_OFFER_IDLE || o->stage >= FU_OFFER_DONE ||
	    v->keys_busy)
		return FU_OA_NONE;
	const int home = !strcmp(v->front, o->home);
	const unsigned long long dt = now - o->t;
	switch (o->stage) {
	case FU_OFFER_PICK:
		if (!home)
			return fu_offer_fail(
				o,
				"the window changed before the slot was picked",
				0);
		o->stage = FU_OFFER_LIST, o->t = now, *arg = o->slot_item;
		return FU_OA_PICK;
	case FU_OFFER_LIST:
		if (!home && v->front[0] && v->n > 0) {
			snprintf(o->list, sizeof o->list, "%s", v->front);
			o->stage = FU_OFFER_WALK, o->t = now;
			return FU_OA_NONE;
		}
		if (dt > FU_OFFER_WAIT_MS)
			return fu_offer_fail(
				o,
				home ? "the slot opened no item list (is it taken?)" :
				       "no item list came up",
				0);
		return FU_OA_NONE;
	case FU_OFFER_WALK: {
		if (strcmp(v->front, o->list))
			return fu_offer_fail(
				o,
				"the item list closed while the cursor was walked",
				0);
		if (v->top < 0 || v->cursor_pos < 0)
			return fu_offer_fail(
				o, "the list's place could not be read", 1);
		int abs = v->top + v->cursor_pos;
		if (o->last_abs >= 0 && abs == o->last_abs &&
		    dt < FU_OFFER_STEP_MS)
			return FU_OA_NONE; /* the last key's answer not in yet */
		if (o->last_abs >= 0 && abs == o->last_abs)
			return fu_offer_fail(
				o, "the list's cursor did not move", 1);
		if (o->presses > 0 && o->last_abs >= 0 &&
		    ((o->row > o->last_abs && abs < o->last_abs) ||
		     (o->row < o->last_abs && abs > o->last_abs)))
			return fu_offer_fail(
				o,
				"the list wrapped round: the item is not in it (Rare/Ex, or not allowed here)",
				1);
		if (abs == o->row) {
			o->stage = FU_OFFER_AFTER, o->t = now,
			*arg = FU_DIK_ENTER;
			return FU_OA_KEY;
		}
		if (++o->presses > 170)
			return fu_offer_fail(
				o, "the cursor never reached the item", 1);
		o->last_abs = abs, o->t = now,
		*arg = abs < o->row ? FU_DIK_DOWN : FU_DIK_UP;
		return FU_OA_KEY;
	}
	case FU_OFFER_AFTER:
		if (o->which == 2 && v->line_open)
			return o->stage = FU_OFFER_DONE, o->why = "name",
			       FU_OA_NONE;
		if (home)
			return o->stage = FU_OFFER_DONE, o->why = "in",
			       FU_OA_NONE;
		if (v->front[0] && strcmp(v->front, o->list) && v->n > 0) {
			o->qty_keys = fu_offer_qty_keys(o->count, o->held,
							&o->qty_key);
			o->stage = FU_OFFER_QTY, o->t = now;
			return FU_OA_NONE;
		}
		if (dt > FU_OFFER_WAIT_MS)
			return fu_offer_fail(
				o,
				!strcmp(v->front, o->list) ?
					"the game did not take the item from its list" :
					"nothing came after the item",
				!strcmp(v->front, o->list));
		return FU_OA_NONE;
	case FU_OFFER_QTY:
		if (home || !v->front[0] || !strcmp(v->front, o->list))
			return fu_offer_fail(
				o,
				"the number window closed before its number was set",
				0);
		if (o->qty_keys > 0) {
			--o->qty_keys, *arg = o->qty_key, o->t = now;
			return FU_OA_KEY;
		}
		o->stage = FU_OFFER_BACK, o->t = now, *arg = FU_DIK_ENTER;
		return FU_OA_KEY;
	case FU_OFFER_BACK:
		if (o->which == 2 && v->line_open)
			return o->stage = FU_OFFER_DONE, o->why = "name",
			       FU_OA_NONE;
		if (home)
			return o->stage = FU_OFFER_DONE, o->why = "in",
			       FU_OA_NONE;
		if (dt > FU_OFFER_WAIT_MS)
			return fu_offer_fail(
				o,
				v->front[0] ?
					"the game asked something more: answer it in its window" :
					"the trade window did not come back",
				0);
		return FU_OA_NONE;
	}
	return FU_OA_NONE;
}

/* while it runs, the windows it walks through (the list, the number window) are the driver's: kept, not shown */
static inline int fu_offer_hides(const FuOffer *o, const char *front)
{
	return o->stage > FU_OFFER_PICK && o->stage < FU_OFFER_DONE && front &&
	       front[0] && strcmp(front, o->home);
}
