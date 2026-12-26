/* tests/fullui_mapdat_test.c - (fullui-map) the Map page's data, headless, on the real files: the client's map table
 * read from FFXiMain.dll (the bytes the host reads from the game's memory), the game's arrow against the page's
 * calibration, the map DATs the index names decoded and checked by name, a wrong or cut file refused. Writes the three
 * gallery zones' pictures (raw RGBA) and the arrow's points for check_mapdots.lua.
 *   clang -O1 -I host tests/fullui_mapdat_test.c -o build/fullui_mapdat_test
 *   build/fullui_mapdat_test generated/FFXiMain.unpacked.dll "<FINAL FANTASY XI>" <out dir> */
#include <math.h>
#include <stdlib.h>
#include "fu_mapdat.h"

static const struct
{
    short zone, sub;
    const char* file;
} g_idx[] = {
#include "fu_mapidx.inc"
};

static int fails, oks;
#define CHECK(c, what) ((c) ? (void)++oks : (void)(++fails, printf("FAIL: %s\n", what)))

static uint8_t* slurp(const char* path, size_t* n)
{
    FILE* f = fopen(path, "rb");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long z = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t* d = malloc((size_t)z);
    if (d && fread(d, 1, (size_t)z, f) != (size_t)z)
        free(d), d = NULL;
    fclose(f);
    *n = (size_t)z;
    return d;
}
static uint32_t u32(const uint8_t* p) { return (uint32_t)p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
/* a VA of the DLL to its file offset (its sections) */
static long va_off(const uint8_t* pe, size_t n, uint32_t va)
{
    uint32_t h = u32(pe + 0x3c), base = u32(pe + h + 0x34);
    unsigned ns = pe[h + 6] | pe[h + 7] << 8, opt = pe[h + 0x14] | pe[h + 0x15] << 8;
    const uint8_t* s = pe + h + 0x18 + opt;
    for (unsigned i = 0; i < ns; ++i, s += 40)
    {
        uint32_t rva = u32(s + 12), vs = u32(s + 8), raw = u32(s + 20);
        if (va - base >= rva && va - base < rva + vs)
            return (long)(raw + (va - base - rva)) < (long)n ? (long)(raw + (va - base - rva)) : -1;
    }
    return -1;
}
static const char* idx_file(int zone, int sub)
{
    for (size_t i = 0; i < sizeof g_idx / sizeof g_idx[0]; ++i)
        if (g_idx[i].zone == zone && g_idx[i].sub == sub)
            return g_idx[i].file;
    return NULL;
}
static uint8_t* map_file(const char* game, int zone, int sub, size_t* n)
{
    const char* f = idx_file(zone, sub);
    if (!f)
        return NULL;
    char p[1200];
    snprintf(p, sizeof p, "%s/%s", game, f);
    for (char* c = p; *c; ++c)
        if (*c == '\\')
            *c = '/';
    return slurp(p, n);
}

int main(int argc, char** argv)
{
    if (argc < 4)
        return printf("usage: %s FFXiMain.dll <game folder> <out dir>\n", argv[0]), 2;
    size_t pn = 0;
    uint8_t* pe = slurp(argv[1], &pn);
    long off = pe ? va_off(pe, pn, 0x103832b8u) : -1;
    CHECK(off > 0, "the map table's place in the DLL");
    if (off <= 0)
        return 1;
    static FuMapEntry t[FU_MAP_MAX];
    int n = 0;
    while (n < FU_MAP_MAX && (size_t)off + (size_t)(n + 1) * FU_MAP_ENTRY <= pn && fu_map_entry(pe + off + n * FU_MAP_ENTRY, &t[n]))
        ++n;
    printf("map table: %d entries\n", n);
    CHECK(n == 829, "829 entries, as the game walks them");
    int er = fu_map_find(t, n, 101, 0), pj = fu_map_find(t, n, 246, 0);
    CHECK(er >= 0 && t[er].n == 1 && t[er].offx == -200 && t[er].offy == -248, "East Ronfaure: scale 1, offsets -200, -248");
    CHECK(pj >= 0 && t[pj].n == 4 && t[pj].offx == -304 && t[pj].offy == -256, "Port Jeuno: scale 4, offsets -304, -256");
    CHECK(fu_map_floors(t, n, 101) == 1, "East Ronfaure: one floor (no floor call)");
    CHECK(fu_map_floors(t, n, 143) == 3 && fu_map_find(t, n, 143, 0) < 0 && fu_map_find(t, n, 143, 2) >= 0,
        "Palborough Mines: floors 1 to 3, no floor 0");
    CHECK(fu_map_find(t, n, 9999, 0) < 0, "no such zone");

    /* the game's arrow and the page's calibration agree to the pixel, over every entry and a spread of points */
    int worst = 0, bad = 0;
    for (int i = 0; i < n; ++i)
        for (int k = 0; k < 64; ++k)
        {
            float x = -1500.f + 47.3f * (float)k, y = 1300.f - 41.9f * (float)k;
            int px, py;
            fu_map_point(&t[i], x, y, &px, &py);
            float ox, oy, sx, sy;
            fu_map_calib(&t[i], &ox, &oy, &sx, &sy);
            int dx = abs((int)floorf(ox + x * sx) - px), dy = abs((int)floorf(oy + y * sy) - py);
            /* (the game truncates toward 0; the calibration is linear: 1 pixel apart at most, on the negative side) */
            if (dx > 1 || dy > 1)
                ++bad;
            worst = dx > worst ? dx : worst, worst = dy > worst ? dy : worst;
        }
    printf("arrow vs calibration: worst %d px\n", worst);
    CHECK(bad == 0, "the page's calibration is the game's arrow, within a pixel");
    {
        int px, py;
        fu_map_point(&t[pj], 0, 0, &px, &py);
        CHECK(px == 304 && py == 256, "Port Jeuno's (0, 0) on pixel 304, 256");
        fu_map_point(&t[pj], 10, 10, &px, &py);
        CHECK(px == 312 && py == 248, "10 yalms east and north: 8 px right, 8 px up at scale 4");
    }

    /* the index: every entry's file is a map of that name; the gallery's three decoded */
    int found = 0, missing = 0;
    for (int i = 0; i < n; ++i)
        found += idx_file(t[i].zone, t[i].sub) != NULL, missing += idx_file(t[i].zone, t[i].sub) == NULL;
    printf("index: %d of %d table entries have a picture (%d without)\n", found, n, missing);
    CHECK(found > 600, "most areas have their picture");
    static uint8_t rgba[FU_MAP_PX * FU_MAP_PX * 4];
    const int Z[][2] = { { 246, 0 }, { 101, 0 }, { 143, 1 }, { 143, 2 }, { 143, 3 } };
    FILE* vec = NULL;
    {
        char p[1200];
        snprintf(p, sizeof p, "%s/arrow.txt", argv[3]);
        vec = fopen(p, "w");
    }
    for (size_t z = 0; z < sizeof Z / sizeof Z[0]; ++z)
    {
        size_t dn = 0;
        uint8_t* d = map_file(argv[2], Z[z][0], Z[z][1], &dn);
        const char* why = NULL;
        int ok = d && fu_mapdat_decode(d, dn, Z[z][0], Z[z][1], rgba, &why);
        char what[96];
        snprintf(what, sizeof what, "map %d/%d decoded (%s)", Z[z][0], Z[z][1], why ? why : "ok");
        CHECK(ok, what);
        if (ok)
        {
            /* a picture, not a blank: many colours, mostly opaque */
            int opaque = 0;
            unsigned long sum = 0;
            for (int i = 0; i < FU_MAP_PX * FU_MAP_PX; ++i)
                opaque += rgba[i * 4 + 3] > 200, sum += rgba[i * 4];
            CHECK(opaque > FU_MAP_PX * FU_MAP_PX / 2, "the picture is mostly opaque (alpha doubled)");
            char p[1200];
            snprintf(p, sizeof p, "%s/map_%d_%d.rgba", argv[3], Z[z][0], Z[z][1]);
            FILE* f = fopen(p, "wb");
            if (f)
                fwrite(rgba, 1, sizeof rgba, f), fclose(f);
            /* the wrong name refused, a cut file refused */
            CHECK(!fu_mapdat_decode(d, dn, Z[z][0] + 1, Z[z][1], rgba, &why), "another area's file refused");
            CHECK(!fu_mapdat_decode(d, dn / 2, Z[z][0], Z[z][1], rgba, &why), "a cut file refused");
        }
        free(d);
        int e = fu_map_find(t, n, Z[z][0], Z[z][1]);
        if (vec && e >= 0)
            for (int k = 0; k < 9; ++k)
            {
                float x = -120.f + 30.f * (float)k + 0.37f, y = 95.f - 25.f * (float)k + 0.61f;
                int px, py;
                fu_map_point(&t[e], x, y, &px, &py);
                fprintf(vec, "%d %d %d %d %d %d %d %g %g %d %d\n", Z[z][0], Z[z][1], t[e].n, t[e].offx, t[e].offy, t[e].group, t[e].ki,
                    (double)x, (double)y, px, py);
            }
    }
    if (vec)
        fclose(vec);
    {
        uint8_t junk[0x50000] = { 0 };
        CHECK(!fu_mapdat_decode(junk, sizeof junk, 101, 0, rgba, NULL), "zeros refused");
        CHECK(!fu_mapdat_decode(NULL, 0, 101, 0, rgba, NULL), "nothing refused");
    }
    printf("fullui_mapdat_test: %d passed, %d failed\n", oks, fails);
    free(pe);
    return fails != 0;
}
