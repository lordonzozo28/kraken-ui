/* fullui_child_test.c (fixes 12-11b): fu_child.h - a window the game's own window opened is the game's own too.
 * The trade sequence as the host sees it (window instances as numbers): the trade window handed over (own), OK opens the
 * item list on top (a child: not replaced), a quantity prompt on top of that (a child), back to the trade window, the
 * trade closed and then the Items menu opened on its own (not a child: our Bags page as before). */
#include <stdio.h>
#include "fu_child.h"
static int fails;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL %s\n", m); ++fails; } } while (0)
int main(void)
{
    enum { HANDOVER = 0x1000, INVENTOR = 0x2000, QUANTITY = 0x3000, MENUWIND = 0x4000 };
    CHECK(!fu_child_of_game(HANDOVER, HANDOVER, 1, 0, 0), "the trade window itself is the own window, not its child");
    CHECK(fu_child_of_game(INVENTOR, HANDOVER, 1, 0, 0), "the item list over the open trade window: the game's");
    CHECK(fu_child_of_game(QUANTITY, HANDOVER, 1, INVENTOR, 1), "a quantity prompt over the item list: the game's");
    CHECK(fu_child_of_game(INVENTOR, 0, 0, HANDOVER, 1), "the item list over a window handed to the game: the game's");
    CHECK(!fu_child_of_game(INVENTOR, HANDOVER, 0, 0, 0), "the trade closed: the Items menu is not its child");
    CHECK(!fu_child_of_game(MENUWIND, 0, 0, 0, 0), "nothing of the game's open: not a child");
    CHECK(!fu_child_of_game(0, HANDOVER, 1, 0, 0), "nothing in front: not a child");
    printf(fails ? "fullui_child_test: %d failed\n" : "fullui_child_test: ok\n", fails);
    return fails != 0;
}
