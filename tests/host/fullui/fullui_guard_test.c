/* tests/fullui_guard_test.c - (r17g, after the Drop crash) the checks on every Lua-reachable call that writes into a
 * game window (host/fu_guard.h): a pick or row tap only on an item the window in front has, only on the window named,
 * never on a window that has gone; names Lua may pass.
 *   clang -I host tests/fullui_guard_test.c -o build/fullui_guard_test && build/fullui_guard_test */
#include <stdio.h>
#include "fu_guard.h"

static int fails, oks;
#define CHECK(c, what) ((c) ? (void)++oks : (void)(++fails, printf("FAIL: %s\n", what)))

int main(void)
{
    /* names (xi.ui.hold, menu_open, pick's window) */
    CHECK(fu_short_ok("inventor"), "an 8 letter name");
    CHECK(fu_short_ok("iuse"), "a short name");
    CHECK(!fu_short_ok("inventory"), "9 letters refused");
    CHECK(!fu_short_ok(""), "empty refused");
    CHECK(!fu_short_ok(NULL), "NULL refused");
    CHECK(!fu_short_ok("Inventor"), "capitals refused");
    CHECK(!fu_short_ok("menu inv"), "a space refused");
    CHECK(!fu_short_ok("a\x01"), "control bytes refused");
    /* items */
    int items[] = { 1, 2, 5 };
    CHECK(fu_item_in(items, 3, 5), "an item it has");
    CHECK(!fu_item_in(items, 3, 3), "an id it has not");
    CHECK(!fu_item_in(items, 3, 0), "item 0");
    CHECK(!fu_item_in(items, 3, -1), "a negative item");
    CHECK(!fu_item_in(items, 0, 1), "a window of no items");
    CHECK(!fu_item_in(NULL, 3, 1), "no items list");
    /* a pick asked from Lua */
    CHECK(fu_pick_check("iuse", items, 3, 2, NULL) == NULL, "a pick on the front window's item");
    CHECK(fu_pick_check("iuse", items, 3, 2, "iuse") == NULL, "named, the front one");
    CHECK(fu_pick_check("iuse", items, 3, 2, "inventor") != NULL, "named, another window in front");
    CHECK(fu_pick_check("iuse", items, 3, 9, NULL) != NULL, "an item outside the window's");
    CHECK(fu_pick_check("", items, 3, 1, NULL) != NULL, "no window in front (the window gone)");
    CHECK(fu_pick_check(NULL, items, 3, 1, NULL) != NULL, "no window at all");
    /* a queued write at the frame it is carried out: bound to the instance asked on */
    CHECK(fu_bound_ok(0x1000, 0x1000), "the same instance");
    CHECK(!fu_bound_ok(0x1000, 0x2000), "another instance in front (the window died, a new one came)");
    CHECK(!fu_bound_ok(0x1000, 0), "nothing in front");
    CHECK(fu_bound_ok(0, 0x2000), "a host tile (unbound) on the front window");
    /* a hold (modern.c fu_hold_frame): never left on a window that died or never showed */
    {
        int seen = 0;
        uint64_t gone = 0, since = 1000, until = since + 15000;
        CHECK(fu_hold_tick(&seen, &gone, since, until, 1500, 0) == 0, "hold: waits for its window a little");
        CHECK(fu_hold_tick(&seen, &gone, since, until, 3100, 0) == 3, "hold: its window never showed in 2 s: released");
        seen = 0, gone = 0;
        CHECK(fu_hold_tick(&seen, &gone, since, until, 1200, 1) == 0 && seen, "hold: its window in front");
        CHECK(fu_hold_tick(&seen, &gone, since, until, 2000, 0) == 0 && gone == 2000, "hold: the window gone, 1 s grace");
        CHECK(fu_hold_tick(&seen, &gone, since, until, 2500, 1) == 0 && gone == 0, "hold: back within the grace");
        CHECK(fu_hold_tick(&seen, &gone, since, until, 2600, 0) == 0, "hold: gone again");
        CHECK(fu_hold_tick(&seen, &gone, since, until, 3600, 0) == 2, "hold: the window dead 1 s: released");
        seen = 1, gone = 0;
        CHECK(fu_hold_tick(&seen, &gone, since, until, until, 1) == 1, "hold: its time, even with the window up");
    }
    /* (heal) a fault in a host call: off now, on again 3 s later in the same mode; 3 faults: left off */
    {
        FuHeal h = { 0 };
        CHECK(fu_heal_tick(&h, 2, 100) == 0, "heal: nothing without a fault");
        fu_heal_fault(&h);
        CHECK(fu_heal_tick(&h, 2, 1000) == -1, "heal: a fault turns Full UI off");
        CHECK(fu_heal_tick(&h, 0, 2000) == 0, "heal: still off before the delay");
        CHECK(fu_heal_tick(&h, 0, 1000 + FU_HEAL_DELAY_MS) == 2, "heal: on again in its mode (both)");
        CHECK(fu_heal_tick(&h, 2, 9000) == 0, "heal: once");
        fu_heal_fault(&h);
        CHECK(fu_heal_tick(&h, 1, 10000) == -1, "heal: a second fault");
        CHECK(fu_heal_tick(&h, 1, 10500) == 0 && !h.waiting, "heal: the player turned it on meanwhile: no restart of ours");
        fu_heal_fault(&h);
        CHECK(fu_heal_tick(&h, 1, 20000) == -2 && h.gave_up, "heal: the third fault: off, left off");
        CHECK(fu_heal_tick(&h, 0, 90000) == 0, "heal: no restart after giving up");
        FuHeal o = { 0 };
        fu_heal_fault(&o);
        CHECK(fu_heal_tick(&o, 0, 5) == 0 && !o.waiting, "heal: a fault while Full UI is off: nothing to turn back on");
    }
    printf("%d ok, %d failed\n", oks, fails);
    return fails != 0;
}
