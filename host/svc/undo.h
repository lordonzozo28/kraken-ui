/*
 * Takes back what a mod added, when it is turned off.
 *
 * While a mod's setup runs, each service it adds something to (a frame step,
 * a command, a wrap ...) records here how to remove it. mods.c runs the
 * records, last first, to turn the mod off. Outside a setup nothing is
 * recorded, so the host's own additions stay.
 */
#ifndef XI_SVC_UNDO_H
#define XI_SVC_UNDO_H

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*undo_fn)(void *a, void *b);

/* For services: fn(a, b) takes back what the call just added. */
void undo_add(undo_fn fn, void *a, void *b);

/*
 * For a mod's setup: fn runs when the mod is turned off, before what the
 * setup added earlier is taken back.
 */
void undo_call(void (*fn)(void));

/* For mods.c: records go to owner (0 or more) until undo_stop. */
void undo_record(int owner);
void undo_stop(void);
void undo_run(int owner);

#ifdef __cplusplus
}
#endif

#endif
