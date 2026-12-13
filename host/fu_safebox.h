/* fu_safebox.h (12-11h, Onzozo's 15:14 phone: the game's menu column under iOS's clock, its help line cut, its party box
 * shown beside the menu, the Status pages' content panes masked): pure rules, no SDL, no guest (tests/fullui_safebox_test.c).
 *
 * 1. Where the game's interface goes while Full UI is on. The game draws its whole interface into the menu target (gfx
 *    +0x1e0) and lays that over the picture as one quad. With Full UI on, that quad is fitted (uniform scale, its own
 *    aspect, centred) into the clear rect: the safe area, with the phone's floors (the turned screen's sides, the home
 *    indicator, the status items' column). No game window can then land under the clock, island, hinge or home
 *    indicator. The 3D scene stays full-bleed. Everything that maps the menu target to the screen follows the one box:
 *    d3d8 records where the quad lands (d3d8_fullui_composite -> xi.ui.menu_map: our keep-off rects, row taps, the
 *    cluster), the pass mask maps through it, user32 maps the finger back through it (the game's cursor).
 * (A game menu session - a window the game owns in front - is no longer masked at all: the game's whole interface draws,
 * and the Touch Controller comes up for it: fu_session.h.) */
#pragma once
#include <string.h>

typedef struct {
	float x0, y0, x1, y1;
} FuBox;

typedef struct {
	float win_w, win_h; /* the window, points */
	float safe_x, safe_y, safe_w,
		safe_h; /* the platform's safe area, points (w 0: none known) */
	float sb_x, sb_y, sb_w,
		sb_h; /* iOS's status bar frame, points (w 0: hidden or not known) */
	int phone; /* a phone or tablet (iOS): the floors below apply */
	float foot; /* (hot-flap) a game menu session: the Touch Controller's strip along the
                                               * foot, points (0 none) - one box for the whole session, either mode */
} FuClearIn;

enum {
	FU_SIDE_FLOOR =
		47, /* the turned phone's side insets (island one side, rounded corners both) */
	FU_FOOT_FLOOR = 21, /* the home indicator, turned */
	FU_COL_FLOOR =
		84, /* the turned inner screen's column of status items, when iOS gives no frame (xi_ui_float) */
	FU_COL_W =
		130, /* (hot-flap) that column as Onzozo's phone draws it: top right, about 130 x 210 points (the clock, */
	FU_COL_H =
		210, /* the record dot, Wi-Fi, the battery ring) - kept off by its side or its foot, the bigger box */
	FU_SB_PAD = 6,
};

static inline float fu_maxf(float a, float b)
{
	return a > b ? a : b;
}
static inline float fu_minf(float a, float b)
{
	return a < b ? a : b;
}

/* the largest box of aspect mw:mh inside c, centred in it */
static inline FuBox fu_fit(FuBox c, float mw, float mh)
{
	FuBox b = c;
	float cw = c.x1 - c.x0, ch = c.y1 - c.y0;
	if (!(cw > 0) || !(ch > 0) || !(mw > 0) || !(mh > 0))
		return b;
	float k = fu_minf(cw / mw, ch / mh), w = mw * k, h = mh * k;
	b.x0 = c.x0 + (cw - w) * 0.5f, b.y0 = c.y0 + (ch - h) * 0.5f;
	b.x1 = b.x0 + w, b.y1 = b.y0 + h;
	return b;
}

/* The clear rect (points) and the menu target's box in it: the target (mw x mh) fitted into the clear rect cut to the
 * presented rect p (where the back buffer is on the window). A status column (not a strip across the top) is kept off
 * by its side or by its foot, whichever leaves the bigger box. Returns the box in points. */
static inline FuBox fu_menu_box_pts(const FuClearIn *in, FuBox p, float mw,
				    float mh)
{
	float W = in->win_w, H = in->win_h, l = 0, t = 0, r = 0, b = 0;
	if (in->safe_w > 0 && in->safe_h > 0) {
		l = fu_maxf(0, in->safe_x), t = fu_maxf(0, in->safe_y);
		r = fu_maxf(0, W - (in->safe_x + in->safe_w)),
		b = fu_maxf(0, H - (in->safe_y + in->safe_h));
	}
	int land = W > H;
	float alt_t =
		-1.0f; /* the status column kept off by its foot instead of its side (-1: no column) */
	float alt_r = r, alt_l = l;
	if (in->phone && land) {
		l = fu_maxf(l, FU_SIDE_FLOOR), r = fu_maxf(r, FU_SIDE_FLOOR),
		b = fu_maxf(b, FU_FOOT_FLOOR);
		if (in->foot > 0.0f && in->foot < H * 0.5f)
			b = fu_maxf(
				b,
				in->foot); /* (hot-flap) the session's strip: the box above it in both modes */
		alt_r = r, alt_l = l;
		float sx = in->sb_x, sy = in->sb_y, sw = in->sb_w,
		      sh = in->sb_h;
		if (sw <= 0 &&
		    H >= 600) /* (hot-flap) the inner screen turned, no frame from iOS: its column as Onzozo's phone draws it */
			sx = W - FU_COL_W, sy = 0, sw = FU_COL_W, sh = FU_COL_H;
		int strip = sw >= W - 2.0f && sy <= 1.0f;
		if (sw > 0 && sh > 0 && !strip) {
			if (sx + sw * 0.5f > W * 0.5f)
				r = fu_maxf(r, W - sx + FU_SB_PAD);
			else
				l = fu_maxf(l, sx + sw + FU_SB_PAD);
			alt_t = fu_maxf(t, sy + sh + FU_SB_PAD);
		}
	}
	FuBox c = { fu_maxf(l, p.x0), fu_maxf(t, p.y0), fu_minf(W - r, p.x1),
		    fu_minf(H - b, p.y1) };
	FuBox box = fu_fit(c, mw, mh);
	if (alt_t >= 0.0f) {
		FuBox c2 = { fu_maxf(alt_l, p.x0), fu_maxf(alt_t, p.y0),
			     fu_minf(W - alt_r, p.x1), fu_minf(H - b, p.y1) };
		FuBox b2 = fu_fit(c2, mw, mh);
		if (b2.x1 - b2.x0 > box.x1 - box.x0)
			box = b2;
	}
	return box;
}

/* ... as fractions of the presented rect p (what the back buffer's pixels are): out x0 y0 x1 y1. 0: the box is the whole
 * presented rect (nothing to fit: leave the interface as it is) */
static inline int fu_menu_box(const FuClearIn *in, FuBox p, float mw, float mh,
			      float out[4])
{
	float pw = p.x1 - p.x0, ph = p.y1 - p.y0;
	if (!(pw > 0) || !(ph > 0))
		return 0;
	FuBox b = fu_menu_box_pts(in, p, mw, mh);
	out[0] = (b.x0 - p.x0) / pw, out[1] = (b.y0 - p.y0) / ph,
	out[2] = (b.x1 - p.x0) / pw, out[3] = (b.y1 - p.y0) / ph;
	if (out[0] <= 0.001f && out[1] <= 0.001f && out[2] >= 0.999f &&
	    out[3] >= 0.999f)
		return 0;
	return 1;
}

/* a menu-target rect (pixels) through the box (fractions of p) to points */
static inline FuBox fu_map_rect(const float box[4], FuBox p, float mw, float mh,
				float x0, float y0, float x1, float y1)
{
	float pw = p.x1 - p.x0, ph = p.y1 - p.y0;
	FuBox r = { p.x0 + (box[0] + (box[2] - box[0]) * x0 / mw) * pw,
		    p.y0 + (box[1] + (box[3] - box[1]) * y0 / mh) * ph,
		    p.x0 + (box[0] + (box[2] - box[0]) * x1 / mw) * pw,
		    p.y0 + (box[1] + (box[3] - box[1]) * y1 / mh) * ph };
	return r;
}
