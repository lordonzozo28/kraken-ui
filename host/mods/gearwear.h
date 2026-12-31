/*
 * From the gear the rules want to the packets that put it on (gearwear.c).
 * Plain data and logic, like gearrules.h: gear.c brings the game.
 */
#ifndef MOD_GEARWEAR_H
#define MOD_GEARWEAR_H

#include <stddef.h>
#include <stdint.h>

#include "gearrules.h"

#ifdef __cplusplus
extern "C" {
#endif

enum {
	GEAR_ITEMS = 9 * 80, /* the inventory and eight wardrobes */
	GEAR_CHANGES = 2 * GEAR_SLOTS, /* taking off, then putting on */
	GEAR_EXTRA = 28, /* bytes of an item's extra data */
	GEAR_PACKETS = 2 * 72, /* room for any plan's packets */
};

/* An item that may be worn now. Best bags first in a list. */
struct gear_item {
	uint16_t id;
	uint16_t slots; /* bits of the slots it goes in */
	uint8_t bag, index;
	uint8_t augs;
	uint16_t aug[GEAR_AUGS];
};

struct gear_place {
	uint8_t bag, index; /* index 0: nothing worn */
};

struct gear_change {
	uint8_t slot;
	struct gear_place to; /* index 0: take off, from this bag */
};

/*
 * What tells an augmented item from another with its id: the augments, or
 * for gear that is ranked up, its path. The rank and what it gives change
 * as you play, so they are not part of it. Returns the count.
 */
int gear_item_augs(const uint8_t extra[GEAR_EXTRA], uint16_t out[GEAR_AUGS]);
/* 1 if it is the piece: the id, and every augment the piece names. */
int gear_item_is(const struct gear_piece *want, const struct gear_item *item);

/*
 * The changes, in order, from what is worn to what is wanted. Slots in skip
 * stay as they are, and so does what they hold. *missing gets the slots
 * whose piece was not found. Returns the count.
 */
int gear_plan(const struct gear_piece want[GEAR_SLOTS],
	      const struct gear_item *items, int count,
	      const struct gear_place worn[GEAR_SLOTS], uint16_t skip,
	      struct gear_change out[GEAR_CHANGES], uint16_t *missing);

/*
 * The server may refuse a piece for reasons we can't see, such as a shield
 * with a staff. After a few tries that don't last, the slot rests from that
 * piece for a while. Times are in milliseconds, from any start.
 */
struct gear_tries {
	struct gear_piece want;
	int count;
	uint64_t worn_since, rest_until;
};

int gear_resting(const struct gear_tries *t, const struct gear_piece *want,
		 uint64_t now);
/* The piece was sent. */
void gear_tried(struct gear_tries *t, const struct gear_piece *want,
		uint64_t now);
/* The server says that the piece is worn. */
void gear_worn(struct gear_tries *t, const struct gear_piece *want,
	       uint64_t now);

/*
 * The changes as packets, one after the other: an equip set (0x51) when
 * there are many or when at_once is set, else one equip (0x50) each. out
 * takes GEAR_PACKETS bytes. Returns the bytes used.
 */
size_t gear_packets(const struct gear_change *c, int count, int at_once,
		    uint8_t *out);

#ifdef __cplusplus
}
#endif
#endif
