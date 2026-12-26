/* ios_native.h - (round 17, step 2) Full UI's native pieces (ios_native.m): iOS's own search fields, menus,
 * alerts, collection views (grids and lists with native reorder) and panel chrome, hosted over the game view.
 *
 * The game's thread (Lua, lua_xi.c's xi.ui.nat*) sends specs as text; UIKit's thread builds or updates the views.
 * The views take their own touches; what they report comes back through a mailbox Lua empties once a frame.
 * Every piece has a Layout switch in Full UI that falls back to the drawn version (and /fullui safe draws all).
 *
 * A spec is lines of tab-separated fields (no tab or newline inside a field; Lua strips them):
 *   frame  W H                                   the layer's size (points are scaled by the root view's / this)
 *   search id x y w h placeholder text focus     kept while sent each frame (3 frames unsent: hidden)
 *   menu   id x y w h title                      one shot, then lines:  i title symbol flags   (d destructive,
 *                                                x disabled, c checked, - a separator before it)
 *   alert  id style title message                one shot (style alert | sheet), then:  a title kind (default |
 *                                                cancel | destructive)
 *   list   id x y w h layout cell reorder ver    kept while sent; layout grid | page | list | inset; cell: the grid's
 *                                                pitch in points; reorder 1: native drag to reorder; ver: rebuilt only
 *                                                when it changes, then:  s key title  (a section)  and
 *                                                r key title subtitle trailing image flags  (image: file:<absolute path> | img:<key> | sf:<symbol>; flags d dim, c checked, o round)
 *                                                and  m rowkey i title symbol flags  (that row's context menu)
 *   live   id rowkey trailing flags              a row's changing parts (a recast) without a rebuild
 *   panel  id x y w h title hole_x hole_y hole_w hole_h buttons
 *                                                the chrome of a side panel or drawer: iOS's material, its title,
 *                                                SF Symbol buttons (pin, xmark), a pan to close; the hole is the
 *                                                drawn page's (clear, touches pass through to the game view)
 *   record id title sub image body badges        (r17f) one shot: an item's own record (a sheet), then
 *                                                a i title symbol flags reason confirm  (x disabled: its reason shown;
 *                                                d destructive; k asks 'confirm' first; - a new group)
 *   bar    id x y w h title                      (r17f) kept: a bottom toolbar, then  b i title symbol flags
 *   list layout rows: compact rows (cell = the row height), r's subtitle = badges 'E,Rare,Ex,Aug', flags s (selecting)
 *                c (picked); image item:<id> (bytes Lua sent through ios_native_image, opaque black keyed out)
 *   hide   id                                    away now
 * Events (one a line, id\tkind\tvalue...):  text, submit, focus, cancel (search); pick, dismiss (menu, alert);
 *   select, hold, menu (rowkey, item), order (section, keys comma separated) (list); button (name), drag (dx dy),
 *   close (panel). */
#pragma once
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

void ios_native_send(const char *spec); /* the game's thread */
int ios_native_poll(
	char *out,
	size_t n); /* the game's thread: events since the last poll, 0 if none */
void ios_native_image(const char *key, const void *bytes,
		      size_t n); /* an image Lua has as bytes (a BMP icon) */
/* iOS's settings Full UI follows: reduce motion, reduce transparency, bold text, Dynamic Type's scale for 17 pt */
void ios_native_env(int *reduce_motion, int *reduce_transparency, int *bold,
		    float *type_scale);
int ios_native_up(
	void); /* how many native pieces are up (the previews' checks) */

/* (modes) the host's own: the mode sheet (cur 0 touch, 1 pad, 2 game), the controller offer, a one-button note; the
 * answers (ios_native_mode_pick): 0..2 a mode, 10 Game mode from the offer, -1 none. Lua never sees these. */
void ios_native_mode_sheet(int cur);
void ios_native_mode_offer(const char *pad);
void ios_native_note(const char *title, const char *message);
int ios_native_mode_pick(void);
void ios_native_status_bar_hide(int hide); /* (pill) iOS's status bar hidden (1) or as SDL shows it (0) */
void ios_native_status_bar(
	float out[4]); /* x y w h in the layer's points; 0s when hidden or unknown */

#ifdef __cplusplus
}
#endif
