/*
 * The addon host's entry points (host/addons/addons.h) for builds without
 * LuaJIT: the browser, the Switch and the Wii. No Lua addon loads and
 * Config > Addons has no page. The services (host/svc) still run: game
 * state, DATs, chat and packets. The browser gets its own addons (HTML and
 * JS over the canvas).
 */
#include <stdint.h>
#include <string.h>

#include "addons/addons.h"
#include "build.h" /* (patch day) FFXI_FU_CHAT_STATE: the chat line's state, this build's */
#ifdef FFXI_FU_CHAT_STATE
#define FU_CHAT_STATE FFXI_FU_CHAT_STATE
#else
#define FU_CHAT_STATE 0u
#endif
#include "addons/d3d_ffi.h"
#include "mods/mods.h"
#include "mods/padset.h"

#ifdef FFXI_WII
#include <stdlib.h>

#include "build.h"
#include "gwin.h"
#include "host_wii.h"
#include "../runtime/portable/winapi/input.h"
#include "mmu_wii.h"
#include "runtime.h"
#include "zone_time.h"
#include "svc/packets.h"

#pragma weak xi_mmu_lend /* the PC test build has no pager */

/*
 * Test aids for runs with nobody at the controls. FFXI_AUTO_LOBBY=1
 * presses Enter every 2 s until the first zone-in. FFXI_PACKET_LOG=1 logs
 * each packet received and FFXI_FRAME_LOG=<n> every n-th frame.
 */
static int g_zoned; /* a zone-in (0x00A) seen */
/*
 * The last zone-in's time (ms, the low 32 bits: the Wii has no 64-bit
 * atomics), or 0 from a zone-out (0x00B) on.
 */
static uint32_t g_zone_in_ms;
static uint32_t g_zone; /* its number */

/* Each packet received (svc/packets.h). */
static void packet_seen(const uint8_t *p, size_t len)
{
	static int log = -1;
	uint16_t id = (uint16_t)((p[0] | p[1] << 8) & 0x1FF);

	if (log < 0) {
		const char *e = getenv("FFXI_PACKET_LOG");

		log = e && *e && *e != '0';
	}
	/* the first zone: every driver has its memory by now */
	if (id == 0x00a && xi_mmu_lend)
		xi_mmu_lend(1, XI_MMU_LEND_MAX);
	if (xi_zone_time_on && (id == 0x00a || id == 0x00b))
		xi_zone_time_packet(id, p, len, rt_monotonic_ns() / 1000000ull);
	if (log)
		rt_log("[packets] in 0x%03X %u bytes\n", id, (unsigned int)len);
	if (id == 0x00A && len > 0x32)
		__atomic_store_n(&g_zone, (uint32_t)(p[0x30] | p[0x31] << 8),
				 __ATOMIC_RELAXED);
	if (id == 0x00A || id == 0x00B)
		__atomic_store_n(&g_zone_in_ms,
				 id == 0x00A ? (uint32_t)(rt_monotonic_ns() /
							  1000000ull) |
						       1u :
					       0u,
				 __ATOMIC_RELAXED);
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
	const char *zone = getenv("FFXI_WII_PROFILE_ZONE");
	const char *only = getenv("FFXI_WII_ZONE_ONLY");

	(void)s;
	xi_zone_sample_only = only ? atoi(only) : 0;
	xi_zone_time_on = (e && !strcmp(e, "1")) || (zone && atoi(zone) > 0) ||
			  xi_zone_sample_only > 0;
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

/*
 * FFXI_AUTO_WALK=1: 20 s after each zone-in, walk forward for 6 s, then
 * turn for 2 s while walking, over and over, until the zone-out. It keeps
 * the view and the characters near the player changing, as play does, for
 * tests that measure loads and memory while moving. No key is held while a
 * zone loads. The keys are the default numpad 8 (forward) and numpad 6
 * (turn right).
 */
static void auto_walk(void)
{
	enum {
		FORWARD = 0x48,
		TURN = 0x4D,
		SETTLE_MS = 20000,
		WALK_MS = 6000,
		CYCLE_MS = 8000
	};
	static int on = -1, walking, turning;
	uint32_t in, t;

	if (on < 0) {
		const char *e = getenv("FFXI_AUTO_WALK");

		on = e && *e && *e != '0';
		if (on)
			rt_log("[recomp] auto walk: on (FFXI_AUTO_WALK)\n");
	}
	if (!on)
		return;
	in = __atomic_load_n(&g_zone_in_ms, __ATOMIC_RELAXED);
	t = (uint32_t)(rt_monotonic_ns() / 1000000ull);
	if (!in || t - in < SETTLE_MS) {
		if (walking)
			input_inject_key(FORWARD, 0);
		if (turning)
			input_inject_key(TURN, 0);
		walking = turning = 0;
		return;
	}
	t = (t - in - SETTLE_MS) % CYCLE_MS;
	if (!walking) {
		input_inject_key(FORWARD, 1);
		walking = 1;
	}
	if ((t >= WALK_MS) != turning) {
		turning = !turning;
		input_inject_key(TURN, turning);
	}
}

/*
 * FFXI_AUTO_KEYS=200:15:18,205:20:22 holds keys by themselves, for tests that
 * need the camera moved: each is a DirectInput key code and the seconds after
 * a zone-in between which it is held (200 and 208 tilt the camera, 203 and
 * 205 turn it).
 */
static void auto_keys(void)
{
	static struct AutoKey {
		uint8_t key, held;
		uint32_t from, to;
	} keys[16];
	static int n = -1;
	uint32_t in, t;

	if (n < 0) {
		const char *e = getenv("FFXI_AUTO_KEYS");
		unsigned int key, from, to;

		n = 0;
		while (e && n < 16 &&
		       sscanf(e, "%u:%u:%u", &key, &from, &to) == 3) {
			keys[n++] = (struct AutoKey){ (uint8_t)key, 0,
						      from * 1000, to * 1000 };
			e = strchr(e, ',');
			e = e ? e + 1 : NULL;
		}
	}
	in = __atomic_load_n(&g_zone_in_ms, __ATOMIC_RELAXED);
	t = (uint32_t)(rt_monotonic_ns() / 1000000ull) - in;
	for (int i = 0; i < n; i++) {
		int down = in && t >= keys[i].from && t < keys[i].to;

		if (down == keys[i].held)
			continue;
		input_inject_key(keys[i].key, down);
		keys[i].held = (uint8_t)down;
	}
}

#include "auto_route.h"

void addons_frame(void)
{
	const uint32_t in = __atomic_load_n(&g_zone_in_ms, __ATOMIC_RELAXED);
	const uint32_t zone = __atomic_load_n(&g_zone, __ATOMIC_RELAXED);

	__atomic_add_fetch(&xi_addons_frames, 1, __ATOMIC_RELAXED);
	frame_log();
	auto_lobby();
	auto_walk();
	auto_keys();
	auto_route(zone, in);
	auto_map_dump(zone, in);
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
/*
 * host/svc/draw.c draws through the addon host's Direct3D overlay. With no
 * overlay, its draws do nothing and its textures cannot be made.
 */
void xi_gui_d3d_layer(int layer)
{
	(void)layer;
}
void xi_gui_d3d_triangles(uint32_t tex, const XiD3DVert *v, uint32_t n,
			  int blend, int src, int dst)
{
	(void)tex;
	(void)v;
	(void)n;
	(void)blend;
	(void)src;
	(void)dst;
}
int xi_gui_d3d_text(const char *family, float size, int bold, int italic,
		    const char *utf8, size_t len, float x, float y,
		    uint32_t argb, float *w, float *h, int draw)
{
	(void)family;
	(void)size;
	(void)bold;
	(void)italic;
	(void)utf8;
	(void)len;
	(void)x;
	(void)y;
	(void)argb;
	(void)draw;
	if (w)
		*w = 0;
	if (h)
		*h = 0;
	return 0;
}
int xi_gui_d3d_texture_new(uint32_t id, int w, int h)
{
	(void)id;
	(void)w;
	(void)h;
	return 0;
}
void xi_gui_d3d_texture_upload(uint32_t id, const uint8_t *bgra, int x, int y,
			       int w, int h, int pitch)
{
	(void)id;
	(void)bgra;
	(void)x;
	(void)y;
	(void)w;
	(void)h;
	(void)pitch;
}
void xi_gui_d3d_texture_free(uint32_t id)
{
	(void)id;
}
uint8_t *xi_image_decode(const uint8_t *p, size_t n, XiImageInfo *info)
{
	(void)p;
	(void)n;
	(void)info;
	return NULL;
}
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

/* No mods without the addon host (host/mods). */
int mods_count(void)
{
	return 0;
}

const struct mod *mods_at(int i)
{
	(void)i;
	return NULL;
}

int mods_blocks(int block)
{
	(void)block;
	return 0;
}

int mods_pointer(int id, int phase, float x, float y)
{
	(void)id;
	(void)phase;
	(void)x;
	(void)y;
	return 0;
}

int mods_pointer_held(int id)
{
	(void)id;
	return 0;
}

int mods_sheet_up(void)
{
	return 0;
}

int mods_escape(void)
{
	return 0;
}

void addons_set_cfg(const char *path)
{
	(void)path;
}

void padset_get(struct padset *out)
{
	memset(out, 0, sizeof(*out));
}

void padset_label(const struct padset *s, int i, char *out, size_t n)
{
	(void)s;
	(void)i;
	if (n)
		out[0] = 0;
}

int padset_shown(const struct padset *s, int i)
{
	(void)s;
	(void)i;
	return 0;
}

void padpage_show(void)
{
}
