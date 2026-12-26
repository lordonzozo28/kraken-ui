/* Full UI's tiles for a lifted window (host/modern.c, fullui_frame): where each of the window's items goes
 * in the band (points) and where its lettering, cut from the menu target, is drawn (the band's pixels).
 * Pure (no game, no SDL) so tests/fullui_layout_test.c can check it: every crop inside its own tile,
 * every tile inside the view (round 7, Onzozo: "the menus are not aligned with the touch area").
 *
 *   alert  a short choice (floating layout): the choices 48 tall (less when the room is short), side by
 *          side when alert_cols is 2, under a title_h title; no Back cell (modern.c adds the close)
 *   grid   as few columns as keep the tiles 44 tall (140 wide), at most 3; Back the last cell; a page of
 *          them around the cursor when they cannot all fit
 * A crop (q): x, y, w, h in the band's pixels (px, py its origin, sc its pixels a point), then u, v, uw, vh
 * of the menu target. Each is clipped to its tile (the uv cut by the same fraction): never outside it. */
#ifndef FULLUI_LAYOUT_H
#define FULLUI_LAYOUT_H

#define FU_LAYOUT_NT 40

#include <string.h>

typedef struct FuLayoutIn {
	int alert, n, alert_cols,
		cursor_i; /* cursor_i: the item index the cursor is on (-1 none) */
	const int (*rects)
		[4]; /* each item's rect in the menus' pixels: x0, y0, x1, y1 */
	const int *
		has_cap; /* each item: 1 when it has a fixed caption (no crop) */
	float W, H, T, pad, gap, title_h, alert_cw;
	float px, py, sc; /* the band's origin (pixels), its pixels a point */
	unsigned mw, mh; /* the menu target's size */
	int one_col; /* (round 9) a list of names: one column, paged by height */
} FuLayoutIn;

typedef struct FuLayout {
	int nt; /* tiles */
	float tile[FU_LAYOUT_NT][4]; /* x, y, w, h: points */
	int src[FU_LAYOUT_NT]; /* each tile's item (an index into rects) */
	int nq;
	float q[FU_LAYOUT_NT][8]; /* crops */
	int qtile[FU_LAYOUT_NT]; /* each crop's tile */
	int back; /* grid: Back's cell (back_r) */
	float back_r[4];
	float step; /* a drag's step: a tile's height and the gap */
} FuLayout;

/* a crop clipped to a tile (both converted to the band's pixels); 0 when nothing of it is left */
static inline int fu_layout_clip(float *q, const float *tile, float px,
				 float py, float sc)
{
	float tx0 = px + tile[0] * sc, ty0 = py + tile[1] * sc,
	      tx1 = px + (tile[0] + tile[2]) * sc,
	      ty1 = py + (tile[1] + tile[3]) * sc;
	float x0 = q[0], y0 = q[1], x1 = q[0] + q[2], y1 = q[1] + q[3];
	if (q[2] <= 0.0f || q[3] <= 0.0f)
		return 0;
	float cx0 = x0 < tx0 ? tx0 : x0, cy0 = y0 < ty0 ? ty0 : y0,
	      cx1 = x1 > tx1 ? tx1 : x1, cy1 = y1 > ty1 ? ty1 : y1;
	if (cx1 <= cx0 || cy1 <= cy0)
		return 0;
	float fu = q[6] / q[2], fv = q[7] / q[3]; /* uv a pixel */
	q[4] += (cx0 - x0) * fu, q[5] += (cy0 - y0) * fv;
	q[6] = (cx1 - cx0) * fu, q[7] = (cy1 - cy0) * fv;
	q[0] = cx0, q[1] = cy0, q[2] = cx1 - cx0, q[3] = cy1 - cy0;
	return 1;
}

static inline void fu_layout_crop(FuLayout *o, const FuLayoutIn *in, int i,
				  float dx, float dy, float s)
{
	const int *r = in->rects[i];
	float iw = (float)(r[2] - r[0]), ih = (float)(r[3] - r[1]), sc = in->sc;
	if (iw <= 0.0f || ih <= 0.0f || !in->mw || !in->mh)
		return;
	float *qq = o->q[o->nq];
	qq[0] = in->px + dx * sc, qq[1] = in->py + dy * sc, qq[2] = iw * s * sc,
	qq[3] = ih * s * sc;
	qq[4] = (float)r[0] / (float)in->mw,
	qq[5] = (float)r[1] / (float)in->mh;
	qq[6] = iw / (float)in->mw, qq[7] = ih / (float)in->mh;
	if (fu_layout_clip(qq, o->tile[o->nt], in->px, in->py, sc))
		o->qtile[o->nq++] = o->nt;
}

static inline void fu_layout(FuLayout *o, const FuLayoutIn *in)
{
	float W = in->W, H = in->H, T = in->T, pad = in->pad, gap = in->gap;
	int n = in->n < FU_LAYOUT_NT ? in->n : FU_LAYOUT_NT;
	o->nt = o->nq = o->back = 0;
	o->step = 0.0f;
	if (n <= 0)
		return;
	if (in->alert) {
		int cols = in->alert_cols == 2 ? 2 : 1,
		    rows = (n + cols - 1) / cols;
		float AW = W - 2 * pad, tw = cols == 2 ? in->alert_cw : AW,
		      th = 48.0f;
		float room =
			H - 2 * pad - in->title_h -
			(float)(rows - 1) *
				gap; /* (the card's room: shorter tiles, never past it) */
		if ((float)rows * th > room)
			th = room / (float)rows;
		th = th < 24.0f ? 24.0f : th;
		for (int i = 0; i < n; ++i) {
			float x = pad + (float)(i % cols) * (tw + gap),
			      y = T + pad + in->title_h +
				  (float)(i / cols) * (th + gap);
			if (y + th > T + H + 0.01f)
				break; /* (no room left at all: the rest not drawn, the drag still reaches them) */
			float *tr = o->tile[o->nt];
			tr[0] = x, tr[1] = y, tr[2] = tw, tr[3] = th;
			o->src[o->nt] = i;
			if (!in->has_cap[i]) {
				const int *r = in->rects[i];
				float iw = (float)(r[2] - r[0]),
				      ih = (float)(r[3] - r[1]);
				if (iw > 0.0f && ih > 0.0f) {
					float s = th * 0.55f / ih;
					if (iw * s > tw - 24.0f)
						s = (tw - 24.0f) / iw;
					fu_layout_crop(o, in, i,
						       x + (tw - iw * s) * 0.5f,
						       y + (th - ih * s) * 0.5f,
						       s);
				}
			}
			o->nt++;
		}
		o->step = th + gap;
		return;
	}
	float AW = W - 2 * pad, AH = H - 2 * pad, th = 0.0f;
	int cells = n + 1, cols = 1, rows = 1, first = 0, shown = n;
	for (cols = 1; cols <= (in->one_col ? 1 : 3); ++cols) {
		rows = (cells + cols - 1) / cols;
		th = (AH - (float)(rows - 1) * gap) / (float)rows;
		/* (round 8) six rows at most while another column fits (a long list of short rows: two columns,
         * the popover as wide as they need - touch.c sizes it to modern.c's fu_need_w) */
		if ((th >= 44.0f && rows <= 6) ||
		    (AW - (float)cols * gap) / (float)(cols + 1) < 140.0f ||
		    in->one_col)
			break;
	}
	cols = cols > 3 ? 3 : cols;
	if (th < 44.0f) /* a page */
	{
		rows = (int)((AH + gap) / (44.0f + gap));
		rows = rows < 1 ? 1 : rows;
		int per = rows * cols - 1, ci = 0;
		per = per < 1 ? 1 : per;
		if (in->cursor_i >= 0 && in->cursor_i < n)
			ci = in->cursor_i;
		first = ci / per * per,
		shown = n - first < per ? n - first : per;
		th = (AH - (float)(rows - 1) * gap) / (float)rows;
	}
	th = th > 52.0f ? 52.0f : th; /* (iOS: a row 44 to 52) */
	float tw = (AW - (float)(cols - 1) * gap) / (float)cols;
	for (int k = 0; k <= shown; ++k) {
		float x = pad + (float)(k % cols) * (tw + gap),
		      y = T + pad + (float)(k / cols) * (th + gap);
		if (k == shown) {
			o->back = 1;
			o->back_r[0] = x, o->back_r[1] = y, o->back_r[2] = tw,
			o->back_r[3] = th;
			break;
		}
		int i = first + k;
		float *tr = o->tile[o->nt];
		tr[0] = x, tr[1] = y, tr[2] = tw, tr[3] = th;
		o->src[o->nt] = i;
		if (!in->has_cap[i]) {
			/* its lettering: the item's rect, enlarged to about half the tile's height, at its left */
			const int *r = in->rects[i];
			float iw = (float)(r[2] - r[0]),
			      ih = (float)(r[3] - r[1]);
			if (iw > 0.0f && ih > 0.0f) {
				float s = th * 0.55f / ih;
				if (iw * s >
				    tw - 46.0f) /* (16 at the left, the chevron's 30 at the right) */
					s = (tw - 46.0f) / iw;
				fu_layout_crop(o, in, i, x + 16.0f,
					       y + (th - ih * s) * 0.5f, s);
			}
		}
		o->nt++;
	}
	o->step = th + gap;
}

/* (round 9) a lifted window's rows sorted by what the game drew into the menu target (d3d8's quads, FuInk):
 * keep[i] 1 a row with lettering, 0 an empty one (no glyph drawn in it: an empty slot, a frame or cursor sliver),
 * 2 a page arrow (named Prev / Next - cap_arrow - or a narrow item at the window's top or foot, under 45% of the
 * rows' width): the pager's chevrons, never a tile. Rows are judged empty only when the window shows six glyphs
 * at least (proof the quads are there to judge by); a captioned row is always kept. Glyphs: a font sheet's quads
 * when any is known, else glyph-sized ones (2..20 wide, 4..20 tall). Returns the rows kept (keep 1). */
typedef struct FuInk {
	short x0, y0, x1, y1;
	unsigned char font;
} FuInk;

static inline int fu_ink(const FuInk *q, int nq, const int r[4], int font_only)
{
	int k = 0;
	for (int i = 0; i < nq; ++i) {
		int cx = (q[i].x0 + q[i].x1) / 2, cy = (q[i].y0 + q[i].y1) / 2,
		    w = q[i].x1 - q[i].x0, h = q[i].y1 - q[i].y0;
		if (cx < r[0] || cx >= r[2] || cy < r[1] || cy >= r[3])
			continue;
		if (font_only ? q[i].font :
				(w >= 2 && w <= 20 && h >= 4 && h <= 20))
			++k;
	}
	return k;
}

static inline int fu_rows_pick(const int c[4], const int (*rects)[4],
			       const int *has_cap, const int *cap_arrow, int n,
			       const FuInk *q, int nq, int *keep)
{
	int font_only = 0, kept = 0;
	for (int i = 0; i < nq && !font_only; ++i)
		font_only = q[i].font != 0;
	const int judge = fu_ink(q, nq, c, font_only) >= 6;
	int ws[FU_LAYOUT_NT], nw = 0;
	for (int i = 0; i < n && nw < FU_LAYOUT_NT; ++i)
		ws[nw++] = rects[i][2] - rects[i][0];
	for (int a = 0; a < nw; ++a)
		for (int b = a + 1; b < nw; ++b)
			if (ws[b] > ws[a]) {
				int t = ws[a];
				ws[a] = ws[b], ws[b] = t;
			}
	int roww = nw ? ws[nw / 2 > 0 ? nw / 2 - 1 : 0] : 0;
	for (int i = 0; i < n; ++i) {
		const int *r = rects[i];
		int w = r[2] - r[0];
		int arrow = (cap_arrow && cap_arrow[i]) ||
			    (!has_cap[i] && n >= 3 && roww >= 60 &&
			     w * 100 < roww * 45 &&
			     (r[1] - c[1] < 28 || c[3] - r[3] < 28));
		if (arrow)
			keep[i] = 2;
		else if (!has_cap[i] && judge &&
			 fu_ink(q, nq, r, font_only) < 2)
			keep[i] = 0;
		else
			keep[i] = 1, ++kept;
	}
	return kept;
}

/* (r17f2) whether the window in front waits behind Full UI's own sheet (fu_classic_hidden, host/modern.c): a window
 * Full UI claimed (xi.ui.claim: its own page draws it; any kind but talk), or the classic-view sheet in place of a long
 * list (more than 3 items) or a whole window until the player asks for it (xi.ui.classic('show')). Floating layout only.
 * kind: 1 tiles, 2 talk, 3 whole (MODERN_FU_*). claim / front: short names ("" none). */
static inline int fu_sheet_hides(const char *claim, const char *front, int kind,
				 int need_n, int classic_mode, int classic_show,
				 int floating)
{
	if (!floating)
		return 0;
	if (claim && claim[0] && kind != 2 && front && !strcmp(claim, front))
		return 1;
	return ((kind == 1 && need_n > 3) || kind == 3) && classic_mode &&
	       !classic_show;
}
/* (r17f2) the crops (the window's lettering cut from the menu target, gfx_set_band_crops) drawn over the picture this
 * frame: none while the window is behind the sheet - its tiles are not drawn (modern_fullui_view), so its lettering would
 * land loose over the sheet (Onzozo's "garbled" Search, Merits, Synthesis history, Macros) */
static inline int fu_crops_n(int nq, int hidden)
{
	return hidden ? 0 : nq;
}

#endif
