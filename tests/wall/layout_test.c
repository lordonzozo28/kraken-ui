/* Where the wall puts its tiles, and which game is next (host/wall). */
#include <math.h>
#include <stdio.h>

#include "../../host/wall/layout.h"

static const struct tile_shape WIDE = { 16.0f / 9.0f, 22 };
static const struct tile_shape ULTRA = { 3440.0f / 1440.0f, 22 };
static int g_fail;

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "layout_test: %s\n", what);
		g_fail = 1;
	}
}

static int apart(const struct rect *r, int n, float w, float h)
{
	for (int i = 0; i < n; ++i) {
		if (r[i].x < 0 || r[i].y < 0 || r[i].x + r[i].w > w + 0.01f ||
		    r[i].y + r[i].h > h + 0.01f)
			return 0;
		for (int k = 0; k < i; ++k)
			if (r[i].x < r[k].x + r[k].w &&
			    r[k].x < r[i].x + r[i].w &&
			    r[i].y < r[k].y + r[k].h &&
			    r[k].y < r[i].y + r[i].h)
				return 0;
	}
	return 1;
}

int main(void)
{
	struct rect r[8];
	int usable[4] = { 1, 0, 1, 1 }, none[4] = { 0 };

	for (int n = 1; n <= 8; ++n)
		for (int big = 0; big < n; ++big) {
			layout_tiles(LAYOUT_GRID, n, big, 1600, 900, 4, WIDE,
				     r);
			need(apart(r, n, 1600, 900), "grid tiles overlap");
			layout_tiles(LAYOUT_BIG, n, big, 1600, 900, 4, WIDE, r);
			need(apart(r, n, 1600, 900), "big tiles overlap");
			for (int i = 0; i < n; ++i)
				need(i == big || r[big].w > r[i].w,
				     "the big tile is not the big one");
		}
	layout_tiles(LAYOUT_BIG, 6, 2, 3000, 1200, 0, ULTRA, r);
	need(r[2].w >= 2400 && r[2].h == 1200, "six in a wide window");
	need(r[0].x == r[5].x && r[5].y > r[0].y, "the small ones in a column");
	layout_tiles(LAYOUT_BIG, 6, 0, 1200, 1200, 0, ULTRA, r);
	need(r[0].w == 1200, "a tall window keeps the big one's width");
	need(r[1].y == r[5].y && r[5].x > r[1].x, "the small ones in a row");
	layout_tiles(LAYOUT_GRID, 2, 0, 3200, 900, 0, WIDE, r);
	need(r[1].x == 1600 && r[1].y == 0, "two in a wide window go beside");
	layout_tiles(LAYOUT_GRID, 2, 0, 900, 1600, 0, WIDE, r);
	need(r[1].x == 0 && r[1].y == 800, "two in a tall window are stacked");

	r[0] = layout_fit((struct rect){ 0, 0, 100, 100 }, 200, 100);
	need(r[0].w == 100 && r[0].h == 50 && r[0].y == 25, "wide in square");
	r[0] = layout_fit((struct rect){ 10, 0, 100, 100 }, 50, 100);
	need(r[0].w == 50 && r[0].h == 100 && r[0].x == 35, "tall in square");

	need(layout_next(usable, 4, 0, 1) == 2, "next skips a crashed game");
	need(layout_next(usable, 4, 2, -1) == 0, "previous skips one too");
	need(layout_next(usable, 4, 3, 1) == 0, "next goes round");
	need(layout_next(usable, 4, -1, 1) == 0, "next from none");
	need(layout_next(usable, 4, -1, -1) == 3, "previous from none");
	need(layout_next(none, 4, -1, 1) == -1, "nothing to choose");
	if (!g_fail)
		printf("layout_test: ok\n");
	return g_fail;
}
