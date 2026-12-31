/*
 * The gamepad's button map: no way of changing the button map leaves the menus
 * without a button, and a map saved without them is mended.
 * Build it with -I host.
 */
#include <string.h>

#include "pad_buttons.h"

static int failed;

static void expect(const char *what, int got, int want)
{
	if (got == want)
		return;
	printf("%s: %d, not %d\n", what, got, want);
	failed = 1;
}

static int complete(const int v[PAD_FUNCS])
{
	for (int f = 0; f < PAD_FUNCS; ++f)
		if (pad_map_needed(f) && v[f] < 0)
			return 0;
	return 1;
}

int main(void)
{
	int d[PAD_FUNCS], v[PAD_FUNCS], back[PAD_FUNCS];
	char s[256];

	pad_map_read(d, PAD_DEFAULT);
	pad_map_write(d, s, sizeof(s));
	pad_map_read(back, s);
	expect("written and read back", memcmp(d, back, sizeof(d)), 0);

	memcpy(v, d, sizeof(v));
	expect("Confirm to B", pad_map_assign(v, 7, 0), 1);
	expect("Confirm is B", v[7], 0);
	expect("Cancel took A", v[5], 3);
	expect("Cancel to None is refused", pad_map_assign(v, 5, -1), 0);
	expect("Autorun to None", pad_map_assign(v, 0, -1), 1);
	expect("None takes D-pad Left from the menus", pad_map_assign(v, 0, 5),
	       0);
	expect("Left keeps it", v[23], 5);

	/* Any run of changes from the default. */
	memcpy(v, d, sizeof(v));
	srand(1);
	for (int i = 0; i < 1000000; ++i) {
		pad_map_assign(v, rand() % PAD_FUNCS, rand() % 17 - 1);
		if (!complete(v)) {
			expect("menus keep their buttons", 0, 1);
			break;
		}
	}

	/* Any saved map. */
	for (int i = 0; i < 1000000; ++i) {
		for (int f = 0; f < PAD_FUNCS; ++f)
			v[f] = rand() % 17 - 1;
		pad_map_repair(v);
		if (!complete(v)) {
			expect("mended", 0, 1);
			break;
		}
	}
	memcpy(v, d, sizeof(v));
	expect("a good map is left alone", pad_map_repair(v), 0);
	expect("unchanged", memcmp(d, v, sizeof(d)), 0);
	printf(failed ? "FAILED\n" : "ok\n");
	return failed;
}
