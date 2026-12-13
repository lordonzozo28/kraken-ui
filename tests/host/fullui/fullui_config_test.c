/* tests/fullui_config_test.c: host/fu_config.h, the checks the Config page's asks go through before the game's own
 * CONFIG_SET runs them.
 *
 *   cc -O1 -Ihost -o build/fullui_config_test tests/fullui_config_test.c && build/fullui_config_test
 */
#include <stdio.h>
#include <string.h>

#include "fu_config.h"

static int g_fail, g_pass;
#define CHECK(c, ...)                                                                                                  \
    do                                                                                                                 \
    {                                                                                                                  \
        if (c)                                                                                                         \
            ++g_pass;                                                                                                  \
        else                                                                                                           \
        {                                                                                                              \
            ++g_fail;                                                                                                  \
            printf("FAIL %s:%d: ", __FILE__, __LINE__);                                                                \
            printf(__VA_ARGS__);                                                                                       \
            printf("\n");                                                                                              \
        }                                                                                                              \
    } while (0)

int main(void)
{
    /* every id the Config windows set, and none the lobby's or others' */
    static const int yes[] = { 7, 9, 10, 55, 56, 57, 154, 202, 19, 58, 59, 60, 165, 153, 62, 63, 64, 66, 67, 157, 158,
                               190, 192, 194, 195, 201, 206, 24, 180, 181, 18, 164, 14, 15, 16, 156, 17, 182,
                               183, 184, 197, 198, 185, 186, 187, 188, 139, 140, 141, 142, 143, 144, 145, 27, 34, 35,
                               49, 155, 176, 179, 203, 204 };
    for (unsigned i = 0; i < sizeof yes / sizeof *yes; ++i)
        CHECK(fu_cfg_writable(yes[i]), "id %d writable", yes[i]);
    /* (r17l review) 65 stays read-only: the game's own setter also arms the idle timer */
    static const int no[] = { 0, 1, 50, 51, 71, 146, 168, 169, 175, 207, 208, -1, 300, 65 };
    for (unsigned i = 0; i < sizeof no / sizeof *no; ++i)
        CHECK(!fu_cfg_writable(no[i]), "id %d not writable", no[i]);
    for (unsigned i = 0; i < sizeof FU_CFG_WRITABLE; ++i)
        for (unsigned j = i + 1; j < sizeof FU_CFG_WRITABLE; ++j)
            CHECK(FU_CFG_WRITABLE[i] != FU_CFG_WRITABLE[j], "id %d listed twice", FU_CFG_WRITABLE[i]);

    /* ranges: -1 is any value (font colors 0x80RRGGBB) */
    CHECK(fu_cfg_in_range(50, 0, 100) && !fu_cfg_in_range(101, 0, 100) && !fu_cfg_in_range(-1, 0, 100), "0..100");
    CHECK(fu_cfg_in_range((int32_t)0x80ff8040u, 0, -1), "any value");
    CHECK(fu_cfg_in_range(-1, -1, 30), "Resize Time 2 may be -1");

    CHECK(!fu_cfg_check(9, 40, 1, 0, 100), "volume ok");
    CHECK(fu_cfg_check(9, 140, 1, 0, 100) != 0, "volume out of range");
    CHECK(fu_cfg_check(9, 40, 0, 0, 100) != 0, "not loaded yet");
    CHECK(fu_cfg_check(50, 1, 1, 0, 1) != 0, "chat filter mask goes through the window's cycle, not SET");
    CHECK(FU_CFG_RO_HANDLERS == 0, "window-handler writes (cycles, Character Information, Style Lock) on (Onzozo: don't hold back)");
    CHECK(fu_cfg_check(208, 1, 1, 0, 1) != 0 && fu_cfg_check(-3, 1, 1, 0, 1) != 0, "out of the table");

    char out[FU_CFG_STR_LEN];
    CHECK(fu_cfg_clean((const uint8_t*)"  Say   Messages \x01", 20, out, sizeof out) && !strcmp(out, "Say Messages"),
          "clean [%s]", out);
    CHECK(fu_cfg_clean((const uint8_t*)"\x82\xa0\xe3\x81Tell", 8, out, sizeof out) && !strcmp(out, "Tell"),
          "Shift-JIS dropped [%s]", out);
    CHECK(!fu_cfg_clean((const uint8_t*)"\x82\xa0", 2, out, sizeof out) && !out[0], "nothing left");
    char small[5];
    CHECK(fu_cfg_clean((const uint8_t*)"Linkshell", 9, small, sizeof small) == 4 && !strcmp(small, "Link"), "cap");

    printf("fullui_config_test: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail != 0;
}
