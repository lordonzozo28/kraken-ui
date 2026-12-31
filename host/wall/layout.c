#include "layout.h"

/* The small tiles take no more than this much of the window. */
#define SMALL_SHARE 0.25f

static struct rect inset(float x, float y, float w, float h, float gap)
{
	struct rect r = { x + gap, y + gap, w - 2 * gap, h - 2 * gap };

	if (r.w < 1)
		r.w = 1;
	if (r.h < 1)
		r.h = 1;
	return r;
}

/* The columns that make the pictures largest, the most of them if equal. */
static int columns(int n, float width, float height, float aspect)
{
	int best = 1;
	float most = 0;

	for (int c = 1; c <= n; ++c) {
		int rows = (n + c - 1) / c;
		float w = width / (float)c, h = height / (float)rows;
		float fit = w < h * aspect ? w : h * aspect;

		if (fit >= most)
			most = fit, best = c;
	}
	return best;
}

static float smaller(float a, float b)
{
	return a < b ? a : b;
}

/*
 * The small tiles go in a column beside the big one or in a row below it,
 * whichever leaves it the larger picture.
 */
static void one_big(int n, int big, float width, float height, float gap,
		    struct tile_shape s, struct rect *out)
{
	float count = (float)(n - 1);
	float w = smaller((height / count - s.bar) * s.aspect,
			  width * SMALL_SHARE);
	float h =
		smaller(width / count / s.aspect + s.bar, height * SMALL_SHARE);
	float beside = smaller(width - w, (height - s.bar) * s.aspect);
	float above = smaller(width, (height - h - s.bar) * s.aspect);
	int k = 0;

	if (w < 1)
		w = 1;
	for (int i = 0; i < n; ++i) {
		float at = (float)k;

		if (i == big) {
			out[i] = beside >= above ?
					 inset(0, 0, width - w, height, gap) :
					 inset(0, 0, width, height - h, gap);
			continue;
		}
		++k;
		if (beside >= above) {
			float each =
				smaller(height / count, w / s.aspect + s.bar);

			out[i] = inset(width - w, at * each, w, each, gap);
		} else {
			float each =
				smaller(width / count, (h - s.bar) * s.aspect);

			out[i] = inset(at * each, height - h, each, h, gap);
		}
	}
}

void layout_tiles(enum layout l, int n, int big, float width, float height,
		  float gap, struct tile_shape shape, struct rect *out)
{
	if (n <= 0)
		return;
	if (l == LAYOUT_BIG && n > 1 && big >= 0 && big < n) {
		one_big(n, big, width, height, gap, shape, out);
		return;
	}
	int c = columns(n, width, height, shape.aspect);
	int rows = (n + c - 1) / c;

	for (int i = 0; i < n; ++i)
		out[i] = inset(width / (float)c * (float)(i % c),
			       height / (float)rows * (float)(i / c),
			       width / (float)c, height / (float)rows, gap);
}

struct rect layout_fit(struct rect r, float w, float h)
{
	struct rect o = r;

	if (w <= 0 || h <= 0)
		return r;
	if (r.w * h > r.h * w)
		o.w = r.h * w / h;
	else
		o.h = r.w * h / w;
	o.x += (r.w - o.w) / 2;
	o.y += (r.h - o.h) / 2;
	return o;
}

int layout_next(const int *usable, int n, int at, int step)
{
	/* from none, the first step lands on the first or the last */
	int from = at < 0 ? (step > 0 ? -1 : n) : at;

	for (int k = 1; k <= n; ++k) {
		int i = ((from + step * k) % n + n) % n;

		if (usable[i])
			return i;
	}
	return at;
}

int rect_has(struct rect r, float x, float y)
{
	return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h;
}
