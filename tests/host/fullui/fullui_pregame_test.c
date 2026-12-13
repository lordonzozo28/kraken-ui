/* (r17o) Full UI before the game: the stages of Onzozo's 10:55 recording and a logout, replayed through fu_pregame.h.
 * Asserts: nothing of Full UI's (mode 0) at the title, the character list, the log-in yes / no, the lobby's bar and
 * the fades between them; a progress bar is never a window of ours; Full UI back only after 2 s in a zone; zoning in
 * the game leaves it alone; the player's own off before the game holds. */
#include "fu_pregame.h"
#include <stdio.h>
#include <string.h>

static int checks, fails;
#define OK(c, m) do { ++checks; if (!(c)) { ++fails; printf("FAIL: %s\n", m); } } while (0)

typedef struct { const char* what; const char* win; int login; int ms; int want; } Stage; /* want: Full UI's mode during it */

int main(void)
{
    OK(fu_win_class("menu    loby2win") == FU_WC_PREGAME, "title menu not pre-game");
    OK(fu_win_class("menu    dbnamese") == FU_WC_PREGAME, "character list not pre-game");
    OK(fu_win_class("menu    ptc6yesn") == FU_WC_PREGAME, "log-in yes / no not pre-game");
    OK(fu_win_class("menu    netbar  ") == (FU_WC_PREGAME | FU_WC_PROGRESS), "the bar not a progress bar");
    OK(fu_win_class("menu    query   ") == 0 && fu_win_class("menu    comyn   ") == 0, "an NPC's menu taken for the lobby's");
    OK(fu_win_class(NULL) == 0 && fu_win_class("") == 0, "no window misread");

    static const Stage S[] = {
        { "in a zone",                 "",                 2, 5000, 1 },
        { "logout: the bar",           "menu    netbar  ", 2, 1500, 0 },
        { "fade to black",             "",                 0,  500, 0 },
        { "title menu",                "menu    loby2win", 0, 2500, 0 },
        { "fade",                      "",                 0,  500, 0 },
        { "character list",            "menu    dbnamese", 0, 3000, 0 },
        { "log in with ...? yes / no", "menu    ptc6yesn", 0, 1000, 0 },
        { "fade (stale status)",       "",                 2,  900, 0 },   /* a stale 2 under 2 s: not in */
        { "the bar again",             "menu    netbar  ", 1, 1500, 0 },
        { "zoning in",                 "",                 1, 1000, 0 },
        { "first 2 s in the zone",     "",                 2, 1900, 0 },
        { "in the zone",               "",                 2, 3000, 1 },
        { "zone change (zoning)",      "",                 1, 2000, 1 },   /* in the game: left alone */
        { "the new zone",              "",                 2, 2000, 1 },
        { "zone change (login 0, ~6 s)", "",               0, 6000, 1 },   /* (r17r) the phone's zoning: Full UI stays */
        { "the next zone",             "",                 2, 2000, 1 },
        { "zone change (0 then 1)",    "",                 0, 3000, 1 },
        { "zone change, still zoning", "",                 1, 2000, 1 },
        { "in that zone",              "",                 2, 2000, 1 },
        { "logout to the title",       "menu    loby2win", 0, 2000, 0 },
        { "back in: the character list", "menu    dbnamese", 0, 1500, 0 },
        { "back in: zoning",           "",                 0, 3000, 0 },   /* away stays away until a zone */
        { "back in: the zone",         "",                 2, 3000, 1 },
        { "a zone change again",       "",                 0, 6000, 1 },
        { "disconnect: no lobby yet",  "",                 0, 4000, 1 },   /* (Full UI's chrome waits for login 2) */
        { "disconnect: the title",     "menu    loby2win", 0, 2000, 0 },
        { "in again after it",         "",                 2, 3000, 1 },
    };
    /* (r17r) the app's start: login 0 and no lobby window yet (before the title is drawn): put aside */
    {
        FuPregame p0 = { 0 };
        OK(fu_pregame_step(&p0, 1, 0, 0, 1) == 0, "the app's start (login 0, no zone seen): Full UI not put aside");
    }
    FuPregame pg = { 0 };
    int mode = 1;
    uint64_t t = 1;
    for (size_t i = 0; i < sizeof S / sizeof S[0]; ++i)
    {
        int bad = 0, progress_card = 0;
        for (int ms = 0; ms < S[i].ms; ms += 16, t += 16)
        {
            int lobby = (fu_win_class(S[i].win) & FU_WC_PREGAME) != 0;
            int to = fu_pregame_step(&pg, mode, S[i].login, lobby, t);
            if (to >= 0)
                mode = to;
            /* the last 100 ms of a stage is what it settles to; in a pre-game stage every frame counts */
            if ((S[i].want == 0 && mode != 0) || (S[i].want && ms >= S[i].ms - 100 && mode != S[i].want))
                bad = 1;
            if (S[i].want && strstr(S[i].what, "zone change") && mode == 0)
                bad = 1; /* (r17r) a zone change: never put aside at any frame */
            if (mode > 0 && (fu_win_class(S[i].win) & FU_WC_PROGRESS))
                progress_card = 1; /* (in the game's frame the host drops the window: front = 0) */
        }
        char m[160];
        snprintf(m, sizeof m, "stage \"%s\": Full UI %s", S[i].what, S[i].want ? "not back" : "drawn before the game");
        OK(!bad, m);
        snprintf(m, sizeof m, "stage \"%s\": a progress bar under Full UI", S[i].what);
        OK(!progress_card, m);
    }
    /* (r17r) the first zone-in after the app starts: away from the first frame, back 2 s into the zone, a zone change after */
    {
        static const Stage F[] = {
            { "app start (no window)", "",                 0, 1500, 0 },
            { "title",                 "menu    loby2win", 0, 1500, 0 },
            { "characters",            "menu    dbnamese", 0, 1500, 0 },
            { "the bar",               "menu    netbar  ", 0, 1500, 0 },
            { "zoning in (login 0)",   "",                 0, 3000, 0 },
            { "first 2 s",             "",                 2, 1900, 0 },
            { "in",                    "",                 2, 2000, 1 },
            { "zone change",           "",                 0, 6000, 1 },
            { "new zone",              "",                 2, 2000, 1 },
        };
        FuPregame q = { 0 };
        int md = 1;
        uint64_t tt = 1;
        for (size_t i = 0; i < sizeof F / sizeof F[0]; ++i)
        {
            int bad = 0;
            for (int ms = 0; ms < F[i].ms; ms += 16, tt += 16)
            {
                int to = fu_pregame_step(&q, md, F[i].login, (fu_win_class(F[i].win) & FU_WC_PREGAME) != 0, tt);
                if (to >= 0)
                    md = to;
                if ((F[i].want == 0 && md != 0) || (F[i].want && md != F[i].want && ms >= F[i].ms - 100))
                    bad = 1;
                if (F[i].want && !strcmp(F[i].what, "zone change") && md == 0)
                    bad = 1; /* (never put aside at any frame of a zone change: no classic pad, no cropped flash) */
            }
            char m[160];
            snprintf(m, sizeof m, "first start, stage \"%s\": Full UI %s", F[i].what, F[i].want ? "not on" : "drawn before the game");
            OK(!bad, m);
        }
    }
    /* the player's /fullui off at the title: the host clears away (modern_fullui_set), so it stays off in the zone */
    pg.away = 1, mode = 0;
    pg.away = 0; /* (as modern_fullui_set(0) does with g_fu_away) */
    for (int ms = 0; ms < 5000; ms += 16, t += 16)
    {
        int to = fu_pregame_step(&pg, mode, 2, 0, t);
        if (to >= 0)
            mode = to;
    }
    OK(mode == 0, "the player's off at the title was turned back on in the zone");
    /* (r17r, Onzozo: "We need to get rid of all the unnecessary stuff on the screen") the classic layer (band, its bar, the
     * weapon-skill ring, the readout, the pad) put away before a character is loaded, in either mode, a Back button
     * only: hide 1 at the start, the title, the character list, the yes / no, the lobby bar and the fades; 0 from 2 s in a
     * zone; a zone change keeps it 0 (no flash of the pad); a logout / disconnect to the title puts it away again */
    {
        static const Stage H[] = {
            { "app start",             "",                 0, 1500, 1 },
            { "title",                 "menu    loby2win", 0, 2000, 1 },
            { "title's Config",        "menu    lobycwin", 0, 1000, 1 },
            { "fade",                  "",                 0,  500, 1 },
            { "character list",        "menu    dbnamese", 0, 2000, 1 },
            { "yes / no",              "menu    ptc6yesn", 0, 1000, 1 },
            { "lobby bar",             "menu    netbar  ", 0, 2000, 1 },
            { "fade into the zone",    "",                 0, 1500, 1 },
            { "first 2 s in the zone", "",                 2, 1900, 1 },
            { "in the zone",           "",                 2, 3000, 0 },
            { "zone change (login 0)", "",                 0, 6000, 0 },
            { "zone change (login 1)", "",                 1, 2000, 0 },
            { "next zone",             "",                 2, 3000, 0 },
            { "logout: the bar",       "menu    netbar  ", 2, 1500, 1 },
            { "logout fade",           "",                 0,  500, 1 },
            { "title again",           "menu    loby2win", 0, 1500, 1 },
            { "characters again",      "menu    dbnamese", 0, 1500, 1 },
            { "loading again",         "",                 0, 3000, 1 },
            { "in again: first 2 s",   "",                 2, 1900, 1 },
            { "in again",              "",                 2, 3000, 0 },
            { "disconnect: login 0",   "",                 0, 3000, 0 },   /* (no lobby window yet: as a zone change) */
            { "disconnect: the title", "menu    loby2win", 0, 1500, 1 },
        };
        for (int mode0 = 0; mode0 <= 1; ++mode0)   /* Full UI chosen or not: the same */
        {
            FuPregame q = { 0 };
            int md = mode0;
            uint64_t tt = 1;
            for (size_t i = 0; i < sizeof H / sizeof H[0]; ++i)
            {
                int bad = 0;
                for (int ms = 0; ms < H[i].ms; ms += 16, tt += 16)
                {
                    int lob = (fu_win_class(H[i].win) & FU_WC_PREGAME) != 0;
                    int to = fu_pregame_step(&q, md, H[i].login, lob, tt);
                    if (to >= 0)
                        md = to;
                    int hd = fu_pregame_hide(&q, H[i].login, lob, tt);
                    if (H[i].want ? !hd : (hd && ms >= 200)) /* (into the zone: the 2 s end in its first frames) */
                        bad = 1;
                }
                char m[200];
                snprintf(m, sizeof m, "classic layer (Full UI %s), stage \"%s\": %s", mode0 ? "chosen" : "off", H[i].what,
                    H[i].want ? "drawn before the game" : "put away in the game");
                OK(!bad, m);
            }
        }
    }
    printf("pregame test: %d checks, %d failed\n", checks, fails);
    return fails != 0;
}
