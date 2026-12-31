/*
 * The game's own interface: hide its windows by name, or let them draw but
 * drop what they draw (mute), for a mod that draws its own in their place.
 * A hidden window keeps its logic and still takes keys, but the pointer
 * passes through it to what is drawn there.
 *
 * A window's name is the last 8 characters of its layout's, such as
 * "logwindo" for "menu    logwindo". "compass" is the compass and the clock
 * beside it. FFXI_WINDOW_NAMES=1 logs each name as it first draws.
 * FFXI_HIDE_WINDOWS hides a comma list of them ("all" for every one).
 *
 * A build without the window sites (host/svc/sites.py) hides nothing, and
 * gameui_ready says so.
 */
#ifndef XI_SVC_GAMEUI_H
#define XI_SVC_GAMEUI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
	GAMEUI_PASS, /* no opinion: the hide list decides */
	GAMEUI_SHOW,
	GAMEUI_HIDE,
	GAMEUI_MUTE, /* draws, so its side effects run, but nothing shows */
};

/* 1 if this build can hide windows. */
int gameui_ready(void);
/* Adds a comma list of names to the hide list, or takes them off it. */
void gameui_hide(const char *names);
void gameui_show(const char *names);
/*
 * A test asked for each window as it draws, first added first. The first
 * that does not pass decides. win is the window's guest address.
 * 0, or -1 if full.
 */
int gameui_add_test(int (*fn)(const char *name, uint32_t win));
/* Starts noting when a window draws, hidden or not. */
void gameui_watch(const char *name);
/* 1 if a watched window drew in the last quarter second, else 0. */
int gameui_window_up(const char *name);
/*
 * Draws the compass with its anchor at x, y in interface pixels. The
 * compass sits about 68 left of x and 60 above y, the clock 26 below y.
 * x below 0 gives the game back its own place.
 */
void gameui_compass_at(int x, int y);
/*
 * Where a stand-in for the compass, such as a minimap, goes: its left edge
 * and its bottom, as parts of the game's width and height. The touch
 * layout sets it beside the stick. left below 0: no place is set.
 * gameui_compass_spot returns 1 and the place when one is set.
 */
void gameui_compass_spot_set(float left, float bottom);
int gameui_compass_spot(float *left, float *bottom);
/*
 * Gets the text a muted lobby window draws: its name, the line's number in
 * this draw, and the guest address of the Shift-JIS text.
 */
void gameui_text_sink(void (*fn)(const char *name, int n, uint32_t text));
/*
 * Decides the windows nothing else has an opinion on, after the tests and
 * the hide list. NULL for none.
 */
void gameui_set_rest(int (*fn)(const char *name, uint32_t win));
/*
 * Gets each sprite a muted window draws: the window, the sprite, both guest
 * addresses, where it goes in interface pixels, and its colour. The sprite
 * is 0 once, before the window's first.
 */
void gameui_sprite_sink(void (*fn)(uint32_t win, uint32_t sprite, int x, int y,
				   uint32_t colour));

/* The same for lines of the chat's font: n bytes of text, or 0 for all. */
void gameui_line_sink(void (*fn)(uint32_t win, int x, int y, uint32_t text,
				 int n, uint32_t colour));

/* Reads FFXI_HIDE_WINDOWS and FFXI_WINDOW_NAMES (svc_init). */
void gameui_init(void);

#ifdef __cplusplus
}
#endif

#endif
