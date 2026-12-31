/* The on-screen controller's settings. See padset.h. */
#include <stdio.h>
#include <string.h>

#include <SDL3/SDL.h>

#include "padset.h"
#include "../svc/config.h"

#define SECTION "controls"

static const struct {
	const char *name; /* on the setup screen and in mods.cfg */
	const char *brief; /* on a shortcut's key */
} NAMES[PAD_NAMES] = {
	[PAD_NONE] = { "None", "" },
	[PAD_L1] = { "L1", "L1" },
	[PAD_L2] = { "L2", "L2" },
	[PAD_L3] = { "L3", "L3" },
	[PAD_R1] = { "R1", "R1" },
	[PAD_R2] = { "R2", "R2" },
	[PAD_R3] = { "R3", "R3" },
	[PAD_SELECT] = { "Select", "Sel" },
	[PAD_START] = { "Start", "Sta" },
	[PAD_TRIANGLE] = { "Triangle", "Tri" },
	[PAD_CIRCLE] = { "Circle", "O" },
	[PAD_CROSS] = { "Cross", "X" },
	[PAD_SQUARE] = { "Square", "Sq" },
	[PAD_UP] = { "Up", "Up" },
	[PAD_DOWN] = { "Down", "Dn" },
	[PAD_LEFT] = { "Left", "Lt" },
	[PAD_RIGHT] = { "Right", "Rt" },
	[PAD_DPAD] = { "D-pad", "" },
	[PAD_TARGET] = { "Target", "" },
};

static SDL_SpinLock g_lock;
static struct padset g_set;

const char *padset_name(int key)
{
	return key >= 0 && key < PAD_NAMES ? NAMES[key].name : "";
}

static int key_named(const char *s)
{
	for (int k = 0; k < PAD_NAMES; ++k)
		if (!strcmp(NAMES[k].name, s))
			return k;
	return PAD_NONE;
}

static void cut_key(char *out, size_t n, int i)
{
	snprintf(out, n, "shortcut%d", i + 1);
}

void padset_get(struct padset *out)
{
	SDL_LockSpinlock(&g_lock);
	*out = g_set;
	SDL_UnlockSpinlock(&g_lock);
}

static void apply(const struct padset *s)
{
	SDL_LockSpinlock(&g_lock);
	g_set = *s;
	SDL_UnlockSpinlock(&g_lock);
}

void padset_load(void)
{
	struct padset s = { 0 };
	char line[160], key[16], *at, *word;

	SDL_strlcpy(line, config_get(SECTION, "off", ""), sizeof(line));
	for (word = SDL_strtok_r(line, " ", &at); word;
	     word = SDL_strtok_r(NULL, " ", &at))
		s.off |= 1u << key_named(word);
	s.off &= ~(1u << PAD_NONE);
	for (int i = 0; i < PAD_CUTS; ++i) {
		int n = 0;

		cut_key(key, sizeof(key), i);
		SDL_strlcpy(line, config_get(SECTION, key, "on"), sizeof(line));
		word = SDL_strtok_r(line, " ", &at);
		s.cut[i].on = !word || strcmp(word, "off") != 0;
		while (n < PAD_CUT_KEYS &&
		       (word = SDL_strtok_r(NULL, " ", &at))) {
			int k = key_named(word);

			s.cut[i].key[n++] = (uint8_t)(k < PAD_KEYS ? k : 0);
		}
	}
	apply(&s);
}

void padset_put(const struct padset *s)
{
	char line[160] = "", key[16];

	apply(s);
	for (int k = 1; k < PAD_NAMES; ++k)
		if (s->off >> k & 1) {
			if (line[0])
				SDL_strlcat(line, " ", sizeof(line));
			SDL_strlcat(line, NAMES[k].name, sizeof(line));
		}
	config_set(SECTION, "off", line);
	for (int i = 0; i < PAD_CUTS; ++i) {
		snprintf(line, sizeof(line), "%s %s %s %s",
			 s->cut[i].on ? "on" : "off",
			 padset_name(s->cut[i].key[0]),
			 padset_name(s->cut[i].key[1]),
			 padset_name(s->cut[i].key[2]));
		cut_key(key, sizeof(key), i);
		config_set(SECTION, key, line);
	}
}

void padset_label(const struct padset *s, int i, char *out, size_t n)
{
	out[0] = 0;
	for (int k = 0; k < PAD_CUT_KEYS; ++k) {
		int key = s->cut[i].key[k];

		if (!key || key >= PAD_KEYS)
			continue;
		if (out[0])
			SDL_strlcat(out, "+", n);
		SDL_strlcat(out, NAMES[key].brief, n);
	}
}

int padset_shown(const struct padset *s, int i)
{
	const uint8_t *k = s->cut[i].key;

	return s->cut[i].on && (k[0] || k[1] || k[2]);
}
