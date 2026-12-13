/* fu_back.h (hot-fuback, Onzozo 12 Dec: "if I have the menu open and then I hit the full UI button, I then am required to
 * hit the shortcut with a 3-button press to get back to a button that can close me out of the menu ... I don't want it
 * to be complicated though") - Full UI and the game's menus never on screen together. Pure (tests/fullui_back_test.c).
 *
 * The player asks for Full UI (the strip's Full UI button, the floating Kraken, the three-finger sheet's Touch) while a
 * game window is in front: the windows are closed first as a player closes them, the game's Back (Escape), one window
 * at a time, each press checked (the window in front changed or gone) before the next, paced; then Full UI. Nothing
 * else is pressed, and nothing at all on a window Back cannot close:
 *   - an NPC's line (the talk window, rem4...) or an event's question (query): never pressed (Back there can be an
 *     answer); the Touch Controller stays, with the reason;
 *   - a window still in front after FU_BK_SAME presses (a Yes/No that wants an answer): the Touch Controller stays, with
 *     the reason;
 *   - FU_BK_MAX presses in all, or FU_BK_TIMEOUT_S: the Touch Controller stays, with the reason.
 * The step only asks (press / switch / refuse); modern.c does it (fu_back_frame). The mode itself is still switched only
 * by modern_ui_mode_set, so the session's one state machine (fu_session.h) sees the player's pick as before. */
#pragma once
#include <stdint.h>
#include <string.h>

#define FU_BK_PACE_S \
	0.35 /* a press, then this long for the game to close the window before it is checked */
#define FU_BK_SAME \
	2 /* presses on one window (still in front after them): it wants an answer */
#define FU_BK_MAX 6 /* presses in all (a menu five deep and the main menu) */
#define FU_BK_TIMEOUT_S 4.0 /* the whole of it */

/* the window in front, as the closing sees it */
enum {
	FU_BK_K_NONE =
		0, /* nothing of the game's in front (none, or the HUD): Full UI may come */
	FU_BK_K_MENU, /* a menu or window Back closes */
	FU_BK_K_QUESTION, /* a question the game waits on (an event's choice; a Yes/No): never pressed */
	FU_BK_K_TALK, /* an NPC's line (the talk window): never pressed */
};
/* fu_back_step's answer */
enum {
	FU_BK_WAIT = 0, /* nothing this frame */
	FU_BK_ESCAPE, /* press the game's Back once (down, up a few frames later) */
	FU_BK_SWITCH, /* every game window closed: Full UI now */
	FU_BK_REFUSE, /* cannot be closed: stay on the Touch Controller, show why (fu_back_why) */
};

/* the window's kind from its short name (the layout's name, "menu    " cut, space padded or not; hud: one of the
 * HUD's, fu_session.h fu_sess_hud) */
static inline int fu_back_kind(const char *name, int hud)
{
	char s[9];
	int n = 0;
	for (; name && n < 8 && name[n] && name[n] != ' '; ++n)
		s[n] = name[n];
	s[n] = 0;
	if (!n || hud)
		return FU_BK_K_NONE;
	if (!strncmp(s, "rem4", 4))
		return FU_BK_K_TALK;
	if (!strcmp(s, "query"))
		return FU_BK_K_QUESTION;
	return FU_BK_K_MENU;
}

typedef struct {
	int on; /* a closing running */
	double t0; /* its start */
	double pressed; /* the last press (0 none yet) */
	uint32_t front; /* the window in front at the last press */
	int presses, same;
	int why; /* the last refusal's reason (FU_BK_WHY_*) */
} FuBack;

enum {
	FU_BK_WHY_NONE = 0,
	FU_BK_WHY_QUESTION, /* "Answer the game's question first" */
	FU_BK_WHY_TALK, /* "Finish talking first" */
	FU_BK_WHY_STUCK, /* "Close the game's window first" */
};
static inline const char *fu_back_why(int why)
{
	return why == FU_BK_WHY_QUESTION ? "Answer the game's question first" :
	       why == FU_BK_WHY_TALK	 ? "Finish talking first" :
	       why == FU_BK_WHY_STUCK	 ? "Close the game's window first" :
					   "";
}

/* the player asked for Full UI: the closing starts (a closing running already: kept as it is, one tap or ten) */
static inline void fu_back_begin(FuBack *b, double now)
{
	if (b->on)
		return;
	const FuBack z = { 0 };
	*b = z;
	b->on = 1, b->t0 = now;
}
static inline void fu_back_cancel(FuBack *b)
{
	b->on = 0;
}

/* once a frame while on: the window in front (its name's hash, 0 none) and its kind; behind: a game window this menu
 * session has had is still open behind the HUD's (fu_sess_set's latched_open): not Full UI yet (never over it), nothing
 * pressed (Back would go to the HUD's window in front); it comes to the front, or the closing gives up at its timeout */
static inline int fu_back_step(FuBack *b, double now, uint32_t front, int kind,
			       int behind)
{
	if (!b->on)
		return FU_BK_WAIT;
	if (b->pressed > 0 && now - b->pressed < FU_BK_PACE_S)
		return FU_BK_WAIT; /* (the last press: the game's time to close it) */
	if (kind == FU_BK_K_NONE && !behind) {
		b->on = 0;
		return FU_BK_SWITCH;
	}
	if (kind == FU_BK_K_NONE) {
		if (now - b->t0 < FU_BK_TIMEOUT_S)
			return FU_BK_WAIT;
		b->on = 0, b->why = FU_BK_WHY_STUCK;
		return FU_BK_REFUSE;
	}
	int why = FU_BK_WHY_NONE;
	if (kind == FU_BK_K_TALK)
		why = FU_BK_WHY_TALK;
	else if (kind == FU_BK_K_QUESTION)
		why = FU_BK_WHY_QUESTION;
	else {
		b->same =
			b->pressed > 0 && front == b->front ?
				b->same + 1 :
				0; /* (presses this window has had, still there) */
		if (b->same >= FU_BK_SAME)
			why = FU_BK_WHY_QUESTION; /* (pressed twice, still there: it wants an answer) */
		else if (b->presses >= FU_BK_MAX ||
			 now - b->t0 >= FU_BK_TIMEOUT_S)
			why = FU_BK_WHY_STUCK;
	}
	if (why) {
		b->on = 0, b->why = why;
		return FU_BK_REFUSE;
	}
	b->pressed = now, b->front = front, ++b->presses;
	return FU_BK_ESCAPE;
}
