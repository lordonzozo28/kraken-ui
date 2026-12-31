/* Finding the wanted gear and putting it on (gearwear.h). */
#include <string.h>

#include "gearwear.h"

static uint16_t word(const uint8_t *p)
{
	return (uint16_t)(p[0] | p[1] << 8);
}

int gear_item_augs(const uint8_t extra[GEAR_EXTRA], uint16_t out[GEAR_AUGS])
{
	uint8_t flags = extra[1];
	int max, n = 0;

	if (extra[0] != 2 && extra[0] != 3)
		return 0;
	if (flags & 0x20) { /* ranked, path in bits 16-17 */
		out[0] = (extra[2] & 3) + 1;
		return 1;
	}
	if (flags == 0x83) { /* ranked, path in bits 32-33 */
		out[0] = (extra[4] & 3) + 1;
		return 1;
	}
	if (flags & 0x88) /* crafted shields and slotted gear: no augments */
		return 0;
	/* a trial weapon keeps its trial where the fifth would be */
	max = flags & 0x40 ? 4 : GEAR_AUGS;
	for (int i = 0; i < max; ++i)
		if (word(extra + 2 + 2 * i))
			out[n++] = word(extra + 2 + 2 * i);
	return n;
}

int gear_item_is(const struct gear_piece *want, const struct gear_item *item)
{
	uint8_t used = 0;

	if (want->id != item->id)
		return 0;
	/* the same augment can be on an item twice */
	for (int i = 0; i < want->augs; ++i) {
		int k = 0;

		while (k < item->augs &&
		       (used >> k & 1 || item->aug[k] != want->aug[i]))
			++k;
		if (k == item->augs)
			return 0;
		used |= 1u << k;
	}
	return 1;
}

static int same(struct gear_place a, struct gear_place b)
{
	return a.index == b.index && (!a.index || a.bag == b.bag);
}

/* The slot a place is worn in, or -1. */
static int worn_in(const struct gear_place *worn, struct gear_place p)
{
	for (int s = 0; s < GEAR_SLOTS; ++s)
		if (worn[s].index && same(worn[s], p))
			return s;
	return -1;
}

struct search {
	const struct gear_piece *want;
	const struct gear_item *items;
	int count;
	const struct gear_place *worn;
	uint8_t used[GEAR_ITEMS];
};

/*
 * The item for a slot: the one it wears if that will do, else one nobody
 * wears, else one another slot gives up. -1 if there is none.
 */
static int find(const struct search *f, int slot, int worn_only)
{
	int best = -1, best_rank = 3;

	for (int i = 0; i < f->count; ++i) {
		const struct gear_item *it = &f->items[i];
		struct gear_place at = { it->bag, it->index };
		int in, rank;

		if (f->used[i] || !(it->slots >> slot & 1) ||
		    !gear_item_is(&f->want[slot], it))
			continue;
		in = worn_in(f->worn, at);
		rank = in == slot ? 0 : in < 0 ? 1 : 2;
		if (worn_only && rank)
			continue;
		if (rank < best_rank) {
			best = i;
			best_rank = rank;
		}
	}
	return best;
}

/* Higher order first. Slots to empty go last unless they say otherwise. */
static int before(const struct gear_piece *a, const struct gear_piece *b)
{
	int x = a->order, y = b->order;

	if (a->kind == GEAR_EMPTY && !x)
		x = -128;
	if (b->kind == GEAR_EMPTY && !y)
		y = -128;
	return x > y;
}

int gear_plan(const struct gear_piece want[GEAR_SLOTS],
	      const struct gear_item *items, int count,
	      const struct gear_place worn[GEAR_SLOTS], uint16_t skip,
	      struct gear_change out[GEAR_CHANGES], uint16_t *missing)
{
	struct search f = { want, items, count, worn, { 0 } };
	struct gear_place now[GEAR_SLOTS], to[GEAR_SLOTS];
	uint8_t order[GEAR_SLOTS];
	uint16_t todo = 0;
	int n = 0, slots = 0;

	*missing = 0;
	if (count > GEAR_ITEMS)
		f.count = GEAR_ITEMS;
	memcpy(now, worn, sizeof(now));
	memcpy(to, worn, sizeof(to));

	/* what a skipped slot holds is not to be had */
	for (int i = 0; i < f.count; ++i) {
		struct gear_place at = { items[i].bag, items[i].index };
		int in = worn_in(worn, at);

		f.used[i] = in >= 0 && skip >> in & 1;
	}

	for (int s = 0; s < GEAR_SLOTS; ++s) {
		if (skip >> s & 1 || want[s].kind == GEAR_LEAVE)
			continue;
		if (want[s].kind == GEAR_EMPTY)
			to[s].index = 0;
		else
			todo |= 1u << s;
	}
	/*
	 * The pieces that name most augments choose first, so a piece that
	 * takes any copy does not take theirs. Among equals, a slot that wears
	 * its piece keeps it.
	 */
	for (int augs = GEAR_AUGS; augs >= 0; --augs) {
		for (int s = 0; s < 2 * GEAR_SLOTS; ++s) {
			int slot = s % GEAR_SLOTS, i;

			if (!(todo >> slot & 1) || want[slot].augs != augs)
				continue;
			i = find(&f, slot, s < GEAR_SLOTS);
			if (i < 0)
				continue;
			f.used[i] = 1;
			to[slot].bag = items[i].bag;
			to[slot].index = items[i].index;
			todo &= ~(1u << slot);
		}
	}
	*missing = todo;

	for (int s = 0; s < GEAR_SLOTS; ++s) {
		int k = slots;

		if (same(to[s], now[s]))
			continue;
		for (; k > 0 && before(&want[s], &want[order[k - 1]]); --k)
			order[k] = order[k - 1];
		order[k] = (uint8_t)s;
		++slots;
	}
	for (int i = 0; i < slots; ++i) {
		int s = order[i], in = worn_in(now, to[s]);

		/* the server refuses a piece another slot still wears */
		if (to[s].index && in >= 0 && in != s) {
			out[n].slot = (uint8_t)in;
			out[n].to.bag = now[in].bag;
			out[n++].to.index = 0;
			now[in].index = 0;
		}
		if (same(to[s], now[s]))
			continue;
		out[n].slot = (uint8_t)s;
		out[n].to = to[s];
		if (!to[s].index)
			out[n].to.bag = now[s].bag;
		now[s] = to[s];
		++n;
	}
	return n;
}

enum {
	TRIES = 3,
	TRY_REST = 30000,
	TRY_LASTS = 5000, /* worn this long, a piece was not refused */
};

static int same_piece(const struct gear_piece *a, const struct gear_piece *b)
{
	return a->kind == b->kind && a->id == b->id && a->augs == b->augs &&
	       !memcmp(a->aug, b->aug, a->augs * sizeof(a->aug[0]));
}

int gear_resting(const struct gear_tries *t, const struct gear_piece *want,
		 uint64_t now)
{
	return t->count >= TRIES && now < t->rest_until &&
	       same_piece(&t->want, want);
}

void gear_tried(struct gear_tries *t, const struct gear_piece *want,
		uint64_t now)
{
	if (!same_piece(&t->want, want) || t->count >= TRIES)
		t->count = 0;
	t->want = *want;
	t->worn_since = 0;
	if (++t->count == TRIES)
		t->rest_until = now + TRY_REST;
}

void gear_worn(struct gear_tries *t, const struct gear_piece *want,
	       uint64_t now)
{
	if (!same_piece(&t->want, want))
		return;
	if (!t->worn_since)
		t->worn_since = now;
	else if (now - t->worn_since >= TRY_LASTS)
		t->count = 0;
}

enum {
	EQUIP = 0x50,
	EQUIP_SIZE = 8,
	EQUIP_SET = 0x51,
	EQUIP_SET_SIZE = 72,
	MANY = 9, /* changes that go as a set */
};

/* id in the low 9 bits, then the size in 4-byte units */
static void header(uint8_t *p, int id, int size)
{
	p[0] = (uint8_t)id;
	p[1] = (uint8_t)(id >> 8 | size / 4 << 1);
}

size_t gear_packets(const struct gear_change *c, int count, int at_once,
		    uint8_t *out)
{
	uint8_t *p = out;

	if (!at_once && count < MANY) {
		for (int i = 0; i < count; ++i, p += EQUIP_SIZE) {
			memset(p, 0, EQUIP_SIZE);
			header(p, EQUIP, EQUIP_SIZE);
			p[4] = c[i].to.index;
			p[5] = c[i].slot;
			p[6] = c[i].to.bag;
		}
		return (size_t)(p - out);
	}
	for (int i = 0; i < count; i += GEAR_SLOTS, p += EQUIP_SET_SIZE) {
		int n = count - i < GEAR_SLOTS ? count - i : GEAR_SLOTS;

		memset(p, 0, EQUIP_SET_SIZE);
		header(p, EQUIP_SET, EQUIP_SET_SIZE);
		p[4] = (uint8_t)n;
		for (int k = 0; k < n; ++k) {
			uint8_t *e = p + 8 + 4 * k;

			e[0] = c[i + k].to.index;
			e[1] = c[i + k].slot;
			e[2] = c[i + k].to.bag;
		}
	}
	return (size_t)(p - out);
}
