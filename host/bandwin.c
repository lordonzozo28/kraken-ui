/* macOS: the bands' window. The touch panel's pages (xi.panel.page: the job bands, Trusts; gui.cpp)
 * in a window of their own beside the game's instead of over it, so it can sit anywhere, on another
 * screen too. It shows up once an addon adds a page, stays above the game's window and never takes
 * the keyboard from it (SDL_WINDOW_NOT_FOCUSABLE; a key that reaches it anyway goes on to the game).
 * The mouse in it is the panel's finger (xi_panel_touch), the wheel scrolls. Its close button hides
 * it; Cmd+Shift+B shows or hides it. Where it was and its size are kept in bandwin.txt in the data
 * folder. Drawn by gfx_metal.m (gfx_set_panel_window) after each of the game's frames. */
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if defined(__APPLE__) && TARGET_OS_OSX
#include <SDL3/SDL.h>
#include <SDL3/SDL_metal.h>
#include <stdio.h>

#include "../runtime/portable/winapi/user32.h"
#include "../runtime/portable/winapi/d3d8.h"
#include "../runtime/portable/gfx.h"
#include "addons/addons.h"
#include "modern.h"
#include "prefpath.h"

#define BAND_W \
	466 /* points: the phone's cover screen across, the bands drawn for it */
#define BAND_H 320

static SDL_Window *g_win;
static SDL_MetalView g_view;
static int g_shown, g_want = 1, g_failed;
static int g_fu_party,
	g_fu_down; /* Full UI: Cmd+Shift+P keeps the party list hidden; a press the crop took */
static int g_x = SDL_WINDOWPOS_UNDEFINED, g_y = SDL_WINDOWPOS_UNDEFINED,
	   g_w = BAND_W, g_h = BAND_H;

static void place_path(char *out, size_t n)
{
	char *pref = SDL_GetPrefPath(XI_PREF_ORG, XI_PREF_APP);
	snprintf(out, n, "%sbandwin.txt", pref ? pref : "");
	SDL_free(pref);
}

static void place_load(void)
{
	char path[1024];
	place_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (!f)
		return;
	int x, y, w, h, shown;
	if (fscanf(f, "%d %d %d %d %d", &x, &y, &w, &h, &shown) == 5 &&
	    w >= 160 && h >= 120 && w < 8000 && h < 8000)
		g_x = x, g_y = y, g_w = w, g_h = h, g_want = shown != 0;
	fclose(f);
}

static void place_save(void)
{
	if (!g_win)
		return;
	SDL_GetWindowPosition(g_win, &g_x, &g_y);
	SDL_GetWindowSize(g_win, &g_w, &g_h);
	char path[1024];
	place_path(path, sizeof path);
	FILE *f = fopen(path, "w");
	if (!f)
		return;
	fprintf(f, "%d %d %d %d %d\n", g_x, g_y, g_w, g_h, g_want);
	fclose(f);
}

static SDL_Window *game_window(void)
{
	return (SDL_Window *)user32_sdl_window(d3d8_window());
}

static void create(void)
{
	place_load();
	if (g_x ==
	    SDL_WINDOWPOS_UNDEFINED) /* first time: beside the game's window, to its right */
	{
		SDL_Window *game = game_window();
		int gx = 0, gy = 0, gw = 0;
		if (game) {
			SDL_GetWindowPosition(game, &gx, &gy);
			SDL_GetWindowSize(game, &gw, NULL);
			SDL_DisplayID d = SDL_GetDisplayForWindow(game);
			SDL_Rect r;
			if (d && SDL_GetDisplayUsableBounds(d, &r)) {
				g_x = gx + gw + 8 + g_w <= r.x + r.w ?
					      gx + gw + 8 :
					      r.x + r.w - g_w - 8;
				g_y = gy;
			}
		}
	}
	SDL_PropertiesID p = SDL_CreateProperties();
	SDL_SetStringProperty(p, SDL_PROP_WINDOW_CREATE_TITLE_STRING, "Bands");
	SDL_SetNumberProperty(p, SDL_PROP_WINDOW_CREATE_X_NUMBER, g_x);
	SDL_SetNumberProperty(p, SDL_PROP_WINDOW_CREATE_Y_NUMBER, g_y);
	SDL_SetNumberProperty(p, SDL_PROP_WINDOW_CREATE_WIDTH_NUMBER, g_w);
	SDL_SetNumberProperty(p, SDL_PROP_WINDOW_CREATE_HEIGHT_NUMBER, g_h);
	SDL_SetNumberProperty(p, SDL_PROP_WINDOW_CREATE_FLAGS_NUMBER,
			      (Sint64)(SDL_WINDOW_METAL | SDL_WINDOW_RESIZABLE |
				       SDL_WINDOW_HIGH_PIXEL_DENSITY |
				       SDL_WINDOW_ALWAYS_ON_TOP |
				       SDL_WINDOW_NOT_FOCUSABLE |
				       SDL_WINDOW_HIDDEN));
	g_win = SDL_CreateWindowWithProperties(p);
	SDL_DestroyProperties(p);
	if (!g_win) {
		fprintf(stderr, "[bandwin] no window: %s\n", SDL_GetError());
		g_failed = 1;
		return;
	}
	SDL_SetWindowMinimumSize(g_win, 200, 140);
	g_view = SDL_Metal_CreateView(g_win);
	if (!g_view || !SDL_Metal_GetLayer(g_view)) {
		fprintf(stderr, "[bandwin] no Metal layer: %s\n",
			SDL_GetError());
		SDL_DestroyWindow(g_win);
		g_win = NULL;
		g_failed = 1;
	}
}

static void show(int on)
{
	if (!g_win || on == g_shown)
		return;
	g_shown = on;
	if (on) {
		gfx_set_panel_window(SDL_Metal_GetLayer(g_view));
		SDL_ShowWindow(g_win);
	} else {
		gfx_set_panel_window(NULL);
		xi_panel_set_rect(0, 0, 0, 0, 1.0f);
		SDL_HideWindow(g_win);
	}
}

static void pump(void)
{
	if (g_failed)
		return;
	int pages = xi_panel_pages(),
	    fu = modern_fullui() >
		 0; /* Full UI: the window shows the game's window in front */
	if (g_fu_party && fu)
		modern_fullui_hide_party(); /* asked again each pump: stops (back in 2 s) when the pump does */
	if (!g_win && (pages > 0 || fu))
		create();
	if (!g_win)
		return;
	show(g_want && (pages > 0 || fu));
	if (!g_shown) {
		modern_fullui_band(0, 0, 0, 0, 1.0f, 0);
		return;
	}
	int pw = 0, ph = 0;
	SDL_GetWindowSizeInPixels(g_win, &pw, &ph);
	float den = SDL_GetWindowPixelDensity(g_win);
	modern_fullui_band(0, 0, pw, ph, den > 0.0f ? den : 1.0f, 1);
	float d = SDL_GetWindowPixelDensity(g_win);
	xi_panel_set_rect(0, 0, pw, ph, d > 0.0f ? d : 1.0f);
	xi_panel_set_area(
		0, 0, pw,
		ph); /* the crystal backdrop behind the page (assets/crystal/panel_bg) */
}

static int event(void *ev)
{
	SDL_Event *e = (SDL_Event *)ev;
	if (e->type == SDL_EVENT_KEY_DOWN && e->key.key == SDLK_B &&
	    !e->key.repeat && (e->key.mod & SDL_KMOD_GUI) &&
	    (e->key.mod & SDL_KMOD_SHIFT)) {
		g_want = !g_want;
		if (!g_win && g_want)
			g_failed = 0;
		place_save();
		return 1;
	}
	if (e->type == SDL_EVENT_KEY_DOWN && e->key.key == SDLK_P &&
	    !e->key.repeat && (e->key.mod & SDL_KMOD_GUI) &&
	    (e->key.mod & SDL_KMOD_SHIFT) && modern_fullui() > 0) {
		g_fu_party = !g_fu_party;
		fprintf(stderr, "[fullui] Cmd+Shift+P: party list %s\n",
			g_fu_party ? "kept hidden" : "let back");
		return 1;
	}
	if (!g_win || SDL_GetWindowFromEvent(e) != g_win)
		return 0;
	float d = SDL_GetWindowPixelDensity(g_win);
	if (d <= 0.0f)
		d = 1.0f;
	switch (e->type) {
	case SDL_EVENT_MOUSE_MOTION:
		if (g_fu_down &&
		    modern_fullui_touch(0, e->motion.x * d, e->motion.y * d))
			return 1;
		xi_panel_touch(0, e->motion.x * d, e->motion.y * d);
		return 1;
	case SDL_EVENT_MOUSE_BUTTON_DOWN:
	case SDL_EVENT_MOUSE_BUTTON_UP:
		/* Full UI: a click on the game's window shown here is the game's (modern_fullui_click), its
         * release too */
		if (e->button.button == SDL_BUTTON_LEFT &&
		    e->type == SDL_EVENT_MOUSE_BUTTON_DOWN &&
		    modern_fullui_touch(1, e->button.x * d, e->button.y * d)) {
			g_fu_down = 1;
			return 1;
		}
		if (e->button.button == SDL_BUTTON_LEFT &&
		    e->type == SDL_EVENT_MOUSE_BUTTON_UP && g_fu_down) {
			g_fu_down = 0;
			modern_fullui_touch(2, e->button.x * d,
					    e->button.y * d);
			return 1;
		}
		if (e->button.button == SDL_BUTTON_LEFT)
			xi_panel_touch(
				e->type == SDL_EVENT_MOUSE_BUTTON_DOWN ? 1 : 2,
				e->button.x * d, e->button.y * d);
		return 1;
	case SDL_EVENT_MOUSE_WHEEL:
		xi_panel_touch(3, e->wheel.x, e->wheel.y);
		return 1;
	case SDL_EVENT_WINDOW_MOUSE_LEAVE:
		xi_panel_touch(0, -1e9f, -1e9f); /* nothing stays hovered */
		return 1;
	case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
		g_want = 0;
		place_save();
		return 1;
	case SDL_EVENT_WINDOW_MOVED:
	case SDL_EVENT_WINDOW_RESIZED:
		place_save();
		return 1;
	case SDL_EVENT_KEY_DOWN:
	case SDL_EVENT_KEY_UP: {
		SDL_Window *game = game_window();
		if (!game)
			return 1;
		e->key.windowID =
			SDL_GetWindowID(game); /* typed here: the game's */
		return 0;
	}
	case SDL_EVENT_TEXT_INPUT: {
		SDL_Window *game = game_window();
		if (!game)
			return 1;
		e->text.windowID = SDL_GetWindowID(game);
		return 0;
	}
	default:
		return 1; /* its own focus, exposure and the rest: not the game's window's */
	}
}

void bandwin_init(void)
{
	user32_side_pump = pump;
	user32_side_event = event;
}
#else
void bandwin_init(void)
{
}
#endif
