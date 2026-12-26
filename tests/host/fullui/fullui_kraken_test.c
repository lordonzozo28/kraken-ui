/* fullui_kraken_test.c (hot-host): fu_kraken.h - the Kraken button, Touch Controller back to Touch in one tap.
 *   clang -I host tests/fullui_kraken_test.c -o build/kraken_test && build/kraken_test
 *
 * When it shows (fu_kraken_show): in the game only (never the title / sign-in screens, never before a character is
 * loaded), only in Touch Controller entered from Touch, only with the pad up.
 *
 * Where (fu_kraken_place), on the shapes run.lua and fullui_strip_test.c use (the Duo's cover and inner screens, an
 * ordinary phone): turned, against the strip's real rects (fu_strip_layout, as touch.c layout_strip lays them) and the
 * classic layout B's (touch.c layout_fan's numbers, copied below); upright, against the panel under the picture
 * (touch.c puts all of the portrait pad, its band and its pop-up there) - plus the toggle (touch.c layout_body) and the
 * connection's bars (touch.c draw): inside the window, a full 44 points, meeting none of them, in the right-hand top
 * quarter. And a crowded corner pushes it down, a full one gives none. */
#include <stdio.h>
#include <string.h>
#include "fu_kraken.h"
static int fails;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL "); printf(__VA_ARGS__); printf("\n"); ++fails; } } while (0)

typedef struct
{
    const char* name;
    float W, H, sx, sy, sw, sh;
    int land;
} Screen;
/* turned: the island's side in from each edge (fullui_strip_test.c); upright: run.lua's SCREENS' status bar (sy 50) and
 * home indicator (inset 34); an iPhone 18 Pro upright (402 x 874, 62 down, 34 up) */
static const Screen SCR[] = {
    { "inner_land", 951, 669, 47, 0, 951 - 94, 669 - 21, 1 },
    { "cover_land", 678, 466, 47, 0, 678 - 94, 466 - 21, 1 },
    { "phone_land", 874, 402, 59, 0, 874 - 118, 402 - 21, 1 },
    { "inner", 669, 951, 0, 50, 669, 951 - 50 - 34, 0 },
    { "cover", 466, 678, 0, 50, 466, 678 - 50 - 34, 0 },
    { "phone", 402, 874, 0, 62, 402, 874 - 62 - 34, 0 },
};

static FuRect box(float cx, float cy, float hw, float hh) { return (FuRect){ cx - hw, cy - hh, 2 * hw, 2 * hh }; }
static int meet(const FuRect* a, const FuRect* b)
{
    return a->x < b->x + b->w && b->x < a->x + a->w && a->y < b->y + b->h && b->y < a->y + a->h;
}

/* touch.c layout_body's toggle (landscape only), and draw's connection bars */
static int chrome(const Screen* s, FuRect* busy, int n)
{
    if (s->land)
    {
        int bar = s->sx >= 44 + 8;
        float tx = bar ? s->sx * 0.5f : s->sx + 16 + 22, ty = s->sy + (bar ? 44 : 16) + 22;
        busy[n++] = box(tx, ty, 22, 22);
    }
    if (s->H > s->W && s->sy >= 30.0f)
        busy[n++] = (FuRect){ s->W - 141.0f, s->sy * 0.5f - 7.0f, 18, 18 };
    else
        busy[n++] = (FuRect){ s->sx + s->sw - 27.0f, s->sy + 5.0f, 18, 18 };
    return n;
}

static void check_place(const char* what, const Screen* s, const FuRect* busy, int n)
{
    FuRect r;
    int ok = fu_kraken_place(s->W, s->H, s->sx, s->sy, s->sw, s->sh, busy, n, &r);
    CHECK(ok, "%s %s: no place found", s->name, what);
    if (!ok)
        return;
    CHECK(r.w >= 44 && r.h >= 44, "%s %s: %.0f x %.0f, under 44 points", s->name, what, r.w, r.h);
    CHECK(r.x >= 0 && r.y >= 0 && r.x + r.w <= s->W && r.y + r.h <= s->H, "%s %s: outside the window (%.1f,%.1f)", s->name,
        what, r.x, r.y);
    CHECK(r.x + r.w * 0.5f > s->W * 0.5f && r.y + r.h * 0.5f < s->H * 0.5f, "%s %s: not in the top right (%.1f,%.1f)",
        s->name, what, r.x, r.y);
    CHECK(r.y >= s->sy, "%s %s: above the safe area's top (under the status bar)", s->name, what);
    for (int i = 0; i < n; ++i)
        CHECK(!meet(&r, &busy[i]), "%s %s: meets busy rect %d (%.1f,%.1f %.1fx%.1f)", s->name, what, i, busy[i].x, busy[i].y,
            busy[i].w, busy[i].h);
    printf("ok   %-10s %-9s the Kraken at %5.1f,%5.1f\n", s->name, what, r.x, r.y);
}

int main(void)
{
    /* ---- when ---- */
    /* in_game, pregame, fullui, left_touch, away, game_mode, shown, editing */
    CHECK(fu_kraken_show(1, 0, 0, 1, 0, 0, 1, 0) == 1, "Touch Controller from Touch, in the game: shown");
    CHECK(fu_kraken_show(0, 0, 0, 1, 0, 0, 1, 0) == 0, "the title / sign-in (not in the game): hidden");
    CHECK(fu_kraken_show(1, 1, 0, 1, 0, 0, 1, 0) == 0, "before a character is loaded: hidden");
    CHECK(fu_kraken_show(1, 0, 1, 1, 0, 0, 1, 0) == 0, "Full UI on (Touch): hidden");
    CHECK(fu_kraken_show(1, 0, 2, 1, 0, 0, 1, 0) == 0, "Full UI on (both): hidden");
    CHECK(fu_kraken_show(1, 0, 0, 0, 0, 0, 1, 0) == 0, "Full UI never on this session: hidden (the screen as before)");
    CHECK(fu_kraken_show(1, 0, 0, 1, 1, 0, 1, 0) == 0, "Full UI put aside before the game: hidden");
    CHECK(fu_kraken_show(1, 0, 0, 1, 0, 1, 1, 0) == 0, "Game mode: hidden");
    CHECK(fu_kraken_show(1, 0, 0, 1, 0, 0, 0, 0) == 0, "the pad put away / a controller in use: hidden");
    CHECK(fu_kraken_show(1, 0, 0, 1, 0, 0, 1, 1) == 0, "the layout edited: hidden");

    /* ---- where ---- */
    for (size_t k = 0; k < sizeof SCR / sizeof SCR[0]; ++k)
    {
        const Screen* s = &SCR[k];
        FuRect busy[64];
        int n = 0;
        if (s->land)
        {
            /* the strip (Touch Controller turned's default): its every control, its stick's zone, the band and the strip */
            FuStrip st;
            fu_strip_layout(s->W, s->H, s->sx, s->sw, &st);
            CHECK(st.ok, "%s: the strip itself not ok", s->name);
            busy[n++] = st.stick;
            for (int i = 0; i < 4; ++i)
                busy[n++] = st.dpad[i], busy[n++] = st.face[i];
            busy[n++] = st.util, busy[n++] = st.type, busy[n++] = st.band;
            int n_ctl = n;
            busy[n++] = (FuRect){ 0, st.top, s->W, st.h };
            n = chrome(s, busy, n);
            check_place("strip", s, busy, n);
            /* the strip's own controls each (not only the strip's rect): never met */
            FuRect r;
            if (fu_kraken_place(s->W, s->H, s->sx, s->sy, s->sw, s->sh, busy, n, &r))
                for (int i = 0; i < n_ctl; ++i)
                    CHECK(!meet(&r, &busy[i]), "%s strip: on a pad control %d", s->name, i);
            /* the Utility menu open (layout_strip: three columns over the picture's foot at the right, a row above) */
            int m = n;
            float cw = 104.0f < (s->sw - 16.0f) / 3.0f ? 104.0f : (s->sw - 16.0f) / 3.0f, hw = cw * 0.5f - 3.0f, x0 = s->sx + s->sw - 3 * cw;
            float y2 = st.top - 8.0f - 22.0f;
            for (int i = 0; i < 9; ++i)
            {
                float x = x0 + cw * (float)(i % 3) + cw * 0.5f, y = y2 - (float)(2 - i / 3) * 48.0f;
                busy[m++] = box(x, y, hw, 22);
                if (i < 3)
                    busy[m++] = box(x, y - 48.0f, hw, 22);
            }
            check_place("strip+menu", s, busy, m);
            /* layout B, the classic turned pad (touch.c layout_fan, k = W / 678): the band's 232k at the foot, the discs */
            n = 0;
            float kk = s->W / 678.0f, ph = 232.0f * kk;
            busy[n++] = (FuRect){ 0, s->H - ph, s->W, ph };
            busy[n++] = box(93.0f * kk, s->H - 82.0f * kk, 50.0f * kk * 1.6f, 50.0f * kk * 1.6f);
            busy[n++] = box(s->W - 93.0f * kk, s->H - 82.0f * kk, 50.0f * kk * 1.6f, 50.0f * kk * 1.6f);
            n = chrome(s, busy, n);
            check_place("classic", s, busy, n);
        }
        else
        {
            /* upright: the picture the top half (display_fit_panel_top_base), the pad and the band the panel under it */
            float top = s->H * 0.5f;
            busy[n++] = (FuRect){ 0, top, s->W, s->H - top };
            n = chrome(s, busy, n);
            check_place("portrait", s, busy, n);
        }
    }

    /* ---- a crowded corner: further down; a full right edge: none ---- */
    {
        const Screen* s = &SCR[1]; /* cover_land: no bar wide enough, the safe area's corner */
        FuRect busy[2] = { { s->sx + s->sw - 70, s->sy, 70, 80 } }, r;
        CHECK(fu_kraken_place(s->W, s->H, s->sx, s->sy, s->sw, s->sh, busy, 1, &r) && r.y >= 80 + FU_KRAKEN_GAP,
            "a taken corner: the button below it");
        busy[0] = (FuRect){ s->sx + s->sw - 80, 0, 80 + s->sx, s->H };
        CHECK(!fu_kraken_place(s->W, s->H, s->sx, s->sy, s->sw, s->sh, busy, 1, &r), "a full right edge: no button");
        const Screen* p = &SCR[2]; /* phone_land: its right bar, 59 points */
        CHECK(fu_kraken_place(p->W, p->H, p->sx, p->sy, p->sw, p->sh, NULL, 0, &r) && r.x >= p->sx + p->sw,
            "a phone turned: in the right bar, off the game's picture");
    }
    printf(fails ? "%d FAILED\n" : "all passed\n", fails);
    return fails ? 1 : 0;
}
