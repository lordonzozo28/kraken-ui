/*
 * Swapped-out pages read back by a thread of its own, so that the game does not
 * wait for them. The town's walls ask (host/gxzone.c): turning a corner needs
 * the vertices of dozens at once, 4 to 5 ms a read. One whose vertices are out
 * is left out of the picture until they are back, a few frames later.
 *
 * The queue is apart from the pager so that tests/wii/wii_gxzone_test.c can
 * run it. The asker's side is one thread, the reader's another.
 */
#pragma once
#include <stdint.h>

enum {
	XI_FETCH_ASKS = 128,
	XI_FETCH_PAGE = 4096,
	/* pages a frame that the asker still reads itself: one or two walls */
	XI_FETCH_NOW = 2,
	/* a reader this far behind is not waited for */
	XI_FETCH_LATE_MS = 1000
};

struct XiFetch {
	struct {
		uint32_t ea, size;
	} ask[XI_FETCH_ASKS];
	uint32_t head, tail; /* the asker's, the reader's */
	uint32_t moved_ms; /* the reader's last step, or the queue's start */
	uint32_t frame, now;
	uint32_t waits, full; /* since the last log line */
};

/*
 * Whether [ea, ea + size) has to wait: pages of it are out, and are asked for.
 * 0 when the asker may read it, whatever that costs.
 */
static inline int xi_fetch_wait(struct XiFetch *f, uint32_t ea, uint32_t size,
				uint32_t frame, uint32_t ms,
				int (*resident)(uint32_t ea))
{
	const uint32_t tail = __atomic_load_n(&f->tail, __ATOMIC_ACQUIRE);
	const uint32_t end = ea + size;
	uint32_t out = 0;

	for (uint32_t p = ea & ~(XI_FETCH_PAGE - 1u); p < end;
	     p += XI_FETCH_PAGE)
		out += !resident(p);
	if (!out)
		return 0;
	if (f->frame != frame) {
		f->frame = frame;
		f->now = 0;
	}
	if (f->now + out <= XI_FETCH_NOW) {
		f->now += out;
		return 0;
	}
	if (f->head == tail)
		__atomic_store_n(&f->moved_ms, ms, __ATOMIC_RELAXED);
	else if (ms - __atomic_load_n(&f->moved_ms, __ATOMIC_RELAXED) >
		 XI_FETCH_LATE_MS)
		return 0;
	f->waits++;
	for (uint32_t i = tail; i != f->head; ++i)
		if (f->ask[i % XI_FETCH_ASKS].ea == ea &&
		    f->ask[i % XI_FETCH_ASKS].size == size)
			return 1;
	if (f->head - tail == XI_FETCH_ASKS) {
		f->full++;
		return 1;
	}
	f->ask[f->head % XI_FETCH_ASKS].ea = ea;
	f->ask[f->head % XI_FETCH_ASKS].size = size;
	__atomic_store_n(&f->head, f->head + 1u, __ATOMIC_RELEASE);
	return 1;
}

/* The reader: the oldest ask read, or 0 when there is none. */
static inline int xi_fetch_step(struct XiFetch *f, uint32_t ms,
				int (*fetch)(uint32_t ea), uint32_t *pages)
{
	uint32_t i = f->tail, ea, end;

	if (i == __atomic_load_n(&f->head, __ATOMIC_ACQUIRE))
		return 0;
	ea = f->ask[i % XI_FETCH_ASKS].ea;
	end = ea + f->ask[i % XI_FETCH_ASKS].size;
	for (uint32_t p = ea & ~(XI_FETCH_PAGE - 1u); p < end;
	     p += XI_FETCH_PAGE)
		*pages += (uint32_t)fetch(p);
	__atomic_store_n(&f->moved_ms, ms, __ATOMIC_RELAXED);
	__atomic_store_n(&f->tail, i + 1u, __ATOMIC_RELEASE);
	return 1;
}

/* The game's thread asks (gxzone_fetch_hook). */
int xi_page_fetch(uint32_t ea, uint32_t size, uint32_t frame);
/* FFXI_WII_FETCH=0: off. Once the pager is up. */
void xi_page_fetch_start(void);
/* Since the last call: walls left out of a frame, reads, asks refused. */
void xi_page_fetch_stats(uint32_t *waits, uint32_t *reads, uint32_t *full);
