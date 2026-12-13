/* tests/fullui_choices_test.c: host/fullui_choices.h against the game's real dialog files and talk lines from Onzozo's
 * fullui.log (2026-12-06..08).
 *
 *   cc -O1 -Ihost -o build/fullui_choices_test tests/fullui_choices_test.c && build/fullui_choices_test "<game dir>"
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fullui_choices.h"

static const char* g_game;
static int g_fail, g_pass;

#define CHECK(c, ...)                                                                                                                      \
    do                                                                                                                                     \
    {                                                                                                                                      \
        if (c)                                                                                                                             \
            ++g_pass;                                                                                                                      \
        else                                                                                                                               \
        {                                                                                                                                  \
            ++g_fail;                                                                                                                      \
            printf("FAIL %s:%d: ", __FILE__, __LINE__);                                                                                    \
            printf(__VA_ARGS__);                                                                                                           \
            printf("\n");                                                                                                                  \
        }                                                                                                                                  \
    } while (0)

static unsigned char* slurp(const char* path, size_t* n)
{
    FILE* f = fopen(path, "rb");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long l = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char* b = malloc((size_t)l + 1);
    *n = fread(b, 1, (size_t)l, f);
    fclose(f);
    return b;
}

/* a file id's path (VTABLE / FTABLE per ROM folder), as res.c finds it */
static int dat_path(unsigned fid, char* out, size_t cap)
{
    for (int r = 1; r < 10; ++r)
    {
        char vp[1024], fp[1024];
        if (r == 1)
            snprintf(vp, sizeof vp, "%s/VTABLE.DAT", g_game), snprintf(fp, sizeof fp, "%s/FTABLE.DAT", g_game);
        else
            snprintf(vp, sizeof vp, "%s/ROM%d/VTABLE%d.DAT", g_game, r, r), snprintf(fp, sizeof fp, "%s/ROM%d/FTABLE%d.DAT", g_game, r, r);
        size_t vn = 0, fn = 0;
        unsigned char* v = slurp(vp, &vn);
        if (!v)
            continue;
        int here = fid < vn && v[fid];
        free(v);
        if (!here)
            continue;
        unsigned char* f = slurp(fp, &fn);
        if (!f || fid * 2 + 2 > fn)
        {
            free(f);
            return 0;
        }
        unsigned x = f[fid * 2] | (f[fid * 2 + 1] << 8);
        free(f);
        if (r == 1)
            snprintf(out, cap, "%s/ROM/%u/%u.DAT", g_game, x >> 7, x & 0x7f);
        else
            snprintf(out, cap, "%s/ROM%d/%u/%u.DAT", g_game, r, x >> 7, x & 0x7f);
        return 1;
    }
    return 0;
}

typedef struct Dlg
{
    unsigned char* d;
    size_t n;
    unsigned* off;
    int count;
} Dlg;

static int dlg_load(Dlg* g, int zone)
{
    unsigned fid = zone < 256 ? 6420u + (unsigned)zone : 85590u + (unsigned)zone - 256u;
    char p[1024];
    memset(g, 0, sizeof *g);
    if (!dat_path(fid, p, sizeof p) || !(g->d = slurp(p, &g->n)))
        return 0;
    for (size_t i = 4; i < g->n; ++i)
        g->d[i] ^= 0x80;
    unsigned first = g->d[4] | (g->d[5] << 8) | (g->d[6] << 16) | ((unsigned)g->d[7] << 24);
    g->count = (int)(first / 4);
    g->off = malloc(sizeof(unsigned) * ((size_t)g->count + 1));
    for (int i = 0; i < g->count; ++i)
    {
        unsigned char* q = g->d + 4 + i * 4;
        g->off[i] = (q[0] | (q[1] << 8) | (q[2] << 16) | ((unsigned)q[3] << 24)) + 4;
    }
    g->off[g->count] = (unsigned)g->n;
    return 1;
}
static const uint8_t* dlg_entry(void* ctx, int i, size_t* len)
{
    Dlg* g = ctx;
    if (i < 0 || i >= g->count)
        return NULL;
    *len = g->off[i + 1] - g->off[i];
    return g->d + g->off[i];
}

static int menu_for(Dlg* g, const char* talk, FucMenu* out, int* nfound)
{
    int found[8];
    int n = fuc_find(dlg_entry, g, g->count, talk, found, 8);
    *nfound = n;
    if (n < 1)
        return 0;
    size_t len = 0;
    const uint8_t* e = dlg_entry(g, found[0], &len);
    return fuc_parse(e, len, found[0], out);
}

int main(int argc, char** argv)
{
    g_game = argc > 1 ? argv[1] : "FINAL FANTASY XI";
    Dlg sd; /* Southern San d'Oria */
    if (!dlg_load(&sd, 80))
    {
        printf("no dialog file for zone 80 under %s\n", g_game);
        return 2;
    }
    FucMenu m;
    int nf = 0;

    /* plain text and the talk match */
    {
        char pl[256];
        const uint8_t e[] = "Let me see... Ah yes, \x08 of the Knights of the Iron Ram. It seems you possess \n\x00 \x7f\x92\x00[Op Credit/Op Credits].";
        fuc_plain(e, sizeof e - 1, pl, sizeof pl, 1);
        CHECK(!strcmp(pl, "Let me see... Ah yes, \x01 of the Knights of the Iron Ram. It seems you possess \x01 \x01."), "plain: [%s]", pl);
        CHECK(fuc_talk_match(pl, "Rasdinice : Let me see... Ah yes, Rinna of the Knights of the Iron Ram. It seems you possess 7 Op Credits.") > 40,
            "talk match with a name, a number and a [a/b]");
        CHECK(!fuc_talk_match(pl, "Rasdinice : Let me see... Ah yes, Rinna of the Knights of the Iron Ram."), "a line cut short is no match");
        CHECK(!fuc_talk_match("Shall I add your name to the list?", "Rasdinice : Shall I add your name to the list? No."), "extra words: no match");
    }

    /* Eauvague, T.K. (2026-12-06 19:11:38): "Brave the wilds?" Yes. / No. */
    CHECK(menu_for(&sd, "Eauvague, T.K. : Or would you rather stay within the city walls?", &m, &nf), "Eauvague: a menu");
    CHECK(m.entry == 11125 && nf == 1, "Eauvague: entry %d (%d found)", m.entry, nf);
    CHECK(!strcmp(m.title, "Brave the wilds?") && m.title_known, "Eauvague: title [%s]", m.title);
    CHECK(m.nopt == 2 && !strcmp(m.opt[0], "Yes.") && !strcmp(m.opt[1], "No.") && m.known[0] && m.known[1], "Eauvague: %d options [%s] [%s]",
        m.nopt, m.opt[0], m.opt[1]);

    /* Rasdinice (2026-12-08 01:48:11): four options after the Op Credits line */
    CHECK(menu_for(&sd, "Rasdinice : Let me see... Ah yes, Rinna of the Knights of the Iron Ram. It seems you possess 7 Op Credits.", &m, &nf),
        "Rasdinice credits: a menu");
    CHECK(m.entry == 11599 && m.nopt == 4, "Rasdinice credits: entry %d, %d options", m.entry, m.nopt);
    CHECK(!strcmp(m.title, "Will you participate in an operation today?"), "title [%s]", m.title);
    CHECK(!strcmp(m.opt[0], "Yes, if possible.") && !strcmp(m.opt[1], "What exactly are Op Credits?") &&
              !strcmp(m.opt[2], "View your nation's information.") && !strcmp(m.opt[3], "Not at this time."),
        "options [%s] [%s] [%s] [%s]", m.opt[0], m.opt[1], m.opt[2], m.opt[3]);

    /* 01:48:16: the category list (9) */
    CHECK(menu_for(&sd, "Rasdinice : Yes, I see you have been cleared for participation in the following operations:", &m, &nf) && m.entry == 11607 &&
              m.nopt == 9 && !strcmp(m.opt[8], "None of the above."),
        "categories: entry %d, %d options", m.entry, m.nopt);

    /* r17h 10:16:53: "Back so soon? ..." then the abandon question (query: question + 2 rows) */
    CHECK(menu_for(&sd, "Rasdinice : Back so soon? Has there been some sort of terrible mishap? Or perhaps...", &m, &nf), "abandon: a menu");
    CHECK(m.entry == 11659 && nf == 1 && m.nopt == 2 && !strcmp(m.title, "Abandon current operation?") && !strcmp(m.opt[0], "Yes.") &&
              !strcmp(m.opt[1], "No."),
        "abandon: entry %d (%d found), %d options, title [%s]", m.entry, nf, m.nopt, m.title);

    /* 01:48:36: Participate? Yes. / No. */
    CHECK(menu_for(&sd, "Rasdinice : Shall I add your name to the list?", &m, &nf) && m.entry == 11653 && m.nopt == 2, "participate: entry %d", m.entry);
    CHECK(!strcmp(m.title, "Participate in this operation?"), "participate title [%s]", m.title);

    /* the operations list: options with a star rating the event picks: not known */
    {
        size_t len = 0;
        const uint8_t* e = dlg_entry(&sd, 11608, &len);
        CHECK(fuc_parse(e, len, 11608, &m) && m.nopt >= 5 && !m.known[0], "Smokescreen: option 1 not known ([%s])", m.opt[0]);
        CHECK(!strncmp(m.opt[0], "Smokescreen I. (", 16), "Smokescreen: its known start kept [%s]", m.opt[0]);
    }

    /* a line nobody says: nothing */
    CHECK(!menu_for(&sd, "Someone : This sentence is in no dialog file of Vana'diel at all.", &m, &nf) && nf == 0, "no match: nothing");

    /* home points (zone 257, Eastern Adoulin, 2026-12-07 13:59:20): two menus follow; their options are names the event
     * fills (not known), so only the rows' own letters can name them */
    Dlg ea;
    if (dlg_load(&ea, 257))
    {
        int found[8];
        int n = fuc_find(dlg_entry, &ea, ea.count, "You may teleport from here to any other home point you have registered.", found, 8);
        CHECK(n == 2 && found[0] == 8336 && found[1] == 8337, "home point: %d menus (%d, %d)", n, n > 0 ? found[0] : -1, n > 1 ? found[1] : -1);
        size_t len = 0;
        const uint8_t* e = dlg_entry(&ea, 8337, &len);
        CHECK(fuc_parse(e, len, 8337, &m) && !strcmp(m.opt[0], "Nowhere.") && m.known[0] && !m.known[1], "home point 8337: [%s] known, [%s] not",
            m.opt[0], m.opt[1]);
        CHECK(!strcmp(m.title, "Teleport where?"), "home point title [%s]", m.title);
    }
    else
        CHECK(0, "no dialog file for zone 257");

    /* alignment: the rows' letters decide which options show, and whether the question is a row */
    {
        size_t len = 0;
        const uint8_t* e = dlg_entry(&sd, 11599, &len);
        fuc_parse(e, len, 11599, &m);
        int first = 9, tr = 9;
        char rows[3][160];
        /* the question as row 1, then the first two options */
        snprintf(rows[0], 160, "Will you participate in an operation today?");
        snprintf(rows[1], 160, "Yes, if possible.");
        snprintf(rows[2], 160, "What exactly are Op Credits?");
        CHECK(fuc_align(&m, (const char(*)[160])rows, 3, &first, &tr) && first == -1 && tr == 1, "align: question row (%d, %d)", first, tr);
        /* options alone, scrolled by one, a letter unread and a row cut short */
        snprintf(rows[0], 160, "What exactly are Op Cr\xef\xbf\xbd" "dits?");
        snprintf(rows[1], 160, "View your nation's infor");
        snprintf(rows[2], 160, "Not at this time.");
        CHECK(fuc_align(&m, (const char(*)[160])rows, 3, &first, &tr) && first == 1 && tr == 0, "align: scrolled (%d, %d)", first, tr);
        /* a row the file does not have (an option the event changed): nothing named */
        snprintf(rows[0], 160, "Yes, if possible.");
        snprintf(rows[1], 160, "Tell me about the war.");
        snprintf(rows[2], 160, "");
        CHECK(!fuc_align(&m, (const char(*)[160])rows, 3, &first, &tr), "align: a row that disagrees");
        /* (r17n) a row read through the chat log behind the menu (Onzozo's Home Point #2, 2026-12-09): its letters are
         * the option's, interleaved with a chat line's: named loosely, the other rows agree strictly */
        {
            FucMenu hp;
            memset(&hp, 0, sizeof hp);
            snprintf(hp.title, FUC_LEN, "What will you do?");
            hp.title_known = 1;
            const char* o[4] = { "Travel to another home point.", "Set this as your home point.", "Other settings.", "On second thought, never mind." };
            for (int i = 0; i < 4; ++i)
                snprintf(hp.opt[i], FUC_LEN, "%s", o[i]), hp.known[i] = 1;
            hp.nopt = 4;
            char hr[3][160];
            snprintf(hr[0], 160, "Travel to another home point.");
            snprintf(hr[1], 160, "Set this as your home point.");
            snprintf(hr[2], 160, "JusOtitehne[rM sheatutriag");
            CHECK(fuc_align(&hp, (const char(*)[160])hr, 3, &first, &tr) && first == 0 && tr == 0, "align: a row read through chat (%d, %d)", first, tr);
            snprintf(hr[2], 160, "WacOktyhbeor ys eutsteinsg as");
            CHECK(fuc_align(&hp, (const char(*)[160])hr, 3, &first, &tr) && first == 0 && tr == 0, "align: through chat, another line (%d, %d)", first, tr);
            /* the loose match is never alone: two rows through chat name nothing */
            snprintf(hr[0], 160, "xTravelxtoxanotherxhomexpoint");
            snprintf(hr[1], 160, "zSetzthiszaszyourzhomezpointz");
            snprintf(hr[2], 160, "JusOtitehne[rM sheatutriag");
            CHECK(!fuc_align(&hp, (const char(*)[160])hr, 3, &first, &tr), "align: loose rows alone name nothing");
            /* (r17m review) only one strict row beside the loose one: not named */
            snprintf(hr[0], 160, "Travel to another home point.");
            hr[1][0] = 0;
            snprintf(hr[2], 160, "JusOtitehne[rM sheatutriag");
            CHECK(!fuc_align(&hp, (const char(*)[160])hr, 3, &first, &tr), "align: a loose row needs two strict rows");
            /* (r17m review) two loose rows: not named */
            {
                FucMenu h5 = hp;
                snprintf(h5.opt[4], FUC_LEN, "Teleport somewhere else."), h5.known[4] = 1, h5.nopt = 5;
                char r4[4][160];
                snprintf(r4[0], 160, "Travel to another home point.");
                snprintf(r4[1], 160, "Set this as your home point.");
                snprintf(r4[2], 160, "JusOtitehne[rM sheatutriag");
                snprintf(r4[3], 160, "OxnxsxecondxthoughtxneverxmindQ");
                CHECK(!fuc_align(&h5, (const char(*)[160])r4, 4, &first, &tr), "align: two loose rows name nothing");
            }
            /* (r17m review) the strict-only entry never takes a loose row */
            snprintf(hr[1], 160, "Set this as your home point.");
            CHECK(!fuc_align_strict(&hp, (const char(*)[160])hr, 3, &first, &tr), "align strict: the chat-read row is not enough");
            /* too much noise: not taken */
            snprintf(hr[0], 160, "Travel to another home point.");
            snprintf(hr[1], 160, "Set this as your home point.");
            snprintf(hr[2], 160, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaOaaathaaaaeaaarasaaaeaaataaataaiaaanaaagaaasaaaaaaaaaaaaaaaa");
            CHECK(!fuc_align(&hp, (const char(*)[160])hr, 3, &first, &tr), "align: a row mostly other letters");
        }
        /* nothing read at all: nothing named (never a guess) */
        rows[0][0] = rows[1][0] = rows[2][0] = 0;
        CHECK(!fuc_align(&m, (const char(*)[160])rows, 3, &first, &tr), "align: no letters");
        /* only letters unread (U+FFFD): no row with three letters: nothing */
        snprintf(rows[0], 160, "\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd");
        CHECK(!fuc_align(&m, (const char(*)[160])rows, 1, &first, &tr), "align: unread letters only");
        /* Yes. / No. : the second option alone ("No.") at row 2, row 1 "Yes." */
        e = dlg_entry(&sd, 11125, &len);
        fuc_parse(e, len, 11125, &m);
        snprintf(rows[0], 160, "Yes.");
        snprintf(rows[1], 160, "No.");
        rows[2][0] = 0;
        CHECK(fuc_align(&m, (const char(*)[160])rows, 3, &first, &tr) && first == 0 && tr == 0, "align: yes / no (%d, %d)", first, tr);
        /* home point names filled by the event: a row's letters agree with "Home Point #1 (\1)." around the code */
        e = dlg_entry(&ea, 8337, &len);
        fuc_parse(e, len, 8337, &m);
        snprintf(rows[0], 160, "Nowhere.");
        snprintf(rows[1], 160, "Home Point #1 (M).");
        rows[2][0] = 0;
        CHECK(fuc_align(&m, (const char(*)[160])rows, 2, &first, &tr) && first == 0, "align: home points around a code (%d)", first);
    }

    printf("%d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
