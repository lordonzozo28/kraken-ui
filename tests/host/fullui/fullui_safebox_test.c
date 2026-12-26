/* fullui_safebox_test.c (12-11h): host/fu_safebox.h - the game's interface fitted into the safe area while Full UI (or a
 * game menu session's pad) is up - and host/fu_session.h - the session's switch to the Touch Controller and back.
 *   clang -I host tests/fullui_safebox_test.c -o /tmp/safebox_test && /tmp/safebox_test
 * The shapes: the iPhone Duo's inner screen (951 x 669 turned, 669 x 951 upright) and cover (678 x 466, 466 x 678), the
 * island left and right, iOS's status column reported or not. The windows: every rect Onzozo's 15:14 log listed. */
#include <stdio.h>
#include <string.h>

#include "fu_safebox.h"
#include "fu_session.h"

static int failed, checks;
static void ok(int c, const char* what)
{
    ++checks;
    if (!c)
        printf("FAIL %s\n", what), failed = 1;
}
static int inside(FuBox a, FuBox b) { return a.x0 >= b.x0 - 0.01f && a.y0 >= b.y0 - 0.01f && a.x1 <= b.x1 + 0.01f && a.y1 <= b.y1 + 0.01f; }
static int meets(FuBox a, FuBox b) { return a.x0 < b.x1 && b.x0 < a.x1 && a.y0 < b.y1 && b.y0 < a.y1; }

/* the 15:14-15:16 log's windows (menu target 950 x 668) */
static const struct
{
    const char* n;
    int r[4];
} WINS[] = {
    { "helpwind", { 130, 16, 820, 46 } }, { "titlewin", { 16, 16, 128, 46 } }, { "partywin", { 822, 518, 934, 552 } },
    { "netstat", { 822, 16, 934, 46 } }, { "buff", { 142, 48, 382, 52 } }, { "logwindo", { 16, 550, 382, 652 } },
    { "menuwind", { 822, 48, 934, 250 } }, { "statcom2", { 822, 48, 934, 266 } }, { "level", { 16, 208, 128, 296 } },
    { "persona", { 16, 16, 128, 206 } }, { "joblevel", { 130, 48, 382, 224 } }, { "trdskill", { 130, 48, 382, 140 } },
    { "btlskill", { 130, 48, 382, 210 } }, { "evitem", { 16, 48, 382, 296 } }, { "equip", { 126, 34, 316, 242 } },
    { "playermo", { 16, 460, 128, 548 } }, { "targetwi", { 822, 572, 934, 616 } }, { "iteminfo", { 130, 240, 496, 360 } },
    { "jobcselu", { 16, 362, 284, 548 } }, { "inventor", { 200, 48, 382, 238 } },
};
enum { NW = sizeof WINS / sizeof WINS[0] };

typedef struct
{
    const char* name;
    FuClearIn in;
    FuBox sys[3]; /* what iOS draws over (its status items, the island, the home indicator) */
    int nsys;
} Shape;

static void shape_check(const Shape* s, float mw, float mh)
{
    char what[200];
    FuBox p = { 0, 0, s->in.win_w, s->in.win_h };
    float f[4];
    int has = fu_menu_box(&s->in, p, mw, mh, f);
    FuBox b = fu_menu_box_pts(&s->in, p, mw, mh);
    snprintf(what, sizeof what, "%s: a box (the interface fitted)", s->name);
    ok(has, what);
    /* the box inside the safe area, its aspect the target's */
    FuBox safe = { s->in.safe_x, s->in.safe_y, s->in.safe_x + s->in.safe_w, s->in.safe_y + s->in.safe_h };
    if (s->in.safe_w <= 0)
        safe = p;
    snprintf(what, sizeof what, "%s: the box %.0f,%.0f-%.0f,%.0f inside the safe area %.0f,%.0f-%.0f,%.0f", s->name, b.x0, b.y0, b.x1, b.y1,
        safe.x0, safe.y0, safe.x1, safe.y1);
    ok(inside(b, safe), what);
    float asp = (b.x1 - b.x0) / (b.y1 - b.y0), want = mw / mh;
    snprintf(what, sizeof what, "%s: the aspect kept (%.4f, the target's %.4f)", s->name, asp, want);
    ok(asp > want * 0.999f && asp < want * 1.001f, what);
    snprintf(what, sizeof what, "%s: at least 3/4 of the size it was (%.3f)", s->name, (b.x1 - b.x0) / s->in.win_w);
    ok((b.x1 - b.x0) >= 0.70f * fu_minf(s->in.win_w, s->in.win_h * want), what);
    /* every window's mapped rect inside the box and clear of what iOS draws */
    for (int i = 0; i < NW; ++i)
    {
        FuBox m = fu_map_rect(f, p, mw, mh, (float)WINS[i].r[0], (float)WINS[i].r[1], (float)WINS[i].r[2], (float)WINS[i].r[3]);
        snprintf(what, sizeof what, "%s: %s inside the box", s->name, WINS[i].n);
        ok(inside(m, b), what);
        for (int k = 0; k < s->nsys; ++k)
        {
            snprintf(what, sizeof what, "%s: %s (%.0f,%.0f-%.0f,%.0f) clear of iOS's %d (%.0f,%.0f-%.0f,%.0f)", s->name, WINS[i].n, m.x0, m.y0, m.x1,
                m.y1, k, s->sys[k].x0, s->sys[k].y0, s->sys[k].x1, s->sys[k].y1);
            ok(!meets(m, s->sys[k]), what);
        }
    }
}


int main(void)
{
    const float MW = 950, MH = 668;
    /* inner turned, island left: the phone's first safe-area reading (867 x 635 at 0,0: the status column right), and a
     * later one (the whole window) with iOS's status bar frame as a column top right; the island on the right turned */
    Shape shapes[] = {
        { "inner turned, island left, safe 867x635", { 951, 669, 0, 0, 867, 635, 0, 0, 0, 0, 1 },
            { { 867, 0, 951, 334 }, { 0, 260, 40, 410 }, { 300, 648, 651, 669 } }, 3 },
        { "inner turned, safe the whole window, no status frame", { 951, 669, 0, 0, 951, 669, 0, 0, 0, 0, 1 },
            { { 867, 0, 951, 334 }, { 0, 260, 40, 410 }, { 300, 648, 651, 669 } }, 3 },
        { "(hot-flap) inner turned, no status frame: the 130x210 column", { 951, 669, 0, 0, 867, 635, 0, 0, 0, 0, 1 },
            { { 821, 0, 951, 210 }, { 0, 260, 40, 410 }, { 300, 648, 651, 669 } }, 3 },
        { "inner turned, status column 130x210 top right", { 951, 669, 0, 0, 951, 669, 821, 0, 130, 210, 1 },
            { { 821, 0, 951, 210 }, { 0, 260, 40, 410 }, { 300, 648, 651, 669 } }, 3 },
        { "inner turned, island right", { 951, 669, 0, 0, 867, 635, 0, 0, 0, 0, 1 },
            { { 867, 0, 951, 334 }, { 911, 260, 951, 410 }, { 300, 648, 651, 669 } }, 3 },
        { "inner upright", { 669, 951, 0, 82, 669, 835, 0, 0, 669, 54, 1 }, { { 0, 0, 669, 54 }, { 260, 0, 410, 40 } }, 2 },
        { "cover turned, island left", { 678, 466, 47, 0, 584, 445, 0, 0, 0, 0, 1 }, { { 0, 160, 40, 306 }, { 200, 445, 478, 466 } }, 2 },
        { "cover turned, island right", { 678, 466, 47, 0, 584, 445, 0, 0, 0, 0, 1 }, { { 638, 160, 678, 306 }, { 200, 445, 478, 466 } }, 2 },
        { "cover upright", { 466, 678, 0, 59, 466, 585, 0, 0, 466, 54, 1 }, { { 0, 0, 466, 54 }, { 160, 0, 306, 37 } }, 2 },
    };
    for (size_t i = 0; i < sizeof shapes / sizeof shapes[0]; ++i)
        shape_check(&shapes[i], MW, MH);
    /* the 15:14 case in numbers: the menu column's top rows clear of the clock column (x >= 867) */
    {
        FuBox p = { 0, 0, 951, 669 };
        float f[4];
        fu_menu_box(&shapes[0].in, p, MW, MH, f);
        FuBox m = fu_map_rect(f, p, MW, MH, 822, 48, 934, 250);
        printf("menuwind 822,48-934,250 -> %.1f,%.1f-%.1f,%.1f pt on the inner screen turned\n", m.x0, m.y0, m.x1, m.y1);
        ok(m.x1 <= 867.0f - 0.0f, "menuwind's right edge left of the status column");
        ok(m.x1 <= 951.0f - 130.0f, "(hot-flap) menuwind's right edge left of the 130 pt status column");
    }
    /* a desktop (no phone floors, the safe area the window): nothing to fit */
    {
        FuClearIn d = { 1280, 720, 0, 0, 1280, 720, 0, 0, 0, 0, 0 };
        FuBox p = { 0, 0, 1280, 720 };
        float f[4];
        ok(!fu_menu_box(&d, p, 1280, 720, f), "a desktop window: no box (the interface as the game lays it)");
    }
    /* the presented rect smaller than the window (the strip along the foot): the box inside it */
    {
        FuBox p = { 0, 0, 951, 560 };
        FuBox b = fu_menu_box_pts(&shapes[1].in, p, MW, MH);
        ok(inside(b, p) && b.y1 <= 560.0f, "the strip's picture: the box above the strip");
    }
    /* ---- the session (fu_session.h): its state machine is tests/fullui_session_test.c's; here its box and its HUD ---- */
    {
        ok(fu_sess_hud("logwindo") && fu_sess_hud("partywin") && fu_sess_hud("helpwind") && !fu_sess_hud("menuwind") && !fu_sess_hud("statcom2") &&
               !fu_sess_hud("equip   ") && fu_sess_hud(""),
            "session: the HUD is never a session's window");
        ok(!fu_sess_hud("comyn") && !fu_sess_hud("comyn   "), "(hot-flap) comyn, the game's Yes/No prompt, is a session's window (never the HUD)");
        /* one box for the whole session: the strip along the foot kept off in both modes, the same box either way */
        FuClearIn in = shapes[0].in;
        in.foot = 113.0f; /* fu_strip_height(669) */
        FuBox p = { 0, 0, 951, 669 };
        FuBox b1 = fu_menu_box_pts(&in, p, MW, MH), b2 = fu_menu_box_pts(&in, p, MW, MH);
        ok(b1.y1 <= 669.0f - 113.0f + 0.01f, "(hot-flap) the session's box above the strip");
        ok(!memcmp(&b1, &b2, sizeof b1), "(hot-flap) the session's box the same in both modes");
        float f[4];
        fu_menu_box(&in, p, MW, MH, f);
        FuBox m = fu_map_rect(f, p, MW, MH, 822, 48, 934, 250);
        printf("session box %.1f,%.1f-%.1f,%.1f; menuwind -> %.1f,%.1f-%.1f,%.1f pt\n", b1.x0, b1.y0, b1.x1, b1.y1, m.x0, m.y0, m.x1, m.y1);
        FuBox col = { 951 - 130, 0, 951, 210 };
        ok(!meets(m, col), "(hot-flap) the session's box: menuwind clear of the 130x210 status column");
        for (int i = 0; i < NW; ++i)
        {
            FuBox w = fu_map_rect(f, p, MW, MH, (float)WINS[i].r[0], (float)WINS[i].r[1], (float)WINS[i].r[2], (float)WINS[i].r[3]);
            char what[160];
            snprintf(what, sizeof what, "(hot-flap) the session's box: %s clear of the strip and the status column", WINS[i].n);
            ok(w.y1 <= 669.0f - 113.0f + 0.01f && !meets(w, col), what);
        }
    }
    printf("fullui_safebox_test: %d checks, %s\n", checks, failed ? "FAILED" : "all passed");
    return failed;
}
