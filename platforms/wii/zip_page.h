/*
 * One 4 KB page packed and unpacked, for the pager's store (zip_pool.h). The
 * format is LZ4's block: a token with the lengths of the literals and the
 * match, the literals, a 2-byte distance. It is made for speed: about 60 us to
 * pack a page on the Wii and 20 to unpack it, against 4 to 5 ms for the card.
 *
 * Pure code. tests/wii/wii_zip_test.c checks it on the host.
 */
#pragma once

#include <stdint.h>
#include <string.h>

#define ZIP_PAGE 4096u
#define ZIP_HASH_BITS 10u

static inline uint32_t zip_rd32(const uint8_t *p)
{
	uint32_t v;

	memcpy(&v, p, 4);
	return v;
}

/* A length past its 4 bits, or NULL when it does not fit. */
static inline uint8_t *zip_more(uint8_t *to, const uint8_t *end, uint32_t n)
{
	for (; n >= 255u; n -= 255u) {
		if (to >= end)
			return NULL;
		*to++ = 255u;
	}
	if (to >= end)
		return NULL;
	*to++ = (uint8_t)n;
	return to;
}

/* The page's bytes packed into to, at most room of them; 0: it does not fit. */
static uint32_t zip_pack(const uint8_t *page, uint8_t *to, uint32_t room)
{
	uint16_t seen[1u << ZIP_HASH_BITS]; /* the place + 1, or 0 */
	const uint8_t *const end = to + room, *const start = to;
	uint32_t at = 0, from = 0, misses = 0;

	memset(seen, 0, sizeof(seen));
	while (at + 8u <= ZIP_PAGE) {
		const uint32_t v = zip_rd32(page + at);
		const uint32_t h = v * 2654435761u >> (32u - ZIP_HASH_BITS);
		const uint32_t was = seen[h];
		uint32_t n = 4, lits, back;
		uint8_t *token;

		seen[h] = (uint16_t)(at + 1u);
		if (!was || zip_rd32(page + was - 1u) != v) {
			/* longer steps where nothing repeats */
			at += 1u + (misses++ >> 5);
			continue;
		}
		misses = 0;
		back = at - (was - 1u);
		while (at + n + 4u <= ZIP_PAGE &&
		       zip_rd32(page + at + n) ==
			       zip_rd32(page + at + n - back))
			n += 4u;
		while (at + n < ZIP_PAGE && page[at + n] == page[at + n - back])
			++n;
		lits = at - from;
		if (to + 3u + lits > end)
			return 0;
		token = to++;
		*token = (uint8_t)((lits < 15u ? lits : 15u) << 4 |
				   (n - 4u < 15u ? n - 4u : 15u));
		if (lits >= 15u) {
			to = zip_more(to, end, lits - 15u);
			if (!to || to + lits + 2u > end)
				return 0;
		}
		memcpy(to, page + from, lits);
		to += lits;
		*to++ = (uint8_t)back;
		*to++ = (uint8_t)(back >> 8);
		if (n - 4u >= 15u) {
			to = zip_more(to, end, n - 19u);
			if (!to)
				return 0;
		}
		at += n;
		from = at;
	}
	/* the last literals, with no match after them */
	at = ZIP_PAGE - from;
	if (to >= end)
		return 0;
	*to++ = (uint8_t)((at < 15u ? at : 15u) << 4);
	if (at >= 15u) {
		to = zip_more(to, end, at - 15u);
		if (!to)
			return 0;
	}
	if (to + at > end)
		return 0;
	memcpy(to, page + from, at);
	return (uint32_t)(to + at - start);
}

/* n packed bytes back to a page. 0 when they are not a page's. */
static int zip_unpack(const uint8_t *from, uint32_t n, uint8_t *page)
{
	const uint8_t *const end = from + n;
	uint32_t at = 0;

	for (;;) {
		uint32_t token, len, back, b;

		if (from >= end)
			return 0;
		token = *from++;
		len = token >> 4;
		if (len == 15u) {
			do {
				if (from >= end)
					return 0;
				b = *from++;
				len += b;
			} while (b == 255u);
		}
		if (len > ZIP_PAGE - at || len > (uint32_t)(end - from))
			return 0;
		memcpy(page + at, from, len);
		from += len;
		at += len;
		if (from == end)
			return at == ZIP_PAGE;
		if (end - from < 2)
			return 0;
		back = from[0] | (uint32_t)from[1] << 8;
		from += 2;
		len = token & 15u;
		if (len == 15u) {
			do {
				if (from >= end)
					return 0;
				b = *from++;
				len += b;
			} while (b == 255u);
		}
		len += 4u;
		if (!back || back > at || len > ZIP_PAGE - at)
			return 0;
		if (back >= 4u) {
			/* four at a time: the source ends before the copy */
			for (; len >= 4u; len -= 4u, at += 4u)
				memcpy(page + at, page + at - back, 4);
		}
		for (; len; --len, ++at)
			page[at] = page[at - back];
	}
}
