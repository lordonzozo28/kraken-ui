/* host/fullui_text.h (fullui-model, route B): the game's lettering read back from the quads it draws into the menus'
 * target. The quads here are made as the game makes them, from the real menu font table (host/datui.c): a cell from
 * its line's top (or its ink's) at the letter's left, at 1x and 2x, with drop shadows, letters the table lacks (an
 * auto-translate bracket), a second column (a count), a dim (grey) item, a title over the window and another
 * window's words beside it. Then the model's record (fut_record), which tests/fullui_text_replay.lua loads into the
 * router as the gallery would.
 *   clang -I host -I runtime/portable tests/fullui_text_test.c host/datui.c -o build/fullui_text_test && build/fullui_text_test
 *   luajit tests/fullui_text_replay.lua build/fullui_text_record.txt */
#include <stdio.h>
#include <string.h>

#include "ui/datui.h"
#include "fullui_text.h"

static int checks, fails;
static void expect_s(const char* got, const char* want, const char* what)
{
    ++checks;
    if (strcmp(got, want))
        printf("FAIL %s: got \"%s\" want \"%s\"\n", what, got, want), ++fails;
}
static void expect(int got, int want, const char* what)
{
    ++checks;
    if (got != want)
        printf("FAIL %s: got %d want %d\n", what, got, want), ++fails;
}

#define SHEET 256
#define FONT_TEX 0x1000
static D3d8FuQuad q[2048];
static int nq;

/* a quad of the sheet at texels (u, v) w x h, drawn at x, y scaled s */
static void quad(uint32_t tex, float u, float v, float w, float h, float x, float y, float s, uint32_t col)
{
    D3d8FuQuad* d = &q[nq++];
    memset(d, 0, sizeof *d);
    d->x0 = (int16_t)x, d->y0 = (int16_t)y, d->x1 = (int16_t)(x + w * s), d->y1 = (int16_t)(y + h * s);
    d->u0 = u / SHEET, d->v0 = v / SHEET, d->u1 = (u + w) / SHEET, d->v1 = (v + h) / SHEET;
    d->tw = SHEET, d->th = SHEET, d->tex = tex, d->col = col;
}
/* a string as the game draws it: each letter a cell from its line's top (cell_top) or its ink, advancing its width
 * less one, a space 4; '#' a letter the table lacks (a bracket of an auto-translate phrase at u 200); a shadow
 * (dark, +1 +1) under each when shadow */
static void text(const char* s, float x, float y, float sc, uint32_t col, int cell_top, int shadow)
{
    for (; *s; ++s)
    {
        if (*s == ' ')
        {
            x += 4 * sc;
            continue;
        }
        if (*s == '#')
        {
            if (shadow)
                quad(FONT_TEX, 200, 0, 8, 11, x + sc, y + sc, sc, 0xff202020);
            quad(FONT_TEX, 200, 0, 8, 11, x, y, sc, col);
            x += 7 * sc;
            continue;
        }
        const UiGlyph* g = ui_menu_glyph(*s);
        if (!g)
            continue;
        float v = cell_top ? g->top : g->v, h = cell_top ? 13 : g->h, dy = cell_top ? 0 : (float)(g->v - g->top) * sc;
        if (shadow)
            quad(FONT_TEX, g->u, v, g->w, h, x + sc, y + dy + sc, sc, 0xff202020);
        quad(FONT_TEX, g->u, v, g->w, h, x, y + dy, sc, col);
        x += (float)(g->w - 1) * sc;
    }
}

int main(void)
{
    int nt = 0;
    const UiGlyph* u = ui_menu_glyphs(&nt);
    FutCell cells[96];
    for (int i = 0; i < nt; ++i)
        cells[i] = (FutCell){ u[i].c, u[i].u, u[i].v, u[i].w, u[i].h, u[i].top };

    /* the window at 100,100 .. 300,220; its title above; three items; a fourth item drawn dim */
    int c[4] = { 100, 100, 300, 220 };
    const int rects[4][4] = { { 104, 104, 296, 124 }, { 104, 128, 296, 148 }, { 104, 152, 296, 172 }, { 104, 176, 296, 196 } };
    text("Delivery Box", 110, 86, 1, 0xffffffff, 1, 1);         /* title, above the window */
    text("Hi-Potion", 108, 108, 1, 0xffffffff, 1, 1);           /* item 1 */
    text("x12", 260, 108, 1, 0xffffffff, 1, 1);                 /* its count: a second column */
    text("Send to #Linkshell#", 108, 132, 1, 0xffffffff, 0, 1); /* item 2: an auto-translate phrase, ink-cut cells */
    text("Mog Safe (2)", 108, 156, 1, 0xffffffff, 1, 0);        /* item 3, no shadow */
    text("Remove All", 108, 180, 1, 0xff808080, 1, 1);          /* item 4: grey */
    text("Choose an item.", 108, 202, 1, 0xffffffff, 1, 1);     /* the window's question, under its items */
    text("Gil 1500", 400, 108, 1, 0xffffffff, 1, 1);            /* another window's words */
    /* not letters: a frame piece of the same sheet and an icon of another texture */
    quad(FONT_TEX, 0, 200, 60, 40, 100, 100, 1, 0xffffffff);
    quad(0x2000, 0, 0, 16, 16, 280, 152, 1, 0xffffffff);

    static FutGlyph g[2048];
    static FutLine l[128];
    int ng = fut_glyphs(cells, nt, q, nq, g, 2048);
    int nl = fut_lines(g, ng, l, 128);
    char txt[4][160];
    int grey[4], unk[4];
    fut_assign(l, nl, c, rects, 4, txt, grey, unk);
    expect_s(txt[0], "Hi-Potion x12", "item 1 with its count's column");
    expect_s(txt[1], "Send to " FUT_REPL "Linkshell" FUT_REPL, "item 2: an auto-translate phrase's brackets as U+FFFD");
    expect(unk[1], 2, "item 2's unknown letters");
    expect_s(txt[2], "Mog Safe (2)", "item 3");
    expect_s(txt[3], "Remove All", "item 4");
    expect(grey[0] || grey[1] || grey[2], 0, "items 1-3 not grey");
    expect(grey[3], 1, "item 4 grey");
    char words[4][160];
    int nw = 0;
    for (int k = 0; k < nl; ++k)
        if (!l[k].used && nw < 4)
            snprintf(words[nw++], 160, "%s", l[k].s);
    expect(nw, 2, "the window's other words");
    if (nw == 2)
    {
        int t = strcmp(words[0], "Delivery Box") ? 1 : 0;
        expect_s(words[t], "Delivery Box", "the title");
        expect_s(words[1 - t], "Choose an item.", "the question");
    }

    /* 2x (the inner screen's menus) */
    nq = 0;
    text("Equipment Set 12", 50, 50, 2, 0xffffffff, 1, 1);
    ng = fut_glyphs(cells, nt, q, nq, g, 2048);
    nl = fut_lines(g, ng, l, 128);
    expect(nl, 1, "2x: one line");
    expect_s(nl ? l[0].s : "", "Equipment Set 12", "2x: its letters and spaces");

    /* one letter of the font alone is no font (an unrelated texture whose box happens to match) */
    nq = 0;
    quad(0x3000, 77, 26, 9, 13, 10, 10, 1, 0xffffffff);
    expect(fut_glyphs(cells, nt, q, nq, g, 2048), 0, "a texture with one matching box is not the font");

    /* (r17i) the dialog sheet (1024x2048, an NPC's query and talk window): the cells the phone logged as unknown,
     * "Rasdinice" at (u,v) 800,0 16,16 304,16 64,16 144,16 224,16 144,16 48,16 80,16; its space cell (0,0) drawn too */
    {
        static const int uv[][2] = { { 800, 0 }, { 16, 16 }, { 304, 16 }, { 64, 16 }, { 144, 16 }, { 224, 16 }, { 144, 16 }, { 48, 16 }, { 80, 16 },
            { 0, 0 }, { 752, 0 }, { 256, 16 }, { 304, 16 } };   /* + " Ops" (O 0x4f: col 47; p 0x70: row 1 col 16; s: row 1 col 19) */
        nq = 0;
        float x = 40;
        for (size_t k = 0; k < sizeof uv / sizeof uv[0]; ++k)
        {
            D3d8FuQuad* d = &q[nq++];
            memset(d, 0, sizeof *d);
            d->x0 = (int16_t)x, d->y0 = 300, d->x1 = (int16_t)(x + 9), d->y1 = 316;
            d->u0 = uv[k][0] / 1024.0f, d->v0 = uv[k][1] / 2048.0f, d->u1 = (uv[k][0] + 16) / 1024.0f, d->v1 = (uv[k][1] + 16) / 2048.0f;
            d->tw = 1024, d->th = 2048, d->tex = 0x5000, d->col = 0xffffffff;
            x += (k == 9) ? 5 : 9;   /* (the space's cell: its advance a narrow 5) */
        }
        /* a kana cell (row 3) stays unknown */
        D3d8FuQuad* d = &q[nq++];
        memset(d, 0, sizeof *d);
        d->x0 = (int16_t)(x + 5), d->y0 = 300, d->x1 = (int16_t)(x + 14), d->y1 = 316;
        d->u0 = 32 / 1024.0f, d->v0 = 48 / 2048.0f, d->u1 = 48 / 1024.0f, d->v1 = 64 / 2048.0f, d->tw = 1024, d->th = 2048, d->tex = 0x5000, d->col = 0xffffffff;
        ng = fut_glyphs(cells, nt, q, nq, g, 2048);
        nl = fut_lines(g, ng, l, 128);
        expect(nl, 1, "dialog sheet: one line");
        expect_s(nl ? l[0].s : "", "Rasdinice Ops" FUT_REPL, "dialog sheet: its ASCII named, a kana cell unknown");
        expect(nl ? l[0].unknown : 0, 1, "dialog sheet: one unknown letter");
    }
    /* (r17j, the phone's r17i log: "Resource procurement." read "R suc eo repo ue et") the sheet as the game draws it:
     * whole 16x16 cells 7 px apart, each with its shadow (+1 +1, dark), the spaces' cells drawn; three rows */
    {
        static const char* rows[3] = { "Resource procurement.", "Supply transport.", "Security." };
        nq = 0;
        for (int r = 0; r < 3; ++r)
        {
            float x = 44, y = 488 + 20 * r;
            for (const char* p = rows[r]; *p; ++p)
            {
                int idx = *p - 0x20;
                float u = (float)((idx % 64) * 16), v = (float)((idx / 64) * 16);
                for (int sh = 1; sh >= 0; --sh)
                {
                    D3d8FuQuad* d = &q[nq++];
                    memset(d, 0, sizeof *d);
                    d->x0 = (int16_t)(x + sh), d->y0 = (int16_t)(y + sh), d->x1 = (int16_t)(x + sh + 16), d->y1 = (int16_t)(y + sh + 16);
                    d->u0 = u / 1024.0f, d->v0 = v / 2048.0f, d->u1 = (u + 16) / 1024.0f, d->v1 = (v + 16) / 2048.0f;
                    d->tw = 1024, d->th = 2048, d->tex = 0x5000, d->col = sh ? 0xff202020 : 0xffffffff;
                }
                x += (*p == ' ') ? 4 : 7;
            }
        }
        ng = fut_glyphs(cells, nt, q, nq, g, 2048);
        nl = fut_lines(g, ng, l, 128);
        int qc[4] = { 16, 460, 382, 548 };
        const int qr[3][4] = { { 44, 488, 176, 504 }, { 44, 508, 176, 524 }, { 44, 528, 176, 544 } };
        char qt[3][160];
        int qg[3], qu[3];
        fut_assign(l, nl, qc, qr, 3, qt, qg, qu);
        expect_s(qt[0], "Resource procurement.", "query row 1 (16-texel cells 7 apart)");
        expect_s(qt[1], "Supply transport.", "query row 2");
        expect_s(qt[2], "Security.", "query row 3");
    }

    /* the record: the model the host would make of the first window, for the replay */
    nq = 0;
    text("Hi-Potion", 108, 108, 1, 0xffffffff, 1, 1);
    text("Send to #Linkshell#", 108, 132, 1, 0xffffffff, 0, 1);
    text("Remove All", 108, 180, 1, 0xff808080, 1, 1);
    text("Delivery Box", 110, 86, 1, 0xffffffff, 1, 1);
    ng = fut_glyphs(cells, nt, q, nq, g, 2048);
    nl = fut_lines(g, ng, l, 128);
    static FutModel m;
    memset(&m, 0, sizeof m);
    m.ok = 1, snprintf(m.name, sizeof m.name, "delivery"), m.n = 4, m.cursor = 2;
    for (int i = 0; i < 4; ++i)
        m.item[i] = i + 1, memcpy(m.rect[i], rects[i], sizeof rects[i]);
    fut_assign(l, nl, c, (const int(*)[4])m.rect, 4, m.drawn, m.grey, unk);
    for (int i = 0; i < 4; ++i)
        snprintf(m.text[i], 160, "%s", m.drawn[i]), m.src[i] = m.text[i][0] ? 1 : 0;
    for (int k = 0; k < nl; ++k)
        if (!l[k].used)
            m.tx[m.nt] = (int)l[k].x0, m.ty[m.nt] = (int)l[k].y0, m.tcol[m.nt] = l[k].col, snprintf(m.ts[m.nt], 160, "%s", l[k].s), ++m.nt;
    static char rec[8192];
    fut_record(&m, rec, sizeof rec);
    FILE* f = fopen("build/fullui_text_record.txt", "w");
    if (f)
        fprintf(f, "2026-12-08 00:00:00 model: %s\n", rec), fclose(f);
    expect(f != NULL, 1, "the record written");

    /* (r17i) 16-bit cells: a table cell past texel 255 (a wide sheet) is still named, and not mistaken for one at u & 0xff */
    {
        FutCell wide[2] = { { 'Q', 600, 12, 8, 12, 0 }, { 'R', 88, 12, 8, 12, 0 } };
        D3d8FuQuad wq;
        memset(&wq, 0, sizeof wq);
        wq.tw = 1024, wq.th = 512, wq.u0 = 600.0f / 1024, wq.u1 = 608.0f / 1024, wq.v0 = 0, wq.v1 = 12.0f / 512;
        const FutCell* got = fut_cell(wide, 2, &wq);
        expect(got ? got->c : 0, 'Q', "a cell at u 600 of a 1024 sheet");
    }
    printf("%d checks, %d failed\n", checks, fails);
    return fails != 0;
}
