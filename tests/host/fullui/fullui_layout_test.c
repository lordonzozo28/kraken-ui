/* host/fullui_layout.h: Full UI's tiles for a lifted window - every crop (an item's lettering cut from the menu
 * target) inside its own tile, every tile and Back inside the view, no two tiles overlapping, the uv inside
 * the menu target. Spell lists (1 to 40 items: 1, 2, 3 columns and pages), 1 to 3 choice alerts (side by side
 * and stacked, with and without a title, a short card), the cover's and the inner screen's sizes.
 *   clang -I host tests/fullui_layout_test.c -o build/fullui_layout_test && build/fullui_layout_test */
#include <stdio.h>

#include "fullui_layout.h"

static int failed, checks;
#define EPS 0.01f

static void fail(const char* what, const char* where)
{
    if (failed < 20)
        printf("FAIL %s: %s\n", where, what);
    failed++;
}

static void check(const FuLayout* o, const FuLayoutIn* in, const char* where)
{
    float W = in->W, H = in->H, T = in->T;
    int caps = 0;
    for (int k = 0; k < o->nt; ++k)
    {
        const float* t = o->tile[k];
        checks++;
        if (t[0] < -EPS || t[1] < T - EPS || t[0] + t[2] > W + EPS || t[1] + t[3] > T + H + EPS || t[2] <= 0 || t[3] <= 0)
            fail("a tile outside the view", where);
        for (int j = 0; j < k; ++j)
        {
            const float* u = o->tile[j];
            if (t[0] < u[0] + u[2] - EPS && u[0] < t[0] + t[2] - EPS && t[1] < u[1] + u[3] - EPS && u[1] < t[1] + t[3] - EPS)
                fail("two tiles overlap", where);
        }
        if (o->back)
        {
            const float* u = o->back_r;
            if (t[0] < u[0] + u[2] - EPS && u[0] < t[0] + t[2] - EPS && t[1] < u[1] + u[3] - EPS && u[1] < t[1] + t[3] - EPS)
                fail("a tile over Back", where);
        }
        caps += in->has_cap[o->src[k]];
    }
    if (o->back)
    {
        const float* t = o->back_r;
        if (t[0] < -EPS || t[1] < T - EPS || t[0] + t[2] > W + EPS || t[1] + t[3] > T + H + EPS)
            fail("Back outside the view", where);
    }
    if (o->nq != o->nt - caps)
        fail("a tile without its lettering", where);
    for (int k = 0; k < o->nq; ++k)
    {
        const float* q = o->q[k];
        const float* t = o->tile[o->qtile[k]];
        float sc = in->sc, e = EPS * sc;
        float tx0 = in->px + t[0] * sc, ty0 = in->py + t[1] * sc, tx1 = tx0 + t[2] * sc, ty1 = ty0 + t[3] * sc;
        checks++;
        if (q[0] < tx0 - e || q[1] < ty0 - e || q[0] + q[2] > tx1 + e || q[1] + q[3] > ty1 + e)
        {
            char m[200];
            snprintf(m, sizeof m, "crop %d (%.1f,%.1f %.1fx%.1f) outside its tile (%.1f,%.1f-%.1f,%.1f)", k, q[0], q[1], q[2], q[3], tx0, ty0, tx1, ty1);
            fail(m, where);
        }
        if (q[4] < -1e-5f || q[5] < -1e-5f || q[4] + q[6] > 1 + 1e-5f || q[5] + q[7] > 1 + 1e-5f)
            fail("a crop's uv outside the menu target", where);
        /* the lettering's own item, not a neighbour's: its uv is its item's rect */
        const int* r = in->rects[o->src[o->qtile[k]]];
        if (q[4] < (float)r[0] / in->mw - 1e-5f || q[4] + q[6] > (float)r[2] / in->mw + 1e-5f)
            fail("a crop cut from another item", where);
    }
}

int main(void)
{
    /* the menus' pixels (the phone's menu target), items as the game lays a spell list out: 2 columns of 20 */
    static int rects[FU_LAYOUT_NT][4];
    static int caps[FU_LAYOUT_NT];
    const unsigned mw = 668, mh = 702;
    struct { float W, H, T, sc, px, py; const char* name; } screens[] = {
        { 393, 330, 24, 3, 0, 1971, "cover lifted" },       /* the cover: the band raised over the picture */
        { 393, 180, 24, 3, 0, 2100, "cover short" },
        { 626, 420, 24, 3, 0, 1971, "inner lifted" },
        { 626, 260, 0, 3, 120, 1500, "inner floating popover" },
        { 420, 120, 0, 3, 40, 2000, "tiny" },
    };
    for (unsigned si = 0; si < sizeof screens / sizeof screens[0]; ++si)
        for (int n = 1; n <= FU_LAYOUT_NT; ++n)
            for (int capmode = 0; capmode < 3; ++capmode)
                for (int cur = 0; cur < n; cur += (n > 8 ? 7 : 1))
                {
                    for (int i = 0; i < n; ++i)
                    {
                        int col = i / 20, row = i % 20;
                        int w = 60 + (i * 37) % 160; /* long and short names */
                        rects[i][0] = 40 + col * 300, rects[i][1] = 120 + row * 18, rects[i][2] = rects[i][0] + w, rects[i][3] = rects[i][1] + 16;
                        caps[i] = capmode == 1 ? 1 : capmode == 2 ? (i % 3 == 0) : 0;
                    }
                    FuLayoutIn in = { 0, n, 1, cur, (const int(*)[4])rects, caps, screens[si].W, screens[si].H - screens[si].T, screens[si].T,
                        screens[si].W > 600 ? 16.0f : 12.0f, 8.0f, 0.0f, 0.0f, screens[si].px, screens[si].py, screens[si].sc, mw, mh };
                    static FuLayout o;
                    char where[120];
                    snprintf(where, sizeof where, "%s grid n=%d caps=%d cursor=%d", screens[si].name, n, capmode, cur);
                    fu_layout(&o, &in);
                    check(&o, &in, where);
                    if (o.nt == 0 || !o.back)
                        fail("no tiles or no Back", where);
                    int seen = 0;
                    for (int k = 0; k < o.nt; ++k)
                        seen |= o.src[k] == cur;
                    if (!seen)
                        fail("the cursor's item not on the page", where);
                    /* (round 9) a list of names: one column (every tile at the same x), still the cursor's page */
                    in.one_col = 1;
                    snprintf(where, sizeof where, "%s one column n=%d caps=%d cursor=%d", screens[si].name, n, capmode, cur);
                    fu_layout(&o, &in);
                    check(&o, &in, where);
                    for (int k = 1; k < o.nt; ++k)
                        if (o.tile[k][0] != o.tile[0][0])
                            fail("a name list in more than one column", where);
                    seen = 0;
                    for (int k = 0; k < o.nt; ++k)
                        seen |= o.src[k] == cur;
                    if (!seen)
                        fail("the cursor's item not on the one column's page", where);
                    in.one_col = 0;
                    if (n <= 3)
                        for (int cols = 1; cols <= 2; ++cols)
                            for (int title = 0; title < 3; ++title)
                            {
                                in.alert = 1, in.alert_cols = cols;
                                in.title_h = title == 0 ? 0.0f : title == 1 ? 50.0f : 110.0f;
                                in.alert_cw = (in.W - 2 * in.pad - in.gap) * 0.5f;
                                snprintf(where, sizeof where, "%s alert n=%d cols=%d title=%.0f caps=%d", screens[si].name, n, cols, in.title_h, capmode);
                                fu_layout(&o, &in);
                                check(&o, &in, where);
                                if (o.back)
                                    fail("an alert with a Back cell", where);
                                in.alert = 0, in.alert_cols = 1, in.title_h = 0;
                            }
                }
    /* (round 9) fu_rows_pick on window shapes from the phone's log: rows with lettering kept, empty slots and frame
     * slivers dropped, page arrows to the pager; nothing dropped where no lettering was seen at all */
    {
        static FuInk q[2048];
        int nq;
        int rr[FU_LAYOUT_NT][4], hc[FU_LAYOUT_NT], ca[FU_LAYOUT_NT], keep[FU_LAYOUT_NT];
#define GLYPHS(x, y, k) for (int g_ = 0; g_ < (k); ++g_) q[nq].x0 = (short)((x) + 7 * g_), q[nq].y0 = (short)(y), q[nq].x1 = (short)((x) + 7 * g_ + 6), q[nq].y1 = (short)((y) + 12), q[nq].font = 0, ++nq
#define QUAD(a, b, c_, d) (q[nq].x0 = (short)(a), q[nq].y0 = (short)(b), q[nq].x1 = (short)(c_), q[nq].y1 = (short)(d), q[nq].font = 0, ++nq)
        /* the quest list: 3 quests, 5 empty rows (a cursor sliver in one, a scrollbar bit in another), 2 arrows at the foot */
        {
            int c[4] = { 16, 100, 382, 400 };
            int n = 0;
            nq = 0;
            for (int i = 0; i < 8; ++i, ++n)
            {
                rr[n][0] = 30, rr[n][1] = 120 + i * 28, rr[n][2] = 360, rr[n][3] = 144 + i * 28, hc[n] = 0, ca[n] = 0;
                if (i < 3)
                    GLYPHS(40, 126 + i * 28, 14 + i);
            }
            QUAD(31, 120 + 4 * 28, 33, 144 + 4 * 28);       /* a thin vertical line */
            QUAD(340, 120 + 6 * 28 + 4, 372, 120 + 6 * 28 + 8); /* a bit of a blue bar (wide: not a glyph) */
            QUAD(350, 120 + 7 * 28 + 6, 356, 120 + 7 * 28 + 18); /* a tiny > */
            rr[n][0] = 30, rr[n][1] = 370, rr[n][2] = 60, rr[n][3] = 392, hc[n] = 0, ca[n] = 0, ++n;   /* the arrows */
            rr[n][0] = 330, rr[n][1] = 370, rr[n][2] = 360, rr[n][3] = 392, hc[n] = 0, ca[n] = 0, ++n;
            int kept = fu_rows_pick(c, (const int(*)[4])rr, hc, ca, n, q, nq, keep);
            checks++;
            if (kept != 3 || keep[0] != 1 || keep[1] != 1 || keep[2] != 1 || keep[8] != 2 || keep[9] != 2)
                fail("the quest list: 3 rows, 2 arrows", "rows");
            for (int i = 3; i < 8; ++i)
                if (keep[i] != 0)
                    fail("the quest list: an empty row kept", "rows");
        }
        /* the item list (inventor): 6 items, 4 empty slots (each its placeholder square only) */
        {
            int c[4] = { 16, 48, 198, 238 };
            int n = 0;
            nq = 0;
            for (int i = 0; i < 10; ++i, ++n)
            {
                rr[n][0] = 20, rr[n][1] = 60 + i * 17, rr[n][2] = 190, rr[n][3] = 76 + i * 17, hc[n] = 0, ca[n] = 0;
                QUAD(22, 61 + i * 17, 38, 75 + i * 17); /* the icon / the empty slot's square */
                if (i < 6)
                    GLYPHS(42, 62 + i * 17, 9);
            }
            int kept = fu_rows_pick(c, (const int(*)[4])rr, hc, ca, n, q, nq, keep);
            checks++;
            if (kept != 6)
                fail("the item list: its empty slots kept", "rows");
        }
        /* no quads at all (a frame before any were seen): every row kept */
        {
            int c[4] = { 16, 48, 198, 238 };
            nq = 0;
            for (int i = 0; i < 5; ++i)
                rr[i][0] = 20, rr[i][1] = 60 + i * 17, rr[i][2] = 190, rr[i][3] = 76 + i * 17, hc[i] = 0, ca[i] = 0;
            checks++;
            if (fu_rows_pick(c, (const int(*)[4])rr, hc, ca, 5, q, nq, keep) != 5)
                fail("rows dropped with nothing to judge by", "rows");
        }
        /* a captioned menu (playermo, 7 of 10): captioned rows always kept, named arrows to the pager */
        {
            int c[4] = { 16, 462, 128, 582 };
            nq = 0;
            for (int i = 0; i < 7; ++i)
                rr[i][0] = 20, rr[i][1] = 466 + i * 16, rr[i][2] = 124, rr[i][3] = 480 + i * 16, hc[i] = 1, ca[i] = 0;
            GLYPHS(24, 468, 8);
            ca[6] = 1;
            int kept = fu_rows_pick(c, (const int(*)[4])rr, hc, ca, 7, q, nq, keep);
            checks++;
            if (kept != 6 || keep[6] != 2)
                fail("a captioned menu: rows dropped, or Next not the pager", "rows");
        }
#undef GLYPHS
#undef QUAD
    }
    /* fu_layout_clip: a crop past its tile is cut, its uv with it */
    {
        float tile[4] = { 10, 10, 100, 20 };
        float q[8] = { 20, 5, 200, 40, 0.1f, 0.2f, 0.4f, 0.08f }; /* px 0, sc 1 */
        checks++;
        if (!fu_layout_clip(q, tile, 0, 0, 1) || q[0] != 20 || q[1] != 10 || q[2] != 90 || q[3] != 20)
            fail("the clip's rect", "clip");
        else if (q[4] < 0.0999f || q[4] > 0.1001f || q[6] < 0.1799f || q[6] > 0.1801f || q[5] < 0.2099f || q[5] > 0.2101f || q[7] < 0.0399f || q[7] > 0.0401f)
            fail("the clip's uv", "clip");
        float far[8] = { 500, 500, 10, 10, 0, 0, 0.1f, 0.1f };
        if (fu_layout_clip(far, tile, 0, 0, 1))
            fail("a crop wholly outside kept", "clip");
    }
    printf("fullui_layout_test: %d checks, %s\n", checks, failed ? "FAIL" : "PASS");
    return failed ? 1 : 0;
}
