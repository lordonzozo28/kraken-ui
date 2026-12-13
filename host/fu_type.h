/* fu_type.h - (r17f1) Full UI's typing request decided from the keyboard's state (touch.c; tests/fullui_type_test.c).
 * r17f dropped the request whenever SDL marked text input active, also when no keyboard was on the screen (a stale
 * state), so the chat button, the log search and Utility > Type did nothing. */
#pragma once
enum {
	FU_TYPE_ALREADY =
		0, /* a keyboard or the compose bar is up: left as it is */
	FU_TYPE_KEYBOARD =
		1, /* the line is open (or only the keyboard asked for): the keyboard asked for */
	FU_TYPE_SPACE =
		2, /* Space to open the line, then the keyboard asked for */
	FU_TYPE_STOP_STALE =
		8 /* or'd: SDL's text input stopped first (marked active, nothing shown) */
};
static inline int fu_type_decide(float kb, int text_input, int shown,
				 int compose, int line_open, int keyboard_only)
{
	if (kb > 0.0f || compose || (text_input && shown))
		return FU_TYPE_ALREADY;
	return (text_input ? FU_TYPE_STOP_STALE : 0) |
	       ((keyboard_only || line_open) ? FU_TYPE_KEYBOARD :
					       FU_TYPE_SPACE);
}

/* (r17f1b) host64.c chat_keyboard: does the native compose bar stay up this frame? Up while the game's chat line is
 * open (Full UI floating, the bar switched on); while the line is still opening (early: shown at once on Type, within
 * its grace) it is held up; otherwise down. want: the frame's wish so far (taps, the keyboard request) */
static inline int fu_compose_hold(int floating, int enabled, int line_open,
				  int active, int early, int want)
{
	if (!floating || !enabled)
		return 0;
	if (!line_open)
		return (active && early) ? 1 : 0;
	return want;
}

/* (r17f2) Taps on the picture no longer close the bar (Onzozo: keep typing while playing); the bar's own chevron and a drag
 * down on it do. (r17f1c) The native compose bar no longer waits on the game's chat line (the phone: the bar came up at once, the
 * line never opened, so r17f1b's grace put the bar away 2.5 s on, typed in or not). The bar is up from Type until the
 * player puts it away: Cancel, a swipe down, a tap on the picture 300 ms or more after it came up, Full UI off (or not
 * floating, or the bar switched off), the app to the background, Type pressed again. Nothing else closes it. Send
 * runs the line through the command queue the addons use for /ma and /item (xi_chat_queue -> the game's own
 * parse_input), so no chat line is opened. */
#include <stddef.h>
#include <stdio.h>
#include <string.h>
enum {
	FU_BAR_STAY = 0,
	FU_BAR_CANCEL = 1,
	FU_BAR_SWIPE = 2,
	FU_BAR_TAP = 3,
	FU_BAR_FULLUI_OFF = 4,
	FU_BAR_BACKGROUND = 5,
	FU_BAR_TYPE_AGAIN = 6,
	FU_BAR_LINE_CLOSED =
		7, /* (typing lane) the game's input line closed under a bar that was up for it */
};
enum /* fu_bar_frame's ev bits: what came this frame */
{
	FU_EV_CANCEL = 1,
	FU_EV_SWIPE = 2,
	FU_EV_BACKGROUND = 4,
	FU_EV_TAP = 8, /* a finger up on the picture */
	FU_EV_TYPE_AGAIN = 16, /* Type while the bar is up */
	FU_EV_LINE_CLOSED =
		32, /* (typing lane) the game's input line closed (fu_line_close_dismiss) */
};
typedef struct {
	int up; /* the bar wanted up */
	unsigned long long since; /* when it came up (ms) */
} FuBar;
static inline const char *fu_bar_reason(int r)
{
	static const char *R[] = {
		"",
		"the hide-keyboard button",
		"a swipe down",
		"a tap on the picture (no longer used)",
		"Full UI off (or not floating, or the iOS bar switched off)",
		"the app going to the background",
		"Type pressed again",
		"the game's input line closing"
	};
	return (r >= 0 && r < (int)(sizeof R / sizeof R[0])) ? R[r] : "?";
}
/* the bar came up (Type): from now */
static inline void fu_bar_up(FuBar *b, unsigned long long now)
{
	if (!b->up)
		b->up = 1, b->since = now;
}
/* one frame: FU_BAR_* when this frame puts the bar away (b->up cleared), else FU_BAR_STAY */
static inline int fu_bar_frame(FuBar *b, int fullui_on, int ev,
			       unsigned long long now)
{
	if (!b->up)
		return FU_BAR_STAY;
	int r = !fullui_on ?
			FU_BAR_FULLUI_OFF :
		(ev & FU_EV_BACKGROUND) ?
			FU_BAR_BACKGROUND :
		(ev & FU_EV_CANCEL) ?
			FU_BAR_CANCEL :
		(ev & FU_EV_SWIPE) ?
			FU_BAR_SWIPE :
		(ev & FU_EV_TYPE_AGAIN) ?
			FU_BAR_TYPE_AGAIN :
		(ev & FU_EV_LINE_CLOSED) ?
			FU_BAR_LINE_CLOSED
			/* (r17f2, Onzozo) taps above the keyboard never close it: they go to the game and Full UI as ever (FU_EV_TAP ignored) */
			:
			FU_BAR_STAY;
	if (r)
		b->up = 0;
	return r;
}

/* Send: the field's text as the command to queue. A "/" line as it is; plain text said ("/s text"). Leading spaces
 * dropped, trailing ones too; a channel with nothing after it ("/p ", "/t name") sends nothing. 1 if there is a
 * command (in out). */
static inline int fu_compose_command(const char *text, char *out, size_t n)
{
	while (*text == ' ')
		++text;
	size_t len = strlen(text);
	while (len && text[len - 1] == ' ')
		--len;
	out[0] = 0;
	if (!len)
		return 0;
	if (text[0] != '/') {
		snprintf(out, n, "/s %.*s", (int)len, text);
		return 1;
	}
	/* a chat channel's prefix with nothing to say */
	static const char *CH[] = { "/s",     "/say",	     "/p",
				    "/party", "/l",	     "/linkshell",
				    "/l2",    "/linkshell2", "/sh",
				    "/shout", "/yell",	     "/em",
				    "/emote" };
	for (size_t i = 0; i < sizeof CH / sizeof CH[0]; ++i)
		if (len == strlen(CH[i]) && !strncmp(text, CH[i], len))
			return 0;
	if ((len == 2 && !strncmp(text, "/t", 2)) ||
	    (len == 5 && !strncmp(text, "/tell", 5)))
		return 0;
	if (!strncmp(text, "/t ", 3) || !strncmp(text, "/tell ", 6)) {
		size_t i = (size_t)(strchr(text, ' ') - text);
		while (i < len && text[i] == ' ')
			++i; /* the name */
		while (i < len && text[i] != ' ')
			++i;
		if (i >= len)
			return 0; /* "/t name": no message */
	}
	snprintf(out, n, "%.*s", (int)len, text);
	return 1;
}

/* (r17g, blocker: a search typed in the bar was said aloud) what the compose bar is open for. CHAT: the chat line and
 * commands (Send runs fu_compose_command through the command queue). FIELD: a field of Full UI's own (the log's / Menu's
 * / band's search): its text goes back to Full UI's Lua (xi.ui.compose_take) and NEVER to the command queue, whatever it
 * holds. Set by Lua each time it opens the bar (xi.ui.compose_purpose), back to CHAT whenever the bar goes away.
 * (typing lane) LINE: a game window's own text field (a delivery recipient, an AH search, a bazaar comment), the bar
 * opened by F.text_entry or by the game opening its input line itself. Never the command queue either. */
enum { FU_PURPOSE_CHAT = 0, FU_PURPOSE_FIELD = 1, FU_PURPOSE_LINE = 2 };
enum {
	FU_ROUTE_NONE = 0,
	FU_ROUTE_QUEUE = 1,
	FU_ROUTE_FIELD = 2,
	FU_ROUTE_LINE = 3
};

/* (typing lane) line mode: while the game's own input line is being typed in (xi_chat_typing: a window's text field,
 * or the chat line a hardware keyboard opened) the bar is that line's keyboard - every edit copied into it, Send its
 * Enter, the bar's close its Escape - and nothing goes through the command queue, so a name or a search can never be
 * said aloud. A search field of Full UI's own is never the game's line. */
static inline int fu_line_mode(int purpose, int line_typing)
{
	return purpose != FU_PURPOSE_FIELD && line_typing;
}

static inline int fu_compose_route(int purpose, int line_typing,
				   const char *text, char *cmd, size_t n)
{
	cmd[0] = 0;
	if (purpose == FU_PURPOSE_FIELD) {
		while (*text == ' ')
			++text;
		return *text ? FU_ROUTE_FIELD : FU_ROUTE_NONE;
	}
	if (fu_line_mode(purpose, line_typing)) {
		snprintf(
			cmd, n, "%s",
			text); /* into the game's line as typed; its Enter does the rest (empty: the game's own) */
		return FU_ROUTE_LINE;
	}
	if (purpose ==
	    FU_PURPOSE_LINE) /* the window's line is not open (closed, or never opened): Full UI says so, nothing sent */
	{
		while (*text == ' ')
			++text;
		return *text ? FU_ROUTE_FIELD : FU_ROUTE_NONE;
	}
	return fu_compose_command(text, cmd, n) ? FU_ROUTE_QUEUE :
						  FU_ROUTE_NONE;
}

/* the game's input line opened (xi_chat_typing 0 -> 1) under Full UI's iOS bar: what the bar does */
enum {
	FU_LINE_OPEN_SHOW =
		1, /* no bar up: it comes up in line mode with the line's text (the game opened a field) */
	FU_LINE_OPEN_BAR_TO_LINE =
		2, /* F.text_entry's bar already holds text typed before the line opened: copied in */
	FU_LINE_OPEN_LINE_TO_BAR =
		3, /* any other bar: the game's line is the truth, its text shown (a chat prefix dropped) */
};
static inline int fu_line_open_action(int bar_up, int purpose, int bar_text_len)
{
	if (!bar_up)
		return FU_LINE_OPEN_SHOW;
	if (purpose == FU_PURPOSE_LINE && bar_text_len > 0)
		return FU_LINE_OPEN_BAR_TO_LINE;
	return FU_LINE_OPEN_LINE_TO_BAR;
}
/* the game's input line closed (the window took the text, or Escape): 1 puts the bar away - a bar that came up for the
 * line or for a window's field; a chat bar the player had up before stays, back on the command queue */
static inline int fu_line_close_dismiss(int bar_up, int by_line, int purpose)
{
	return bar_up && (by_line || purpose == FU_PURPOSE_LINE);
}
/* the bar put away by the player while in line mode: the game's line closed too (its Escape), never left open with no
 * keyboard over it; not for the app going to the background (iOS takes the keyboard; the line waits) or Full UI going off
 * (SDL's keyboard takes the open line over) */
static inline int fu_line_escape_on_dismiss(int reason, int line_mode)
{
	return line_mode &&
	       (reason == FU_BAR_CANCEL || reason == FU_BAR_SWIPE ||
		reason == FU_BAR_TYPE_AGAIN);
}

/* after Send: the field keeps the channel ("/p ", "/l2 ", "/t name "), a command's line or plain say cleared */
static inline void fu_compose_keep(const char *t, char *keep, size_t n)
{
	keep[0] = 0;
	while (*t == ' ')
		++t;
	static const char *CH[] = { "/s ",	   "/p ",	   "/l ",
				    "/l2 ",	   "/sh ",	   "/yell ",
				    "/em ",	   "/say ",	   "/party ",
				    "/linkshell ", "/linkshell2 ", "/shout ",
				    "/emote " };
	for (size_t i = 0; i < sizeof CH / sizeof CH[0]; ++i)
		if (!strncmp(t, CH[i], strlen(CH[i])))
			snprintf(keep, n, "%s", CH[i]);
	if (!strncmp(t, "/t ", 3) || !strncmp(t, "/tell ", 6)) {
		const char *nm = strchr(t, ' ') + 1;
		while (*nm == ' ')
			++nm;
		const char *sp = strchr(nm, ' ');
		if (sp && (size_t)(sp - t) + 2 <= n)
			memcpy(keep, t, (size_t)(sp - t) + 1),
				keep[sp - t + 1] = 0;
	}
}
