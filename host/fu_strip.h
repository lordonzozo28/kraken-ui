/* fu_strip.h - (strip) Touch Controller in landscape as a strip along the screen's foot (header only, no SDL:
 * tests/fullui_strip_test.c).
 *
 * Onzozo, 9 Dec: "touch controller mode ... for horizontal, maybe it's just a bottom 1/6 of the screen". The game's
 * picture above the strip (display_fit_set_strip), the controls in it, every touch target at least FU_STRIP_TAP
 * points:
 *
 *   | stick | Full UI + D-pad (an upside-down T) | the band: one row of tiles, its bar above them | face diamond | Utility / Type |
 *
 * (hot-strip, Onzozo 11 Dec: "i'd like the face buttons to stay in the star formation") the face buttons are the
 * portrait pad's diamond: North over South in the middle column, West and East either side of it half a row down,
 * their centres at +-(r + gap) across and +-(r + gap) / 2 up and down from the diamond's centre (the strip holds two
 * rows, so the star is squat; no two overlap). The Full UI button (the Kraken's emblem, "Full UI" under it: Touch
 * again in one tap, touch.c C_KRAKEN) in the D-pad's empty top-left corner; Type (the chat line and iOS's keyboard)
 * under Utility at the right edge. The diamond is a column wider than the 2 x 2 was: the band holds 7 tiles on the
 * Duo's inner screen, 6 on a phone, 3 on the cover screen turned (4 before).
 *
 * The stick floats from where the thumb lands in its zone (as the portrait pad's). The strip is FU_STRIP_FRAC of the
 * window's height, or the least that holds two rows of FU_STRIP_TAP where that share is too low (the Duo's cover
 * screen turned: 466 points, a sixth is 78; two rows need 100).
 *
 * The band's tiles: the band addons' own (xi_band / xi_strip.lua) in the panel the host gives them (band); the
 * addons' page area is that rect less gui.cpp's window padding (FU_STRIP_PAD_W, FU_STRIP_PAD_H) and less xi_land's
 * bar (FU_STRIP_BAR); fu_strip_grid is the same rule as xi_strip.lua's grid (change both).
 */
#pragma once
#include <math.h>

enum {
	FU_STRIP_TAP = 44, /* Apple's smallest touch target, points */
	FU_STRIP_GAP = 4, /* between two buttons of a block */
	FU_STRIP_PAD =
		6, /* the strip's top to its buttons (room for the gems' spikes and the rings) */
	FU_STRIP_FOOT =
		16, /* (hot-swap, Onzozo 11 Dec 6:58 pm: Type and X cut at the foot) under the buttons: the home
                            * indicator and the display's rounded corners */
	FU_STRIP_SPACE = 6, /* between the blocks */
	FU_STRIP_BAR = 24, /* xi_land's bar (L.BAR 22) and the 2 under it */
	FU_STRIP_PAD_W =
		6, /* gui.cpp's root window padding (s.WindowPadding 6, 4) */
	FU_STRIP_PAD_H = 4,
	FU_STRIP_TGAP = 3, /* xi_land's L.GAP between tiles */
	FU_STRIP_MAX_COLS = 10,
	FU_STRIP_MIN_TILES =
		4, /* the band's least on a phone or the Duo's inner screen; the cover turned holds 3 */
};
#define FU_STRIP_FRAC (1.0f / 6.0f)

typedef struct {
	float x, y, w, h;
} FuRect;

/* (hot-art, Onzozo 11 Dec on 12-11h: "What happened to the face button and other button art. Also I want the ui to be
 * stroked outline") Only the strip's background is Full UI's glass (fu_skins.h); its buttons keep crystal's art (a
 * job's with Job pad skins on): the face buttons crystal's painted gems (assets/crystal/face_*.png) filling their
 * place, the stick's base crystal's mythril bezel (stick_left.png), the D-pad, Utility, Type and the Full UI button
 * crystal's indigo glass with its violet rim (touch_fs's own look, as before e4e18d1f). Every one of them gets a
 * stroked outline: a ring FU_STRIP_STROKE_PT wide, FU_STRIP_STROKE_GAP_PT outside the art's own rim, white at
 * FU_STRIP_STROKE_ALPHA, the theme's accent (#0a84ff, whole) while pressed (gfx GFX_TOUCH_STROKE). Tune them here. */
#define FU_STRIP_STROKE_PT 1.75f /* the ring's width, points */
#define FU_STRIP_STROKE_GAP_PT \
	1.0f /* between the art's rim and the ring's inner edge, points */
#define FU_STRIP_STROKE_ALPHA \
	0.7f /* white at 70% at rest; pressed: the accent at 100% */
#define FU_STRIP_GEM_K \
	1.08f /* a face gem's half-size over its place's half-side (its spikes a little past it) */
#define FU_STRIP_GEM_RIM \
	0.82f /* the gem pictures' round silver rims, of their half-size (face_*.png: a circle fit, 0.76 - 0.80
                                     * from about their centres; the triangle's the widest) */
#define FU_STRIP_STICK_K \
	1.1f /* the stick's bezel's half-size over the stick's reach (fits the strip's two rows) */
#define FU_STRIP_STICK_RIM \
	0.89f /* stick_left.png's round rim, of its half-size (a circle fit: 0.889) ... */
#define FU_STRIP_STICK_OX \
	(-0.043f) /* ... its centre that much left of the picture's, of its half-size ... */
#define FU_STRIP_STICK_OY 0.092f /* ... and that much below it */
#define FU_STRIP_KRAKEN_K \
	0.9f /* gfx_metal's strip Full UI button: its body 0.9 of the place */
#define FU_STRIP_BODY_K \
	0.92f /* the D-pad's, Utility's and Type's glass bodies, of their place: room for the ring
                                     * between two of a block (FU_STRIP_GAP apart; the targets stay whole) */

/* the stroke's centre line for a round body of radius body (points): just outside the rim, half the ring's width on */
static inline float fu_strip_stroke_r(float body)
{
	return body + FU_STRIP_STROKE_GAP_PT + FU_STRIP_STROKE_PT * 0.5f;
}

/* the ring's outer edge for a place r points across: 0 a glass body (the D-pad, Utility, Type), 1 a face gem, 2 the
 * Full UI button; the stick's for its reach: fu_strip_stick_ring (touch.c draws them so: tests check they keep apart) */
static inline float fu_strip_ring_out(float r, int what)
{
	float body = r * 0.5f *
		     (what == 1 ? FU_STRIP_GEM_K * FU_STRIP_GEM_RIM :
		      what == 2 ? FU_STRIP_KRAKEN_K :
				  FU_STRIP_BODY_K);
	return fu_strip_stroke_r(body) + FU_STRIP_STROKE_PT * 0.5f;
}
static inline float fu_strip_stick_ring(float stick_r)
{
	return fu_strip_stroke_r(stick_r * FU_STRIP_STICK_K *
				 FU_STRIP_STICK_RIM) +
	       FU_STRIP_STROKE_PT * 0.5f +
	       stick_r * FU_STRIP_STICK_K *
		       fabsf(FU_STRIP_STICK_OY); /* (its centre below the picture's) */
}

typedef struct {
	float top,
		h; /* the strip: its top (the picture's foot) and height, points */
	float r; /* a button's side */
	FuRect stick; /* where a thumb starts the move stick */
	float stick_r; /* the stick's reach */
	FuRect dpad[4]; /* up, down, left, right */
	FuRect face[4]; /* north, south, west, east: the diamond */
	float face_cx, face_cy, face_dx,
		face_dy; /* the diamond's centre and its arms (north / south at cy -+ dy, west / east at cx -+ dx) */
	FuRect fullui; /* (hot-strip) back to Full UI: (12-11l) left of Utility / Type */
	FuRect util, type;
	int fullui_right; /* (12-11l) 1: Full UI beside Utility / Type; 0: the D-pad's top-left corner (narrow screens) */
	FuRect band; /* the band's panel (xi_panel_set_rect) */
	FuRect tiles; /* the band's tiles' area as its addons get it (less the padding and the bar) */
	int cols, rows; /* the band's grid: tiles a row, rows (1) */
	float tile_w, tile_h;
	int ok; /* every target at least FU_STRIP_TAP, the band at least one tile */
} FuStrip;

/* the strip's height for a window win_h points high (landscape) */
static inline float fu_strip_height(float win_h)
{
	float want = roundf(win_h * FU_STRIP_FRAC),
	      least = 2.0f * FU_STRIP_TAP + FU_STRIP_GAP + 2.0f * FU_STRIP_PAD;
	return (want > least ? want : least) + FU_STRIP_FOOT;
}

/* the band's grid in an area w x h (xi_strip.lua's S.grid: change both): as many tiles of at least FU_STRIP_TAP a
 * row as fit, one row, a tile no taller than 1.25 its width */
static inline void fu_strip_grid(float w, float h, int *cols, int *rows,
				 float *tw, float *th)
{
	int c = (int)floorf((w + FU_STRIP_TGAP) /
			    (FU_STRIP_TAP + FU_STRIP_TGAP));
	if (c > FU_STRIP_MAX_COLS)
		c = FU_STRIP_MAX_COLS;
	if (c < 1)
		c = 1;
	float cw = floorf((w - (float)(c - 1) * FU_STRIP_TGAP) / (float)c),
	      ch = floorf(h);
	if (ch > floorf(cw * 1.25f))
		ch = floorf(cw * 1.25f);
	*cols = c, *rows = 1, *tw = cw, *th = ch;
}

/* The strip for a window W x H points whose safe area runs from sx, sw wide (its sides: the island's) */
static inline void fu_strip_layout(float W, float H, float sx, float sw,
				   FuStrip *s)
{
	(void)W;
	const float g = FU_STRIP_GAP, sp = FU_STRIP_SPACE;
	s->h = fu_strip_height(H);
	s->top = H - s->h;
	const float hb =
		s->h -
		FU_STRIP_FOOT; /* the buttons' height: the foot kept clear */
	float r = floorf((hb - 2.0f * FU_STRIP_PAD - g) * 0.5f);
	s->r = r;
	float y0 = s->top + FU_STRIP_PAD +
		   floorf((hb - 2.0f * FU_STRIP_PAD - (2.0f * r + g)) * 0.5f),
	      y1 = y0 + r + g;
	/* left: the stick's zone, then the D-pad */
	float x = sx, sz = floorf(W * 0.11f);
	if (sz < 80.0f)
		sz = 80.0f;
	if (sz > 110.0f)
		sz = 110.0f;
	s->stick = (FuRect){ x, y0, sz, 2.0f * r + g };
	s->stick_r = r * 0.9f;
	x += sz + sp;
	s->dpad[0] = (FuRect){ x + r + g, y0, r, r }; /* up */
	s->dpad[1] = (FuRect){ x + r + g, y1, r, r }; /* down */
	s->dpad[2] = (FuRect){ x, y1, r, r }; /* left */
	s->dpad[3] = (FuRect){ x + 2.0f * (r + g), y1, r, r }; /* right */
	/* (12-11l, Onzozo's mark 12 Dec 9:23 am) the D-pad a plain cross: the Full UI button moved to the right-hand group */
	x += 3.0f * r + 2.0f * g + sp;
	/* right (hot-swap, Onzozo 11 Dec 6:58 pm: the star and Utility / Type swapped): the face diamond at the edge under the
     * right thumb (three columns wide, as the D-pad), Utility over Type left of it (Type: the chat line and iOS's keyboard) */
	float xr = sx + sw;
	{
		const float dx = r + g, dy = (r + g) * 0.5f,
			    cx = xr - 1.5f * r - g, cy = y0 + dy + r * 0.5f;
		s->face_cx = cx, s->face_cy = cy, s->face_dx = dx,
		s->face_dy = dy;
		s->face[0] = (FuRect){ cx - r * 0.5f, cy - dy - r * 0.5f, r,
				       r }; /* north, the top */
		s->face[1] = (FuRect){ cx - r * 0.5f, cy + dy - r * 0.5f, r,
				       r }; /* south, the foot */
		s->face[2] = (FuRect){ cx - dx - r * 0.5f, cy - r * 0.5f, r,
				       r }; /* west, the left */
		s->face[3] = (FuRect){ cx + dx - r * 0.5f, cy - r * 0.5f, r,
				       r }; /* east, the right */
	}
	xr -= 3.0f * r + 2.0f * g + sp;
	s->util = (FuRect){ xr - r, y0, r, r };
	s->type = (FuRect){ xr - r, y1, r, r };
	xr -= r + sp;
	/* (12-11l) the Full UI return button (the Kraken's emblem, labelled): left of Utility / Type, centred between their rows;
     * on a screen too narrow for that and 3 band tiles (the Duo's cover), the D-pad's empty top-left corner as before */
	{
		float tw = (xr - r - sp) - x - 2.0f * FU_STRIP_PAD_W;
		int c3 = tw + FU_STRIP_TGAP >=
			 3.0f * (FU_STRIP_TAP + FU_STRIP_TGAP);
		if (c3) {
			s->fullui = (FuRect){ xr - r,
					      floorf(y0 + (r + g) * 0.5f), r,
					      r };
			xr -= r + sp;
		} else
			s->fullui = (FuRect){ x - (3.0f * r + 2.0f * g + sp),
					      y0, r, r };
		s->fullui_right = c3;
	}
	/* the band: the whole strip's height between them */
	s->band = (FuRect){
		x, s->top, xr - x, hb
	}; /* (hot-swap) the foot left clear under it too */
	s->tiles = (FuRect){ x + FU_STRIP_PAD_W,
			     s->top + FU_STRIP_PAD_H + FU_STRIP_BAR,
			     s->band.w - 2.0f * FU_STRIP_PAD_W,
			     hb - 2.0f * FU_STRIP_PAD_H - FU_STRIP_BAR };
	fu_strip_grid(s->tiles.w, s->tiles.h, &s->cols, &s->rows, &s->tile_w,
		      &s->tile_h);
	s->ok = r >= FU_STRIP_TAP && s->band.w > 0.0f &&
		s->tile_w >= FU_STRIP_TAP && s->tile_h >= FU_STRIP_TAP &&
		s->stick.w >= FU_STRIP_TAP;
}

/* a point in a rect */
static inline int fu_strip_in(const FuRect *r, float x, float y)
{
	return x >= r->x && y >= r->y && x < r->x + r->w && y < r->y + r->h;
}

/* the strip's saved choice (Documents/touch-land.txt): "strip" (the default, no file) or "classic" (layout B) */
static inline int fu_strip_parse(const char *s)
{
	while (s && (*s == ' ' || *s == '\t'))
		++s;
	if (!s || !*s)
		return 1;
	return !(s[0] == 'c' || s[0] == 'C' || s[0] == 'o' || s[0] == '0');
}
