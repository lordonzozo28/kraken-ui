/* fullui_type_test.c - (r17f1) Full UI's typing request (host/fu_type.h, used by touch.c fu_type_request) reaches a
 * keyboard-up state from every entry (chat button, log search, Utility > Type: all xi.ui.type; the compose bar's
 * keyboard: xi.ui.keyboard), on the Duo's four shapes, including when SDL already marked text input active with no
 * keyboard on the screen - the r17f phone state that dropped every request. A small model of the frames after it:
 * the Space opens the game's line some frames later, host64's chat_keyboard (compose bar or SDL's keyboard) takes the
 * request only once the line is open, touch.c asks again when it sees the line open.
 *   clang -I host tests/fullui_type_test.c -o build/fullui_type_test && build/fullui_type_test */
#include <stdio.h>
#include "fu_type.h"

static int fails, checks;
static void expect(const char* what, int ok)
{
    ++checks;
    if (!ok)
        printf("FAIL %s\n", what), ++fails;
}

/* one request, then frames: returns 1 when a keyboard (SDL's or the compose bar) is up within 60 frames */
static int run(float kb, int tia, int shown, int comp, int line, int keyboard_only, int compose_on, int open_after, int r17f)
{
    int spaces = 0, request = 0, watch = 0, line_open = line, keyboard_up = (kb > 0.0f || comp || (tia && shown));
    int ntyping = line_open;
    if (r17f) /* the r17f rule: dropped whenever text input was marked active */
    {
        if (!(kb > 0.0f || tia))
            spaces += !keyboard_only, request = 1, watch = !keyboard_only;
    }
    else
    {
        int d = fu_type_decide(kb, tia, shown, comp, line, keyboard_only);
        if (d != FU_TYPE_ALREADY)
        {
            if (d & FU_TYPE_STOP_STALE)
                tia = 0;
            if ((d & 7) == FU_TYPE_SPACE)
                spaces = 1, watch = 1;
            request = 1;
        }
    }
    for (int f = 0; f < 60 && !keyboard_up; ++f)
    {
        if (spaces && f >= open_after)
            line_open = 1;
        /* touch.c fu_type_watch: the line seen open, the keyboard asked again */
        if (watch && line_open && !r17f)
            request = 1, watch = 0;
        /* host64 chat_keyboard */
        int asked = request;
        request = 0;
        if (compose_on)
        {
            int want = 0;
            if (line_open != ntyping)
                ntyping = line_open, want = line_open;
            if (asked)
                want = 1;
            if (!ntyping)
                want = 0;
            if (want)
                keyboard_up = 1;
        }
        else
        {
            int active = tia; /* SDL path: want == active returns; a stale active never starts again */
            int want = active;
            if (line_open != ntyping)
                ntyping = line_open, want = line_open;
            if (asked)
                want = 1;
            if (want != active && want)
                tia = 1, keyboard_up = 1;
        }
    }
    return keyboard_up;
}

/* (r17f1b) the bar's life over frames (16 ms each): Type at frame 0 shows it at once (early, 2500 ms grace); the
 * game's line opens at frame open_at (-1: never); events: a key typed at frame 10, the keyboard's own relayout (no
 * change for the decision), Cancel at cancel_at (the line closes). Returns the frame the bar went down (-1: still up
 * at frame 300) */
static int bar_life(int open_at, int cancel_at, int floating)
{
    int active = 1, want = 1;
    for (int f = 1; f <= 300; ++f)
    {
        int ms = f * 16;
        int line = open_at >= 0 && f >= open_at && !(cancel_at >= 0 && f >= cancel_at);
        int early = ms < 2500 && !(open_at >= 0 && f >= open_at);
        want = line ? 1 : want;
        int up = fu_compose_hold(floating, 1, line, active, active && early, want);
        if (!up)
            return f;
        active = up;
    }
    return -1;
}


/* (r17f1c) the bar's life over frames (60 a second) with no game line at all: it comes up at frame 0 (Type) and the
 * events given arrive at their frames; returns the frame it went down (-1: still up) and its reason in *why */
static int bar_frames(int frames, int ev_at, int ev, int fullui_off_at, int typing, int* why)
{
    FuBar b = { 0, 0 };
    fu_bar_up(&b, 0);
    *why = 0;
    for (int f = 1; f <= frames; ++f)
    {
        unsigned long long now = (unsigned long long)f * 1000ULL / 60ULL;
        int e = f == ev_at ? ev : 0;
        (void)typing; /* typing (edits, sends) is no event of the bar's life: it never reaches fu_bar_frame */
        int r = fu_bar_frame(&b, !(fullui_off_at > 0 && f >= fullui_off_at), e, now);
        if (r)
            return *why = r, f;
    }
    return -1;
}
static int cmd_is(const char* field, const char* want)
{
    char out[256];
    int ok = fu_compose_command(field, out, sizeof out);
    return want ? (ok && !strcmp(out, want)) : !ok;
}
static int keep_is(const char* field, const char* want)
{
    char out[128];
    fu_compose_keep(field, out, sizeof out);
    return !strcmp(out, want);
}

int main(void)
{
    static const char* shapes[] = { "cover", "inner", "cover turned", "inner turned" };
    static const char* entries[] = { "chat button", "log search", "Utility > Type", "compose bar keyboard" };
    char what[200];
    for (int s = 0; s < 4; ++s)
        for (int e = 0; e < 4; ++e)
            for (int comp = 0; comp < 2; ++comp)
                for (int stale = 0; stale < 2; ++stale)
                {
                    int kbonly = e == 3, line = e == 3;
                    snprintf(what, sizeof what, "%s, %s, %s, %s: a keyboard up", shapes[s], entries[e],
                        comp ? "compose bar on" : "SDL keyboard", stale ? "text input marked active before" : "clean");
                    expect(what, run(0.0f, stale, 0, 0, line, kbonly, comp, 3, 0));
                }
    /* the r17f rule fails the stale state (the test would have caught it) */
    expect("r17f rule: the stale state drops the chat button (model check)", !run(0.0f, 1, 0, 0, 0, 0, 1, 3, 1));
    /* already typing: nothing sent, left as it is */
    expect("keyboard up: left as it is", fu_type_decide(336.0f, 1, 1, 0, 1, 0) == FU_TYPE_ALREADY);
    expect("compose bar up: left as it is", fu_type_decide(0.0f, 0, 0, 1, 1, 0) == FU_TYPE_ALREADY);
    expect("SDL keyboard shown: left as it is", fu_type_decide(0.0f, 1, 1, 0, 1, 0) == FU_TYPE_ALREADY);
    /* the line already open: never a Space (it would type one) */
    expect("line open: the keyboard only", (fu_type_decide(0.0f, 0, 0, 0, 1, 0) & 7) == FU_TYPE_KEYBOARD);
    expect("stale: stopped first", fu_type_decide(0.0f, 1, 0, 0, 0, 0) == (FU_TYPE_STOP_STALE | FU_TYPE_SPACE));
    /* the r17f1 phone log: the line opened a few frames on (now that Space is held): the bar stays, typing included */
    expect("bar: line opens at frame 8 (130 ms): still up at 300", bar_life(8, -1, 1) == -1);
    expect("bar: line opens at frame 60 (the second Space): still up", bar_life(60, -1, 1) == -1);
    expect("bar: line never opens: down after the grace, not before 2.4 s", bar_life(-1, -1, 1) > 150);
    expect("bar: line never opens: down by 2.6 s", bar_life(-1, -1, 1) <= 163);
    expect("bar: Cancel (line closed) at frame 120: down then", bar_life(8, 120, 1) == 120);
    expect("bar: Full UI not floating: down at once", bar_life(8, -1, 0) == 1);
    /* (r17f1c) the bar with no game line: up for 60 s of frames, typed in or not; only the listed actions put it away */
    int why = 0;
    expect("r17f1c bar: 60 s of frames, nothing typed: still up", bar_frames(3600, -1, 0, -1, 0, &why) == -1);
    expect("r17f1c bar: 60 s of frames, typing all along: still up", bar_frames(3600, -1, 0, -1, 1, &why) == -1);
    expect("r17f1c bar: Cancel at 10 s: down then, by Cancel", bar_frames(3600, 600, FU_EV_CANCEL, -1, 1, &why) == 600 && why == FU_BAR_CANCEL);
    expect("r17f1c bar: swipe down: down, by the swipe", bar_frames(3600, 90, FU_EV_SWIPE, -1, 0, &why) == 90 && why == FU_BAR_SWIPE);
    expect("r17f2 bar: tap on the picture at 1 s: stays (taps go to the game)", bar_frames(3600, 60, FU_EV_TAP, -1, 0, &why) == -1);
    expect("r17f2 bar: tap at 100 ms (Type's own finger): stays", bar_frames(600, 6, FU_EV_TAP, -1, 0, &why) == -1);
    expect("r17f2 bar: tap at 30 s: stays", bar_frames(3600, 1800, FU_EV_TAP, -1, 0, &why) == -1);
    expect("r17f1c bar: Full UI off at 5 s: down", bar_frames(3600, -1, 0, 300, 0, &why) == 300 && why == FU_BAR_FULLUI_OFF);
    expect("r17f1c bar: app to the background: down", bar_frames(3600, 200, FU_EV_BACKGROUND, -1, 0, &why) == 200 && why == FU_BAR_BACKGROUND);
    expect("r17f1c bar: Type again: down", bar_frames(3600, 200, FU_EV_TYPE_AGAIN, -1, 0, &why) == 200 && why == FU_BAR_TYPE_AGAIN);
    expect("r17f1c bar: no event bits but these close it", bar_frames(3600, 100, 0x40 | 0x80, -1, 0, &why) == -1);
    for (int r = 1; r <= FU_BAR_TYPE_AGAIN; ++r)
        if (r != FU_BAR_TAP)
        expect("r17f1c bar: every reason named", fu_bar_reason(r)[0] != 0 && fu_bar_reason(r)[0] != '?');
    /* Send: the exact command per channel */
    expect("send: plain text said", cmd_is("hello there", "/s hello there"));
    expect("send: Say", cmd_is("/s hi all", "/s hi all"));
    expect("send: Party", cmd_is("/p pulling", "/p pulling"));
    expect("send: LS1", cmd_is("/l anyone up for Sky?", "/l anyone up for Sky?"));
    expect("send: LS2", cmd_is("/l2 hi", "/l2 hi"));
    expect("send: Tell", cmd_is("/t Lion on my way", "/t Lion on my way"));
    expect("send: /tell", cmd_is("/tell Lion ok", "/tell Lion ok"));
    expect("send: Shout", cmd_is("/sh LFG", "/sh LFG"));
    expect("send: a command as it is", cmd_is("/names", "/names"));
    expect("send: a spell by text", cmd_is("/ma \"Cure IV\" <stpc>", "/ma \"Cure IV\" <stpc>"));
    expect("send: trailing spaces dropped", cmd_is("/p hi   ", "/p hi"));
    expect("send: leading spaces dropped", cmd_is("   hi", "/s hi"));
    expect("send: empty sends nothing", cmd_is("", NULL));
    expect("send: spaces send nothing", cmd_is("    ", NULL));
    expect("send: Party prefix only sends nothing", cmd_is("/p ", NULL));
    expect("send: LS2 prefix only sends nothing", cmd_is("/l2 ", NULL));
    expect("send: /t name only sends nothing", cmd_is("/t Lion ", NULL));
    expect("send: /t only sends nothing", cmd_is("/t ", NULL));
    expect("send: /tell name only sends nothing", cmd_is("/tell Lion", NULL));
    /* after Send the field keeps the channel */
    expect("keep: Party", keep_is("/p pulling", "/p "));
    expect("keep: LS2", keep_is("/l2 hi", "/l2 "));
    expect("keep: Tell keeps the name", keep_is("/t Lion on my way", "/t Lion "));
    expect("keep: Say", keep_is("/s hi", "/s "));
    expect("keep: plain text: empty (Say)", keep_is("hello", ""));
    expect("keep: a command: cleared", keep_is("/names", ""));
    /* (r17g) a field's Send never reaches the command queue, whatever it holds; the chat's does as before */
    {
        static const char* lines[] = { "potion", "Hi-Potion +1", "/s hello", "/tell Name hi", "/fullui logfind ore", "/p ", "/ma \"Cure\" <me>", " ", "" };
        char cmd[512];
        for (size_t i = 0; i < sizeof lines / sizeof lines[0]; ++i)
        {
            for (int line = 0; line <= 1; ++line) /* a search of Full UI's is never the game's line, open or not */
            {
                int r = fu_compose_route(FU_PURPOSE_FIELD, line, lines[i], cmd, sizeof cmd);
                expect("a field's Send: never the command queue", r != FU_ROUTE_QUEUE && r != FU_ROUTE_LINE && cmd[0] == 0);
                expect("a field's Send: its text handed back when it has one", r == (lines[i][strspn(lines[i], " ")] ? FU_ROUTE_FIELD : FU_ROUTE_NONE));
            }
            /* (typing lane) a game window's field: never the command queue; into the game's line when it is open */
            int r = fu_compose_route(FU_PURPOSE_LINE, 1, lines[i], cmd, sizeof cmd);
            expect("a window's field, line open: into the game's line as typed", r == FU_ROUTE_LINE && !strcmp(cmd, lines[i]));
            r = fu_compose_route(FU_PURPOSE_LINE, 0, lines[i], cmd, sizeof cmd);
            expect("a window's field, line not open: never the command queue", r != FU_ROUTE_QUEUE && r != FU_ROUTE_LINE && cmd[0] == 0);
            /* a chat bar while the game's own line is open (a window's field tapped in the game, a hardware keyboard):
             * the line's, never /s */
            r = fu_compose_route(FU_PURPOSE_CHAT, 1, lines[i], cmd, sizeof cmd);
            expect("the game's line open under a chat bar: into the line, not the queue", r == FU_ROUTE_LINE && !strcmp(cmd, lines[i]));
        }
        expect("the chat's plain line: /s through the queue", fu_compose_route(FU_PURPOSE_CHAT, 0, "hello", cmd, sizeof cmd) == FU_ROUTE_QUEUE && !strcmp(cmd, "/s hello"));
        expect("the chat's command: as typed", fu_compose_route(FU_PURPOSE_CHAT, 0, "/p hi", cmd, sizeof cmd) == FU_ROUTE_QUEUE && !strcmp(cmd, "/p hi"));
    }
    /* (typing lane) line mode's frames: the game's line opening and closing under the bar */
    {
        expect("line mode: a chat bar over the open line", fu_line_mode(FU_PURPOSE_CHAT, 1));
        expect("line mode: a window's field over the open line", fu_line_mode(FU_PURPOSE_LINE, 1));
        expect("line mode: never a search of Full UI's", !fu_line_mode(FU_PURPOSE_FIELD, 1));
        expect("line mode: not while the line is shut", !fu_line_mode(FU_PURPOSE_LINE, 0) && !fu_line_mode(FU_PURPOSE_CHAT, 0));
        expect("line opens, no bar: the bar comes up for it", fu_line_open_action(0, FU_PURPOSE_CHAT, 0) == FU_LINE_OPEN_SHOW);
        expect("line opens under text_entry's bar with text: the bar's text goes in", fu_line_open_action(1, FU_PURPOSE_LINE, 3) == FU_LINE_OPEN_BAR_TO_LINE);
        expect("line opens under text_entry's empty bar: the line's text shown", fu_line_open_action(1, FU_PURPOSE_LINE, 0) == FU_LINE_OPEN_LINE_TO_BAR);
        expect("line opens under a chat bar (\"/p \"): the line is the truth", fu_line_open_action(1, FU_PURPOSE_CHAT, 3) == FU_LINE_OPEN_LINE_TO_BAR);
        expect("line closes: a bar up for it goes", fu_line_close_dismiss(1, 1, FU_PURPOSE_CHAT));
        expect("line closes: a window field's bar goes", fu_line_close_dismiss(1, 0, FU_PURPOSE_LINE));
        expect("line closes: a chat bar the player had up stays", !fu_line_close_dismiss(1, 0, FU_PURPOSE_CHAT));
        expect("put away in line mode: the line's Escape", fu_line_escape_on_dismiss(FU_BAR_CANCEL, 1) && fu_line_escape_on_dismiss(FU_BAR_SWIPE, 1));
        expect("to the background: no Escape (the line waits)", !fu_line_escape_on_dismiss(FU_BAR_BACKGROUND, 1));
        expect("the line closed itself: no Escape", !fu_line_escape_on_dismiss(FU_BAR_LINE_CLOSED, 1));
        expect("not in line mode: no Escape", !fu_line_escape_on_dismiss(FU_BAR_CANCEL, 0));
        FuBar b = { 0 };
        fu_bar_up(&b, 100);
        expect("the line closing puts the bar away, said why", fu_bar_frame(&b, 1, FU_EV_LINE_CLOSED, 200) == FU_BAR_LINE_CLOSED && !b.up);
    }
    /* (typing lane) the leak, frame by frame: a delivery name typed into a bar while the game's line is open never
     * reaches the queue, wherever the bar was opened from (Type, text_entry, the game opening its line itself) */
    {
        static const int purposes[] = { FU_PURPOSE_CHAT, FU_PURPOSE_LINE };
        static const char* names[] = { "Lion", "Ayame", "/s Lion", "Lion hello" };
        char cmd[512];
        int leaks = 0;
        for (int p = 0; p < 2; ++p)
            for (int n = 0; n < 4; ++n)
                leaks += fu_compose_route(purposes[p], 1, names[n], cmd, sizeof cmd) == FU_ROUTE_QUEUE;
        expect("no name typed into an open game line ever goes to the command queue", leaks == 0);
    }
    printf("%s: %d checks, %d failed\n", fails ? "FAILED" : "ok", checks, fails);
    return fails != 0;
}
