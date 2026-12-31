/* Sizes the game for its screen on iOS and Android. See display_fit.h. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "display_fit.h"

enum {
	MIN_UI_W =
		640, /* web port's floor. Game windows need at least 512x448. */
	MIN_UI_H = 480,
	MAX_UI_H = 1200, /* above this, interface text is too small to read */
};

void display_policy(const DisplayIn *in, DisplayOut *out)
{
	float d = in->density > 0.0f ? in->density : 1.0f;
	int sx = in->safe_x, sy = in->safe_y, sw = in->safe_w, sh = in->safe_h;
	if (sw <= 0 || sh <= 0) /* no safe area: the window */
		sx = 0, sy = 0, sw = in->win_w, sh = in->win_h;
	if (sw <= 0 || sh <= 0)
		sw = 1280, sh = 720;
	/* split (portrait, or a laptop's fold): the game in the top of the safe area, the panel below it */
	if (in->portrait_game > 0.0f && in->portrait_game < 1.0f)
		sh = (int)lround(sh * (double)in->portrait_game);
	/* the back buffer: the safe area's pixels, scaled down to the budget */
	double px = d;
	if (in->max_pixels > 0 && (double)sw * sh * d * d > in->max_pixels)
		px = sqrt(in->max_pixels / ((double)sw * sh));
	int w = (int)lround(sw * px), h = (int)lround(sh * px);
	out->w = (w < 320 ? 320 : w) & ~1;
	out->h = (h < 240 ? 240 : h) & ~1;
	/* Interface: ui_points points per pixel, within the size limits. */
	double u = in->ui_points > 0.0f ? in->ui_points : 1.0;
	if (sh / u > MAX_UI_H)
		u = (double)sh / MAX_UI_H;
	if (sw / u < MIN_UI_W || sh / u < MIN_UI_H)
		u = fmin((double)sw / MIN_UI_W, (double)sh / MIN_UI_H);
	out->menu_w = (int)lround(sw / u) & ~1;
	out->menu_h = (int)lround(sh / u) & ~1;
	/* The player's UI Scale wins if the interface keeps 640x480. */
	if (in->ui_scale > 0.0f) {
		int mw = (int)lround(out->w / in->ui_scale) & ~1,
		    mh = (int)lround(out->h / in->ui_scale) & ~1;
		if (mw >= MIN_UI_W && mh >= MIN_UI_H)
			out->menu_w = mw, out->menu_h = mh;
	}
	out->rect_x = (int)lround(sx * d), out->rect_y = (int)lround(sy * d);
	out->rect_w = (int)lround(sw * d), out->rect_h = (int)lround(sh * d);
	/* Whole points can round past the edge, and Vulkan refuses that. */
	if (in->px_w > 0 && out->rect_x + out->rect_w > in->px_w)
		out->rect_w = in->px_w - out->rect_x;
	if (in->px_h > 0 && out->rect_y + out->rect_h > in->px_h)
		out->rect_h = in->px_h - out->rect_y;
}

#ifndef DISPLAY_FIT_POLICY_ONLY
#include <SDL3/SDL.h>

#include "../runtime/portable/winapi/d3d8.h"
#include "../runtime/portable/gfx.h"
#include "../runtime/portable/winapi/k32.h"
#include "modern.h"
#include "../runtime/portable/winapi/user32.h"
#ifdef __ANDROID__
void android_overlay_present_rect(int x, int y, int w,
				  int h); /* android_overlay.c */
#endif

#define SETTINGS_KEY \
	"HKEY_LOCAL_MACHINE\\SOFTWARE\\PlayOnlineUS\\SquareEnix\\FinalFantasyXI"

static SDL_Window *g_window;
static DisplayIn g_last;
static float g_coords =
	1.0f; /* window units per point: iOS uses points, Android pixels */
int touch_game_mode(void); /* touch.c */
static float g_scale; /* the player's UI Scale, set by display_fit_scale */
static DisplayOut g_last_out; /* where the game is presented now (display_fit_menu_box) */
static int g_last_ok;

/*
 * Reads the window's current state. FFXI_MAX_PIXELS and FFXI_UI_POINTS
 * override the defaults. A phone (under 600 points high) gets about
 * 2.4 MP, two thirds of its native pixels, since it runs hot and on
 * battery. An iPad gets 4 MP.
 */
static int read_window(SDL_Window *win, DisplayIn *in)
{
	memset(in, 0, sizeof *in);
	int cw = 0, ch = 0, pw = 0, ph = 0;
	SDL_GetWindowSize(win, &cw, &ch);
	SDL_GetWindowSizeInPixels(win, &pw, &ph);
	if (cw <= 0 || ch <= 0)
		return 0;
#ifdef __ANDROID__
	float k = SDL_GetDisplayContentScale(
		SDL_GetDisplayForWindow(win)); /* a point is a dp */
	g_coords = k > 0.0f ? k : 1.0f;
#endif
	in->win_w = (int)lroundf((float)cw / g_coords),
	in->win_h = (int)lroundf((float)ch / g_coords);
	in->density = (float)pw / (float)in->win_w;
	in->px_w = pw;
	in->px_h = ph;
	SDL_Rect safe;
	int laptop = display_fit_laptop(in->win_w, in->win_h);
	int portrait = in->win_h > in->win_w ||
		       laptop; /* a laptop: split as portrait is, at the fold */
	if (SDL_GetWindowSafeArea(win, &safe)) {
		if (laptop) /* the safe area's sides, its top down to the foot */
			in->safe_x = (int)lroundf((float)safe.x / g_coords),
			in->safe_y = (int)lroundf((float)safe.y / g_coords),
			in->safe_w = (int)lroundf((float)safe.w / g_coords),
			in->safe_h = in->win_h - in->safe_y;
		else if (portrait) /* down only: the Dynamic Island above, the full width, the panel over the home indicator */
			in->safe_x = 0,
			in->safe_y = (int)lroundf((float)safe.y / g_coords),
			in->safe_w = in->win_w,
			in->safe_h = in->win_h - in->safe_y;
		else /* across only: the full height, the home indicator over the game's foot as in any full-screen
              * game, bars only beside it */
			in->safe_x = (int)lroundf((float)safe.x / g_coords),
			in->safe_y = 0,
			in->safe_w = (int)lroundf((float)safe.w / g_coords),
			in->safe_h = in->win_h;
	}
	in->portrait_game = portrait ? display_fit_portrait_game() : 0.0f;
	if (laptop) /* the game down to the fold */
		in->portrait_game = in->safe_h > 0 ? ((float)in->win_h * 0.5f -
						      (float)in->safe_y) /
							     (float)in->safe_h :
						     0.5f;
	/* Edge to edge (FFXI_KEEP_BARS=1: as before): the game under the status bar and the Dynamic Island
     * too, no black bars, its split (the panel's top, display_fit_panel_top) where it was */
	if (!getenv("FFXI_KEEP_BARS") && in->safe_w > 0 && in->safe_h > 0) {
		/* the game's foot, in points from the window's top: where touch.c's panel starts */
		float top =
			portrait ?
				display_fit_panel_top(in->win_w, in->win_h,
						      (float)in->safe_y) :
				display_fit_land_floor(
					in->win_w,
					in->win_h); /* (round 15) turned, typing: the picture above the bar */
		in->safe_x = 0, in->safe_y = 0, in->safe_w = in->win_w,
		in->safe_h = in->win_h;
		in->portrait_game = top > 0.0f ? top / (float)in->win_h : 0.0f;
	}
#ifdef __ANDROID__
	{
		/* the navigation bar's rows: some devices (the AYN Thor) keep them black over every app,
		 * bar hidden or not, so the picture ends above them */
		extern int android_foot_inset(void); /* android_overlay.c */
		int foot = (int)ceilf((float)android_foot_inset() /
				      (in->density > 0.0f ? in->density : 1.0f));
		if (!portrait && foot > 0 && foot < in->win_h / 4 &&
		    in->safe_h > 0)
			in->safe_h = SDL_min(in->safe_h,
					     in->win_h - in->safe_y - foot);
	}
#endif
#ifdef FFXI_MOBILE
	/* Game mode upright: no pad below, so the game sits in the middle. */
	if (portrait && !laptop && touch_game_mode() && !modern_pregame() &&
	    in->portrait_game > 0.0f && in->portrait_game < 1.0f) {
		int h = (int)lroundf((float)in->safe_h * in->portrait_game);
		in->safe_y += (in->safe_h - h) / 2, in->safe_h = h;
		in->portrait_game = 0.0f;
	}
#endif
	const char *e = getenv("FFXI_UI_POINTS");
	in->ui_points = e ? (float)atof(e) : 1.0f;
	e = getenv("FFXI_MAX_PIXELS");
	int short_side = in->win_w < in->win_h ? in->win_w : in->win_h;
	in->max_pixels = e ? atof(e) : short_side < 600 ? 2.4e6 : 4.0e6;
	in->ui_scale = g_scale;
	return 1;
}

void display_fit_start(void *sdl_window, const char *data_dir)
{
	g_window = (SDL_Window *)sdl_window;
	g_scale = modern_saved_ui_scale(data_dir);
	DisplayIn in;
	DisplayOut o;
	if (!g_window || !read_window(g_window, &in))
		return;
	display_policy(&in, &o);
	reg_set_dword(SETTINGS_KEY, "0001", (uint32_t)o.w);
	reg_set_dword(SETTINGS_KEY, "0002", (uint32_t)o.h);
	reg_set_dword(SETTINGS_KEY, "0037", (uint32_t)o.menu_w);
	reg_set_dword(SETTINGS_KEY, "0038", (uint32_t)o.menu_h);
	fprintf(stderr,
		"[display] %dx%d points at %.2f, safe %dx%d at %d,%d: the game at %dx%d, the interface %dx%d\n",
		in.win_w, in.win_h, in.density, in.safe_w, in.safe_h, in.safe_x,
		in.safe_y, o.w, o.h, o.menu_w, o.menu_h);
}

void display_fit_frame(void)
{
	DisplayIn in;
	if (!g_window) /* signed in from the command line, no sign-in window: the game's own */
		g_window = (SDL_Window *)user32_sdl_window(d3d8_window());
	if (!g_window || !read_window(g_window, &in) ||
	    !memcmp(&in, &g_last, sizeof in))
		return;
	g_last = in;
	DisplayOut o;
	display_policy(&in, &o);
	g_last_out = o, g_last_ok = 1;
	fprintf(stderr,
		"[display] now %dx%d pt, safe %dx%d at %d,%d, game share %.3f: the game %dx%d into %d,%d %dx%d\n",
		in.win_w, in.win_h, in.safe_w, in.safe_h, in.safe_x, in.safe_y,
		in.portrait_game, o.w, o.h, o.rect_x, o.rect_y, o.rect_w,
		o.rect_h);
	modern_window_size(o.w, o.h, o.menu_w, o.menu_h);
	gfx_set_present_rect(o.rect_x, o.rect_y, o.rect_w, o.rect_h);
	/* Map the pointer through the same rectangle. */
	float c = g_coords / in.density;
	user32_set_view((float)o.rect_x * c, (float)o.rect_y * c,
			(float)o.rect_w * c, (float)o.rect_h * c);
#ifdef __ANDROID__
	android_overlay_present_rect(o.rect_x, o.rect_y, o.rect_w,
				     o.rect_h); /* wallpaper around it */
#endif
	fprintf(stderr,
		"[display] presented into %dx%d at %d,%d of the drawable; the game %dx%d, the interface %dx%d\n",
		o.rect_w, o.rect_h, o.rect_x, o.rect_y, o.w, o.h, o.menu_w,
		o.menu_h);
}
#include "fu_safebox.h"
#include "fu_strip.h"
/* (hot-flap) a game menu session open (modern.c fu_sess_frame): the picture keeps its size under the Touch Controller's
 * strip (display_fit_land_floor: the game never re-lays its windows) and the game's interface goes into the box above
 * the strip in both modes - one box for the whole session */
static SDL_AtomicInt g_sess;
void display_fit_set_session(int on)
{
	SDL_SetAtomicInt(&g_sess, on ? 1 : 0);
}
#ifdef FFXI_IOS
void ios_native_status_bar(
	float out[4]); /* ios_native.m: iOS's status bar frame, the layer's points (0 w: hidden) */
#endif
/* (12-11h) Full UI on: the menus' target's box on the back buffer (fractions), fitted into the clear rect (fu_safebox.h);
 * 0: none (the interface as the game lays it). Read on the game's thread each frame; iOS's status bar frame asked
 * at most once a second (its answer comes from UIKit's thread, a frame or so late). */
int display_fit_menu_box(float mw, float mh, float out[4], float info[12])
{
	if (!g_window || !g_last_ok || !(g_last.density > 0.0f))
		return 0;
	FuClearIn c;
	memset(&c, 0, sizeof c);
	c.win_w = (float)g_last.win_w, c.win_h = (float)g_last.win_h;
	SDL_Rect safe;
#ifdef __ANDROID__
	extern int touch_dual_on(void);
	if (touch_dual_on()) /* the handheld's top screen: bars hidden, no notch, the whole of it */
		safe = (SDL_Rect){ 0, 0, 0, 0 };
	else
#endif
	if (SDL_GetWindowSafeArea(g_window, &safe) && safe.w > 0 && safe.h > 0)
		c.safe_x = (float)safe.x / g_coords,
		c.safe_y = (float)safe.y / g_coords,
		c.safe_w = (float)safe.w / g_coords,
		c.safe_h = (float)safe.h / g_coords;
#ifdef FFXI_IOS
	static float sb[4];
	static uint64_t sb_at;
	uint64_t now = SDL_GetTicks();
	if (!sb_at || now - sb_at >= 1000)
		sb_at = now, ios_native_status_bar(sb);
	c.sb_x = sb[0], c.sb_y = sb[1], c.sb_w = sb[2], c.sb_h = sb[3];
	c.phone = 1;
#endif
	if (SDL_GetAtomicInt(&g_sess) && c.win_w > c.win_h &&
	    !display_fit_laptop(g_last.win_w, g_last.win_h))
		c.foot = fu_strip_height(c.win_h);
	float d = g_last.density;
	FuBox p = { (float)g_last_out.rect_x / d, (float)g_last_out.rect_y / d,
		    (float)(g_last_out.rect_x + g_last_out.rect_w) / d,
		    (float)(g_last_out.rect_y + g_last_out.rect_h) / d };
	if (info) {
		FuBox b = fu_menu_box_pts(&c, p, mw, mh);
		info[0] = c.win_w, info[1] = c.win_h, info[2] = c.safe_x,
		info[3] = c.safe_y, info[4] = c.safe_w, info[5] = c.safe_h;
		info[6] = c.sb_x, info[7] = c.sb_y, info[8] = b.x0,
		info[9] = b.y0, info[10] = b.x1, info[11] = b.y1;
	}
	return fu_menu_box(&c, p, mw, mh, out);
}
/* the presented rect, points (x0 y0 x1 y1); 0 not known */
int display_fit_presented(float out[4])
{
	if (!g_last_ok || !(g_last.density > 0.0f))
		return 0;
	float d = g_last.density;
	out[0] = (float)g_last_out.rect_x / d,
	out[1] = (float)g_last_out.rect_y / d;
	out[2] = (float)(g_last_out.rect_x + g_last_out.rect_w) / d,
	out[3] = (float)(g_last_out.rect_y + g_last_out.rect_h) / d;
	return 1;
}
float display_fit_portrait_game(void)
{
	const char *e = getenv("FFXI_PORTRAIT_GAME");
	float f = e ? (float)atof(e) : 0.5f;
	return f > 0.2f && f <= 1.0f ? f : 0.5f;
}

static SDL_AtomicInt
	g_hinge; /* display_fit_hinge's status, from UIKit's thread */

void display_fit_hinge(int status, float angle)
{
	if (SDL_GetAtomicInt(&g_hinge) != status)
		fprintf(stderr, "[display] hinge %s, %.0f degrees\n",
			status == 1 ? "closed" :
			status == 2 ? "partly open" :
			status == 3 ? "fully open" :
				      "unknown",
			angle * 57.2958f);
	SDL_SetAtomicInt(&g_hinge, status);
}

int display_fit_laptop(int win_w, int win_h)
{
	if (getenv("FFXI_LAPTOP")) /* testing without a fold: FFXI_LAPTOP=1 */
		return win_w > win_h && atoi(getenv("FFXI_LAPTOP")) != 0;
	return win_w > win_h && SDL_GetAtomicInt(&g_hinge) == 2;
}

static SDL_AtomicInt g_keyboard; /* display_fit_set_keyboard: points x 16 */

void display_fit_set_keyboard(float height)
{
	SDL_SetAtomicInt(&g_keyboard,
			 height > 0.0f ? (int)(height * 16.0f) : 0);
}

float display_fit_keyboard(void)
{
	return (float)SDL_GetAtomicInt(&g_keyboard) / 16.0f;
}

enum {
	TYPING_PAD =
		150, /* points of touch controls kept above iOS's keyboard */
};

static SDL_AtomicInt g_floor; /* display_fit_set_floor: points x 16 */

/* Full UI's floating layout (touch.c): the picture down to the pad's top (points; 0 as before) */
void display_fit_set_floor(float pt)
{
	SDL_SetAtomicInt(&g_floor, pt > 0.0f ? (int)(pt * 16.0f) : 0);
}

float display_fit_panel_top(int win_w, int win_h, float safe_y)
{
	float base = display_fit_panel_top_base(win_w, win_h, safe_y),
	      fl = (float)SDL_GetAtomicInt(&g_floor) / 16.0f;
	float kb = display_fit_keyboard();
	/* (round 14) Full UI's drawer model (touch.c layout_drawer): a floor at the window's foot, the picture whole */
	/* (round 17) and with the keyboard up: it covers the picture (Onzozo: "it doesn't smush the page"), never resizes it */
	if (fl >= (float)win_h && base > 0.0f &&
	    !display_fit_laptop(win_w, win_h))
		return 0.0f;
	if (fl > base && base > 0.0f && fl < (float)win_h && kb <= 0.0f &&
	    !display_fit_laptop(win_w, win_h))
		return fl;
	/* (step B) Full UI typing (touch.c layout_float_typing): the picture down to the compose bar over the
     * keyboard; a floor under the keyboard's top (the pad's, laid out before it rose) is not one */
	if (kb > 0.0f && fl > base && base > 0.0f && fl <= (float)win_h - kb &&
	    !display_fit_laptop(win_w, win_h))
		return fl;
	return base;
}

/* (round 15) Full UI's drawer model turned, iOS's keyboard up (touch.c layout_drawer): the picture down to the compose
 * bar's room above the keyboard, not under the keys (the character hidden behind them); 0 otherwise, as before */
static SDL_AtomicInt g_strip; /* display_fit_set_strip: points x 16 */

void display_fit_set_strip(float pt)
{
	SDL_SetAtomicInt(&g_strip, pt > 0.0f ? (int)(pt * 16.0f) : 0);
}

float display_fit_strip(void)
{
	return (float)SDL_GetAtomicInt(&g_strip) / 16.0f;
}

float display_fit_land_floor(int win_w, int win_h)
{
	float fl = (float)SDL_GetAtomicInt(&g_floor) / 16.0f,
	      kb = display_fit_keyboard();
	if (win_w > win_h && kb > 0.0f && fl > 120.0f &&
	    fl <= (float)win_h - kb && !display_fit_laptop(win_w, win_h))
		return fl;
	/* (strip) Touch Controller turned: the picture above the strip along the foot (never more than half the window) */
	float st =
		SDL_GetAtomicInt(&g_sess) ?
			0.0f :
			display_fit_strip(); /* (hot-flap) a session: the picture whole */
	if (win_w > win_h && st > 0.0f && st < (float)win_h * 0.5f &&
	    !display_fit_laptop(win_w, win_h))
		return (float)win_h - st;
	return 0.0f;
}

float display_fit_panel_top_base(int win_w, int win_h, float safe_y)
{
	(void)safe_y;
	if (display_fit_laptop(win_w, win_h))
		return (float)win_h * 0.5f;
	if (win_h > win_w && display_fit_portrait_game() < 1.0f) {
		/* the game the window's top share (half, FFXI_PORTRAIT_GAME), edge to edge under the status bar;
         * shorter while the keyboard is up, the controls above it */
		float top = (float)win_h * display_fit_portrait_game(),
		      kb = display_fit_keyboard();
		if (kb > 0.0f && top > (float)win_h - kb - TYPING_PAD)
			top = fmaxf((float)win_h * 0.28f,
				    (float)win_h - kb - TYPING_PAD);
		return top;
	}
	return 0.0f;
}

void display_fit_scale(float scale)
{
	g_scale = scale > 0.0f ? scale : 0.0f;
}
#endif
