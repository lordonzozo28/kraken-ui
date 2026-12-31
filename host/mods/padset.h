/*
 * What the on-screen controller (host/touch.c) shows: which buttons are on,
 * and the shortcuts, which press up to three buttons from one key. Kept in
 * [controls] of mods.cfg. padpage.cpp is its setup screen.
 */
#ifndef MOD_PADSET_H
#define MOD_PADSET_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum PadKey {
	PAD_NONE,
	PAD_L1,
	PAD_L2,
	PAD_L3,
	PAD_R1,
	PAD_R2,
	PAD_R3,
	PAD_SELECT,
	PAD_START,
	PAD_TRIANGLE,
	PAD_CIRCLE,
	PAD_CROSS,
	PAD_SQUARE,
	PAD_UP,
	PAD_DOWN,
	PAD_LEFT,
	PAD_RIGHT,
	PAD_KEYS, /* the keys a shortcut can press end here */
	PAD_DPAD = PAD_KEYS, /* all four directions: on or off together */
	PAD_TARGET, /* the Target key */
	PAD_NAMES,
};

enum { PAD_CUTS = 6, PAD_CUT_KEYS = 3 };

struct padset {
	uint32_t off; /* bits of enum PadKey */
	struct {
		int on;
		uint8_t key[PAD_CUT_KEYS]; /* in the order they are pressed */
	} cut[PAD_CUTS];
};

/* Reads mods.cfg. Game thread, once the settings are in. */
void padset_load(void);
/* The settings now, from any thread. */
void padset_get(struct padset *out);
/* Applies and saves them. Game thread. */
void padset_put(const struct padset *s);

const char *padset_name(int key);
/* Shortcut i's keys in brief, as "L2+Tri". Empty with no keys. */
void padset_label(const struct padset *s, int i, char *out, size_t n);
/* 1 if shortcut i goes on screen: it is on and presses something. */
int padset_shown(const struct padset *s, int i);

/* The setup screen (padpage.cpp). Game thread. */
void padpage_show(void);
int padpage_up(void);

#ifdef __cplusplus
}
#endif

#endif
