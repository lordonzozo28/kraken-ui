/* fullui_strip_test.c (strip): fu_strip.h - Touch Controller turned, a strip along the foot. On the Duo's two screens
 * turned (run.lua's SCREENS: inner 951 x 669, cover 678 x 466, the island's side 47 in) and an ordinary phone's
 * (874 x 402, 59 in): every target at least 44 points, nothing overlapping, all inside the safe area's sides and the
 * strip, the band at least four tiles (three on the cover); the inner screen's strip a sixth of its height, the cover's the least that
 * holds two rows of 44 (a sixth, 78, does not).
 * (hot-strip) the face buttons a diamond (north / south at the centre -+dy, west / east at -+dx, none overlapping); the
 * Full UI button in the D-pad's top-left corner, Type under Utility at the right edge, all 44+ and clear of the Kraken's
 * place; the band at least 4 tiles (3 on the cover turned: the diamond is a column wider than the 2 x 2 was).
 * fu_skins.h: job pad skins off by default (no setting saved), off chooses crystal and the standard glass backdrop.
 * (hot-art) skins off keeps crystal's art on the buttons (never Full UI's greys); the stroked outlines (fu_strip.h
 * FU_STRIP_STROKE_*) 1.5 - 2 pt, every ring clear of the others and inside the strip.
 *   fullui_strip_test            the checks
 *   fullui_strip_test --json     the geometry of the three screens, for tools/fullui_preview/render_strip.py */
#include <stdio.h>
#include <string.h>
#include <math.h>
#include "fu_strip.h"
#include "fu_kraken.h"
#include "fu_skins.h"
#include "fu_matte.h"
#include "fu_matte_stick.h"
static int fails;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL "); printf(__VA_ARGS__); printf("\n"); ++fails; } } while (0)

typedef struct
{
    const char* name;
    float W, H, side;
} Screen;
static const Screen SCR[] = { { "inner_land", 951, 669, 47 }, { "cover_land", 678, 466, 47 }, { "phone_land", 874, 402, 59 } };

static int overlap(const FuRect* a, const FuRect* b)
{
    return a->x < b->x + b->w && b->x < a->x + a->w && a->y < b->y + b->h && b->y < a->y + a->h;
}

static void rect_json(const char* k, const FuRect* r, int comma)
{
    printf("\"%s\": [%.1f, %.1f, %.1f, %.1f]%s", k, r->x, r->y, r->w, r->h, comma ? ", " : "");
}

int main(int argc, char** argv)
{
    int json = argc > 1 && !strcmp(argv[1], "--json");
    if (json)
        printf("{");
    for (unsigned i = 0; i < sizeof SCR / sizeof SCR[0]; ++i)
    {
        const Screen* c = &SCR[i];
        FuStrip s;
        fu_strip_layout(c->W, c->H, c->side, c->W - 2 * c->side, &s);
        if (json)
        {
            printf("%s\"%s\": {\"W\": %.0f, \"H\": %.0f, \"side\": %.0f, \"top\": %.1f, \"h\": %.1f, \"r\": %.1f, \"stick_r\": %.1f, ",
                i ? ", " : "", c->name, c->W, c->H, c->side, s.top, s.h, s.r, s.stick_r);
            rect_json("stick", &s.stick, 1);
            printf("\"dpad\": [");
            for (int k = 0; k < 4; ++k)
                printf("[%.1f, %.1f, %.1f, %.1f]%s", s.dpad[k].x, s.dpad[k].y, s.dpad[k].w, s.dpad[k].h, k < 3 ? ", " : "], ");
            printf("\"face\": [");
            for (int k = 0; k < 4; ++k)
                printf("[%.1f, %.1f, %.1f, %.1f]%s", s.face[k].x, s.face[k].y, s.face[k].w, s.face[k].h, k < 3 ? ", " : "], ");
            rect_json("util", &s.util, 1);
            rect_json("type", &s.type, 1);
            rect_json("band", &s.band, 1);
            rect_json("tiles", &s.tiles, 1);
            rect_json("fullui", &s.fullui, 1);
            printf("\"cols\": %d, \"rows\": %d, \"tile_w\": %.1f, \"tile_h\": %.1f, \"ok\": %d}", s.cols, s.rows, s.tile_w, s.tile_h, s.ok);
            continue;
        }
        printf("%s: %.0f x %.0f, strip %.0f pt (%.1f%% of the height, 1/%.2f), buttons %.0f pt, stick zone %.0f x %.0f, band %.0f wide: "
               "%d tile(s) of %.0f x %.0f\n", c->name, c->W, c->H, s.h, 100.0f * s.h / c->H, c->H / s.h, s.r, s.stick.w, s.stick.h, s.band.w,
            s.cols * s.rows, s.tile_w, s.tile_h);
        CHECK(s.ok, "%s: the layout says it does not fit", c->name);
        CHECK(s.r >= FU_STRIP_TAP, "%s: buttons %.1f < 44", c->name, s.r);
        CHECK(s.tile_w >= FU_STRIP_TAP && s.tile_h >= FU_STRIP_TAP, "%s: tiles %.1f x %.1f < 44", c->name, s.tile_w, s.tile_h);
        /* (hot-strip) the diamond is a column wider than the 2 x 2: the cover turned (678 wide) holds 3 */
        int least = c->W < 700 ? 3 : FU_STRIP_MIN_TILES;
        CHECK(s.cols * s.rows >= least, "%s: only %d band tiles (%d least)", c->name, s.cols * s.rows, least);
        CHECK(s.top + s.h == c->H, "%s: the strip is not at the foot", c->name);
        /* the controls: inside the strip and the safe area's sides, none overlapping another */
        FuRect all[14];
        int n = 0;
        all[n++] = s.stick;
        for (int k = 0; k < 4; ++k)
            all[n++] = s.dpad[k];
        for (int k = 0; k < 4; ++k)
            all[n++] = s.face[k];
        all[n++] = s.util, all[n++] = s.type, all[n++] = s.band, all[n++] = s.fullui;
        for (int a = 0; a < n; ++a)
        {
            CHECK(all[a].x >= c->side - 0.01f && all[a].x + all[a].w <= c->W - c->side + 0.01f, "%s: control %d past the safe sides", c->name, a);
            CHECK(all[a].y >= s.top - 0.01f && all[a].y + all[a].h <= c->H + 0.01f, "%s: control %d outside the strip", c->name, a);
            CHECK(all[a].w >= FU_STRIP_TAP - 0.01f && all[a].h >= FU_STRIP_TAP - 0.01f, "%s: control %d under 44 (%.1f x %.1f)", c->name, a,
                all[a].w, all[a].h);
            for (int b = a + 1; b < n; ++b)
                CHECK(!overlap(&all[a], &all[b]), "%s: controls %d and %d overlap", c->name, a, b);
        }
        /* the tiles' area inside the band, the grid inside the tiles' area */
        CHECK(s.tiles.x >= s.band.x && s.tiles.x + s.tiles.w <= s.band.x + s.band.w && s.tiles.y + s.tiles.h <= s.band.y + s.band.h,
            "%s: tiles outside the band", c->name);
        CHECK(s.cols * s.tile_w + (s.cols - 1) * FU_STRIP_TGAP <= s.tiles.w + 0.01f, "%s: the grid is wider than its area", c->name);
        CHECK(s.tile_h <= s.tiles.h + 0.01f, "%s: the grid is taller than its area", c->name);
        /* the D-pad an upside-down T, the face 2 x 2: up above down, left and right beside down */
        CHECK(s.dpad[0].x == s.dpad[1].x && s.dpad[0].y < s.dpad[1].y, "%s: up not above down", c->name);
        CHECK(s.dpad[2].x < s.dpad[1].x && s.dpad[3].x > s.dpad[1].x && s.dpad[2].y == s.dpad[1].y, "%s: left / right not beside down", c->name);
        /* (hot-strip) the face buttons the portrait pad's diamond: north over south in one column, west and east either
         * side of it on one row; centres at +-dx across and +-dy up and down from the diamond's centre, none overlapping */
        {
            float cx[4], cy[4];
            for (int k = 0; k < 4; ++k)
                cx[k] = s.face[k].x + s.face[k].w * 0.5f, cy[k] = s.face[k].y + s.face[k].h * 0.5f;
            const float e = 0.01f;
            CHECK(fabsf(cx[0] - s.face_cx) < e && fabsf(cx[1] - s.face_cx) < e, "%s: north / south off the diamond's column", c->name);
            CHECK(fabsf(cy[0] - (s.face_cy - s.face_dy)) < e && fabsf(cy[1] - (s.face_cy + s.face_dy)) < e,
                "%s: north / south not at -+dy", c->name);
            CHECK(fabsf(cy[2] - s.face_cy) < e && fabsf(cy[3] - s.face_cy) < e, "%s: west / east off the diamond's row", c->name);
            CHECK(fabsf(cx[2] - (s.face_cx - s.face_dx)) < e && fabsf(cx[3] - (s.face_cx + s.face_dx)) < e,
                "%s: west / east not at -+dx", c->name);
            CHECK(s.face_dx > 0 && s.face_dy > 0 && cy[0] < cy[2] && cy[2] < cy[1] && cx[2] < cx[0] && cx[0] < cx[3],
                "%s: not a diamond (top, left, right, foot)", c->name);
            for (int a = 0; a < 4; ++a)
                for (int b = a + 1; b < 4; ++b)
                    CHECK(!overlap(&s.face[a], &s.face[b]), "%s: face %d and %d overlap", c->name, a, b);
            /* the diamond at the right: only Utility over Type beyond it */
            CHECK(s.util.x >= s.band.x + s.band.w && s.util.x + s.util.w <= s.face[2].x && s.util.y < s.type.y && s.type.x == s.util.x,
                  "%s: Utility over Type not between the band and the diamond", c->name);
            CHECK(fabsf(s.face[3].x + s.face[3].w - (c->side + c->W - 2 * c->side)) < 0.5f, "%s: the diamond not at the right edge", c->name);
            /* (hot-swap) nothing in the foot: every button and its ring clear of the home indicator / rounded corners */
            for (int k = 0; k < n; ++k)
                if (all[k].w < s.band.w * 0.9f || all[k].h < s.h)
                    CHECK(all[k].y + all[k].h <= c->H - FU_STRIP_FOOT + 0.5f, "%s: a button reaches into the foot (%.1f > %.1f)", c->name,
                          all[k].y + all[k].h, c->H - FU_STRIP_FOOT);
            /* (12-11l) the Full UI button: left of Utility / Type, right of the band, between their rows; the D-pad a plain cross.
             * Where that leaves under 3 band tiles (the cover): the D-pad's top-left corner, as before */
            if (s.fullui_right) {
                CHECK(s.fullui.x + s.fullui.w < s.util.x && s.fullui.x > s.band.x + s.band.w && s.fullui.y > s.util.y && s.fullui.y < s.type.y
                        && s.fullui.w >= FU_STRIP_TAP && s.fullui.h >= FU_STRIP_TAP,
                    "%s: the Full UI button not left of Utility / Type", c->name);
                for (int d = 0; d < 4; ++d)
                    CHECK(!overlap(&s.fullui, &s.dpad[d]), "%s: the Full UI button on the D-pad", c->name);
            } else
                CHECK(s.fullui.y == s.dpad[0].y && s.fullui.x + s.fullui.w < s.dpad[0].x && s.fullui.x == s.dpad[2].x && s.fullui.y < s.dpad[2].y
                        && s.fullui.x + s.fullui.w < s.band.x && s.fullui.w >= FU_STRIP_TAP && s.fullui.h >= FU_STRIP_TAP,
                    "%s: the Full UI button not in the D-pad's top-left corner", c->name);
            CHECK(strcmp(c->name, "inner_land") != 0 || s.fullui_right, "inner_land: Full UI not at the right (Onzozo's mark)");
            /* the Kraken's button (fu_kraken_place, as touch.c passes the strip's controls) clear of every control */
            FuRect k;
            if (fu_kraken_place(c->W, c->H, c->side, 0, c->W - 2 * c->side, c->H, all, n, &k))
                for (int a = 0; a < n; ++a)
                    CHECK(!overlap(&k, &all[a]), "%s: the Kraken on control %d", c->name, a);
        }
        /* (hot-art) the stroked outlines: every ring clear of every other, inside the strip, the stick's (centred in its
         * zone at rest) inside its zone's height */
        {
            float rx[12], ry[12], ro[12];
            int m = 0;
#define RING(R, what) (rx[m] = (R).x + (R).w * 0.5f, ry[m] = (R).y + (R).h * 0.5f, ro[m] = fu_strip_ring_out(fminf((R).w, (R).h), what), ++m)
            for (int k = 0; k < 4; ++k)
                RING(s.dpad[k], 0);
            for (int k = 0; k < 4; ++k)
                RING(s.face[k], 1);
            RING(s.util, 0), RING(s.type, 0), RING(s.fullui, 2);
#undef RING
            for (int a = 0; a < m; ++a)
            {
                CHECK(ry[a] - ro[a] >= s.top - 0.01f && ry[a] + ro[a] <= c->H + 0.01f, "%s: ring %d outside the strip", c->name, a);
                for (int b = a + 1; b < m; ++b)
                    CHECK(hypotf(rx[a] - rx[b], ry[a] - ry[b]) >= ro[a] + ro[b] + 0.5f, "%s: rings %d and %d touch (%.1f apart, %.1f + %.1f)",
                        c->name, a, b, hypotf(rx[a] - rx[b], ry[a] - ry[b]), ro[a], ro[b]);
            }
            CHECK(fu_strip_stick_ring(s.stick_r) <= s.stick.h * 0.5f + 0.01f, "%s: the stick's ring %.1f past its zone (%.1f)", c->name,
                fu_strip_stick_ring(s.stick_r), s.stick.h * 0.5f);
        }
        CHECK(fu_strip_in(&s.stick, s.stick.x + 1, s.stick.y + 1) && !fu_strip_in(&s.stick, s.stick.x - 1, s.stick.y + 1),
            "%s: fu_strip_in", c->name);
    }
    if (json)
    {
        printf("}\n");
        return 0;
    }
    /* the inner screen: a sixth; the cover: the least that holds two rows (a sixth is 78) */
    CHECK(fu_strip_height(669) == 112.0f + FU_STRIP_FOOT, "inner: the strip %.1f, not a sixth (112) and the foot", fu_strip_height(669));
    CHECK(fu_strip_height(466) == 104.0f + FU_STRIP_FOOT, "cover: the strip %.1f, not the least that fits (104) and the foot", fu_strip_height(466));
    CHECK(fu_strip_height(1024) == 171.0f + FU_STRIP_FOOT, "an iPad turned: a sixth (171) and the foot, %.1f", fu_strip_height(1024));
    /* the grid: xi_strip.lua's (its own test checks the same numbers) */
    int cols, rows;
    float tw, th;
    fu_strip_grid(401, 80, &cols, &rows, &tw, &th);
    CHECK(cols == 8 && rows == 1 && tw == 47 && th == 58, "grid 401 x 80: %d x %d of %.0f x %.0f", cols, rows, tw, th);
    fu_strip_grid(188, 68, &cols, &rows, &tw, &th);
    CHECK(cols == 4 && tw == 44 && th == 55, "grid 188 x 68: %d of %.0f x %.0f", cols, tw, th);
    fu_strip_grid(30, 68, &cols, &rows, &tw, &th);
    CHECK(cols == 1, "grid 30 wide: one tile at least");
    fu_strip_grid(2000, 68, &cols, &rows, &tw, &th);
    CHECK(cols == FU_STRIP_MAX_COLS, "grid 2000 wide: at most %d", FU_STRIP_MAX_COLS);
    /* the saved choice */
    CHECK(fu_strip_parse(NULL) == 1 && fu_strip_parse("") == 1 && fu_strip_parse("strip\n") == 1, "no choice: the strip");
    CHECK(fu_strip_parse("classic\n") == 0 && fu_strip_parse(" off") == 0, "classic: the layout before");
    /* (hot-strip) job pad skins: off with no setting saved (a phone from before: skins off, the new default) */
    CHECK(fu_skins_parse(NULL) == 0 && fu_skins_parse("") == 0 && fu_skins_parse("\n") == 0 && fu_skins_parse("junk") == 0,
        "skins: no / an unknown setting is off");
    CHECK(fu_skins_parse("on\n") == 1 && fu_skins_parse(" 1") == 1 && fu_skins_parse("off\n") == 0 && fu_skins_parse("0") == 0,
        "skins: on / off read");
    CHECK(!strcmp(fu_skins_set("WAR", 0), "crystal") && !strcmp(fu_skins_set("WAR", 1), "WAR") && !strcmp(fu_skins_set("crystal", 1), "crystal")
            && !strcmp(fu_skins_set(NULL, 1), "crystal") && !strcmp(fu_skins_set("", 0), "crystal"),
        "skins: off loads crystal, on the job's");
    /* (matte) the pad's look: matte with no setting saved, crystal when asked; a job's skin wins when skins are on */
    CHECK(fu_look_parse(NULL) == 1 && fu_look_parse("") == 1 && fu_look_parse("\n") == 1 && fu_look_parse("matte\n") == 1, "look: no setting is matte");
    CHECK(fu_look_parse("crystal\n") == 0 && fu_look_parse(" off") == 0 && fu_look_parse("0") == 0, "look: crystal read");
    CHECK(!strcmp(fu_look_set("WAR", 0, 1), "matte") && !strcmp(fu_look_set("WAR", 0, 0), "crystal") && !strcmp(fu_look_set("WAR", 1, 1), "WAR")
            && !strcmp(fu_look_set(NULL, 1, 1), "matte") && !strcmp(fu_look_set("crystal", 1, 0), "crystal"),
        "look: matte unless crystal is chosen; a job's skin over either");
    CHECK(fu_look_backdrop(0, 0) == FU_BACKDROP_GLASS && fu_look_backdrop(0, 1) == FU_BACKDROP_ART && fu_look_backdrop(1, 0) == FU_BACKDROP_ART,
        "look: matte draws its own body behind the strip");
    {   /* (matte) the plate on the Duo's cover screen, 466 wide, its foot at 678: the body's top, the keys, the wells */
        FuMatte m = fu_matte(0.0f, 466.0f, 678.0f);
        CHECK(fabsf(m.u - 466.0f / 1536.0f) < 1e-5f && fabsf(fm_y(&m, FM_H) - 678.0f) < 1e-3f, "matte: the plate fills the width and stands on the foot");
        CHECK(fm_y(&m, FM_BODY) > 350.0f + 100.0f, "matte: cover screen, the band over the body %.0f pt", fm_y(&m, FM_BODY) - 350.0f);
        CHECK(fm_x(&m, FM_KEY_X[3]) + FM_KEY_HW * m.u < fm_x(&m, FM_TYPE_X) - FM_TYPE_HW * m.u, "matte: the fourth key clear of Type");
        CHECK(fm_x(&m, FM_STICK_LX) + FM_WELL_R * m.u < fm_x(&m, FM_STICK_RX) - FM_WELL_R * m.u, "matte: the sticks' wells apart");
        CHECK(fm_y(&m, FM_STICK_Y) + FM_WELL_R * m.u <= 678.0f - FM_EDGE_CLEAR, "matte: the wells above the foot's clear strip");
        CHECK(fm_x(&m, FM_DPAD_X) + FM_DPAD_R * m.u < fm_x(&m, FM_STICK_LX) - FM_WELL_R * m.u, "matte: the left well clear of the D-pad's");
        {
            FmSpring sp = { 1.0f, 0.0f, 0.0f, 0.0f };
            float lo = 0.0f;
            for (int i = 0; i < 300; ++i) {
                fm_spring_step(&sp, 0.0f, 0.0f, 0, 0.001f);
                if (sp.x < lo) lo = sp.x;
            }
            CHECK(sp.x == 0.0f && sp.vx == 0.0f, "matte: a stick let go is at rest within 300 ms");
            CHECK(lo < -0.02f && lo > -0.25f, "matte: it overshoots a little (%.2f)", lo);
            FmStickLayer l[FM_SL_MAX];
            int nl = fm_stick_layers(0.0f, 0.0f, 100.0f, 1.0f, 0.0f, l);
            CHECK(nl <= FM_SL_MAX && l[nl - 2].what == FM_SL_CAP && l[nl - 2].x > l[1].x, "matte: the cap leans over its boot");
        }
        {
            FmRun q[3]; int nq;
            static const float bands[] = { 505.0f, 605.0f, 455.0f, 419.0f, 300.0f, 100.0f, 10.0f };
            for (unsigned i = 0; i < sizeof bands / sizeof *bands; ++i) {
                nq = fm_plate_runs(bands[i], q);
                int ok = nq >= 1 && nq <= 3 && fabsf(q[0].dst0) < 1e-3f && fabsf(q[nq - 1].src1 - FM_H) < 1e-3f;
                for (int j = 1; j < nq; ++j) ok = ok && fabsf(q[j].dst0 - q[j - 1].dst1) < 1e-3f;
                /* the body is never touched: the last run ends the picture at the band's rows plus the body's */
                ok = ok && (bands[i] < 189.0f || fabsf(q[nq - 1].dst1 - (bands[i] + FM_H - FM_BODY)) < 1e-2f);
                ok = ok && q[nq - 1].src0 <= FM_BODY && (q[nq - 1].dst1 - q[nq - 1].dst0) == (q[nq - 1].src1 - q[nq - 1].src0);
                CHECK(ok, "matte: the plate's runs for a band of %.0f rows", bands[i]);
            }
        }
    }
    CHECK(fu_skins_backdrop(0) == FU_BACKDROP_GLASS && fu_skins_backdrop(1) == FU_BACKDROP_ART, "skins: off draws the standard glass, on the skin's picture");
    /* (hot-art, Onzozo on 12-11h: "What happened to the face button and other button art") skins off: crystal loaded and
     * its art on the strip's buttons, over the glass panel; never Full UI's flat greys, skins off or on */
    CHECK(fu_skins_ios_look(1, 0) == 0 && fu_skins_ios_look(1, 1) == 0 && fu_skins_ios_look(0, 0) == 0,
        "skins: the strip's controls never in Full UI's grey look (off: crystal's art over the glass)");
    CHECK(!strcmp(fu_skins_set(NULL, 0), "crystal") && fu_skins_backdrop(0) == FU_BACKDROP_GLASS && !fu_skins_ios_look(1, 0),
        "skins off: crystal's art + the glass panel, not grey");
    /* the stroke: 1.5 - 2 pt, white at about 70% */
    CHECK(FU_STRIP_STROKE_PT >= 1.5f && FU_STRIP_STROKE_PT <= 2.0f && FU_STRIP_STROKE_ALPHA >= 0.6f && FU_STRIP_STROKE_ALPHA <= 0.8f
            && FU_STRIP_STROKE_GAP_PT >= 0.0f, "stroke: %.2f pt at %.2f", FU_STRIP_STROKE_PT, FU_STRIP_STROKE_ALPHA);
    CHECK(fabsf(fu_strip_stroke_r(20.0f) - (20.0f + FU_STRIP_STROKE_GAP_PT + FU_STRIP_STROKE_PT * 0.5f)) < 1e-4f,
        "stroke: its centre line just outside the rim");
    printf(fails ? "fullui_strip_test: %d failed\n" : "fullui_strip_test: ok\n", fails);
    return fails != 0;
}
