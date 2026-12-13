/* The addon host's interface to host64 (host/addons/). See docs/addons.md. */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AddonsSetup {
	const char *
		data_dir; /* where ashita/, windower/ and xi/ live (created if missing) */
	const char *game_dir; /* the game's install folder on the host */
	const char *const *
		dat_overlays; /* DAT overlay folders, first wins (resources read through them) */
	unsigned ndat_overlays;
	/*
	 * host64's frame rate. fps_field returns where the game keeps its
	 * divisor, 0 if not known. fps_request takes the divisor an addon
	 * asks for this session, or -1 for the player's own. Ashita's fps
	 * addon asks by writing that field, Windower by "//config"
	 * FrameRateDivisor. Both are NULL when there is no frame rate to
	 * change (the harness).
	 */
	uint32_t (*fps_field)(void);
	void (*fps_request)(int divisor);
} AddonsSetup;

/*
 * Call before the game starts. Installs the wraps (command line, chat log,
 * packets) and the input and overlay hooks. Nothing runs until the first
 * frame.
 */
void addons_init(const AddonsSetup *s);
/* Every frame, from the D3D8 Present hook (game thread, guest lock held). */
void addons_frame(void);
/*
 * Call when the game is ending (/shutdown, the window closing). Runs every
 * addon's unload, once.
 */
void addons_shutdown(void);
/*
 * The installed addons for Config > Addons (modern.c), where the player
 * switches them on and off.
 */
const struct ModernAddons *addons_menu(void);
/*
 * --addon-harness. Runs a script of addon loads, commands, packets and
 * frames with the game's image mapped but the game not started: no window,
 * no GPU. Chat lines go to stdout. Returns the exit code.
 */
int addons_harness(const char *script);

/*
 * Packet access for host code outside the addon host (host/cexi.c,
 * host64.c). Works only while the addon host is on.
 *
 * A tap sees each packet the game receives, header included, before the
 * game and the addons do. Up to four taps run in the order set. Setting a
 * tap installs the packet hooks.
 *
 * send queues a packet for the server with the next buffer the game sends.
 */
void addons_packet_tap(void (*tap)(const uint8_t *p, size_t n));
void addons_packet_send(const uint8_t *p, size_t n);

/* The touch panel (host/touch.c, iOS portrait): the band for addons' pages between the game and the
 * pad, in the drawable's pixels (w 0: none) and its pixels per panel unit; a finger in it (kind 0
 * moved, 1 down, 2 up; the drawable's pixels); how many pages addons have added (0: no band). */
void xi_panel_set_rect(int x, int y, int w, int h, float scale);
/* The whole of the panel (the band and the pad, the drawable's pixels; w 0 none): the picture behind both
 * (assets/crystal/panel_bg) is laid over it, so the band draws its part of it (gui.cpp) */
void xi_panel_set_area(int x, int y, int w, int h);
void xi_panel_touch(int kind, float x, float y);
/* (fullui-map) a two-finger pinch on a page that asks for one: the page's ask (xi.ui.pinch(true) in the last 0.25 s),
 * and the pinch's state for it (on, the fingers' spread over their spread when the second landed) */
int xi_panel_pinch_wanted(void);
void xi_panel_pinch_set(int on, float ratio);
int xi_panel_pages(void);
/* An addon's full view: the band over the game too, down to the pad (xi.panel.expand). */
int xi_panel_expanded(void);
void xi_panel_expand(int on);
/* The Trusts view (the band is the trustsets addon's "Trusts" page alone): touch.c's Trusts button */
void xi_panel_trusts_toggle(void);
int xi_panel_trusts(void);
/* The pad's utility row (portrait): four slots an addon fills (xi.panel.utility) and the taps on them
 * (kind 1 tap, 2 hold; slot 0 kind 3 the pop-up's Mount), queued for the addon to poll */
void xi_panel_util_set(int i, const char *label, float cd, int lit, int warn,
		       int used);
int xi_panel_util_get(int i, char *label, int n, float *cd, int *lit,
		      int *warn);
void xi_panel_util_event(int slot, int kind);
int xi_panel_util_pop(int *slot, int *kind);
void xi_panel_util_run_set(
	int owned, int lit); /* Run taken by an addon (lit while it runs) */
void xi_panel_set_land(
	int on); /* landscape: the band a small panel (xi.panel.landscape) */
int xi_panel_land(void);
void xi_panel_set_fan(int on); /* landscape layout B: the fans (xi.panel.fan) */
int xi_panel_fan(void);
void xi_panel_set_strip(
	int on); /* (strip) Touch Controller turned: the band in the foot's strip (xi.panel.land_strip) */
int xi_panel_strip(void);
/* Full UI's floating layout (touch.c): the panel a see-through layer over the picture; a finger at x, y
 * (the surface's pixels) on one of its elements (xi.panel.hits, the floating page) */
void xi_panel_set_float(int on);
int xi_panel_float(void);
int xi_panel_hit(float x, float y);
void xi_panel_set_safe_top(
	float pt); /* (round 8) the safe area's top, points (0 none) */
float xi_panel_safe_top(void);
void xi_panel_set_avoid(
	int i, float x, float y, float w,
	float h); /* (round 10) landscape: the pad's parts (points) */
int xi_panel_avoid(int i, float *r);
void xi_panel_drawer_set(
	int on, int open); /* (round 14) the drawer model: -1 keeps either */
int xi_panel_drawer_get(int *on,
			int *open); /* its generation (up at each change) */
void xi_panel_set_drawer_up(
	int up, float x, float y, float w,
	float h); /* touch.c: the model up, the drawer's rect (points; w 0 shut) */
int xi_panel_drawer_up(float *r);
void xi_panel_drawer_beat(void); /* the addon drew a frame (xi.panel.drawer) */
int xi_addon_stopped(
	const char *
		name); /* (r17g) the addon faulted in native code and is stopped */
int xi_addon_revive(
	const char *
		name); /* (r17g) load it again (at most once a minute); 1 asked */
int xi_guarded(
	void (*fn)(void *ctx),
	void *ctx); /* (fullui-map) fn under the crash guard: 1 it faulted */
int xi_guard_real(
	void); /* (heal) 1: xi_guarded really guards (0: addons_none.c) */
int xi_addon_gave_up(
	const char *
		name); /* (heal) the watchdog left a watched addon down (3 restarts in 10 minutes) */
int xi_addon_watch_retry(
	const char *
		name); /* (heal) the player asked for it again: the count emptied, started if down */
int xi_panel_drawer_beats(void);
void xi_panel_set_readout_card(
	int on); /* (round 8) the readout draws its own iOS card */
void xi_panel_set_band_h(
	int h); /* portrait: the band's height in the panel (pixels; 0 the whole panel) */
void xi_panel_set_readout(
	int x, int y, int w,
	int h); /* portrait: the readout box in the panel (pixels), 0 none */
int xi_panel_util_run_get(int *lit); /* taken, and lit */

#ifdef __cplusplus
}
#endif
