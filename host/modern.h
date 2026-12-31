/*
 * Config > Advanced (modern.c). Adds pages to the game's own Config menu:
 * Display, Graphics, Lighting, Atmosphere, Interface and Addons. The game's
 * menu code draws and runs them (window, cursor, sounds, open and close
 * effects). They switch this port's additions: the back ends' scene effects,
 * draw distance, frame rate, interface shape and nameplates. They also show or
 * hide items of the game's own menus, at once or when the menu next opens.
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#include "guest.h"

typedef struct ModernSetup {
	const char *
		game; /* the game folder as the game sees it: menu DAT source */
	const char *
		data_dir; /* modern.cfg's folder: frame rate, UI shape, menus */
	uint32_t *fps_divisor; /* host64's: 1 is 60 fps, 2 is 30 */
	int fps_given,
		ui_aspect_given; /* from the command line: cfg won't override */
	const char *
		settings_reg; /* Config > Display's regs (0001-0004, 0037/38) */
	int *nameplate_fix; /* host64's: 1 keeps overhead names 4:3, 0 game's */
	float *nameplate_sx,
		*nameplate_sy; /* nameplate width and height scale */
	int nameplates_given; /* --nameplates or --nameplate-scale were given */
	void (*fps_chosen)(
		void); /* host64's: player picked a rate, even the shown one */
	uint32_t *fps_limit; /* host64's: fps cap at divisor 0; 0 is no cap */
} ModernSetup;

/* Reads modern.cfg. The command line wins over it. */
void modern_init(const ModernSetup *setup);
/*
 * Config > Interface > Font Textures, as modern.cfg in data_dir (NULL: the
 * default folder) has it. The sign-in screen needs it before modern_init.
 */
int modern_font_textures(const char *data_dir);
/*
 * Called from the Present hook on the game's thread. Adds the items and pages
 * to the game's menus once its menu data is loaded, and again if it reloads.
 */
void modern_frame(void);
#ifdef FFXI_WII

/* FFXI_PS2: the PS2 client's limits as the defaults (on unless 0). */
int xi_ps2_limits(void);
/*
 * FFXI_WII_CHARCAP: host64.c's character cap. 0 off (Config 60 as the
 * profile sets it), 1 the pager's pressure, 2 the PS2's rule on the Data
 * heap. 1 with FFXI_PS2 on, and 0 in builds without the hook.
 */
int xi_chars_cap_mode(void);
/*
 * levers.inc's Config levers, on the game's thread. xi_config_get returns
 * the game's value of Config id, or -1 before there is a Config.
 * xi_config_lever sets it as the Config menu would and has the PS2 profile
 * hold it (v < 0 lets go and puts the character's own value back). It
 * returns 0 when done, -1 when not yet (set at the next zone-in), -2 when
 * refused. xi_config_want returns the value the profile holds id at, or -1.
 */
int xi_config_get(int id);
int xi_config_lever(int id, int v);
int xi_config_want(int id);
#endif

/*
 * The window has a new size (in the browser: the page was resized). menu_w and
 * menu_h are the menus' size for it, or 0 for the window's size over the UI
 * scale. Applied between frames, as when Config > Display picks a size.
 */
void modern_window_size(int w, int h, int menu_w, int menu_h);
/* The interface's size, in its own pixels. */
void modern_menu_size(int *w, int *h);
/* The UI Scale the player picked, from data_dir's modern.cfg. 0 if none. */
float modern_saved_ui_scale(const char *data_dir);

/*
 * Config > Interface > Addons: back buffer pixels per addon pixel. Addons draw
 * in their own pixels and are told the screen size in them (the back buffer's
 * size over this). The overlay scales them up as it draws. Separate from the
 * game's UI Scale. 1 unless the player chose another.
 */
float modern_addon_scale(void);

/*
 * Config > Addons: native mods and the addon host's installed addons, one
 * row each (host/mod_list.c). Every call is on the game's thread.
 */
typedef struct ModernAddons {
	int (*scan)(void); /* reads the folders again; returns the count */
	const char *(*name)(int i); /* sorted by name, ignoring case */
	const char *(*kind)(int i); /* "xi", "Ashita", "Windower" */
	int (*is_new)(int i); /* installed since the page last closed */
	int (*get)(int i); /* on, or asked to be */
	void (*set)(
		int i,
		int on); /* loads or unloads on the next frame, and remembers it */
	void (*seen)(void); /* the page closed: clears every is_new */
	/* NULL, or 1 if i has a settings window, and opens it */
	int (*settings)(int i);
	void (*open_settings)(int i);
} ModernAddons;

/*
 * Call before the menus are added (the first modern_frame). If ops is NULL or
 * this is never called, there is no Addons page.
 */
void modern_set_addons(const ModernAddons *ops);

/*
 * Opens Config > Gamepad at the next frame, over whatever is up. For the touch
 * controls' Pad. Any thread. Does nothing before the game's menus are in (the
 * sign-in screen).
 */
void modern_open_gamepad(void);
int modern_gamepad_open(void); /* nonzero while it is up */
/*
 * Config > Shadows (58) as the player set it. The host holds the game's
 * value at Off while the sun's shadows draw; a set while held is kept for
 * when it lets go. -1 before there is a Config. Game thread.
 */
int modern_shadows(void);
void modern_set_shadows(int v);

/*
 * Tests' hold on Config's rows (/menu). modern_menu_set sets the first row
 * with that key as the menu would, then saves; 0 if no row has it.
 * modern_menu_dump logs every row's shown choice and value.
 */
int modern_menu_set(const char *key, float v);
void modern_menu_dump(void);

/*
 * The Gamepad window: Config > Gamepad's rows in the overlay
 * (host/addons/gui.cpp). F12 opens it on a client without Config > Advanced
 * (the 2009 one). Game thread only.
 */
int modern_pad_window(void); /* nonzero while it is up */
void modern_pad_window_set(int open);
void modern_pad_window_frame(void); /* each frame it is up, before drawing */
/*
 * Row i, from 0. Returns its label, or NULL past the last row. kind is 0 for a
 * heading, 1 for a game function (its button), 2 for a stick axis (the
 * controller's own, host/padmap.c), 3 for the reset (modern_pad_set does it).
 * help gets the row's help line.
 */
const char *modern_pad_row(int i, int *kind, const char **help);
int modern_pad_choices(int i);
const char *modern_pad_choice(int i, int c);
int modern_pad_get(int i);
void modern_pad_set(int i, int choice); /* written and applied at once */
void modern_pad_record(
	int i); /* the next button or stick push becomes row i; -1 stops */
int modern_pad_recording(void); /* the row being recorded, or -1 */
const char *modern_pad_device(void); /* the controller's name, NULL with none */

/*
 * Config > Advanced's pages for a screen that draws them itself (the touch
 * menu, host/mods/settings.cpp), in the Advanced list's order. Game thread.
 * No pages until the menus are in.
 */
enum ModernRowKind {
	MODERN_ROW_HEAD, /* names the rows under it */
	MODERN_ROW_SWITCH, /* value 0 or 1 */
	MODERN_ROW_CHOICE, /* value: one of opts, -1 for none */
	MODERN_ROW_RANGE, /* value 0..n, text the setting */
	MODERN_ROW_STEP, /* text the value; steps back and on */
	MODERN_ROW_BUTTON, /* one thing to do */
};

struct ModernRow {
	enum ModernRowKind kind;
	const char *label, *help;
	int value, n;
	const char *const *opts;
	char text[20];
};

int modern_pages(void);
const char *modern_page_title(int p, const char **help);
/* Bracket a page's time on screen. Closing it saves. */
void modern_page_show(int p);
void modern_page_done(int p);
void modern_page_frame(int p);
/* Row i of page p. Returns 0 past the last. */
int modern_page_row(int p, int i, struct ModernRow *out);
/*
 * Sets a switch or a choice to v, steps a range or a step row by v (-1 or 1),
 * or presses a button. A step row of the Gamepad page takes 0: it records
 * the next button pressed. Returns 1 if it opened a mod's own window.
 */
int modern_page_set(int p, int i, int v);

/* The game's Config setter, wrapped to follow its volumes (modern.c). */
extern GuestFn rt_wrap_config_set;
extern const GuestFn rt_orig_config_set;
/* Full UI, phase 0 (modern.c): off at every start; modern_fullui_set(1 on, 2 on with the interface on
 * the picture too, 0 off) while the game runs (the chat command /fullui), or FFXI_FULLUI on a desktop.
 * Off: none of the below does anything. */
int modern_fullui(void);
int modern_fullui_set(int mode);
int modern_pregame(
	void); /* (r17r) before a character is loaded: the classic layer put away, a Back button only */
/* (12-11h) a game menu session's switch (host/fu_session.h). (hot-flap) the transition, drawn on top of the state: Full UI's
 * floating layer (gui.cpp panel_render) and the Touch Controller's strip (the strip's draw) each scaled about its own
 * centre and faded (1, 1 at rest); modern_fullui_busy: a transition running (taps wait); modern_fullui_transition:
 * Customize > Transition, 0 zoom 1 fade 2 none (set < 0 asks), kept in Documents/transition.txt;
 * modern_fullui_session: the Touch Controller is up for the session (not the player's choice: not saved) */
void modern_fullui_look(float *scale, float *alpha);
void modern_strip_look(float *scale, float *alpha);
int modern_fullui_busy(void);
int modern_fullui_transition(int set);
int modern_fullui_session(void);
int modern_fullui_away(
	void); /* (r17o) Full UI put aside before the game: the mode it comes back in (0: not away) */
void modern_fullui_toggle(
	void); /* (round 12) the Utility pop-up's switch: on <-> off at the game's next frame */
int modern_fullui_left(
	void); /* (hot-host) Full UI turned off after being on this session (Touch Controller from Touch) */
void modern_ui_mode_want(
	int m); /* (hot-host) a mode (fu_mode.h FU_MODE_*) as the three-finger sheet's, at the game's next frame */
/* The game's window in front: its item at (x, y) - the menus' pixels - or the nearest gets the cursor
 * and Enter is pressed; the item, 0 if none. On the game's thread. */
int modern_fullui_tap(int x, int y);
/* The party list out of sight until 2 s after the last call. Game's thread. */
void modern_fullui_hide_party(void);
int modern_fullui_party_hidden(void);
/* The game's open windows (layout name, frame x0 y0 x1 y1 in the menus' pixels, 1 for the one in front)
 * to fn; how many. Game's thread. */
int modern_fullui_windows(void (*fn)(void *ctx, const char *name,
				     const int rect[4], int front),
			  void *ctx);
/* The band (any thread): its place in its surface's pixels (the phone's screen; the Mac's bands'
 * window), its pixels a point, and whether it is up. A finger on it (kind 1 down, 0 moved, 2 up): 1 if
 * it is Full UI's (then not the band's). modern_fullui_showing: something is shown over the band now -
 * modern_fullui_view says what, in the band's points, for gui.cpp to draw (the items' lettering is drawn
 * over it after, cut from the game's menus: gfx_set_band_crops). Nothing shown: the band as it is. */
enum { MODERN_FU_TILES = 1, MODERN_FU_TALK = 2, MODERN_FU_WHOLE = 3 };
#define MODERN_FU_NT 40 /* tiles at most */
typedef struct ModernFuView {
	int kind; /* 0 none; tiles (a window's items); talk (an NPC's lines); whole (a window as it is) */
	float w, h,
		top; /* the band's size, points; Full UI's from top down (the strip above it stays) */
	float ox,
		oy; /* floating (modern_fullui_float): where the band is in the panel, points; else 0 */
	int floating;
	int alert; /* tiles: a short choice in the floating layout (an alert card: no Back, a title) */
	char title[240]; /* alert: the game's question ("" none known) */
	int n, cursor; /* tiles; the one under the game's cursor (-1) */
	float tile[MODERN_FU_NT][4]; /* x, y, w, h */
	char label[MODERN_FU_NT]
		  [40]; /* tiles: the item's fixed caption in the system font ("" its lettering cut instead) */
	float win[4]; /* whole: where the window is */
	int nbtn; /* buttons: Back; whole: - + OK Back */
	float btn[4][4];
	char btn_label[4][8];
	int btn_key[4];
	char talk_who[64]; /* talk: who speaks ("" not known) */
	char talk[1200]; /* talk: what they say */
} ModernFuView;
void modern_fullui_band(int x, int y, int w, int h, float scale, int shown);
int modern_fullui_touch(int kind, float px, float py);
int modern_fullui_showing(void);
void modern_fullui_top(float pt);
/* the band's height Full UI's window needs (points, its strip's included; 0 none): touch.c raises the
 * portrait band to it, up to modern_fullui_room; gui.cpp says what a talk card's text needs */
int modern_fullui_need(void);
int modern_fullui_need_kind(void);
void modern_fullui_front(
	char *name, size_t ncap, char *page,
	size_t pcap); /* (round 9) the window in front's short name; the page that replaced it (once) */
int modern_fullui_shown_kind(void);
int modern_fullui_classic(
	int op); /* (round 10) 0 ask, 1 show the window in front, 2 sheet mode on, 3 off: whether the sheet is up in its place */
void modern_fullui_pop_xy(float *x, float *y);
	/* (round 8) the floating popover's left, top (points; 0 none) */ /* (round 8) the kind actually shown now (0: nothing yet / none) */
int modern_fullui_need_n(void);
/* (r17f) the window in front's items for Full UI's generic list; choose one (cursor + Enter) */
/* (fullui-map) the area map for xi.ui.map_image (host/fu_mapdat.h): the page's ask (Ashita X, Y, Z of the player);
 * where that is on the game's map table (1 and its entry and the zone's floor count, 0 none / not yet); a floor's
 * picture as 512 x 512 RGBA (1 done) */
struct FuMapEntry;
void modern_fullui_map_ask(float x, float y, float z, int n, const int *ids,
			   const float *pts,
			   int every_ms); /* pts: n x (X, Y, Z) */
int modern_fullui_map_floor_of(int id);
int modern_fullui_map_where(struct FuMapEntry *e, int *floors);
int modern_fullui_map_pixels(int zone, int sub, uint8_t *rgba);
int modern_fullui_map_off(
	void); /* (hardening) 1: the floor lookup faulted this session (the page gives way to /map) */
/* (fullui-config) the game's Config for the Config page (host/fu_config.h): its snapshot (a FuCfgSnap; 0 none: Full UI
 * off or off after a fault), an ask queued for the safe point (NULL) or why not, whether a fault turned it off */
int modern_fullui_config_snapshot(void *out, size_t cap);
size_t modern_fullui_config_size(void);
const char *modern_fullui_config_ask(int kind, int id, int32_t v);
int modern_fullui_config_off(void);
/* (fullui-model) xi.ui.model: the window in front read back from the game's drawing (1; 2 no window; 0 Full UI off) */
/* (r17g) the compose bar's purpose (fu_type.h FU_PURPOSE_CHAT / FIELD / LINE) and a field's text handed back after Send */
void modern_fullui_compose_purpose_set(int p);
int modern_fullui_compose_purpose(void);
void modern_fullui_compose_give(const char *t);
int modern_fullui_compose_take(char *out, size_t n);
/* (fullui-tray) a field's bar as it is typed: host64.c posts its text each frame (up 0: no field's bar up), Lua reads it
 * (xi.ui.compose_text) for the search's live results; _close asks the bar away (xi.ui.compose_close: a search that ran) */
void modern_fullui_compose_live_set(const char *t, int up);
int modern_fullui_compose_live(char *out, size_t n);
void modern_fullui_compose_close(void);
int modern_fullui_compose_close_take(void);
/* (typing lane) the bar's chip label and placeholder for a field (xi.ui.compose_purpose's 2nd and 3rd); _look returns a
 * serial that changes with every set */
void modern_fullui_compose_look_set(const char *label, const char *hint);
int modern_fullui_compose_look(char *label, size_t ln, char *hint, size_t hn);
/* (typing lane) xi.ui.offer_item's driver (fu_offer.h): which 1 trade / 2 post, the home window's empty slot item, the
 * item's row in the game's list, how many of how many held; NULL started or why not. _state: FU_OFFER_* and its note */
const char *modern_fullui_offer(int which, int slot_item, int row, int count,
				int held);
int modern_fullui_offer_state(char *note, size_t n);
/* (r17g) a tap on a row of a game window shown as it is (bound to that window) and where the menus' layer is on the picture */
int modern_fullui_row_tap(const char *short_name, int item, int cursor_only);
int modern_fullui_menu_map(float m[8], int *mw, int *mh);
int modern_fullui_model(void *ctx, char *name, size_t ncap, int *n, int *cursor,
			void (*item)(void *ctx, int it, const int rect[4],
				     const char *text, int src,
				     const char *drawn, int grey, int cursor),
			void (*word)(void *ctx, int x, int y, const char *s,
				     uint32_t colour));
void modern_fullui_model_record(int on);
int modern_fullui_event_loose(
	void); /* (r17n) the event menu in front was named through a loose row */
int modern_fullui_event_menu(
	char *title, size_t tcap, int *entry, int *first, int *title_row,
	int *cursor_opt, int *nopt,
	void (*opt)(void *ctx, int i, const char *text, int known), void *ctx,
	uint32_t *win); /* (fullui-choices) xi.ui.event_menu */
int modern_fullui_items(void (*fn)(void *ctx, int item, const char *cap,
				   const int rect[4], int cursor,
				   const char *help, int on),
			void *ctx, char *name, size_t ncap, int *kind,
			int *pager, char *q, size_t qcap);
const char *modern_fullui_pick(
	int item,
	const char *
		short_name); /* (r17g) NULL queued, else why not: the front window's own items only */
void modern_fullui_claim(
	const char *
		short_name); /* (r17f) Full UI draws this window itself: hide it */
int modern_fullui_need_w(
	void); /* tiles: the popover's width its captions need, points (0: not known) */
void modern_fullui_game_menu(
	void); /* (round 10) the game's own action menu (Enter), ours not in its place for 3 s */
void modern_fullui_press(int dik);
	/* Enter (0x1c) or Escape (0x01), as the pad presses them */ /* tiles: how many items (a short choice, 3 or fewer: an alert card) */
/* the layout while Full UI is on: floating (1, the default: the picture down to the pad, elements over
 * it) or the band (0); modern_fullui_floating: 1 only while Full UI is on and floating */
void modern_fullui_layout_set(int floating);
int modern_fullui_floating(
	void); /* the kind of window the need is for (MODERN_FU_*), 0 none */
/* Full UI's floating layout (touch.c): the band is a popover / card over the picture, not the band */
void modern_fullui_float(int on);
/* the pad's look while Full UI is on: iOS's native look (1, the default, round 6) or the crystal / job art (0, /fullui pad art);
 * modern_fullui_pad_ios: 1 only while Full UI is on and the look is iOS's */
void modern_fullui_pad_set(int ios);
int modern_fullui_pad_ios(void);
void modern_fullui_room(float pt);
void modern_fullui_talk_h(float pt);
/* Full UI's addon: the chat line opened and the keyboard up, as the pad's Type (any thread; touch.c takes
 * it), and a game menu opened by its layout's short name (game's thread). */
void modern_fullui_type(void);
int modern_fullui_type_take(void);
int modern_fullui_game_draws(void);
void modern_fullui_bubble(
	int on); /* (showcase) the NPC talk as the speech bubble (1, default) or the story card (0) */
int modern_fullui_bubble_on(void);
/* (toggles) the game's own HUD windows drawn while the rest is Full UI's (Lua: xi.panel.game_parts): 1 the chat logs,
 * 2 the party list (not moved away), 32 the talk window; 0 (the default) draws exactly as before */
void modern_fullui_game_parts(int mask);
int modern_fullui_frame_rate(
	int divisor); /* (12-11f) 2 = 30 fps, 1 = 60, 0 asks: the divisor in effect */
int modern_fullui_game_parts_on(void);
const char *modern_fullui_handback(
	void); /* (r17n) why the window in front was left to the game ("" not) */
void modern_fullui_menu_card(
	const char *
		short_name); /* (r17o) xi.ui.menu_card(name): this NPC event menu may be Full UI's card */
void modern_fullui_pass(const char *short_name);
	/* (r17f2) xi.ui.game_draws(name): left to the game */ /* (r17f2) the window in front drawn by the game (no row Full UI can name) */
/* (r17f3) xi.ui.hold(name, seconds): NULL if held (or released, seconds 0), else why not */
const char *modern_fullui_hold(const char *name, double seconds);
void modern_fullui_hold_zone(
	void); /* a zone-in: every hold released (any thread) */
void modern_fullui_type_text(
	const char *t); /* (r17f1c) the compose bar's opening text */
void modern_fullui_type_text_take(char *out, size_t n);
void modern_fullui_confirm_arm(
	int on); /* (round 9) Confirm-on-mob: armed by the addon; taken by touch.c; hit read by the addon */
int modern_fullui_confirm_take(void);
int modern_fullui_confirm_hit(void);
void modern_fullui_keyboard(
	void); /* (round 9) iOS's keyboard up for the open chat line (no key pressed) */
int modern_fullui_keyboard_take(void);
int modern_fullui_own(
	const char *
		name); /* (fullui-driver) a window the menu driver reached: the game's own, not replaced */
int modern_fullui_game_shown(
	char *name,
	size_t n); /* (fullui-driver) 0 none, 1 its rows lifted, 3 the game's window as it is */
int modern_fullui_menu_open(const char *name, int own);
	/* (r17g) queued to the host's frame; own: the game's window as it is, not replaced */ /* the band's strip (gui.cpp): Full UI's view starts under it */
int modern_fullui_view(ModernFuView *v);
void modern_fullui_back(void);
/* A line on its way to the chat log (hooks.c): an NPC's kept for the talk window. Game's thread. */
void modern_fullui_text(int mode, const char *s);
/* The newest NPC line kept: who (may be "") and what they say; 0 none. */
int modern_fullui_talk(char *who, size_t wcap, char *say, size_t cap);

/* The menu manager's window in front, from the Present hook (the game's thread), Full UI on or off:
 * its layout's name (16 characters and a 0), its cursor's item and item count; 0 none (host/autologin.c). */
int modern_front_window(char name[17], int *cursor, int *count);
/* That window's cursor to item (1..count), as a tap moves it; 1 if it is there. */
int modern_front_cursor(int item);
