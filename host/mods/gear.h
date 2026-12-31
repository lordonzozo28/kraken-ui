/* What the gear rules' screens (gearpage.cpp) ask of the mod (gear.c). */
#ifndef MOD_GEAR_H
#define MOD_GEAR_H

#include "gearrules.h"

#ifdef __cplusplus
extern "C" {
#endif

/* The profile worn by, to edit in place. NULL with no character. */
struct gear_profile *gear_profile_now(void);
/* Changes when another profile is loaded in its place. */
unsigned int gear_profile_serial(void);
int gear_profile_job(void);
/* Why the profile's file could not be read, or "". */
const char *gear_profile_error(void);
/* Saves the profile after an edit. 0, or -1 if it could not. */
int gear_profile_save(void);

/* 1 while the rules stand back because an addon changes gear too. */
int gear_yields(void);
void gear_yields_clear(void);

/* The game now, as the rules see it. */
void gear_state_now(struct gear_state *s);
/*
 * Wears a set on top of the rules, until you act or start or stop fighting
 * or resting.
 */
void gear_try_on(int set);
/*
 * What the rules would wear for s, on or off. Slots that keep what they
 * have get a bit: in *missing when the piece is not in reach, in *kept when
 * it would push off a locked one.
 */
void gear_preview(const struct gear_state *s, struct gear_result *r,
		  uint16_t *missing, uint16_t *kept);
/*
 * The game as it was in the last few things you or your pet did, the latest
 * first. part is 1 for the second moment of a cast or a shot. 0 for none.
 */
enum { GEAR_DONE = 6 };
int gear_done(int i, int part, struct gear_state *s);
/*
 * The last action that rules had gear for: its name and the sets it wore.
 * Returns the milliseconds since, or -1 for none.
 */
int64_t gear_last(const char **action, const char **sets);

#ifdef __cplusplus
}
#endif
#endif
