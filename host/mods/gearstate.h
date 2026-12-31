/* The game as the gear rules see it (gearstate.c). Game thread only. */
#ifndef MOD_GEARSTATE_H
#define MOD_GEARSTATE_H

#include <stddef.h>
#include <stdint.h>

#include "gearwear.h"

#ifdef __cplusplus
extern "C" {
#endif

/* What you or your pet are doing. */
struct gear_doing {
	int on;
	enum gear_action_kind kind;
	uint16_t id;
	uint32_t target; /* entity index, 0 for none */
};

/* The item ids of the automaton's parts start here. */
enum { GEAR_HEADS = 0x2000, GEAR_FRAMES = 0x2020, GEAR_PARTS = 0x2100 };

/* The first status with a status's name: the game has two Hastes. */
int gear_status_like(int id);

/* Follows the weather, whether you move, Indi spells and the automaton. */
void gear_state_in(uint32_t id, const uint8_t *p, size_t n);
void gear_state_out(uint32_t id, const uint8_t *p, size_t n);

/* GEAR_IDLE, GEAR_FIGHTING or GEAR_RESTING, or -1 when gear cannot change. */
int gear_state_base(void);
/*
 * Fills s for a moment. worn is what you wear once the packets already sent
 * are done.
 */
void gear_state_read(struct gear_state *s, int moment, int base,
		     const struct gear_doing *you, const struct gear_doing *pet,
		     const struct gear_place worn[GEAR_SLOTS]);

/*
 * As gear_state_read, for something that is not happening. The rest is as
 * it is now, but for a target that the action could have and a pet that is
 * out. a->on is 0 for no action.
 */
void gear_state_suppose(struct gear_state *s, int moment, int base,
			const struct gear_doing *a);

void gear_state_worn(struct gear_place worn[GEAR_SLOTS]);
/* The items want names that you can wear now. Returns the count. */
int gear_state_items(const struct gear_piece want[GEAR_SLOTS],
		     struct gear_item items[GEAR_ITEMS]);
uint16_t gear_state_item_id(int bag, int index); /* 0 for none */

#ifdef __cplusplus
}
#endif
#endif
