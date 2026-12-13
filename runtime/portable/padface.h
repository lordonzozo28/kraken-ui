/* The four face buttons by POSITION, one table for every pad the game reads (fullui-pad, Onzozo 12 Dec: "the
 * orientation of the touch controller face buttons needs to be the same for the 8 bit do").
 *
 * The game reads one XInput pad (input.c input_xpad) and maps its buttons to functions with padsin000 (the
 * XInput codes 0 B, 1 X, 2 Y, 3 A: host/modern.c). The Touch Controller (host/touch.c) puts its face buttons on
 * SDL's positional buttons from this table, so its top / bottom / left / right always send what a real
 * controller's top / bottom / left / right do, through the same padsin000:
 *     position  SDL       XInput  game code  the game's default (padsin000 as FFXiPadConfig.exe ships it)
 *     top       NORTH     Y       2          Active Window / Window Options
 *     bottom    SOUTH     A       3          Select / Confirm
 *     left      WEST      X       1          Main Menu
 *     right     EAST      B       0          Cancel
 *
 * A real controller reports its face buttons one of two ways, the layout:
 *   PADFACE_POSITION  by position, as SDL means its buttons (an Xbox or PlayStation pad, a Switch Pro SDL knows)
 *   PADFACE_LABELS    by the letters printed on it, the Nintendo way round (A right, B bottom, X top, Y left), as
 *                     iOS's Game Controller framework names an 8BitDo's buttons: SDL's iOS driver (MFi) turns
 *                     its buttonA into SDL's SOUTH, so the right button confirmed and the bottom one cancelled.
 * input.c reads a LABELS pad's face buttons through padface_read: the bottom button is the bottom one again.
 * PADFACE_AUTO is a controller's own choice when the player made none (padface_auto).
 *
 * Header only, no SDL: the SDL values are SDL_gamepad.h's (input.c checks them at compile time). */
#pragma once
#include <ctype.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
	PADFACE_TOP,
	PADFACE_BOTTOM,
	PADFACE_LEFT,
	PADFACE_RIGHT,
	PADFACE_N,
};
enum {
	PADFACE_AUTO = -1,
	PADFACE_POSITION = 0,
	PADFACE_LABELS = 1,
};
enum {
	PADFACE_SDL_SOUTH = 0,
	PADFACE_SDL_EAST = 1,
	PADFACE_SDL_WEST = 2,
	PADFACE_SDL_NORTH = 3,
};

typedef struct {
	const char *name; /* the position */
	int sdl; /* SDL's button there (SDL_GamepadButton) */
	uint16_t xbit; /* XInput's wButtons bit */
	int code; /* the game's XInput code (padsin000) */
	const char *label; /* the letter a LABELS pad prints there */
} PadFace;

static const PadFace PADFACE[PADFACE_N] = {
	[PADFACE_TOP] = { "Top", PADFACE_SDL_NORTH, 0x8000, 2, "X" },
	[PADFACE_BOTTOM] = { "Bottom", PADFACE_SDL_SOUTH, 0x1000, 3, "B" },
	[PADFACE_LEFT] = { "Left", PADFACE_SDL_WEST, 0x4000, 1, "Y" },
	[PADFACE_RIGHT] = { "Right", PADFACE_SDL_EAST, 0x2000, 0, "A" },
};

/* the position of SDL's face button b, -1 for any other button */
static inline int padface_pos(int sdl)
{
	for (int p = 0; p < PADFACE_N; ++p)
		if (PADFACE[p].sdl == sdl)
			return p;
	return -1;
}

/* the SDL button a controller of this layout reports for its button at position p: a LABELS pad says its
 * printed letter as Xbox's letters (its A, at the right, as SDL's SOUTH, Xbox's A) */
static inline int padface_reported(int p, int layout)
{
	if (p < 0 || p >= PADFACE_N)
		return -1;
	if (layout != PADFACE_LABELS)
		return PADFACE[p].sdl;
	static const int XBOX_LETTER[] = { ['A'] = PADFACE_SDL_SOUTH,
					   ['B'] = PADFACE_SDL_EAST,
					   ['X'] = PADFACE_SDL_WEST,
					   ['Y'] = PADFACE_SDL_NORTH };
	return XBOX_LETTER[(unsigned char)PADFACE[p].label[0]];
}

/* what to read for SDL's button b, to know whether the button at b's POSITION is down: b itself on a
 * POSITION pad and for every button that is not a face button */
static inline int padface_read(int sdl, int layout)
{
	int p = padface_pos(sdl);
	return p < 0 ? sdl : padface_reported(p, layout);
}

static inline int padface_has(const char *s, const char *word)
{
	size_t n = strlen(word);
	for (; s && *s; ++s) {
		size_t i = 0;
		while (i < n && s[i] &&
		       tolower((unsigned char)s[i]) ==
			       tolower((unsigned char)word[i]))
			++i;
		if (i == n)
			return 1;
	}
	return 0;
}

/* a controller's layout when the player chose none. On iOS (ios: SDL's Game Controller driver) an 8BitDo is
 * named by its letters: LABELS (its Xbox models excepted, which print Xbox's letters). Everything else, and
 * every controller off iOS (SDL's own drivers, which know the 8BitDo's layout), POSITION. */
static inline int padface_auto(const char *name, int ios)
{
	if (!ios || !name)
		return PADFACE_POSITION;
	if (padface_has(name, "8bitdo") && !padface_has(name, "xbox"))
		return PADFACE_LABELS;
	return PADFACE_POSITION;
}

/* ---- a controller's own settings, saved by its name (<data dir>/controllers.txt, a line each):
 *   <name> TAB <face: auto | position | labels> TAB <16 XInput codes, comma separated>
 * remap[c]: the XInput code the game gets for the controller's button c (0 B, 1 X, 2 Y, 3 A, 4 right, 5 left,
 * 6 up, 7 down, 8 LB, 9 LT, 10 L stick, 11 RB, 12 RT, 13 R stick, 14 Start, 15 Back: modern.c's), -1 nothing;
 * c itself unless the player gave the button another function on the Controller page. Codes are by position:
 * the face buttons' after the layout (3 is the bottom one). */
enum {
	PADCFG_CODES = 16,
	PADCFG_NAME = 96,
	PADCFG_MAX = 16,
};
typedef struct PadCfg {
	char name[PADCFG_NAME];
	int face; /* PADFACE_AUTO, _POSITION, _LABELS */
	int8_t remap[PADCFG_CODES];
} PadCfg;

static inline void padcfg_default(PadCfg *c, const char *name)
{
	memset(c, 0, sizeof *c);
	snprintf(c->name, sizeof c->name, "%s", name ? name : "");
	c->face = PADFACE_AUTO;
	for (int i = 0; i < PADCFG_CODES; ++i)
		c->remap[i] = (int8_t)i;
}

static inline int padcfg_is_default(const PadCfg *c)
{
	for (int i = 0; i < PADCFG_CODES; ++i)
		if (c->remap[i] != i)
			return 0;
	return c->face == PADFACE_AUTO;
}

static inline const char *padface_word(int face)
{
	return face == PADFACE_LABELS	? "labels" :
	       face == PADFACE_POSITION ? "position" :
					  "auto";
}
static inline int padface_parse(const char *w)
{
	return !w		      ? PADFACE_AUTO :
	       !strcmp(w, "labels")   ? PADFACE_LABELS :
	       !strcmp(w, "position") ? PADFACE_POSITION :
					PADFACE_AUTO;
}

/* the codes as text ("0,1,2,...") and back; a short or bad list leaves the rest as they were */
static inline void padcfg_codes_format(const PadCfg *c, char *out, size_t n)
{
	size_t k = 0;
	out[0] = 0;
	for (int i = 0; i < PADCFG_CODES && k < n; ++i)
		k += (size_t)snprintf(out + k, n - k, i ? ",%d" : "%d",
				      c->remap[i]);
}
static inline void padcfg_codes_parse(PadCfg *c, const char *s)
{
	for (int i = 0; s && *s && i < PADCFG_CODES; ++i) {
		char *end;
		long v = strtol(s, &end, 10);
		if (end == s)
			break;
		c->remap[i] = (int8_t)(v >= -1 && v < PADCFG_CODES ? v : i);
		s = *end == ',' ? end + 1 : end;
	}
}

/* one line ("\n" ended) and back: 1 when it is one */
static inline int padcfg_format(const PadCfg *c, char *out, size_t n)
{
	char codes[80];
	padcfg_codes_format(c, codes, sizeof codes);
	return snprintf(out, n, "%s\t%s\t%s\n", c->name, padface_word(c->face),
			codes) < (int)n;
}
static inline int padcfg_parse(PadCfg *c, const char *line)
{
	const char *t1 = strchr(line, '\t');
	const char *t2 = t1 ? strchr(t1 + 1, '\t') : NULL;
	if (!t1 || !t2 || t1 == line || (size_t)(t1 - line) >= PADCFG_NAME)
		return 0;
	char name[PADCFG_NAME], face[16];
	memcpy(name, line, (size_t)(t1 - line));
	name[t1 - line] = 0;
	size_t fl = (size_t)(t2 - t1 - 1);
	if (fl >= sizeof face)
		return 0;
	memcpy(face, t1 + 1, fl);
	face[fl] = 0;
	padcfg_default(c, name);
	c->face = padface_parse(face);
	padcfg_codes_parse(c, t2 + 1);
	return 1;
}

/* The XInput state the game gets from a controller's buttons as SDL reads them by position (bits: wButtons,
 * lt / rt 0-255), through its remap. A trigger given a button's function is pressed past XInput's threshold
 * (30); a button given a trigger's sends that trigger full. */
static inline void padcfg_apply(const PadCfg *c, uint16_t *bits, uint8_t *lt,
				uint8_t *rt)
{
	static const uint16_t BIT[PADCFG_CODES] = {
		0x2000, 0x4000, 0x8000, 0x1000, 0x0008, 0x0004, 0x0001, 0x0002,
		0x0100, 0,	0x0040, 0x0200, 0,	0x0080, 0x0010, 0x0020
	};
	int identity = 1;
	for (int i = 0; i < PADCFG_CODES; ++i)
		identity &= c->remap[i] == i;
	if (identity)
		return;
	uint16_t in = *bits, out = 0;
	uint8_t lin = *lt, rin = *rt, lout = 0, rout = 0;
	for (int i = 0; i < PADCFG_CODES; ++i) {
		int down = i == 9  ? lin > 30 :
			   i == 12 ? rin > 30 :
				     (in & BIT[i]) != 0;
		int to = c->remap[i];
		if (to < 0)
			continue;
		if (to == 9 || to == 12) {
			/* a trigger as itself keeps how far it is pressed */
			uint8_t v = (i == to) ? (to == 9 ? lin : rin) :
						(down ? 255 : 0);
			if (to == 9)
				lout = v > lout ? v : lout;
			else
				rout = v > rout ? v : rout;
		} else if (down)
			out |= BIT[to];
	}
	*bits = out, *lt = lout, *rt = rout;
}
