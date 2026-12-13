/* fullui_pad_test.c (fullui-pad): the face buttons by position, one table for the Touch Controller and a real
 * controller (runtime/portable/padface.h), and the game's default map (ffxi.reg padsin000) per position.
 *   - every position: the Touch Controller's button and a real controller's (either layout) give the game the same
 *     XInput bit, so the same function
 *   - the default map: bottom Confirm, right Cancel, left Main Menu, top Active Window; LT / RT the macro palettes,
 *     LB Autorun, L3 Heal / Lock, R3 Change View, Start Logout, Back Hide Menus, the D-pad the menu directions
 *   - ffxi.reg's padsin000 is FFXiPadConfig.exe's own default (when the game's tools are on this machine)
 *   - padface_auto: an 8BitDo on iOS by its letters, everything else by position
 *   - a controller's settings saved by name and read back; its remap applied
 *   clang -I runtime/portable tests/fullui_pad_test.c -o /tmp/pad_test && /tmp/pad_test   (from the repo's root) */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "padface.h"

static int bad, checks;
#define OK(c, ...)                                                                                                     \
    do                                                                                                                 \
    {                                                                                                                  \
        ++checks;                                                                                                      \
        if (!(c))                                                                                                      \
        {                                                                                                              \
            ++bad;                                                                                                     \
            printf("FAIL ");                                                                                           \
            printf(__VA_ARGS__);                                                                                       \
            printf("\n");                                                                                              \
        }                                                                                                              \
    } while (0)

/* functions in padsin000's order, FFXiPadConfig.exe's names (its dialog's strings; the slot table at 0x6ef318) */
enum
{
    F_AUTORUN = 0,
    F_CTRL = 1,
    F_VIEW = 2,
    F_ALT = 3,
    F_HEAL = 4,
    F_CANCEL = 5,
    F_MENU = 6,
    F_CONFIRM = 7,
    F_WINDOW = 8,
    F_HIDE = 9,
    F_LOGOUT = 12,
    F_UP = 21,
    F_DOWN = 22,
    F_LEFT = 23,
    F_RIGHT = 24,
};

static int g_map[32], g_nmap;

/* ffxi.reg is UTF-16 (regedit's): its text is ASCII, every other byte 0 */
static int read_reg_map(const char* path)
{
    FILE* f = fopen(path, "rb");
    static char text[1 << 16];
    size_t n = 0;
    int c;
    while (f && (c = fgetc(f)) != EOF && n + 1 < sizeof text)
        if (c > 0 && c < 0x80)
            text[n++] = (char)c;
    text[n] = 0;
    if (f)
        fclose(f);
    {
        char* p = strstr(text, "\"padsin000\"=\"");
        if (!p)
            return 0;
        p += strlen("\"padsin000\"=\"");
        for (g_nmap = 0; *p && *p != '"' && g_nmap < 32;)
        {
            g_map[g_nmap++] = (int)strtol(p, &p, 10);
            if (*p == ',')
                ++p;
        }
    }
    return g_nmap;
}

/* the function the game's map gives XInput code c, -1 none */
static int func_of(int code)
{
    for (int f = 0; f < g_nmap; ++f)
        if (g_map[f] == code)
            return f;
    return -1;
}

static int code_of_bit(uint16_t bit)
{
    static const uint16_t BIT[16] = { 0x2000, 0x4000, 0x8000, 0x1000, 0x0008, 0x0004, 0x0001, 0x0002,
                                      0x0100, 0,      0x0040, 0x0200, 0,      0x0080, 0x0010, 0x0020 };
    for (int c = 0; c < 16; ++c)
        if (BIT[c] && BIT[c] == bit)
            return c;
    return -1;
}

/* the XInput bits input.c's input_xpad makes of the face buttons, a controller of this layout pressing its
 * physical button at pos (SDL reports padface_reported) */
static uint16_t xpad_face_bits(int pos, int layout)
{
    int reported = padface_reported(pos, layout);
    uint16_t bits = 0;
    for (int q = 0; q < PADFACE_N; ++q)
        if (padface_read(PADFACE[q].sdl, layout) == reported)
            bits |= PADFACE[q].xbit;
    return bits;
}

int main(int argc, char** argv)
{
    const char* reg = argc > 1 ? argv[1] : "assets/ffxi.reg";
    OK(read_reg_map(reg) >= 27, "%s: no padsin000 (%d values)", reg, g_nmap);

    /* one table: the Touch Controller's face button at each position (touch.c add_fn PADFACE[pos].sdl, our virtual
     * pad, read by position) and a real controller's, either layout, give the game one bit */
    static const char* WANT[PADFACE_N] = { [PADFACE_TOP] = "Active Window", [PADFACE_BOTTOM] = "Confirm", [PADFACE_LEFT] = "Main Menu",
        [PADFACE_RIGHT] = "Cancel" };
    static const int WANT_F[PADFACE_N] = { [PADFACE_TOP] = F_WINDOW, [PADFACE_BOTTOM] = F_CONFIRM, [PADFACE_LEFT] = F_MENU, [PADFACE_RIGHT] = F_CANCEL };
    for (int pos = 0; pos < PADFACE_N; ++pos)
    {
        uint16_t touch = xpad_face_bits(pos, PADFACE_POSITION); /* the virtual pad: always by position */
        uint16_t xbox = xpad_face_bits(pos, PADFACE_POSITION);
        uint16_t nintendo = xpad_face_bits(pos, PADFACE_LABELS);
        OK(touch == PADFACE[pos].xbit, "%s: the Touch Controller sends %04x, not %04x", PADFACE[pos].name, touch, PADFACE[pos].xbit);
        OK(xbox == touch, "%s: a by-position controller sends %04x, the Touch Controller %04x", PADFACE[pos].name, xbox, touch);
        OK(nintendo == touch, "%s: an 8BitDo (by its letters) sends %04x, the Touch Controller %04x", PADFACE[pos].name, nintendo, touch);
        int f = func_of(code_of_bit(touch));
        OK(f == WANT_F[pos], "%s: the default map's function %d, want %s (%d)", PADFACE[pos].name, f, WANT[pos], WANT_F[pos]);
        printf("  %-6s  touch %04x  by position %04x  8BitDo %04x (prints %s)  -> function %d (%s)\n", PADFACE[pos].name, touch, xbox,
            nintendo, PADFACE[pos].label, f, WANT[pos]);
    }
    /* without the layout an 8BitDo's right button (its A) would be read as the bottom one: the bug on the iPad */
    OK(padface_read(PADFACE[PADFACE_BOTTOM].sdl, PADFACE_POSITION) == padface_reported(PADFACE_RIGHT, PADFACE_LABELS),
        "read by position, an 8BitDo's right button is SDL's SOUTH (the bug this fixes)");
    OK(padface_read(PADFACE[PADFACE_BOTTOM].sdl, PADFACE_LABELS) == padface_reported(PADFACE_BOTTOM, PADFACE_LABELS),
        "read by its letters, an 8BitDo's bottom button is the bottom one");
    for (int b = 4; b < 21; ++b)
        OK(padface_read(b, PADFACE_LABELS) == b, "SDL button %d is not a face button: read as it is", b);

    /* the rest of the default, the game's standard layout */
    static const struct
    {
        int code, f;
        const char* what;
    } REST[] = {
        { 8, F_AUTORUN, "LB Autorun" }, { 9, F_CTRL, "LT Macro Palette (Ctrl)" }, { 12, F_ALT, "RT Macro Palette (Alt)" },
        { 10, F_HEAL, "L stick Heal / Lock Target" }, { 13, F_VIEW, "R stick Change View" }, { 14, F_LOGOUT, "Start Logout" },
        { 15, F_HIDE, "Back Hide Menus" }, { 6, F_UP, "D-pad up" }, { 7, F_DOWN, "D-pad down" }, { 5, F_LEFT, "D-pad left" },
        { 4, F_RIGHT, "D-pad right" },
    };
    for (size_t i = 0; i < sizeof REST / sizeof REST[0]; ++i)
        OK(func_of(REST[i].code) == REST[i].f, "%s: function %d", REST[i].what, func_of(REST[i].code));
    OK(g_map[13] == -33 && g_map[15] == 32 && g_map[17] == -36 && g_map[19] == 35, "the left stick moves (lX lY), the right stick the camera (lRx lRy)");

    /* the bundled map is the game's own default: FFXiPadConfig.exe's table (its .data, the second of two: the first
     * puts Confirm on B and Cancel on A) */
    const char* exe = getenv("FFXI_PADCONFIG");
    char home_exe[600];
    if (!exe)
    {
        snprintf(home_exe, sizeof home_exe, "%s/Git/ffxi/FINAL FANTASY XI/ToolsUS/FFXiPadConfig.exe", getenv("HOME") ? getenv("HOME") : "");
        exe = home_exe;
    }
    FILE* f = fopen(exe, "rb");
    if (!f)
        printf("  (FFXiPadConfig.exe not here: its default table not compared)\n");
    else
    {
        fseek(f, 0, SEEK_END);
        long n = ftell(f);
        fseek(f, 0, SEEK_SET);
        unsigned char* d = malloc((size_t)n);
        fread(d, 1, (size_t)n, f);
        fclose(f);
        int32_t want[27];
        for (int i = 0; i < 27; ++i)
            want[i] = g_map[i];
        want[25] = 11; /* the tool's Take Screenshot on RB; iOS keeps it at none (host64.c soft_keyboard_off) */
        int found = 0;
        for (long o = 0; o + (long)sizeof want <= n && !found; o += 4)
            found = !memcmp(d + o, want, sizeof want);
        OK(found, "ffxi.reg's padsin000 is not FFXiPadConfig.exe's default table");
        int32_t jp[27];
        memcpy(jp, want, sizeof jp);
        jp[F_CANCEL] = 3, jp[F_CONFIRM] = 0, jp[F_MENU] = 1;
        int jfound = 0;
        for (long o = 0; o + (long)sizeof jp <= n && !jfound; o += 4)
            jfound = !memcmp(d + o, jp, sizeof jp);
        OK(jfound, "FFXiPadConfig.exe's other default (Confirm on B) is there too");
        free(d);
    }

    /* the default layout by name */
    OK(padface_auto("8BitDo Pro 3", 1) == PADFACE_LABELS, "8BitDo Pro 3 on iOS: by its letters");
    OK(padface_auto("8Bitdo SN30 Pro", 1) == PADFACE_LABELS, "8Bitdo SN30 Pro on iOS: by its letters");
    OK(padface_auto("8BitDo Pro 3", 0) == PADFACE_POSITION, "8BitDo Pro 3 on a Mac (SDL's HIDAPI): by position");
    OK(padface_auto("8BitDo Ultimate Wired Controller for Xbox", 1) == PADFACE_POSITION, "an Xbox 8BitDo: by position");
    OK(padface_auto("Xbox Wireless Controller", 1) == PADFACE_POSITION, "Xbox: by position");
    OK(padface_auto("DualSense Wireless Controller", 1) == PADFACE_POSITION, "DualSense: by position");
    OK(padface_auto("Touch controls", 1) == PADFACE_POSITION, "ours: by position");
    OK(padface_auto(NULL, 1) == PADFACE_POSITION, "no name: by position");

    /* saved by name: a line and back */
    PadCfg a, b;
    padcfg_default(&a, "8BitDo Pro 3");
    OK(padcfg_is_default(&a), "the defaults are the defaults");
    a.face = PADFACE_POSITION;
    a.remap[8] = 11, a.remap[11] = 8; /* LB and RB swapped */
    char line[256];
    OK(padcfg_format(&a, line, sizeof line), "a line");
    OK(!strcmp(line, "8BitDo Pro 3\tposition\t0,1,2,3,4,5,6,7,11,9,10,8,12,13,14,15\n"), "the line: %s", line);
    line[strcspn(line, "\n")] = 0;
    OK(padcfg_parse(&b, line) && !strcmp(b.name, "8BitDo Pro 3") && b.face == PADFACE_POSITION && b.remap[8] == 11 && b.remap[11] == 8 &&
           b.remap[0] == 0,
        "read back by name");
    OK(!padcfg_parse(&b, "no tabs here"), "not a line");
    OK(padcfg_parse(&b, "Xbox Wireless Controller\tlabels\t") && b.face == PADFACE_LABELS && b.remap[3] == 3, "a short line: the codes as they were");

    /* the remap applied */
    uint16_t bits = 0x0100; /* LB down */
    uint8_t lt = 0, rt = 0;
    padcfg_apply(&a, &bits, &lt, &rt);
    OK(bits == 0x0200, "LB given RB's function: the game sees RB (%04x)", bits);
    PadCfg t;
    padcfg_default(&t, "x");
    t.remap[3] = 9; /* the bottom button the Ctrl palette */
    bits = 0x1000, lt = rt = 0;
    padcfg_apply(&t, &bits, &lt, &rt);
    OK(bits == 0 && lt == 255, "A given LT's function: the left trigger full (%04x %d)", bits, lt);
    t.remap[3] = 3, t.remap[9] = 3; /* LT confirms */
    bits = 0, lt = 200, rt = 77;
    padcfg_apply(&t, &bits, &lt, &rt);
    OK(bits == 0x1000 && lt == 0 && rt == 77, "LT given A's function: A, the right trigger as it was (%04x %d %d)", bits, lt, rt);
    padcfg_default(&t, "x");
    bits = 0x3003, lt = 12, rt = 250;
    padcfg_apply(&t, &bits, &lt, &rt);
    OK(bits == 0x3003 && lt == 12 && rt == 250, "the defaults change nothing");

    printf("fullui_pad_test: %d checks, %d failed\n", checks, bad);
    return bad != 0;
}
