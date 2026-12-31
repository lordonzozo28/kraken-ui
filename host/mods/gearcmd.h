/*
 * The /gear command's words (gearcmd.c), for macros. Plain data and logic,
 * like gearrules.h: gear.c brings the game.
 */
#ifndef MOD_GEARCMD_H
#define MOD_GEARCMD_H

#include <stddef.h>

#include "gearrules.h"

#ifdef __cplusplus
extern "C" {
#endif

/* What is left for the caller to do. */
enum gear_ask {
	GEAR_ASK_NOTHING,
	GEAR_ASK_OPEN, /* the screens */
	GEAR_ASK_RELOAD,
	GEAR_ASK_ON, /* turn the rules on, or off */
	GEAR_ASK_OFF,
	GEAR_ASK_WEAR, /* the set in *set */
};

enum { GEAR_WORDS = 20, GEAR_SAY = 200 };

/*
 * Runs the words after "/gear", in UTF-8. Modes and locks change in p at
 * once. say gets the line to show, or "".
 */
enum gear_ask gear_command(struct gear_profile *p, char words[][256], int n,
			   int *set, char say[GEAR_SAY]);

#ifdef __cplusplus
}
#endif
#endif
