/*
 * Sizes the game for its screen on iOS and Android
 * (docs/platforms/ios-dev.md). The back buffer uses the safe area's
 * pixels within a pixel budget. The interface uses about ui_points points
 * per pixel, between 640x480 and 1200 lines (the web port's rule,
 * platforms/web/hud.js). The game is presented into the safe area.
 */
#pragma once

typedef struct DisplayIn {
	int win_w, win_h; /* the window, in points */
	float density; /* pixels per point */
	int safe_x, safe_y, safe_w, safe_h; /* the safe area, in points */
	float ui_points; /* points per interface pixel the player wants */
	double max_pixels; /* the back buffer's budget */
	float ui_scale; /* buffer pixels per UI pixel; 0 for the fit */
	/*
	 * A split window (portrait, or a foldable half open like a laptop):
	 * the share of the safe area's height the game takes, at its top; the
	 * rest is a panel for the touch controls. 0 for the whole safe area.
	 */
	float portrait_game;
	int px_w, px_h; /* the window, in pixels; 0 when not known */
} DisplayIn;

typedef struct DisplayOut {
	int w, h; /* the back buffer */
	int menu_w, menu_h; /* the interface */
	int rect_x, rect_y, rect_w,
		rect_h; /* where it is presented, in the drawable's pixels */
} DisplayOut;

/* The sizes for a screen (no SDL: tests/host/display_fit_test.c). */
void display_policy(const DisplayIn *in, DisplayOut *out);

/*
 * Takes the sign-in window and writes the game's first size to the
 * registry before the game reads it: 0001/0002 the back buffer, 0037/0038
 * the interface. Uses the UI Scale saved in data_dir's modern.cfg, if the
 * player picked one.
 */
void display_fit_start(void *sdl_window, const char *data_dir);
/*
 * Called each frame from host64's present hook. When the window size or
 * safe area changes, it resizes the game (modern_window_size), presents
 * it into the safe area and maps the pointer to match.
 */
void display_fit_frame(void);
/*
 * Sets the player's UI Scale (Config > Display). It overrides the fit's
 * interface size. 0 uses the fit. display_fit_start reads the saved value
 * from modern.cfg.
 */
void display_fit_scale(float scale);
/* A portrait window's split (FFXI_PORTRAIT_GAME, default 0.5): the share of the safe area's height the
 * game is presented in, at its top. touch.c lays its controls out in the panel below it. */
float display_fit_portrait_game(void);
/* A foldable's hinge (host/ios_hinge.m: UIHingeInteraction): 0 unknown or none, 1 closed, 2 partly
 * open, 3 fully open; its angle in radians. */
void display_fit_hinge(int status, float angle);
/* Half open in a landscape window ("laptop": the fold across the screen's middle): the game above the
 * fold, the touch controls below it. */
int display_fit_laptop(int win_w, int win_h);
/* Where a split window's panel for the touch controls starts, in points (the game above it): portrait,
 * display_fit_portrait_game of the safe area under its top; a laptop, the fold. 0: no split (the game
 * fills the safe area). safe_y is the safe area's top. */
float display_fit_panel_top(int win_w, int win_h, float safe_y);
/* the split as it is without Full UI's floating layout (touch.c lays the pad out from it), and that
 * layout's floor: the picture down to there (points; 0 as before) while the keyboard is down */
float display_fit_panel_top_base(int win_w, int win_h, float safe_y);
/* (round 15) turned, typing in Full UI's drawer model: the picture's foot above the compose bar (points), else 0 */
float display_fit_land_floor(int win_w, int win_h);
void display_fit_set_floor(float pt);
/* (strip) Touch Controller turned (touch.c layout_strip): the strip's height along the foot, points (0: none, the
 * picture the whole window as before); the picture above it (display_fit_land_floor) */
void display_fit_set_strip(float pt);
float display_fit_strip(void);
/* iOS's keyboard (host/ios_hinge.m): its height over the window in points, 0 when it is down. While it
 * is up a portrait window's game is shorter, the touch controls between it and the keyboard. */
void display_fit_set_keyboard(float height);
float display_fit_keyboard(void);
/* (12-11h) Full UI on: where the game's whole interface (the menus' target, mw x mh) goes: x0 y0 x1 y1, fractions of the
 * back buffer, fitted uniformly into the safe area with the phone's floors (host/fu_safebox.h). 0: as the game lays it.
 * info (or NULL): win w h, safe x y w h, status bar x y, the box in points x0 y0 x1 y1 (the self-check's log line) */
int display_fit_menu_box(float mw, float mh, float out[4], float info[12]);
int display_fit_presented(float out[4]);
/* (hot-flap) a game menu session open: the picture whole under the strip, the interface's box above it (one box) */
void display_fit_set_session(int on);
