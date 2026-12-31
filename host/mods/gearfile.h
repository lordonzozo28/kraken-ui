/*
 * Gear rules' files (gearfile.c): one text file per character and job,
 * <data>/gear/<name>_<id>/<job>.txt.
 */
#ifndef MOD_GEARFILE_H
#define MOD_GEARFILE_H

#include <stddef.h>
#include <stdint.h>

#include "gearrules.h"

#ifdef __cplusplus
extern "C" {
#endif

struct gear_error {
	int line; /* 0: not about a line */
	char what[96];
};

enum gear_load {
	GEAR_LOADED,
	GEAR_NO_FILE, /* the profile is empty, and on */
	/* The profile is empty, off and broken, so a save cannot lose it. */
	GEAR_BAD_FILE,
};

/* A slot by its name in the files ("main", "ear1"), or -1. */
int gear_slot_find(const char *word);

/* 0, or -1 for a job without gear (1-22 have it) or a path too long. */
int gear_path(char *out, size_t n, const char *data_dir, const char *name,
	      uint32_t id, int job);
enum gear_load gear_load(struct gear_profile *p, const char *path,
			 struct gear_error *err);
/* Makes the folders, and replaces the file in one step. 0 or -1. */
int gear_save(const struct gear_profile *p, const char *path);

/*
 * The same on text. gear_format's string is the caller's to free. It is
 * NULL for a profile that could not be read back.
 */
int gear_parse(struct gear_profile *p, const char *text, size_t n,
	       struct gear_error *err);
char *gear_format(const struct gear_profile *p);

#ifdef __cplusplus
}
#endif
#endif
