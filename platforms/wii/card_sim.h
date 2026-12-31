/*
 * FFXI_WII_CARDSIM=1: the swap file's card slowed to a real SD card's times,
 * for Dolphin, whose card answers at once. A test switch.
 *
 * Timed on a real card: it owes itself some work for each write, 27 ms a MB
 * for whole 64 KB pieces in order, 57 past a gap and 160 for smaller pieces.
 * In play it did that work in spells, ten writes or so of half a second each.
 * It takes one command at a time, so a read waits for the write before it.
 * Included by mmu_wii.c alone.
 */
#pragma once

#define CARDSIM_OWED_MOST 4500000u
#define CARDSIM_STALL_US 450000u

static int g_cardsim; /* 2: long stalls, often */

static void card_sim(int out, uint32_t offset, uint32_t bytes)
{
	static uint64_t free_at; /* when the card is done, in ticks */
	static uint32_t owed, paying, next;
	const uint32_t kb = bytes >> 10;
	uint32_t us = out ? 1500u + 90u * kb : 1800u + 75u * kb;

	if (!g_cardsim)
		return;
	uint32_t level = IRQ_Disable();
	uint64_t now = gettime();

	if (out) {
		owed += kb * (kb % 64u || offset % 65536u ? 160u :
			      offset != next		  ? 57u :
							    27u);
		next = offset + bytes;
		paying |= owed >= CARDSIM_OWED_MOST / (g_cardsim > 1 ? 8u : 1u);
		if (paying) {
			us = CARDSIM_STALL_US * (g_cardsim > 1 ? 7u : 1u);
			owed -= owed < us ? owed : us;
			paying = owed != 0;
		}
	}
	free_at = (free_at > now ? free_at : now) + microsecs_to_ticks(us);
	us = (uint32_t)ticks_to_microsecs(free_at - now);
	IRQ_Restore(level);
	usleep(us);
}
