/* fu_matte.h - (matte) the matte black pad's places (header only, no SDL: tests/host/fullui/fullui_strip_test.c).
 *
 * The pad is one painting: a plate 1536 by 1024 units (assets/crystal/matte/panel_bg.png, 2048 by 1365) with the screen's glass and
 * bezel on top (rows 0 to 505) and the pad's body under it (rows 505 to 1024), every control painted in it at rest. The
 * plate fills the screen's width and stands on its foot; the band's height is whatever is left above the body, the
 * screen's glass grown or cut in its plain black rows (ios_main.c ios_pad_plate) so no pixel of the rest is stretched.
 * The controls' places below are measured off the plate, in its units. */
#pragma once

#define FM_W 1536.0f
#define FM_H 1024.0f
#define FM_BODY 505.0f /* the pad's body from this row down */
#define FM_CUT0 230.0f /* the glass's plain rows: FM_CUT0..FM_CUT1 may go, FM_GROW is the row that repeats */
#define FM_CUT1 316.0f
#define FM_GROW 300.0f
/* the band inside the glass: in from the plate's sides, down from its top, up from the body */
#define FM_IN_X 70.0f
#define FM_BAND_UNITS 480.0f /* the band's width in its own units, inside the glass, on every screen */
#define FM_IN_TOP 54.0f
#define FM_IN_FOOT 32.0f
/* the keys' row: Run and three slots, then Type (wider); half sizes */
#define FM_KEY_Y 566.0f
#define FM_KEY_HW 115.0f
#define FM_KEY_HH 31.0f
static const float FM_KEY_X[4] = { 175.0f, 449.0f, 725.0f, 1001.0f };
#define FM_KEY_ICON_DX 74.0f /* a key's round icon: left of its centre by this, its radius */
#define FM_KEY_ICON_R 23.0f
#define FM_TYPE_X 1322.0f
#define FM_TYPE_Y 565.0f
#define FM_TYPE_HW 162.0f
#define FM_TYPE_HH 38.0f
/* the D-pad's well and the face buttons' */
#define FM_DPAD_X 243.0f
#define FM_PAD_Y 822.0f
#define FM_DPAD_R 180.0f
#define FM_DPAD_OFF 100.0f
#define FM_DPAD_BR 55.0f
#define FM_FACE_X 1292.0f
#define FM_FACE_R 176.0f
#define FM_FACE_OFF 104.0f
#define FM_FACE_BR 62.0f
#define FM_FACE_ART 66.0f /* the button's picture, half its side */
/* the sticks: their wells' centres and radius, and how far a thumb moves for a full tilt */
#define FM_STICK_LX 610.0f
#define FM_STICK_RX 926.0f
#define FM_STICK_Y 785.0f
#define FM_WELL_R 150.0f
#define FM_STICK_R 80.0f
/* a finger this close to the screen's foot starts no stick: the system's swipe up begins there */
#define FM_EDGE_CLEAR 24.0f
/* the corners: More at the left, the mode switch at the right */
#define FM_CORNER_Y 968.0f
#define FM_MORE_X 55.0f
#define FM_MODE_X 1481.0f
#define FM_CORNER_R 34.0f

typedef struct {
	float u; /* points a plate unit */
	float x0; /* the plate's left */
	float y0; /* the plate's row 0, were the band the plate's own height (the body's top is y0 + FM_BODY * u) */
} FuMatte;

/* the plate across sw from sx, standing on foot */
static inline FuMatte fu_matte(float sx, float sw, float foot)
{
	FuMatte m;
	m.u = sw / FM_W;
	m.x0 = sx;
	m.y0 = foot - FM_H * m.u;
	return m;
}
static inline float fm_x(const FuMatte *m, float px)
{
	return m->x0 + px * m->u;
}
static inline float fm_y(const FuMatte *m, float py)
{
	return m->y0 + py * m->u;
}
/* the band's rows of the plate (505 when the band is as tall as the painting's screen) for a band this many points
 * tall above the body */
static inline float fm_band_rows(const FuMatte *m, float band_pts)
{
	return m->u > 0.0f ? band_pts / m->u : FM_BODY;
}
/* the picture's rows for that band, as up to three runs: plate rows src0..src1 drawn over dst0..dst1, rows down from
 * the band's top (the runs meet, the last ends at band_rows + FM_H - FM_BODY). A taller band repeats the glass's plain
 * row (the middle run); a shorter one leaves plain rows out; shorter still, the picture loses its top. */
typedef struct {
	float src0, src1, dst0, dst1;
} FmRun;
static inline int fm_plate_runs(float band_rows, FmRun *r)
{
	float delta = band_rows - FM_BODY, span = FM_CUT1 - FM_CUT0;
	int n = 0;
	float at = 0.0f;
	if (delta >= 0.0f) {
		r[n++] = (FmRun){ 0.0f, FM_GROW, 0.0f, FM_GROW };
		if (delta > 0.0f)
			r[n++] = (FmRun){ FM_GROW, FM_GROW + 1.0f, FM_GROW, FM_GROW + delta };
		at = FM_GROW + delta;
		r[n++] = (FmRun){ FM_GROW, FM_H, at, at + FM_H - FM_GROW };
	} else if (-delta <= span) {
		float end = FM_CUT1 + delta;
		r[n++] = (FmRun){ 0.0f, end, 0.0f, end };
		r[n++] = (FmRun){ FM_CUT1, FM_H, end, end + FM_H - FM_CUT1 };
	} else {
		float lose = -delta - span; /* off the top */
		if (lose < FM_CUT0) {
			r[n++] = (FmRun){ lose, FM_CUT0, 0.0f, FM_CUT0 - lose };
			at = FM_CUT0 - lose;
			r[n++] = (FmRun){ FM_CUT1, FM_H, at, at + FM_H - FM_CUT1 };
		} else {
			float from = FM_CUT1 + (lose - FM_CUT0);
			if (from > FM_BODY)
				from = FM_BODY;
			r[n++] = (FmRun){ from, FM_H, 0.0f, FM_H - from };
		}
	}
	return n;
}
