/* Files of binary records that several games add to (recfile.h). */
#include "recfile.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "plat.h"

#define LOCK_WAIT_MS 200
#define KEY_MAX 4096
#define TOKENS_MAX 65536

/* Opens the file and locks it until it is closed. */
static PlatFile *open_locked(const char *path, int flags)
{
	PlatFile *f = plat_file_open(path, PLAT_READ | PLAT_WRITE | flags);

	if (!f)
		return NULL;
	for (int waited = 0; !plat_file_lock(f); waited += 5) {
		if (waited >= LOCK_WAIT_MS) {
			plat_file_close(f);
			return NULL;
		}
		plat_sleep_ms(5);
	}
	return f;
}

static int cut(PlatFile *f, size_t n)
{
	return plat_file_seek(f, (int64_t)n, 0) == (int64_t)n &&
	       plat_file_truncate(f);
}

static int write_all(PlatFile *f, const void *p, size_t n)
{
	return plat_file_write(f, p, (uint32_t)n) == (int64_t)n;
}

uint8_t *recfile_load(const char *path, recfile_size_fn *size, size_t *n)
{
	PlatFile *f = open_locked(path, 0);
	uint8_t *p = NULL;
	size_t got = 0, one;
	int64_t all;

	*n = 0;
	/* Read-only, or held for long: read it, and leave the end alone. */
	if (!f) {
		p = plat_read_file(path, &got);
	} else {
		all = plat_file_size(f);
		if (all > 0 && all <= INT32_MAX)
			p = malloc((size_t)all);
		if (p && plat_file_read(f, p, (uint32_t)all) == all)
			got = (size_t)all;
	}
	while (*n < got && (one = size(p + *n, got - *n)) != 0)
		*n += one;
	if (f) {
		if (*n < got) {
			fprintf(stderr,
				"[recomp] %s: cut %zu damaged bytes off its end\n",
				path, got - *n);
			cut(f, *n);
		}
		plat_file_close(f);
	}
	if (!*n) {
		free(p);
		return NULL;
	}
	return p;
}

int recfile_append(const char *path, const void *rec, size_t n)
{
	PlatFile *f = open_locked(path, PLAT_CREATE);
	int64_t end;
	int ok;

	if (!f)
		return 0;
	end = plat_file_seek(f, 0, 2);
	ok = end >= 0 && write_all(f, rec, n);
	if (!ok && end >= 0)
		cut(f, (size_t)end);
	plat_file_close(f);
	return ok;
}

int recfile_replace(const char *path, size_t loaded, const void *recs, size_t n)
{
	PlatFile *f = open_locked(path, 0);
	int ok;

	if (!f)
		return 0;
	ok = plat_file_size(f) == (int64_t)loaded && cut(f, 0) &&
	     write_all(f, recs, n);
	plat_file_close(f);
	return ok;
}

static uint8_t *put(uint8_t *w, const void *p, size_t n)
{
	if (n)
		memcpy(w, p, n);
	return w + n;
}

int pipe_rec_append(const char *path, uint32_t magic, const struct pipe_rec *r)
{
	size_t vs = 4 * (size_t)r->nvs, ps = 4 * (size_t)r->nps;
	size_t n = 8 + r->key_size + 4 + vs + 4 + ps;
	uint8_t *rec = malloc(n), *w = rec;
	int ok;

	if (!rec)
		return 0;
	w = put(w, &magic, 4);
	w = put(w, &r->key_size, 4);
	w = put(w, r->key, r->key_size);
	w = put(w, &r->nvs, 4);
	w = put(w, r->vs, vs);
	w = put(w, &r->nps, 4);
	put(w, r->ps, ps);
	ok = recfile_append(path, rec, n);
	free(rec);
	return ok;
}

/* Every part is a multiple of 4 bytes, so the tokens can be used in place. */
static size_t parse(const uint8_t *p, size_t n, uint32_t *magic,
		    struct pipe_rec *r)
{
	size_t at = 8;

	if (n < at)
		return 0;
	memcpy(magic, p, 4);
	memcpy(&r->key_size, p + 4, 4);
	if (!r->key_size || r->key_size > KEY_MAX || r->key_size % 4 ||
	    n - at < r->key_size + 4)
		return 0;
	r->key = p + at;
	at += r->key_size;
	memcpy(&r->nvs, p + at, 4);
	at += 4;
	if (r->nvs > TOKENS_MAX || n - at < 4 * (size_t)r->nvs + 4)
		return 0;
	r->vs = (const uint32_t *)(p + at);
	at += 4 * (size_t)r->nvs;
	memcpy(&r->nps, p + at, 4);
	at += 4;
	if (r->nps > TOKENS_MAX || n - at < 4 * (size_t)r->nps)
		return 0;
	r->ps = (const uint32_t *)(p + at);
	return at + 4 * (size_t)r->nps;
}

/* The magics are four printable characters. Anything else is damage. */
static int is_magic(uint32_t m)
{
	for (int i = 0; i < 32; i += 8)
		if ((m >> i & 0xff) < '0' || (m >> i & 0xff) > 'Z')
			return 0;
	return 1;
}

size_t pipe_rec_size(const uint8_t *p, size_t n)
{
	struct pipe_rec r;
	uint32_t magic;
	size_t size = parse(p, n, &magic, &r);

	return size && is_magic(magic) ? size : 0;
}

int pipe_rec_next(const uint8_t *p, size_t n, size_t *at, uint32_t magic,
		  uint32_t key_size, struct pipe_rec *r)
{
	uint32_t m;
	size_t size;

	while (*at < n && (size = parse(p + *at, n - *at, &m, r)) != 0) {
		*at += size;
		if (m == magic && r->key_size == key_size)
			return 1;
	}
	return 0;
}
