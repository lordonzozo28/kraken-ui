/* The thread that reads the town's walls back ahead of the game's. */
#include "page_fetch.h"

#include <stdlib.h>

#include <gccore.h>
#include <ogc/lwp_watchdog.h>
#include <ogc/semaphore.h>

#include "app_wii.h"
#include "gxzone.h"
#include "mmu_wii.h"

/* Above the game's: it mostly waits for the card, and a wall waits for it. */
#define FETCH_PRIO (XI_WII_GAME_PRIORITY + 2)

static struct XiFetch g_fetch;
static sem_t g_sem;
static lwp_t g_thread;
static uint8_t g_stack[16384] __attribute__((aligned(32)));
static uint32_t g_reads;

static uint32_t now_ms(void)
{
	return (uint32_t)ticks_to_millisecs(gettime());
}

static void *fetch_main(void *arg)
{
	(void)arg;
	for (;;) {
		uint32_t pages = 0;

		LWP_SemWait(g_sem);
		xi_fetch_step(&g_fetch, now_ms(), xi_mmu_fetch, &pages);
		__atomic_fetch_add(&g_reads, pages, __ATOMIC_RELAXED);
	}
	return NULL;
}

int xi_page_fetch(uint32_t ea, uint32_t size, uint32_t frame)
{
	const uint32_t head = g_fetch.head;
	const int wait = xi_fetch_wait(&g_fetch, ea, size, frame, now_ms(),
				       xi_mmu_resident);

	if (g_fetch.head != head)
		LWP_SemPost(g_sem);
	return wait;
}

void xi_page_fetch_start(void)
{
	const char *e = getenv("FFXI_WII_FETCH");

	if ((e && *e == '0') || !xi_mmu_ready())
		return;
	if (LWP_SemInit(&g_sem, 0, XI_FETCH_ASKS + 1) < 0 ||
	    LWP_CreateThread(&g_thread, fetch_main, NULL, g_stack,
			     sizeof(g_stack), FETCH_PRIO) < 0) {
		xi_logf("[fetch] no thread to read walls ahead: the game reads them");
		return;
	}
	gxzone_fetch_hook(xi_page_fetch);
	xi_logf("[fetch] swapped-out walls are read back by a thread (FFXI_WII_FETCH=0: by the game)");
}

void xi_page_fetch_stats(uint32_t *waits, uint32_t *reads, uint32_t *full)
{
	*waits = g_fetch.waits;
	*full = g_fetch.full;
	g_fetch.waits = 0;
	g_fetch.full = 0;
	*reads = __atomic_exchange_n(&g_reads, 0, __ATOMIC_RELAXED);
}
