/* ios_compose.h - (round 17) Full UI's native compose bar (ios_compose.m): a UITextField on a bar riding the
 * system keyboard; host64.c's chat_keyboard drives it on the game's thread. iOS only. */
#pragma once
#include <stddef.h>

enum {
	IOS_COMPOSE_EDIT =
		1, /* the field's text changed: copy it into the game's line */
	IOS_COMPOSE_KEY =
		2, /* a key bar key for the game (Tab, Shift+Tab, Up, Down), the text copied first */
	IOS_COMPOSE_AWAY =
		3, /* swiped down: the keyboard away, the line left open */
	IOS_COMPOSE_CANCEL = 4, /* Cancel: Escape (the line closed) */
	IOS_COMPOSE_SEND =
		5, /* Send / Return: (r17f1c) the text run through the command queue */
	IOS_COMPOSE_BACKGROUND =
		6, /* (r17f1c) the app to the background: the bar away */
	IOS_COMPOSE_BAR_H =
		52, /* points over the keyboard (touch.c keeps FU_COMPOSE_ROOM for it) */
};

typedef struct SDL_Window SDL_Window;
void ios_compose_show(SDL_Window *win, int on, const char *text);
int ios_compose_active(void);
float ios_compose_bar_top(
	void); /* (r17j) the bar's top (points, the game view's), 0 unknown */
void ios_compose_enable(int on);
int ios_compose_enabled(void);
int ios_compose_take(char *text, size_t n, int *key, int *shift);
void ios_compose_set_text(const char *text);
/* (typing lane) the bar dressed for what it is open for (fu_type.h FU_PURPOSE_*): chat = the channel menu, "Message",
 * Send; a field = the label in the chip (no channel menu), the placeholder, no autocorrect, Search (a search of Full
 * UI's) or Done (a game window's line) on the return key. Any thread; applied on UIKit's. */
void ios_compose_mode(int purpose, const char *label, const char *placeholder);
int ios_compose_key(int scancode, int shift);
void ios_compose_early(
	void); /* (r17f1) shown at once on Type: held for the line to open */
int ios_compose_early_pending(void);
void ios_compose_early_done(void);
