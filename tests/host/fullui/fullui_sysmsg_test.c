/* (r17n) fullui_sysmsg.h: the alert's words from the window's painted lines, whole or not at all.
 *   cc -std=c11 -Ihost tests/fullui_sysmsg_test.c -o build/fullui_sysmsg_test && build/fullui_sysmsg_test */
#include <stdio.h>
#include "fullui_sysmsg.h"
static int pass, fail;
#define CHECK(c, ...) do { if (c) ++pass; else { ++fail; printf("FAIL: " __VA_ARGS__); printf("\n"); } } while (0)
int main(void)
{
    char ts[4][FUSM_LINE] = { { 0 } };
    char caps[2][40] = { "OK", "" };
    char out[240];
    /* Onzozo's disconnect, the phone's model line 2026-12-08 16:24:08 (fullui.log): one painted line, one item OK */
    snprintf(ts[0], FUSM_LINE, "%s", "No response from the FINAL FANTASY XI server.");
    CHECK(fusm_text((const char(*)[FUSM_LINE])ts, 1, (const char(*)[40])caps, 1, out, sizeof out) && !strcmp(out, "No response from the FINAL FANTASY XI server."), "the disconnect's words (%s)", out);
    /* two lines and an error code, exact */
    snprintf(ts[0], FUSM_LINE, "%s", "Lost connection to the server.");
    snprintf(ts[1], FUSM_LINE, "%s", "  (FFXI-3311)  ");
    CHECK(fusm_text((const char(*)[FUSM_LINE])ts, 2, (const char(*)[40])caps, 1, out, sizeof out) && !strcmp(out, "Lost connection to the server. (FFXI-3311)"), "two lines, the code exact (%s)", out);
    /* the caption read as text is left out */
    snprintf(ts[1], FUSM_LINE, "%s", "OK");
    CHECK(fusm_text((const char(*)[FUSM_LINE])ts, 2, (const char(*)[40])caps, 1, out, sizeof out) && !strcmp(out, "Lost connection to the server."), "the OK caption not in the words (%s)", out);
    /* nothing painted: no words (handed back) */
    CHECK(!fusm_text((const char(*)[FUSM_LINE])ts, 0, (const char(*)[40])caps, 1, out, sizeof out) && !out[0], "no lines: none");
    /* only the caption: none */
    snprintf(ts[0], FUSM_LINE, "%s", "OK");
    CHECK(!fusm_text((const char(*)[FUSM_LINE])ts, 1, (const char(*)[40])caps, 1, out, sizeof out), "only the caption: none");
    /* a glyph not read (U+FFFD): none, never a part */
    snprintf(ts[0], FUSM_LINE, "%s", "No response from the \xEF\xBF\xBD server.");
    CHECK(!fusm_text((const char(*)[FUSM_LINE])ts, 1, (const char(*)[40])caps, 1, out, sizeof out), "an unread glyph: none");
    /* a line at the model's limit (maybe cut): none */
    memset(ts[0], 'a', FUSM_LINE - 1); ts[0][FUSM_LINE - 1] = 0;
    CHECK(!fusm_text((const char(*)[FUSM_LINE])ts, 1, (const char(*)[40])caps, 1, out, sizeof out), "a line at the limit: none");
    /* too long for the title: none (never trimmed) */
    for (int i = 0; i < 2; ++i) { memset(ts[i], 'b', 150); ts[i][150] = 0; }
    char small[200];
    CHECK(!fusm_text((const char(*)[FUSM_LINE])ts, 2, (const char(*)[40])caps, 1, small, sizeof small), "too long: none, not trimmed");
    /* Japanese kept as it is */
    snprintf(ts[0], FUSM_LINE, "%s", "\xE3\x82\xB5\xE3\x83\xBC\xE3\x83\x90\xE3\x83\xBC POL-1000");
    CHECK(fusm_text((const char(*)[FUSM_LINE])ts, 1, (const char(*)[40])caps, 1, out, sizeof out) && !strcmp(out, ts[0]), "Japanese and a POL code kept");
    printf("fullui_sysmsg_test: %d passed, %d failed\n", pass, fail);
    return fail != 0;
}
