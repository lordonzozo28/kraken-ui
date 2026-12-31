/*
 * The host's idle memory lent to the pager (FFXI_WII_LEND). The host keeps
 * room for its worst moment (FFXI_WII_HOST_MB), and most of it lies unclaimed
 * for a whole session: 4 to 10 MB, against 22 MB of frames.
 *
 * libogc's sbrk takes MEM2 upwards. So the frames are lent from the top of it
 * down, the last always the lowest, and given back in that order as the heap
 * grows. A page in a frame that goes back moves to another frame. The
 * cleaner's thread keeps LEND_NEAR free between the two. The card can hold that
 * thread for seconds, so an allocation that needs more takes the frames back
 * itself (heap_watch.c).
 *
 * A pinned page cannot move, as DMA has its address. xi_mmu_pin moves it out
 * of a lent frame first. The drivers that take MEM2 from the top do so at
 * their start, so nothing is lent before the first zone.
 *
 * Included by mmu_wii.c alone. The frames past g_nbase are the lent ones, and
 * everything here but lend_low runs under the slow path's lock.
 */
#pragma once

#define LEND_NEAR (640u << 10) /* give back when the heap is this close */
#define LEND_FAR (1u << 20) /* lend no nearer than this */
#define LEND_ROUND 32u /* frames a turn of the cleaner */

static uint32_t g_lend_cap = XI_MMU_LEND_MAX;
static int g_lend_on;
/* the heap waits for the lent frames below this, 0 none */
static uint32_t g_lend_end;

/* the lowest lent byte, or past any: any thread, interrupts off */
static inline uintptr_t lend_low(void)
{
	return g_nframes > g_nbase ?
		       g_lend_top -
			       (uintptr_t)(g_nframes - g_nbase) * XI_MMU_PAGE :
		       UINTPTR_MAX;
}

static inline uint32_t lend_count(void)
{
	return g_nframes > g_nbase ? g_nframes - g_nbase : 0u;
}

/* moves page to the free frame at g_free[at]; interrupts off */
static void frame_move(uint32_t page, uint32_t at)
{
	const uint32_t from = g_frame_of[page], to = g_free[at] + 1u;

	g_free[at] = g_free[--g_nfree];
	/* its next touch maps it again; C goes into F_DIRTY */
	pte_drop_every(page * XI_MMU_PAGE);
	memcpy(frame_ptr(to), frame_ptr(from), XI_MMU_PAGE);
	g_frame_of[page] = (uint16_t)to;
	g_page_of[to - 1u] = page + 1u;
	g_page_of[from - 1u] = 0;
	/* the cleaner has its own copy of the bytes, and finds it by frame */
	if (g_flags[page] & F_CLEANING)
		for (uint32_t i = 0; i < g_clean_b.n; ++i)
			if (g_clean_b.page[i] == page)
				g_clean_b.frame[i] = to;
}

/* takes the last lent frame out of use; 0: not now */
static int lend_drop(void)
{
	for (;;) {
		uint32_t level = IRQ_Disable();
		const uint32_t last = g_nframes - 1u;
		const uint32_t pp = g_page_of[last];
		int done = 0;

		if (!pp) {
			for (uint32_t i = g_nfree; i-- > 0 && !done;)
				if (g_free[i] == last) {
					g_free[i] = g_free[--g_nfree];
					done = 1;
				}
		} else if (g_flags[pp - 1u] & (F_PIN | F_BUSY)) {
			IRQ_Restore(level);
			return 0;
		} else if (g_nfree) {
			frame_move(pp - 1u, g_nfree - 1u);
			done = 1;
		}
		if (done) {
			g_nframes = last;
			if (g_hand >= last)
				g_hand = 0;
			stat_set(&g_st.frames, g_nframes - g_nheld);
			count_used();
		}
		IRQ_Restore(level);
		if (done || !pp)
			return done;
		if (!reclaim())
			return 0;
	}
}

static int lend_more(void)
{
	uint32_t level = IRQ_Disable();
	const int ok =
		g_lend_top - (uintptr_t)(lend_count() + 1u) * XI_MMU_PAGE >=
		(uintptr_t)SYS_GetArena2Lo() + LEND_FAR;

	if (ok) {
		g_page_of[g_nframes] = 0;
		g_free[g_nfree++] = (uint16_t)g_nframes++;
		stat_set(&g_st.frames, g_nframes - g_nheld);
		count_used();
	}
	IRQ_Restore(level);
	return ok;
}

/*
 * Before the lock is let go. The heap cannot wait for the lock: its holder may
 * want the heap.
 */
static inline void lend_serve(void)
{
	while (__builtin_expect(rd_u32(&g_lend_end) > lend_low(), 0))
		if (!lend_drop())
			return;
}

static int lend_due(void)
{
	const uint32_t n = lend_count(), cap = rd_u32(&g_lend_cap);
	const uintptr_t lo = (uintptr_t)SYS_GetArena2Lo();

	if (!g_lend_top)
		return 1;
	return n > cap || (n && lend_low() < lo + LEND_NEAR) ||
	       rd_u32(&g_lend_end) ||
	       (n < cap && g_lend_top - (uintptr_t)(n + 1u) * XI_MMU_PAGE >=
				   lo + LEND_FAR);
}

/* the cleaner's turn */
static void lend_turn(void)
{
	if (!g_lend_on || !lend_due())
		return;
	LWP_MutexLock(g_slow_lock);
	lend_serve();
	if (!g_lend_top)
		g_lend_top = (uintptr_t)SYS_GetArena2Hi() &
			     ~(uintptr_t)(XI_MMU_PAGE - 1u);
	const uint32_t cap = rd_u32(&g_lend_cap);

	for (uint32_t i = 0; i < LEND_ROUND; ++i) {
		const uintptr_t lo = (uintptr_t)SYS_GetArena2Lo();

		if (lend_count() > cap ||
		    (lend_count() && lend_low() < lo + LEND_NEAR)) {
			if (!lend_drop())
				break;
		} else if (lend_count() >= cap || !lend_more())
			break;
	}
	LWP_MutexUnlock(g_slow_lock);
}

/* a page about to be pinned, out of a lent frame */
static void lend_pin(uint32_t page)
{
	for (int turn = 0; turn < 16; ++turn) {
		uint32_t level = IRQ_Disable();
		int done = !g_frame_of[page] || g_frame_of[page] <= g_nbase;

		for (uint32_t i = g_nfree; i-- > 0 && !done;)
			if (g_free[i] < g_nbase) {
				const uint32_t from = g_frame_of[page] - 1u;

				frame_move(page, i);
				g_free[g_nfree++] = (uint16_t)from;
				done = 1;
			}
		IRQ_Restore(level);
		if (done || !reclaim())
			return;
	}
}
