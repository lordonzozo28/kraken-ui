/* fullui_talk_test.c (fixes 12-11): fu_talk.h - one NPC conversation, one look.
 * Frames 16 ms apart: pages with a gap of no window between them (the bubble held, never the band), a choice menu
 * mid-conversation (the hold ends at once: the menu is in front), a page that fails the strict read (the game's
 * window from then on, for the whole conversation, even when later pages read), and the next conversation after a
 * pause (the bubble again). */
#include <stdio.h>
#include "fu_talk.h"
enum { TALK = 2 };
static int fails;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL %s (t=%llu)\n", m, (unsigned long long)t); ++fails; } } while (0)
int main(void)
{
    FuTalkConv c = { 0, 0 };
    uint64_t t = 1000;
    int shown = 0, said, flips = 0, last = -1;
    /* frame: what is in front ('t' talk readable, 'u' talk unread, 'q' a choice menu, '-' nothing) */
    const char* script =
        "tttttttttt" "---" "tttttttt" "--" "ttttttt"     /* three pages, gaps of 3 and 2 frames: held */
        "qqqqq" "ttttt"                                    /* a choice mid-way, then a page */
        "uuuu" "--" "tttt" "-" "ttt"                       /* a page not read: the game's for the rest */
        "------------------------------------------------------------------------------------------------------------"
        "------------------------------------------------------------------------------------------------------------"
        "tttt" "--" "tttt";                                /* (3.5 s later) the next conversation: the bubble again */
    int game_from = -1, next_from = -1;
    for (int i = 0; script[i]; ++i, t += 16)
    {
        char f = script[i];
        int front = f != '-', talk = f == 't' || f == 'u';
        int game = fu_talk_conv(&c, talk, f == 'u', 1, t, &said);
        int kind = front ? (talk ? (game ? 0 : TALK) : 1) : 0;   /* the game's talk window: nothing of ours */
        if (fu_talk_hold(&c, front, kind, 1, shown == TALK, 1, t))
            kind = TALK;
        if (said == 1) game_from = i;
        if (said == 2) next_from = i;
        if (f == 'q') CHECK(kind == 1, "a choice in front: never held over it");
        if (i < 40 && f == '-') CHECK(kind == TALK, "a gap between readable pages: the bubble held");
        if (game_from >= 0 && next_from < 0 && talk) CHECK(game, "after a page not read: the game's window for every later page");
        if (game_from >= 0 && next_from < 0 && f == '-') CHECK(kind != TALK, "the game's conversation: no bubble held in a gap");
        if (last >= 0 && (kind == TALK) != (last == TALK)) ++flips;
        last = kind;
        shown = kind;
    }
    CHECK(game_from >= 0, "the unread page handed over");
    CHECK(next_from >= 0, "the conversation ended after its pause");
    CHECK(shown == TALK, "the next conversation: the bubble again");
    /* talk -> choice -> talk -> game's -> (long gap) -> talk: 6 changes at most; the old way had one per gap too */
    CHECK(flips <= 6, "few look changes");
    printf(fails ? "fullui_talk_test: %d failed\n" : "fullui_talk_test: ok (%d look changes)\n", fails ? fails : flips);
    return fails != 0;
}
