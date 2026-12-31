/*
 * Files of binary records that several running games add to: the graphics
 * back ends' lists of shaders and pipelines to build at the next start.
 *
 * A record goes in whole, under a lock on the file, so two games never mix
 * theirs. A game that dies while it writes can leave part of one. The next
 * load cuts the file there, or every record after it would be lost to all
 * later starts.
 */
#ifndef XI_RECFILE_H
#define XI_RECFILE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * The size of the record at p, which has n bytes left in the file. 0 if it
 * is not a whole record.
 */
typedef size_t recfile_size_fn(const uint8_t *p, size_t n);

/*
 * The file's whole records, malloc'd, with their size in *n. NULL if there
 * are none.
 */
uint8_t *recfile_load(const char *path, recfile_size_fn *size, size_t *n);

/* Returns 0 if the record was not added: the file is as it was. */
int recfile_append(const char *path, const void *rec, size_t n);

/*
 * Replaces the records that recfile_load returned (loaded bytes). Does
 * nothing if another game has added more since.
 */
int recfile_replace(const char *path, size_t loaded, const void *recs,
		    size_t n);

/*
 * A record of a graphics back end's pipeline list: the magic, the key's size,
 * the key, then each shader's tokens after their count.
 */
struct pipe_rec {
	const void *key;
	uint32_t key_size;
	const uint32_t *vs, *ps;
	uint32_t nvs, nps;
};

int pipe_rec_append(const char *path, uint32_t magic, const struct pipe_rec *r);

/*
 * Walks a list that recfile_load(path, pipe_rec_size, &n) returned. *at
 * starts at 0. Leaves out records with another magic or key size, which are
 * another version's. Returns 0 at the end.
 */
size_t pipe_rec_size(const uint8_t *p, size_t n);
int pipe_rec_next(const uint8_t *p, size_t n, size_t *at, uint32_t magic,
		  uint32_t key_size, struct pipe_rec *r);

#ifdef __cplusplus
}
#endif

#endif
