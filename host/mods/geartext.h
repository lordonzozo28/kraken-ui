/*
 * Gear rules in words (geartext.c): the moments, the conditions a player can
 * pick, and a rule or condition as a sentence.
 *
 * Plain data and logic, like gearrules.h. Names that only the game knows
 * (items, spells, statuses) come from the caller's gear_namer.
 */
#ifndef MOD_GEARTEXT_H
#define MOD_GEARTEXT_H

#include <stddef.h>
#include <stdint.h>

#include "gearrules.h"

#ifdef __cplusplus
extern "C" {
#endif

/* The moments in which you or your pet act. */
#define GEAR_ACTING                  \
	((1u << GEAR_ANY_TIME) - 1 - \
	 (1u << GEAR_IDLE | 1u << GEAR_FIGHTING | 1u << GEAR_RESTING))

const char *gear_moment_name(int moment);
const char *gear_moment_help(int moment);
const char *gear_slot_name(int slot); /* by the game's slot id */

/* The picker's groups. The first holds what the job uses most. */
enum gear_group {
	GEAR_G_JOB,
	GEAR_G_YOU,
	GEAR_G_BUFFS,
	GEAR_G_ACTION,
	GEAR_G_TARGET,
	GEAR_G_PET,
	GEAR_G_PARTY,
	GEAR_G_WORLD,
	GEAR_G_MODES,
	GEAR_GROUPS,
};

/* A condition to pick. */
struct gear_pick {
	char label[GEAR_NAME + 8];
	uint8_t key;
	uint8_t group;
	uint16_t arg;
	/* for GEAR_NUMBER, in the condition's own units */
	int lo, hi, step, start;
	/* for a yes or no: how each one reads */
	const char *yes, *no;
};

enum { GEAR_PICKS = 24 }; /* no group has more */

/*
 * The conditions of a group, for a job and the moments (bits) of a rule.
 * Returns the count.
 */
int gear_picks(const struct gear_profile *p, int group, int job, uint16_t when,
	       struct gear_pick out[GEAR_PICKS]);
/* What a condition was picked from. */
void gear_pick_of(const struct gear_profile *p, const struct gear_cond *c,
		  struct gear_pick *out);
/* 1 for a key that has a value only while acting. */
int gear_key_acts(int key);

/*
 * The name of a value the game knows: an item, a status, an action, a skill,
 * an ability type or an area.
 */
typedef void (*gear_namer)(int key, int32_t value, char *out, size_t n);

/* One value as the player reads it: "Enemy", "15.5", "18:30". */
void gear_value_text(const struct gear_profile *p, int key, int arg,
		     const struct gear_value *v, gear_namer name, char *out,
		     size_t n);
/* "MP % under 50" */
void gear_cond_text(const struct gear_profile *p, const struct gear_cond *c,
		    gear_namer name, char *out, size_t n);
/* All of a rule's conditions, or "Always". */
void gear_rule_text(const struct gear_profile *p, const struct gear_rule *r,
		    gear_namer name, char *out, size_t n);
/* What a condition's key is now: "now 72", or "nothing now". */
void gear_now_text(const struct gear_profile *p, const struct gear_cond *c,
		   const struct gear_state *s, gear_namer name, char *out,
		   size_t n);

#ifdef __cplusplus
}
#endif
#endif
