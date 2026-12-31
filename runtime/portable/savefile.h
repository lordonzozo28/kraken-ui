/*
 * Text settings files that several running games share (saved.reg,
 * modern.cfg, mods.cfg, addons.cfg).
 *
 * Each game reads such a file once, at its start, and later writes back all
 * it holds. Written plainly, that would undo what another game saved in the
 * meantime. So a save here reads the file again and changes only the lines
 * this game changed since its own start or last save. The rest of the file,
 * its order and its notes stay.
 *
 * A line is "key=value" or "key = value", under the last "[section]" above
 * it. Keys match whatever their case.
 *
 * Where only one game can run, a save writes the whole text and nothing is
 * locked.
 */
#ifndef XI_SAVEFILE_H
#define XI_SAVEFILE_H

#include <stddef.h>
#include <stdint.h>

#include "plat.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Text being built. Zeroed is empty. */
struct savetext {
	char *p;
	size_t n, cap;
};

struct savefile {
	char path[1100];
	char *base; /* the text this game last loaded or saved */
};

#if defined(__GNUC__)
__attribute__((format(printf, 2, 3)))
#endif
void savetext_add(struct savetext *t, const char *fmt, ...);

/*
 * t is what this game would write right after loading path, before any
 * change. Both calls take t's memory and empty it.
 */
void savefile_open(struct savefile *s, const char *path, struct savetext *t);
/* Returns 0 if the file could not be written. */
int savefile_save(struct savefile *s, struct savetext *t);

/*
 * Keeps the other games out of the files in path's folder, for a read and
 * the write that follows it. Waits at most wait_ms, then returns NULL: carry
 * on without, and write through savefile_temp. Do not nest.
 */
PlatFile *savefile_lock(const char *path, uint32_t wait_ms);
void savefile_unlock(PlatFile *lock);

/*
 * The file to write before it replaces path. Each game has its own, so two
 * that write at once never mix their text.
 */
void savefile_temp(char *out, size_t n, const char *path);

/*
 * How long a save waits for the lock. It runs on the game thread, but the wait
 * is a few ms unless the computer is so busy that the other game stands still
 * in the middle of its save. Giving up then can undo that game's save.
 */
#define SAVEFILE_WAIT_MS 2000

#ifdef __cplusplus
}
#endif

#endif
