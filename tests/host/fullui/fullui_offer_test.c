/* fullui_offer_test.c - (typing lane) host/fu_offer.h: xi.ui.offer_item's driver against a small model of the game's
 * trade / delivery windows, its item list (8 rows visible, a scroll bar, Up / Down wrapping round at the ends as the
 * game's lists do) and its number window (starts at 1, Down from 1 wraps to the most). Checks every bag slot of a full
 * bag, the cursor left anywhere, a list shorter than the bag (an Ex item left out), windows that never come, a slot
 * already taken, the delivery name line, and the dry plan (row and number keys).
 *   clang -I host tests/fullui_offer_test.c -o build/fullui_offer_test && build/fullui_offer_test */
#include <stdio.h>
#include <string.h>
#include "fu_offer.h"

static int fails, checks;
static void expect(const char* what, int ok)
{
    ++checks;
    if (!ok)
        printf("FAIL %s\n", what), ++fails;
}

typedef struct
{
    int win;           /* 0 home, 1 list, 2 number, 3 a question, 4 name line */
    int which;
    int nrows, top, cur; /* the list: its rows, the scroll top, the cursor's absolute row */
    int listed[81];    /* the list's rows: bag slots */
    int qty, most;     /* the number window */
    int put_slot, put_count, stuck_list, slot_taken, no_list, qty_question;
    int keys_wait;
} Game;

enum { VIS = 8 };

static void view(const Game* g, FuOfferView* v)
{
    memset(v, 0, sizeof *v);
    const char* names[] = { g->which == 1 ? "trade" : "post", "inventor", "num", "yesno", "" };
    snprintf(v->front, sizeof v->front, "%s", names[g->win]);
    v->n = g->win == 1 ? (g->nrows < VIS ? g->nrows : VIS) : g->win == 0 ? 10 : g->win == 2 ? 1 : g->win == 3 ? 2 : 0;
    v->cursor_pos = g->win == 1 ? g->cur - g->top : 0;
    v->top = g->win == 1 ? g->top : 0;
    v->keys_busy = g->keys_wait > 0;
    v->line_open = g->win == 4;
}

static void key(Game* g, int dik)
{
    g->keys_wait = 2;
    if (g->win == 1)
    {
        if (g->stuck_list && dik != FU_DIK_ESCAPE)
            return;
        if (dik == FU_DIK_DOWN)
        {
            g->cur = g->cur + 1 >= g->nrows ? 0 : g->cur + 1;
            if (g->cur == 0)
                g->top = 0;
            else if (g->cur >= g->top + VIS)
                g->top = g->cur - VIS + 1;
        }
        else if (dik == FU_DIK_UP)
        {
            g->cur = g->cur == 0 ? g->nrows - 1 : g->cur - 1;
            if (g->cur == g->nrows - 1)
                g->top = g->nrows > VIS ? g->nrows - VIS : 0;
            else if (g->cur < g->top)
                g->top = g->cur;
        }
        else if (dik == FU_DIK_ENTER)
        {
            g->put_slot = g->listed[g->cur];
            g->win = 2, g->qty = 1;
        }
        else if (dik == FU_DIK_ESCAPE)
            g->win = 0;
    }
    else if (g->win == 2)
    {
        if (dik == FU_DIK_UP)
            g->qty = g->qty >= g->most ? 1 : g->qty + 1;
        else if (dik == FU_DIK_DOWN)
            g->qty = g->qty <= 1 ? g->most : g->qty - 1;
        else if (dik == FU_DIK_ENTER)
            g->put_count = g->qty, g->win = g->qty_question ? 3 : g->which == 2 ? 4 : 0;
    }
}

/* runs the driver to its end: the stage it ended at */
static int run(Game* g, FuOffer* o, int dry_frames)
{
    unsigned long long now = 1000;
    for (int f = 0; f < 20000 && o->stage != FU_OFFER_DONE && (o->stage != FU_OFFER_FAIL || o->escape); ++f, now += 16)
    {
        if (g->keys_wait > 0)
            --g->keys_wait;
        FuOfferView v;
        view(g, &v);
        int arg = 0, a = fu_offer_step(o, &v, now, &arg);
        if (a == FU_OA_PICK && g->win == 0 && !g->slot_taken && !g->no_list)
            g->win = 1;
        else if (a == FU_OA_KEY)
            key(g, arg);
        (void)dry_frames;
    }
    return o->stage;
}

static void bag(unsigned short ids[81], int counts[81], int filled)
{
    memset(ids, 0, 81 * sizeof ids[0]);
    for (int i = 1; i <= 80; ++i)
        if (i <= filled || (i % 7) == 0)
            ids[i] = (unsigned short)(1000 + i), counts[i] = (i % 3) ? 12 : 1;
        else
            counts[i] = 0;
}

int main(void)
{
    unsigned short ids[81];
    int counts[81];
    bag(ids, counts, 40);
    /* the row: occupied slots before it */
    expect("row of the first item is 0", fu_offer_row(ids, 1) == 0);
    expect("an empty slot has no row", fu_offer_row(ids, 41) == -1);
    expect("gil (slot 0) is never a row", fu_offer_row(ids, 0) == -1);
    expect("row after a gap counts only the filled", fu_offer_row(ids, 42) == 40);
    int k;
    expect("qty 1: no keys", fu_offer_qty_keys(1, 12, &k) == 0);
    expect("qty 5 of 12: Up 4", fu_offer_qty_keys(5, 12, &k) == 4 && k == FU_DIK_UP);
    expect("the whole stack: one Down", fu_offer_qty_keys(12, 12, &k) == 1 && k == FU_DIK_DOWN);

    /* every slot of the bag, from every cursor start, trade and post, one count each way */
    int ok_all = 1, n_runs = 0;
    for (int which = 1; which <= 2; ++which)
        for (int idx = 1; idx <= 80; ++idx)
        {
            if (!ids[idx])
                continue;
            for (int start = 0; start < 46; start += 9)
            {
                Game g = { 0 };
                g.which = which;
                for (int i = 1; i <= 80; ++i)
                    if (ids[i])
                        g.listed[g.nrows++] = i;
                g.cur = start % g.nrows, g.top = g.cur >= VIS ? g.cur - VIS + 1 : 0;
                g.most = counts[idx];
                int want = counts[idx] > 1 ? (idx % 2 ? counts[idx] : 5) : 1;
                FuOffer o = { 0 };
                const char* why = fu_offer_begin(&o, which, 3, fu_offer_row(ids, idx), want, counts[idx], which == 1 ? "trade" : "post", 1000);
                int st = why ? -1 : run(&g, &o, 0);
                int good = st == FU_OFFER_DONE && g.put_slot == idx && g.put_count == want && !strcmp(o.why, which == 2 ? "name" : "in");
                if (!good && ok_all)
                    printf("  which %d slot %d start %d want %d: stage %s (%s) put %d x%d\n", which, idx, start, want, fu_offer_stage_name(st),
                        why ? why : o.why ? o.why : "", g.put_slot, g.put_count);
                ok_all &= good;
                ++n_runs;
            }
        }
    expect("every bag slot, every cursor start: the right item and count, home again (trade) or the name line (post)", ok_all);
    printf("  %d offers driven\n", n_runs);

    /* a list shorter than the bag (an Ex item the game leaves out): the wrap is caught, Escape back home */
    {
        Game g = { 0 };
        g.which = 1;
        for (int i = 1; i <= 80; ++i)
            if (ids[i] && i != 7)
                g.listed[g.nrows++] = i;
        g.most = 12;
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 1, fu_offer_row(ids, 70), 1, 1, "trade", 0);
        int st = run(&g, &o, 0);
        /* row 70's place in the bag is one past where it is in the short list: the driver puts in the wrong item?
         * it must not: the list's row for slot 70 differs; the driver only knows the bag. Settled by Lua's check of
         * the trade's own record afterwards (xi_ui_itempick verify). Here: it ends, and what it put is reported. */
        expect("a shorter list: the driver ends (done or failed), never loops", st == FU_OFFER_DONE || st == FU_OFFER_FAIL);
    }
    {
        Game g = { 0 };
        g.which = 1;
        for (int i = 1; i <= 30; ++i)
            if (ids[i])
                g.listed[g.nrows++] = i;
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 1, fu_offer_row(ids, 70), 1, 1, "trade", 0);
        int st = run(&g, &o, 0);
        expect("an item past the list's end: failed with the wrap, the game back home", st == FU_OFFER_FAIL && strstr(o.why, "wrapped") && g.win == 0);
    }
    /* windows that never come / never move */
    {
        Game g = { 0 };
        g.which = 1, g.slot_taken = 1;
        for (int i = 1; i <= 80; ++i)
            if (ids[i])
                g.listed[g.nrows++] = i;
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 2, 0, 1, 1, "trade", 0);
        expect("a slot that opens nothing: failed, nothing pressed", run(&g, &o, 0) == FU_OFFER_FAIL && strstr(o.why, "no item list"));
    }
    {
        Game g = { 0 };
        g.which = 1, g.stuck_list = 1;
        for (int i = 1; i <= 80; ++i)
            if (ids[i])
                g.listed[g.nrows++] = i;
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 2, 20, 1, 1, "trade", 0);
        int st = run(&g, &o, 0);
        expect("a list that does not move: failed, Escape back home", st == FU_OFFER_FAIL && strstr(o.why, "did not move") && g.win == 0);
    }
    {
        Game g = { 0 };
        g.which = 1, g.qty_question = 1, g.most = 12;
        for (int i = 1; i <= 80; ++i)
            if (ids[i])
                g.listed[g.nrows++] = i;
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 2, 1, 3, 12, "trade", 0);
        int st = run(&g, &o, 0);
        expect("a question after the number: failed, left to the player (no Escape)", st == FU_OFFER_FAIL && strstr(o.why, "answer it") && g.win == 3);
    }
    /* refusals at the start */
    {
        FuOffer o = { 0 };
        expect("not in front: refused", fu_offer_begin(&o, 1, 1, 0, 1, 1, "inventor", 0) != NULL);
        expect("post when the trade is in front: refused", fu_offer_begin(&o, 2, 1, 0, 1, 1, "trade", 0) != NULL);
        expect("an empty bag slot: refused", fu_offer_begin(&o, 1, 1, -1, 1, 1, "trade", 0) != NULL);
        expect("more than held: refused", fu_offer_begin(&o, 1, 1, 0, 13, 12, "trade", 0) != NULL);
        expect("slot 9 (OK): refused", fu_offer_begin(&o, 1, 9, 0, 1, 1, "trade", 0) != NULL);
        expect("a good start", fu_offer_begin(&o, 1, 1, 0, 1, 1, "trade", 0) == NULL);
        expect("one at a time", fu_offer_begin(&o, 1, 2, 0, 1, 1, "trade", 0) != NULL);
    }
    /* hidden only while walking, never the home window */
    {
        FuOffer o = { 0 };
        fu_offer_begin(&o, 1, 1, 0, 1, 1, "trade", 0);
        expect("not hidden before the pick", !fu_offer_hides(&o, "inventor"));
        o.stage = FU_OFFER_WALK;
        expect("the list hidden while walked", fu_offer_hides(&o, "inventor"));
        expect("the trade never hidden", !fu_offer_hides(&o, "trade"));
        o.stage = FU_OFFER_FAIL;
        expect("nothing hidden after a failure", !fu_offer_hides(&o, "inventor"));
    }
    printf("%s: %d checks, %d failed\n", fails ? "FAIL" : "ok", checks, fails);
    return fails != 0;
}
