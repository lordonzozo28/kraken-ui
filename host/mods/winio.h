/*
 * Any window of the game's, read for the Windows card (windows.cpp): the
 * ones no other card stands in for. Game thread.
 *
 * The window still opens, runs and draws, but nothing it draws shows. Its
 * rows come from its layout, and its words from the glyphs it draws. A row
 * is picked through the window's own input, as a confirm on it does.
 *
 * XI_MODS_WINLOG=1 logs each window's rows and words when they change.
 */
#ifndef MOD_WINIO_H
#define MOD_WINIO_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
	WINIO_ROWS = 64,
	WINIO_TEXTS = 160,
	WINIO_WINS = 6,
	WINIO_TEXT = 200,
	WINIO_HELP = 200,
};

struct winio_row {
	int id; /* the row's number, from 1 */
	int x, y, w, h; /* interface pixels, as are the words' places */
	int dim; /* the game greys it and refuses it */
	int tab; /* a page arrow or a tab at the window's edge */
	char help[WINIO_HELP]; /* its help line, UTF-8 */
};

/* A run of glyphs drawn on one line, or a picture's words. */
struct winio_text {
	int x, y, w;
	uint32_t colour; /* 0xAARRGGBB, 0x80 is full */
	int picture;
	char s[WINIO_TEXT]; /* UTF-8 */
};

struct winio_win {
	uint32_t win;
	char name[9];
	char title[48]; /* the caption in its frame's picture */
	int x, y, w, h;
	int focus; /* it takes the keys */
	int cursor; /* row number */
	int total, shown; /* its scroll bar, 0 without one */
	int nrows, ntexts;
	struct winio_row row[WINIO_ROWS];
	struct winio_text text[WINIO_TEXTS];
};

/* Starts (1) or stops (0) standing in for the game's windows. */
void winio_on(int up);
/*
 * The windows up, the one with the keys first. 0 when there is none to
 * stand in for. They stay valid until the next call.
 */
int winio_read(const struct winio_win **out);
/* The game's help line for the window with the keys, UTF-8, or "". */
void winio_help(char *out, size_t cap);
/* 1 when the keys are with no window, or one that shows as the game's. */
int winio_alone(void);
/* 1 when the keys are with the window comments are typed in. */
int winio_comment(void);
/* Confirms the row, as a tap on it in the game's window does. */
void winio_pick(const struct winio_win *w, int row);
/* The game's cancel on the window. */
void winio_cancel(const struct winio_win *w);

#ifdef __cplusplus
}
#endif

#endif
