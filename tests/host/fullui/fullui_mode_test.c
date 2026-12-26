/* fullui_mode_test.c - host/fu_mode.h: the three modes' host half.
 *   clang -I host tests/fullui_mode_test.c -o build/fullui_mode_test && build/fullui_mode_test */
#include <stdio.h>
#include "fu_mode.h"

static int n_ok, n_bad;
#define CHECK(c, what) do { if (c) n_ok++; else { n_bad++; printf("FAIL %s\n", what); } } while (0)

int main(void)
{
    int fu, hide;
    fu_mode_apply(FU_MODE_TOUCH, &fu, &hide);
    CHECK(fu == 1 && !hide, "touch: Full UI on, ours up");
    fu_mode_apply(FU_MODE_PAD, &fu, &hide);
    CHECK(fu == 0 && !hide, "pad: exactly Full UI off");
    fu_mode_apply(FU_MODE_GAME, &fu, &hide);
    CHECK(fu == 0 && hide, "game: Full UI off (the game's menus), ours hidden");
    CHECK(fu_mode_now(1, 0) == FU_MODE_TOUCH && fu_mode_now(0, 0) == FU_MODE_PAD && fu_mode_now(0, 1) == FU_MODE_GAME, "now");
    CHECK(fu_mode_parse("touch") == 0 && fu_mode_parse("pad") == 1 && fu_mode_parse("game") == 2 && fu_mode_parse("x") == -1, "parse");

    FuHold h = { 0 };
    /* three together, still, held */
    fu_hold_down(&h, 1, 100, 100, 0.00);
    fu_hold_down(&h, 2, 200, 100, 0.05);
    fu_hold_down(&h, 3, 300, 100, 0.10);
    CHECK(!fu_hold_check(&h, 0.50), "not yet at 0.4 s");
    fu_hold_move(&h, 2, 210, 105);
    CHECK(fu_hold_check(&h, 0.95), "three held 0.85 s: the sheet");
    CHECK(!fu_hold_check(&h, 1.50), "once a hold");
    fu_hold_up(&h, 1), fu_hold_up(&h, 2), fu_hold_up(&h, 3);
    CHECK(h.n == 0 && !h.fired, "all up: ready again");
    /* a thumb on the stick, two more much later: play, not the gesture */
    fu_hold_down(&h, 4, 60, 600, 0.0);
    fu_hold_down(&h, 5, 700, 400, 2.0);
    fu_hold_down(&h, 6, 760, 420, 2.1);
    CHECK(!fu_hold_check(&h, 4.0), "fingers that did not land together: none");
    fu_hold_up(&h, 4), fu_hold_up(&h, 5), fu_hold_up(&h, 6);
    /* moved */
    fu_hold_down(&h, 7, 100, 100, 0), fu_hold_down(&h, 8, 200, 100, 0), fu_hold_down(&h, 9, 300, 100, 0);
    fu_hold_move(&h, 8, 240, 100);
    CHECK(!fu_hold_check(&h, 2.0), "a finger moved 40 pt: none");
    fu_hold_up(&h, 7), fu_hold_up(&h, 8), fu_hold_up(&h, 9);
    /* four fingers */
    for (int i = 0; i < 4; ++i)
        fu_hold_down(&h, 20 + i, 100.f * i, 100, 0);
    CHECK(!fu_hold_check(&h, 2.0), "four fingers: none");
    for (int i = 0; i < 4; ++i)
        fu_hold_up(&h, 20 + i);
    CHECK(h.n == 0 && !h.extra, "four up: reset");
    /* one lifted then put back: spent until all are up */
    fu_hold_down(&h, 1, 0, 0, 0), fu_hold_down(&h, 2, 50, 0, 0), fu_hold_down(&h, 3, 99, 0, 0);
    fu_hold_up(&h, 3), fu_hold_down(&h, 3, 99, 0, 0.1);
    CHECK(!fu_hold_check(&h, 2.0), "a finger lifted and put back: none");

    FuPadOffer o = { 0 };
    CHECK(fu_offer_should(&o, 7, 0, FU_MODE_TOUCH, 1), "a controller: offered");
    CHECK(!fu_offer_should(&o, 7, 0, FU_MODE_TOUCH, 1), "the same connection: once");
    CHECK(!fu_offer_should(&o, 8, 1, FU_MODE_TOUCH, 1), "our virtual pad: never");
    CHECK(!fu_offer_should(&o, 9, 0, FU_MODE_GAME, 1), "already Game mode: no");
    CHECK(!fu_offer_should(&o, 10, 0, FU_MODE_PAD, 0), "before the game: no");
    fu_offer_gone(&o, 7);
    CHECK(fu_offer_should(&o, 7, 0, FU_MODE_PAD, 1), "reconnected: offered again");

    int noted = 0;
    CHECK(fu_crash_note(&noted, FU_MODE_TOUCH), "Full UI down in touch mode: the note");
    CHECK(!fu_crash_note(&noted, FU_MODE_TOUCH), "once a session");
    noted = 0;
    CHECK(!fu_crash_note(&noted, FU_MODE_GAME), "in game mode: nothing to say");

    printf("fullui_mode_test: %d ok, %d failed\n", n_ok, n_bad);
    return n_bad ? 1 : 0;
}
