/*
 * The addon host's entry points (host/addons/addons.h) for builds without
 * LuaJIT: the browser, the Switch and the Wii. No Lua addon loads and
 * Config > Addons has no page. The services (host/svc) still run: game
 * state, DATs, chat and packets. The browser gets its own addons (HTML and
 * JS over the canvas).
 */
#include "addons/addons.h"
#include "build.h" /* (patch day) FFXI_FU_CHAT_STATE: the chat line's state, this build's */
#ifdef FFXI_FU_CHAT_STATE
#define FU_CHAT_STATE FFXI_FU_CHAT_STATE
#else
#define FU_CHAT_STATE 0u
#endif

#ifdef FFXI_WII
#include <stdlib.h>
#include <string.h>

#include "build.h"
#include "gwin.h"
#include "host_wii.h"
#include "../runtime/portable/winapi/input.h"
#include "runtime.h"
#include "zone_time.h"
#include "svc/packets.h"

/*
 * Test aids for runs with nobody at the controls. FFXI_AUTO_LOBBY=1
 * presses Enter every 2 s until the first zone-in. FFXI_PACKET_LOG=1 logs
 * each packet received and FFXI_FRAME_LOG=<n> every n-th frame.
 */
static int g_zoned; /* a zone-in (0x00A) seen */

/* Each packet received (svc/packets.h). */
static void packet_seen(const uint8_t *p, size_t len)
{
	static int log = -1;
	uint16_t id = (uint16_t)((p[0] | p[1] << 8) & 0x1FF);

	if (log < 0) {
		const char *e = getenv("FFXI_PACKET_LOG");

		log = e && *e && *e != '0';
	}
	if (xi_zone_time_on && (id == 0x00a || id == 0x00b))
		xi_zone_time_packet(id, p, len, rt_monotonic_ns() / 1000000ull);
	if (log)
		rt_log("[packets] in 0x%03X %u bytes\n", id, (unsigned int)len);
	if (id == 0x00A && !__atomic_load_n(&g_zoned, __ATOMIC_RELAXED)) {
		__atomic_store_n(&g_zoned, 1, __ATOMIC_RELAXED);
		rt_log("[recomp] zone-in: zone %u\n",
		       len > 0x32 ? (unsigned int)(p[0x30] | p[0x31] << 8) :
				    0u);
	}
}

void addons_init(const AddonsSetup *s)
{
	const char *e = getenv("FFXI_WII_ZONE_TIME");

	(void)s;
	xi_zone_time_on = e && !strcmp(e, "1");
	xi_packet_tap(packet_seen);
}

/* Frames presented, for the Wii's watchdog (platforms/wii/main_wii.c). */
unsigned long xi_addons_frames;

static void frame_log(void)
{
	static long every = -1, frames;
	static uint64_t since;

	if (every < 0)
		every = getenv("FFXI_FRAME_LOG") ?
				atol(getenv("FFXI_FRAME_LOG")) :
				0;
	if (every > 0 && ++frames % every == 0) {
		uint64_t now = rt_monotonic_ns() / 1000000ull;

		rt_log("[frames] %ld (%llu ms for the last %ld)\n", frames,
		       (unsigned long long)(since ? now - since : 0), every);
		since = now;
	}
}

/* Enter, every 2 s from 5 s in, until the first zone-in. */
static void auto_lobby(void)
{
	static int on = -1, held;
	static uint64_t next;
	uint64_t now;

	if (on < 0) {
		const char *e = getenv("FFXI_AUTO_LOBBY");

		on = e && *e && *e != '0';
	}
	if (!on)
		return;
	if (held) {
		input_inject_key(0x1C, 0);
		held = 0;
		return;
	}
	now = rt_monotonic_ns() / 1000000ull;
	if (__atomic_load_n(&g_zoned, __ATOMIC_RELAXED)) {
		rt_log("[recomp] auto lobby: in a zone, done\n");
		on = 0;
		return;
	}
	if (!next)
		next = now + 5000;
	if (now >= next) {
		input_inject_key(0x1C, 1);
		held = 1;
		next = now + 2000;
	}
}

void addons_frame(void)
{
	__atomic_add_fetch(&xi_addons_frames, 1, __ATOMIC_RELAXED);
	frame_log();
	auto_lobby();
}
#else
void addons_init(const AddonsSetup *s)
{
	(void)s;
}
void addons_frame(void)
{
}
#endif
int addons_control_frame(void)
{
	return 0;
}

void addons_shutdown(void)
{
}

const struct ModernAddons *addons_menu(void)
{
	return 0;
}

int addons_harness(const char *script)
{
	(void)script;
	return 1;
}
void xi_panel_trusts_toggle(void)
{
}
int xi_panel_pinch_wanted(void)
{
	return 0;
}
void xi_panel_pinch_set(int on, float ratio)
{
	(void)on, (void)ratio;
}
int xi_panel_trusts(void)
{
	return 0;
}
void xi_panel_util_set(int i, const char *label, float cd, int lit, int warn,
		       int used)
{
	(void)i, (void)label, (void)cd, (void)lit, (void)warn, (void)used;
}
int xi_panel_util_get(int i, char *label, int n, float *cd, int *lit, int *warn)
{
	(void)i, (void)label, (void)n, (void)cd, (void)lit, (void)warn;
	return 0;
}
void xi_panel_util_event(int slot, int kind)
{
	(void)slot, (void)kind;
}
int xi_panel_util_run_get(int *lit)
{
	if (lit)
		*lit = 0;
	return 0;
}
void xi_panel_util_run_set(int owned, int lit)
{
	(void)owned, (void)lit;
}
void xi_panel_set_land(int on)
{
	(void)on;
}
void xi_panel_set_fan(int on)
{
	(void)on;
}
void xi_panel_set_strip(int on)
{
	(void)on;
}
void xi_panel_set_float(int on)
{
	(void)on;
}
void xi_panel_set_avoid(int i, float x, float y, float w, float h)
{
	(void)i, (void)x, (void)y, (void)w, (void)h;
}
int xi_panel_float(void)
{
	return 0;
}
void xi_panel_drawer_set(int on, int open)
{
	(void)on, (void)open;
}
int xi_panel_drawer_get(int *on, int *open)
{
	if (on)
		*on = 0;
	if (open)
		*open = 0;
	return 0;
}
void xi_panel_set_drawer_up(int up, float x, float y, float w, float h)
{
	(void)up, (void)x, (void)y, (void)w, (void)h;
}
int xi_panel_drawer_up(float *r)
{
	(void)r;
	return 0;
}
void xi_panel_drawer_beat(void)
{
}
int xi_addon_stopped(const char *name)
{
	(void)name;
	return 0;
}
int xi_addon_revive(const char *name)
{
	(void)name;
	return 0;
}
int xi_guarded(void (*fn)(void *ctx), void *ctx)
{
	(void)fn, (void)ctx;
	return 1;
} /* (no guard here: never call into the game) */
int xi_guard_real(void)
{
	return 0;
} /* (heal) no guard here: Full UI's host calls are made plainly */
int xi_addon_gave_up(const char *name)
{
	(void)name;
	return 0;
}
int xi_addon_watch_retry(const char *name)
{
	(void)name;
	return 0;
}
void xi_chat_write(int mode, const char *text)
{
	(void)mode, (void)text;
}
int xi_panel_drawer_beats(void)
{
	return 0;
}
int xi_panel_hit(float x, float y)
{
	(void)x, (void)y;
	return 0;
}
void xi_panel_set_band_h(int h)
{
	(void)h;
}
void xi_panel_set_readout(int x, int y, int w, int h)
{
	(void)x, (void)y, (void)w, (void)h;
}
int xi_panel_util_pop(int *slot, int *kind)
{
	(void)slot, (void)kind;
	return 0;
}

/* Discord's presence: desktop only. */
void discord_init(const char *server)
{
	(void)server;
}

void discord_frame(void)
{
}

void discord_signin_frame(void)
{
}

/* The touch panel: no addon pages, so no band. */
void xi_panel_set_rect(int x, int y, int w, int h, float scale)
{
	(void)x, (void)y, (void)w, (void)h, (void)scale;
}
void xi_panel_set_area(int x, int y, int w, int h)
{
	(void)x, (void)y, (void)w, (void)h;
}
void xi_panel_touch(int kind, float x, float y)
{
	(void)kind, (void)x, (void)y;
}
int xi_panel_pages(void)
{
	return 0;
}
int xi_panel_expanded(void)
{
	return 0;
}
void xi_panel_expand(int on)
{
	(void)on;
}
