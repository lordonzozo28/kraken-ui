/* (r17m) the one game-text converter, both ways (host/addons/res.c): Shift-JIS (CP932 with FFXI's codes) to UTF-8
 * (res_utf8, what Full UI's xi.sjis_to_utf8 and modern.c's fu_game_utf8 use) and UTF-8 to Shift-JIS
 * (res_sjis_from_utf8, what the iOS bar's text becomes before it reaches the game). Expected bytes from Python's cp932.
 *   cc -std=c11 -O2 -Ihost/addons -Iruntime -Iruntime/portable tests/sjis_test.c host/addons/res.c \
 *      runtime/portable/vfs.c runtime/portable/plat_posix.c -o build/sjis_test && build/sjis_test */
#include <stdio.h>
#include <string.h>

#include "res.h"

static int fails, checks;
static void unhex(const char* h, char* out)
{
    size_t n = strlen(h) / 2;
    for (size_t i = 0; i < n; ++i)
        sscanf(h + 2 * i, "%2hhx", (unsigned char*)&out[i]);
    out[n] = 0;
}
static void to_u8(const char* what, const char* sjis_hex, const char* want)
{
    char in[256], out[512];
    unhex(sjis_hex, in);
    res_utf8(in, strlen(in), out, sizeof out, 0);
    ++checks;
    if (strcmp(out, want))
        ++fails, printf("FAIL to UTF-8 %s: got \"%s\" want \"%s\"\n", what, out, want);
}
static void to_sjis(const char* what, const char* u8, const char* want_hex)
{
    char want[256], out[256];
    unhex(want_hex, want);
    res_sjis_from_utf8(u8, out, sizeof out);
    ++checks;
    if (strcmp(out, want))
    {
        ++fails;
        printf("FAIL to Shift-JIS %s: got ", what);
        for (const unsigned char* p = (const unsigned char*)out; *p; ++p)
            printf("%02x", *p);
        printf(" want %s\n", want_hex);
    }
}
int main(void)
{
    to_u8("hiragana", "82b182f182c982bf82cd", "\xe3\x81\x93\xe3\x82\x93\xe3\x81\xab\xe3\x81\xa1\xe3\x81\xaf");
    to_u8("katakana", "834a835e834a8369", "\xe3\x82\xab\xe3\x82\xbf\xe3\x82\xab\xe3\x83\x8a");
    to_u8("kanji (levels 1 and 2)", "8abf8e9a97b49f54", "\xe6\xbc\xa2\xe5\xad\x97\xe9\xbe\x8d\xe9\xac\xb1");
    to_u8("NEC extensions", "87408755878a", "\xe2\x91\xa0\xe2\x85\xa1\xe3\x88\xb1");
    to_u8("half-width kana", "b6c0b6c5", "\xef\xbd\xb6\xef\xbe\x80\xef\xbd\xb6\xef\xbe\x85");
    to_u8("punctuation", "8175814181428176815b", "\xe3\x80\x8c\xe3\x80\x81\xe3\x80\x82\xe3\x80\x8d\xe3\x83\xbc");
    to_u8("mixed with ASCII", "48656c6c6f2090a28a4521", "Hello \xe4\xb8\x96\xe7\x95\x8c!");
    to_u8("colour codes out", "1e0248691e01", "Hi");
    to_u8("auto-translate braces", "ef2748656c6c6fef28", "{Hello}");
    to_u8("a truncated last byte", "48698a", "Hi");
    to_u8("an unmapped pair", "4185ff42", "A\xef\xbf\xbd" "B");
    to_u8("ASCII unchanged", "4c7639392057484d", "Lv99 WHM");
    to_sjis("hiragana", "\xe3\x81\x93\xe3\x82\x93\xe3\x81\xab\xe3\x81\xa1\xe3\x81\xaf", "82b182f182c982bf82cd");
    to_sjis("kanji", "\xe6\xbc\xa2\xe5\xad\x97\xe9\xbe\x8d\xe9\xac\xb1", "8abf8e9a97b49f54");
    to_sjis("half-width kana", "\xef\xbd\xb6\xef\xbe\x80", "b6c0");
    to_sjis("mixed", "Hello \xe4\xb8\x96\xe7\x95\x8c!", "48656c6c6f2090a28a4521");
    to_sjis("an emoji becomes ?", "ok \xf0\x9f\x91\x8d\xef\xb8\x8f!", "6f6b203f21");
    to_sjis("smart quotes", "it\xe2\x80\x99s", "69742773");
    to_sjis("ASCII unchanged", "/p Hello <t>", "2f702048656c6c6f203c743e");
    to_sjis("a stray byte", "a\xff" "b", "613f62");
    /* both ways: every CP932 pair that maps reads back to itself or to the first code of the same character */
    int pairs = 0, back = 0;
    for (unsigned lead = 0x81; lead <= 0xFC; ++lead)
    {
        if ((lead > 0x9F && lead < 0xE0) || lead == 0x85)
            continue;
        for (unsigned t = 0x40; t <= 0xFC; ++t)
        {
            uint32_t cp = res_sjis_char((uint8_t)lead, (uint8_t)t);
            if (!cp || (cp >= 0x2018 && cp <= 0x201D)) /* (smart quotes go out as ASCII on purpose) */
                continue;
            char u[8], in[3] = { (char)lead, (char)t, 0 }, s[8];
            res_utf8(in, 2, u, sizeof u, 0);
            res_sjis_from_utf8(u, s, sizeof s);
            ++pairs;
            if (strlen(s) == 2 && res_sjis_char((uint8_t)s[0], (uint8_t)s[1]) == cp)
                ++back;
        }
    }
    ++checks;
    if (back != pairs)
        ++fails, printf("FAIL round trip: %d of %d pairs\n", back, pairs);
    printf("sjis_test: %d checks, %d failed (round trip %d of %d CP932 characters)\n", checks, fails, back, pairs);
    return fails != 0;
}
