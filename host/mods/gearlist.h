/*
 * What the gear rules' screens list from the game: the gear you own, and
 * the values a condition can take (gearlist.c). Game thread only.
 */
#ifndef MOD_GEARLIST_H
#define MOD_GEARLIST_H

#include <stddef.h>
#include <stdint.h>

#include "gearrules.h"
#include "geartext.h"

#ifdef __cplusplus
extern "C" {
#endif

/* A gear_namer (geartext.h) that asks the game, in its language. */
void gear_name(int key, int32_t value, char *out, size_t n);

struct gear_owned {
	struct gear_piece piece;
	int bag;
	int fits; /* you can wear it now */
	char why[40]; /* when not: "Mog Safe", "Needs level 80" */
	char name[64];
};
enum { GEAR_OWNED = 600 };

/*
 * The gear in every bag that your job and race can wear in a slot: what you
 * can wear now first, each kind of piece once. Returns the count.
 */
int gear_owned(int slot, struct gear_owned *out, int cap);
/* The pieces you wear, as a set. A bare slot is left alone. */
void gear_copy_worn(struct gear_piece out[GEAR_SLOTS]);

/* One of the game's equipment sets. */
struct gear_game_set {
	int number; /* from 1 */
	uint16_t lost; /* slots whose piece you don't have */
	uint16_t others; /* slots whose piece is not for your job */
	struct gear_set set;
};
enum { GEAR_GAME_SETS = 200 };

/* The game's sets with gear in them, in its order. Returns the count. */
int gear_game_sets(struct gear_game_set *out, int cap);

struct gear_option {
	struct gear_value value;
	char name[64];
};
enum { GEAR_OPTIONS = 1400 };

/*
 * The values to choose from for a condition, the likely ones first. For the
 * keys of gear_key_of_buff() they are the statuses to look at. when has the
 * bits of the rule's moments. Returns the count.
 */
int gear_options(const struct gear_profile *p, const struct gear_pick *k,
		 uint16_t when, const struct gear_state *now,
		 struct gear_option *out, int cap);

/*
 * Every id that reads the same as value to the player: the game has more
 * than one Haste. Returns the count, at least 1.
 */
int gear_same_name(int key, int32_t value, int32_t *out, int cap);

#ifdef __cplusplus
}
#endif
#endif
