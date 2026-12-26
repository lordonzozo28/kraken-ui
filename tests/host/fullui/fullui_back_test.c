/* fullui_back_test.c (hot-fuback, Onzozo 12 Dec: "if I have the menu open and then I hit the full UI button, I then am
 * required to hit the shortcut with a 3-button press to get back to a button that can close me out of the menu") -
 * host/fu_back.h with host/fu_session.h, the replay of the phone's sequence and a sweep.
 *   clang -I host tests/fullui_back_test.c -o /tmp/back_test && /tmp/back_test
 *
 * The world: the game's windows by name (front: win[0]), the host's mode (0 Full UI, 1 Touch Controller), the session's
 * one state machine each frame (as modern.c: fu_back_frame, then fu_sess_frame), Escape closing the window in front a
 * few frames after it is pressed unless the window does not close on Back (a Yes/No that wants an answer). The player's
 * Full UI tap is modern.c's fu_back_ask: with a game window in front the closing, else Full UI at once.
 * The invariants:
 *   - Full UI and a game window never on screen together after the player's tap (from the switch on, no non-HUD window);
 *   - a window Back cannot close: the Touch Controller stays, the reason given, nothing pressed on a talk / question;
 *   - the mode button there and tappable in every state: Touch Controller's Full UI button (fu_kraken_show: Touch
 *     Controller from Touch) whenever the mode is 1, Full UI's Kraken whenever it is 0 (Lua, check_fuback.lua), a
 *     transition (taps wait) never longer than its own length;
 *   - stability: mode changes >= 1 s apart (the session's dwell; the player's tap comes 1 s or more after the session's). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fu_back.h"
#include "fu_kraken.h"
#include "fu_session.h"

static int failed, checks;
static void ok(int c, const char* what)
{
    ++checks;
    if (!c)
        printf("FAIL %s\n", what), failed = 1;
}

#define DT (1.0 / 60.0)
typedef struct
{
    FuSess s;
    FuBack b;
    double t;
    int mode;
    const char* win[24];
    int nwin;
    const char* stuck;     /* a window Back does not close (NULL none) */
    double close_at;       /* the window in front closes then (an Escape's effect; 0 none) */
    int escapes, escapes_on_question;
    int switched, refused, why;
    int coexist;           /* frames with Full UI and a game window together after the switch */
    int no_button;         /* frames with no mode button (or one that takes no tap for longer than a transition) */
    int busy_run, busy_max;
    int changes;
    double last_change, min_gap;
} World;

static void w_init(World* w)
{
    memset(w, 0, sizeof *w);
    fu_sess_init(&w->s, FU_TR_ZOOM);
    w->t = 1000.0, w->min_gap = 1e9;
}
static int hud(const char* n) { return fu_sess_hud(n); }
static int game_open(const World* w)
{
    for (int i = 0; i < w->nwin; ++i)
        if (!hud(w->win[i]))
            return 1;
    return 0;
}
static uint32_t w_set(const World* w)
{
    uint32_t set = 0;
    for (int i = 0; i < w->nwin; ++i)
        if (!hud(w->win[i]))
            set += fu_sess_hash(w->win[i]) * 2654435761u;
    return set;
}
static int w_menu(World* w) /* modern.c fu_sess_menu on this world */
{
    int latched_open = 0;
    for (int i = 0; i < w->nwin; ++i)
        if (fu_sess_latched(&w->s, fu_sess_hash(w->win[i])))
            latched_open = 1;
    const int behind = w->mode == 1 && latched_open ? FU_SS_BEHIND : 0;
    if (w->nwin == 0)
        return behind;
    const char* f = w->win[0];
    uint32_t h = fu_sess_hash(f);
    if (w->mode == 0)
    {
        int pass = !hud(f) && strncmp(f, "rem4", 4); /* (an NPC's line: Full UI's bubble, never passed) */
        if (pass)
            fu_sess_latch(&w->s, h);
        return pass ? FU_SS_FRONT : 0;
    }
    if (!hud(f))
        fu_sess_latch(&w->s, h);
    return !hud(f) || fu_sess_latched(&w->s, h) ? FU_SS_FRONT : behind;
}
static void w_open(World* w, const char* name)
{
    memmove(&w->win[1], &w->win[0], sizeof w->win[0] * (size_t)(w->nwin < 23 ? w->nwin : 23));
    w->win[0] = name, w->nwin = w->nwin < 24 ? w->nwin + 1 : 24;
}
static void w_close(World* w)
{
    if (w->nwin > 0)
        memmove(&w->win[0], &w->win[1], sizeof w->win[0] * (size_t)(w->nwin - 1)), --w->nwin;
}
static void w_hud(World* w)
{
    w->nwin = 0;
    const char* h[] = { "logwindo", "helpwind", "titlewin", "partywin", "netstat", "buff" };
    for (int i = 0; i < 6; ++i)
        w->win[w->nwin++] = h[i];
}
static void set_mode(World* w, int m)
{
    if (m == w->mode)
        return;
    if (w->changes)
    {
        double gap = w->t - w->last_change;
        if (gap < w->min_gap)
            w->min_gap = gap;
    }
    ++w->changes, w->last_change = w->t, w->mode = m;
}
/* the front's kind (modern.c fu_back_front) */
static int behind_open(const World* w) /* modern.c fu_sess_set's latched_open */
{
    for (int i = 0; i < w->nwin; ++i)
        if (!hud(w->win[i]) && fu_sess_latched(&w->s, fu_sess_hash(w->win[i])))
            return 1;
    return 0;
}
static int front_kind(const World* w, uint32_t* h)
{
    *h = 0;
    if (!w->nwin || hud(w->win[0]))
        return FU_BK_K_NONE;
    *h = fu_sess_hash(w->win[0]);
    return fu_back_kind(w->win[0], 0);
}
/* the player taps Full UI (modern.c fu_back_ask, then modern_ui_mode_set when it is not taken) */
static void w_tap_fullui(World* w)
{
    uint32_t h;
    if (w->mode == 0) /* (Full UI on already: modern_ui_mode_set, nothing to close) */
    {
        fu_sess_pick(&w->s);
        return;
    }
    if (front_kind(w, &h) == FU_BK_K_NONE && !behind_open(w) && !w->b.on)
    {
        fu_sess_pick(&w->s), set_mode(w, 0);
        return;
    }
    fu_back_begin(&w->b, w->t);
}
static void w_frame(World* w)
{
    /* the game: an Escape's window closes a few frames on, unless Back does not close it */
    if (w->close_at > 0 && w->t >= w->close_at)
    {
        w->close_at = 0;
        if (w->nwin && !hud(w->win[0]) && !(w->stuck && !strcmp(w->win[0], w->stuck)))
            w_close(w);
    }
    /* fu_back_frame */
    uint32_t h;
    int kind = front_kind(w, &h);
    if (w->b.on && w->mode == 0)
        fu_back_cancel(&w->b); /* (modern.c: Full UI on already, the closing stopped) */
    switch (fu_back_step(&w->b, w->t, h, kind, kind == FU_BK_K_NONE && behind_open(w)))
    {
    case FU_BK_ESCAPE:
        ++w->escapes;
        if (kind != FU_BK_K_MENU)
            ++w->escapes_on_question;
        w->close_at = w->t + 3 * DT;
        break;
    case FU_BK_SWITCH:
        ++w->switched, fu_sess_pick(&w->s), set_mode(w, 0);
        if (front_kind(w, &h) != FU_BK_K_NONE || behind_open(w))
            ++w->coexist; /* (switched with a game window still up: in front, or one the session has had drawn behind the
                           * HUD's; a window only listed after the session's guard ended it is not drawn, fu_session.h) */
        break;
    case FU_BK_REFUSE:
        ++w->refused, w->why = w->b.why;
        break;
    }
    /* fu_sess_frame */
    FuSessOut o = fu_sess_step(&w->s, w->t, w->mode, w_menu(w), w_set(w));
    if (o.to_pad)
        set_mode(w, 1);
    if (o.to_touch)
        set_mode(w, 0);
    /* the mode button: Full UI's Kraken (mode 0: check_fuback.lua holds it in every state) or the strip's Full UI button */
    int button = w->mode == 0 || fu_kraken_show(1, 0, 0, 1, 0, 0, 1, 0);
    w->busy_run = o.busy ? w->busy_run + 1 : 0;
    if (w->busy_run > w->busy_max)
        w->busy_max = w->busy_run;
    if (!button)
        ++w->no_button;
    w->t += DT;
}
static void w_run(World* w, double secs)
{
    for (int i = 0, n = (int)(secs / DT + 0.5); i < n; ++i)
        w_frame(w);
}
static void common(World* w, const char* tag)
{
    char what[200];
    snprintf(what, sizeof what, "%s: the mode button there every frame (%d without)", tag, w->no_button);
    ok(w->no_button == 0, what);
    snprintf(what, sizeof what, "%s: a transition (taps wait) never longer than its own (%d frames)", tag, w->busy_max);
    ok(w->busy_max <= (int)(fu_tr_len(FU_TR_ZOOM) / DT) + 2, what);
    snprintf(what, sizeof what, "%s: mode changes >= 1 s apart (%.2f s)", tag, w->changes > 1 ? w->min_gap : 9.0);
    ok(w->changes <= 1 || w->min_gap >= FU_SS_DWELL_S - 1e-9, what);
}

int main(void)
{
    char what[200];
    /* ---- the kinds ---- */
    ok(fu_back_kind("menuwind", 0) == FU_BK_K_MENU && fu_back_kind("comyn   ", 0) == FU_BK_K_MENU, "menus: Back closes them");
    ok(fu_back_kind("query", 0) == FU_BK_K_QUESTION, "an event's question: never pressed");
    ok(fu_back_kind("rem4abcd", 0) == FU_BK_K_TALK, "an NPC's line: never pressed");
    ok(fu_back_kind("logwindo", 1) == FU_BK_K_NONE && fu_back_kind("", 0) == FU_BK_K_NONE && fu_back_kind(NULL, 0) == FU_BK_K_NONE, "the HUD, none: Full UI may come");
    ok(!strcmp(fu_back_why(FU_BK_WHY_QUESTION), "Answer the game's question first") && fu_back_why(FU_BK_WHY_TALK)[0] && fu_back_why(FU_BK_WHY_STUCK)[0],
        "every refusal says why in one line");
    {
        FuBack b = { 0 };
        ok(fu_back_step(&b, 1.0, 5, FU_BK_K_MENU, 0) == FU_BK_WAIT, "not begun: nothing pressed");
        fu_back_begin(&b, 1.0);
        ok(fu_back_step(&b, 1.0, 5, FU_BK_K_MENU, 0) == FU_BK_ESCAPE, "begun on a menu: Back");
        ok(fu_back_step(&b, 1.1, 5, FU_BK_K_MENU, 0) == FU_BK_WAIT, "paced: nothing before the game had its time");
        fu_back_begin(&b, 1.2);
        ok(b.presses == 1, "a second tap while closing: the same closing");
        ok(fu_back_step(&b, 1.0 + FU_BK_PACE_S + 0.01, 5, FU_BK_K_MENU, 0) == FU_BK_ESCAPE, "still there: Back once more");
        ok(fu_back_step(&b, 1.0 + 2 * FU_BK_PACE_S + 0.03, 5, FU_BK_K_MENU, 0) == FU_BK_REFUSE && b.why == FU_BK_WHY_QUESTION && !b.on,
            "twice and still there: it wants an answer, given up");
        fu_back_begin(&b, 5.0);
        int n = 0, r = 0;
        for (int i = 0; i < 40 && (r = fu_back_step(&b, 5.0 + i * (FU_BK_PACE_S + 0.01), 100u + (uint32_t)i, FU_BK_K_MENU, 0)) == FU_BK_ESCAPE; ++i)
            ++n;
        ok(n == FU_BK_MAX && r == FU_BK_REFUSE && b.why == FU_BK_WHY_STUCK, "a new window each press: at most FU_BK_MAX presses, then given up");
    }

    /* ---- the replay (Onzozo's 12 Dec screenshot): the game's main menu open, the session's Touch Controller up; a tap on
     * the strip's Full UI button; the menu closes (Back); Full UI ---- */
    {
        World w;
        w_init(&w);
        w_hud(&w);
        w_run(&w, 0.5);
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        ok(w.mode == 1, "replay: the main menu open, the Touch Controller for it");
        w_tap_fullui(&w);
        ok(w.mode == 1, "replay: the tap does not put Full UI over the menu");
        w_run(&w, 3.0);
        ok(w.mode == 0 && !game_open(&w), "replay: the menu closed, Full UI");
        snprintf(what, sizeof what, "replay: one Back (%d), never on a question", w.escapes);
        ok(w.escapes == 1 && w.escapes_on_question == 0, what);
        ok(w.coexist == 0, "replay: Full UI and the game's menu never together");
        ok(w.switched == 1 && w.refused == 0, "replay: switched once, nothing refused");
        w_run(&w, 3.0);
        ok(w.mode == 0, "replay: Full UI stays (no session after it, nothing flaps)");
        common(&w, "replay");
    }
    /* ---- nested: the main menu, Equipment, an item's card: three Backs, each checked, then Full UI ---- */
    {
        World w;
        w_init(&w);
        w_hud(&w);
        w_run(&w, 0.5);
        w_open(&w, "menuwind"), w_run(&w, 0.4), w_open(&w, "equip"), w_run(&w, 0.4), w_open(&w, "iteminfo");
        w_run(&w, 2.0);
        w_tap_fullui(&w);
        w_run(&w, 4.0);
        snprintf(what, sizeof what, "nested: three Backs (%d), Full UI after, the windows gone", w.escapes);
        ok(w.escapes == 3 && w.mode == 0 && !game_open(&w) && w.coexist == 0, what);
        common(&w, "nested");
    }
    /* ---- the moogle (Onzozo 12 Dec, "Game window."): talk to it (its line: Full UI's bubble), its menu (myroom) opens as
     * the game's own window: the Touch Controller for it; chosen (the menu closes: Storage's own window, then Back out)
     * and Full UI again by the session itself; and again with the strip's Full UI button instead ---- */
    for (int k = 0; k < 2; ++k)
    {
        World w;
        w_init(&w);
        w_hud(&w);
        w_run(&w, 0.5);
        w_open(&w, "rem4abcd");
        w_run(&w, 1.5);
        ok(w.mode == 0, "moogle: its line in Full UI (the bubble)");
        w_close(&w), w_open(&w, "myroom");
        w_run(&w, 1.5);
        ok(w.mode == 1, "moogle: its menu the game's own window, the Touch Controller for it");
        if (k == 0)
        {
            w_open(&w, "storage"), w_run(&w, 1.0); /* (Storage chosen: its window over the menu) */
            w_close(&w), w_run(&w, 0.3), w_close(&w); /* (the player's Back, twice) */
            w_run(&w, 3.0);
            ok(w.mode == 0 && w.escapes == 0 && !game_open(&w), "moogle: chosen, backed out by the player: Full UI again, by the session");
        }
        else
        {
            w_tap_fullui(&w);
            w_run(&w, 3.0);
            snprintf(what, sizeof what, "moogle: the Full UI button: its menu closed (%d Back), Full UI", w.escapes);
            ok(w.mode == 0 && w.escapes == 1 && !game_open(&w) && w.coexist == 0, what);
        }
        common(&w, k ? "moogle, the Full UI button" : "moogle");
    }
    /* ---- the variant: a prompt Back does not close (a Yes/No that wants its answer): the Touch Controller stays, the reason ---- */
    {
        World w;
        w_init(&w);
        w_hud(&w);
        w_run(&w, 0.5);
        w_open(&w, "menuwind"), w_run(&w, 0.4), w_open(&w, "comyn");
        w.stuck = "comyn";
        w_run(&w, 2.0);
        w_tap_fullui(&w);
        w_run(&w, 4.0);
        snprintf(what, sizeof what, "prompt: the Touch Controller stays (mode %d), refused once (%d), \"%s\"", w.mode, w.refused, fu_back_why(w.why));
        ok(w.mode == 1 && w.refused == 1 && w.why == FU_BK_WHY_QUESTION && !w.switched, what);
        snprintf(what, sizeof what, "prompt: Back pressed at most twice (%d), the prompt and the menu still up", w.escapes);
        ok(w.escapes <= FU_BK_SAME && w.nwin && !strcmp(w.win[0], "comyn"), what);
        /* answered by the player: the session ends by itself, Full UI */
        w_close(&w), w_close(&w);
        w_run(&w, 3.0);
        ok(w.mode == 0, "prompt: answered and the menu closed by the player: Full UI again (the session's own end)");
        common(&w, "prompt");
    }
    /* ---- the variant: an event's question (query) and an NPC's line: never a Back, the reason ---- */
    for (int k = 0; k < 2; ++k)
    {
        World w;
        w_init(&w);
        w_hud(&w);
        if (k) /* (an NPC's line on the Touch Controller: the player's own pad; in Full UI it is the bubble, no session) */
            w.mode = 1, w.s.mode_seen = 1;
        w_run(&w, 0.5);
        w_open(&w, k ? "rem4abcd" : "query");
        w_run(&w, 2.0);
        int m0 = w.mode;
        w_tap_fullui(&w);
        w_run(&w, 2.0);
        snprintf(what, sizeof what, "%s: nothing pressed (%d), the mode as it was, \"%s\"", k ? "talk" : "question", w.escapes, fu_back_why(w.why));
        ok(w.escapes == 0 && w.mode == m0 && w.refused == 1 && w.why == (k ? FU_BK_WHY_TALK : FU_BK_WHY_QUESTION), what);
        common(&w, k ? "talk" : "question");
    }
    /* ---- no game window: Full UI at once, nothing pressed ---- */
    {
        World w;
        w_init(&w);
        w_hud(&w);
        w.mode = 1, w.s.mode_seen = 1;
        w_run(&w, 2.0);
        w_tap_fullui(&w);
        w_frame(&w);
        ok(w.mode == 0 && w.escapes == 0, "no game window: Full UI at once, nothing pressed");
    }
    /* ---- the sweep: names x sequences, the player tapping Full UI at random moments: the mode button always there,
     * never Full UI over a game window after a switch the tap made, mode changes >= 1 s apart once the tap waits a
     * second after the session's own change ---- */
    {
        const char* names[] = { "menuwind", "statcom2", "equip", "comyn", "query", "shop", "shopbuy", "iteminfo", "socialme", "evitem",
            "trade", "auc1", "mcr1edit", "rem4abcd", "myroom", "logwin2" };
        const int nn = (int)(sizeof names / sizeof names[0]);
        srand(1212);
        int fails = 0, nobutton = 0, coexist = 0, gapf = 0, taps = 0;
        for (int run = 0; run < 300; ++run)
        {
            World w;
            w_init(&w);
            w_hud(&w);
            w.stuck = (run % 5 == 0) ? "comyn" : NULL;
            w_run(&w, 0.3);
            for (int step = 0; step < 30; ++step)
            {
                int r = rand() % 10;
                if (r < 4 && w.nwin < 20)
                    w_open(&w, names[rand() % nn]);
                else if (r < 6)
                    w_close(&w);
                else if (r < 8 && w.t - w.last_change >= 1.0)
                    w_tap_fullui(&w), ++taps;
                w_run(&w, 0.2 + (rand() % 100) / 100.0 * 1.5);
                /* the player's own answer to a stuck prompt now and then */
                if (w.stuck && w.nwin && !strcmp(w.win[0], w.stuck) && rand() % 3 == 0)
                    w_close(&w);
            }
            nobutton += w.no_button, coexist += w.coexist;
            if (w.changes > 1 && w.min_gap < FU_SS_DWELL_S - 1e-9)
            {
                if (!gapf)
                    printf("  sweep run %d: a gap of %.2f s\n", run, w.min_gap);
                ++gapf;
            }
            if (w.busy_max > (int)(fu_tr_len(FU_TR_ZOOM) / DT) + 2)
                ++fails;
        }
        snprintf(what, sizeof what, "sweep: 300 runs, %d taps: the mode button there in every frame (%d without)", taps, nobutton);
        ok(nobutton == 0, what);
        snprintf(what, sizeof what, "sweep: no transition longer than its own (%d runs)", fails);
        ok(fails == 0, what);
        snprintf(what, sizeof what, "sweep: Full UI never over a game window after the tap's switch (%d frames)", coexist);
        ok(coexist == 0, what);
        snprintf(what, sizeof what, "sweep: mode changes >= 1 s apart (%d runs failed)", gapf);
        ok(gapf == 0, what);
    }
    printf("fullui_back_test: %d checks, %s\n", checks, failed ? "FAILED" : "all passed");
    return failed;
}
