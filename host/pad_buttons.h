/*
 * The gamepad's button map (registry padsin000): 32 numbers, one per game
 * function, each the code of the button that does it, -1 for none.
 * host/modern.c describes the codes.
 *
 * The functions the menus need always keep a button. Without them a player
 * who has only a pad or the touch controls cannot reach Config again.
 */
#pragma once

#include <stdio.h>
#include <stdlib.h>

#define PAD_DEFAULT                                                      \
	"8,9,13,12,10,0,1,3,2,15,-1,-1,14,-33,-33,32,32,-36,-36,35,35,6" \
	",7,5,4,11,-1"

enum {
	PAD_FUNCS = 32,
};

static inline void pad_map_read(int v[PAD_FUNCS], const char *p)
{
	for (int i = 0; i < PAD_FUNCS; ++i) {
		char *end;
		long n = strtol(p, &end, 10);

		v[i] = end == p ? -1 : (int)n;
		p = *end == ',' ? end + 1 : end;
	}
}

static inline void pad_map_write(const int v[PAD_FUNCS], char *s, size_t size)
{
	size_t n = 0;

	s[0] = 0;
	for (int i = 0; i < PAD_FUNCS && n < size; ++i)
		n += (size_t)snprintf(s + n, size - n, i ? ",%d" : "%d", v[i]);
}

/* Cancel, Main Menu, Confirm and the menu directions. */
static inline int pad_map_needed(int f)
{
	return (f >= 5 && f <= 7) || (f >= 21 && f <= 24);
}

/*
 * Gives function f the button code. A function that had it takes f's old
 * button. Returns 0 and changes nothing when a needed function would be left
 * with none.
 */
static inline int pad_map_assign(int v[PAD_FUNCS], int f, int code)
{
	int old = v[f];

	if (code < 0 && pad_map_needed(f))
		return 0;
	for (int k = 0; k < PAD_FUNCS && code >= 0; ++k) {
		if (k == f || v[k] != code)
			continue;
		if (old < 0 && pad_map_needed(k))
			return 0;
		v[k] = old;
		break;
	}
	v[f] = code;
	return 1;
}

/*
 * Gives each needed function that has no button its default one, taking it
 * from any other function. Returns how many it mended.
 */
static inline int pad_map_repair(int v[PAD_FUNCS])
{
	int d[PAD_FUNCS], mended = 0;

	pad_map_read(d, PAD_DEFAULT);
	for (int pass = 0; pass < PAD_FUNCS; ++pass) {
		int f = 0;

		while (f < PAD_FUNCS && !(pad_map_needed(f) && v[f] < 0))
			++f;
		if (f == PAD_FUNCS)
			break;
		for (int k = 0; k < PAD_FUNCS; ++k)
			if (v[k] == d[f])
				v[k] = -1;
		v[f] = d[f];
		++mended;
	}
	return mended;
}
