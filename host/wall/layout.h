/* Where the wall puts its tiles, and which one is next. No drawing here. */
#ifndef XI_WALL_LAYOUT_H
#define XI_WALL_LAYOUT_H

struct rect {
	float x, y, w, h;
};

enum layout {
	LAYOUT_GRID, /* all the same size */
	LAYOUT_BIG, /* one big, the others small beside or below it */
};

/* What a tile holds: a picture this wide for its height, under a bar. */
struct tile_shape {
	float aspect, bar;
};

/*
 * n tiles in a width x height window. big is the big one's index. gap goes
 * around each tile.
 */
void layout_tiles(enum layout l, int n, int big, float width, float height,
		  float gap, struct tile_shape shape, struct rect *out);

/* The largest w x h shape that fits in r, centred. */
struct rect layout_fit(struct rect r, float w, float h);

/*
 * The tile step places from at (-1 for none), round the ends, that is
 * usable. Returns at when no other is.
 */
int layout_next(const int *usable, int n, int at, int step);

int rect_has(struct rect r, float x, float y);

#endif
