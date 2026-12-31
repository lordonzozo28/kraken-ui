/*
 * The game stops the player for half a second at a character in the way.
 * A mod can name characters the player walks straight through. Where the
 * game build has no contact_actor site nothing changes.
 */
#ifndef XI_SVC_CONTACT_H
#define XI_SVC_CONTACT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CONTACT_MAX 32

/*
 * fn fills actors (at most max) with those to walk through, and returns how
 * many. It is asked each time the player moves. One mod at a time: returns
 * 0, or -1 if another has it. Turning the mod off takes it back.
 */
int contact_pass(int (*fn)(uint32_t *actors, int max));

#ifdef __cplusplus
}
#endif

#endif
