/*
 * The pager's packed pages (platforms/wii/zip_page.h, zip_pool.h): pages of
 * several kinds and of a file, there and back; damaged ones refused; the store
 * against a plain copy of what it should hold.
 *
 *   zip-test [FILE of pages]
 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#include "zip_page.h"
#include "zip_pool.h"

static uint32_t g_checks, g_bad;
#define CHECK(x)                                                            \
	do {                                                                \
		++g_checks;                                                 \
		if (!(x) && ++g_bad < 20)                                   \
			printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); \
	} while (0)

static uint32_t g_seed = 1;
static uint32_t rn(uint32_t n)
{
	g_seed = g_seed * 1664525u + 1013904223u;
	return (g_seed >> 8) % n;
}

static void page_of(uint8_t *p, uint32_t kind)
{
	const uint32_t run = 1u + rn(700), few = 1u + rn(40);

	for (uint32_t i = 0; i < ZIP_PAGE; ++i)
		p[i] = kind == 0 ? 0 :
		       kind == 1 ? (uint8_t)rn(256) :
		       kind == 2 ? (uint8_t)(i / run) :
		       kind == 3 ? (uint8_t)rn(few) :
		       i < run	 ? (uint8_t)rn(256) :
		       rn(30)	 ? p[i - run] :
				   (uint8_t)rn(256);
}

/* The page, packed and back, with a guard after each buffer. */
static uint32_t there_and_back(const uint8_t *p, uint32_t room)
{
	uint8_t z[ZIP_PAGE + 32], q[ZIP_PAGE + 32];
	uint32_t n;

	memset(z, 0xA5, sizeof(z));
	memset(q, 0xA5, sizeof(q));
	n = zip_pack(p, z, room);
	CHECK(n <= room);
	for (uint32_t i = room; i < sizeof(z); ++i)
		CHECK(z[i] == 0xA5);
	if (!n)
		return 0;
	CHECK(zip_unpack(z, n, q));
	CHECK(!memcmp(p, q, ZIP_PAGE));
	for (uint32_t i = ZIP_PAGE; i < sizeof(q); ++i)
		CHECK(q[i] == 0xA5);
	/* damage: whatever comes out, nothing is written past the page */
	for (uint32_t k = 0; k < 4; ++k) {
		const uint32_t at = rn(n), was = z[at];

		z[at] = (uint8_t)rn(256);
		(void)zip_unpack(z, rn(4) ? n : rn(n + 1u), q);
		z[at] = (uint8_t)was;
		CHECK(q[ZIP_PAGE] == 0xA5 && q[ZIP_PAGE + 31] == 0xA5);
	}
	return n;
}

static void pages(void)
{
	uint8_t p[ZIP_PAGE];

	for (uint32_t k = 0; k < 20000; ++k) {
		page_of(p, k % 5);
		there_and_back(p, k % 7 ? ZIP_PAGE : 1u + rn(ZIP_PAGE));
	}
	page_of(p, 0);
	CHECK(there_and_back(p, ZIP_PAGE) < 32);
	page_of(p, 1);
	CHECK(!there_and_back(p, ZIP_PAGE));
}

static void file(const char *path)
{
	FILE *f = fopen(path, "rb");
	uint8_t p[ZIP_PAGE], z[ZIP_PAGE];
	uint64_t n = 0, out = 0, whole = 0;
	clock_t pack = 0, back = 0;

	CHECK(f);
	while (f && fread(p, 1, ZIP_PAGE, f) == ZIP_PAGE) {
		clock_t t = clock();
		uint32_t b = zip_pack(p, z, ZIP_PAGE - ZIP_UNIT);

		pack += clock() - t;
		t = clock();
		if (b)
			zip_unpack(z, b, p);
		back += clock() - t;
		there_and_back(p, ZIP_PAGE);
		whole += !b;
		out += b ? zip_units(b) * ZIP_UNIT : ZIP_PAGE;
		++n;
	}
	if (f)
		fclose(f);
	if (n)
		printf("%s: %u pages, %.2f to 1 in units, %u kept whole; %.2f us to pack, %.2f to unpack here\n",
		       path, (unsigned int)n, (double)(n * ZIP_PAGE) / out,
		       (unsigned int)whole,
		       (double)pack / CLOCKS_PER_SEC * 1e6 / n,
		       (double)back / CLOCKS_PER_SEC * 1e6 / n);
}

/* The store against an array of what each page should be. */
static void store(uint32_t bytes)
{
	enum { PAGES = 3000 };
	static uint32_t size[PAGES], seed[PAGES], order[PAGES];
	static uint8_t saved[PAGES];
	uint8_t *mem = malloc(bytes + 64), a[ZIP_PAGE], b[ZIP_PAGE];
	struct ZipPool z;
	uint32_t n = 0, clock = 0;

	memset(mem + bytes, 0x5A, 64);
	memset(size, 0, sizeof(size));
	zip_init(&z, mem, bytes);
	CHECK((uint8_t *)(z.bucket + ZIP_BUCKETS) <= mem + bytes);
	for (uint32_t it = 0; it < 300000; ++it) {
		const uint32_t p = rn(PAGES), i = zip_find(&z, p * 37u);

		CHECK((i != ZIP_NONE) == (size[p] != 0));
		if (i == ZIP_NONE) {
			const uint32_t want = 1u + rn(ZIP_PAGE);

			while (!zip_room(&z, want)) {
				/* the oldest goes, and it is the right one */
				const uint32_t o = z.e[z.oldest].page / 37u;

				for (uint32_t k = 0; it % 512 == 0 && k < PAGES;
				     ++k)
					CHECK(!size[k] || order[k] >= order[o]);
				zip_drop(&z, z.oldest);
				size[o] = 0;
				--n;
			}
			size[p] = want;
			seed[p] = it;
			order[p] = ++clock;
			saved[p] = (uint8_t)rn(2);
			for (uint32_t k = 0; k < want; ++k)
				a[k] = (uint8_t)(it * 7u + k * (it | 1u));
			zip_put(&z, p * 37u, a, want, saved[p]);
			++n;
		} else {
			CHECK(zip_get(&z, i, b) == size[p]);
			for (uint32_t k = 0; k < size[p]; ++k)
				a[k] = (uint8_t)(seed[p] * 7u +
						 k * (seed[p] | 1u));
			CHECK(!memcmp(a, b, size[p]));
			CHECK(z.e[i].saved == saved[p]);
			if (rn(3)) {
				zip_drop(&z, i);
				size[p] = 0;
				--n;
			} else {
				zip_save(&z, i);
				saved[p] = 1;
			}
		}
		CHECK(z.pages == n);
		if (it % 1000 == 0) {
			uint32_t used = 0, kept = 0;

			for (uint32_t k = 0; k < PAGES; ++k) {
				used += zip_units(size[k]);
				kept += saved[k] ? zip_units(size[k]) : 0;
			}
			CHECK(z.free_units == z.units - used);
			CHECK(z.saved_units == kept);
		}
	}
	for (uint32_t k = 0; k < 64; ++k)
		CHECK(mem[bytes + k] == 0x5A);
	free(mem);
}

int main(int argc, char **argv)
{
	pages();
	store(1u << 20);
	store(3u << 20);
	for (int i = 1; i < argc; ++i)
		file(argv[i]);
	printf("zip-test: %u checks, %u failed\n", g_checks, g_bad);
	return g_bad != 0;
}
