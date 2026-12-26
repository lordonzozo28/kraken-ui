/* fullui_keyboard_test.c - (round 17) iOS's keyboard covers the picture in Full UI, it never resizes it (Onzozo:
 * "it doesn't smush the page, it just covers the page"). display_fit.c's split with Full UI's floor at the
 * window's foot (touch.c layout_drawer / layout_float_typing) and with no floor (Full UI off), the keyboard down
 * and up, on the Duo's four geometries and their real keyboard heights.
 *   clang -I host -I runtime/portable -I third_party/sdl3/include -Wl,-undefined,dynamic_lookup tests/fullui_keyboard_test.c \
 *       host/display_fit.c -o build/fullui_keyboard_test && build/fullui_keyboard_test */
#include <stdio.h>
#include <SDL3/SDL.h>
#include "display_fit.h"

/* SDL's atomics, as SDL has them (display_fit.c's mailboxes); nothing else of SDL is called here */
int SDL_GetAtomicInt(SDL_AtomicInt* a) { return __atomic_load_n(&a->value, __ATOMIC_SEQ_CST); }
int SDL_SetAtomicInt(SDL_AtomicInt* a, int v) { return __atomic_exchange_n(&a->value, v, __ATOMIC_SEQ_CST); }

void display_fit_set_floor(float pt);
float display_fit_panel_top(int win_w, int win_h, float safe_y);
float display_fit_land_floor(int win_w, int win_h);

static int fails, checks;
static void expect(const char* what, float got, float want)
{
    ++checks;
    if (got < want - 0.5f || got > want + 0.5f)
        printf("FAIL %s: %.1f, want %.1f\n", what, got, want), ++fails;
}

int main(void)
{
    static const struct { const char* name; int w, h; float kb; float sy; } G[] = {
        { "cover", 466, 678, 336, 44 }, { "inner", 669, 951, 373, 44 },
        { "cover turned", 678, 466, 238, 0 }, { "inner turned", 951, 669, 238, 0 },
    };
    char what[128];
    for (int i = 0; i < 4; ++i)
    {
        int w = G[i].w, h = G[i].h;
        /* Full UI's drawer model: the floor at the window's foot; the picture whole with and without the keys */
        display_fit_set_floor((float)h);
        display_fit_set_keyboard(0.0f);
        float down = display_fit_panel_top(w, h, G[i].sy), ldown = display_fit_land_floor(w, h);
        display_fit_set_keyboard(G[i].kb);
        float up = display_fit_panel_top(w, h, G[i].sy), lup = display_fit_land_floor(w, h);
        snprintf(what, sizeof what, "%s: Full UI, the picture's foot with the keyboard up = down", G[i].name);
        expect(what, up, down);
        snprintf(what, sizeof what, "%s: Full UI, the picture whole (no split) with the keyboard up", G[i].name);
        expect(what, up, 0.0f);
        snprintf(what, sizeof what, "%s: Full UI turned, no floor above the keyboard", G[i].name);
        expect(what, lup, ldown);
        /* Full UI off (no floor): as before (upright, the split above the keyboard and its pad) */
        display_fit_set_floor(0.0f);
        display_fit_set_keyboard(0.0f);
        float off_down = display_fit_panel_top(w, h, G[i].sy);
        display_fit_set_keyboard(G[i].kb);
        float off_up = display_fit_panel_top(w, h, G[i].sy);
        snprintf(what, sizeof what, "%s: Full UI off, the split as before (never lower with the keys up)", G[i].name);
        expect(what, off_up > off_down ? off_up : off_down, off_down);
        if (h > w && off_down > 0.0f)
        {
            ++checks;
            if (!(off_up < off_down)) /* (the old resize kept: the pad above the keys) */
                printf("FAIL %s: Full UI off, the split did not rise above the keyboard (%.0f, %.0f)\n", G[i].name, off_up, off_down), ++fails;
        }
        display_fit_set_keyboard(0.0f);
    }
    printf("fullui_keyboard_test: %d checks, %s\n", checks, fails ? "FAIL" : "PASS");
    return fails != 0;
}
