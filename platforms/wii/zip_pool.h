/*
 * The pager's store of packed pages (mmu_wii.c, FFXI_WII_ZIP_MB): what the
 * clock takes back goes here first, and to the card only when the store is
 * full. A page comes back from it in 0.1 ms, not 5, and a page freed in the
 * meantime never goes to the card at all.
 *
 * The memory is in units of 256 bytes. A page's packed bytes are a chain of
 * units, so nothing has to be contiguous and no space is lost between pages.
 * Pages are kept in the order they came; the oldest go to the card first. A
 * saved page is on the card too, and can be dropped at once.
 *
 * Pure code: the caller holds the slow path's lock. zip_find is also called
 * without it, so the links change with interrupts off (ZIP_LOCK).
 * tests/wii/wii_zip_test.c checks it on the host.
 */
#pragma once

#include <stdint.h>
#include <string.h>

#ifndef ZIP_LOCK
#define ZIP_LOCK() 0u
#define ZIP_UNLOCK(level) ((void)(level))
#endif

#define ZIP_UNIT 256u
#define ZIP_NONE 0xFFFFu
#define ZIP_BUCKETS 2048u

struct ZipEntry {
	uint32_t page;
	uint32_t made; /* tells a page put again from the one before */
	uint16_t bytes;
	uint16_t unit; /* the first */
	uint16_t older, newer; /* the order; older also links free entries */
	uint16_t same; /* the next in the bucket */
	uint16_t saved; /* ZIP_* */
};

/* whether the card has the page: no, yes, or a write of it is under way */
enum { ZIP_CHANGED, ZIP_SAVED, ZIP_SAVING };

struct ZipPool {
	uint8_t *mem;
	struct ZipEntry *e;
	uint16_t *next; /* [unit] */
	uint16_t *bucket;
	uint32_t units, entries, made;
	uint32_t free_units, saved_units, pages;
	uint16_t unit, entry; /* the free ones */
	uint16_t oldest, newest;
};

static inline uint32_t zip_units(uint32_t bytes)
{
	return (bytes + ZIP_UNIT - 1u) / ZIP_UNIT;
}

/* A store over bytes of memory at mem, 32-byte aligned; its tables too. */
static inline void zip_init(struct ZipPool *z, uint8_t *mem, uint32_t bytes)
{
	const uint32_t fixed = ZIP_BUCKETS * 2u;
	/* an entry for every four units */
	uint32_t units = (bytes - fixed) /
			 (ZIP_UNIT + 2u + sizeof(struct ZipEntry) / 4u + 1u);

	memset(z, 0, sizeof(*z));
	if (units >= ZIP_NONE)
		units = ZIP_NONE - 1u;
	z->units = z->free_units = units;
	z->entries = units / 4u;
	z->mem = mem;
	z->e = (struct ZipEntry *)(void *)(mem + units * ZIP_UNIT);
	z->next = (uint16_t *)(void *)(z->e + z->entries);
	z->bucket = z->next + units;
	for (uint32_t i = 0; i < units; ++i)
		z->next[i] = (uint16_t)(i + 1u < units ? i + 1u : ZIP_NONE);
	for (uint32_t i = 0; i < z->entries; ++i)
		z->e[i].older =
			(uint16_t)(i + 1u < z->entries ? i + 1u : ZIP_NONE);
	memset(z->bucket, 0xFF, ZIP_BUCKETS * 2u);
	z->oldest = z->newest = ZIP_NONE;
}

static inline uint32_t zip_find(const struct ZipPool *z, uint32_t page)
{
	uint32_t i = z->bucket[page % ZIP_BUCKETS];

	while (i != ZIP_NONE && z->e[i].page != page)
		i = z->e[i].same;
	return i;
}

/* Whether a page of so many packed bytes fits now. */
static inline int zip_room(const struct ZipPool *z, uint32_t bytes)
{
	return z->entry != ZIP_NONE && z->free_units >= zip_units(bytes);
}

/* Puts a page that is not in the store and fits (zip_room). */
static inline uint32_t zip_put(struct ZipPool *z, uint32_t page,
			       const uint8_t *from, uint32_t bytes, int saved)
{
	const uint32_t i = z->entry, n = zip_units(bytes);
	struct ZipEntry *e = &z->e[i];
	uint32_t u = z->unit, last = u;

	for (uint32_t k = 0; k < n; ++k) {
		const uint32_t part = bytes - k * ZIP_UNIT;

		if (k)
			last = z->next[last];
		memcpy(z->mem + last * ZIP_UNIT, from + k * ZIP_UNIT,
		       part < ZIP_UNIT ? part : ZIP_UNIT);
	}
	z->entry = e->older;
	z->unit = z->next[last];
	z->next[last] = ZIP_NONE;
	z->free_units -= n;
	z->saved_units += saved ? n : 0;
	++z->pages;
	e->page = page;
	e->made = ++z->made;
	e->bytes = (uint16_t)bytes;
	e->unit = (uint16_t)u;
	e->saved = (uint16_t)(saved != 0);
	e->newer = ZIP_NONE;
	e->older = z->newest;

	const uint32_t level = ZIP_LOCK();

	if (z->newest != ZIP_NONE)
		z->e[z->newest].newer = (uint16_t)i;
	else
		z->oldest = (uint16_t)i;
	z->newest = (uint16_t)i;
	e->same = z->bucket[page % ZIP_BUCKETS];
	z->bucket[page % ZIP_BUCKETS] = (uint16_t)i;
	ZIP_UNLOCK(level);
	return i;
}

/* Entry i's packed bytes into to (a page's room). Returns how many. */
static inline uint32_t zip_get(const struct ZipPool *z, uint32_t i, uint8_t *to)
{
	const uint32_t bytes = z->e[i].bytes;
	uint32_t u = z->e[i].unit;

	for (uint32_t at = 0; at < bytes; at += ZIP_UNIT, u = z->next[u])
		memcpy(to + at, z->mem + u * ZIP_UNIT,
		       bytes - at < ZIP_UNIT ? bytes - at : ZIP_UNIT);
	return bytes;
}

static inline void zip_save(struct ZipPool *z, uint32_t i)
{
	if (z->e[i].saved != ZIP_SAVED)
		z->saved_units += zip_units(z->e[i].bytes);
	z->e[i].saved = ZIP_SAVED;
}

static inline void zip_drop(struct ZipPool *z, uint32_t i)
{
	struct ZipEntry *e = &z->e[i];
	const uint32_t n = zip_units(e->bytes);
	uint16_t *at = &z->bucket[e->page % ZIP_BUCKETS];
	uint32_t last = e->unit;
	const uint32_t level = ZIP_LOCK();

	while (*at != i)
		at = &z->e[*at].same;
	*at = e->same;
	if (e->older != ZIP_NONE)
		z->e[e->older].newer = e->newer;
	else
		z->oldest = e->newer;
	if (e->newer != ZIP_NONE)
		z->e[e->newer].older = e->older;
	else
		z->newest = e->older;
	ZIP_UNLOCK(level);
	for (uint32_t k = 1; k < n; ++k)
		last = z->next[last];
	z->next[last] = z->unit;
	z->unit = e->unit;
	z->free_units += n;
	z->saved_units -= e->saved == ZIP_SAVED ? n : 0;
	--z->pages;
	e->older = z->entry;
	z->entry = (uint16_t)i;
}
