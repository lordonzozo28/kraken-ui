/* fullui_session_test.c (hot-flap, Onzozo's 18:15 phone: "Shut down? Yes/No" flipped Full UI <-> Touch Controller every
 * second) - host/fu_session.h, the one state machine that owns the mode while the game's own windows are up.
 *   clang -I host tests/fullui_session_test.c -o /tmp/session_test && /tmp/session_test
 *
 * A small world: the game's windows by name (a window's rect is never an input: one that moves while it opens is the same
 * window), the window in front, the host's mode. The detector is modern.c's: Full UI on, the window the host leaves to
 * the game (a "pass" window: not the HUD, not one a page of ours replaces); Full UI off, the window in front if it is not
 * the HUD, or one the session has latched. Each frame: fu_sess_step, then the switch it asks for (the next frame's mode).
 * The invariants, over the phone's own sequence and a sweep of names x sequences:
 *   - no mode change within 1 s of the one before (nothing of ours appears, disappears and reappears within 1 s);
 *   - at most one change to the pad and one back per open/close of the whole window set;
 *   - one box for the whole session (o.open from the first switch to the last). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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
    double t;
    int mode;        /* 0 Full UI, 1 Touch Controller */
    int changes;     /* mode changes */
    double last_change, min_gap;
    int to_pad, to_touch, blinks_max;
    int open_flips;  /* o.open turning off and on again inside a run that should be one session */
    int open_prev;
    int busy_frames;
    float min_fu_k, min_strip_k;
    const char* win[24]; /* the game's open windows (names); front: win[0] or NULL */
    int nwin;
    int front_none;  /* a frame with nothing in front (a 1-frame gap) */
    int force_mode;  /* -1: none; else the player's pick this frame */
    int guards;      /* (guard) o.guard frames */
} World;

static void w_init(World* w, int style)
{
    memset(w, 0, sizeof *w);
    fu_sess_init(&w->s, style);
    w->t = 1000.0, w->min_gap = 1e9, w->force_mode = -1, w->min_fu_k = 1, w->min_strip_k = 1;
}
static int hud(const char* n) { return fu_sess_hud(n); }
static uint32_t w_set(const World* w)
{
    uint32_t set = 0;
    for (int i = 0; i < w->nwin; ++i)
        if (!hud(w->win[i]))
            set += fu_sess_hash(w->win[i]) * 2654435761u;
    return set;
}
/* modern.c fu_sess_menu, on this world (Full UI's pass: any non-HUD window in front; the pad: non-HUD in front, or a
 * window the session has had in front still open). blind: a window the pad cannot see (the old bug's kind) */
static const char* blind;
/* (guard) a window the game keeps in its list but no longer draws (modern.c fu_win_drawn says no): the draw test only
 * judges the windows a session has had (holding it open behind something else); the window IN FRONT counts on the game's
 * own state alone. drawn_off: the test's self-check turned it off (fu_drawn_check) */
static const char* invisible;
static FuDrawnCheck drawn_chk;
static int drawn(const char* n) { return drawn_chk.off || !(invisible && !strcmp(n, invisible)); }
static int w_menu(World* w)
{
    int latched_open = 0;
    for (int i = 0; i < w->nwin; ++i)
        if (fu_sess_latched(&w->s, fu_sess_hash(w->win[i])) && drawn(w->win[i]) && !(blind && w->mode == 1 && !strcmp(w->win[i], blind)))
            latched_open = 1;
    const int behind = w->mode == 1 && latched_open ? FU_SS_BEHIND : 0;
    if (w->nwin == 0 || w->front_none)
        return behind;
    const char* f = w->win[0];
    uint32_t h = fu_sess_hash(f);
    if (w->mode == 0)
    {
        int pass = !hud(f);
        if (pass)
            fu_sess_latch(&w->s, h);
        return pass ? FU_SS_FRONT : 0;
    }
    if (blind && !strcmp(f, blind))
        return behind;
    if (!hud(f))
        fu_sess_latch(&w->s, h);
    return !hud(f) || fu_sess_latched(&w->s, h) ? FU_SS_FRONT : behind;
}
static void w_frame(World* w)
{
    if (w->force_mode >= 0)
        w->mode = w->force_mode, w->force_mode = -1;
    int before = w->mode;
    FuSessOut o = fu_sess_step(&w->s, w->t, w->mode, w_menu(w), w_set(w));
    w->guards += o.guard;
    if (o.blink > w->blinks_max)
        w->blinks_max = o.blink;
    if (o.to_pad)
        w->mode = 1, ++w->to_pad;
    if (o.to_touch)
        w->mode = 0, ++w->to_touch;
    if (w->mode != before)
    {
        if (w->changes)
        {
            double gap = w->t - w->last_change;
            if (gap < w->min_gap)
                w->min_gap = gap;
        }
        ++w->changes, w->last_change = w->t;
    }
    if (o.open && !w->open_prev && w->to_pad > 1)
        ++w->open_flips;
    w->open_prev = o.open;
    w->busy_frames += o.busy;
    if (o.fu_k < w->min_fu_k)
        w->min_fu_k = o.fu_k;
    if (o.strip_k < w->min_strip_k)
        w->min_strip_k = o.strip_k;
    w->t += DT;
}
static void w_run(World* w, double secs)
{
    for (int i = 0, n = (int)(secs / DT + 0.5); i < n; ++i)
        w_frame(w);
}
static void w_open(World* w, const char* name) /* the new window in front */
{
    memmove(&w->win[1], &w->win[0], sizeof w->win[0] * (size_t)(w->nwin < 23 ? w->nwin : 23));
    w->win[0] = name, w->nwin = w->nwin < 24 ? w->nwin + 1 : 24;
}
static void w_close(World* w) /* the window in front closes */
{
    if (w->nwin > 0)
        memmove(&w->win[0], &w->win[1], sizeof w->win[0] * (size_t)(w->nwin - 1)), --w->nwin;
}
static void w_close_all(World* w) /* every window of the game's closes (the HUD stays) */
{
    int k = 0;
    for (int i = 0; i < w->nwin; ++i)
        if (hud(w->win[i]))
            w->win[k++] = w->win[i];
    w->nwin = k;
}
static void w_hud(World* w)
{
    w->nwin = 0;
    const char* h[] = { "logwindo", "helpwind", "titlewin", "partywin", "netstat", "buff" };
    for (int i = 0; i < 6; ++i)
        w->win[w->nwin++] = h[i];
}

int main(void)
{
    char what[256];
    /* ---- j_shutdown_prompt: the 18:14:45-18:14:55 log, as the game did it (menuwind; socialme over it at :49; menuwind
     * and socialme gone and comyn, "Shut down?", in front at :51; its rect animating 414 -> 526 every time the game laid
     * it out). The old host saw comyn as HUD with Full UI off: a session over after 0.5 s and Full UI back each second ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_run(&w, 1.0);
        w_open(&w, "menuwind"); /* 18:14:45 */
        w_run(&w, 4.0);
        w_open(&w, "socialme"); /* 18:14:49 */
        w_run(&w, 1.5);
        w_close(&w), w_close(&w); /* 18:14:51: socialme and menuwind gone ... */
        w.front_none = 1, w_frame(&w), w.front_none = 0; /* (a frame with nothing in front between them) */
        w_open(&w, "comyn"); /* ... "Shut down?" in front (its rect moving: not an input) */
        int changes0 = w.changes;
        w_run(&w, 3.0);
        snprintf(what, sizeof what, "j_shutdown_prompt: zero mode flips over the 3 s with comyn in front (%d)", w.changes - changes0);
        ok(w.changes - changes0 == 0, what);
        ok(w.mode == 1, "j_shutdown_prompt: the Touch Controller stays up for Shut down?");
        ok(w.to_pad == 1 && w.to_touch == 0, "j_shutdown_prompt: one switch to the Touch Controller for the whole session");
        ok(w.open_flips == 0, "j_shutdown_prompt: one box for the whole session");
        ok(w.blinks_max == 0, "j_shutdown_prompt: no blink");
        /* the player answers No: comyn closes; Full UI again once, after 0.5 s */
        w_close(&w);
        w_run(&w, 2.0);
        ok(w.mode == 0 && w.to_touch == 1 && w.changes == 2, "j_shutdown_prompt: No: Full UI again, once");
        snprintf(what, sizeof what, "j_shutdown_prompt: changes at least 1 s apart (%.2f s)", w.min_gap);
        ok(w.min_gap >= FU_SS_DWELL_S - 1e-9, what);
        ok(w.min_fu_k < 0.05f && w.min_strip_k < 0.05f, "j_shutdown_prompt: both pieces zoomed (Zoom)");
    }
    /* ---- the old bug, kept as a witness: comyn as HUD in the pad (the 12-11h list) would end the session ---- */
    ok(!fu_sess_hud("comyn"), "comyn is not the HUD");
    /* ---- window set changes: menu -> sub-menu -> confirm prompt -> closing in any order: one switch each way ---- */
    {
        const char* seqs[][4] = { { "menuwind", "statcom2", "comyn", NULL }, { "menuwind", "equip", "iteminfo", "comyn" },
            { "shop", "shopbuy", "comyn", NULL }, { "query", "query2", NULL, NULL }, { "menuwind", "socialme", "linkshel", NULL } };
        for (size_t q = 0; q < sizeof seqs / sizeof seqs[0]; ++q)
            for (int order = 0; order < 2; ++order)
            {
                World w;
                w_init(&w, FU_TR_ZOOM);
                w_hud(&w);
                w_run(&w, 0.5);
                for (int i = 0; i < 4 && seqs[q][i]; ++i)
                {
                    w_open(&w, seqs[q][i]);
                    w_run(&w, i == 0 ? 0.6 : 0.15 + 0.1 * i);
                }
                if (order == 0)
                    while (w.nwin > 6)
                    {
                        w_close(&w), w_run(&w, 0.12); /* closing one by one, each 0.12 s */
                    }
                else
                    w_close_all(&w); /* all at once (Escape held) */
                w_run(&w, 3.0);
                snprintf(what, sizeof what, "set %s..., closed %s: one switch to the pad, one back (%d, %d), %d changes", seqs[q][0],
                    order ? "at once" : "one by one", w.to_pad, w.to_touch, w.changes);
                ok(w.to_pad == 1 && w.to_touch == 1 && w.changes == 2, what);
                ok(w.min_gap >= FU_SS_DWELL_S - 1e-9, "set: changes at least 1 s apart");
            }
    }
    /* ---- 1-frame gaps between windows in the pad: no switch back ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        for (int k = 0; k < 10; ++k)
        {
            w.front_none = 1, w_frame(&w), w.front_none = 0;
            w_run(&w, 0.3);
        }
        ok(w.to_pad == 1 && w.to_touch == 0 && w.changes == 1, "1-frame gaps: the pad stays");
    }
    /* ---- the window closing while Full UI zooms out: the transition finishes, never turned round ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, FU_SS_ENTER_S + 0.05); /* entered, zooming out */
        w_close(&w);
        w_run(&w, 3.0);
        ok(w.to_pad == 1 && w.to_touch == 1 && w.changes == 2, "closed mid-transition: it finishes, then the session ends once");
        snprintf(what, sizeof what, "closed mid-transition: the two changes at least 1 s apart (%.2f)", w.min_gap);
        ok(w.min_gap >= FU_SS_DWELL_S - 1e-9, what);
        /* a window again while the strip zooms out at the end: still finishes, the new set gets its own session */
        w_open(&w, "menuwind");
        w_run(&w, 3.0);
        ok(w.to_pad == 2 && w.mode == 1, "a new window after the session: a new session (once)");
    }
    /* ---- the player's override: the Kraken button's Full UI mid-session suppresses the auto-swap until it is over ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 1.5);
        ok(w.mode == 1, "override: the session's pad");
        w.force_mode = 0; /* the Kraken button: Full UI */
        w_run(&w, 0.1);
        int pads = w.to_pad;
        w_open(&w, "statcom2");
        w_run(&w, 3.0);
        ok(w.to_pad == pads && w.mode == 0 && w.s.held, "override: Full UI held, no auto-swap while the session lasts");
        w_close_all(&w);
        w_run(&w, 1.0);
        ok(!w.s.held, "override: the session over, the hold ends");
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        ok(w.to_pad == pads + 1 && w.mode == 1, "override: the next session switches again");
        /* the player's Touch Controller in a session (held) then the session's end: nothing switches it back */
        fu_sess_pick(&w.s); /* the Kraken button / the sheet: Touch Controller, the player's own (modern_ui_mode_set) */
        w_run(&w, 0.1);
        w_close_all(&w);
        w_run(&w, 3.0);
        ok(w.mode == 1, "override: the player's Touch Controller is never undone by the session");
    }
    /* ---- the blink detector: changes made from outside within 1 s (twice) pin the mode until every window closes ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 2.0); /* the pad */
        w.force_mode = 0, w_run(&w, 0.2);
        w.force_mode = 1, w_run(&w, 0.2);
        w.force_mode = 0, w_run(&w, 0.2);
        ok(w.blinks_max >= 2 && w.s.pinned, "blink: two violations pin the mode");
        int ch = w.changes;
        w_run(&w, 3.0);
        ok(w.changes == ch, "blink: pinned, no automatic switch while a game window is open");
        w_close_all(&w);
        w_run(&w, 1.0);
        ok(!w.s.pinned, "blink: unpinned once every game window has closed");
    }
    /* ---- a window behind a HUD window: the session lasts a while, then the 2 s guard (nothing of the game's IN FRONT)
     * ends it once; the window in front again later gets a new session (the guard leaves no set hysteresis) ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        w_open(&w, "logwin2"); /* the chat window over the menu */
        w_run(&w, 1.5);
        ok(w.mode == 1 && w.to_touch == 0, "behind a HUD window: the session lasts (menuwind drawn behind, 1.5 s)");
        w_run(&w, 2.0);
        ok(w.mode == 0 && w.to_touch == 1 && w.changes == 2 && w.guards == 1, "behind a HUD window 2 s: ended by the 2 s guard, once");
        w_run(&w, 3.0);
        ok(w.changes == 2, "behind a HUD window: nothing after the guard while it stays behind");
        w_close(&w); /* the chat window goes: menuwind in front again */
        w_run(&w, 2.0);
        ok(w.mode == 1 && w.to_pad == 2, "menuwind in front again after the guard: its session");
        w_close(&w);
        w_run(&w, 3.0);
        ok(w.mode == 0 && w.changes == 4 && w.min_gap >= FU_SS_DWELL_S, "closed: Full UI, every change >= 1 s apart");
    }
    /* ---- (guard) the window IN FRONT counts on the game's state alone (a wrong draw test never blocks a session); the
     * draw test only drops a latched window that no longer draws from holding the session behind something else ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        invisible = "menuwind"; /* the draw test says no draws in it (wrong coordinates, say) */
        w_open(&w, "menuwind");
        w_run(&w, 3.0);
        ok(w.mode == 1 && w.to_pad == 1 && w.guards == 0, "in front, the draw test saying no: the session still starts and lasts (game state)");
        w_open(&w, "logwin2"); /* a HUD window in front of it: menuwind only latched now, and not drawn */
        w_run(&w, 2.0);
        ok(w.mode == 0 && w.to_touch == 1 && w.guards == 0 && w.nwin > 1, "invisible but listed behind a HUD window: no hold, Full UI again (not the guard)");
        w_run(&w, 4.0);
        ok(w.changes == 2, "invisible but listed: nothing more while it stays so");
        invisible = NULL;
        w_close_all(&w);
        w_run(&w, 2.0);
        ok(w.mode == 0 && w.changes == 2, "invisible, then closed: nothing more");
    }
    /* ---- (guard) the draw test's self-check: 60 frames running with draws recorded and none in any window's frame:
     * off for the run (said once); a hit resets the count; frames with nothing recorded do not count ---- */
    {
        FuDrawnCheck d = { 0 };
        int said = 0;
        for (int i = 0; i < 59; ++i)
            said += fu_drawn_check(&d, 1, 0);
        said += fu_drawn_check(&d, 1, 1); /* a hit */
        for (int i = 0; i < 59; ++i)
            said += fu_drawn_check(&d, 1, 0);
        for (int i = 0; i < 30; ++i)
            said += fu_drawn_check(&d, 0, 0); /* nothing recorded: no count */
        ok(!d.off && said == 0, "drawn self-check: 59 misses, a hit, 59 more, frames unrecorded: still on");
        said += fu_drawn_check(&d, 1, 0);
        ok(d.off && said == 1, "drawn self-check: the 60th miss in a row: off, said once");
        for (int i = 0; i < 200; ++i)
            said += fu_drawn_check(&d, 1, i & 1);
        ok(d.off && said == 1, "drawn self-check: off for the run, never said again");
        /* off: the hidden flag alone, so a latched window the (wrong) test called invisible holds the session again */
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        drawn_chk = d;
        invisible = "menuwind";
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        w_open(&w, "logwin2");
        w_run(&w, 1.5);
        ok(w.mode == 1, "drawn test off: the latched window behind holds the session (the hidden flag alone)");
        w_run(&w, 1.5);
        ok(w.mode == 0 && w.guards == 1, "drawn test off: the 2 s guard still ends it");
        invisible = NULL;
        memset(&drawn_chk, 0, sizeof drawn_chk);
        w_close_all(&w);
        w_run(&w, 2.0);
    }
    /* ---- (guard) the drawn test fooled (a window listed and 'drawn' behind, never in front again): the 2 s guard ends
     * the session, logged, and the player's hold and the pin let go the same way ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "comyn");
        w_run(&w, 2.0);
        w.front_none = 1; /* nothing in front, comyn still listed and drawn: BEHIND */
        double t0 = w.t;
        while (w.mode == 1 && w.t - t0 < 5.0)
            w_frame(&w);
        snprintf(what, sizeof what, "guard: ended %.2f s after the last window in front (2 s + the transition)", w.t - t0);
        ok(w.mode == 0 && w.guards == 1 && w.t - t0 >= FU_SS_GUARD_S && w.t - t0 < FU_SS_GUARD_S + 0.4, what);
        w_run(&w, 3.0);
        ok(w.changes == 2, "guard: nothing after");
        w.front_none = 0;
        w_close_all(&w);
        w_run(&w, 2.0);
        /* the player's hold in a session that never ends by itself */
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        w.force_mode = 1, fu_sess_pick(&w.s);
        w_run(&w, 0.5);
        w.front_none = 1;
        w_run(&w, 2.5);
        ok(!w.s.held, "guard: the player's hold let go after 2 s with nothing in front");
        w.front_none = 0;
        w_close_all(&w);
        w_run(&w, 2.0);
    }
    /* ---- (guard) never during a transition: a window gone mid-transition, the guard waits for the transition ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 0.30); /* the zoom out running */
        w.front_none = 1;
        w_run(&w, 5.0);
        ok(w.min_gap >= FU_SS_DWELL_S && w.changes == 2 && w.mode == 0, "guard mid-transition: the transition finishes, one change each way, >= 1 s apart");
        w.front_none = 0;
    }
    /* ---- the set hysteresis, defence in depth: a pad blind to a window (the 12-11h bug's kind: comyn as HUD) ends the
     * session, Full UI sees the game's own window again - the same set: no second session, so no flap ---- */
    {
        World w;
        w_init(&w, FU_TR_ZOOM);
        w_hud(&w);
        blind = "comyn";
        w_open(&w, "comyn");
        w_run(&w, 6.0);
        snprintf(what, sizeof what, "a blind pad: at most one switch each way, never a flap (%d changes, %d blinks)", w.changes, w.blinks_max);
        ok(w.changes <= 2 && w.blinks_max == 0, what);
        w_open(&w, "query"); /* a different set: a session again */
        w_run(&w, 2.0);
        ok(w.mode == 1, "a blind pad: a different set of windows gets its session");
        blind = NULL;
    }
    /* ---- the transitions: Zoom ~220 ms, Fade ~150 ms, None at once; taps wait while one runs ---- */
    for (int st = FU_TR_ZOOM; st <= FU_TR_NONE; ++st)
    {
        World w;
        w_init(&w, st);
        w_hud(&w);
        w_open(&w, "menuwind");
        w_run(&w, 2.0);
        double want = fu_tr_len(st);
        snprintf(what, sizeof what, "transition %s: busy %.3f s going in (want %.2f)", fu_tr_name(st), w.busy_frames * DT, want);
        ok(w.busy_frames * DT >= want - 3 * DT && w.busy_frames * DT <= want + 3 * DT, what);
        ok(w.to_pad == 1, "transition: one switch");
        if (st == FU_TR_NONE)
            ok(w.min_fu_k == 1.0f && w.min_strip_k == 1.0f, "transition none: nothing drawn in between");
    }
    {
        float sc, a;
        fu_tr_look(FU_TR_ZOOM, 0, 0.0f, &sc, &a);
        ok(sc > 0.939f && sc < 0.941f && a == 0.0f, "zoom: Full UI leaves at 0.94, faded out");
        fu_tr_look(FU_TR_ZOOM, 1, 0.0f, &sc, &a);
        ok(sc > 0.899f && sc < 0.901f && a == 0.0f, "zoom: the strip arrives from 0.90");
        fu_tr_look(FU_TR_ZOOM, 1, 1.0f, &sc, &a);
        ok(sc == 1.0f && a == 1.0f, "zoom: at rest 1, 1");
        fu_tr_look(FU_TR_FADE, 0, 0.5f, &sc, &a);
        ok(sc == 1.0f && a == 0.5f, "fade: alpha only");
        ok(fu_tr_parse("fade\n") == FU_TR_FADE && fu_tr_parse("none") == FU_TR_NONE && fu_tr_parse("") == FU_TR_ZOOM && fu_tr_parse(NULL) == FU_TR_ZOOM,
            "transition.txt parsed (no file: zoom)");
    }
    /* ---- the sweep: names x sequences (menu, sub-menu, confirm prompt, NPC dialog, shop; closing in any order; 1-frame
     * gaps; a window that moves is the same window): changes >= 1 s apart, at most 2 per open/close of the whole set ---- */
    {
        const char* names[] = { "menuwind", "statcom2", "equip", "comyn", "query", "shop", "shopbuy", "iteminfo", "socialme", "evitem",
            "trade", "auc1", "mcr1edit", "logwin2" /* (HUD, in front sometimes) */ };
        const int nn = (int)(sizeof names / sizeof names[0]);
        srand(1215);
        int worst_gap_fail = 0, worst_count_fail = 0, runs = 0;
        for (int run = 0; run < 400; ++run)
        {
            World w;
            w_init(&w, run % 3);
            w_hud(&w);
            w_run(&w, 0.3);
            int episodes = 0, was_open = 0;
            for (int step = 0; step < 40; ++step)
            {
                int r = rand() % 10;
                if (r < 4 && w.nwin < 20)
                    w_open(&w, names[rand() % nn]);
                else if (r < 7)
                    w_close(&w);
                else if (r < 8)
                    w_close_all(&w);
                else if (r < 9)
                {
                    w.front_none = 1, w_frame(&w), w.front_none = 0;
                }
                int open = 0;
                for (int i = 0; i < w.nwin; ++i)
                    open |= !hud(w.win[i]);
                if (open && !was_open)
                    ++episodes;
                was_open = open;
                w_run(&w, (rand() % 100) / 100.0 * ((rand() % 4) ? 0.4 : 2.0));
            }
            w_close_all(&w);
            w_run(&w, 3.0);
            ++runs;
            if (w.changes > 1 && w.min_gap < FU_SS_DWELL_S - 1e-9)
                ++worst_gap_fail;
            if (w.changes > 2 * episodes || w.mode != 0) /* (every window closed: Full UI again) */
            {
                if (!worst_count_fail)
                    printf("  sweep run %d: %d changes, %d episodes, mode %d at the end\n", run, w.changes, episodes, w.mode);
                ++worst_count_fail;
            }
        }
        snprintf(what, sizeof what, "sweep: %d runs, mode changes always >= 1 s apart (%d failed)", runs, worst_gap_fail);
        ok(worst_gap_fail == 0, what);
        snprintf(what, sizeof what, "sweep: at most one change each way per open/close of the window set, Full UI at the end (%d failed)",
            worst_count_fail);
        ok(worst_count_fail == 0, what);
    }
    printf("fullui_session_test: %d checks, %s\n", checks, failed ? "FAILED" : "all passed");
    return failed;
}
