/* The loading screen. See load_screen.h. */
#include "load_screen.h"

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <gccore.h>
#include <ogc/lwp_watchdog.h>

#include "host_wii.h"
#include "load_draw.h"

#define TICK_US 125000u
#define STACK (8u << 10)
#define PRIO 70 /* above the game's threads, or the mark stands still */

static const char *const k_step[XI_LOAD_STEPS] = {
	[XI_LOAD_PADS] = "Setting up controllers",
	[XI_LOAD_CARD] = "Reading the SD card",
	[XI_LOAD_USB] = "Looking for the USB drive",
	[XI_LOAD_NET] = "Connecting to the network",
	[XI_LOAD_SIGN_IN] = "Signing in to ",
	[XI_LOAD_MEMORY] = "Preparing memory",
	[XI_LOAD_GAME] = "Loading the game",
	[XI_LOAD_VIDEO] = "Setting up graphics",
	[XI_LOAD_FILES] = "Loading game files",
};

static struct XiLoadArt g_art;
static struct XiLoadView g_view = { .of = XI_LOAD_STEPS };
static char g_said[sizeof(g_view.why)];
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static const GXRModeObj *g_mode;
static uintptr_t g_painted; /* the framebuffer that has the whole picture */
static int g_up;
#pragma weak xi_addons_frames /* the tests' programs have no frames */

int xi_load_up(void)
{
	const unsigned long shown = &xi_addons_frames ? xi_addons_frames : 0;

	if (!__atomic_load_n(&g_up, __ATOMIC_ACQUIRE))
		return 0;
	/* the first picture reaches the TV with the second */
	return !shown ||
	       (shown == 1 && g_painted &&
		(uintptr_t)VIDEO_GetCurrentFramebuffer() == g_painted);
}

/* The lock is held. */
static void paint(int what)
{
	const uintptr_t at = (uintptr_t)VIDEO_GetCurrentFramebuffer();

	if (!at || !xi_load_up())
		return;
	/* The graphics' start brings framebuffers of its own. */
	if (at != g_painted)
		what = XI_LOAD_ALL;
	g_painted = at;
	/* Uncached, so there is nothing to flush. */
	xi_load_paint(&g_art, &g_view,
		      (uint32_t *)((at & 0x3FFFFFFFu) | 0xC0000000u),
		      g_mode->fbWidth, g_mode->xfbHeight, what);
}

static void *tick(void *arg)
{
	(void)arg;
	LWP_SetThreadPriority(LWP_GetSelf(), PRIO);
	while (xi_load_up()) {
		pthread_mutex_lock(&g_lock);
		++g_view.beat;
		paint(XI_LOAD_MARK);
		pthread_mutex_unlock(&g_lock);
		usleep(TICK_US);
	}
	pthread_mutex_lock(&g_lock);
	__atomic_store_n(&g_up, 0, __ATOMIC_RELEASE);
	free(g_art.cover);
	g_art.cover = NULL;
	pthread_mutex_unlock(&g_lock);
	return NULL;
}

int xi_load_start(void)
{
	uint8_t *cover = malloc(XI_LOAD_COVER);
	pthread_attr_t at;
	pthread_t t;

	g_mode = VIDEO_GetPreferredMode(NULL);
	if (!cover ||
	    !xi_load_art(&g_art, cover, xi_lfont_bin,
			 (uint32_t)(xi_lfont_bin_end - xi_lfont_bin))) {
		free(cover);
		return 0;
	}
	__atomic_store_n(&g_up, 1, __ATOMIC_RELEASE);
	pthread_attr_init(&at);
	pthread_attr_setstacksize(&at, STACK);
	if (pthread_create(&t, &at, tick, NULL) != 0) {
		__atomic_store_n(&g_up, 0, __ATOMIC_RELEASE);
		free(cover);
		return 0;
	}
	return 1;
}

void xi_load_step(enum XiLoadStep step, const char *what)
{
	if (!xi_load_up())
		return;
	pthread_mutex_lock(&g_lock);
	snprintf(g_view.step, sizeof(g_view.step), "%s%s", k_step[step],
		 what ? what : "");
	g_view.detail[0] = 0;
	g_view.at = (int)step;
	paint(XI_LOAD_PANEL);
	pthread_mutex_unlock(&g_lock);
}

void xi_load_file(const char *path)
{
	static u64 last;

	/* files open by the hundred */
	if (!xi_load_up() || diff_msec(last, gettime()) < 150)
		return;
	last = gettime();
	pthread_mutex_lock(&g_lock);
	snprintf(g_view.detail, sizeof(g_view.detail), "%s", path);
	paint(XI_LOAD_DETAIL);
	pthread_mutex_unlock(&g_lock);
}

void xi_load_said(const char *line)
{
	if (xi_load_up())
		xi_load_reason(line, g_said, sizeof(g_said));
}

void xi_load_failed(void)
{
	if (!xi_load_up())
		return;
	/* on the way out: a thread stopped with the lock must not hold it */
	for (int i = 0; i < 100 && pthread_mutex_trylock(&g_lock) != 0; ++i)
		usleep(5000);
	snprintf(
		g_view.why, sizeof(g_view.why), "%s",
		g_said[0] ?
			g_said :
			"No reason was given. The log on your SD card may say more.");
	paint(XI_LOAD_ALL);
	pthread_mutex_unlock(&g_lock);
}
