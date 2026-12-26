/* host/fullui_layout.h fu_sheet_hides / fu_crops_n (r17f2): a window behind Full UI's sheet - claimed (xi.ui.claim) or the
 * classic view of a long list / whole window - has no tiles drawn and none of its lettering cut onto the picture either
 * (the crops were still drawn over the sheet: Onzozo's "garbled" Search, Merits, Synthesis history, Macros). Everything
 * else (the band layout, a short choice, talk, the window shown on request, nothing claimed) keeps its crops as before.
 *   clang -I host tests/fullui_claim_test.c -o build/fullui_claim_test && build/fullui_claim_test */
#include <stdio.h>

#include "fullui_layout.h"

enum { TILES = 1, TALK = 2, WHOLE = 3 };
static int checks, fails;
static void expect(int got, int want, const char* what)
{
    ++checks;
    if (got != want)
        printf("FAIL %s: got %d want %d\n", what, got, want), ++fails;
}

int main(void)
{
    /* claimed: hidden, its crops gone - any kind but talk, floating only, the claimed window only */
    expect(fu_sheet_hides("meritcat", "meritcat", TILES, 11, 1, 0, 1), 1, "claimed tiles");
    expect(fu_sheet_hides("jobchang", "jobchang", TILES, 2, 1, 0, 1), 1, "claimed short list (no alert exemption)");
    expect(fu_sheet_hides("srchwin", "srchwin", WHOLE, 0, 0, 0, 1), 1, "claimed whole, classic mode off");
    expect(fu_sheet_hides("srchwin", "srchwin", TILES, 14, 1, 1, 1), 1, "claimed: Show original does not lift it");
    expect(fu_sheet_hides("rem4li2", "rem4li2", TALK, 0, 1, 0, 1), 0, "claimed talk stays");
    expect(fu_sheet_hides("meritcat", "meritcat", TILES, 11, 0, 0, 0), 0, "claimed, band layout");
    expect(fu_sheet_hides("meritcat", "merit1", TILES, 2, 1, 0, 1), 0, "another window than the claimed one");
    expect(fu_sheet_hides("", "merit1", TILES, 2, 1, 0, 1), 0, "nothing claimed, a short choice");
    expect(fu_sheet_hides(NULL, "merit1", TILES, 2, 1, 0, 1), 0, "claim NULL");
    /* the classic view (no claim): a long list or a whole window until Show original */
    expect(fu_sheet_hides("", "meritcat", TILES, 11, 1, 0, 1), 1, "classic long list");
    expect(fu_sheet_hides("", "meritcat", TILES, 3, 1, 0, 1), 0, "classic: 3 items is an alert");
    expect(fu_sheet_hides("", "meritcat", TILES, 11, 1, 1, 1), 0, "classic: Show original");
    expect(fu_sheet_hides("", "meritcat", TILES, 11, 0, 0, 1), 0, "classic mode off");
    expect(fu_sheet_hides("", "x", WHOLE, 0, 1, 0, 1), 1, "classic whole");
    expect(fu_sheet_hides("", "x", WHOLE, 0, 1, 0, 0), 0, "classic whole, band layout");
    expect(fu_sheet_hides("", "rem4li2", TALK, 0, 1, 0, 1), 0, "talk never hidden");
    expect(fu_sheet_hides("", "", 0, 0, 1, 0, 1), 0, "nothing in front");
    /* the crops follow */
    expect(fu_crops_n(5, 1), 0, "hidden: no crops");
    expect(fu_crops_n(5, 0), 5, "shown: its crops as they were");
    expect(fu_crops_n(0, 0), 0, "none");
    printf("fullui_claim_test: %d checks, %s\n", checks, fails ? "FAIL" : "PASS");
    return fails != 0;
}
