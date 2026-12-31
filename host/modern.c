/*
 * Config > Advanced and its pages. See modern.h.
 *
 * How the game's menus work (FFXiMain 2026-09-03):
 * - Menus are layouts from the menu DAT (English: ROM/119/51.DAT, Japanese:
 *   ROM/91/15.DAT, chunk type 0x30). The menu manager (0x10621838) opens them
 *   by name.
 * - A static menu table (0x103722d8) names each menu's handler: name, a
 *   pointer to the global that holds the handler, flags.
 * - What a menu shows is sprites (chunk type 0x31 sheets: quads of the game's
 *   textures). A Config page is one panel sprite (background, title strip,
 *   bullets, captions in the menu font's glyphs) plus a sprite per button. The
 *   page's handler draws the rest each frame (the red underline under the
 *   current choice, a slider's fill).
 * - The game draws and animates the window, moves the pointing hand, plays
 *   the sounds and closes it on cancel.
 *
 * We build ours the same way, with no change to the game's code:
 * - Our own sprite sheet, "menu    modernps", cut from the game's textures:
 *   panels, captions, buttons, the Config list's label, underlines and slider
 *   fills. Registered with the game's sheets.
 * - The Config list's layout, rebuilt from the DAT with our Advanced item
 *   after its last. It replaces the original, which is renamed out of the
 *   way. Advanced opens a list of the pages, drawn like the game's Config
 *   lists (Window's).
 * - Each page's layout: buttons and sliders over its panel.
 * - The menu table has no free entry. But it has one the game never finds
 *   (the second of two "conf1win" entries) and room for one more in its end
 *   marker. Each becomes ours, pointing at a global of our own. The pages
 *   share one, renamed for each page as it opens (open_page). The Advanced
 *   list takes the other.
 * - A page's handler is a Config page (the game's base class, ctor
 *   0x10196980) whose vtable points at shims here. The Config list's handler
 *   gets a copy of its vtable whose select slot comes here first. To add a
 *   page, add a row to PAGES.
 *
 * Config > Menus hides items of the game's own menus the same way. The combat
 * menu's action lists lose Trust, and Magic's, Status's and Abilities' layouts
 * are rebuilt with the hidden items empty.
 *
 * Everything is checked before anything is written. On another build the menus
 * are left alone.
 */
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <SDL3/SDL.h>

#include "build.h"
#include "cachedir.h"
#include "prefpath.h"
#include "../runtime/portable/gamecore/gamecore_config.h"
#include "../runtime/portable/winapi/d3d8.h"
#include "../runtime/portable/winapi/dsound.h"
#include "ui/datui.h"
#include "frame.h"
#include "frametrace.h"
#include "../runtime/portable/gfx.h"
#if FFXI_MODERN && !defined(FFXI_WII)
#include "gil_input.h"
#endif
#include "../runtime/portable/gfx/gfx_queue.h" /* -DGFX_QUEUE: the calls go through the render queue */
#include "gthread.h"
#include "gwin.h"
#include "../runtime/portable/winapi/input.h"
#include "../runtime/portable/winapi/k32.h"
#include "fullui_layout.h"
#include "fullui_text.h"
#include "fullui_choices.h"
#include "fullui_sysmsg.h" /* (r17n) a system message's own words, or the window handed back */
int xi_game_login_status(
	void); /* addons/game.c: 2 in the world, 1 zoning, 0 not logged in (the title / lobby) */
#include "svc/res.h"
#include "fu_guard.h"
#include "fu_mapdat.h"
#include "fu_offer.h" /* (typing lane) xi.ui.offer_item's driver */
#include "fu_config.h" /* (fullui-config) the game's Config, read and set as its Config menu does */
#include "fu_mode.h" /* (modes) the three ways to play: the host's half */
int xi_addon_stopped(const char *name); /* (addons/addons.h) */
int xi_addon_revive(const char *name);
int xi_addon_gave_up(
	const char *name); /* (heal) the addon host's watchdog left it down */
int xi_addon_watch_retry(
	const char *name); /* (heal) the player asked for it again */
int xi_guard_real(
	void); /* (heal) 1: xi_guarded really guards (0: addons_none, no guard) */
void xi_chat_write(int mode, const char *text);
#include "modern.h"
#include "addons/host.h"
#ifdef FFXI_MOBILE
#include "display_fit.h"
#endif
#include "pad_buttons.h"
#include "padmap.h"
#include "plat.h"
#include "savefile.h"
#include "../runtime/portable/winapi/thunk.h"
#include "../runtime/portable/winapi/user32.h"
#include "vfs.h"

/*
 * The game. Addresses come from the build (recomp/meta/builds.json "modern",
 * generated/build.h). Comments give 2026-09-03's. A build missing any has
 * FFXI_MODERN 0, and then nothing here calls the game.
 */
enum {
	MGR = FFXI_MODERN_MGR, /* 0x10621838 the menu manager */
	LAYOUT_FIND =
		FFXI_MODERN_LAYOUT_FIND, /* 0x1015e030 thiscall mgr (const char name[16]): the layout, or 0 */
	LAYOUT_ADD =
		FFXI_MODERN_LAYOUT_ADD, /* 0x1015df80 thiscall mgr (const void** payload): parses and registers it */
	SHEETS = FFXI_MODERN_SHEETS, /* 0x104e1bf8 the sprite sheets */
	SHEET_ADD =
		FFXI_MODERN_SHEET_ADD, /* 0x10120290 thiscall SHEETS (const void** payload) */
	SHEET_FIND =
		FFXI_MODERN_SHEET_FIND, /* 0x10120450 thiscall SHEETS (const char name[16]): the sheet; [sheet] its sprites */
	MENU_OPEN =
		FFXI_MODERN_MENU_OPEN, /* 0x1015e350 thiscall mgr (const char* name, bool, bool) */
	PAGE_CTOR =
		FFXI_MODERN_PAGE_CTOR, /* 0x10196980 thiscall: a Config page */
	PAGE_VTBL = FFXI_MODERN_PAGE_VTBL, /* 0x10336a38 */
	PAGE_MARK =
		FFXI_MODERN_PAGE_MARK, /* 0x10196a20 thiscall page (v, a, b): sprite +0x14 at item (v ? b : a), +0x25, +4 */
	PAGE_FILL =
		FFXI_MODERN_PAGE_FILL, /* 0x10196b10 thiscall page (item, float, colour): sprite +0x1c across item, scaled */
	CONFIG_INST =
		FFXI_MODERN_CONFIG_INST, /* 0x10662718 the global holding the Config list's handler */
	CONFIG_VTBL = FFXI_MODERN_CONFIG_VTBL, /* 0x10337798 */
	WINDOW_PART =
		FFXI_MODERN_WINDOW_PART, /* 0x101181d0 thiscall window (short item): its part */
	LOBBY_INST =
		FFXI_MODERN_LOBBY_INST, /* 0x10662784 the global holding the lobby's Config window's handler */
	LOBBY_VTBL = FFXI_MODERN_LOBBY_VTBL, /* 0x10337140 */
	LOBBY_INPUT = FFXI_MODERN_LOBBY_INPUT, /* 0x1019ddd0 its slot 6 */
	LOBBY_HELP =
		FFXI_MODERN_LOBBY_HELP, /* 0x10669078 the global holding the lobby's help line ("lobyhelp"): +0x2c its text's index */
	/* the display as the game keeps it, read from the registry once at its start */
	DISP_WIN_W =
		FFXI_MODERN_DISP_WIN_W, /* 0x10456a58 0001: the window's (back buffer's) width */
	DISP_WIN_H = FFXI_MODERN_DISP_WIN_H, /* 0x10456c08 0002 */
	DISP_MODE =
		FFXI_MODERN_DISP_MODE, /* 0x10456a7c 0034: the window mode */
	DISP_GFX =
		FFXI_MODERN_DISP_GFX, /* 0x1045666c the global holding its graphics object: +0x15c/+0x160 the back
                                            * buffer's size, +0x98 a stack of viewports (24 bytes each, depth at
                                            * +0x158), the screen's first; +0x1e0 the menu target (0: none) */
	DISP_VIEWPORT =
		FFXI_MODERN_DISP_VIEWPORT, /* 0x10009d20 thiscall gfx (): the top viewport the whole back buffer, set */
	DISP_SCENE =
		FFXI_MODERN_DISP_SCENE, /* 0x104568fc the global holding its scene: +0x10/+0x12 (16 bits) the back
                                            * buffer's size, +0x14/+0x16 the menus' */
	DISP_DEVICE =
		FFXI_MODERN_DISP_DEVICE, /* 0x103d3cbc the global holding its device: +0xc/+0x10 the present
                                            * parameters' size, +0x28 windowed */
	DISP_MENU_W =
		FFXI_MODERN_DISP_MENU_W, /* 0x10456ac8 0037: the menus' width */
	DISP_MENU_H = FFXI_MODERN_DISP_MENU_H, /* 0x10456a90 0038 */
	DISP_RT =
		FFXI_MODERN_DISP_RT, /* 0x1000a6e0 thiscall gfx (w, h, void** out, usage, pool): a render-target
                                            * texture, as the menu target is made at its start */
	DISP_DEPTH =
		FFXI_MODERN_DISP_DEPTH, /* 0x1000ad70 thiscall gfx (w, h): a depth surface */
	WIN_SETPOS =
		FFXI_MODERN_WIN_SETPOS, /* 0x10119110 thiscall window (x, y): moved there, its parts with it,
                                            * its handler told (OnMove) */
	LOG_INST =
		FFXI_MODERN_LOG_INST, /* 0x1062193c the global holding the chat log's handler ("logwindo") */
	LOG2_INST =
		FFXI_MODERN_LOG2_INST, /* 0x10621940 ... the second log's ("logwin2") */
	LOG_FIT =
		FFXI_MODERN_LOG_FIT, /* 0x10162d90 thiscall log handler (): its window to its width */
	CONFIG_GET =
		FFXI_MODERN_CONFIG_GET, /* 0x10193850 cdecl (id): a setting of the game's Config */
	CONFIG_SET =
		FFXI_MODERN_CONFIG_SET, /* 0x10193830 cdecl (id, value): changed as the Config menu does, its
                                            * callbacks run; 1 if it changed */
	HELP_INST =
		FFXI_MODERN_HELP_INST, /* 0x105781f8 the global holding the help line's handler ("helpwind") */
	HELP_SETRECT =
		FFXI_MODERN_WIN_SETRECT, /* 0x1011a5a0 thiscall window (x, y, w, h, 1, 0, 0): its frame there, at once */
	SPRITE_DRAW =
		FFXI_MODERN_SPRITE_DRAW, /* 0x1011fb60 thiscall sprite (x, y, colour, 0, 0): drawn there (PAGE_MARK's) */
	WINDOW_RECT =
		FFXI_MODERN_WINDOW_RECT, /* 0x10118900 thiscall window (short rect[4], item, 1, 1): where its item is,
                                            * x and y first, in the coordinates SPRITE_DRAW takes */
	WINDOW_CURSOR =
		FFXI_MODERN_WINDOW_CURSOR, /* 0x10118db0 thiscall window (item, hand): the cursor to the item; the
                                                * window's +0x4c (16 bits) the item it is on */
	WINDOW_HELP =
		FFXI_MODERN_WINDOW_HELP, /* 0x101186a0 thiscall window: the help line made the cursor's item's (its
                                            * part's +0x4c, else its layout's text), if it is the window in front.
                                            * The game runs it as the cursor moves */
	WINDOW_SCROLL =
		FFXI_MODERN_WINDOW_SCROLL, /* 0x10118530 thiscall window (total, shown): its scroll bar (made if it
                                                * has none) at its right edge, for a list of total entries showing
                                                * shown at a time; the window's +0x88 the bar, +0x14 in it the first
                                                * entry shown. The game draws it with the window (the Effects page's) */
	VTBL_SLOTS = 17,
	CONFIG_ITEMS = 13, /* the Config list's own */
	CONFIG_GAMEPAD = 13, /* its Gamepad, the last */
	CONFIG_OURS = 1, /* ours after them: Advanced */
	EV_DOWN = 1,
	EV_UP = 2,
	EV_RIGHT = 3,
	EV_LEFT = 4,
	EV_SELECT =
		5, /* a menu's input events (OnInput); the game's own sliders go up on 3 */
	EV_WHEEL_UP = 22,
	EV_WHEEL_DOWN =
		23, /* a step of the mouse wheel over the window (the game's Effects page
                                           * scrolls on them) */
};

/*
 * The first bytes of WINDOW_HELP and WINDOW_SCROLL in 2025-11-12 (WINDOW_HELP's
 * holds MGR: mov ecx, MGR). The 2025-12-26 and 2026-09-03 addresses are
 * 2025-11-12's shifted the same way as the window functions round them (+0x10,
 * +0x410), not read from those builds. setup() checks the bytes. If they don't
 * match, the help line waits for the cursor to move and the Addons page draws
 * its own scroll bar.
 */
static const uint8_t WINDOW_HELP_KNOWN[] = { 0x53, 0x55, 0x56, 0x8b,
					     0xe9, 0x57, 0xb9 };
static const uint8_t WINDOW_SCROLL_KNOWN[] = { 0x56, 0x8b, 0xf1, 0x8b, 0x86,
					       0x88, 0x00, 0x00, 0x00, 0x85,
					       0xc0, 0x75, 0x14, 0x6a, 0x2c };
static int g_help_ok, g_scroll_ok; /* their bytes are as known (setup) */

static const char CONFIG_NAME[] = "menu    configwi",
		  SHEET_NAME[] = "menu    modernps",
		  RENAMED[] = "menu    configw_";

/* What the pages set */

enum {
	TOGGLE, /* ON / OFF */
	CHOICE, /* one button per option */
	SLIDER, /* Min to Max */
	LIST, /* one of a List: a slider, with the value's words after Max */
	PICK, /* one of a List in a box; left/right step it, select steps on */
	HEADER, /* no setting: names the group of rows under it */
};

typedef struct Row {
	const char *label;
	const char *key; /* a settings file key; "@..." is host64's */
	int kind;
	int nopt;
	const char *opt[7];
	float val[7];
	float lo, hi; /* a slider's range */
	const char *help;
} Row;

/* The game's items the Menus page can hide, one bit each in g_hide. */
enum {
	HIDE_TRUST, /* the combat menu's and Magic's */
	HIDE_MAGIC_GEOMANCY,
	HIDE_OLD_MAGIC_TRUST, /* older files: Magic only; read as HIDE_TRUST */
	HIDE_MASTER_LEVELS,
	HIDE_UNITY,
	HIDE_JOB_POINTS,
	HIDE_ALTER_EGO,
	HIDE_MOUNTS, /* Abilities' Mount, the combat menu's and the main menu's */
	NHIDE,
};

static ModernSetup g_setup;
static char g_data_dir[1024], g_game[1024];
static struct savefile g_cfg_file; /* modern.cfg */
static float g_ui_aspect;
static unsigned g_hide;
static float g_addon_px =
	1.0f; /* Addon Scale: back buffer pixels an addon's pixel */
static void hide_apply(void);
static int g_own_shadows =
	-1; /* the player's Config > Shadows while host64 holds it at Off (game_shadows_follow) */
static int g_fx_touched, g_host_touched;
/*
 * Config's sound effect and music volumes (ids 9 and 10, 0..100) for every
 * character, from modern.cfg (effects_volume, music_volume). -1: each
 * character keeps its own (volume_follow).
 */
static int g_volume[2] = { -1, -1 };
/*
 * UI Scale as the player picked it (modern.cfg's ui_scale), 0 before any pick.
 * A phone's interface is refitted to its screen at every start (display_fit.c),
 * which uses this instead of its own.
 */
static float g_ui_scale;
static void save(void);
static char g_fx_keys[64][24]; /* changed scene settings, to write */
static int g_nfx_keys;

/*
 * Config > Addons: one row per installed addon (host/addons/manage.c),
 * ADDON_VIS at a time, starting at g_addon_top.
 *
 * It scrolls like the inventory. Up from the top row or down from the bottom
 * one moves the list under the cursor, wrapping past the end. The mouse wheel
 * moves it a row per step, like the game's Effects page.
 *
 * The rows are fixed. Names, kinds and the list's place are drawn each frame
 * (addons_draw), one sprite per glyph, so an addon installed while the game
 * runs shows the next time the page opens.
 *
 * The page's height follows the list's length up to ADDON_VIS rows. There is a
 * layout for each count, "menu addonw01" to "menu addonw10", and the page's
 * menu table entry is renamed to the one that fits as it opens.
 */
enum {
	ADDON_VIS = 10,
};
#define ADDON_HELP                                                    \
	"ON loads it now and each time the game starts. OFF unloads " \
	"it. Settings opens a mod's own window."
/* The row's third button, on mods with settings alone (addon_settings). */
#define ADDON_SETTINGS 2
#define ADDON_ROW                             \
	{ .key = "@addon",                    \
	  .kind = TOGGLE,                     \
	  .nopt = 3,                          \
	  .opt = { "ON", "OFF", "Settings" }, \
	  .val = { 1, 0, -1 },                \
	  .help = ADDON_HELP,                 \
	  .label = "" }
static const Row ADDON_ROWS[ADDON_VIS] = { ADDON_ROW, ADDON_ROW, ADDON_ROW,
					   ADDON_ROW, ADDON_ROW, ADDON_ROW,
					   ADDON_ROW, ADDON_ROW, ADDON_ROW,
					   ADDON_ROW };
static const ModernAddons *g_addons;
static int g_addon_n, g_addon_top, g_addon_cursor;
static uint32_t
	g_addon_bar; /* the window whose scroll bar is the game's (WINDOW_SCROLL), or 0 */

void modern_set_addons(const ModernAddons *ops)
{
	g_addons = ops;
}

/*
 * The display: the game's own settings (settings.reg), read when it starts. The
 * window size is 0001 x 0002, the background's 0003 x 0004 (square), the menus'
 * 0037 x 0038. The menus' size is the window's over the UI scale, in the
 * interface's shape if it has one. Written to the settings file as they change.
 * The game takes them at its next start.
 */
enum {
	MAX_LIST = 48,
};

typedef struct List {
	const char *key;
	int n;
	char text[MAX_LIST][16];
	int w[MAX_LIST], h[MAX_LIST]; /* @res: a size */
	float v[MAX_LIST]; /* @menu: a scale */
	int spr[MAX_LIST]; /* its value's sprite (list_sprites) */
} List;

static List g_res = { "@res" }, g_scale = { "@menu" };
static char g_settings_reg[1100];
static int g_win_w, g_win_h, g_bg, g_menu_w, g_menu_h,
	g_mode; /* as the settings file has them; g_mode 0034 */
static int
	g_display_live; /* the window's mode or size changed: display_apply, between frames */
/*
 * The window size the compositor keeps when it differs from the one chosen (a
 * tiling compositor, or one that refused it: user32_resize_hook). For this run
 * only. 0 when it matches.
 */
static int g_now_w, g_now_h;

/*
 * The gamepad: the game's own button map (registry padsin000), as
 * FFXiPadConfig.exe sets it.
 *
 * It holds 32 numbers, one per function, in the order the game reads them
 * (10005130). The game's default and older files have 27, the rest none. Each
 * is the button that does the function. Under XInput: 0 B, 1 X, 2 Y, 3 A, 4
 * right, 5 left, 6 up, 7 down, 8 LB, 9 LT, 10 L stick, 11 RB, 12 RT, 13 R
 * stick, 14 Start, 15 Back (the table at 10329810), -1 none. Sticks are 32 lX,
 * 33 lY, 35 lRx, 36 lRy (negated: up or left).
 *
 * Config > Gamepad has a row per function ("@pad<n>": function n), each a list
 * of the buttons. Giving a button to one function gives its old one to the
 * function that had it (host/pad_buttons.h). Changes are written at once and
 * the game is told (its window message 0x800b rereads the pad values, as the
 * tool's save does), so no restart is needed.
 */
static const char PAD_KEY
	[] = "HKEY_LOCAL_MACHINE\\SOFTWARE\\PlayOnlineUS\\SquareEnix\\FinalFantasyXI",
 PAD_MODE_DEFAULT[] = "1,1,0,0,0,1"; /* padmode000, as ffxi.reg has it */
enum {
	PAD_RELOAD =
		0x800b, /* to window proc 10016870: reread the pad's registry */
};
static const struct {
	const char *name;
	int code;
} PAD_BUTTONS[] = {
	{ "None", -1 },	     { "A", 3 },	   { "B", 0 },
	{ "X", 1 },	     { "Y", 2 },	   { "LB", 8 },
	{ "RB", 11 },	     { "LT", 9 },	   { "RT", 12 },
	{ "L Stick", 10 },   { "R Stick", 13 },	   { "Start", 14 },
	{ "Back", 15 },	     { "D-Pad Up", 6 },	   { "D-Pad Down", 7 },
	{ "D-Pad Left", 5 }, { "D-Pad Right", 4 },
};
enum {
	PAD_NBUTTONS = sizeof PAD_BUTTONS / sizeof PAD_BUTTONS[0],
};
static List g_pad = { "@pad" };
/*
 * Config > Gamepad's Sticks: which of the controller's own axes each stick axis
 * is (host/padmap.c). "@pmap<n>" is padmap's control n.
 */
static List g_pmap_axis = { "@pmapa" };
static List g_reset = { "@reset" };
static int pmap_ctl(const char *key)
{
	return !strncmp(key, "@pmap", 5) ? atoi(key + 5) : -1;
}

/* The map as the registry has it, or the game's default if it has none. */
static void pad_read(int v[PAD_FUNCS])
{
	char s[256];

	pad_map_read(v, reg_get_string(PAD_KEY, "padsin000", s, sizeof(s)) ?
				s :
				PAD_DEFAULT);
}

/*
 * The button function f has: its index in PAD_BUTTONS, or None for a stick's
 * direction.
 */
static int pad_get(int f)
{
	int v[PAD_FUNCS];
	pad_read(v);
	for (int i = 0; f >= 0 && f < PAD_FUNCS && i < PAD_NBUTTONS; ++i)
		if (PAD_BUTTONS[i].code == v[f])
			return i;
	return 0;
}

/* Saves the map and has the game read it. */
static void pad_write(const int v[PAD_FUNCS])
{
	char s[256];

	pad_map_write(v, s, sizeof(s));
	reg_set_string(PAD_KEY, "padsin000", s);
	/*
	 * The reload reads padmode000 first (10002840). With none, it sets the
	 * pad up with nothing and the gamepad is off. So a registry without it
	 * (no ffxi.reg loaded) gets the game's default, which keeps the pad on.
	 */
	char mode[64];
	if (!reg_get_string(PAD_KEY, "padmode000", mode, sizeof mode))
		reg_set_string(PAD_KEY, "padmode000", PAD_MODE_DEFAULT);
	reg_flush();
#if defined(FFXI_PAD_CONFIG) && defined(FFXI_PAD_RELOAD)
	/*
	 * A client whose window has no 0x800b (2009's): call its pad settings'
	 * own reader (the one its ctor runs) on the object holding them. From
	 * the game's thread, between its frames.
	 */
	uint32_t pad_config = rd32(FFXI_PAD_CONFIG);
	if (pad_config)
		guest_thiscall(FFXI_PAD_RELOAD, pad_config, 0, NULL);
#else
	uint32_t hwnd = d3d8_window();
	if (hwnd)
		user32_post(hwnd, PAD_RELOAD, 0, 0);
#endif
	fprintf(stderr, "[modern] gamepad: padsin000 %s\n", s);
}

static void pad_set(int f, int i)
{
	int v[PAD_FUNCS];

	if (f < 0 || f >= PAD_FUNCS || i < 0 || i >= PAD_NBUTTONS)
		return;
	pad_read(v);
	if (v[f] != PAD_BUTTONS[i].code &&
	    pad_map_assign(v, f, PAD_BUTTONS[i].code))
		pad_write(v);
}

/*
 * Left and right on a button's row. Each step starts from the map as it was
 * before the first one, so the buttons passed on the way stay where they were.
 */
static void pad_step(int f, int by)
{
	static int before[PAD_FUNCS], last[PAD_FUNCS], row = -1;
	int v[PAD_FUNCS], i = pad_get(f);

	pad_read(v);
	if (f != row || memcmp(v, last, sizeof(v)))
		memcpy(before, v, sizeof(v));
	row = f;
	for (int n = 0; n < PAD_NBUTTONS; ++n) {
		i = (i + by + PAD_NBUTTONS) % PAD_NBUTTONS;
		memcpy(v, before, sizeof(v));
		if (pad_map_assign(v, f, PAD_BUTTONS[i].code))
			break;
	}
	memcpy(last, v, sizeof(v));
	pad_write(v);
}

static void pad_reset(void)
{
	int v[PAD_FUNCS];

	pad_map_read(v, PAD_DEFAULT);
#ifdef FFXI_MOBILE
	v[25] = -1; /* the game's soft keyboard, off: host64.c */
#endif
	pad_write(v);
}

static List *list_of(const char *key)
{
	if (pmap_ctl(key) >= 0)
		return &g_pmap_axis;
	return !strcmp(key, "@res")	? &g_res :
	       !strcmp(key, "@reset")	? &g_reset :
	       !strcmp(key, "@menu")	? &g_scale :
	       !strncmp(key, "@pad", 4) ? &g_pad :
					  NULL;
}

/*
 * The menus' size for a window and a scale: w x h over the scale, as wide as
 * the interface's shape.
 */
static void menu_size(int ww, int wh, float scale, int *mw, int *mh)
{
	int h = (int)lroundf((float)wh / scale),
	    w = (int)lroundf((float)ww / scale);
	if (g_ui_aspect > 0.0f && (int)lroundf((float)h * g_ui_aspect) < w)
		w = (int)lroundf((float)h * g_ui_aspect);
	*mw = (w + 1) & ~1, *mh = (h + 1) & ~1;
}

/* The list entry nearest the settings file's value. */
static int list_at(const List *l)
{
	int best = 0;
	float bd = 1e30f;
	for (int i = 0; i < l->n; ++i) {
		float d = l == &g_res ? (float)(abs(l->w[i] - g_win_w) +
						abs(l->h[i] - g_win_h)) :
					fabsf(l->v[i] -
					      (g_menu_h > 0 ?
						       (float)g_win_h /
							       (float)g_menu_h :
						       1.0f));
		if (d < bd)
			bd = d, best = i;
	}
	return best;
}

/* The menus' current scale, as a step of its list. */
static float scale_now(void)
{
	return g_scale.n ? g_scale.v[list_at(&g_scale)] : 1.0f;
}

static void list_set(List *l, int i)
{
	if (i < 0 || i >= l->n)
		return;
	float scale = scale_now(); /* before the window changes it */
	if (l == &g_res)
		g_win_w = l->w[i], g_win_h = l->h[i];
	else {
		scale = l->v[i];
		g_ui_scale = scale, g_host_touched = 1;
#ifdef FFXI_MOBILE
		display_fit_scale(scale);
#endif
	}
	menu_size(g_win_w, g_win_h, scale, &g_menu_w, &g_menu_h);
}

/*
 * Graphics' Overall Quality: the scene renderer's settings at each level. The
 * older effects' lighting is off under it.
 * - Low: lit per vertex; no shadows, lamps, occlusion or post effects.
 * - Medium: lit per pixel into a float target, hard sun shadows (3 x 1536,
 *   no character layers), lamps with two shadowed, occlusion low,
 *   highlights, shafts and bloom.
 * - Max: everything at its highest, as in tools/replay/showcase-fx.txt.
 * - Classic: the game as it shipped. The original renderer, with every added
 *   effect off (CLASSIC_OFF too).
 * Any other mix is Custom.
 *
 * QUALITY_KEYS are compared to find the level. TUNING_KEYS are set by a level
 * but not compared: they have no row, and an older settings file may not
 * name them. quality_fill gives a matched level's tuning to the keys the file
 * leaves out.
 */
static const char *const QUALITY_KEYS[] = { "scene",
					    "scene_hdr",
					    "tonemap",
					    "scene_shadows",
					    "shadow_softness",
					    "shadow_soft_q",
					    "scene_shadow_size",
					    "scene_lamps",
					    "scene_lamp_shadows",
					    "scene_gi",
					    "scene_gi_q",
					    "scene_ao",
					    "scene_ao_q",
					    "scene_spec",
					    "post_shafts",
					    "post_bloom",
					    "post_dof",
					    "fog_modern",
					    "light",
					    "sun",
					    "ao",
					    "gi",
					    "shadow",
					    "rays",
					    "bloom" };
enum { NTUNING_KEYS = 7 };
static const char *const TUNING_KEYS[NTUNING_KEYS] = {
	"scene_shadow_cascades", "scene_shadow_band", "scene_shadow_roll",
	"scene_shadow_fine",	 "scene_ao_res",      "scene_gi_rate",
	"upscale_native"
};
enum {
	NQUALITY_KEYS = sizeof QUALITY_KEYS / sizeof QUALITY_KEYS[0],
	NQUALITY = 4,
	/* listed first in the menu, but kept after Max here */
	CLASSIC = 3,
	TUNING_ROLL = 2,
};
static const float QUALITY[NQUALITY][NQUALITY_KEYS] = {
	{ 1, 0, 0, 0, 0, 1, 2048, 0, 0, 0, 2, 0, 1,
	  0, 0, 0, 0, 0, 0, 0,	  0, 0, 0, 0, 0 }, /* Low */
	{ 2, 1, 1, 1, 1, 0, 1536, 1, 2, 0, 2, 1, 1,
	  1, 1, 1, 0, 1, 0, 0,	  0, 0, 0, 0, 0 }, /* Medium */
	{ 2, 1, 1, 1, 1, 2, 2048, 1, 4, 1, 2, 1, 2,
	  1, 1, 1, 1, 1, 0, 0,	  0, 0, 0, 0, 0 }, /* Max */
	{ 0, 0, 0, 0, 1, 2, 2048, 0, 4, 0, 2, 0, 1,
	  0, 0, 0, 0, 0, 0, 0,	  0, 0, 0, 0, 0 }, /* Classic */
};
static const float TUNING[NQUALITY][NTUNING_KEYS] = {
	{ 4, 1, 0, 0.004f, 2, 0, 0 }, /* Low */
	{ 3, 0, 3, 0.008f, 2, 0, 0 }, /* Medium */
	{ 4, 1, 3, 0.004f, 2, 0, 0 }, /* Max */
	{ 4, 1, 0, 0.004f, 2, 0, 0 }, /* Classic */
};

/*
 * Added effects outside the levels' keys. Classic turns them off, and the
 * other levels put back the ones that are on by default (gfx_fx.c).
 */
enum { NCLASSIC_OFF = 8 };
static const struct {
	const char *key;
	float on;
} CLASSIC_OFF[NCLASSIC_OFF] = {
	{ "sharpen", 0.3f },	     { "grade", 1.0f },	     { "aa", 1.0f },
	{ "water", 1.0f },	     { "fog_volume", 1.0f }, { "grass", 0.0f },
	{ "scene_lamp_glow", 0.0f }, { "upscale", 0.0f },
};

/* Medium as older builds saved it: 4 x 2048 maps, Low soft taps. */
static const float OLD_MEDIUM[NQUALITY_KEYS] = { 2, 1, 1, 1, 1, 1, 2048, 1, 2,
						 0, 2, 1, 1, 1, 1, 1,	 0, 1,
						 0, 0, 0, 0, 0, 0, 0 };

/* Roll 3 needs every cascade drawable in one frame; elsewhere roll 0. */
static float tuning(int q, int i)
{
	if (i == TUNING_ROLL && !gfx_shadow_multi)
		return 0.0f;
	return TUNING[q][i];
}

static int quality_is(const float *v)
{
	for (int i = 0; i < NQUALITY_KEYS; ++i)
		if (fabsf(gfx_fx_get(QUALITY_KEYS[i]) - v[i]) >
		    1e-3f * (v[i] > 1 ? v[i] : 1))
			return 0;
	return 1;
}

static int classic_off(void)
{
	for (int i = 0; i < NCLASSIC_OFF; ++i)
		if (gfx_fx_get(CLASSIC_OFF[i].key) != 0.0f)
			return 0;
	return 1;
}

/* The level the settings are at, or NQUALITY (Custom) for none. */
static int quality_now(void)
{
	for (int q = 0; q < NQUALITY; ++q)
		if (quality_is(QUALITY[q]) && (q != CLASSIC || classic_off()))
			return q;
	return NQUALITY;
}

static void fx_put(const char *key, float v);

/*
 * Once the renderer is up: a settings file at a level gets that level's
 * tuning for the keys it does not name. An older file's Medium takes
 * today's Medium. The file keeps its old values until the next save.
 */
static void quality_fill(void)
{
	int q = quality_now();

	if (q == NQUALITY && quality_is(OLD_MEDIUM)) {
		int was = g_fx_touched;

		q = 1;
		for (int i = 0; i < NQUALITY_KEYS; ++i)
			if (fabsf(gfx_fx_get(QUALITY_KEYS[i]) - QUALITY[q][i]) >
			    1e-3f)
				fx_put(QUALITY_KEYS[i], QUALITY[q][i]);
		g_fx_touched = was;
		fprintf(stderr,
			"[modern] Overall Quality: an older Medium, set to today's\n");
	}
	if (q == NQUALITY)
		return;
	for (int i = 0; i < NTUNING_KEYS; ++i)
		gfx_fx_default(TUNING_KEYS[i], tuning(q, i));
}

static float get(const Row *r)
{
	if (pmap_ctl(r->key) >= 0)
		return (float)padmap_get(pmap_ctl(r->key));
	if (!strncmp(r->key, "@pad", 4))
		return (float)pad_get(atoi(r->key + 4));
	const List *l = list_of(r->key);

	if (l == &g_reset)
		return 0.0f;
	if (l)
		return (float)list_at(l);
	if (!strcmp(r->key, "@mode"))
		return (float)g_mode;
	if (!strcmp(r->key,
		    "@fps")) /* 2 is 30 fps, 1 is 60, else the cap; 0 none */
	{
		uint32_t d = g_setup.fps_divisor ? *g_setup.fps_divisor : 1u;
		uint32_t n = g_setup.fps_limit ? *g_setup.fps_limit : 0u;
		/* a cap of 60 (--fps-limit 60) shows as the 60 choice */
		return d ? (float)d : n == 60u ? 1.0f : (float)n;
	}
	if (!strcmp(r->key, "@ui"))
		return g_ui_aspect;
	if (!strcmp(r->key, "@quality"))
		return (float)quality_now();
	if (!strcmp(r->key,
		    "@renderer")) /* old Per Vertex (1) shows as Deferred */
		return gfx_fx_get("scene") >= 0.5f ? 2.0f : 0.0f;
	if (!strcmp(r->key, "@nameplates"))
		return g_setup.nameplate_fix ? (float)*g_setup.nameplate_fix :
					       1.0f;
	if (!strcmp(r->key, "@nameplate_size"))
		return g_setup.nameplate_sy ? *g_setup.nameplate_sy : 1.0f;
	if (!strncmp(r->key, "@hide", 5))
		return g_hide >> atoi(r->key + 5) & 1 ? 0.0f : 1.0f;
	if (!strcmp(r->key, "@addon_scale"))
		return g_addon_px;
	if (!strcmp(r->key, "@cmd_ctrl"))
		return (float)user32_cmd_as_ctrl();
	if (!strcmp(r->key, "@hires_glyphs"))
		return (float)d3d8_hires_glyphs();
	if (!strcmp(r->key, "@vector_icons"))
		return (float)d3d8_vector_icons();
	if (!strcmp(r->key, "@font_textures"))
		return (float)d3d8_font_textures();
	if (!strcmp(r->key, "@addon"))
		return g_addons && g_addon_top + (r - ADDON_ROWS) < g_addon_n ?
			       (float)g_addons->get(g_addon_top +
						    (int)(r - ADDON_ROWS)) :
			       0.0f;
	return gfx_fx_get(r->key);
}

static void save_display(void);

/* Sets a scene setting and keeps it to write to the settings file (save_fx). */
static void fx_put(const char *key, float v)
{
	gfx_fx_set(key, v);
	int known = 0;
	for (int i = 0; i < g_nfx_keys; ++i)
		known |= !strcmp(g_fx_keys[i], key);
	if (!known && g_nfx_keys < 64)
		SDL_strlcpy(g_fx_keys[g_nfx_keys++], key, sizeof g_fx_keys[0]);
	g_fx_touched = 1;
}

static void set(const Row *r, float v)
{
	List *l = list_of(r->key);
	if (pmap_ctl(r->key) >=
	    0) /* the controller's mapping, applied and saved at once (padmap.c) */
		padmap_set(pmap_ctl(r->key), (int)v);
	else if (l == &g_pad)
		pad_set(atoi(r->key + 4), (int)v);
	else if (l == &g_reset)
		pad_reset();
	else if (l || !strcmp(r->key, "@mode")) {
		if (l)
			list_set(l, (int)v);
		else
			g_mode = (int)v;
		if (l || !strcmp(r->key, "@mode"))
			g_display_live = 1,
			g_now_w =
				0; /* at once (display_apply), the size chosen asked again */
		/*
		 * Written at once, so a window closed some other way (the
		 * lobby's) still keeps it.
		 */
		save_display();
		if (l ==
		    &g_scale) /* and the pick, which a phone keeps next start */
			save();
	} else if (!strcmp(r->key, "@fps")) {
		int divisor = v > 0.5f && v < 2.5f ? (int)v : 0;
		if (!divisor && !frame_supported())
			return; /* the world would run at the frame rate */
		if (g_setup.fps_divisor)
			*g_setup.fps_divisor = (uint32_t)divisor;
		if (g_setup.fps_limit)
			*g_setup.fps_limit = divisor ? 0u : (uint32_t)v;
		if (g_setup.fps_chosen)
			g_setup.fps_chosen();
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@ui")) {
		g_ui_aspect = v;
		user32_set_ui_aspect(v);
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@renderer")) {
		fx_put("scene", v);
	} else if (!strcmp(r->key, "@quality")) {
		if ((int)v < NQUALITY) { /* Custom: the settings as they are */
			for (int i = 0; i < NQUALITY_KEYS; ++i)
				fx_put(QUALITY_KEYS[i], QUALITY[(int)v][i]);
			for (int i = 0; i < NTUNING_KEYS; ++i)
				fx_put(TUNING_KEYS[i], tuning((int)v, i));
			for (int i = 0; i < NCLASSIC_OFF; ++i) {
				float on = (int)v == CLASSIC ?
						   0.0f :
						   CLASSIC_OFF[i].on;

				if ((int)v == CLASSIC || on)
					fx_put(CLASSIC_OFF[i].key, on);
			}
		}
	} else if (!strcmp(r->key, "@nameplates") ||
		   !strcmp(r->key, "@nameplate_size")) {
		if (r->key[10] == 's' && g_setup.nameplate_fix)
			*g_setup.nameplate_fix = v != 0.0f;
		else if (g_setup.nameplate_sx && g_setup.nameplate_sy)
			*g_setup.nameplate_sx = *g_setup.nameplate_sy = v;
		g_host_touched = 1;
	} else if (!strncmp(r->key, "@hide", 5)) {
		unsigned bit = 1u << atoi(r->key + 5);
		g_hide = v != 0.0f ? g_hide & ~bit : g_hide | bit;
		g_host_touched = 1;
		hide_apply();
	} else if (!strcmp(r->key, "@addon_scale")) {
		g_addon_px = v;
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@cmd_ctrl")) {
		user32_set_cmd_as_ctrl(v != 0.0f);
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@hires_glyphs")) {
		d3d8_set_hires_glyphs(v != 0.0f);
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@vector_icons")) {
		d3d8_set_vector_icons(v != 0.0f);
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@font_textures")) {
		d3d8_set_font_textures(v != 0.0f);
		g_host_touched = 1;
	} else if (!strcmp(r->key, "@addon")) {
		int i = g_addon_top + (int)(r - ADDON_ROWS);

		if (!g_addons || i >= g_addon_n)
			return;
		if (v < 0)
			g_addons->open_settings(i);
		else
			g_addons->set(i, v != 0.0f);
	} else
		fx_put(r->key, v);
}

/*
 * How many options a row offers. Frame Rate offers more than 60 only where this
 * build can run them (frame.c).
 */
static int options(const Row *r)
{
	return !strcmp(r->key, "@fps") && !frame_supported() ? 2 : r->nopt;
}

/* The option the setting is at, or -1 if none. */
static int option(const Row *r)
{
	float v = get(r);
	for (int i = 0, n = options(r); i < n; ++i)
		if (fabsf(v - r->val[i]) <=
		    1e-3f * (fabsf(r->val[i]) > 1 ? fabsf(r->val[i]) : 1))
			return i;
	return -1;
}

enum {
	SLIDER_STEPS = 20,
};

/*
 * A slider's place, 0 to 1. Below its range is 0 (draw distance's 0 means "as
 * the command line says").
 */
static float place(const Row *r)
{
	float t = (get(r) - r->lo) / (r->hi - r->lo);
	return t < 0 ? 0 : t > 1 ? 1 : t;
}

static void slide(const Row *r, int dir)
{
	float t = roundf(place(r) * SLIDER_STEPS) + (float)dir;
	t = t < 0 ? 0 : t > SLIDER_STEPS ? SLIDER_STEPS : t;
	set(r, r->lo + (r->hi - r->lo) * t / SLIDER_STEPS);
}

/*
 * The pages' rows, matching the tree in docs/options.md. A HEADER row names the
 * group under it. Android's renderer has no scene effects (its gfx_fx_get
 * returns 0), so rows set through them, effects and draw distances alike, are
 * hidden there, as are pages with nothing else.
 */
#define HEADER_ROW(s) { s, "", HEADER, 0, { 0 }, { 0 }, 0, 0, "" }

static const Row DISPLAY_ROWS[] = {
	HEADER_ROW("Window"),
	/*
	 * 0034: 1 is a window, 3 borderless over the whole screen, 0 full
	 * screen. 2 (a borderless window) reads as none.
	 */
	{ "Window Mode",
	  "@mode",
	  CHOICE,
	  3,
	  { "Windowed", "Borderless", "Full" },
	  { 1, 3, 0 },
	  0,
	  0,
	  "A window, borderless over the whole screen, or full screen." },
	{ "Resolution",
	  "@res",
	  LIST,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0,
	  "The window's size." },
	HEADER_ROW("Scaling"),
	{ "UI Scale",
	  "@menu",
	  LIST,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0,
	  "How large the menus and text are drawn." },
	{ "Interface Shape",
	  "@ui",
	  CHOICE,
	  3,
	  { "Full", "16:9", "4:3" },
	  { 0, 16.0f / 9.0f, 4.0f / 3.0f },
	  0,
	  0,
	  "Keeps the menus in a box of this shape on a wide screen." },
	{ "Render Scale",
	  "render_scale",
	  CHOICE,
	  5,
	  { "50%", "67%", "85%", "100%", "150%" },
	  { 0.5f, 0.67f, 0.85f, 1.0f, 1.5f },
	  0,
	  0,
#ifdef __APPLE__
	  "How many pixels the world is drawn with, against the window. Lower is faster. The menus stay sharp." },
#else
	  "How many pixels the world is drawn with, against the window. Lower is faster. The menus stay sharp. From the next start." },
#endif
	HEADER_ROW("Performance"),
	{ "Frame Rate",
	  "@fps",
	  CHOICE,
	  5,
	  { "30", "60", "120", "144", "Uncapped" },
	  { 2, 1, 120, 144, 0 },
	  0,
	  0,
	  "The game's frame rate in the world. Uncapped, where offered: as fast as the display shows frames. Menus before the game keep their 30 fps pace." },
#if !defined(FFXI_ANDROID_VULKAN)
	{ "FPS Counter",
	  "fps",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "The frame rate, in the screen's top left corner." },
#endif
};

#if !defined(FFXI_ANDROID_VULKAN)
static const Row GRAPHICS_ROWS[] = {
	HEADER_ROW("Quality"),
	{ "Overall Quality",
	  "@quality",
	  CHOICE,
	  5,
	  { "Classic", "Low", "Medium", "Max", "Custom" },
	  { CLASSIC, 0, 1, 2, NQUALITY },
	  0,
	  0,
	  "Sets the renderer, shadows, lighting and post effects. Classic is the game as it shipped, with nothing added. Low is lightest; Max has everything on. Custom: as you set them." },
	{ "Renderer",
	  "@renderer",
	  CHOICE,
	  2,
	  { "Original", "Deferred" },
	  { 0, 2 },
	  0,
	  0,
	  "How the world is drawn: the game's own draws, as it shipped, or the modern renderer, lit per pixel." },
	{ "Anti-Aliasing",
	  "aa",
	  CHOICE,
	  2,
	  { "Off", "FXAA" },
	  { 0, 1 },
	  0,
	  0,
	  "Smooths the world's jagged edges. Skipped while Temporal upscaling runs; it anti-aliases itself." },
	{ "Texture Filtering",
	  "aniso",
	  CHOICE,
	  4,
	  { "Off", "4x", "8x", "16x" },
	  { 1, 4, 8, 16 },
	  0,
	  0,
	  "Sharper ground and walls at an angle." },
	{ "Sharpening",
	  "sharpen",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "Crisper detail over the whole screen." },
	{ "PS2 Accuracy",
	  "fix_ps2",
	  TOGGLE,
	  2,
	  { "PS2", "PC" },
	  { 1, 0 },
	  0,
	  0,
	  "Draws what the PC version got wrong as the PS2 does: metal's shine, summons' halos, the Shadow Lord's break-up, Port Bastok's sea, menu buttons." },
	HEADER_ROW("Upscaling"),
#ifdef __APPLE__
	{ "Upscaling",
	  "upscale",
	  CHOICE,
	  3,
	  { "Off", "Spatial", "Temporal (beta)" },
	  { 0, 1, 2 },
	  0,
	  0,
	  "Draws the world at fewer pixels and fills in the rest with MetalFX. Works when Render Scale is under 100%. Temporal is sharper but new: thin posts can show dark specks." },
#elif defined(_WIN32)
	{ "Upscaling",
	  "upscale",
	  CHOICE,
	  3,
	  { "Off", "FSR 1", "FSR 4 / 3.1" },
	  { 0, 1, 2 },
	  0,
	  0,
	  "Draws the world at fewer pixels and makes it up to the window's. FSR 4 on a Radeon RX 6000 or later, FSR 3.1 on other GPUs. From the next start." },
#else
	{ "Upscaling",
	  "upscale",
	  CHOICE,
	  2,
	  { "Off", "FSR 1" },
	  { 0, 1 },
	  0,
	  0,
	  "Draws the world at fewer pixels and makes it up to the window's with FSR 1. From the next start." },
#endif
	{ "Upscale Sharpening",
	  "upscale_sharpen",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "Crisper detail after upscaling." },
	HEADER_ROW("Color"),
	{ "High Dynamic Range",
	  "scene_hdr",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Bright lights, highlights and glows keep their brightness past white, then roll off. Modern renderer." },
	{ "Tone Mapping",
	  "tonemap",
	  CHOICE,
	  3,
	  { "Neutral", "Soft", "Film" },
	  { 0, 1, 2 },
	  0,
	  0,
	  "How the brightest parts roll off to white, with High Dynamic Range." },
	{ "Exposure",
	  "exposure",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.5f,
	  2.0f,
	  "How bright the whole scene is, with High Dynamic Range." },
	{ "Color Grading",
	  "grade",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "Richer color and contrast." },
	{ "Saturation",
	  "sat",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.5f,
	  1.5f,
	  "How strong the colors are, with Color Grading." },
	{ "Contrast",
	  "contrast",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0.5f,
	  "Darker darks and brighter lights, with Color Grading." },
	HEADER_ROW("World Detail"),
	{ "Draw Distance",
	  "draw",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  1,
	  6,
	  "How far out the world is drawn." },
	{ "Character Distance",
	  "draw_entities",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  1,
	  4,
	  "How far out characters are drawn." },
};

static const Row SHADOWS_ROWS[] = {
	HEADER_ROW("Sun and Moon"),
	{ "Shadows",
	  "scene_shadows",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "How dark the sun's and moon's shadows are. Off at the left." },
	{ "Softness",
	  "shadow_softness",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  3.0f,
	  "Shadows sharp where things meet the ground and softer farther out. Off at the left: one even edge." },
	{ "Sun Size",
	  "sun_size",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.5f,
	  6.0f,
	  "A larger sun softens shadows more. It grows near the horizon." },
	{ "Soft Quality",
	  "shadow_soft_q",
	  CHOICE,
	  3,
	  { "Hard", "Low", "High" },
	  { 0, 1, 2 },
	  0,
	  0,
	  "How many samples a soft edge takes. Hard takes one and is lightest on the GPU." },
	{ "Detail",
	  "scene_shadow_size",
	  CHOICE,
	  5,
	  { "Low", "Medium", "Normal", "High", "Ultra" },
	  { 1024, 1536, 2048, 4096, 8192 },
	  0,
	  0,
	  "Sharper shadows close up. Higher uses more video memory." },
	HEADER_ROW("Night"),
	{ "Moon Shadows",
	  "moon_shadow",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "How dark the moon's shadows are next to the sun's." },
	{ "Lamp Fill",
	  "shadow_fill",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "How much a lamp's light fills the sun's and moon's shadows around it. Off at the left." },
	HEADER_ROW("Lamps"),
	{ "Lamp Shadows",
	  "scene_lamp_shadows",
	  CHOICE,
	  7,
	  { "Off", "1", "2", "4", "8", "16", "24" },
	  { 0, 1, 2, 4, 8, 16, 24 },
	  0,
	  0,
	  "How many of the nearest lamps cast shadows. A lamp without one lights through walls." },
	{ "Walls Cast",
	  "scene_lamp_zone",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Walls and props cast lamp shadows too, not only characters." },
};

static const Row LIGHTING_ROWS[] = {
	HEADER_ROW("Lamps"),
	{ "Lamp Light",
	  "scene_lamps",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "Every lit lamp and torch lights the world around it. Off at the left: the game's few nearby lights." },
	HEADER_ROW("Night"),
	{ "Night Brightness",
	  "night_exposure",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.3f,
	  1.0f,
	  "How bright the moon and sky light are at midnight. Lamps stay as bright. At the right: as the game has it." },
	{ "Night Tint",
	  "night_tint",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "A cool, grey moonlight at night." },
	HEADER_ROW("Bounce Light"),
	{ "Strength",
	  "scene_gi",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "Sunlit ground and walls light what stands near them. Off at the left." },
	{ "Quality",
	  "scene_gi_q",
	  CHOICE,
	  3,
	  { "Low", "High", "Per Pixel" },
	  { 1, 2, 3 },
	  0,
	  0,
	  "How finely the bounce light is worked out. Low is lightest on the GPU." },
	HEADER_ROW("Ambient Occlusion"),
	{ "Strength",
	  "scene_ao",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.5f,
	  "Soft shade where surfaces meet. Off at the left." },
	{ "Quality",
	  "scene_ao_q",
	  CHOICE,
	  2,
	  { "Low", "High" },
	  { 1, 2 },
	  0,
	  0,
	  "How many samples the shade takes a frame. Low is lightest on the GPU." },
	{ "Radius",
	  "scene_ao_radius",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.25f,
	  3.0f,
	  "How far from a corner the shade reaches." },
	HEADER_ROW("Highlights"),
	{ "Strength",
	  "scene_spec",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "The sun's, moon's and lamps' glint on stone and armor. Off at the left." },
	{ "Wetness",
	  "scene_spec_wet",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "Surfaces as if after rain: sharper, brighter highlights." },
};

static const Row ATMOSPHERE_ROWS[] = {
	HEADER_ROW("Fog"),
	{ "Modern Fog",
	  "fog_modern",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Haze that scatters light instead of fading to grey: bluer far away, warm toward the sun, halos round lamps. OFF: the game's fog." },
	{ "Density",
	  "fog_density",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.25f,
	  3.0f,
	  "How thick the haze is next to the game's own fog distance." },
	{ "Ground Fog",
	  "fog_thin",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0.15f,
	  "How fast the haze thins as the ground rises: valleys fill, ridges stand clear." },
	{ "Lamp Halos",
	  "fog_lamps",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  3.0f,
	  "Lamplight glowing in the haze round each lamp." },
	{ "Volume",
	  "fog_volume",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "The haze as one volume with the sun shafts: light shafts through the mist, shadowed by the world. OFF is lighter on the GPU." },
	{ "Drifting Mist",
	  "fog_ground",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "Patches of mist drifting low over the ground, with Volume. Off at the left." },
	HEADER_ROW("Sun Shafts"),
	{ "Strength",
	  "post_shafts",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "Shafts of sunlight through the air, shadowed by the world. Off at the left." },
	{ "Quality",
	  "shafts_q",
	  CHOICE,
	  2,
	  { "Low", "High" },
	  { 1, 2 },
	  0,
	  0,
	  "How many steps the shafts take. Low is lightest on the GPU." },
	HEADER_ROW("Bloom"),
	{ "Strength",
	  "post_bloom",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "A glow around bright lights and the sky. Off at the left." },
	{ "Effect Glow",
	  "bloom_emissive_fx",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  4.0f,
	  "How strongly spells and effects glow." },
	{ "Lamp Glow",
	  "bloom_emissive_lights",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  4.0f,
	  "How strongly lamps and lanterns glow." },
	HEADER_ROW("Depth of Field"),
	{ "Strength",
	  "post_dof",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  2.0f,
	  "Softens the far distance, keeping you sharp. Off at the left." },
	{ "Sharp Distance",
	  "dof_range",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  10.0f,
	  150.0f,
	  "How far behind you the world stays sharp." },
};

static const Row WATER_ROWS[] = {
	HEADER_ROW("Water"),
	{ "Modern Water",
	  "water",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Water that bends and reflects the world, with foam at its edges. OFF: as the game draws it." },
	{ "Reflection",
	  "water_reflect",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "How much of the sky the water mirrors." },
	{ "Sun Highlight",
	  "water_spec",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  4.0f,
	  "The sun's glint on the water." },
	{ "Foam",
	  "water_foam",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  1.0f,
	  "Foam where the water meets the shore." },
	{ "Surface Lift",
	  "water_lift",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0.5f,
	  "Raises the water over shallow ground it would sink into." },
	HEADER_ROW("Grass"),
	{ "Grass",
	  "grass",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Tufts of grass on grassy ground around you." },
	{ "Density",
	  "grass_density",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  1.0f,
	  16.0f,
	  "Tufts to a square yalm near you." },
	{ "Distance",
	  "grass_radius",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  10.0f,
	  100.0f,
	  "How far from you the grass grows, in yalms." },
	{ "Height",
	  "grass_height",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.2f,
	  1.5f,
	  "How tall the grass grows, in yalms." },
	{ "Wind",
	  "grass_wind",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0.5f,
	  "How far the wind bends the grass. Still at the left." },
	{ "Mog Garden",
	  "grass_mog_garden",
	  TOGGLE,
	  2,
	  { "ON", "OFF" },
	  { 1, 0 },
	  0,
	  0,
	  "Grass in your Mog Garden too." },
};

#endif

/*
 * Config > Gamepad: one row per padsin000 function, in FFXiPadConfig.exe's
 * words (its slots are the dialog's control ids, 0x6ef318).
 *
 * Sticks is ours, not the game's. It sets which of the controller's own axes
 * each stick axis is (host/padmap.c), for controllers SDL reads wrong (a
 * handheld's built-in sticks). Select records the stick pushed.
 *
 * Left out: the sticks' directions (13-20), the tool's movement-control toggles
 * (10, 11, 26), Shutdown (27), Jump (30) and the button combination (29,
 * padexsin000). 25 is the tool's Take Screenshot. This game opens its soft
 * keyboard with it (action 0x24), and iOS keeps it at none (host64.c
 * soft_keyboard_off).
 */
#define PAD_ROW(label, f, help) \
	{ label, "@pad" #f, PICK, 0, { 0 }, { 0 }, 0, 0, help }
static const Row GAMEPAD_ROWS[] = {
	HEADER_ROW("Buttons"),
	PAD_ROW("Select / Confirm", 7,
		"Select or confirm; target the nearest; talk to an NPC."),
	PAD_ROW("Cancel", 5, "Cancel or go back."),
	PAD_ROW("Active Window", 8,
		"Switch the active window; open a window's options."),
	PAD_ROW("Main Menu", 6, "Open the main menu."),
	PAD_ROW("Autorun", 0, "Run on while moving."),
	PAD_ROW("Macro Palette (Ctrl)", 1, "Hold for the first macro palette."),
	PAD_ROW("Macro Palette (Alt)", 3, "Hold for the second macro palette."),
	PAD_ROW("Heal / Lock Target", 4,
		"Heal with no target; lock on with one."),
	PAD_ROW("Change View", 2, "First or third person."),
	PAD_ROW("Target Nearby NPC", 28, "Target the nearest NPC."),
	PAD_ROW("Map", 31, "Open the map."),
	PAD_ROW("Hide Menus", 9, "Hide every window; again to show them."),
	PAD_ROW("Logout", 12, "The logout menu."),
#ifndef FFXI_IOS
	PAD_ROW("Soft Keyboard", 25,
		"The game's on-screen keyboard, to type with the pad."),
#endif
	{ "Reset Buttons",
	  "@reset",
	  PICK,
	  0,
	  { 0 },
	  { 0 },
	  0,
	  0,
	  "Put every button back as it was at first." },
	HEADER_ROW("Sticks"),
	{ "Left Stick Across", "@pmap16", PICK, 0, { 0 }, { 0 }, 0, 0, "" },
	{ "Left Stick Up / Down", "@pmap17", PICK, 0, { 0 }, { 0 }, 0, 0, "" },
	{ "Right Stick Across", "@pmap18", PICK, 0, { 0 }, { 0 }, 0, 0, "" },
	{ "Right Stick Up / Down", "@pmap19", PICK, 0, { 0 }, { 0 }, 0, 0, "" },
	HEADER_ROW("Menu Directions"),
	PAD_ROW("Up", 21, "Up in menus."),
	PAD_ROW("Down", 22, "Down in menus."),
	PAD_ROW("Left", 23, "Left in menus."),
	PAD_ROW("Right", 24, "Right in menus."),
};

static const Row INTERFACE_ROWS[] = {
	HEADER_ROW("Nameplates"),
	{ "Shape",
	  "@nameplates",
	  CHOICE,
	  2,
	  { "Fixed", "Stretched" },
	  { 1, 0 },
	  0,
	  0,
	  "Fixed keeps names over heads their 4:3 shape in a wide window; Stretched widens them as the game does." },
	{ "Size",
	  "@nameplate_size",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.5f,
	  2.0f,
	  "How large the names over heads are." },
	HEADER_ROW("Menus: Content"),
	{ "Trust",
	  "@hide0",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Trust in the combat menu and in the main menu's Magic." },
	{ "Mounts",
	  "@hide7",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Mount in Abilities, the combat menu's and the main menu's." },
	{ "Geomancy",
	  "@hide1",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Geomancy in the main menu's Magic." },
	HEADER_ROW("Menus: Status Pages"),
	{ "Master Levels",
	  "@hide3",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Master Levels in the main menu's Status." },
	{ "Unity",
	  "@hide4",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Unity in the main menu's Status." },
	{ "Job Points",
	  "@hide5",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Job Points in the main menu's Status." },
	{ "Alter Ego Points",
	  "@hide6",
	  TOGGLE,
	  2,
	  { "Show", "Hide" },
	  { 1, 0 },
	  0,
	  0,
	  "Alter Ego Points in the main menu's Status." },
	HEADER_ROW("Text"),
	{ "High Res Glyphs",
	  "@hires_glyphs",
	  CHOICE,
	  2,
	  { "Off", "On" },
	  { 0, 1 },
	  0,
	  0,
	  "The menus' and nameplates' letters redrawn to stay sharp at any UI Scale. Off: the game's own." },
	{ "Font Textures",
	  "@font_textures",
	  CHOICE,
	  2,
	  { "Off", "On" },
	  { 0, 1 },
	  0,
	  0,
	  "The game's text drawn from larger font images. Off: the game's own." },
	{ "Vector Status Icons",
	  "@vector_icons",
	  CHOICE,
	  2,
	  { "Off", "On" },
	  { 0, 1 },
	  0,
	  0,
	  "Buff and debuff icons redrawn to stay sharp at any UI Scale. Off: the game's own." },
	HEADER_ROW("Addons"),
	{ "Addon Scale",
	  "@addon_scale",
	  SLIDER,
	  0,
	  { 0 },
	  { 0 },
	  0.5f,
	  3.0f,
	  "How large addons draw, apart from UI Scale. Their windows and text grow with it." },
#ifdef __APPLE__
	HEADER_ROW("Keyboard"),
	{ "Command Key",
	  "@cmd_ctrl",
	  CHOICE,
	  2,
	  { "Command", "Ctrl" },
	  { 0, 1 },
	  0,
	  0,
	  "Ctrl makes Command the game's Ctrl key, for keyboards without a right Ctrl. The menu bar's Command "
	  "shortcuts are off meanwhile, all but Quit." },
#endif
};

/* Saving settings */

static void join(const char *dir, const char *name, char *out, size_t n)
{
	size_t len = strlen(dir);
	snprintf(out, n, "%s%s%s", dir,
		 len && (dir[len - 1] == '/' || dir[len - 1] == '\\') ? "" :
									"/",
		 name);
}

/*
 * The scene effects' settings file, where the graphics back ends find it
 * (cachedir.h).
 */
static int fx_file(char *out, size_t n)
{
	const char *file = getenv("FFXI_FX_FILE");
	char dir[900];
	if (file && *file)
		return snprintf(out, n, "%s", file), 1;
	if (cache_dir(dir, sizeof dir))
		return snprintf(out, n, "%s/fx.txt", dir), 1;
	return 0;
}

/*
 * Writes the changed scene settings into the settings file. An existing line
 * for a key is rewritten in place, and the rest of the file (other keys, notes)
 * is kept. Missing keys go at the end.
 */
static void save_fx(void)
{
	char path[1100], tmp[1200];
	if (!fx_file(path, sizeof path))
		return;
	char *dir = SDL_strdup(path);
	char *slash = strrchr(dir, '/'), *back = strrchr(dir, '\\');
	if (back > slash)
		slash = back;
	if (slash)
		*slash = 0, SDL_CreateDirectory(dir);
	SDL_free(dir);
	savefile_temp(tmp, sizeof(tmp), path);
	PlatFile *lock = savefile_lock(path, SAVEFILE_WAIT_MS);
	FILE *in = fopen(path, "r");
	FILE *out = fopen(tmp, "w");
	if (!out) {
		if (in)
			fclose(in);
		savefile_unlock(lock);
		fprintf(stderr, "[modern] cannot write %s\n", tmp);
		return;
	}
	int written[64] = { 0 };
	char line[512], key[64];
	float v;
	while (in && fgets(line, sizeof line, in)) {
		int k = -1;
		if (sscanf(line, " %63[a-z_] = %f", key, &v) == 2)
			for (int i = 0; i < g_nfx_keys; ++i)
				if (!strcmp(g_fx_keys[i], key))
					k = i;
		if (k < 0)
			fputs(line, out);
		else if (!written[k]) {
			fprintf(out, "%s=%g\n", key, (double)gfx_fx_get(key));
			written[k] = 1;
		}
	}
	if (in)
		fclose(in);
	for (int i = 0; i < g_nfx_keys; ++i)
		if (!written[i])
			fprintf(out, "%s=%g\n", g_fx_keys[i],
				(double)gfx_fx_get(g_fx_keys[i]));
	if (fclose(out) ||
	    !SDL_RenamePath(
		    tmp,
		    path)) /* SDL_RenamePath: rename() on Windows will not replace a file */
		fprintf(stderr, "[modern] cannot replace %s\n", path);
	savefile_unlock(lock);
}

/*
 * Writes the display values into the settings file. Their lines are rewritten
 * in place, the rest kept, and any missing ones added. The background's
 * lines (0003, 0004) are kept as they are and never added: the host sizes
 * the world from the window (host64.c world_size), and never saves it.
 */
static void save_display(void)
{
	static const char *const NAMES[7] = { "0001", "0002", "0003", "0004",
					      "0037", "0038", "0034" };
	const int v[7] = { g_win_w,  g_win_h,  g_bg,  g_bg,
			   g_menu_w, g_menu_h, g_mode };
	char tmp[1200], line[512];
	if (!g_settings_reg[0])
		return;
	savefile_temp(tmp, sizeof(tmp), g_settings_reg);
	PlatFile *lock = savefile_lock(g_settings_reg, SAVEFILE_WAIT_MS);
	FILE *in = fopen(
		g_settings_reg,
		"rb"); /* bytes as they are: its line endings are kept (crlf) */
	FILE *out = fopen(tmp, "wb");
	if (!out) {
		if (in)
			fclose(in);
		savefile_unlock(lock);
		fprintf(stderr, "[modern] cannot write %s\n", tmp);
		return;
	}
	int written[7] = { 0 }, crlf = 1, any = 0;
	while (in && fgets(line, sizeof line, in)) {
		size_t n = strlen(line);
		if (!any)
			crlf = n >= 2 && line[n - 2] == '\r', any = 1;
		int k = -1;
		for (int i = 0; i < 7; ++i)
			if (line[0] == '"' && !strncmp(line + 1, NAMES[i], 4) &&
			    line[5] == '"')
				k = i;
		if (k < 0 || k == 2 || k == 3)
			fputs(line, out);
		else if (!written[k]) {
			fprintf(out, "\"%s\"=dword:%08x%s", NAMES[k],
				(unsigned)v[k], crlf ? "\r\n" : "\n");
			written[k] = 1;
		}
	}
	if (in)
		fclose(in);
	else
		fprintf(out,
			"REGEDIT4\r\n\r\n[HKEY_LOCAL_MACHINE\\SOFTWARE\\PlayOnlineUS\\SquareEnix\\FinalFantasyXI]\r\n");
	for (int i = 0; i < 7; ++i)
		if (!written[i] && i != 2 && i != 3)
			fprintf(out, "\"%s\"=dword:%08x%s", NAMES[i],
				(unsigned)v[i], crlf ? "\r\n" : "\n");
	if (fclose(out) || !SDL_RenamePath(tmp, g_settings_reg))
		fprintf(stderr, "[modern] cannot replace %s\n", g_settings_reg);
	else
		fprintf(stderr,
			"[modern] display from the next start: mode %d, %dx%d, menus %dx%d, background %d\n",
			g_mode, g_win_w, g_win_h, g_menu_w, g_menu_h, g_bg);
	savefile_unlock(lock);
}

/* What modern.cfg holds for the settings as they are. */
static void write_cfg(struct savetext *t)
{
	savetext_add(t, "fps_divisor=%u\nfps_limit=%u\n",
		     g_setup.fps_divisor ? *g_setup.fps_divisor : 1u,
		     g_setup.fps_limit ? *g_setup.fps_limit : 0u);
	savetext_add(t, "ui_aspect=%g\nhide=%u\n", (double)g_ui_aspect, g_hide);
	if (g_own_shadows >= 0)
		savetext_add(t, "game_shadows=%d\n", g_own_shadows);
	savetext_add(t, "cmd_ctrl=%d\n", user32_cmd_as_ctrl());
	savetext_add(t, "hires_glyphs=%d\n", d3d8_hires_glyphs());
	savetext_add(t, "vector_icons=%d\n", d3d8_vector_icons());
	savetext_add(t, "font_textures=%d\n", d3d8_font_textures());
	savetext_add(t, "addon_scale=%g\n", (double)g_addon_px);
	if (g_ui_scale > 0.0f)
		savetext_add(t, "ui_scale=%g\n", (double)g_ui_scale);
	if (g_volume[0] >= 0)
		savetext_add(t, "effects_volume=%d\n", g_volume[0]);
	if (g_volume[1] >= 0)
		savetext_add(t, "music_volume=%d\n", g_volume[1]);
	if (g_setup.nameplate_fix && g_setup.nameplate_sx &&
	    g_setup.nameplate_sy)
		savetext_add(t, "nameplates=%d\nnameplate_scale=%gx%g\n",
			     *g_setup.nameplate_fix,
			     (double)*g_setup.nameplate_sx,
			     (double)*g_setup.nameplate_sy);
}

static void save(void)
{
	/* keys put without a touch (quality_fill) wait for the next save */
	if (g_fx_touched)
		save_fx(), g_nfx_keys = 0;
	g_fx_touched = 0;
	if (g_host_touched && g_data_dir[0]) {
		struct savetext t = { NULL, 0, 0 };

		write_cfg(&t);
		savefile_save(&g_cfg_file, &t);
	}
	g_host_touched = 0;
}

/* A key=value file's value for key, or NULL. */
static const char *cfg_value(const char *path, const char *key, char *buf,
			     size_t n)
{
	FILE *f = fopen(path, "r");
	if (!f)
		return NULL;
	const char *found = NULL;
	char line[512];
	size_t klen = strlen(key);
	while (!found && fgets(line, sizeof line, f))
		if (!strncmp(line, key, klen) && line[klen] == '=') {
			line[strcspn(line, "\r\n")] = 0;
			SDL_strlcpy(buf, line + klen + 1, n);
			found = buf;
		}
	fclose(f);
	return found;
}

/* modern.cfg's UI Scale in data_dir, or 0 if the player picked none. */
static float saved_ui_scale(const char *path)
{
	char buf[64];
	float v = cfg_value(path, "ui_scale", buf, sizeof buf) ?
			  (float)atof(buf) :
			  0.0f;
	return v >= 0.5f && v <= 4.0f ? v : 0.0f;
}

float modern_saved_ui_scale(const char *data_dir)
{
	char path[1100];
	if (!data_dir || !data_dir[0])
		return 0.0f;
	join(data_dir, "modern.cfg", path, sizeof path);
	return saved_ui_scale(path);
}

/*
 * A DWORD from the settings file ("name"=dword:hex). Else the value the game
 * runs with (the registry as loaded, since the file may not exist yet or lack
 * it). Else dflt.
 */
static int settings_dword(const char *name, int dflt)
{
	char line[256], want[16];
	snprintf(want, sizeof want, "\"%s\"=dword:", name);
	int v = dflt, found = 0;
	FILE *f = g_settings_reg[0] ? fopen(g_settings_reg, "r") : NULL;
	if (f) {
		while (fgets(line, sizeof line, f))
			if (!strncmp(line, want, strlen(want)))
				v = (int)strtoul(line + strlen(want), NULL, 16),
				found = 1;
		fclose(f);
	}
	uint32_t r;
	if (!found &&
	    reg_get_dword(
		    "HKEY_LOCAL_MACHINE\\SOFTWARE\\PlayOnlineUS\\SquareEnix\\FinalFantasyXI",
		    name, &r))
		v = (int)r;
	return v;
}

static void res_add(int w, int h)
{
	if (w < 640 || h < 480)
		return;
	for (int i = 0; i < g_res.n; ++i)
		if (g_res.w[i] == w && g_res.h[i] == h)
			return;
	if (g_res.n == MAX_LIST)
		return;
	int at = g_res.n++;
	/* Sort narrowest first, then shortest. */
	while (at > 0 && (g_res.w[at - 1] > w ||
			  (g_res.w[at - 1] == w && g_res.h[at - 1] > h))) {
		g_res.w[at] = g_res.w[at - 1], g_res.h[at] = g_res.h[at - 1];
		memcpy(g_res.text[at], g_res.text[at - 1],
		       sizeof g_res.text[0]);
		--at;
	}
	g_res.w[at] = w, g_res.h[at] = h;
	snprintf(g_res.text[at], sizeof g_res.text[0], "%dx%d", w, h);
}

/*
 * The sizes the window can be: the modes of the display the game's window is
 * on, plus the size in the settings file. A few common sizes when SDL knows no
 * display yet.
 */
static void lists_fill(void)
{
	if (!g_pad.n)
		for (int i = 0; i < PAD_NBUTTONS; ++i)
			SDL_strlcpy(g_pad.text[g_pad.n++], PAD_BUTTONS[i].name,
				    sizeof g_pad.text[0]);
	if (!g_reset.n)
		SDL_strlcpy(g_reset.text[g_reset.n++], "Reset",
			    sizeof(g_reset.text[0]));
	if (!g_pmap_axis.n)
		for (int i = 0; i < PADMAP_NAXIS_CHOICES; ++i)
			SDL_strlcpy(g_pmap_axis.text[g_pmap_axis.n++],
				    padmap_choice(1, i),
				    sizeof g_pmap_axis.text[0]);
	if (!g_scale.n)
		for (int i = 0; i <= 10; ++i) {
			g_scale.v[g_scale.n] = 0.5f + 0.25f * (float)i;
			snprintf(g_scale.text[g_scale.n++],
				 sizeof g_scale.text[0], "%gx",
				 (double)(0.5f + 0.25f * (float)i));
		}
	if (g_res.n)
		return;
	int nwin = 0, nmodes = 0;
	SDL_DisplayID display = 0;
	if (SDL_WasInit(SDL_INIT_VIDEO)) {
		SDL_Window **wins = SDL_GetWindows(&nwin);
		display = wins && nwin > 0 ? SDL_GetDisplayForWindow(wins[0]) :
					     0;
		SDL_free(wins);
		if (!display)
			display = SDL_GetPrimaryDisplay();
	}
	SDL_DisplayMode **modes =
		display ? SDL_GetFullscreenDisplayModes(display, &nmodes) :
			  NULL;
	for (int i = 0; modes && i < nmodes; ++i)
		res_add(modes[i]->w, modes[i]->h);
	SDL_free(modes);
	const SDL_DisplayMode *desk =
		display ? SDL_GetDesktopDisplayMode(display) : NULL;
	if (desk)
		res_add(desk->w, desk->h);
	if (g_res.n < 2) {
		static const int COMMON[][2] = {
			{ 1280, 720 },	{ 1600, 900 },	{ 1920, 1080 },
			{ 2560, 1440 }, { 3440, 1440 }, { 3840, 2160 }
		};
		for (size_t i = 0; i < sizeof COMMON / sizeof COMMON[0]; ++i)
			res_add(COMMON[i][0], COMMON[i][1]);
	}
	res_add(g_win_w, g_win_h);
	fprintf(stderr,
		"[modern] display: %dx%d, menus %dx%d, background %d (%s); %d sizes, at %s; scale at %s\n",
		g_win_w, g_win_h, g_menu_w, g_menu_h, g_bg, g_settings_reg,
		g_res.n, g_res.text[list_at(&g_res)],
		g_scale.text[list_at(&g_scale)]);
}

/* Guest memory */

static uint32_t gbytes(const void *p, uint32_t n)
{
	uint32_t a = gheap_alloc(n, 1);
	if (a)
		memcpy(GUEST_PTR(a), p, n);
	return a;
}

static uint32_t gstr(const char *s)
{
	return gbytes(s, (uint32_t)strlen(s) + 1);
}

static int guest_is(uint32_t addr, const void *bytes, size_t n)
{
	return !memcmp(GUEST_PTR(addr), bytes, n);
}

/* Layouts */

/*
 * A copy of the payload of the chunk called name, of the given type (0x30
 * layout, 0x31 sprite sheet), in an install DAT such as "ROM\\119\\51.DAT".
 * NULL if not found.
 */
static uint8_t *dat_chunk(const char *file, int type, const char *name,
			  size_t *size)
{
	/*
	 * The game's path for it, then the file it opens: a DAT overlay's, else
	 * the install's.
	 */
	char guest[1200], path[1200];
	snprintf(guest, sizeof guest, "%s\\%s", g_game, file);
	if (!vfs_overlay_path(guest, path, sizeof path) &&
	    !vfs_host_path(guest, path, sizeof path))
		return NULL;
	size_t got = 0;
	uint8_t *d = plat_read_file(
		path,
		&got); /* the platform's: in the browser the install is served */
	if (!d)
		return NULL;
	long n = (long)got;
	uint8_t *out = NULL;
	for (long o = 0; d && o + 16 <= n;) {
		uint32_t info = (uint32_t)d[o + 4] | d[o + 5] << 8 |
				d[o + 6] << 16 | (uint32_t)d[o + 7] << 24;
		long len = (long)((info >> 7) & 0x7FFFF) * 16;
		if (len < 16 || o + len > n)
			break;
		if ((int)(info & 0x7F) == type && len >= 48 &&
		    !memcmp(d + o + 16, name, 16)) {
			*size = (size_t)len - 16;
			out = malloc(*size);
			if (out)
				memcpy(out, d + o + 16, *size);
			break;
		}
		o += len;
	}
	free(d);
	return out;
}

/* The menu DAT of the game's language. */
static const char *menu_dat(void)
{
	return gamecore_language() == GAMECORE_JAPANESE ? "ROM\\91\\15.DAT" :
							  "ROM\\119\\51.DAT";
}

/* The lobby's menu DAT, the same way. */
static const char *lobby_dat(void)
{
	return gamecore_language() == GAMECORE_JAPANESE ? "ROM\\91\\16.DAT" :
							  "ROM\\119\\50.DAT";
}

/* The layout called name in one of them. */
static uint8_t *dat_layout_in(const char *file, const char *name, size_t *size)
{
	return dat_chunk(file, 0x30, name, size);
}

static uint8_t *dat_layout(const char *name, size_t *size)
{
	return dat_layout_in(menu_dat(), name, size);
}

static void w16(uint8_t *p, int v)
{
	p[0] = (uint8_t)v, p[1] = (uint8_t)(v >> 8);
}

static int r16(const uint8_t *p)
{
	return (int16_t)(p[0] | p[1] << 8);
}

typedef struct Ref {
	int slot, index;
	const char *name; /* 16 characters */
} Ref;

/*
 * A layout block, the window (id < 0) or an item, a multiple of 16 bytes:
 *   +0 size, +2 x, +4 y, +0xa w, +0xc h, +0xe/+0x10 offset (the title tab's)
 *   window: +0x13 flag, +0x14 refs, +0x15/+0x16 its strings' lengths
 *   item: +0x12 id, +0x15 previous, next, up, down, right, left (ids; 0xff
 *     none), +0x1b refs, +0x1d/+0x1e its strings' lengths
 *   +0x20: the refs (u16 slot, i16 sprite, sheet name[16]), then two strings
 *     (the help line's and title's text ids; "-1" for none)
 */
static size_t block(uint8_t *p, int x, int y, int w, int h, int id,
		    const uint8_t links[6], const Ref *refs, int nrefs,
		    const char *s1, const char *s2, int flag)
{
	size_t l1 = strlen(s1), l2 = strlen(s2),
	       size = (0x20 + 20 * (size_t)nrefs + l1 + 1 + l2 + 1 + 15) &
		      ~(size_t)15;
	memset(p, 0, size);
	w16(p, (int)size), w16(p + 2, x), w16(p + 4, y), w16(p + 0xa, w),
		w16(p + 0xc, h);
	if (id < 0)
		p[0x13] = (uint8_t)flag, p[0x14] = (uint8_t)nrefs,
		p[0x15] = (uint8_t)l1, p[0x16] = (uint8_t)l2;
	else {
		w16(p + 0x12, id);
		memcpy(p + 0x15, links, 6);
		p[0x1b] = (uint8_t)nrefs, p[0x1d] = (uint8_t)l1,
		p[0x1e] = (uint8_t)l2;
	}
	uint8_t *q = p + 0x20;
	for (int i = 0; i < nrefs; ++i, q += 20) {
		w16(q, refs[i].slot), w16(q + 2, refs[i].index);
		memcpy(q + 4, refs[i].name, 16);
	}
	memcpy(q, s1, l1 + 1);
	memcpy(q + l1 + 1, s2, l2 + 1);
	return size;
}

/*
 * The menu font's small glyphs in "font font" (datui.h), which the game's
 * captions and buttons are made of.
 */
typedef UiGlyph Glyph;

static const Glyph *glyph(char c)
{
	return ui_menu_glyph(c);
}

static int text_width(const char *s)
{
	return ui_menu_text_width(s);
}

static const char NEWTEX[] = "menu    newtex  ", GAUGE[] = "menu    gauge   ",
		  BUTTONTO[] = "menu    buttonto", FONT[] = "font    font    ",
		  HFR1[] = "menu    hfr1    ", MENU2FON[] = "menu    menu2fon";

/*
 * Colours are RGBA per vertex (TL, TR, BL, BR). 0x7f leaves the texel as it is.
 * Modes are as the game's sheets have them (their bytes in order).
 */
enum {
	WHITE = 0x7f7f7f7fu,
	SHADOW = 0x7f7f7f20u, /* a button's words' drop shadow */
	CURSOR_TINT = 0x80805020u, /* a button under the cursor, drawn here */
	PILL_COL = 0x60607f70u, /* a button */
	PILL_SHADOW = 0x00000070u,
	HEADER_COL =
		0x7f6c207fu, /* a group's name: the gold of the game's own headings */
	M_PANEL = 0x01000101u, /* a panel's own parts */
	M_ITEM = 0x01000201u, /* a button's */
	M_SHADOW = 0x01020001u,
	M_GAUGE = 0x00000201u,
};

#ifdef FFXI_WII
/*
 * The sheet being built, then copied to the guest. On the Wii it lives in a
 * block of the guest's heap only while the sheets are built, so its pages
 * are touched only as far as written. XI_WII_BSS_OLD keeps it static.
 */
#define SHEET_BYTES (512u * 1024u)
#if !defined(FFXI_WII_BSS_OLD)
#define SHEET_IN_GUEST 1
static uint32_t g_sheet_scratch;
#else
#define SHEET_IN_GUEST 0
static uint8_t g_sheet_static[SHEET_BYTES];
#endif
static struct {
	uint8_t *p;
	size_t cap, n, count_at;
	int sprites, overflow;
} S;

static void sheet_start(void)
{
	S.n = 0;
	S.sprites = 0;
	S.overflow = 0;
#if SHEET_IN_GUEST
	if (!g_sheet_scratch) {
		g_sheet_scratch = gheap_alloc(SHEET_BYTES, 0);
		if (g_sheet_scratch) {
			S.p = GUEST_PTR(g_sheet_scratch);
			S.cap = SHEET_BYTES;
		}
	}
#else
	S.p = g_sheet_static;
	S.cap = sizeof(g_sheet_static);
#endif
	if (!S.p)
		S.overflow = 1;
}

/* The sheets are built (or not): the scratch goes back to the heap. */
static void sheet_done(void)
{
#if SHEET_IN_GUEST
	if (g_sheet_scratch)
		gheap_free(g_sheet_scratch);
	g_sheet_scratch = 0;
	S.p = NULL;
	S.cap = 0;
#endif
}

static void put(const void *b, size_t n)
{
	if (S.overflow || S.n + n > S.cap) {
#else
static struct {
	uint8_t p[512 * 1024];
	size_t n, count_at;
	int sprites, overflow;
} S;

static void put(const void *b, size_t n)
{
	if (S.n + n > sizeof S.p) {
#endif
		S.overflow = 1;
		return;
	}
	memcpy(S.p + S.n, b, n);
	S.n += n;
}

static int sprite_begin(void)
{
	S.count_at = S.n;
	put("", 1);
	return S.sprites++;
}

static void part4(int x0, int y0, int x1, int y1, int uw, int uh, int u, int v,
		  const uint32_t col[4], uint32_t mode, const char *image)
{
	if (S.overflow || S.p[S.count_at] == 255)
		return;
	uint8_t b[61] = { 0 };
	int16_t xy[12] = { (int16_t)x0, (int16_t)y0, (int16_t)x1, (int16_t)y0,
			   (int16_t)x0, (int16_t)y1, (int16_t)x1, (int16_t)y1,
			   (int16_t)uw, (int16_t)uh, (int16_t)u,  (int16_t)v };
	for (int i = 0; i < 12; ++i)
		b[2 * i] = (uint8_t)xy[i],
		      b[2 * i + 1] = (uint8_t)((uint16_t)xy[i] >> 8);
	for (int k = 0; k < 4; ++k)
		for (int i = 0; i < 4; ++i)
			b[25 + 4 * k + i] = (uint8_t)(col[k] >> (24 - 8 * i));
	for (int i = 0; i < 4; ++i)
		b[41 + i] = (uint8_t)(mode >> (24 - 8 * i));
	memcpy(b + 45, image, 16);
	put(b, sizeof b);
	S.p[S.count_at]++;
}

static void part(int x0, int y0, int x1, int y1, int uw, int uh, int u, int v,
		 uint32_t col, uint32_t mode, const char *image)
{
	const uint32_t c[4] = { col, col, col, col };
	part4(x0, y0, x1, y1, uw, uh, u, v, c, mode, image);
}

/*
 * Draws s with its line's top at x, y: a button's words (a drop shadow under
 * each glyph) or a panel's.
 */
static const char *g_font =
	FONT; /* the glyphs' image: the lobby's panel names it "FONT    font    " */

static void words(int x, int y, const char *s, int button)
{
	for (int pass = button ? 0 : 1; pass < 2; ++pass) {
		int at = x, d = pass ? 0 : 2;
		for (const char *c = s; *c; ++c) {
			const Glyph *g = glyph(*c);
			if (!g) {
				at += 4;
				continue;
			}
			int top = y + g->v - g->top + d;
			part(at + d, top, at + d + g->w, top + g->h, g->w, g->h,
			     g->u, g->v, pass ? WHITE : SHADOW,
			     pass ? (button ? M_ITEM : M_PANEL) : M_SHADOW,
			     g_font);
			at += g->w - 1;
		}
	}
}

/* A panel's words in their own colour. */
static void words_in(int x, int y, const char *s, uint32_t col)
{
	for (int at = x; *s; ++s) {
		const Glyph *g = glyph(*s);
		if (!g) {
			at += 4;
			continue;
		}
		int top = y + g->v - g->top;
		part(at, top, at + g->w, top + g->h, g->w, g->h, g->u, g->v,
		     col, M_PANEL, g_font);
		at += g->w - 1;
	}
}

/*
 * The menu pill, w wide and 16 tall. "menu/buttonto" holds it in two strips:
 * left end and body (row 0 from u 16), body and right end (row 16). The game's
 * own 88-wide buttons put them side by side, but at other widths the bodies
 * meet in a seam. So we draw the left end, one stretched body, then the right
 * end.
 */
static void pill(int x, int y, int w, uint32_t col, uint32_t mode)
{
	part(x, y, x + 8, y + 16, 8, 16, 16, 0, col, mode, BUTTONTO);
	part(x + 8, y, x + w - 8, y + 16, 32, 16, 0, 16, col, mode, BUTTONTO);
	part(x + w - 8, y, x + w, y + 16, 8, 16, 32, 16, col, mode, BUTTONTO);
}

/* A button: its pill and words, left-aligned as the game's are. */
static int button_sprite(const char *s, int w)
{
	int i = sprite_begin();
	pill(0, 0, w, PILL_COL, M_ITEM);
	words(5, 1, s, 1);
	return i;
}

/*
 * The red line the game draws under the current choice's button. Drawn at the
 * button's x + 0x25, y + 4 (PAGE_MARK), from 6 to w - 3 across its foot.
 */
static int underline_sprite(int w)
{
	int i = sprite_begin(), x0 = 6 - 0x25, x1 = w - 3 - 0x25;
	part(x0, 13, x0 + 9, 16, 9, 3, 9, 22, WHITE, M_ITEM, GAUGE);
	part(x0 + 9, 13, x1 - 8, 16, 8, 3, 10, 22, WHITE, M_ITEM, GAUGE);
	part(x1 - 8, 13, x1, 16, 8, 3, 11, 22, WHITE, M_ITEM, GAUGE);
	return i;
}

/*
 * A list window's title tab, like "comwin" sprite 21 (Config's): a bar of the
 * theme's frame under the words, centred over a window w wide, its ends fading
 * out. The words use the menus' title font ("menu2fon", ROM/0/1.DAT). The glyph
 * places are as the game's own tabs have them, for the letters our titles need.
 * Returns where the bar starts and how wide it is, for the tab's layout block.
 */
static const struct {
	char c;
	short u, v, w, h;
} TITLE_GLYPHS[] = {
	{ 'A', 3, 161, 8, 9 },	 { 'a', 23, 175, 6, 7 },
	{ 'c', 41, 175, 6, 7 },	 { 'd', 50, 173, 6, 9 },
	{ 'e', 59, 175, 6, 7 },	 { 'n', 136, 175, 7, 7 },
	{ 'v', 207, 175, 8, 7 },
};

static int title_sprite(const char *s, int w, int *bar_x, int *bar_w)
{
	int i = sprite_begin(), tw = 0;
	for (const char *c = s; *c; ++c)
		for (size_t k = 0;
		     k < sizeof TITLE_GLYPHS / sizeof TITLE_GLYPHS[0]; ++k)
			if (TITLE_GLYPHS[k].c == *c)
				tw += TITLE_GLYPHS[k].w;
	int x0 = (w - tw) / 2, x1 = x0 + tw;
	const uint32_t mid[4] = { 0x7f7f7f40u, 0x7f7f7f40u, 0x7f7f7f40u,
				  0x7f7f7f40u },
		       left[4] = { 0x7f7f7f00u, 0x7f7f7f40u, 0x7f7f7f00u,
				   0x7f7f7f40u },
		       right[4] = { 0x7f7f7f40u, 0x7f7f7f00u, 0x7f7f7f40u,
				    0x7f7f7f00u };
	part4(x0, 0, x1, 4, tw, 4, 0, 1, mid, M_SHADOW, HFR1);
	part4(x0 - 8, 0, x0, 4, 8, 4, 24, 1, left, M_SHADOW, HFR1);
	part4(x1, 0, x1 + 8, 4, 8, 4, 0, 1, right, M_SHADOW, HFR1);
	for (int at = x0; *s; ++s)
		for (size_t k = 0;
		     k < sizeof TITLE_GLYPHS / sizeof TITLE_GLYPHS[0]; ++k)
			if (TITLE_GLYPHS[k].c == *s) {
				const int gw = TITLE_GLYPHS[k].w,
					  gh = TITLE_GLYPHS[k].h,
					  top = TITLE_GLYPHS[k].v == 175 ? -1 :
									   -3;
				part(at, top, at + gw, top + gh, gw, gh,
				     TITLE_GLYPHS[k].u, TITLE_GLYPHS[k].v,
				     WHITE, M_PANEL, MENU2FON);
				at += gw;
			}
	*bar_x = x0 - 8, *bar_w = tw + 16;
	return i;
}

/* The pages */

enum {
	PAGE_X =
		16, /* where the Config pages open, in the menus' coordinates */
	PAGE_Y = 48,
	MIN_W = 424,
	TITLE_H = 30, /* the title strip, and room under it */
	SCROLL_BAR_W =
		8, /* the game's scroll bar, at a window's right edge (WINDOW_SCROLL) */
	ROW_H = 22,
	TRACK_W =
		150, /* a slider's, from 32 right of its row's controls' column */
	LIST_VALUE_X = 32 + TRACK_W + 12 +
		36, /* a list's value's words, from its row's controls' column: after Max */
	MAX_ROWS = 28,
	MAX_ITEMS = 64,
};

typedef struct Item {
	int row, opt; /* opt -1: a slider */
	int x, w, sprite;
} Item;

typedef struct Page {
	const char *
		name; /* its layout's, and its menu table entry's while it is open */
	const char *
		title; /* on its title strip, and its item in the Advanced list */
	const char *config_help;
	uint32_t modes; /* its entry's +0x28: the game modes it opens in (0x08 the lobby's, 0x01 the field's) and more */
	const Row *rows;
	int nrows;
	/* made at setup */
	Item items[MAX_ITEMS];
	int nitems, row_item[MAX_ROWS + 1], w, h,
		cx; /* cx: the controls' column */
	int spr_panel, spr_caption, spr_config, spr_line[MAX_ROWS];
	uint32_t layout, layout_size, handler, global, str_name, str_title,
		str_config_help, str_help[MAX_ROWS];
} Page;

static Page PAGES[] = {
	{ "menu    displayw", "Display",
	  "Window mode, resolution, the interface's size and shape, and the frame rate.",
	  0x1c0209u, DISPLAY_ROWS,
	  sizeof DISPLAY_ROWS / sizeof DISPLAY_ROWS[0] },
#if !defined(FFXI_ANDROID_VULKAN)
	{ "menu    graphicw", "Graphics",
	  "Overall quality, the renderer, anti-aliasing, filtering, upscaling, color and draw distance.",
	  0x1c0201u, GRAPHICS_ROWS,
	  sizeof GRAPHICS_ROWS / sizeof GRAPHICS_ROWS[0] },
	{ "menu    shadowsw", "Shadows",
	  "Sun, moon and lamp shadows: how dark, how soft, how detailed.",
	  0x1c0201u, SHADOWS_ROWS,
	  sizeof SHADOWS_ROWS / sizeof SHADOWS_ROWS[0] },
	{ "menu    lightinw", "Lighting",
	  "Lamps, night, bounce light, ambient occlusion and highlights.",
	  0x1c0201u, LIGHTING_ROWS,
	  sizeof LIGHTING_ROWS / sizeof LIGHTING_ROWS[0] },
	{ "menu    atmosphw", "Atmosphere",
	  "Fog, sun shafts, bloom and depth of field.", 0x1c0201u,
	  ATMOSPHERE_ROWS, sizeof ATMOSPHERE_ROWS / sizeof ATMOSPHERE_ROWS[0] },
	{ "menu    waterw  ", "Nature",
	  "Modern water, and grass that sways in wind.", 0x1c0201u, WATER_ROWS,
	  sizeof WATER_ROWS / sizeof WATER_ROWS[0] },
#endif
#ifdef __APPLE__
	{ "menu    interfaw", "Interface",
	  "Nameplates, items of the game's own menus shown or hidden, addons' size, and the Command key.",
	  0x1c0201u,
#else
	{ "menu    interfaw", "Interface",
	  "Nameplates, items of the game's own menus shown or hidden, and addons' size.",
	  0x1c0201u,
#endif
	  INTERFACE_ROWS, sizeof INTERFACE_ROWS / sizeof INTERFACE_ROWS[0] },
	{ "menu    gamepadw", "Gamepad",
	  "Which button does what: the game's gamepad settings.", 0x1c0209u,
	  GAMEPAD_ROWS, sizeof GAMEPAD_ROWS / sizeof GAMEPAD_ROWS[0] },
	/* last: there only with mods or the addon host (g_npages) */
	{ "menu    addonw10", "Addons",
	  "Turn mods and the installed addons (Ashita, Windower and xi) on and off.",
	  0x1c0201u, ADDON_ROWS, ADDON_VIS },
};
enum {
	NPAGES = sizeof PAGES / sizeof PAGES[0],
	PAGE_DISPLAY = 0, /* the one the lobby's Config window opens */
	PAGE_GAMEPAD = NPAGES - 2, /* the one the game's Gamepad buttons open */
	PAGE_ADDONS = NPAGES - 1,
};

/*
 * The menu table has no free entry, but some entries the game never finds: the
 * second of two with the same name (the game only finds the first), or one
 * whose menu is in no DAT and that nothing opens. The pages share one, renamed
 * for a page and pointed at its handler as it opens (open_page). Only one page
 * is open at a time. The Advanced list takes another.
 */
typedef struct Spare {
	uint32_t at;
	const char *was; /* its name (a duplicate's: after one of the same) */
	int dup;
} Spare;

enum {
	PAGES_ENTRY = FFXI_MODERN_MENUS_DISPLAY, /* tkdebug dbdelsel */
	ADVANCED_ENTRY = FFXI_MODERN_MENUS_CONF1WIN, /* the second conf1win */
};

static const Spare SPARES[] = {
	{ PAGES_ENTRY, "tkdebug dbdelsel", 0 },
	{ ADVANCED_ENTRY, "menu    conf1win", 1 },
};

static int g_npages; /* all but Addons without mods or the addon host */
/* The pages with rows, as the Advanced list shows them. */
static int g_adv_page[NPAGES], g_nadv;
static int g_spr_track,
	g_spr_fill; /* a slider's hit area (nothing to see) and its fill */
/*
 * Addons' sprites: one per glyph (' ' + 1 to '~'), the kinds' words, "New", the
 * scroll bar's track and thumb (a 4-tall piece each, repeated down its length),
 * and the panel for each row count.
 */
static int g_spr_glyph[95], g_spr_kind[4], g_spr_new, g_spr_settings,
	g_spr_bar_track, g_spr_bar_thumb, g_addon_panel[ADDON_VIS + 1];
static uint32_t g_addon_layout[ADDON_VIS + 1], g_addon_size[ADDON_VIS + 1],
	g_addon_str[ADDON_VIS + 1];

/*
 * Config > Gamepad scrolls, like the Addons page, when it is taller than the
 * interface. It shows as many rows as fit, with a layout for each count from
 * SCROLL_MIN. Every row is an item that only holds the cursor. scroll_draw
 * draws each row's content every frame from the top row: a group's name, or a
 * row's bullet, words, box and value. The cursor skips the groups' names.
 */
enum {
	SCROLL_MIN = 6,
};
typedef struct Scroll {
	int vis, top, cursor,
		dir; /* rows shown (0: all, no scrolling), the first, the cursor's item last frame, its way */
	uint32_t bar; /* the window whose scroll bar is the game's */
	int panel[MAX_ROWS + 1];
	uint32_t layout[MAX_ROWS + 1], size[MAX_ROWS + 1], str[MAX_ROWS + 1];
	int spr_bullet, spr_box, spr_rule;
} Scroll;
static Scroll g_gp; /* Config > Gamepad's */
static int
	g_spr_blank; /* nothing to see: what a hidden item of the game's draws */
static int g_spr_listen,
	g_spr_listen_button; /* a stick or button row's box while it records: what to do */
/*
 * Config > Advanced: its item in the Config list, and its list's title tab
 * (where its bar is).
 */
static int g_spr_main, g_spr_adv_title, g_adv_tab_x, g_adv_tab_w;
enum {
	ADV_X = 384, /* the list's window, where and as wide as the Config list's */
	ADV_Y = 48,
	ADV_W = 112,
};

static int row_top(int r)
{
	return TITLE_H + r * ROW_H;
}

/*
 * A row's buttons: as wide as its longest word needs, at least the game's small
 * or middling width.
 */
static void layout_items(Page *p)
{
	p->nitems = 0, p->w = MIN_W, p->cx = 150;
	for (int r = 0; r < p->nrows; ++r)
		if (p->rows[r].kind != HEADER &&
		    32 + text_width(p->rows[r].label) + 24 > p->cx)
			p->cx = 32 + text_width(p->rows[r].label) + 24;
	for (int r = 0; r < p->nrows; ++r) {
		const Row *row = &p->rows[r];
		p->row_item[r] = p->nitems;
		if (row->kind == HEADER)
			continue;
		if (row->kind == SLIDER)
			p->items[p->nitems++] =
				(Item){ r, -1, p->cx + 32, TRACK_W, 0 };
		else if (row->kind == PICK) {
			p->items[p->nitems++] =
				(Item){ r, -1, p->cx + 32, TRACK_W, 0 };
			if (p->cx + 32 + TRACK_W + 16 > p->w)
				p->w = p->cx + 32 + TRACK_W + 16;
		} else if (row->kind == LIST) {
			const List *l = list_of(row->key);
			int widest = 0;
			for (int i = 0; l && i < l->n; ++i)
				widest = text_width(l->text[i]) > widest ?
						 text_width(l->text[i]) :
						 widest;
			p->items[p->nitems++] =
				(Item){ r, -1, p->cx + 32, TRACK_W, 0 };
			if (p->cx + LIST_VALUE_X + widest + 16 > p->w)
				p->w = p->cx + LIST_VALUE_X + widest + 16;
		} else {
			int n = options(row), w = n > 3 ? 52 : 64;
			for (int o = 0; o < n; ++o)
				if (text_width(row->opt[o]) + 20 > w)
					w = (text_width(row->opt[o]) + 21) & ~1;
			for (int o = 0; o < n; ++o)
				p->items[p->nitems++] =
					(Item){ r, o, p->cx + o * (w + 12), w,
						0 };
			if (p->cx + n * (w + 12) + 12 > p->w)
				p->w = p->cx + n * (w + 12) + 12;
		}
	}
	if (p->rows == ADDON_ROWS) /* a row's kind and New */
		p->w += text_width("Windower") + 8 + text_width("New") + 16;
	p->row_item[p->nrows] = p->nitems;
	p->h = TITLE_H + p->nrows * ROW_H + 8;
}

/* 1 if item i is an addon's Settings button, which addons_draw draws. */
static int addon_settings(const Page *p, int i)
{
	return p->rows == ADDON_ROWS && p->items[i].opt == ADDON_SETTINGS;
}

/*
 * A page's sprites. First its panel, like the Config pages': the theme's
 * background darkening downward, the title strip fading to red, a bullet per
 * row, the buttons' shadows, the sliders' tracks. Then each row's words
 * separately (a sprite holds at most 255 parts), a row's underline, a list's
 * values, then a button per item.
 */
static int panel_sprite(const Page *p, int nrows)
{
	int i = sprite_begin(), h = TITLE_H + nrows * ROW_H + 8;
	const uint32_t bg[4] = { WHITE, WHITE, 0x40404040u, 0x40404040u };
	part4(0, 0, p->w, h, p->w, h, 0, 0, bg, M_PANEL, NEWTEX);
	const uint32_t strip[4] = { 0x7f7f7f20u, 0x7f404010u, 0x7f7f7f20u,
				    0x7f404010u };
	/*
	 * A full Addons page may have the game's scroll bar down its right
	 * edge, title strip included (known only when the list turns out longer
	 * than the page, as it opens). The strip stops short of it, or it would
	 * show through the bar's track.
	 */
	int strip_w = p == &PAGES[PAGE_ADDONS] && nrows == ADDON_VIS ?
			      p->w - SCROLL_BAR_W :
			      p->w;
	part4(0, 4, strip_w, 20, 64, 8, 0, 0, strip, M_ITEM, GAUGE);
	words(8, 6, p->title, 0);
	const uint32_t rule[4] = { 0x7f7f7f10u, 0x7f404000u, 0x7f7f7f10u,
				   0x7f404000u };
	for (int r = 0; r < nrows; ++r) {
		int y = row_top(r);
		if (p->rows[r].kind == HEADER) {
			/*
			 * A group's name, over a strip that fades out like the
			 * title's.
			 */
			part4(8, y + 2, p->w - 8, y + 16, 64, 8, 0, 0, rule,
			      M_ITEM, GAUGE);
			continue;
		}
		part(20, y + 4, 28, y + 12, 8, 8, 0, 8, WHITE, M_GAUGE, GAUGE);
		int tx = p->cx + 32;
		if (p->rows[r].kind == SLIDER || p->rows[r].kind == LIST) {
			part(tx - 8, y, tx, y + 16, 4, 8, 0, 8, WHITE, M_GAUGE,
			     GAUGE);
			part(tx + TRACK_W, y, tx + TRACK_W + 8, y + 16, 4, 8, 4,
			     8, WHITE, M_GAUGE, GAUGE);
			part(tx, y, tx + TRACK_W, y + 16, 64, 8, 0, 0, SHADOW,
			     M_ITEM, GAUGE);
		} else if (p->rows[r].kind == PICK) {
			/*
			 * A box with an arrow at each end. page_draw draws the
			 * value in it.
			 */
			part(tx, y, tx + TRACK_W, y + 16, 64, 8, 0, 0, SHADOW,
			     M_ITEM, GAUGE);
			words(tx + 4, y + 2, "<", 0);
			words(tx + TRACK_W - 4 - text_width(">"), y + 2, ">",
			      0);
		}
	}
	for (int k = 0; k < p->row_item[nrows]; ++k)
		if (p->items[k].opt >= 0 && !addon_settings(p, k))
			pill(p->items[k].x + 2, row_top(p->items[k].row) + 2,
			     p->items[k].w, PILL_SHADOW, M_PANEL);
	return i;
}

/*
 * A scrolling page's panel for nrows rows: its background and title. The rows
 * are drawn each frame.
 */
static int scroll_panel_sprite(const Page *p, int nrows)
{
	int i = sprite_begin(), h = TITLE_H + nrows * ROW_H + 8;
	const uint32_t bg[4] = { WHITE, WHITE, 0x40404040u, 0x40404040u };
	part4(0, 0, p->w, h, p->w, h, 0, 0, bg, M_PANEL, NEWTEX);
	const uint32_t strip[4] = { 0x7f7f7f20u, 0x7f404010u, 0x7f7f7f20u,
				    0x7f404010u };
	part4(0, 4, p->w - SCROLL_BAR_W, 20, 64, 8, 0, 0, strip, M_ITEM,
	      GAUGE); /* short of the scroll bar */
	words(8, 6, p->title, 0);
	return i;
}

static void page_sprites(Page *p)
{
	p->spr_panel = panel_sprite(p, p->nrows);
	p->spr_caption = S.sprites;
	for (int r = 0; r < p->nrows; ++r) {
		sprite_begin();
		if (p->rows[r].kind == HEADER) {
			words_in(12, 2, p->rows[r].label, HEADER_COL);
			continue;
		}
		words(32, 2, p->rows[r].label, 0);
		if (p->rows[r].kind == SLIDER || p->rows[r].kind == LIST)
			words(p->cx, 2, "Min", 0),
				words(p->cx + 32 + TRACK_W + 12, 2, "Max", 0);
	}
	for (int r = 0; r < p->nrows; ++r) {
		p->spr_line[r] = -1;
		if (p->rows[r].kind != SLIDER && p->rows[r].kind != LIST &&
		    p->rows[r].kind != PICK && p->rows[r].kind != HEADER)
			p->spr_line[r] =
				underline_sprite(p->items[p->row_item[r]].w);
	}
	for (int i = 0; i < p->nitems; ++i)
		if (addon_settings(p, i))
			p->items[i].sprite = g_spr_blank;
		else if (p->items[i].opt >= 0)
			p->items[i].sprite = button_sprite(
				p->rows[p->items[i].row].opt[p->items[i].opt],
				p->items[i].w);
		else
			p->items[i].sprite = g_spr_track;
	p->spr_config = button_sprite(p->title, 88);
}

/*
 * A list's values, each drawn after the slider's Max by PAGE_MARK at the item's
 * x + 0x25, y + 4 (the item is the track, 32 right of the controls' column).
 */
static void list_sprites(List *l)
{
	for (int i = 0; i < l->n; ++i) {
		l->spr[i] = sprite_begin();
		if (l == &g_pad || l == &g_reset ||
		    l == &g_pmap_axis) /* a PICK row's: centred in its box */
			words((TRACK_W - text_width(l->text[i])) / 2 - 0x25,
			      2 - 4, l->text[i], 0);
		else
			words(LIST_VALUE_X - 32 - 0x25, 2 - 4, l->text[i], 0);
	}
}

#ifdef FFXI_WII
static int build_sheet(void)
{
	sheet_start();
#else
static int build_sheet(void)
{
	S.n = 0, S.sprites = 0, S.overflow = 0;
#endif
	put(SHEET_NAME, 16);
	put("\x06", 1);
	put(NEWTEX, 16), put(GAUGE, 16), put(BUTTONTO, 16), put(FONT, 16),
		put(HFR1, 16), put(MENU2FON, 16);
	size_t count = S.n;
	put("\0\0", 2);
	g_spr_track = sprite_begin();
	part(0, 0, TRACK_W, 16, 64, 8, 0, 0, 0x7f7f7f00u, M_ITEM, GAUGE);
	g_spr_fill = sprite_begin();
	part(0, 2, TRACK_W, 14, 64, 6, 0, 1, 0x60607f7fu, M_GAUGE, GAUGE);
	g_spr_blank = sprite_begin();
	part(0, 0, 1, 1, 1, 1, 0, 0, 0x7f7f7f00u, M_ITEM, GAUGE);
	for (int k = 0; k < NPAGES; ++k) {
		if (!PAGES[k].nrows)
			continue;
		layout_items(&PAGES[k]);
		page_sprites(&PAGES[k]);
	}
	const Page *ap = &PAGES[PAGE_ADDONS];
	for (int k = 1; k < ADDON_VIS; ++k)
		g_addon_panel[k] = panel_sprite(ap, k);
	g_addon_panel[ADDON_VIS] = ap->spr_panel;
	{
		const Page *gp = &PAGES[PAGE_GAMEPAD];
		for (int v = SCROLL_MIN; v < gp->nrows; ++v)
			g_gp.panel[v] = scroll_panel_sprite(gp, v);
		g_gp.spr_bullet = sprite_begin();
		part(20, 4, 28, 12, 8, 8, 0, 8, WHITE, M_GAUGE, GAUGE);
		g_gp.spr_box =
			sprite_begin(); /* as panel_sprite's PICK box, at its row's controls */
		part(0, 0, TRACK_W, 16, 64, 8, 0, 0, SHADOW, M_ITEM, GAUGE);
		words(4, 2, "<", 0);
		words(TRACK_W - 4 - text_width(">"), 2, ">", 0);
		g_gp.spr_rule = sprite_begin();
		const uint32_t rule[4] = { 0x7f7f7f10u, 0x7f404000u,
					   0x7f7f7f10u, 0x7f404000u };
		part4(8, 2, gp->w - 8, 16, 64, 8, 0, 0, rule, M_ITEM, GAUGE);
	}
	for (int c = 0; c < 95; ++c) {
		char one[2] = { (char)(' ' + 1 + c), 0 };
		g_spr_glyph[c] = sprite_begin();
		words(0, 0, one, 0);
	}
	static const char *const KINDS[4] = { "xi", "Ashita", "Windower",
					      "Mod" };
	for (int k = 0; k < 4; ++k) {
		g_spr_kind[k] = sprite_begin();
		words_in(0, 0, KINDS[k], 0x5a5a5a7fu);
	}
	g_spr_new = sprite_begin();
	words_in(0, 0, "New", 0x7f6c207fu);
	const Item *last = &ap->items[ADDON_SETTINGS];

	g_spr_settings = sprite_begin();
	pill(2, 2, last->w, PILL_SHADOW, M_PANEL);
	pill(0, 0, last->w, PILL_COL, M_ITEM);
	words(5, 1, "Settings", 1);
	g_spr_bar_track = sprite_begin();
	part(0, 0, 6, 4, 64, 8, 0, 0, 0x7f7f7f20u, M_ITEM, GAUGE);
	g_spr_bar_thumb = sprite_begin();
	part(0, 0, 6, 4, 64, 6, 0, 1, 0x60607f7fu, M_GAUGE, GAUGE);
	list_sprites(&g_res);
	list_sprites(&g_scale);
	list_sprites(&g_pad);
	list_sprites(&g_pmap_axis);
	list_sprites(&g_reset);
	g_spr_listen =
		sprite_begin(); /* as a PICK row's value, centred in its box */
	words((TRACK_W - text_width("Push the stick...")) / 2 - 0x25, 2 - 4,
	      "Push the stick...", 0);
	g_spr_listen_button = sprite_begin();
	words((TRACK_W - text_width("Press a button...")) / 2 - 0x25, 2 - 4,
	      "Press a button...", 0);
	g_spr_main = button_sprite("Advanced", 88);
	g_spr_adv_title =
#ifdef FFXI_WII
		title_sprite("Advanced", ADV_W, &g_adv_tab_x, &g_adv_tab_w);
	if (!S.overflow) {
		S.p[count] = (uint8_t)S.sprites;
		S.p[count + 1] = (uint8_t)(S.sprites >> 8);
	}
#else
		title_sprite("Advanced", ADV_W, &g_adv_tab_x, &g_adv_tab_w);
	S.p[count] = (uint8_t)S.sprites,
	S.p[count + 1] = (uint8_t)(S.sprites >> 8);
#endif
	return !S.overflow;
}

/*
 * The row of items dir rows (1 down, -1 up) from row r among the first rows.
 * Wraps past the ends and skips the groups' names.
 */
static int item_row(const Page *p, int r, int dir, int rows)
{
	for (int k = 0; k < rows; ++k) {
		r = (r + dir + rows) % rows;
		if (p->row_item[r + 1] > p->row_item[r])
			break;
	}
	return r;
}

/* The item of row r nearest x across. */
static int nearest(const Page *p, int r, int x)
{
	int best = p->row_item[r];
	for (int i = p->row_item[r]; i < p->row_item[r + 1]; ++i)
		if (abs(p->items[i].x - x) < abs(p->items[best].x - x))
			best = i;
	return best;
}

/*
 * A page's layout for its first nrows rows, under that panel and name. The
 * panel holds the cursor. Each option is a button and each range a slider. Up
 * and down go to the nearest item in the next row, left and right along the
 * row. Each row's words are a part that takes no cursor (like the Config list's
 * title tab). With scroll, up from the top row and down from the bottom one
 * stay put (page_input scrolls).
 */
static uint8_t *page_layout_rows(const Page *p, int rows, int panel,
				 const char *name, int scroll, size_t *out_size)
{
	const Ref window[2] = { { 0, panel, SHEET_NAME },
				{ 6, 0, "anc     anc_s   " } };
	static const uint8_t NONE[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
	int nitems = p->row_item[rows], n = nitems + rows;
	uint8_t *dst = calloc(1, 0x20 + 96 + (size_t)n * 64);
	if (!dst)
		return NULL;
	memcpy(dst, name, 16);
	dst[0x10] = 1, dst[0x11] = (uint8_t)n;
	size_t to = 0x20;
	to += block(dst + to, PAGE_X, PAGE_Y, p->w, TITLE_H + rows * ROW_H + 8,
		    -1, NULL, window, 2, "-1", "-1", 0);
	for (int i = 0; i < nitems; ++i) {
		const Item *it = &p->items[i];
		int r = it->row, first = p->row_item[r],
		    across = p->row_item[r + 1] - first, k = i - first;
		uint8_t links[6] = {
			(uint8_t)((i + nitems - 1) % nitems + 1),
			(uint8_t)((i + 1) % nitems + 1),
			(uint8_t)(scroll && r == 0 ?
					  i + 1 :
					  nearest(p, item_row(p, r, -1, rows),
						  it->x) +
						  1),
			(uint8_t)(scroll && r == rows - 1 ?
					  i + 1 :
					  nearest(p, item_row(p, r, 1, rows),
						  it->x) +
						  1),
			(uint8_t)(first + (k + 1) % across + 1),
			(uint8_t)(first + (k + across - 1) % across + 1)
		};
		Ref ref = { 0, it->sprite, SHEET_NAME };
		to += block(dst + to, it->x, row_top(r), it->w, 16, i + 1,
			    links, &ref, 1, "-1", "-1", 0);
	}
	for (int r = 0; r < rows; ++r) {
		Ref ref = { 0, p->spr_caption + r, SHEET_NAME };
		to += block(dst + to, 0, row_top(r), 16, 16, nitems + 1 + r,
			    NONE, &ref, 1, "-1", "-1", 0);
	}
	*out_size = to;
	return dst;
}

static uint8_t *page_layout(const Page *p, size_t *out_size)
{
	return page_layout_rows(p, p->nrows, p->spr_panel, p->name, 0,
				out_size);
}

/*
 * A scrolling page's layout for vis rows: one item per row at its controls,
 * none of them drawn (scroll_draw draws them). Up from the top row and down
 * from the bottom one stay put (page_input scrolls).
 */
static uint8_t *scroll_layout(const Page *p, int vis, int panel,
			      const char *name, size_t *out_size)
{
	const Ref window[2] = { { 0, panel, SHEET_NAME },
				{ 6, 0, "anc     anc_s   " } };
	uint8_t *dst = calloc(1, 0x20 + 96 + (size_t)vis * 64);
	if (!dst)
		return NULL;
	memcpy(dst, name, 16);
	dst[0x10] = 1, dst[0x11] = (uint8_t)vis;
	size_t to = 0x20;
	to += block(dst + to, PAGE_X, PAGE_Y, p->w, TITLE_H + vis * ROW_H + 8,
		    -1, NULL, window, 2, "-1", "-1", 0);
	for (int i = 0; i < vis; ++i) {
		uint8_t self = (uint8_t)(i + 1);
		const uint8_t links[6] = { (uint8_t)((i + vis - 1) % vis + 1),
					   (uint8_t)((i + 1) % vis + 1),
					   i == 0 ? self : (uint8_t)i,
					   i == vis - 1 ? self :
							  (uint8_t)(i + 2),
					   self,
					   self };
		Ref ref = { 0, g_spr_track, SHEET_NAME };
		to += block(dst + to, p->cx + 32, row_top(i), TRACK_W, 16,
			    i + 1, links, &ref, 1, "-1", "-1", 0);
	}
	*out_size = to;
	return dst;
}

/*
 * The Config list with Advanced after its last item. Every block stays as it
 * is, the window grows taller, ours is linked between the last item and the
 * first, and the title tab is renumbered after it.
 */
static uint8_t *config_layout(size_t *out_size)
{
	size_t size;
	uint8_t *src = dat_layout(CONFIG_NAME, &size);
	if (!src)
		return NULL;
	int count = src[0x11];
	uint8_t *dst = calloc(1, size + 128 * CONFIG_OURS);
	size_t at = 0x20, to = 0x20;
	memcpy(dst, src, 0x20);
	int last = 0, lastx = 0, lasty = -1, lastw = 0, lasth = 0, ok = 1;
	for (int b = -1; b < count; ++b) {
		size_t n = at + 0x20 <= size ? (size_t)r16(src + at) : 0;
		if (n < 0x20 || at + n > size) {
			ok = 0;
			break;
		}
		if (b >= 0 && src[at + 0x15] == 0xFF) {
			/* The title tab: ours goes in before it. */
			for (int k = 0; k < CONFIG_OURS; ++k) {
				int id = last + 1 + k, up = id - 1,
				    down = k + 1 < CONFIG_OURS ? id + 1 : 1;
				uint8_t links[6] = { (uint8_t)up, (uint8_t)down,
						     (uint8_t)up, (uint8_t)down,
						     (uint8_t)id, (uint8_t)id };
				Ref ref = { 0, g_spr_main, SHEET_NAME };
				to += block(dst + to, lastx,
					    lasty + lasth * (k + 1), lastw,
					    lasth, id, links, &ref, 1, "-1",
					    "-1", 0);
			}
			memcpy(dst + to, src + at, n);
			w16(dst + to + 0x12, last + CONFIG_OURS + 1);
		} else {
			memcpy(dst + to, src + at, n);
			if (b < 0) {
				/*
				 * The window: taller, its frame one button well
				 * more ("comwin" sprite k has k + 1).
				 */
				w16(dst + to + 0xc,
				    r16(dst + to + 0xc) + 16 * CONFIG_OURS);
				if (dst[to + 0x14] >= 1 &&
				    !memcmp(dst + to + 0x24, "menu    comwin  ",
					    16))
					w16(dst + to + 0x22,
					    r16(dst + to + 0x22) + CONFIG_OURS);
			} else if (r16(src + at + 4) > lasty)
				last = r16(src + at + 0x12),
				lastx = r16(src + at + 2),
				lasty = r16(src + at + 4),
				lastw = r16(src + at + 0xa),
				lasth = r16(src + at + 0xc);
		}
		to += n;
		at += n;
	}
	free(src);
	if (!ok || last != CONFIG_ITEMS) {
		free(dst);
		return NULL;
	}
	dst[0x11] = (uint8_t)(count + CONFIG_OURS);
	/* The last item leads down to ours, the first up to it. */
	at = 0x20 + (size_t)r16(dst + 0x20);
	for (int b = 0; b < count + CONFIG_OURS;
	     ++b, at += (size_t)r16(dst + at)) {
		int id = r16(dst + at + 0x12);
		if (id == last)
			dst[at + 0x16] = dst[at + 0x18] = (uint8_t)(last + 1);
		if (id == 1)
			dst[at + 0x15] = dst[at + 0x17] =
				(uint8_t)(last + CONFIG_OURS);
	}
	*out_size = to;
	return dst;
}

static const char ADV_NAME[] = "menu    advancew";

/*
 * Advanced's list, drawn like the Config list in the same place: its frame with
 * a well per button, a button per page, its title tab.
 */
static uint8_t *adv_layout(size_t *out_size)
{
	static const uint8_t NONE[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
	int n = g_nadv;
	const Ref window[2] = { { 0, n - 1, "menu    comwin  " },
				{ 6, 0, "anc     anc_s   " } };
	uint8_t *dst = calloc(1, 0x20 + 96 + (size_t)(n + 1) * 64);
	if (!dst)
		return NULL;
	memcpy(dst, ADV_NAME, 16);
	dst[0x10] = 1, dst[0x11] = (uint8_t)(n + 1);
	size_t to = 0x20;
	to += block(dst + to, ADV_X, ADV_Y, ADV_W, 6 + 16 * n + 4, -1, NULL,
		    window, 2, "-1", "-1", 1);
	for (int k = 0; k < n; ++k) {
		uint8_t up = (uint8_t)((k + n - 1) % n + 1),
			down = (uint8_t)((k + 1) % n + 1),
			id = (uint8_t)(k + 1);
		const uint8_t links[6] = { up, down, up, down, id, id };
		Ref item = { 0, PAGES[g_adv_page[k]].spr_config, SHEET_NAME };

		to += block(dst + to, 16, 6 + 16 * k, 88, 16, k + 1, links,
			    &item, 1, "-1", "-1", 0);
	}
	Ref tab = { 0, g_spr_adv_title, SHEET_NAME };
	size_t at = to;
	to += block(dst + to, 0, 0, g_adv_tab_w, 11, n + 1, NONE, &tab, 1, "-1",
		    "-1", 0);
	w16(dst + at + 0xe, g_adv_tab_x), w16(dst + at + 0x10, -3);
	*out_size = to;
	return dst;
}

/* The handlers */

static uint32_t g_config_slots[VTBL_SLOTS]; /* the Config list's own */
static uint32_t g_adv_guest, g_adv_str, g_adv_help,
	g_adv_title; /* Config > Advanced's list: its layout, name, item's help, title */
static void lobby_input(Guest *g);
static void lobby_setup(void);
static uint32_t g_scratch; /* guest memory for a name and a cursor */
static uint32_t g_sheet_guest, g_config_guest,
	g_config_size; /* the game keeps pointers into these */

static uint32_t window_of(uint32_t handler)
{
	return rd32(handler + 8);
}

static uint32_t find_sheet(void)
{
	memcpy(GUEST_PTR(g_scratch + 16), SHEET_NAME, 16);
	return guest_thiscall(SHEET_FIND, SHEETS, 1,
			      (uint32_t[]){ g_scratch + 16 });
}

static int g_nsprites; /* our sheet's */

/* One of our sprites, as the game holds it. */
static uint32_t sprite(int i)
{
	uint32_t sheet = find_sheet(), list = sheet ? rd32(sheet) : 0;
	return list && i >= 0 && i < g_nsprites ?
		       rd32(list + 4u * (uint32_t)i) :
		       0;
}

/*
 * Shows item's help in the game's help line while the cursor is on it. The game
 * reads it as the cursor moves. If the cursor is already there (a page just
 * opened), the line is rebuilt now.
 */
static void help(uint32_t window, int item, uint32_t str)
{
	uint32_t part = window ?
				guest_thiscall(WINDOW_PART, window, 1,
					       (uint32_t[]){ (uint32_t)item }) :
				0;
	if (part && rd32(part + 0x4c) != str) {
		wr8(part + 0x4a, 1);
		wr32(part + 0x4c, str);
		if (g_help_ok && (int16_t)rd16(window + 0x4c) == item)
			guest_thiscall(WINDOW_HELP, window, 0, NULL);
	}
}

static Page *page_of(uint32_t handler)
{
	for (int k = 0; k < NPAGES; ++k)
		if (PAGES[k].handler == handler)
			return &PAGES[k];
	return NULL;
}

/* Config > Addons */

/*
 * Rereads the folders and resets the list to its start. Returns the name of the
 * layout with as many rows as needed, to open it by.
 */
static uint32_t addons_open(void)
{
	Page *p = &PAGES[PAGE_ADDONS];
	g_addon_n = g_addons->scan();
	int rows = g_addon_n < 1	 ? 1 :
		   g_addon_n > ADDON_VIS ? ADDON_VIS :
					   g_addon_n;
	g_addon_top = 0, g_addon_cursor = 0, g_addon_bar = 0;
	p->nrows = rows, p->nitems = p->row_item[rows],
	p->h = TITLE_H + rows * ROW_H + 8;
	return g_addon_str[rows];
}

/*
 * Config > Gamepad as tall as the interface allows, above the help line at its
 * foot. All of it if it fits, else the layout of the rows that do, from the
 * top.
 */
static uint32_t scroll_open(Page *p)
{
	int room = (g_menu_h > 0 ? g_menu_h : 540) - PAGE_Y - TITLE_H - 8 - 72,
	    vis = room / ROW_H;
	g_gp.top = 0, g_gp.cursor = 0, g_gp.dir = 1, g_gp.bar = 0;
	g_gp.vis = vis >= p->nrows ? 0 : vis < SCROLL_MIN ? SCROLL_MIN : vis;
	return g_gp.vis ? g_gp.str[g_gp.vis] : p->str_name;
}

/*
 * Opens page k over what is open. The pages' menu table entry is renamed for it
 * (for Addons and Gamepad, the layout that fits), pointed at its handler, then
 * opened by that name.
 */
static void open_page(int k)
{
	Page *p = &PAGES[k];
	uint32_t name = k == PAGE_ADDONS  ? addons_open() :
			k == PAGE_GAMEPAD ? scroll_open(p) :
					    p->str_name;
	uint8_t *e = GUEST_PTR(PAGES_ENTRY);
	memcpy(e, GUEST_PTR(name), 16);
	memset(e + 16, 0, 16);
	wr32(PAGES_ENTRY + 0x20, p->global);
	wr32(PAGES_ENTRY + 0x24, 0x20000u);
	wr32(PAGES_ENTRY + 0x28, p->modes);
	guest_thiscall(MENU_OPEN, MGR, 3, (uint32_t[]){ name, 1, 0 });
}

static void draw_tinted(uint32_t list, int spr, int x, int y, uint32_t argb)
{
	uint32_t s = list && spr >= 0 && spr < g_nsprites ?
			     rd32(list + 4u * (uint32_t)spr) :
			     0;
	if (s)
		guest_thiscall(SPRITE_DRAW, s, 5,
			       (uint32_t[]){ (uint32_t)x, (uint32_t)y, argb, 0,
					     0 });
}

static void draw_at(uint32_t list, int spr, int x, int y)
{
	draw_tinted(list, spr, x, y, 0x80808080u);
}

/*
 * Draws s a glyph at a time from x, no wider than w (cut short with "..").
 * Returns its width.
 */
static int draw_text(uint32_t list, const char *s, int x, int y, int w)
{
	char buf[80];
	SDL_strlcpy(buf, s, sizeof buf);
	if (text_width(buf) > w) {
		size_t n = strlen(buf);
		while (n &&
		       (buf[n] = 0, text_width(buf) + text_width("..") > w))
			buf[--n] = 0;
		SDL_strlcat(buf, "..", sizeof buf);
	}
	int at = x;
	for (const char *c = buf; *c; ++c) {
		const Glyph *gl = glyph(*c);
		if (gl && *c > ' ' && *c < 127)
			draw_at(list, g_spr_glyph[*c - ' ' - 1], at, y);
		at += gl ? gl->w - 1 : 4; /* as words() */
	}
	return at - x;
}

/* The cursor leaves a Settings button that is not there for the row's OFF. */
static void settings_cursor(const Page *p, uint32_t window)
{
	int id = (int16_t)rd16(window + 0x4c), i;

	if (id < 1 || id > p->nitems || !addon_settings(p, id - 1))
		return;
	i = g_addon_top + p->items[id - 1].row;
	if (i < g_addon_n && g_addons->settings && g_addons->settings(i))
		return;
	guest_thiscall(WINDOW_CURSOR, window, 2,
		       (uint32_t[]){ (uint32_t)id - 1, 1 });
}

/*
 * Each frame: each row's addon name and kind (and New). When the list is longer
 * than the page, its place in the title strip and on a scroll bar (the game's,
 * else one drawn here).
 */
static void addons_draw(const Page *p, uint32_t window)
{
	uint32_t sheet = find_sheet(), list = sheet ? rd32(sheet) : 0;
	if (!list || !window)
		return;
	/* Item 1 follows the window; exclude its cursor and press offsets so the whole overlay stays put. */
	guest_thiscall(WINDOW_RECT, window, 4,
		       (uint32_t[]){ g_scratch + 48, 1, 0, 0 });
	int ox = (int16_t)rd16(g_scratch + 48) - p->items[0].x,
	    oy = (int16_t)rd16(g_scratch + 50) - row_top(0);
	for (int r = 0; r < p->nrows; ++r) {
		int i = g_addon_top + r, y = oy + row_top(r) + 2;
		if (i >= g_addon_n) {
			if (!g_addon_n)
				draw_text(list, "No addons installed", ox + 32,
					  y, p->cx + 200);
			continue;
		}
		draw_text(list, g_addons->name(i), ox + 32, y, p->cx - 32 - 8);
		const Item *last = &p->items[p->row_item[r + 1] - 1];
		const char *kind = g_addons->kind(i);
		int k = !strcmp(kind, "Ashita")	  ? 1 :
			!strcmp(kind, "Windower") ? 2 :
			!strcmp(kind, "Mod")	  ? 3 :
						    0,
		    kx = ox + last->x + last->w + 12;
		draw_at(list, g_spr_kind[k], kx, y);
		if (g_addons->is_new(i))
			draw_at(list, g_spr_new,
				kx + text_width("Windower") + 8, y);
		if (g_addons->settings && g_addons->settings(i))
			draw_tinted(list, g_spr_settings, ox + last->x, y - 2,
				    (int16_t)rd16(window + 0x4c) ==
						    p->row_item[r + 1] ?
					    CURSOR_TINT :
					    0x80808080u);
	}
	if (g_addon_n > p->nrows) {
		char where[32];
		SDL_snprintf(where, sizeof where, "%d-%d of %d",
			     g_addon_top + 1, g_addon_top + p->nrows,
			     g_addon_n);
		draw_text(list, where, ox + p->w - 14 - text_width(where),
			  oy + 6, 200);
		/*
		 * The game's scroll bar, like its Effects page's. Set up once
		 * per window and kept at the list's place.
		 */
		if (g_scroll_ok && g_addon_bar != window) {
			guest_thiscall(WINDOW_SCROLL, window, 2,
				       (uint32_t[]){ (uint32_t)g_addon_n,
						     (uint32_t)p->nrows });
			g_addon_bar = rd32(window + 0x88) ? window : 0;
		}
		uint32_t bar = g_addon_bar == window ? rd32(window + 0x88) : 0;
		if (bar)
			wr32(bar + 0x14, (uint32_t)g_addon_top);
		else {
			int x = ox + p->w - 12, top = oy + TITLE_H,
			    h = p->nrows * ROW_H - 6;
			int th = h * p->nrows / g_addon_n,
			    max = g_addon_n - p->nrows;
			th = th < 8 ? 8 : th;
			int ty = top + (h - th) * g_addon_top / max;
			for (int y = top; y < top + h; y += 4)
				draw_at(list,
					y >= ty && y < ty + th ?
						g_spr_bar_thumb :
						g_spr_bar_track,
					x, y);
		}
	}
	settings_cursor(p, window);
	g_addon_cursor = (int16_t)rd16(window + 0x4c);
}

/*
 * Up on the top row or down on the bottom one (the cursor stays, as their links
 * say): the list moves a row under it, or wraps to the other end with the
 * cursor.
 */
static void addons_scroll(const Page *p, uint32_t window, int id, int ev)
{
	if (!window || (int16_t)rd16(window + 0x4c) != id ||
	    g_addon_cursor != id)
		return; /* the cursor moved: not at an edge */
	int r = p->items[id - 1].row, rows = p->nrows,
	    max = g_addon_n > rows ? g_addon_n - rows : 0, to;
	if (ev == EV_UP && r == 0) {
		if (g_addon_top > 0) {
			g_addon_top--;
			return;
		}
		g_addon_top = max, to = rows - 1;
	} else if (ev == EV_DOWN && r == rows - 1) {
		if (g_addon_top < max) {
			g_addon_top++;
			return;
		}
		g_addon_top = 0, to = 0;
	} else
		return;
	int item = p->row_item[to] + (id - 1 - p->row_item[r]) + 1;
	if (item != id)
		guest_thiscall(WINDOW_CURSOR, window, 2,
			       (uint32_t[]){ (uint32_t)item, 1 });
	g_addon_cursor = item;
}

/*
 * A wheel step, like the game's Effects page. The list moves a row (not past
 * either end) and the cursor a row the other way, so it stays on its addon
 * until that addon leaves the page.
 */
static void addons_wheel(const Page *p, uint32_t window, int ev)
{
	int max = g_addon_n > p->nrows ? g_addon_n - p->nrows : 0,
	    step = ev == EV_WHEEL_DOWN ? 1 : -1;
	if (!window || g_addon_top + step < 0 || g_addon_top + step > max)
		return;
	g_addon_top += step;
	int id = (int16_t)rd16(window + 0x4c);
	if (id < 1 || id > p->nitems)
		return;
	int r = p->items[id - 1].row, to = r - step < 0		? 0 :
					   r - step >= p->nrows ? p->nrows - 1 :
								  r - step;
	int item = p->row_item[to] + (id - 1 - p->row_item[r]) + 1;
	if (item != id)
		guest_thiscall(WINDOW_CURSOR, window, 2,
			       (uint32_t[]){ (uint32_t)item, 1 });
	g_addon_cursor = item;
}

/*
 * Gamepad's Sticks: guest strings made at setup for the help line. The
 * controller's name, what to push while recording, and why nothing was
 * recorded.
 */
static uint32_t g_pmap_help, g_pmap_prompt[PADMAP_NCTL], g_pmap_none,
	g_pmap_missed, g_pad_prompt;
static int g_pmap_missed_ctl =
	-1; /* the row whose recording was cancelled: a stick's control, or PAD_ROW + its function */
static int g_pad_listen =
	-1; /* the game function whose button is being recorded, or -1 */
static int g_pmap_nopad_ctl =
	-1; /* the row selected to record with no controller connected (rec_key) */
enum {
	PAD_ROW = 1000,
};

/*
 * A row's recording key: a stick's control, PAD_ROW + function for a button
 * row, -1 for others.
 */
static int rec_key(const Row *row)
{
	int c = pmap_ctl(row->key);
	if (c >= 0)
		return c;
	return !strncmp(row->key, "@pad", 4) && row->key[4] >= '0' &&
			       row->key[4] <= '9' ?
		       PAD_ROW + atoi(row->key + 4) :
		       -1;
}

/*
 * An SDL gamepad button (padmap_button: SDL_GAMEPAD_BUTTON_COUNT and + 1 are
 * the triggers) as the game's map codes it (PAD_BUTTONS), or -1.
 */
static int pad_code(int b)
{
	switch (b) {
	case SDL_GAMEPAD_BUTTON_SOUTH:
		return 3;
	case SDL_GAMEPAD_BUTTON_EAST:
		return 0;
	case SDL_GAMEPAD_BUTTON_WEST:
		return 1;
	case SDL_GAMEPAD_BUTTON_NORTH:
		return 2;
	case SDL_GAMEPAD_BUTTON_LEFT_SHOULDER:
		return 8;
	case SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER:
		return 11;
	case SDL_GAMEPAD_BUTTON_LEFT_STICK:
		return 10;
	case SDL_GAMEPAD_BUTTON_RIGHT_STICK:
		return 13;
	case SDL_GAMEPAD_BUTTON_START:
		return 14;
	case SDL_GAMEPAD_BUTTON_BACK:
		return 15;
	case SDL_GAMEPAD_BUTTON_DPAD_UP:
		return 6;
	case SDL_GAMEPAD_BUTTON_DPAD_DOWN:
		return 7;
	case SDL_GAMEPAD_BUTTON_DPAD_LEFT:
		return 5;
	case SDL_GAMEPAD_BUTTON_DPAD_RIGHT:
		return 4;
	case SDL_GAMEPAD_BUTTON_COUNT:
		return 9;
	case SDL_GAMEPAD_BUTTON_COUNT + 1:
		return 12;
	default:
		return -1;
	}
}

/* The row recording now, as rec_key gives it, or -1. */
static int rec_now(void)
{
	int c = padmap_listening();
	return c < 0 ? -1 :
	       c == PADMAP_BUTTONS ?
		       (g_pad_listen >= 0 ? PAD_ROW + g_pad_listen : -1) :
		       c;
}
enum {
	PMAP_HELP_N = 200,
};

/* A scrolling page (Config > Gamepad) */

static uint32_t row_help(const Page *p, int r, int listening);

/* Moves the cursor to row r (not a group's name), scrolling to show it. */
static void scroll_to(const Page *p, uint32_t window, int r)
{
	Scroll *v = &g_gp;
	(void)p;
	if (r < v->top)
		v->top = r;
	if (r >= v->top + v->vis)
		v->top = r - v->vis + 1;
	int item = r - v->top + 1;
	if ((int16_t)rd16(window + 0x4c) != item)
		guest_thiscall(WINDOW_CURSOR, window, 2,
			       (uint32_t[]){ (uint32_t)item, 1 });
	v->cursor = item;
}

/*
 * Each frame: draws the rows from the top in the page's places (a group's name
 * over its rule, or a row's bullet, words, box and value), their help, and the
 * list's place (the title strip, a scroll bar).
 */
static void scroll_draw(Page *p, uint32_t self, uint32_t window, int listening)
{
	Scroll *v = &g_gp;
	uint32_t sheet = find_sheet(), list = sheet ? rd32(sheet) : 0;
	if (!list || !window)
		return;
	/*
	 * The cursor is on a group's name: move past it, the way it was going.
	 */
	int id = (int16_t)rd16(window + 0x4c);
	if (id >= 1 && id <= v->vis &&
	    p->rows[v->top + id - 1].kind == HEADER) {
		int r = v->top + id - 1;
		do
			r = (r + v->dir + p->nrows) % p->nrows;
		while (p->rows[r].kind == HEADER);
		scroll_to(p, window, r);
	}
	/*
	 * Item 1's place, without the cursor's and a press's offsets, is the
	 * rows' origin.
	 */
	guest_thiscall(WINDOW_RECT, window, 4,
		       (uint32_t[]){ g_scratch + 48, 1, 0, 0 });
	int ox = (int16_t)rd16(g_scratch + 48) - (p->cx + 32),
	    oy = (int16_t)rd16(g_scratch + 50) - row_top(0);
	for (int k = 0; k < v->vis; ++k) {
		int r = v->top + k, y = oy + row_top(k);
		const Row *row = &p->rows[r];
		if (row->kind == HEADER) {
			draw_at(list, v->spr_rule, ox, y);
			draw_at(list, p->spr_caption + r, ox, y);
			continue;
		}
		draw_at(list, v->spr_bullet, ox, y);
		draw_at(list, p->spr_caption + r, ox, y);
		draw_at(list, v->spr_box, ox + p->cx + 32, y);
		const List *l = list_of(row->key);
		int c = rec_key(row);
		uint32_t value =
			!l || !l->n ?
				0 :
				sprite(c >= 0 && c == listening ?
					       (c >= PAD_ROW ?
							g_spr_listen_button :
							g_spr_listen) :
					       l->spr[(int)get(row)]);
		if (value) {
			wr32(self + 0x14, value);
			guest_thiscall(PAGE_MARK, self, 3,
				       (uint32_t[]){ 0, (uint32_t)k + 1,
						     (uint32_t)k + 1 });
		}
		help(window, k + 1, row_help(p, r, listening));
	}
	char where[32];
	SDL_snprintf(where, sizeof where, "%d-%d of %d", v->top + 1,
		     v->top + v->vis, p->nrows);
	draw_text(list, where, ox + p->w - 14 - text_width(where), oy + 6, 200);
	if (g_scroll_ok && v->bar != window) {
		guest_thiscall(WINDOW_SCROLL, window, 2,
			       (uint32_t[]){ (uint32_t)p->nrows,
					     (uint32_t)v->vis });
		v->bar = rd32(window + 0x88) ? window : 0;
	}
	uint32_t bar = v->bar == window ? rd32(window + 0x88) : 0;
	if (bar)
		wr32(bar + 0x14, (uint32_t)v->top);
	else {
		int x = ox + p->w - 12, top = oy + TITLE_H,
		    h = v->vis * ROW_H - 6, max = p->nrows - v->vis;
		int th = h * v->vis / p->nrows;
		th = th < 8 ? 8 : th;
		int ty = top + (h - th) * v->top / (max > 0 ? max : 1);
		for (int yy = top; yy < top + h; yy += 4)
			draw_at(list,
				yy >= ty && yy < ty + th ? g_spr_bar_thumb :
							   g_spr_bar_track,
				x, yy);
	}
	v->cursor = (int16_t)rd16(window + 0x4c);
}

/*
 * Up on the top row or down on the bottom one (the cursor stays, as its links
 * say): the rows move one under it, or wrap to the other end. A wheel step
 * moves them one, not past either end.
 */
static void scroll_input(const Page *p, uint32_t window, int id, int ev)
{
	Scroll *v = &g_gp;
	int max = p->nrows - v->vis, k = id - 1;
	if (ev == EV_UP || ev == EV_DOWN)
		v->dir = ev == EV_UP ? -1 : 1;
	if (!window)
		return;
	if (ev == EV_WHEEL_UP || ev == EV_WHEEL_DOWN) {
		int step = ev == EV_WHEEL_DOWN ? 1 : -1;
		if (v->top + step >= 0 && v->top + step <= max)
			v->top += step, v->dir = step;
		return;
	}
	if ((int16_t)rd16(window + 0x4c) != id || v->cursor != id)
		return; /* the cursor moved: not at an edge */
	if (ev == EV_UP && k == 0) {
		if (v->top > 0)
			v->top--;
		else
			scroll_to(p, window, p->nrows - 1);
	} else if (ev == EV_DOWN && k == v->vis - 1) {
		if (v->top < max)
			v->top++;
		else
			v->top = 0, scroll_to(p, window, 0);
	}
}

/*
 * The Config list's select: ours opens the Advanced list, the rest go to the
 * game.
 */
static void config_input(Guest *g)
{
	uint32_t self = g->ecx, ev = ARG(0), item = ARG(1);
	if ((int16_t)ev == EV_SELECT && (int16_t)item == CONFIG_ITEMS + 1)
		guest_thiscall(MENU_OPEN, MGR, 3,
			       (uint32_t[]){ g_adv_str, 1, 0 });
	else if ((int16_t)ev == EV_SELECT && (int16_t)item == CONFIG_GAMEPAD)
		open_page(
			PAGE_GAMEPAD); /* the game's runs FFXiPadConfig.exe (101bcb60): Windows' alone */
	else
		guest_thiscall(g_config_slots[6], self, 2,
			       (uint32_t[]){ ev, item });
	RET(0, 2);
}

/* The Config list's drawing: our item's help. */
static void config_draw(Guest *g)
{
	uint32_t self = g->ecx;
	guest_thiscall(g_config_slots[4], self, 0, NULL);
	help(window_of(self), CONFIG_ITEMS + 1, g_adv_help);
	RET(0, 0);
}

/*
 * Escape while a stick row records (the keyboard's, or Android's Back) cancels
 * the recording. It and its release are kept from the game, which would close
 * the page (user32_key_filter).
 */
static int g_gp_open; /* Config > Gamepad is up */
static SDL_AtomicInt g_gp_want,
	g_menus_in; /* the touch controls' Pad: Gamepad opened (modern_frame), once the menus are in */

int modern_gamepad_open(void)
{
	return g_gp_open;
}

void modern_open_gamepad(void)
{
	if (SDL_GetAtomicInt(&g_menus_in))
		SDL_SetAtomicInt(&g_gp_want, 1);
}
static int
	g_gp_clear; /* Backspace or Delete on it: the row under the cursor to None (page_draw) */

static int
	g_pw_open; /* the Gamepad window (F12) is up: builds without Config > Advanced */
void modern_pad_window_set(int open);

static int pmap_key(int scancode, int down)
{
	static int held;
	/*
	 * F12 opens the Gamepad window on a client without Config > Advanced to
	 * hold Config > Gamepad. Escape closes it unless a button is being
	 * recorded (then it cancels the recording, below).
	 */
	if (!FFXI_MODERN && (scancode == SDL_SCANCODE_F12 ||
			     (scancode == SDL_SCANCODE_ESCAPE && g_pw_open &&
			      padmap_listening() < 0))) {
		if (down && !held)
			modern_pad_window_set(
				scancode == SDL_SCANCODE_F12 ? !g_pw_open : 0);
		held = down;
		return 1;
	}
	/*
	 * Backspace or Delete on Config > Gamepad clears the row under the
	 * cursor, and any recording.
	 */
	if (g_gp_open && (scancode == SDL_SCANCODE_BACKSPACE ||
			  scancode == SDL_SCANCODE_DELETE)) {
		if (down)
			g_gp_clear = 1;
		return 1;
	}
	if (scancode != SDL_SCANCODE_ESCAPE)
		return 0;
	if (down && padmap_listening() >= 0) {
		g_pmap_missed_ctl = rec_now();
		padmap_listen(-1), g_pad_listen = -1;
		return held = 1;
	}
	if (!down && held)
		return held = 0, 1;
	return 0;
}

#if FFXI_MODERN && !defined(FFXI_WII)
/*
 * Numeric keyboard input for the game's shared gil counter ("menu    moneyctr").
 * Offsets match CTkMenuMng, CTkMenuCtrlData, CTkMoneyCtrl and rem4line.
 */
enum {
	GIL_MGR_ACTIVE = 0x54, /* CTkMenuCtrlData* of the focused menu */
	GIL_MGR_BLOCKED = 0xb4, /* 1 while menu input is blocked */
	GIL_LOG_REM4 = 0x20, /* rem4line* inside the chat log handler */
	GIL_REM4_EXPANDED = 0x48, /* non-zero when expanded chat log is up */
	GIL_WIN_LAYOUT = 0x04, /* layout header (+0x46: 16-byte menu name) */
	GIL_WIN_HANDLER = 0x0c, /* menu handler object (CTkMoneyCtrl*) */
	GIL_WIN_STATE = 0x10, /* 0x0e while closing */
	GIL_WIN_LOCKOUT = 0x56, /* frames remaining before menu accepts input */
	GIL_WIN_CANCEL_ONLY = 0x5d, /* non-zero: only Cancel is accepted */
	GIL_WIN_HIDDEN = 0x70, /* non-zero: window hidden/suspended */
	GIL_LAYOUT_NAME = 0x46,
	GIL_MONEY_WIN = 0x08, /* back-pointer to CTkMenuCtrlData* */
	GIL_MONEY_STEP = 0x20, /* int32_t power of 10 (1..100000000) */
	GIL_MONEY_MAX = 0x24, /* int32_t upper limit */
	GIL_MONEY_VAL = 0x28, /* int32_t current gil value */
};

static struct gil_input g_gil;

static int gil_mapped(uint32_t addr, uint32_t len)
{
	if (addr < 0x10000u || !len || (uint64_t)addr + len > 0xFFF00000ull)
		return 0;
	for (uint32_t p = addr & ~0xFFFu;; p += 0x1000u) {
		if (!gwin_is_committed(p))
			return 0;
		if (p >= ((addr + len - 1u) & ~0xFFFu))
			return 1;
	}
}

static int gil_rem4_expanded(void)
{
	if (!gil_mapped(LOG_INST, 4u))
		return 0;
	uint32_t log = rd32(LOG_INST);

	if (!gil_mapped(log, GIL_LOG_REM4 + 4u))
		return 0;
	uint32_t rem4 = rd32(log + GIL_LOG_REM4);

	if (!gil_mapped(rem4, GIL_REM4_EXPANDED + 1u))
		return 0;
	return rd8(rem4 + GIL_REM4_EXPANDED) != 0;
}

static uint32_t gil_active(uint32_t *handler_out, int *blocked_out)
{
	if (blocked_out)
		*blocked_out = 0;
	if (!gil_mapped(MGR, GIL_MGR_BLOCKED + 1u))
		return 0;
	uint32_t win = rd32(MGR + GIL_MGR_ACTIVE);

	if (!gil_mapped(win, GIL_WIN_HIDDEN + 1u))
		return 0;
	if (rd32(win + GIL_WIN_STATE) == 0xeu)
		return 0;
	uint32_t layout = rd32(win + GIL_WIN_LAYOUT);

	if (!gil_mapped(layout, GIL_LAYOUT_NAME + 16u))
		return 0;
	if (memcmp(GUEST_PTR(layout + GIL_LAYOUT_NAME), "menu    moneyctr", 16))
		return 0;
	uint32_t handler = rd32(win + GIL_WIN_HANDLER);

	if (!gil_mapped(handler, GIL_MONEY_VAL + 4u) ||
	    rd32(handler + GIL_MONEY_WIN) != win)
		return 0;
	if (blocked_out)
		*blocked_out = rd8(MGR + GIL_MGR_BLOCKED) == 1 ||
			       rd8(win + GIL_WIN_HIDDEN) != 0 ||
			       rd8(win + GIL_WIN_CANCEL_ONLY) != 0 ||
			       (int16_t)rd16(win + GIL_WIN_LOCKOUT) > 0 ||
			       gil_rem4_expanded();
	if (handler_out)
		*handler_out = handler;
	return win;
}

static SDL_Keycode gil_resolved_key(SDL_Scancode sc, SDL_Keymod mod)
{
#if !defined(__SWITCH__) && !defined(__EMSCRIPTEN__) && !defined(FFXI_UWP)
	return SDL_GetKeyFromScancode(sc, mod, false);
#else
	(void)sc;
	(void)mod;
	return SDLK_UNKNOWN;
#endif
}

static void gil_sync(void)
{
	uint32_t handler = 0;
	uint32_t win = gil_active(&handler, NULL);
	int32_t val = win ? (int32_t)rd32(handler + GIL_MONEY_VAL) : 0;

	gil_input_sync(&g_gil, win, val);
}

static int gil_event(const void *sdl_event)
{
	const SDL_Event *e = (const SDL_Event *)sdl_event;

	switch (e->type) {
	case SDL_EVENT_WINDOW_FOCUS_LOST:
	case SDL_EVENT_KEY_UP:
		return gil_input_event(&g_gil, e, 0, 0, 0, NULL, NULL, 0,
				       SDLK_UNKNOWN, 0);
	case SDL_EVENT_TEXT_INPUT:
		if (!g_gil.eat_text)
			return 0;
		return gil_input_event(&g_gil, e, 0, 0, xi_chat_typing(), NULL,
				       NULL, 0, SDLK_UNKNOWN, 0);
	case SDL_EVENT_KEY_DOWN: {
		uint32_t handler = 0;
		int blocked = 0;
		uint32_t win = gil_active(&handler, &blocked);

		if (!win)
			return gil_input_event(&g_gil, e, 0, 0,
					       xi_chat_typing(), NULL, NULL, 0,
					       SDLK_UNKNOWN, 0);
		int32_t val = (int32_t)rd32(handler + GIL_MONEY_VAL);
		int32_t step = (int32_t)rd32(handler + GIL_MONEY_STEP);
		int32_t max = (int32_t)rd32(handler + GIL_MONEY_MAX);
		int32_t old_val = val, old_step = step;
		SDL_Keycode key = gil_resolved_key(e->key.scancode, e->key.mod);
		int taken = gil_input_event(&g_gil, e, win, blocked,
					    xi_chat_typing(), &val, &step, max,
					    key, gil_input_numpad_always());

		if (taken && (val != old_val || step != old_step)) {
			wr32(handler + GIL_MONEY_VAL, (uint32_t)val);
			wr32(handler + GIL_MONEY_STEP, (uint32_t)step);
		}
		return taken;
	}
	default:
		return 0;
	}
}
#endif

/*
 * The Gamepad window (F12), for builds without Config > Advanced: Config >
 * Gamepad's rows, drawn by the overlay (host/addons/gui.cpp xi_gui_gamepad).
 */
int modern_pad_window(void)
{
	return g_pw_open;
}

void modern_pad_window_set(int open)
{
	open = open != 0;
	if (open == g_pw_open)
		return;
	g_pw_open = open;
	padmap_listen(-1), g_pad_listen = -1;
	if (open)
		padmap_open();
	else
		padmap_close();
}

enum {
	PAD_NROWS = (int)(sizeof GAMEPAD_ROWS / sizeof GAMEPAD_ROWS[0]),
};

const char *modern_pad_row(int i, int *kind, const char **help)
{
	if (i < 0 || i >= PAD_NROWS)
		return NULL;
	const Row *r = &GAMEPAD_ROWS[i];
	int c = rec_key(r);
	*kind = r->kind == HEADER	    ? 0 :
		list_of(r->key) == &g_reset ? 3 :
		c >= PAD_ROW		    ? 1 :
					      2;
	*help = r->help;
	return r->label;
}

int modern_pad_choices(int i)
{
	int kind;
	const char *help;

	if (!modern_pad_row(i, &kind, &help) || !kind || kind == 3)
		return 0;
	return kind == 1 ? PAD_NBUTTONS : PADMAP_NAXIS_CHOICES;
}

const char *modern_pad_choice(int i, int c)
{
	int kind;
	const char *help;
	if (!modern_pad_row(i, &kind, &help) || !kind || c < 0 ||
	    c >= modern_pad_choices(i))
		return "";
	return kind == 1 ? PAD_BUTTONS[c].name : padmap_choice(1, c);
}

int modern_pad_get(int i)
{
	int c = i >= 0 && i < PAD_NROWS ? rec_key(&GAMEPAD_ROWS[i]) : -1;
	return c < 0 ? 0 : c >= PAD_ROW ? pad_get(c - PAD_ROW) : padmap_get(c);
}

void modern_pad_set(int i, int choice)
{
	int c = i >= 0 && i < PAD_NROWS ? rec_key(&GAMEPAD_ROWS[i]) : -1;

	if (c < 0) {
		if (i >= 0 && i < PAD_NROWS &&
		    list_of(GAMEPAD_ROWS[i].key) == &g_reset)
			pad_reset();
		return;
	}
	if (rec_now() == c)
		padmap_listen(-1), g_pad_listen = -1;
	if (c >= PAD_ROW)
		pad_set(c - PAD_ROW, choice);
	else
		padmap_set(c, choice);
}

/*
 * Records row i from the next button pressed (for a stick's row, the stick
 * pushed). -1 stops.
 */
void modern_pad_record(int i)
{
	int c = i >= 0 && i < PAD_NROWS ? rec_key(&GAMEPAD_ROWS[i]) : -1;
	padmap_listen(-1), g_pad_listen = -1;
	if (c < 0 || !padmap_open())
		return;
	if (c >= PAD_ROW)
		g_pad_listen = c - PAD_ROW, padmap_listen(PADMAP_BUTTONS);
	else
		padmap_listen(c);
}

int modern_pad_recording(void)
{
	int c = rec_now();
	for (int i = 0; c >= 0 && i < PAD_NROWS; ++i)
		if (rec_key(&GAMEPAD_ROWS[i]) == c)
			return i;
	return -1;
}

/*
 * Each frame the window is up: puts a recorded button into the game's map
 * (padmap applies a stick's).
 */
void modern_pad_window_frame(void)
{
	if (padmap_poll() > 0 && g_pad_listen >= 0) {
		int code = pad_code(padmap_button());
		for (int i = 1; code >= 0 && i < PAD_NBUTTONS; ++i)
			if (PAD_BUTTONS[i].code == code)
				pad_set(g_pad_listen, i);
		g_pad_listen = -1;
	}
}

const char *modern_pad_device(void)
{
	return padmap_open() ? padmap_device() : NULL;
}

static void page_open(Guest *g)
{
	if (page_of(g->ecx) == &PAGES[PAGE_GAMEPAD]) {
		g_pmap_missed_ctl = -1, g_gp_open = 1, g_gp_clear = 0;
		if (padmap_open() && g_pmap_help)
			SDL_snprintf(
				(char *)GUEST_PTR(g_pmap_help), PMAP_HELP_N,
				"%.60s: select, then push that stick. Backspace clears; left and right pick the axis.",
				padmap_device());
	}
	RET(0, 0);
}

static void page_close(Guest *g)
{
	Page *p = page_of(g->ecx);
	if (p == &PAGES[PAGE_ADDONS] && g_addons)
		g_addons->seen();
	if (p == &PAGES[PAGE_GAMEPAD])
		padmap_close(), g_gp_open = 0, g_pad_listen = -1;
	save();
	RET(0, 0);
}

/*
 * Each frame the page is up: the red line under each row's current choice, each
 * slider's fill and a list's value. Drawn as a Config page draws them, with our
 * sprites in the page's slots for them.
 */
static void page_draw(Guest *g)
{
	uint32_t self = g->ecx, window = window_of(self),
		 fill = sprite(g_spr_fill);
	Page *p = page_of(self);
	if (p == &PAGES[PAGE_ADDONS] && g_addons)
		addons_draw(p, window);
	int listening = -1;
	if (p == &PAGES[PAGE_GAMEPAD]) /* a stick being recorded */
	{
		/*
		 * Backspace or Delete sets the row under the cursor to None and
		 * stops a recording on it.
		 */
		if (g_gp_clear) {
			g_gp_clear = 0;
			int id = window ? (int16_t)rd16(window + 0x4c) : 0,
			    r = -1;
			if (g_gp.vis && id >= 1 && id <= g_gp.vis)
				r = g_gp.top + id - 1;
			else if (!g_gp.vis && id >= 1 && id <= p->nitems)
				r = p->items[id - 1].row;
			const Row *row = r >= 0 ? &p->rows[r] : NULL;
			int c = row ? rec_key(row) : -1;
			if (c >= 0) {
				padmap_listen(-1), g_pad_listen = -1,
						   g_pmap_missed_ctl = -1,
						   g_pmap_nopad_ctl = -1;
				if (c >= PAD_ROW)
					pad_set(c - PAD_ROW, 0); /* None */
				else
					padmap_set(c, 0);
			}
		}
		/*
		 * A button recorded for a game function goes into its map
		 * (SDL's button to the game's code).
		 */
		if (padmap_poll() > 0 && g_pad_listen >= 0) {
			int code = pad_code(padmap_button());
			for (int i = 1; code >= 0 && i < PAD_NBUTTONS; ++i)
				if (PAD_BUTTONS[i].code == code)
					pad_set(g_pad_listen, i);
			g_pad_listen = -1;
		}
		listening = rec_now();
		if (g_gp.vis) {
			scroll_draw(p, self, window, listening);
			RET(0, 0);
			return;
		}
	}
	for (int r = 0; p && r < p->nrows; ++r) {
		const Row *row = &p->rows[r];
		uint32_t id = (uint32_t)p->row_item[r] + 1;
		const List *l = list_of(row->key);
		if (row->kind == HEADER)
			continue;
		if (row->kind == PICK && l && l->n) {
			int c = rec_key(row);
			uint32_t value = sprite(
				c >= 0 && c == listening ?
					(c >= PAD_ROW ? g_spr_listen_button :
							g_spr_listen) :
					l->spr[(int)get(row)]);
			if (value) {
				wr32(self + 0x14, value);
				guest_thiscall(PAGE_MARK, self, 3,
					       (uint32_t[]){ 0, id, id });
			}
		} else if (row->kind == LIST && l && l->n) {
			int at = (int)get(row);
			float t = l->n > 1 ? (float)at / (float)(l->n - 1) :
					     1.0f;
			uint32_t bits, value = sprite(l->spr[at]);
			memcpy(&bits, &t, 4);
			if (fill) {
				wr32(self + 0x1c, fill);
				guest_thiscall(PAGE_FILL, self, 3,
					       (uint32_t[]){ id, bits,
							     0x80808080u });
			}
			if (value) {
				wr32(self + 0x14, value);
				guest_thiscall(PAGE_MARK, self, 3,
					       (uint32_t[]){ 0, id, id });
			}
		} else if (row->kind == SLIDER) {
			float t = place(row);
			uint32_t bits;
			memcpy(&bits, &t, 4);
			if (fill) {
				wr32(self + 0x1c, fill);
				guest_thiscall(PAGE_FILL, self, 3,
					       (uint32_t[]){ id, bits,
							     0x80808080u });
			}
		} else {
			int o = option(row);
			uint32_t line = sprite(p->spr_line[r]);
			if (o >= 0 && line) {
				wr32(self + 0x14, line);
				guest_thiscall(
					PAGE_MARK, self, 3,
					(uint32_t[]){ 0, id + (uint32_t)o,
						      id + (uint32_t)o });
			}
		}
		for (int i = p->row_item[r]; i < p->row_item[r + 1]; ++i)
			help(window, i + 1, row_help(p, r, listening));
	}
	RET(0, 0);
}

/* Row r's help: for a recording stick, what to push; else what the row does. */
static uint32_t row_help(const Page *p, int r, int listening)
{
	int c = rec_key(&p->rows[r]);
	if (c < 0)
		return p->str_help[r];
	if (c == listening)
		return c >= PAD_ROW ? g_pad_prompt : g_pmap_prompt[c];
	if (c == g_pmap_missed_ctl)
		return g_pmap_missed;
	if (c == g_pmap_nopad_ctl && !padmap_device())
		return g_pmap_none;
	if (c >= PAD_ROW) /* a button row: what it does */
		return p->str_help[r];
	return !padmap_device() ? g_pmap_none : g_pmap_help;
}

/*
 * Input on a page. Select sets a button's option. A slider's own left and right
 * (it links to itself both ways) step it.
 */
static void page_input(Guest *g)
{
	int ev = (int16_t)ARG(0), id = (int16_t)ARG(1);
	Page *p = page_of(g->ecx);
	if (p == &PAGES[PAGE_ADDONS] && g_addons && id >= 1 &&
	    id <= p->nitems && (ev == EV_UP || ev == EV_DOWN))
		addons_scroll(p, window_of(g->ecx), id, ev);
	else if (p == &PAGES[PAGE_ADDONS] && g_addons &&
		 (ev == EV_WHEEL_UP || ev == EV_WHEEL_DOWN))
		addons_wheel(p, window_of(g->ecx), ev);
	else if (p == &PAGES[PAGE_GAMEPAD] && g_gp.vis &&
		 (ev == EV_WHEEL_UP || ev == EV_WHEEL_DOWN || id < 1 ||
		  id > g_gp.vis))
		scroll_input(p, window_of(g->ecx), id, ev);
	else if (p && id >= 1 &&
		 id <= (p == &PAGES[PAGE_GAMEPAD] && g_gp.vis ? g_gp.vis :
								p->nitems)) {
		int scrolled = p == &PAGES[PAGE_GAMEPAD] && g_gp.vis;
		if (scrolled)
			scroll_input(p, window_of(g->ecx), id, ev);
		/*
		 * A scrolling page's item is only a place: use the row there
		 * now, its one item.
		 */
		const Item *it =
			scrolled ? &p->items[p->row_item[g_gp.top + id - 1]] :
				   &p->items[id - 1];
		const Row *row =
			&p->rows[scrolled ? g_gp.top + id - 1 : it->row];
		if (scrolled && row->kind == HEADER)
			it = NULL, row = NULL;
		const List *l = row ? list_of(row->key) : NULL;
		if (!row) /* a group's name */
			;
		else if (row->kind == PICK && l &&
			 (pmap_ctl(row->key) >= 0 || l == &g_pad) &&
			 ev == EV_SELECT) {
			/*
			 * Select records the next stick pushed or button
			 * pressed (left and right step the list). With no
			 * controller, it only says so.
			 */
			g_pmap_missed_ctl = -1, g_pad_listen = -1;
			if (pmap_ctl(row->key) >= 0)
				padmap_listen(pmap_ctl(row->key));
			else {
				padmap_listen(PADMAP_BUTTONS);
				g_pad_listen = padmap_listening() ==
							       PADMAP_BUTTONS ?
						       atoi(row->key + 4) :
						       -1;
			}
			g_pmap_nopad_ctl =
				padmap_listening() < 0 ? rec_key(row) : -1;
		} else if (row->kind == PICK && l == &g_reset) {
			if (ev == EV_SELECT)
				set(row, 0.0f);
		} else if (row->kind == PICK && l == &g_pad &&
			   (ev == EV_LEFT || ev == EV_RIGHT)) {
			pad_step(atoi(row->key + 4), ev == EV_RIGHT ? 1 : -1);
		} else if (row->kind == PICK && l && l->n) {
			int at = (int)get(row);
			if (ev == EV_LEFT)
				set(row, (float)((at + l->n - 1) % l->n));
			else if (ev == EV_RIGHT || ev == EV_SELECT)
				set(row, (float)((at + 1) % l->n));
		} else if (row->kind == LIST && l && l->n) {
			int at = (int)get(row);
			if (ev == EV_LEFT || ev == EV_RIGHT)
				set(row,
				    (float)(ev == EV_RIGHT ?
						    (at + 1 < l->n ? at + 1 :
								     at) :
					    at > 0 ? at - 1 :
						     0));
		} else if (it->opt >= 0 && ev == EV_SELECT)
			set(row, row->val[it->opt]);
		else if (it->opt < 0 && (ev == EV_LEFT || ev == EV_RIGHT))
			slide(row, ev == EV_RIGHT ? 1 : -1);
	}
	RET(0, 2);
}

/* Config > Advanced */

/* The Advanced list: each item shows a page's help, and select opens it. */
static void adv_draw(Guest *g)
{
	uint32_t window = window_of(g->ecx);

	for (int k = 0; k < g_nadv; ++k)
		help(window, k + 1, PAGES[g_adv_page[k]].str_config_help);
	RET(0, 0);
}

static void adv_input(Guest *g)
{
	int ev = (int16_t)ARG(0), id = (int16_t)ARG(1);

	if (ev == EV_SELECT && id >= 1 && id <= g_nadv)
		open_page(g_adv_page[id - 1]);
	RET(0, 2);
}

static void adv_close(Guest *g)
{
	RET(0, 0);
}

static const ShimDef SHIMS[] = {
	{ "modern", "adv_draw", adv_draw },
	{ "modern", "adv_input", adv_input },
	{ "modern", "adv_close", adv_close },
	{ "modern", "config_input", config_input },
	{ "modern", "config_draw", config_draw },
	{ "modern", "page_open", page_open },
	{ "modern", "page_close", page_close },
	{ "modern", "page_draw", page_draw },
	{ "modern", "page_input", page_input },
	{ "modern", "lobby_input", lobby_input },
	{ NULL, NULL, NULL },
};

/* Installing into the game */

static uint32_t find_layout(const char *name16)
{
	memcpy(GUEST_PTR(g_scratch + 16), name16, 16);
	return guest_thiscall(LAYOUT_FIND, MGR, 1,
			      (uint32_t[]){ g_scratch + 16 });
}

/* The game's parse of a chunk payload into one of its lists. */
static void add(uint32_t fn, uint32_t list, uint32_t payload)
{
	wr32(g_scratch + 40, payload);
	guest_thiscall(fn, list, 1, (uint32_t[]){ g_scratch + 40 });
}

/* Hiding the game's own items */

/*
 * The combat menu is not a layout. As it opens, the game fills it from a list
 * of action ids for that kind of menu (13 each, 0x1c ends one) and picks the
 * window ("actionm<n>") for its length. Trust is action 25, so a list without
 * it is a menu without it.
 */
enum {
	ACTION_LISTS = FFXI_MODERN_ACTION_LISTS, /* 0x1036f390 */
	ACTION_KINDS = 8,
	ACTION_LEN = 13,
	ACTION_TRUST = 25,
};

static const uint8_t ACTIONS_KNOWN[ACTION_KINDS][ACTION_LEN] = {
	{ 4, 8, 7, 25, 9, 12, 13, 22, 24, 28 },
	{ 4, 14, 12, 15, 28 },
	{ 4, 8, 7, 25, 9, 19, 16, 12, 22, 24, 27, 10, 28 },
	{ 4, 14, 16, 12, 15, 27, 10, 28 },
	{ 1, 8, 7, 25, 9, 12, 22, 24, 11, 28 },
	{ 21, 14, 12, 11, 28 },
	{ 18, 8, 7, 25, 9, 3, 12, 24, 11, 28 },
	{ 6, 8, 7, 25, 9, 20, 17, 12, 26, 28 },
};

static int g_hide_ready, g_actions_ok;

static void actions_install(void)
{
	if (!g_actions_ok)
		return;
	uint8_t *d = GUEST_PTR(ACTION_LISTS);
	for (int k = 0; k < ACTION_KINDS; ++k) {
		int n = 0;
		for (int i = 0; i < ACTION_LEN; ++i)
			if (!(ACTIONS_KNOWN[k][i] == ACTION_TRUST &&
			      g_hide >> HIDE_TRUST & 1))
				d[k * ACTION_LEN + n++] = ACTIONS_KNOWN[k][i];
		while (n < ACTION_LEN)
			d[k * ACTION_LEN + n++] = 0;
	}
}

/*
 * Magic, Status and Abilities are layouts whose handlers go by item id. The
 * game keeps its cursor within the item count, so a hidden item stays, with its
 * id and the count unchanged, but empty: no size, an empty sprite, and the
 * links that led to it lead past it. The rows under it move up and the window
 * gets shorter.
 */
typedef struct HiddenItem {
	int id, bit, sprite; /* sprite: its first ref's, as known */
} HiddenItem;

typedef struct Menu {
	const char *name, *renamed;
	int blocks; /* its items, the title tab one of them */
	HiddenItem items[4];
	int nitems;
	int from_bottom; /* 1: it stands on the combat menu, its foot where it was */
	unsigned installed; /* the hide bits of ours in the game's list */
	uint32_t guest, size; /* ours, which the game keeps pointers into */
} Menu;

static Menu MENUS[] = {
	{ "menu    mgcmenu ",
	  "menu    mgcmenu_",
	  9,
	  { { 7, HIDE_MAGIC_GEOMANCY, 496 }, { 8, HIDE_TRUST, 505 } },
	  2 },
	{ "menu    abimenu ",
	  "menu    abimenu_",
	  7,
	  { { 6, HIDE_MOUNTS, 551 } },
	  1 },
	{ "menu    abiselec",
	  "menu    abisele_",
	  6,
	  { { 5, HIDE_MOUNTS, 551 } },
	  1,
	  1 },
	{ "menu    statcom2",
	  "menu    statcom_",
	  14,
	  { { 12, HIDE_MASTER_LEVELS, 564 },
	    { 11, HIDE_UNITY, 529 },
	    { 8, HIDE_JOB_POINTS, 669 },
	    { 13, HIDE_ALTER_EGO, 843 } },
	  4 },
};
enum {
	NMENUS = sizeof MENUS / sizeof MENUS[0],
	MENU_MAX_BLOCKS = 32,
};

/*
 * The menu's layout from the DAT with the items in hide emptied. NULL if it
 * isn't the known one.
 */
static uint8_t *menu_layout(const Menu *m, unsigned hide, size_t *out_size)
{
	size_t size;
	uint8_t *p = dat_layout(m->name, &size);
	if (!p)
		return NULL;
	size_t at[MENU_MAX_BLOCKS], o = 0x20, win = 0x20;
	int y[MENU_MAX_BLOCKS], hidden[MENU_MAX_BLOCKS] = { 0 }, n = p[0x11],
				ok = n == m->blocks && n < MENU_MAX_BLOCKS;
	uint8_t links[MENU_MAX_BLOCKS][6];
	for (int b = -1; ok && b < n; ++b) {
		size_t len = o + 0x20 <= size ? (size_t)r16(p + o) : 0;
		if (len < 0x20 || o + len > size)
			ok = 0;
		else if (b >= 0) {
			at[b] = o, y[b] = r16(p + o + 4);
			memcpy(links[b], p + o + 0x15, 6);
			if (r16(p + o + 0x12) !=
			    b + 1) /* the known ones number their items in order */
				ok = 0;
		}
		o += len;
	}
	int nhidden = 0;
	for (int i = 0; ok && i < m->nitems; ++i) {
		int b = m->items[i].id - 1;
		if (b < 0 || b >= n || p[at[b] + 0x1b] < 1 ||
		    r16(p + at[b] + 0x22) != m->items[i].sprite)
			ok = 0;
		else if (hide >> m->items[i].bit & 1)
			hidden[b] = 1, ++nhidden;
	}
	if (!ok) {
		free(p);
		return NULL;
	}
	for (int b = 0; b < n; ++b) {
		uint8_t *q = p + at[b];
		if (hidden[b]) {
			w16(q + 2, 0), w16(q + 4, 0), w16(q + 0xa, 0),
				w16(q + 0xc, 0);
			for (int r = 0; r < q[0x1b]; ++r) {
				w16(q + 0x20 + 20 * r + 2, g_spr_blank);
				memcpy(q + 0x20 + 20 * r + 4, SHEET_NAME, 16);
			}
			continue;
		}
		if (links[b][0] == 0xFF)
			continue; /* the title tab */
		int above = 0;
		for (int c = 0; c < n; ++c)
			above += hidden[c] && y[c] < y[b];
		w16(q + 4, y[b] - 16 * above);
		for (int j = 0; j < 6; ++j) {
			int t = links[b][j];
			for (int guard = 0;
			     guard < n && t >= 1 && t <= n && hidden[t - 1];
			     ++guard)
				t = links[t - 1][j];
			q[0x15 + j] = (uint8_t)t;
		}
	}
	/*
	 * Shorten the window and its frame. "comwin" sprite k is a panel with k
	 * + 1 button wells.
	 */
	w16(p + win + 0xc, r16(p + win + 0xc) - 16 * nhidden);
	if (m->from_bottom)
		w16(p + win + 4, r16(p + win + 4) + 16 * nhidden);
	if (p[win + 0x14] >= 1 &&
	    !memcmp(p + win + 0x24, "menu    comwin  ", 16) &&
	    r16(p + win + 0x22) >= nhidden)
		w16(p + win + 0x22, r16(p + win + 0x22) - nhidden);
	*out_size = size;
	return p;
}

/*
 * Puts ours in the game's list in place of what is there, when that hides the
 * wrong items.
 */
static void menu_install(Menu *m)
{
	unsigned want = 0;
	for (int i = 0; i < m->nitems; ++i)
		want |= g_hide & 1u << m->items[i].bit;
	uint32_t cur = find_layout(m->name);
	if (!cur)
		return;
	uint32_t parsed = rd32(cur + 8), block = parsed ? rd32(parsed) : 0;
	int ours = m->guest && block >= m->guest && block < m->guest + m->size;
	if (ours ? want == m->installed : !want)
		return;
	size_t n;
	uint8_t *l = menu_layout(m, want, &n);
	if (!l) {
		fprintf(stderr,
			"[modern] %.16s in the menu DAT is not the one known: its items stay\n",
			m->name);
		m->nitems = 0;
		return;
	}
	m->guest = gbytes(l, (uint32_t)n), m->size = (uint32_t)n;
	free(l);
	memcpy(GUEST_PTR(cur + 0x46), m->renamed, 16);
	if (!find_layout(m->name))
		add(LAYOUT_ADD, MGR, m->guest);
	m->installed = want;
}

/*
 * Applies the settings to the game's menus. Each shows them when it next opens.
 */
static void hide_apply(void)
{
	if (!g_hide_ready)
		return;
	actions_install();
	for (int k = 0; k < NMENUS; ++k)
		menu_install(&MENUS[k]);
}

/*
 * The lobby's Config window gets a Display Settings row.
 *
 * The title screen's Config ("menu lobycwin", in the lobby's menu DAT, 50.DAT)
 * is its own Config page: music, volume, where logging out goes, the
 * background's shape and a Gamepad button. Its panel is sprite 184 of "menu
 * lobbywin".
 *
 * We add a Display button under Gamepad that opens Config > Display. The panel
 * is copied from the DAT, 38 taller, with the row's bullet, words and button
 * shadow. The layout puts the button after Gamepad. The handler's input comes
 * here first. Its help line is the lobby's own (a text by index), so ours has
 * none.
 */
enum {
	LOBBY_ITEMS = 13, /* the window's own; Gamepad the last */
	LOBBY_GAMEPAD = 13,
	LOBBY_OURS = 14,
	LOBBY_ROW = 38, /* between its rows */
	LOBBY_PANEL = 184,
};

static const char LOBBY_NAME[] = "menu    lobycwin",
		  LOBBY_RENAMED[] = "menu    lobycwi_",
		  LOBBY_SHEET[] = "menu    modernlb",
		  LOBBY_WIN_SHEET[] = "menu    lobbywin",
		  FONT_LOBBY[] = "FONT    font    ";
static uint32_t g_lobby_sheet, g_lobby_layout, g_lobby_size,
	g_lobby_slots[VTBL_SLOTS], g_lobby_vt;
static int g_lobby_ok;

/*
 * A sprite's parts in a sheet payload (name, images, sprites of 61-byte parts):
 * where they start and their count. NULL if there is no such sprite.
 */
static const uint8_t *sheet_sprite(const uint8_t *p, size_t n, int index,
				   int *nparts)
{
	size_t at = 17 + 16 * (size_t)(n > 16 ? p[16] : 0);
	if (at + 2 > n)
		return NULL;
	int count = p[at] | p[at + 1] << 8;
	at += 2;
	for (int i = 0; i < count && at < n; ++i) {
		int k = p[at++];
		if (at + 61 * (size_t)k > n)
			return NULL;
		if (i == index)
			return *nparts = k, p + at;
		at += 61 * (size_t)k;
	}
	return NULL;
}

/*
 * The lobby's sheet: the Config window's panel a row taller, and the Display
 * button.
 */
static int lobby_sheet(void)
{
	size_t n;
	uint8_t *win = dat_chunk(lobby_dat(), 0x31, LOBBY_WIN_SHEET, &n);
	int nparts = 0;
	const uint8_t *parts =
		win ? sheet_sprite(win, n, LOBBY_PANEL, &nparts) : NULL;
	/*
	 * The panel as known: its background (newtex) first, then the window's
	 * size.
	 */
	if (!parts || nparts < 2 || nparts > 200 ||
	    memcmp(parts + 45, NEWTEX, 16) || r16(parts + 10) != 248 ||
	    r16(parts + 18) != 248) {
		free(win);
		return 0;
	}
#ifdef FFXI_WII
	sheet_start();
	put(LOBBY_SHEET, 16);
#else
	S.n = 0, S.sprites = 0, S.overflow = 0;
	put(LOBBY_SHEET, 16);
#endif
	put("\x05", 1);
	put(NEWTEX, 16), put(GAUGE, 16), put(BUTTONTO, 16), put(FONT_LOBBY, 16),
		put(FONT, 16);
	size_t count = S.n;
	put("\0\0", 2);
	sprite_begin();
	for (int i = 0; i < nparts; ++i) {
		uint8_t b[61];
		memcpy(b, parts + 61 * i, 61);
		if (i == 0) {
			/*
			 * The background: down to the new foot, its texture as
			 * tall.
			 */
			int h = 248 + LOBBY_ROW;
			w16(b + 10, h), w16(b + 14, h), w16(b + 18, h);
		}
#ifdef FFXI_WII
		put(b, 61);
		if (!S.overflow)
			S.p[S.count_at]++;
	}
	free(win);
#else
		put(b, 61);
		S.p[S.count_at]++;
	}
	free(win);
#endif
	int y = 177 + LOBBY_ROW; /* the Gamepad row's words' top, a row down */
	g_font = FONT_LOBBY;
	part(20, y + 2, 28, y + 10, 8, 8, 0, 8, WHITE, M_GAUGE, GAUGE);
	words(32, y, "Display Settings", 0);
	pill(64, 191 + LOBBY_ROW + 2, 88, PILL_SHADOW, M_PANEL);
	button_sprite("Display", 88);
#ifdef FFXI_WII
	g_font = FONT;
	if (!S.overflow) {
		S.p[count] = (uint8_t)S.sprites;
		S.p[count + 1] = (uint8_t)(S.sprites >> 8);
	}
	return !S.overflow;
}
#else
	g_font = FONT;
	S.p[count] = (uint8_t)S.sprites,
	S.p[count + 1] = (uint8_t)(S.sprites >> 8);
	return !S.overflow;
}
#endif

/*
 * The window's layout from the DAT with ours after Gamepad. The window is a row
 * taller on our panel. Gamepad leads down and on to ours, and the music row
 * (the top) leads up to ours.
 */
static uint8_t *lobby_layout(size_t *out_size)
{
	size_t size;
	uint8_t *src = dat_layout_in(lobby_dat(), LOBBY_NAME, &size);
	if (!src || src[0x11] != LOBBY_ITEMS) {
		free(src);
		return NULL;
	}
	uint8_t *dst = calloc(1, size + 128);
	memcpy(dst, src, size);
	free(src);
	size_t at = 0x20, win = 0x20;
	int ok = 0, gy = 0, gx = 0;
	for (int b = -1; b < LOBBY_ITEMS; ++b) {
		size_t n = at + 0x20 <= size ? (size_t)r16(dst + at) : 0;
		if (n < 0x20 || at + n > size) {
			ok = 0;
			break;
		}
		if (b >= 0) {
			uint8_t *q = dst + at;
			int id = r16(q + 0x12);
			if (id == LOBBY_GAMEPAD) {
				q[0x16] = q[0x18] = LOBBY_OURS; /* next, down */
				gx = r16(q + 2), gy = r16(q + 4), ok = 1;
			}
			if (q[0x17] == LOBBY_GAMEPAD && id != LOBBY_GAMEPAD &&
			    r16(q + 4) < 60)
				q[0x17] = LOBBY_OURS; /* the top row's up */
			if (q[0x15] == LOBBY_GAMEPAD && id != LOBBY_GAMEPAD &&
			    r16(q + 4) < 60)
				q[0x15] = LOBBY_OURS; /* the first's previous */
		}
		at += n;
	}
	uint8_t *w = dst + win;
	if (!ok || gy != 191 || r16(w + 0xc) != 248 || w[0x14] < 1 ||
	    r16(w + 0x22) != LOBBY_PANEL ||
	    memcmp(w + 0x24, LOBBY_WIN_SHEET, 16)) {
		free(dst);
		return NULL;
	}
	w16(w + 0xc, 248 + LOBBY_ROW);
	w16(w + 0x22, 0);
	memcpy(w + 0x24, LOBBY_SHEET, 16);
	static const uint8_t links[6] = { LOBBY_GAMEPAD, 5,
					  LOBBY_GAMEPAD, 5,
					  LOBBY_OURS,	 LOBBY_OURS };
	Ref ref = { 0, 1, LOBBY_SHEET };
	at += block(dst + at, gx, gy + LOBBY_ROW, 88, 16, LOBBY_OURS, links,
		    &ref, 1, "-1", "-1", 0);
	dst[0x11] = LOBBY_ITEMS + 1;
	*out_size = at;
	return dst;
}

/*
 * The lobby Config window's input: ours opens Config > Display, the rest go to
 * the game.
 */
static void lobby_input(Guest *g)
{
	uint32_t self = g->ecx, ev = ARG(0), item = ARG(1);
	int idle = !rd8(self + 0x24) &&
		   !rd8(self + 0x2c); /* no slider of its own held */
	if ((int16_t)ev == EV_SELECT && (int16_t)item == LOBBY_OURS && idle)
		open_page(PAGE_DISPLAY);
	else if ((int16_t)ev == EV_SELECT && (int16_t)item == LOBBY_GAMEPAD &&
		 idle)
		open_page(
			PAGE_GAMEPAD); /* the game's runs FFXiPadConfig.exe (101bcb60): Windows' alone */
	else
		guest_thiscall(g_lobby_slots[6], self, 2,
			       (uint32_t[]){ ev, item });
	/*
	 * No help on ours. The game's help for an id past its own is the
	 * volume's.
	 */
	uint32_t window = window_of(self), help = rd32(LOBBY_HELP);
	if (window && help && (int16_t)rd16(window + 0x4c) == LOBBY_OURS)
		wr32(help + 0x2c, 0);
	RET(0, 2);
}

static void lobby_setup(void)
{
	size_t n;
	uint8_t *l = lobby_sheet() ? lobby_layout(&n) : NULL;
	if (!l) {
		fprintf(stderr,
			"[modern] the lobby's Config window is not the one known: no Display Settings there\n");
		return;
	}
	g_lobby_sheet = gbytes(S.p, (uint32_t)S.n);
	g_lobby_layout = gbytes(l, (uint32_t)n), g_lobby_size = (uint32_t)n;
	free(l);
	g_lobby_vt = gheap_alloc(4 * (VTBL_SLOTS + 1), 1);
	for (int i = 0; i < VTBL_SLOTS; ++i)
		g_lobby_slots[i] = rd32(LOBBY_VTBL + 4u * i),
		wr32(g_lobby_vt + 4u * i, g_lobby_slots[i]);
	wr32(g_lobby_vt + 4 * 6, thunk_for("modern", "lobby_input"));
	g_lobby_ok = g_lobby_slots[6] == LOBBY_INPUT;
}

/*
 * Installs ours into the lobby: its sheet, its layout in place of the game's,
 * its handler's input.
 */
static void lobby_install(void)
{
	if (!g_lobby_ok)
		return;
	memcpy(GUEST_PTR(g_scratch + 16), LOBBY_SHEET, 16);
	if (!guest_thiscall(SHEET_FIND, SHEETS, 1,
			    (uint32_t[]){ g_scratch + 16 }))
		add(SHEET_ADD, SHEETS, g_lobby_sheet);
	uint32_t h = rd32(LOBBY_INST);
	if (h && rd32(h) == LOBBY_VTBL)
		wr32(h, g_lobby_vt);
	uint32_t cur = find_layout(LOBBY_NAME);
	uint32_t parsed = cur ? rd32(cur + 8) : 0,
		 block = parsed ? rd32(parsed) : 0;
	if (cur && !(block >= g_lobby_layout &&
		     block < g_lobby_layout + g_lobby_size)) {
		memcpy(GUEST_PTR(cur + 0x46), LOBBY_RENAMED, 16);
		if (!find_layout(LOBBY_NAME))
			add(LAYOUT_ADD, MGR, g_lobby_layout);
		fprintf(stderr,
			"[modern] the lobby's Config: Display Settings added\n");
	}
}

/*
 * Puts a page's name on its window's title tab, like a game page's
 * ("Gameplay"). The game keeps a layout's title as text, looked up from the
 * text id in its window block when the layout is parsed (the window's record,
 * the layout's +8: +0xc that text, +8 the help line's). Our pages' blocks have
 * none (the game's tables have no "Display"), so ours is put there afterwards.
 */
static void title(uint32_t layout, uint32_t str)
{
	uint32_t parsed = layout ? rd32(layout + 8) : 0;
	if (parsed && rd32(parsed + 0xc) != str)
		wr32(parsed + 0xc, str);
}

/*
 * Installs ours in the game's lists: the sheet, the Config list in place of the
 * game's (renamed), the pages. The game could load its menu data again, so this
 * is checked now and then.
 */
static void install(void)
{
	if (!find_sheet())
		add(SHEET_ADD, SHEETS, g_sheet_guest);
	uint32_t cur = find_layout(CONFIG_NAME);
	/*
	 * The game's parsed window keeps a pointer to its block in the payload.
	 */
	uint32_t parsed = cur ? rd32(cur + 8) : 0,
		 block = parsed ? rd32(parsed) : 0;
	if (cur && !(block >= g_config_guest &&
		     block < g_config_guest + g_config_size)) {
		memcpy(GUEST_PTR(cur + 0x46), RENAMED, 16);
		if (!find_layout(CONFIG_NAME))
			add(LAYOUT_ADD, MGR, g_config_guest);
		fprintf(stderr, "[modern] Config list: Advanced added\n");
	}
	for (int k = 0; k < g_npages; ++k)
		if (k == PAGE_ADDONS) {
			for (int r = 1; r <= ADDON_VIS; ++r) {
				const char *name =
					(const char *)GUEST_PTR(g_addon_str[r]);
				uint32_t layout = find_layout(name);
				if (!layout)
					add(LAYOUT_ADD, MGR, g_addon_layout[r]),
						layout = find_layout(name);
				title(layout, PAGES[k].str_title);
			}
		} else if (PAGES[k].nrows) {
			uint32_t layout = find_layout(PAGES[k].name);
			if (!layout)
				add(LAYOUT_ADD, MGR, PAGES[k].layout),
					layout = find_layout(PAGES[k].name);
			title(layout, PAGES[k].str_title);
			for (int v = SCROLL_MIN;
			     k == PAGE_GAMEPAD && v < PAGES[k].nrows; ++v) {
				const char *name =
					(const char *)GUEST_PTR(g_gp.str[v]);
				uint32_t sl = find_layout(name);
				if (!sl)
					add(LAYOUT_ADD, MGR, g_gp.layout[v]),
						sl = find_layout(name);
				title(sl, PAGES[k].str_title);
			}
		}
	uint32_t adv = find_layout(ADV_NAME);
	if (!adv)
		add(LAYOUT_ADD, MGR, g_adv_guest), adv = find_layout(ADV_NAME);
	title(adv, g_adv_title);
	hide_apply();
	lobby_install();
}

/*
 * Config > Advanced: the list's layout and its handler (a Config page's, with
 * slots of its own) in its menu table entry, flagged like the game's Config
 * lists (Window's "conf5m").
 */
static int adv_setup(uint32_t page_vt)
{
	size_t n;
	uint8_t *l = adv_layout(&n);
	if (!l)
		return 0;
	g_adv_guest = gbytes(l, (uint32_t)n);
	free(l);
	g_adv_str = gstr(ADV_NAME);
	g_adv_help = gstr(
		"Display, graphics, shadows, lighting, atmosphere, water, the interface and addons.");
	g_adv_title = gstr("Advanced");
	uint32_t vt = gheap_alloc(4 * (VTBL_SLOTS + 1), 1);
	for (int i = 0; i < VTBL_SLOTS; ++i)
		wr32(vt + 4u * i, rd32(page_vt + 4u * i));
	wr32(vt + 4 * 3, thunk_for("modern", "adv_close"));
	wr32(vt + 4 * 4, thunk_for("modern", "adv_draw"));
	wr32(vt + 4 * 6, thunk_for("modern", "adv_input"));
	uint32_t global = gheap_alloc(4, 1), handler = gheap_alloc(0x60, 1);
	guest_thiscall(PAGE_CTOR, handler, 0, NULL);
	wr32(handler, vt);
	wr32(global, handler);
	uint8_t *e = GUEST_PTR(ADVANCED_ENTRY);
	memcpy(e, ADV_NAME, 16);
	memset(e + 16, 0, 16);
	wr32(ADVANCED_ENTRY + 0x20, global);
	wr32(ADVANCED_ENTRY + 0x24, 0x220000u);
	wr32(ADVANCED_ENTRY + 0x28, 0x810201u);
	return 1;
}

static void list_pages(void)
{
	g_nadv = 0;
	for (int k = 0; k < g_npages; ++k)
		if (PAGES[k].nrows)
			g_adv_page[g_nadv++] = k;
}

static int setup(void)
{
	static const uint32_t CONFIG_KNOWN[7] = { FFXI_MODERN_CONFIG_SLOT0,
						  FFXI_MODERN_CONFIG_SLOT1,
						  0,
						  0,
						  FFXI_MODERN_CONFIG_SLOT4,
						  0,
						  FFXI_MODERN_CONFIG_SLOT6 };
	uint32_t cfg = rd32(CONFIG_INST);
	if (!cfg || rd32(cfg) != CONFIG_VTBL ||
	    rd32(PAGE_VTBL + 16) != FFXI_MODERN_CONFIG_SLOT4)
		return 0;
	for (int i = 0; i < 7; ++i)
		if (CONFIG_KNOWN[i] &&
		    rd32(CONFIG_VTBL + 4u * i) != CONFIG_KNOWN[i])
			return 0;
	g_npages = g_addons ? NPAGES : NPAGES - 1;
	list_pages();
	/*
	 * A duplicate is spare even when its menu exists, as conf1win does in
	 * Japanese: the game uses the first entry.
	 */
	for (size_t k = 0; k < sizeof SPARES / sizeof SPARES[0]; ++k)
		if (!guest_is(SPARES[k].at, SPARES[k].was, 16) ||
		    (SPARES[k].dup ?
			     !guest_is(SPARES[k].at - 0x2c, SPARES[k].was, 16) :
			     find_layout(SPARES[k].was) != 0))
			return 0;
	g_actions_ok =
		guest_is(ACTION_LISTS, ACTIONS_KNOWN, sizeof ACTIONS_KNOWN);
	g_help_ok = guest_is(WINDOW_HELP, WINDOW_HELP_KNOWN,
			     sizeof WINDOW_HELP_KNOWN) &&
		    rd32(WINDOW_HELP + sizeof WINDOW_HELP_KNOWN) == MGR;
	g_scroll_ok = guest_is(WINDOW_SCROLL, WINDOW_SCROLL_KNOWN,
			       sizeof WINDOW_SCROLL_KNOWN);
	if (!g_help_ok)
		fprintf(stderr,
			"[modern] window_help is not the function known: the help line waits for the cursor to move\n");
	if (!g_scroll_ok)
		fprintf(stderr,
			"[modern] window_scroll is not the function known: Config > Addons draws its own scroll bar\n");
	lists_fill();
	size_t csize;
	if (!build_sheet()) {
#ifdef FFXI_WII
		fprintf(stderr,
			"[modern] the menus' sprite sheet is over %u bytes (or has no room): no Config > Modern\n",
			SHEET_BYTES);
#else
		fprintf(stderr,
			"[modern] the menus' sprite sheet is over %zu bytes: no Config > Modern\n",
			sizeof S.p);
#endif
		return 0;
	}
	uint8_t *c = config_layout(&csize);
	if (!c) {
		fprintf(stderr,
			"[modern] the Config list in %s\\%s is not the one known\n",
			g_game, menu_dat());
		return 0;
	}
	g_sheet_guest = gbytes(S.p, (uint32_t)S.n), g_nsprites = S.sprites;
	g_config_guest = gbytes(c, (uint32_t)csize),
	g_config_size = (uint32_t)csize;
	free(c);

	thunk_register(SHIMS);
	/* A page's handler: a Config page with our slots. */
	uint32_t vt = gheap_alloc(4 * (VTBL_SLOTS + 1), 1);
	for (int i = 0; i < VTBL_SLOTS; ++i)
		wr32(vt + 4u * i, rd32(PAGE_VTBL + 4u * i));
	wr32(vt + 4 * 1, thunk_for("modern", "page_open"));
	wr32(vt + 4 * 3, thunk_for("modern", "page_close"));
	wr32(vt + 4 * 4, thunk_for("modern", "page_draw"));
	wr32(vt + 4 * 6, thunk_for("modern", "page_input"));
	for (int k = 0; k < g_npages; ++k) {
		Page *p = &PAGES[k];
		size_t n;

		if (!p->nrows)
			continue;
		if (k == PAGE_ADDONS)
			for (int r = 1; r <= ADDON_VIS; ++r) {
				char name[17];
				SDL_snprintf(name, sizeof name,
					     "menu    addonw%02d", r);
				uint8_t *l = page_layout_rows(
					p, r, g_addon_panel[r], name, 1, &n);
				if (!l)
					return 0;
				g_addon_layout[r] = gbytes(l, (uint32_t)n),
				g_addon_size[r] = (uint32_t)n;
				g_addon_str[r] = gstr(name);
				free(l);
			}
		if (k ==
		    PAGE_GAMEPAD) /* a layout for each count of rows it may show (scroll_open) */
			for (int v = SCROLL_MIN; v < p->nrows; ++v) {
				char name[17];
				SDL_snprintf(name, sizeof name,
					     "menu    gamepd%02d", v);
				uint8_t *sl = scroll_layout(p, v, g_gp.panel[v],
							    name, &n);
				if (!sl)
					return 0;
				g_gp.layout[v] = gbytes(sl, (uint32_t)n),
				g_gp.size[v] = (uint32_t)n;
				g_gp.str[v] = gstr(name);
				free(sl);
			}
		uint8_t *l = page_layout(p, &n);
		if (!l)
			return 0;
		p->layout = gbytes(l, (uint32_t)n),
		p->layout_size = (uint32_t)n;
		free(l);
		p->str_name = gstr(p->name), p->str_title = gstr(p->title),
		p->str_config_help = gstr(p->config_help);
		for (int r = 0; r < p->nrows; ++r)
			p->str_help[r] = gstr(p->rows[r].help);
		if (k == PAGE_GAMEPAD) {
			g_pmap_help = gheap_alloc(PMAP_HELP_N, 1);
			SDL_strlcpy(
				(char *)GUEST_PTR(g_pmap_help),
				"Select, then push that stick. Backspace clears; left and right pick the axis.",
				PMAP_HELP_N);
			for (int c = 0; c < PADMAP_NCTL; ++c) {
				char prompt[160];
				SDL_snprintf(
					prompt, sizeof prompt,
					"%s Escape cancels; Backspace clears.",
					padmap_prompt(c));
				g_pmap_prompt[c] = gstr(prompt);
			}
			g_pmap_none = gstr(
				"No controller is connected: connect one, and it is taken in a moment.");
			g_pad_prompt = gstr(
				"Press the button for it on the controller. Escape cancels; Backspace clears.");
			g_pmap_missed = gstr("Cancelled: it is as it was.");
		}
		p->global = gheap_alloc(4, 1);
		p->handler = gheap_alloc(0x60, 1);
		guest_thiscall(PAGE_CTOR, p->handler, 0, NULL);
		wr32(p->handler, vt);
		wr32(p->global, p->handler);
	}
	/*
	 * The pages' menu table entry (open_page names it for each as it
	 * opens). Flagged like the Config pages, except for cancel, which the
	 * game handles by closing it.
	 */
	uint8_t *e = GUEST_PTR(PAGES_ENTRY);
	memcpy(e, PAGES[PAGE_DISPLAY].name, 16);
	memset(e + 16, 0, 16);
	wr32(PAGES_ENTRY + 0x20, PAGES[PAGE_DISPLAY].global);
	wr32(PAGES_ENTRY + 0x24, 0x20000u);
	wr32(PAGES_ENTRY + 0x28, PAGES[PAGE_DISPLAY].modes);
	if (!adv_setup(vt))
		return 0;

	/*
	 * The Config list's handler: a copy of its vtable, with select and draw
	 * ours.
	 */
	uint32_t cvt = gheap_alloc(4 * (VTBL_SLOTS + 1), 1);
	for (int i = 0; i < VTBL_SLOTS; ++i)
		g_config_slots[i] = rd32(CONFIG_VTBL + 4u * i),
		wr32(cvt + 4u * i, g_config_slots[i]);
	wr32(cvt + 4 * 4, thunk_for("modern", "config_draw"));
	wr32(cvt + 4 * 6, thunk_for("modern", "config_input"));
	wr32(cfg, cvt);
	g_hide_ready = 1;
	if (!g_actions_ok)
		fprintf(stderr,
			"[modern] the combat menu's lists are not the ones known: its items stay\n");
	fprintf(stderr,
		"[modern] Config > Modern ready (%d sprites, %zu bytes)\n",
		g_nsprites, S.n);
	lobby_setup();
	return 1;
}

/* Releases one of the game's COM objects (IUnknown::Release, stdcall). */
static void com_release(uint32_t o)
{
	if (o)
		guest_thiscall(rd32(rd32(o) + 8), 0, 1, (uint32_t[]){ o });
}

/*
 * Sets the menus to mw x mh. Remakes the menu target the game draws its
 * interface into at that size, as at its start (none when it matches the back
 * buffer, which then gets the interface directly). Updates the game's copies of
 * the size: the registry's, its scene's, and the menu manager's area, which its
 * windows are laid out and kept within.
 */
/*
 * Keeps open windows in place when the area grows from w0 x h0 by dw x dh. Each
 * moves as its layout anchors it on opening (its window block's +0x13: 1 right
 * edge, 2 bottom, 3 both, 0 top left). Its place as opened (+0x42..+0x48) and
 * its place now move alike. The manager's list: +0 the first node; a node has
 * +0 next, +0x10 its window, +0x14 set to skip.
 */
static void windows_follow(int w0, int h0, int w1, int h1)
{
	int dw = w1 - w0, dh = h1 - h0, n = 0;
	for (uint32_t node = rd32(MGR); node && n < 512;
	     node = rd32(node), ++n) {
		uint32_t win = rd32(node + 0x10);
		if (!win || rd8(node + 0x14))
			continue;
		uint32_t layout = rd32(win + 4),
			 parsed = layout ? rd32(layout + 8) : 0,
			 blk = parsed ? rd32(parsed) : 0;
		if (!blk)
			continue;
		int a = rd8(blk + 0x13);
		int x = (int16_t)rd16(win + 0x52),
		    y = (int16_t)rd16(win + 0x54), ax, ay;
		fprintf(stderr,
			"[modern] window %.16s: anchor %d at %d,%d, opened at %d,%d, block %d,%d, scaled %d\n",
			(const char *)GUEST_PTR(layout + 0x46), a, x, y,
			(int16_t)rd16(win + 0x42), (int16_t)rd16(win + 0x44),
			(int16_t)rd16(blk + 2), (int16_t)rd16(blk + 4),
			rd8(win + 0x99)); /* TODO: drop */
		if (rd8(win + 0x99)) {
			/*
			 * Laid out in proportion to the area (the lobby's
			 * backgrounds).
			 */
			ax = w0 ? x * w1 / w0 - x : 0,
			ay = h0 ? y * h1 / h0 - y : 0;
		} else if (!a &&
			   x == (int16_t)rd16(win + 0x42) + (w0 - 512) / 2 &&
			   y == (int16_t)rd16(win + 0x44) + (h0 - 448) / 2) {
			/*
			 * Centred as it opened (0x1011acc0: its place as opened
			 * plus half the area's room past 512 x 448).
			 */
			ax = (w1 - 512) / 2 - (w0 - 512) / 2,
			ay = (h1 - 448) / 2 - (h0 - 448) / 2;
			if (ax || ay)
				guest_thiscall(
					WIN_SETPOS, win, 2,
					(uint32_t[]){ (uint32_t)(x + ax),
						      (uint32_t)(y + ay) });
			continue;
		} else
			ax = a == 1 || a == 3 ? dw : 0,
			ay = a == 2 || a == 3 ? dh : 0;
		if (!ax && !ay)
			continue;
		for (int k = 0; k < 4; ++k)
			wr16(win + 0x42 + 2 * k,
			     (uint16_t)((int16_t)rd16(win + 0x42 + 2 * k) +
					(k & 1 ? ay : ax)));
		guest_thiscall(WIN_SETPOS, win, 2,
			       (uint32_t[]){ (uint32_t)(x + ax),
					     (uint32_t)(y + ay) });
	}
	/*
	 * Things that lay themselves out from the area only once: the logs'
	 * width (the Config chat width settings) and the help line's stretch.
	 */
	static const struct {
		uint32_t inst;
		int setting;
	} LOGS[] = { { LOG_INST, 0x9c }, { LOG2_INST, 0xc5 } };
	for (int i = 0; i < 2; ++i) {
		uint32_t h = rd32(LOGS[i].inst);
		if (!h || !rd32(h + 8))
			continue;
		uint32_t pct =
			guest_call(CONFIG_GET, 1,
				   (uint32_t[]){ (uint32_t)LOGS[i].setting });
		guest_thiscall(rd32(rd32(h) + 0x5c), h, 1, (uint32_t[]){ pct });
		guest_thiscall(LOG_FIT, h, 0, NULL);
	}
	/*
	 * The help line. Its open (0x1013a250) sizes it to its layout's width
	 * plus a share of the area past 512. That is measured from its width at
	 * the time, so it can't be run again. Instead we find the share from
	 * its width now and apply it to the new area.
	 */
	uint32_t help = rd32(HELP_INST), hw = help ? rd32(help + 8) : 0;
	uint32_t hl = hw ? rd32(hw + 4) : 0, hp = hl ? rd32(hl + 8) : 0,
		 hb = hp ? rd32(hp) : 0;
	if (hb && w0 > 0) {
		int x1 = (int16_t)rd16(hw + 0x3a),
		    y1 = (int16_t)rd16(hw + 0x3c),
		    x2 = (int16_t)rd16(hw + 0x3e),
		    y2 = (int16_t)rd16(hw + 0x40), lw = (int16_t)rd16(hb + 0xa);
		int width = (int)lroundf((float)(x2 - x1 - lw + 512) *
					 (float)w1 / (float)w0) +
			    lw - 512;
		if (width > 16)
			guest_thiscall(HELP_SETRECT, hw, 7,
				       (uint32_t[]){ (uint32_t)x1, (uint32_t)y1,
						     (uint32_t)width,
						     (uint32_t)(y2 - y1), 1, 0,
						     0 });
	}
}

static int g_fu; /* Full UI's mode (FFXI_FULLUI, below) */
static int
	g_fu_sess_auto; /* (12-11h, fu_session.h) Touch Controller up for a game menu session (not the player's choice) */
static int
	g_fu_sess_pick; /* (hot-flap) the player picked a mode (the Kraken, the sheet): the session's automatic part ends */
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
#if defined(__APPLE__)
#define fu_crop \
	gfx_set_band_crops /* Metal: the phone's band, the Mac's bands' window */
#else
static void fu_crop(GfxTex *t, const float *q, int n, int keyed, int bw, int bh)
{
	(void)t, (void)q, (void)n, (void)keyed, (void)bw, (void)bh;
}
#endif

static void menu_apply(int mw, int mh)
{
	uint32_t gfx = rd32(DISP_GFX), scene = rd32(DISP_SCENE);
	if (!gfx || !scene || mw < 64 || mh < 64)
		return;
	int bw = rd16(scene + 0x10), bh = rd16(scene + 0x12);
	int w0 = (int16_t)rd16(MGR + 0x80) - (int16_t)rd16(MGR + 0x7c),
	    h0 = (int16_t)rd16(MGR + 0x82) - (int16_t)rd16(MGR + 0x7e);
	if (mw == rd16(scene + 0x14) && mh == rd16(scene + 0x16) &&
	    (rd32(gfx + 0x1e0) != 0) == (mw != bw || mh != bh))
		return;
	if (g_fu > 0 ||
	    g_fu_sess_auto) /* (Full UI, or a menu session's pad: the bands' window lets go of the target first) */
		fu_crop(NULL, NULL, 0, 0, 0, 0), d3d8_fullui_menu(0, 0);
	com_release(rd32(gfx + 0x1e0)), com_release(rd32(gfx + 0x1e8));
	wr32(gfx + 0x1e0, 0), wr32(gfx + 0x1e8, 0);
	if (mw != bw || mh != bh) {
		/*
		 * The render target's out pointer. modern_frame makes room for
		 * it every 30 frames, and a window the compositor resizes at
		 * once (a phone's) brings display_apply here on the first
		 * frame.
		 */
		if (!g_scratch)
			g_scratch = gheap_alloc(64, 1);
		uint32_t tex =
			guest_thiscall(DISP_RT, gfx, 5,
				       (uint32_t[]){ (uint32_t)mw, (uint32_t)mh,
						     g_scratch + 48, 1, 0 });
		uint32_t depth =
			tex ? guest_thiscall(DISP_DEPTH, gfx, 2,
					     (uint32_t[]){ (uint32_t)mw,
							   (uint32_t)mh }) :
			      0;
		if (tex && depth)
			wr32(gfx + 0x1e0, tex), wr32(gfx + 0x1e8, depth);
		else {
			/*
			 * As the game does when it can't: draw the interface on
			 * the back buffer, at its size.
			 */
			com_release(tex), com_release(depth);
			mw = bw, mh = bh;
		}
	}
	wr32(DISP_MENU_W, (uint32_t)mw), wr32(DISP_MENU_H, (uint32_t)mh);
	wr16(scene + 0x14, (uint16_t)mw), wr16(scene + 0x16, (uint16_t)mh);
	wr16(MGR + 0x80, (uint16_t)mw), wr16(MGR + 0x82, (uint16_t)mh);
	windows_follow(w0, h0, mw, mh);
}

/* ---- Full UI, phase 0 (a test) ----
 * Off at every start. Turned on while the game runs - the chat command /fullui on|both|off (host/addons/
 * cmd.c, modern_fullui_set), or FFXI_FULLUI=1|2 on a desktop - never saved:
 *   on   the game's menu target (its whole interface; gfx +0x1e0) is not laid over the game's picture
 *        (d3d8_fullui_menu). While a window has the cursor (MGR +0x54), the band is covered for it
 *        (gui.cpp draws, from modern_fullui_view), else left as it is:
 *          tiles  a window with items: each shown item a tile (grid, Back the last cell), its lettering
 *                 cut from the menu target and enlarged (gfx_set_band_crops, keyed: the light letters
 *                 only); a tap: cursor to it (WINDOW_CURSOR), Enter; a drag up/down: Down/Up a tile's
 *                 height at a time; a swipe across: Left/Right (pages, tabs, a number's step)
 *          talk   the NPC talk window (menu    rem4...): its lines (text_in's talk modes,
 *                 modern_fullui_text) large; a tap anywhere: Enter
 *          whole  a window without items: as it is, fitted, over - + OK Back (Down, Up, Enter, Escape)
 *        The pad (sticks, D-pad) is never touched. With Full UI on, a swipe across the readout box taps
 *        the D-pad's left or right (target cycling; touch.c). The party list is moved out of sight
 *        meanwhile, back 2 s after Full UI stops asking (or at once when it is turned off).
 *   both the same, the interface kept on the picture too.
 * From the game (2026-11-02, read from its code): the manager's window in front at MGR +0x54 (the
 * getter WINDOW_HELP calls: mov eax, [ecx+0x54]; ret - checked before use); a window's frame
 * +0x3a..+0x40 (x0, y0, x1, y1; WIN_SETRECT writes them), its item count +0x58 (WINDOW_CURSOR clamps to
 * it), its cursor's item +0x4c; WINDOW_RECT (rect, item, 0, 0): the item's rect, x0 y0 x1 y1. All in the
 * menus' pixels (the menu target's size as the game sees it). Its lines, "[fullui] ...", go to the log
 * and to fullui.log (the phone's Documents; the Mac's data folder), kept across starts. */
_Static_assert(FU_LAYOUT_NT == MODERN_FU_NT,
	       "fullui_layout.h: as many tiles as the view");
static int g_fu =
	-1; /* 0 off, 1 on, 2 on with the interface on the picture too */

static int g_fu_front_ok,
	g_fu_checked; /* the window-in-front getter's bytes are as known (fullui_check) */
static SDL_Mutex *
	g_fu_lock; /* what the touch thread (the phone's events, the bands' window) shares */
enum {
	FU_HIDE_Y = -4000, /* where the hidden party list goes */
	FU_HIDE_MS = 2000,
	FU_SNAP = 24, /* a tap this near an item (the menus' pixels) is on it */
	FU_NKEYS = 16,
};
static struct {
	int bx, by, bw, bh,
		shown; /* the band, its surface's pixels (modern_fullui_band) */
	float scale; /* its pixels a point */
	float top; /* the band's strip (gui.cpp, xi.panel.strip), points: left as it is */
	float room; /* the most the band may be raised to, points (touch.c, modern_fullui_room) */
	float talk_h; /* the talk card's height its text needs, points (gui.cpp, modern_fullui_talk_h) */
	ModernFuView v; /* what is over the band, in its points (fullui_frame) */
	int item[MODERN_FU_NT]; /* each tile's item */
	int crop[4]; /* kind whole: the window in the menus' pixels: x0, y0, x1, y1 */
	int down,
		moved; /* a finger on the band (from its press), moved past a tap */
	float x0, y0, last_y,
		step; /* where it went down (points); the drag's last step; a step's points */
	int tap, tx, ty,
		titem; /* a tap to do: in the menus' pixels, or an item (titem) */
	int tonly; /* (r17g) the cursor to titem only, no Enter (a first tap on a game window's row) */
	uint32_t tfront; /* (r17g) the window it was asked on (0: any): done only while that one is in front */
	uint8_t keys[FU_NKEYS]; /* keys to press, in turn */
	int nkeys;
} g_fu_s;
/* the band's height Full UI's window needs, points (0: none, or Full UI off); touch.c raises the band to it */
static SDL_AtomicInt
	g_fu_shown_kind; /* (round 8) what the band / popover shows now (0 nothing yet) */
static SDL_AtomicInt g_fu_need, g_fu_need_kind, g_fu_need_n, g_fu_need_w,
	g_fu_floating, g_fu_band_layout;
/* (round 10, the remaster) floating, a game window Full UI has no page for (its items as tiles, or the window as
 * it is) is not lifted raw: Full UI's Lua draws a "classic view" sheet in its place until it asks for the window
 * (xi.ui.classic('show'), for the window in front: a new window hides again). Mode 0 (xi.ui.classic('off')):
 * lifted at once, as before. The talk card is never hidden. */
static SDL_AtomicInt g_fu_classic_mode = { 1 }, g_fu_classic_show;
/* (r17f) the window in front's items as a list, for Full UI's generic list (a window it has no page for):
 * filled each frame under g_fu_lock (fullui_frame), read by modern_fullui_items */
static struct {
	char name[9];
	char q[240]; /* the window's own question (fu_question), "" none */
	char handback[64]; /* (r17n) why the host left this window to the game ("" not): Full UI's Lua logs it */
	int kind, n, cursor, pager;
	int item[MODERN_FU_NT];
	char cap[MODERN_FU_NT][40];
	int rect[MODERN_FU_NT][4];
	char help[MODERN_FU_NT]
		 [64]; /* (r17f, D) the game's help line for the item (Config pages), "" none */
	signed char
		on[MODERN_FU_NT]; /* (r17f, D) 1 the value set now, 0 not, -1 unknown (until a capture places it) */
	int game_draws; /* (r17f2) no row named: the game draws it (fu_pass_ok) */
	int top; /* (typing lane) the list's scroll top (its scroll bar's +0x14), 0 none, -1 unreadable */
} g_fu_list;
/* (fullui-model, route B) the window in front as xi.ui.model() gives it: its items' text read back from the letters the
 * game drew (host/fullui_text.h), the rest of its words; filled each frame under g_fu_lock (fu_model_build), read by
 * modern_fullui_model. A text is "" where no letter was read (Lua: nil); src 1 read from the drawing, 2 the known
 * caption (fixed name, event choice) where the drawing had none or a letter the font table does not know */
static FutModel g_fu_model;
_Static_assert(FUT_NT == MODERN_FU_NT, "fullui_text.h FutModel: the items");
static SDL_AtomicInt g_fu_model_rec = {
	1
}; /* (fullui-model) record mode: each new model to fullui.log */
static uint32_t
	g_fu_cur_front; /* (r17g) the window in front at the last frame (under g_fu_lock): row taps are bound to it */
static uint32_t
	g_fu_pass_win; /* (r17f2) the window in front the game draws itself (no row Full UI can name), 0 none */
/* (12-11h, Onzozo 20:23: "stop masking all the menus") a window the game draws itself in front: the game's whole interface
 * drawn, nothing clipped (r17j's one rect and the deny list are gone); the Touch Controller comes up for it (fu_session.h) */
/* (r17g, after the Drop crash) a game window Lua asked for by name (xi.ui.menu_open, queued: opened at the host's own
 * point of the frame, never inside an addon's call) and, when asked as "own", the game's own as it is: not replaced by
 * a page, drawn by the game with Full UI's Back, bound to its instance until that window is gone */
static char g_fu_open_want[9]; /* under g_fu_lock: the next frame opens it */
static int g_fu_open_own;
static char g_fu_own_name
	[9]; /* the window asked as the game's own, until it shows (3 s) */
static int fu_guarded_thiscall(uint32_t fn, uint32_t self, int n,
			       const uint32_t *a,
			       uint32_t *r); /* (map2; below) */
static uint64_t g_fu_own_at;
static uint32_t g_fu_own_win; /* its instance once in front (0 none) */
static char g_fu_pass_name
	[9]; /* (r17f2) its short name, as Full UI's Lua asked (xi.ui.game_draws) */
void modern_fullui_pass(const char *short_name)
{
	snprintf(g_fu_pass_name, sizeof g_fu_pass_name, "%s",
		 short_name ? short_name : "");
}
/* (r17o) the menu rule's one exception, from Full UI's Lua (xi_ui_menugate, /fullui menus auto): this NPC event menu may
 * be a card of Full UI's (its rows all read strictly and held still). Any other NPC event menu is the game's own window
 * (the cluster beside it) from its first frame: never the host's own card of it, never one of Full UI's */
static char g_fu_card_name[9];
static int
	g_fu_ev_rows; /* (r17o) the window in front has no captions of its own: an NPC event menu (its rows the event's) */
void modern_fullui_menu_card(const char *short_name)
{
	snprintf(g_fu_card_name, sizeof g_fu_card_name, "%s",
		 short_name ? short_name : "");
}
static char g_fu_claim
	[9]; /* (r17f) a window Full UI's own page draws in place (the Job Change grid): hidden, any kind but talk */
void modern_fullui_claim(const char *short_name)
{
	snprintf(g_fu_claim, sizeof g_fu_claim, "%s",
		 short_name ? short_name : "");
}
_Static_assert(MODERN_FU_TILES == 1 && MODERN_FU_TALK == 2 &&
		       MODERN_FU_WHOLE == 3,
	       "fullui_layout.h fu_sheet_hides: the kinds");
static int fu_classic_hidden(int kind)
{
	/* (a short choice, 3 items at most, stays: the alert card - yes / no is no window to open by hand; r17f2: the
     * decision in fullui_layout.h, tests/fullui_claim_test.c) */
	return fu_sheet_hides(g_fu_claim, g_fu_list.name, kind,
			      SDL_GetAtomicInt(&g_fu_need_n),
			      SDL_GetAtomicInt(&g_fu_classic_mode),
			      SDL_GetAtomicInt(&g_fu_classic_show),
			      SDL_GetAtomicInt(&g_fu_floating));
}
int modern_fullui_classic(int op)
{
	if (op == 1)
		SDL_SetAtomicInt(&g_fu_classic_show, 1);
	else if (op == 2 || op == 3)
		SDL_SetAtomicInt(&g_fu_classic_mode, op == 2);
	return g_fu > 0 &&
	       fu_classic_hidden(SDL_GetAtomicInt(&g_fu_shown_kind));
}
/* the NPCs' lines (text_in's modes for talk), the last few, for the talk window */
enum { FU_NTALK = 8 };
static struct {
	char text[FU_NTALK][320];
	char lines[FU_NTALK]
		  [320]; /* (r17n) the same line with the game's own line breaks kept (the talk bubble's) */
	uint64_t at[FU_NTALK];
	int next;
} g_fu_talk;
#include "fu_talk.h"
#include "fu_child.h"
static FuTalkConv
	g_fu_talk_c; /* (fixes 12-11) one conversation, one look (fu_talk.h) */
static int
	g_fu_talk_held; /* (fixes 12-11) the bubble held between two pages: no window under it, taps do nothing */
static uint32_t
	g_fu_talk_back; /* (r17n) a talk window whose line was not read (none, or U+FFFD in it): the game draws it, 0 none */
/* (showcase) /fullui bubble on | off (Lua: xi.panel.talk_bubble): the r17n speech bubble, else the round-11 story card */
static SDL_AtomicInt g_fu_bubble = { 1 };
void modern_fullui_bubble(int on)
{
	SDL_SetAtomicInt(&g_fu_bubble, on ? 1 : 0);
}
/* (toggles) Layout > Customize: the game's own windows asked for (modern.h); never before a character is loaded */
static SDL_AtomicInt g_fu_game_parts;
/* (12-11f heat) Customize > "Battery saver (30 fps)": the same frame-rate pick as Config > Modern > Performance >
 * Frame Rate (@fps), 2 = 30 fps, 1 = 60; 0 only asks. Returns the divisor in effect (0: a limit, not a divisor) */
int modern_fullui_frame_rate(int divisor)
{
	if (divisor == 1 || divisor == 2) {
		if (g_setup.fps_divisor)
			*g_setup.fps_divisor = (uint32_t)divisor;
		if (g_setup.fps_limit)
			*g_setup.fps_limit = 0u;
		if (g_setup.fps_chosen)
			g_setup.fps_chosen();
		g_host_touched = 1;
	}
	return g_setup.fps_divisor ? (int)*g_setup.fps_divisor : 1;
}
void modern_fullui_game_parts(int mask)
{
	SDL_SetAtomicInt(&g_fu_game_parts, mask & (1 | 2 | 4 | 8 | 32));
} /* (12-11d) 4 the target bar, 8 the status icons */
int modern_fullui_game_parts_on(void)
{
	return g_fu == 1 && !modern_pregame() ?
		       SDL_GetAtomicInt(&g_fu_game_parts) :
		       0;
}
int modern_fullui_bubble_on(void)
{
	return SDL_GetAtomicInt(&g_fu_bubble) != 0;
}
static uint64_t
	g_fu_talk_cut; /* (r17j) a talk window over at: lines up to here are not the next talk window's */
static uint32_t g_fu_party; /* the party list's window while it is moved away */
static int g_fu_party_x, g_fu_party_y;
static uint64_t
	g_fu_hide_until; /* SDL_GetTicks: the party list hidden until then */
static int g_fu_key,
	g_fu_key_t; /* the key being pressed (DIK) and its frames */
static const char FU_PARTY[] = "menu    ptw0    "; /* the party list's layout */

/* (heal) a call into the game's code from Full UI's host side: under the crash guard (fu_tc, below) */
static uint32_t fu_tc(const char *site, uint32_t fn, uint32_t self, unsigned n,
		      const uint32_t *a);
static int
	g_fu_lock_depth; /* (heal) g_fu_lock taken inside fullui_frame (game thread): the guard's undo after a fault */
#define FU_LOCK() (SDL_LockMutex(g_fu_lock), ++g_fu_lock_depth)
#define FU_UNLOCK() (--g_fu_lock_depth, SDL_UnlockMutex(g_fu_lock))
static void fu_log(const char *fmt, ...)
{
	char line[4096]; /* (fullui-model: a model's record is one line) */
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(line, sizeof line, fmt, ap);
	va_end(ap);
	fprintf(stderr, "[fullui] %s\n", line);
	static char path[1100];
	if (!path[0]) {
#if defined(__APPLE__) && TARGET_OS_IPHONE
		const char *home = getenv(
			"HOME"); /* the app's container: Documents, as host64.log (ios_main.c) */
		snprintf(path, sizeof path, "%s/Documents/fullui.log",
			 home ? home : ".");
#else
		char *pref = SDL_GetPrefPath(XI_PREF_ORG, XI_PREF_APP);
		snprintf(path, sizeof path, "%sfullui.log", pref ? pref : "");
		SDL_free(pref);
#endif
	}
	FILE *f = fopen(path, "a");
	/* (r17m) fullui.log grew without end across starts (1.2 MB on the phone since Dec 6): at 4 MB it becomes
     * fullui.log.1 (the one before goes) and a new one starts; checked every 200 lines */
	static SDL_AtomicInt lines;
	if (f && (SDL_AddAtomicInt(&lines, 1) % 200) == 0 && ftell(f) >= 0 &&
	    fseek(f, 0, SEEK_END) == 0 && ftell(f) >= 4L * 1024 * 1024) {
		char old[1110];
		fclose(f);
		snprintf(old, sizeof old, "%s.1", path);
		rename(path, old);
		f = fopen(path, "a");
	}
	if (f) {
		time_t now = time(NULL);
		char when[32];
		strftime(when, sizeof when, "%Y-%m-%d %H:%M:%S",
			 localtime(&now));
		fprintf(f, "%s %s\n", when, line);
		fclose(f);
	}
}

int modern_fullui(void)
{
	if (g_fu < 0) {
		g_fu_lock = SDL_CreateMutex();
		const char *v = getenv(
			"FFXI_FULLUI"); /* a desktop's test; the phone's has none: off */
		g_fu = v && (v[0] == '1' || v[0] == '2') ? v[0] - '0' : 0;
		if (g_fu)
			fu_log("on from FFXI_FULLUI (%s)",
			       g_fu == 2 ? "both" : "on");
	}
	return g_fu;
}

/* the window in front's getter, as 2026-11-02 has it: WINDOW_HELP +6 mov ecx, MGR; call it; it is
 * 8b 41 54 c3 */
static void fullui_check(void)
{
	g_fu_checked = 1;
	const uint8_t *h = GUEST_PTR(WINDOW_HELP);
	if (h[6] == 0xb9 && rd32(WINDOW_HELP + 7) == (uint32_t)MGR &&
	    h[11] == 0xe8) {
		const uint8_t *f =
			GUEST_PTR(WINDOW_HELP + 16 + rd32(WINDOW_HELP + 12));
		g_fu_front_ok = f[0] == 0x8b && f[1] == 0x41 && f[2] == 0x54 &&
				f[3] == 0xc3;
	}
	fu_log("the window in front: %s",
	       g_fu_front_ok ? "MGR +0x54" :
			       "not as known (nothing shown, no taps)");
}

/* the manager's open window named name16 (a layout's 16), or win itself if it is open; 0 none */
static uint32_t fullui_find(const char *name16, uint32_t win)
{
	int n = 0;
	for (uint32_t node = rd32(MGR); node && n < 512;
	     node = rd32(node), ++n) {
		uint32_t w = rd32(node + 0x10);
		if (!w || rd8(node + 0x14))
			continue;
		if (win && w == win)
			return w;
		uint32_t layout = name16 ? rd32(w + 4) : 0;
		if (layout && !memcmp(GUEST_PTR(layout + 0x46), name16, 16))
			return w;
	}
	return 0;
}

/* the item of win under (x, y) in the menus' pixels, else the nearest within FU_SNAP; 0 none */
static int fullui_item_at(uint32_t win, int x, int y)
{
	int count = (int16_t)rd16(win + 0x58), best = 0,
	    best_d = FU_SNAP * FU_SNAP + 1;
	for (int item = 1; item <= count && item < 256; ++item) {
		if (!fu_tc("fullui_item_at", WINDOW_PART, win, 1,
			   (uint32_t[]){ (uint32_t)item }))
			continue;
		wr32(g_scratch + 48, 0), wr32(g_scratch + 52, 0);
		fu_tc("fullui_item_at", WINDOW_RECT, win, 4,
		      (uint32_t[]){ g_scratch + 48, (uint32_t)item, 0, 0 });
		int x0 = (int16_t)rd16(g_scratch + 48),
		    y0 = (int16_t)rd16(g_scratch + 50);
		int x1 = (int16_t)rd16(g_scratch + 52),
		    y1 = (int16_t)rd16(g_scratch + 54);
		if (x1 <= x0 || y1 <= y0)
			continue;
		int dx = x < x0	 ? x0 - x :
			 x >= x1 ? x - x1 + 1 :
				   0,
		    dy = y < y0	 ? y0 - y :
			 y >= y1 ? y - y1 + 1 :
				   0;
		if (dx * dx + dy * dy < best_d)
			best_d = dx * dx + dy * dy, best = item;
	}
	return best;
}

/* the party list out of sight (hide), or back where it was */
static void fullui_party(int hide)
{
	if (g_fu_party && !fullui_find(NULL, g_fu_party))
		g_fu_party =
			0; /* closed: a new one opens where the game puts it */
	if (!hide) {
		if (g_fu_party) {
			fu_tc("fullui_party", WIN_SETPOS, g_fu_party, 2,
			      (uint32_t[]){ (uint32_t)g_fu_party_x,
					    (uint32_t)g_fu_party_y });
			fu_log("party list back at %d,%d", g_fu_party_x,
			       g_fu_party_y);
			g_fu_party = 0;
		}
		return;
	}
	uint32_t w = g_fu_party ? g_fu_party : fullui_find(FU_PARTY, 0);
	if (!w)
		return;
	int x = (int16_t)rd16(w + 0x52), y = (int16_t)rd16(w + 0x54);
	if (y == FU_HIDE_Y && w == g_fu_party)
		return;
	if (y !=
	    FU_HIDE_Y) /* (the game put it back: its place now is where it goes back to) */
		g_fu_party_x = x, g_fu_party_y = y;
	g_fu_party = w;
	fu_tc("fullui_party", WIN_SETPOS, w, 2,
	      (uint32_t[]){ (uint32_t)x, (uint32_t)FU_HIDE_Y });
	fu_log("party list hidden (was at %d,%d)", g_fu_party_x, g_fu_party_y);
}

void modern_fullui_hide_party(void)
{
	if (modern_fullui() > 0)
		g_fu_hide_until = SDL_GetTicks() + FU_HIDE_MS;
}

int modern_fullui_party_hidden(void)
{
	return g_fu_party != 0;
}

/* (round 9) Full UI's own views in place of some game windows, by the layout's short name: the game's window is
 * closed (Escape, as the pad's Cancel) and the addon is told which of its pages to show (xi.ui.lifted's 7th
 * value, once). Never lifted as a picture either: the chat line (the addon's compose bar draws over it). */
static const struct {
	const char *layout;
	const char *page;
} FU_REPLACE[] = {
	{ "menu    inventor", "Bags" }, /* the item list */
	{ "menu    menuwind", "Menu" }, /* the main menu */
	{ "menu    equip   ",
	  "Equipment" }, /* the equipment window: our Equipment page, slots and a picker (round 10; round 9: Status) */
	/* (step B) the magic and ability lists: our pages built from data (xi_ui_actions); a tap there runs the game's
     * own /ma, /ja, /ws, /pet command */
	{ "menu    mgcmenu ", "Magic" },
	{ "menu    magic   ", "Magic" },
	{ "menu    abimenu ", "Abilities" },
	{ "menu    abiselec", "Abilities" },
	{ "menu    ability ", "Abilities" },
	/* (round 10) the action menu on a target (Magic, Abilities, Items, Check, Attack / Disengage ...): our Actions
     * page, its rows for the situation; its "Game menu" row opens the game's own again (modern_fullui_game_menu) */
	{ "menu    playermo", "Actions" },
	{ "menu    attackmo", "Actions" },
};
static SDL_AtomicU32
	g_fu_game_menu_at; /* (round 10) the game's own action menu asked for (ms): not replaced for 3 s */
static const char *const FU_NEVER_LIFT[] = {
	"menu    inline  ", /* the chat line: text entry (round 9: the compose bar) */
};
static const char *fu_replaced_by(const char *name16)
{
	for (size_t i = 0; i < sizeof FU_REPLACE / sizeof FU_REPLACE[0]; ++i)
		if (!memcmp(name16, FU_REPLACE[i].layout, 16))
			return FU_REPLACE[i].page;
	return NULL;
}
static int fu_never_lift(const char *name16)
{
	for (size_t i = 0; i < sizeof FU_NEVER_LIFT / sizeof FU_NEVER_LIFT[0];
	     ++i)
		if (!memcmp(name16, FU_NEVER_LIFT[i], 16))
			return 1;
	return 0;
}
/* (r17f3, host ask 1) xi.ui.hold(name, seconds): a game window Full UI drives itself (the Items window, so Drop, Sort and
 * Move go through the game's own handlers) kept open under Full UI: while held it is neither closed for our page
 * (FU_REPLACE) nor lifted as a sheet. Never longer than FU_HOLD_MAX_S; released at its time, when asked (seconds 0),
 * on Full UI off, on a zone-in (packet 0x00A), and once the window has been gone 1 s. Released, a window still open is
 * handled as ever (closed for our page, or lifted where the player sees it and can close it). Never the chat line, the
 * party list or a talk / event window. Builds no packets. The game's thread both ways (u_hold, fullui_frame). */
enum { FU_NHOLD = 4, FU_HOLD_MAX_S = 15 };
static struct {
	char name[17];
	uint64_t until, gone_at, since;
	int seen;
} g_fu_hold[FU_NHOLD];
static SDL_AtomicInt
	g_fu_hold_zone; /* a zone-in seen (the packet tap's thread): every hold released */
static void fu_hold_release(int i, const char *why)
{
	if (g_fu_hold[i].name[0])
		fu_log("hold %.8s released: %s", g_fu_hold[i].name + 8, why);
	memset(&g_fu_hold[i], 0, sizeof g_fu_hold[i]);
}
static void fu_hold_release_all(const char *why)
{
	for (int i = 0; i < FU_NHOLD; ++i)
		fu_hold_release(i, why);
}
static void fu_hold_name16(const char *name, char out[17])
{
	/* "menu    " and the short name padded to 8, as the layouts' names */
	char shortn[9];
	snprintf(shortn, sizeof shortn, "%s", name);
	snprintf(out, 17, "menu    %-8s", shortn);
}
const char *modern_fullui_hold(const char *name, double seconds)
{
	if (!fu_short_ok(name))
		return "the window's short name (1 to 8 of a-z 0-9 _, as xi.ui.items().name without \"menu\")";
	if (g_fu <= 0)
		return "Full UI is off";
	char n16[17];
	fu_hold_name16(name, n16);
	if (fu_never_lift(n16) || !memcmp(n16, FU_PARTY, 16) ||
	    !memcmp(n16, "menu    rem4", 12))
		return "never held: the chat line, the party list and talk windows";
	int at = -1, free_i = -1;
	for (int i = 0; i < FU_NHOLD; ++i) {
		if (!memcmp(g_fu_hold[i].name, n16, 16))
			at = i;
		if (!g_fu_hold[i].name[0] && free_i < 0)
			free_i = i;
	}
	if (!(seconds > 0.0)) {
		if (at >= 0)
			fu_hold_release(at, "asked");
		return NULL;
	}
	if (at < 0)
		at = free_i;
	if (at < 0)
		return "four windows held already";
	if (seconds > FU_HOLD_MAX_S)
		seconds = FU_HOLD_MAX_S;
	if (!g_fu_hold[at].name[0])
		memcpy(g_fu_hold[at].name, n16, 17),
			g_fu_hold[at].since = SDL_GetTicks(),
			fu_log("hold %.8s for %.1f s", n16 + 8, seconds);
	g_fu_hold[at].until = SDL_GetTicks() + (uint64_t)(seconds * 1000.0);
	return NULL;
}
void modern_fullui_hold_zone(void)
{
	SDL_SetAtomicInt(&g_fu_hold_zone, 1);
}
/* each frame: the holds' ends; whether the window named is held now */
static void fu_hold_frame(void)
{
	uint64_t now = SDL_GetTicks();
	if (SDL_SetAtomicInt(&g_fu_hold_zone, 0))
		fu_hold_release_all("zone-in");
	for (int i = 0; i < FU_NHOLD; ++i) {
		if (!g_fu_hold[i].name[0])
			continue;
		/* (r17g watchdog: fu_guard.h, tests/fullui_guard_test.c) */
		int r = fu_hold_tick(
			&g_fu_hold[i].seen, &g_fu_hold[i].gone_at,
			g_fu_hold[i].since, g_fu_hold[i].until, now,
			now >= g_fu_hold[i].until ?
				0 :
				fullui_find(g_fu_hold[i].name, 0) != 0);
		if (r)
			fu_hold_release(i, r == 1 ? "its time" :
					   r == 2 ? "the window closed" :
						    "the window never showed");
	}
}
static int fu_held(const char *name16)
{
	for (int i = 0; i < FU_NHOLD; ++i)
		if (g_fu_hold[i].name[0] &&
		    !memcmp(g_fu_hold[i].name, name16, 16))
			return 1;
	return 0;
}

static char g_fu_front_short
	[9]; /* the window in front's short name ("" none), under g_fu_lock */
static char g_fu_replace_page
	[12]; /* the page to show for a replaced window, taken once */

/* a key to press (DIK), after those before it */
static void fu_key(uint8_t dik)
{
	if (g_fu_s.nkeys < FU_NKEYS)
		g_fu_s.keys[g_fu_s.nkeys++] = dik;
}

/* (typing lane) xi.ui.offer_item: an item into the open trade / the delivery box's send side through the game's own
 * windows (fu_offer.h). Under g_fu_lock; run each frame by fullui_frame once the window in front is read. */
static FuOffer g_fu_offer;
static int g_fu_offer_logged = -1;
int xi_chat_typing(
	void); /* addons/hooks.c (addons_none.c): the game's input line typed in */
static void fu_offer_frame(uint32_t front)
{
	if (g_fu_offer.stage == FU_OFFER_IDLE)
		return;
	FuOfferView v;
	memset(&v, 0, sizeof v);
	snprintf(v.front, sizeof v.front, "%s", front ? g_fu_list.name : "");
	v.n = front ? g_fu_list.n : 0;
	v.cursor_pos = -1;
	for (int i = 0; i < v.n; ++i)
		if (g_fu_list.item[i] == g_fu_list.cursor)
			v.cursor_pos = i;
	v.top = g_fu_list.top;
	v.keys_busy = g_fu_key != 0 || g_fu_s.nkeys > 0 || g_fu_s.tap;
	v.line_open = xi_chat_typing();
	int arg = 0, a = fu_offer_step(&g_fu_offer, &v, SDL_GetTicks(), &arg);
	if (a == FU_OA_PICK && front)
		g_fu_s.tap = 1, g_fu_s.titem = arg, g_fu_s.tonly = 0,
		g_fu_s.tfront = front;
	else if (a == FU_OA_KEY)
		fu_key((uint8_t)arg);
	if (g_fu_offer.stage != g_fu_offer_logged) {
		g_fu_offer_logged = g_fu_offer.stage;
		fu_log("offer: %s (front %s, %d items, cursor row %d, top %d, row wanted %d)%s%s",
		       fu_offer_stage_name(g_fu_offer.stage), v.front, v.n,
		       v.cursor_pos, v.top, g_fu_offer.row,
		       g_fu_offer.why ? ": " : "",
		       g_fu_offer.why ? g_fu_offer.why : "");
		if (g_fu_offer.stage == FU_OFFER_DONE && g_fu_offer.why &&
		    !strcmp(g_fu_offer.why, "name")) {
			/* the delivery's name next: the iOS bar comes up for the game's line, dressed for it (host64.c line mode) */
			modern_fullui_compose_purpose_set(2);
			modern_fullui_compose_look_set("To",
						       "Who to send it to");
		}
	}
}
const char *modern_fullui_offer(int which, int slot_item, int row, int count,
				int held)
{
	if (g_fu <= 0 || !g_fu_lock)
		return "Full UI is off";
	SDL_LockMutex(g_fu_lock);
	const char *why = fu_offer_begin(&g_fu_offer, which, slot_item, row,
					 count, held, g_fu_front_short,
					 SDL_GetTicks());
	SDL_UnlockMutex(g_fu_lock);
	fu_log("offer: %s slot %d row %d x%d of %d: %s",
	       which == 1 ? "trade" : "post", slot_item, row, count, held,
	       why ? why : "started");
	return why;
}
/* the driver's stage (fu_offer.h FU_OFFER_*) and its note (a failure's reason, DONE's "in" / "name") */
int modern_fullui_offer_state(char *note, size_t n)
{
	if (!g_fu_lock)
		return snprintf(note, n, "%s", ""), 0;
	SDL_LockMutex(g_fu_lock);
	int st = g_fu_offer.stage;
	snprintf(note, n, "%s", g_fu_offer.why ? g_fu_offer.why : "");
	SDL_UnlockMutex(g_fu_lock);
	return st;
}

/* the keys pressed in turn: down a frame, up three frames later, a frame between */
static void fullui_keys(void)
{
	if (g_fu_key) {
		if (++g_fu_key_t == 3)
			input_inject_key((uint8_t)g_fu_key, 0);
		else if (g_fu_key_t >= 4)
			g_fu_key = 0;
		return;
	}
	SDL_LockMutex(g_fu_lock);
	if (g_fu_s.nkeys) {
		g_fu_key = g_fu_s.keys[0], g_fu_key_t = 0;
		memmove(g_fu_s.keys, g_fu_s.keys + 1, (size_t)--g_fu_s.nkeys);
	}
	SDL_UnlockMutex(g_fu_lock);
	if (g_fu_key)
		input_inject_key((uint8_t)g_fu_key, 1);
}

/* the game's window in front: its item at (x, y) - the menus' pixels - or the nearest gets the cursor,
 * then Enter; the item, 0 none */
static int fullui_tap(int x, int y)
{
	uint32_t front = g_fu > 0 && g_fu_front_ok ? rd32(MGR + 0x54) : 0;
	if (!front || !fullui_find(NULL, front))
		return 0;
	if (!g_scratch)
		g_scratch = gheap_alloc(64, 1);
	int item = fullui_item_at(front, x, y);
	uint32_t layout = rd32(front + 4);
	fu_log("tap %d,%d on %.16s: item %d", x, y,
	       layout ? (const char *)GUEST_PTR(layout + 0x46) : "?", item);
	if (!item)
		return 0;
	if ((int16_t)rd16(front + 0x4c) != item)
		fu_tc("fullui_tap", WINDOW_CURSOR, front, 2,
		      (uint32_t[]){ (uint32_t)item, 1 });
	SDL_LockMutex(g_fu_lock);
	fu_key(0x1c); /* DIK_RETURN: the next frame, after the cursor moved */
	SDL_UnlockMutex(g_fu_lock);
	return item;
}

int modern_fullui_tap(int x, int y)
{
	return modern_fullui() > 0 ? fullui_tap(x, y) : 0;
}

#include "fu_pregame.h" /* (r17o) fu_win_class, fu_pregame_step: Full UI before the game */

static void fullui_off(void)
{
	fu_hold_release_all("Full UI off");
	g_fu_pass_win = 0, g_fu_pass_name[0] = 0;
	g_fu_talk_back = 0, g_fu_talk_c.conv_game = 0, g_fu_talk_c.seen = 0,
	g_fu_talk_held = 0; /* (r17n; fixes 12-11) */
	d3d8_fullui_menu(0, 0);
	fu_crop(NULL, NULL, 0, 0, 0, 0);
	fullui_party(0);
	SDL_LockMutex(g_fu_lock);
	g_fu_s.v.kind = 0, g_fu_s.down = 0, g_fu_s.tap = 0, g_fu_s.nkeys = 0;
	SDL_UnlockMutex(g_fu_lock);
	if (g_fu_key)
		input_inject_key((uint8_t)g_fu_key, 0), g_fu_key = 0;
}

/* (round 12) the Utility pop-up's Full UI switch (touch.c, the UI thread): asked for here, done by the game's
 * thread at its next frame (modern_frame), as /fullui on | off is */
static SDL_AtomicInt g_fu_toggle_want;
void modern_fullui_toggle(void)
{
	SDL_SetAtomicInt(&g_fu_toggle_want, 1);
}

static int
	g_fu_away; /* (r17o) Full UI's mode put aside before the game (0: not away) */
/* (hot-host) Full UI turned off after being on this session (Touch Controller entered from Touch): touch.c's Kraken
 * button shows; 0 for a player who never turns Full UI on (the screen as before) */
static SDL_AtomicInt g_fu_left;
int modern_fullui_left(void)
{
	return SDL_GetAtomicInt(&g_fu_left);
}
int modern_fullui_away(void)
{
	return g_fu_away;
}

int modern_fullui_set(int mode)
{
	modern_fullui();
	mode = mode < 0 ? 0 : mode > 2 ? 2 : mode;
	if (!mode &&
	    g_fu_away) /* (r17o) /fullui off before the game: stays off in the zone */
		g_fu_away = 0,
		fu_log("off before the game: stays off in the zone");
	if (mode != g_fu) {
		if (!mode &&
		    g_fu > 0) /* (hot-host) Touch left for Touch Controller: the Kraken button may bring it back (touch.c) */
			SDL_SetAtomicInt(&g_fu_left, 1);
		g_fu = mode;
		if (!mode)
			fullui_off();
		fu_log("%s",
		       mode == 2 ?
			       "on, the interface on the picture too (both)" :
		       mode ? "on" :
			      "off");
	}
	return g_fu;
}

/* (r17m) the game's text (Shift-JIS with FFXI's codes) as UTF-8 for Full UI, through the one converter (res.c's
 * res_utf8: CP932, colours and controls out, auto-translate as {phrase}, an unreadable pair U+FFFD), cut to cap at a
 * character boundary. Every host path that hands game words to Full UI's Lua goes through it (r17m: Japanese was
 * dropped here as "two bytes left out"). */
/* k bytes of s kept whole: back to the start of a UTF-8 character that would not fit (s[k] is where it ends) */
static int fu_utf8_fit(const char *s, int k)
{
	int j = k;
	while (j > 0 && ((uint8_t)s[j - 1] & 0xC0) == 0x80)
		--j;
	if (j == 0)
		return 0;
	uint8_t c = (uint8_t)s[j - 1];
	int len = c < 0x80 ? 1 : c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : 2;
	return (j - 1) + len <= k ? k : j - 1;
}
/* snprintf("%s") that never ends inside a UTF-8 character */
static void fu_copy_utf8(char *dst, size_t cap, const char *src)
{
	if (!cap)
		return;
	size_t n = strlen(src);
	if (n >= cap)
		n = (size_t)fu_utf8_fit(src, (int)cap - 1);
	memcpy(dst, src, n);
	dst[n] = 0;
}
static size_t fu_game_utf8(const uint8_t *raw, size_t n, char *out, size_t cap)
{
	char tmp[1024];
	if (!cap)
		return 0;
	size_t w = res_utf8((const char *)raw, n, tmp, sizeof tmp, 0);
	if (w >= sizeof tmp)
		w = sizeof tmp - 1;
	if (w >= cap)
		w = cap - 1;
	while (w > 0 &&
	       ((uint8_t)tmp[w] & 0xC0) == 0x80) /* never half a character */
		--w;
	memcpy(out, tmp, w);
	out[w] = 0;
	return w;
}

/* a line on its way to the chat log (hooks.c, text_in): an NPC's (talk's modes) kept for the talk window,
 * its colour and wait codes taken out */
void modern_fullui_text(int mode, const char *s)
{
	if (g_fu <= 0 || !s)
		return;
	if (!(mode == 142 || mode == 144 || (mode >= 150 && mode <= 153)))
		return;
	char out[320], u8[320];
	size_t n = 0;
	fu_game_utf8(
		(const uint8_t *)s, strlen(s), u8,
		sizeof u8); /* (r17m) Shift-JIS to UTF-8, codes out, braces kept */
	for (const uint8_t *p = (const uint8_t *)u8; *p && n + 1 < sizeof out;
	     ++p) {
		uint8_t c = *p;
		if (c < 0x20)
			c = ' ';
		if (c == ' ' && (n == 0 || out[n - 1] == ' '))
			continue;
		out[n++] = (char)c;
	}
	while (n && out[n - 1] == ' ')
		--n;
	out[n] = 0;
	if (!n)
		return;
	/* (r17n) the bubble's copy: the game's own line breaks (res_utf8: 0x07 / 0x0A as '\n') kept, the rest as above;
     * no space beside a break, no break at either end */
	char ln[320];
	size_t m = 0;
	for (const uint8_t *p = (const uint8_t *)u8; *p && m + 1 < sizeof ln;
	     ++p) {
		uint8_t c = *p;
		if (c != '\n' && c < 0x20)
			c = ' ';
		if (c == ' ' &&
		    (m == 0 || ln[m - 1] == ' ' || ln[m - 1] == '\n'))
			continue;
		if (c == '\n') {
			while (m && ln[m - 1] == ' ')
				--m;
			if (m == 0)
				continue;
		}
		ln[m++] = (char)c;
	}
	while (m && (ln[m - 1] == ' ' || ln[m - 1] == '\n'))
		--m;
	ln[m] = 0;
	SDL_LockMutex(g_fu_lock);
	int prev = (g_fu_talk.next + FU_NTALK - 1) % FU_NTALK;
	if (g_fu_talk.at[prev] &&
	    !strcmp(g_fu_talk.text[prev],
		    out)) /* the same line again (it can come twice): once */
	{
		SDL_UnlockMutex(g_fu_lock);
		return;
	}
	int i = g_fu_talk.next;
	memcpy(g_fu_talk.text[i], out, n + 1);
	memcpy(g_fu_talk.lines[i], ln, m + 1);
	g_fu_talk.at[i] = SDL_GetTicks() + 1; /* (never 0: none) */
	g_fu_talk.next = (i + 1) % FU_NTALK;
	SDL_UnlockMutex(g_fu_lock);
	fu_log("talk line (mode %d, %zu chars): %.240s", mode, n, out);
}

/* the talk window's text: the NPC's newest line; under g_fu_lock */
static void fullui_talk_text(char *who, size_t wcap, char *out, size_t cap,
			     uint64_t since)
{
	out[0] = who[0] = 0;
	int last = (g_fu_talk.next + FU_NTALK - 1) % FU_NTALK;
	/* the newest line only (each Enter brings the next); one a little before the window opened counts */
	if (!g_fu_talk.at[last] || g_fu_talk.at[last] + 10000 < since ||
	    g_fu_talk.at[last] <= g_fu_talk_cut)
		return;
	const char *t = g_fu_talk.text[last];
	const char *sep =
		strstr(t, " : "); /* "Name : what they say": the name apart */
	if (sep && sep > t && sep - t < 40) {
		snprintf(who, wcap, "%.*s", (int)(sep - t), t);
		t = sep + 3;
	}
	snprintf(out, cap, "%s", t);
}

/* (r17n) the talk bubble's text: as fullui_talk_text, the game's line breaks kept (g_fu_talk.lines); the speaker only
 * where the line itself names one ("Name : ..." on its first line), never guessed; under g_fu_lock */
static void fullui_talk_card_text(char *who, size_t wcap, char *out, size_t cap,
				  uint64_t since)
{
	out[0] = who[0] = 0;
	int last = (g_fu_talk.next + FU_NTALK - 1) % FU_NTALK;
	if (!g_fu_talk.at[last] || g_fu_talk.at[last] + 10000 < since ||
	    g_fu_talk.at[last] <= g_fu_talk_cut)
		return;
	const char *t = g_fu_talk.lines[last];
	const char *nl = strchr(t, '\n');
	const char *sep = strstr(t, " : ");
	if (sep && sep > t && sep - t < 40 && (!nl || sep < nl)) {
		snprintf(who, wcap, "%.*s", (int)(sep - t), t);
		t = sep + 3;
		while (*t == ' ' || *t == '\n')
			++t;
	}
	snprintf(out, cap, "%s", t);
}

/* (r17n) a talk line the bubble may show: some text, none of it U+FFFD (a letter the converter could not read) */
static int fu_talk_readable(const char *s)
{
	int any = 0;
	for (const char *p = s; *p; ++p) {
		if ((uint8_t)p[0] == 0xEF && (uint8_t)p[1] == 0xBF &&
		    (uint8_t)p[2] == 0xBD)
			return 0;
		any |= *p != ' ' && *p != '\n';
	}
	return any;
}

/* the newest NPC line kept (any thread): its speaker and words; 0 none */
int modern_fullui_talk(char *who, size_t wcap, char *say, size_t cap)
{
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	fullui_talk_text(who, wcap, say, cap, SDL_GetTicks());
	SDL_UnlockMutex(g_fu_lock);
	return say[0] != 0;
}

/* the items' rects of win (WINDOW_RECT, those shown): their items and rects; how many */
static int fullui_items(uint32_t win, int *items, int (*rects)[4], int cap)
{
	int count = (int16_t)rd16(win + 0x58), n = 0;
	for (int item = 1; item <= count && item < 256 && n < cap; ++item) {
		if (!fu_tc("fullui_items", WINDOW_PART, win, 1,
			   (uint32_t[]){ (uint32_t)item }))
			continue;
		wr32(g_scratch + 48, 0), wr32(g_scratch + 52, 0);
		fu_tc("fullui_items", WINDOW_RECT, win, 4,
		      (uint32_t[]){ g_scratch + 48, (uint32_t)item, 0, 0 });
		int r[4] = { (int16_t)rd16(g_scratch + 48),
			     (int16_t)rd16(g_scratch + 50),
			     (int16_t)rd16(g_scratch + 52),
			     (int16_t)rd16(g_scratch + 54) };
		if (r[2] - r[0] < 4 || r[3] - r[1] < 4)
			continue;
		items[n] = item;
		memcpy(rects[n], r, sizeof r);
		n++;
	}
	return n;
}

/* the fixed captions of the game's windows (tools/fullui_names/gen.py from the menus' DAT): a tile
 * whose item has one shows it in the system font; the rest keep their lettering cut from the game's
 * menus, and each such (window, item) is written to the log once */
#include "fullui_names.inc"
static const char *fu_name(const char *layout16, int item)
{
	char s[9];
	memcpy(s, layout16 + 8, 8), s[8] = 0;
	for (int k = 7; k >= 0 && s[k] == ' '; --k)
		s[k] = 0;
	for (size_t i = 0; i < sizeof FU_NAMES / sizeof FU_NAMES[0]; ++i)
		if (FU_NAMES[i].item == item && !strcmp(FU_NAMES[i].layout, s))
			return FU_NAMES[i].name;
	static uint32_t said[512];
	static int nsaid;
	uint32_t h = 2166136261u;
	for (int k = 0; s[k]; ++k)
		h = (h ^ (uint8_t)s[k]) * 16777619u;
	h = (h ^ (uint32_t)item) * 16777619u;
	for (int k = 0; k < nsaid; ++k)
		if (said[k] == h)
			return NULL;
	if (nsaid < (int)(sizeof said / sizeof said[0]))
		said[nsaid++] = h;
	fu_log("caption: none known for item %d of %s (its lettering is drawn instead)",
	       item, s);
	return NULL;
}

/* (round 8) the captions only when the window holds every item its layout has: the game hides items by context
 * (the target's action menu, playermo: on a monster it shows 7 of its layout's items, and its items are counted
 * as shown, so the table's "Chat, Abilities, ..." landed on "Attack, Magic, ..." - Onzozo's screenshot). Any other
 * count: the window's own lettering (crops), logged once a window and count */
static int fu_caps_ok(const char *layout16, int n)
{
	char s[9];
	memcpy(s, layout16 + 8, 8), s[8] = 0;
	for (int k = 7; k >= 0 && s[k] == ' '; --k)
		s[k] = 0;
	int max = 0;
	for (size_t i = 0; i < sizeof FU_NAMES / sizeof FU_NAMES[0]; ++i)
		if (!strcmp(FU_NAMES[i].layout, s) && FU_NAMES[i].item > max)
			max = FU_NAMES[i].item;
	/* (round 9) more items than its layout's captioned ones (map0: 4 of 3, configwi: 15 of 13 - ours after the
     * game's): none hidden, the captioned ones where the layout has them */
	if (max == 0 || n >= max)
		return 1;
	static uint32_t said[256];
	static int nsaid;
	uint32_t h = 2166136261u;
	for (int k = 0; s[k]; ++k)
		h = (h ^ (uint8_t)s[k]) * 16777619u;
	h = (h ^ (uint32_t)n) * 16777619u;
	for (int k = 0; k < nsaid; ++k)
		if (said[k] == h)
			return 0;
	if (nsaid < (int)(sizeof said / sizeof said[0]))
		said[nsaid++] = h;
	fu_log("captions: %s shows %d of its layout's %d items: its own lettering instead (unverified)",
	       s, n, max);
	return 0;
}

/* (round 9) a lifted window's rows, sorted from what the game drew into the menu target (d3d8's quads): a row is kept
 * when lettering was drawn in it (two glyphs at least: a font sheet's quads, or glyph-sized ones when no font sheet
 * is known); a row with none (an empty slot, a frame sliver) is dropped. Only when the window shows lettering at
 * all (the quads are there to judge by): else every row is kept, as before. A page arrow (a narrow item at the
 * window's top or foot, far narrower than its rows) is no tile either: the pager's chevrons (and the swipe) page.
 * Returns the rows kept; *pager 1 when the window has page arrows. Each drop is logged once a window. */
static int fu_rows_filter(const char *name, const int c[4], int *items,
			  int (*rects)[4], int n, int *pager)
{
	*pager = 0;
	if (n <= 0)
		return n;
	int nq = 0;
	const D3d8FuQuad *dq = d3d8_fullui_quads(&nq);
	static FuInk q[2048];
	nq = nq > 2048 ? 2048 : nq;
	for (int i = 0; i < nq; ++i)
		q[i].x0 = dq[i].x0, q[i].y0 = dq[i].y0, q[i].x1 = dq[i].x1,
		q[i].y1 = dq[i].y1, q[i].font = dq[i].font;
	int has_cap[MODERN_FU_NT], cap_arrow[MODERN_FU_NT], keep[MODERN_FU_NT];
	n = n > MODERN_FU_NT ? MODERN_FU_NT : n;
	for (int i = 0; i < n; ++i) {
		const char *cap = fu_name(name, items[i]);
		has_cap[i] = cap != NULL;
		cap_arrow[i] = cap && (!SDL_strcasecmp(cap, "Prev") ||
				       !SDL_strcasecmp(cap, "Next") ||
				       !SDL_strcasecmp(cap, "Previous") ||
				       !SDL_strcasecmp(cap, "Previous Page") ||
				       !SDL_strcasecmp(cap, "Next Page"));
	}
	fu_rows_pick(c, (const int (*)[4])rects, has_cap, cap_arrow, n, q, nq,
		     keep);
	/* (round 9) a window whose items all have captions but for ones past its layout's (map0's 4th: a piece of its
     * frame and title): those are decoration, never tiles. Config's own pages after the game's stay (modern.c's) */
	{
		int capped = 0;
		for (int i = 0; i < n; ++i)
			capped += has_cap[i];
		if (capped > 0 && capped < n && capped * 2 >= n &&
		    memcmp(name, "menu    configwi", 16))
			for (int i = 0; i < n; ++i)
				if (!has_cap[i] && keep[i] == 1)
					keep[i] = 0;
	}
	static uint32_t said[256];
	static int nsaid;
	int m = 0;
	for (int i = 0; i < n; ++i) {
		if (keep[i] != 1) {
			*pager |= keep[i] == 2;
			uint32_t h = 2166136261u;
			for (int k = 0; k < 16; ++k)
				h = (h ^ (uint8_t)name[k]) * 16777619u;
			h = (h ^ (uint32_t)items[i] ^
			     (keep[i] == 2 ? 0x10000u : 0u)) *
			    16777619u;
			int seen = 0;
			for (int k = 0; k < nsaid; ++k)
				seen |= said[k] == h;
			if (!seen && nsaid < 256) {
				said[nsaid++] = h;
				fu_log("rows: %.16s item %d %s (%dx%d)", name,
				       items[i],
				       keep[i] == 2 ?
					       "a page arrow: the pager instead" :
					       "empty (no lettering drawn): dropped",
				       rects[i][2] - rects[i][0],
				       rects[i][3] - rects[i][1]);
			}
			continue;
		}
		items[m] = items[i];
		memcpy(rects[m], rects[i], sizeof rects[0]);
		++m;
	}
	return m;
}

static void fu_btn(ModernFuView *v, float x, float y, float w, float h,
		   const char *label, int key)
{
	if (v->nbtn >= 4)
		return;
	float *b = v->btn[v->nbtn];
	b[0] = x, b[1] = y, b[2] = w, b[3] = h;
	snprintf(v->btn_label[v->nbtn], sizeof v->btn_label[0], "%s", label);
	v->btn_key[v->nbtn++] = key;
}

/* (step B) a read-only look inside a game window the first time it comes in front (Full UI on; 48 kinds a run at
 * most): its handler (window +0xc), the text it holds (printable runs in its first 0x560 bytes, and strings its
 * pointers there reach), its items' help text (part +0x4c), and the list class's 32-byte rows (+0x13c, the query /
 * NPC choice handler's base, 0x1014f300 in 2026-11-02). Every read goes through xi_mapped; nothing is written or
 * called but WINDOW_PART, as the taps already do. It is how the rows' own data (message ids, item ids, strings) is
 * found, window by window, before the views read them as data. */
int xi_mapped(uint32_t a, uint32_t n);
static int fu_rd(uint32_t a, void *out, uint32_t n)
{
	if (a < 0x10000 || (uint64_t)a + n > 0x100000000ull || !xi_mapped(a, n))
		return 0;
	memcpy(out, GUEST_PTR(a), n);
	return 1;
}
static int
fu_str_at(uint32_t a, char *out,
	  int cap) /* a printable string (>= 4 bytes) at a, else 0; UTF-8 out */
{
	/* (r17m) printable ASCII and whole Shift-JIS characters (Japanese words), read raw, then converted */
	uint8_t raw[160];
	int n = 0, lim = (int)sizeof raw - 1;
	uint8_t c;
	while (n < lim && fu_rd(a + (uint32_t)n, &c, 1) && c) {
		if (c >= 0x20 && c < 0x7f)
			raw[n++] = c;
		else if (((c >= 0x81 && c <= 0x9f) ||
			  (c >= 0xe0 && c <= 0xfc)) &&
			 n + 1 < lim) {
			uint8_t t;
			if (!fu_rd(a + (uint32_t)n + 1, &t, 1) || t < 0x40 ||
			    t == 0x7f || t > 0xfc || !res_sjis_char(c, t))
				break;
			raw[n++] = c, raw[n++] = t;
		} else
			break;
	}
	raw[n] = 0;
	if (n < 4 || !(n >= lim - 1 || (fu_rd(a + (uint32_t)n, &c, 1) &&
					c == 0))) /* (long: kept, cut) */
	{
		out[0] = 0;
		return 0;
	}
	return (int)fu_game_utf8(raw, (size_t)n, out, (size_t)cap) ? n : 0;
}
/* (r17f) a question window's own words (Onzozo: "it doesn't tell me what I'm saying yes or no to"): the r17d probe of the
 * Moogle's comyn showed its handler's +0x1c pointing at "Moogle: Heading outside, kupo?". 0 when there is none */
static int fu_question(uint32_t win, char *out, int cap)
{
	uint32_t h = 0, p = 0;
	out[0] = 0;
	if (!win || !fu_rd(win + 0xc, &h, 4) || !h || !fu_rd(h + 0x1c, &p, 4) ||
	    !p)
		return 0;
	return fu_str_at(p, out, cap);
}
/* (r17f, request B: an event's choices by name, not "Choice N") the options of a window whose items have no fixed
 * caption (an NPC's query, home point, survival guide, waypoints): the game builds them from the event's message, the
 * same text whose first line fu_question reads. Two places are tried, in order:
 *   1. the handler's message read raw past its first line: FFXI's dialog text breaks lines with 0x07 (and 0x0a); the
 *      last n lines are the n options, the lines before them the question
 *   2. an array of n string pointers anywhere in the handler's first 0x560 bytes (one per item)
 * Each window's result is logged once (what was found, and the message's first 160 bytes in hex when nothing was),
 * so one play-through confirms or corrects it. Returns how many captions it filled (0 or n). */
static int fu_choices(uint32_t win, int n, char (*caps)[40], char *q, int qcap)
{
	uint32_t h = 0, p = 0;
	if (!win || n < 1 || n > MODERN_FU_NT || !fu_rd(win + 0xc, &h, 4) || !h)
		return 0;
	static uint32_t said_win;
	int say = win != said_win;
	said_win = win;
	/* 1: the message's lines */
	if (fu_rd(h + 0x1c, &p, 4) && p) {
		static uint8_t raw[1024];
		int len = 0;
		while (len < (int)sizeof raw - 1 &&
		       fu_rd(p + (uint32_t)len, raw + len, 1) && raw[len])
			++len;
		raw[len] = 0;
		char lines[48][120];
		int nl = 0, start = 0;
		for (int i = 0; i <= len && nl < 48; ++i) {
			uint8_t c = raw[i];
			/* (a line break: 0x07 / 0x0a; a Shift-JIS trail byte is never one, they are 0x40 and up) */
			if (c == 0 || c == 0x07 || c == 0x0a) {
				/* (r17m) the line's raw bytes through the one converter: Japanese kept (it was dropped here) */
				char u[240];
				fu_game_utf8(raw + start, (size_t)(i - start),
					     u, sizeof u);
				int k = 0;
				for (const char *q2 = u; *q2 && k < 119; ++q2)
					if (!(*q2 == ' ' &&
					      (k == 0 ||
					       lines[nl][k - 1] == ' ')))
						lines[nl][k++] = *q2;
				k = fu_utf8_fit(lines[nl], k); /* (cut whole) */
				while (k > 0 && lines[nl][k - 1] == ' ')
					--k;
				lines[nl][k] = 0;
				if (k > 0)
					++nl;
				start = i + 1;
			}
		}
		if (nl >= n + 1) {
			for (int i = 0; i < n; ++i)
				fu_copy_utf8(caps[i], 40, lines[nl - n + i]);
			if (q && qcap > 0) {
				int qk = 0;
				q[0] = 0;
				for (int i = 0; i < nl - n && qk < qcap - 1;
				     ++i)
					qk += snprintf(q + qk,
						       (size_t)(qcap - qk),
						       "%s%s", i ? " " : "",
						       lines[i]);
				q[fu_utf8_fit(q, (int)strlen(q))] =
					0; /* (r17m) never half a character at the cut */
			}
			if (say)
				fu_log("choices: %d options from the message's last lines (\"%s\" .. \"%s\")",
				       n, caps[0], caps[n - 1]);
			return n;
		}
		if (say) {
			char hex[400];
			int hk = 0;
			for (int i = 0;
			     i < len && i < 160 && hk < (int)sizeof hex - 4;
			     ++i)
				hk += snprintf(hex + hk,
					       sizeof hex - (size_t)hk, "%02x",
					       raw[i]);
			fu_log("choices: the message has %d lines for %d items; its bytes: %s",
			       nl, n, hex);
		}
	}
	/* 2: n string pointers in a row */
	static uint8_t buf[0x560];
	int got = 0;
	for (uint32_t o = 0; o < sizeof buf; o += 16)
		if (fu_rd(h + o, buf + o, 16))
			got = (int)o + 16;
		else
			break;
	for (int o = 0; o + 4 * n <= got; o += 4) {
		int ok = 1;
		for (int i = 0; i < n && ok; ++i) {
			uint32_t ptr;
			memcpy(&ptr, buf + o + 4 * i, 4);
			if (!ptr || ptr == p || !fu_str_at(ptr, caps[i], 40))
				ok = 0;
		}
		if (ok) {
			if (say)
				fu_log("choices: %d options from string pointers at handler +%03x (\"%s\" ..)",
				       n, o, caps[0]);
			return n;
		}
	}
	for (int i = 0; i < n; ++i)
		caps[i][0] = 0;
	if (say)
		fu_log("choices: none found for %d uncaptioned items (rows stay \"Choice N\")",
		       n);
	return 0;
}
static void fullui_probe(uint32_t win, const char *name16)
{
	static char seen[48][17];
	static int nseen, nquery;
	static uint32_t last_win;
	if (win == last_win)
		return;
	last_win = win;
	/* (an NPC's choices: each time, 24 at most - their rows differ by NPC) */
	if (!memcmp(name16, "menu    query   ", 16)) {
		if (++nquery > 24)
			return;
		goto look;
	}
	for (int i = 0; i < nseen; ++i)
		if (!memcmp(seen[i], name16, 16))
			return;
	if (nseen >= 48)
		return;
	memcpy(seen[nseen++], name16, 17);
look:;
	uint32_t h = 0, vt = 0;
	fu_rd(win + 0xc, &h, 4);
	if (h)
		fu_rd(h, &vt, 4);
	int16_t count = 0, cur = 0;
	fu_rd(win + 0x58, &count, 2), fu_rd(win + 0x4c, &cur, 2);
	fu_log("probe %.16s: window %08x handler %08x vtable %08x, %d items, cursor %d",
	       name16, win, h, vt, count, cur);
	if (!h)
		return;
	static uint8_t buf[0x560];
	memset(buf, 0, sizeof buf);
	int got = 0;
	for (uint32_t o = 0; o < sizeof buf; o += 16)
		if (fu_rd(h + o, buf + o, 16))
			got = (int)o + 16;
		else
			break;
	char line[400], str[64];
	int lines = 0;
	for (int o = 0; o < got && lines < 40;) {
		int n = 0;
		while (o + n < got && buf[o + n] >= 0x20 && buf[o + n] < 0x7f &&
		       n < 60)
			++n;
		if (n >= 4 && (o + n >= got || buf[o + n] == 0)) {
			fu_log("probe %.8s: +%03x \"%.*s\"", name16 + 8, o, n,
			       (const char *)buf + o);
			++lines;
		}
		o += n ? n : 1;
	}
	for (int o = 0; o + 4 <= got && lines < 80; o += 4) {
		uint32_t ptr;
		memcpy(&ptr, buf + o, 4);
		if (ptr == h || ptr == win || ptr == vt)
			continue;
		if (fu_str_at(ptr, str, sizeof str))
			fu_log("probe %.8s: +%03x -> %08x \"%s\"", name16 + 8,
			       o, ptr, str),
				++lines;
	}
	for (int item = 1; item <= count && item <= 32; ++item) {
		uint32_t part = fu_tc("fullui_probe", WINDOW_PART, win, 1,
				      (uint32_t[]){ (uint32_t)item }),
			 help = 0;
		if (part && fu_rd(part + 0x4c, &help, 4) &&
		    fu_str_at(help, str, sizeof str))
			fu_log("probe %.8s: item %d help \"%s\"", name16 + 8,
			       item, str);
	}
	for (int r = 0; r < count && r < 12 && 0x13c + (r + 1) * 32 <= got;
	     ++r) {
		int k = 0;
		for (int b = 0; b < 32; b += 4) {
			uint32_t v;
			memcpy(&v, buf + 0x13c + r * 32 + b, 4);
			k += snprintf(line + k, sizeof line - (size_t)k,
				      " %08x", v);
		}
		fu_log("probe %.8s: row %d:%s", name16 + 8, r, line);
	}
}

/* each frame, on the game's thread, once the menus are in (modern_frame) */
/* (fullui-model) the front window's model from last frame's quads (d3d8_fullui_quads) and this frame's items
 * (g_fu_list, under g_fu_lock); written to fullui.log when it changed (record mode: also while a sheet of Full UI's
 * hides the window, the game still draws it into the menus' target), and each letter cell the table does not
 * know, once (what the phone's run adds to the table) */
static void fu_model_build(uint32_t front, const char *name)
{
	static FutCell cells[96];
	static int ncells = -1;
	if (ncells < 0) {
		int nu = 0;
		const UiGlyph *u = ui_menu_glyphs(&nu);
		ncells = 0;
		for (int i = 0; i < nu && ncells < 96; ++i)
			cells[ncells++] = (FutCell){ u[i].c, u[i].u, u[i].v,
						     u[i].w, u[i].h, u[i].top };
	}
	memset(&g_fu_model, 0, sizeof g_fu_model);
	if (!front)
		return;
	int nq = 0;
	const D3d8FuQuad *q = d3d8_fullui_quads(&nq);
	static FutGlyph gl[1024];
	static FutLine ln[128];
	int ng = fut_glyphs(cells, ncells, q, nq, gl, 1024);
	int nl = fut_lines(gl, ng, ln, 128);
	int wc[4];
	for (int k = 0; k < 4; ++k)
		wc[k] = (int16_t)rd16(front + 0x3a + 2 * k);
	int unknown[MODERN_FU_NT];
	g_fu_model.ok = 1;
	memcpy(g_fu_model.name, name + 8, 8);
	for (int k = 7;
	     k >= 0 && (g_fu_model.name[k] == ' ' || !g_fu_model.name[k]); --k)
		g_fu_model.name[k] = 0;
	g_fu_model.n = g_fu_list.n, g_fu_model.cursor = g_fu_list.cursor;
	memcpy(g_fu_model.item, g_fu_list.item, sizeof g_fu_model.item);
	memcpy(g_fu_model.rect, g_fu_list.rect, sizeof g_fu_model.rect);
	fut_assign(ln, nl, wc, (const int (*)[4])g_fu_model.rect, g_fu_model.n,
		   g_fu_model.drawn, g_fu_model.grey, unknown);
	for (int i = 0; i < g_fu_model.n; ++i) {
		int whole = g_fu_model.drawn[i][0] && !unknown[i];
		const char *t = whole		    ? g_fu_model.drawn[i] :
				g_fu_list.cap[i][0] ? g_fu_list.cap[i] :
						      g_fu_model.drawn[i];
		snprintf(g_fu_model.text[i], sizeof g_fu_model.text[0], "%s",
			 t);
		g_fu_model.src[i] = !t[0] ? 0 : t == g_fu_list.cap[i] ? 2 : 1;
	}
	/* the window's other words, top to bottom; its question from the game when no letter of it was read */
	for (int pass = 0; pass < 2; ++pass)
		for (int k = 0; k < nl && g_fu_model.nt < FUT_TEXTS; ++k)
			if (!ln[k].used &&
			    (pass == 0) == (ln[k].y0 < (float)wc[1])) {
				int i = g_fu_model.nt++;
				g_fu_model.tx[i] = (int)ln[k].x0,
				g_fu_model.ty[i] = (int)ln[k].y0,
				g_fu_model.tcol[i] = ln[k].col;
				snprintf(g_fu_model.ts[i],
					 sizeof g_fu_model.ts[0], "%s",
					 ln[k].s);
			}
	if (!g_fu_model.nt && g_fu_list.q[0])
		g_fu_model.nt = 1, g_fu_model.tx[0] = wc[0],
		g_fu_model.ty[0] = wc[1],
		snprintf(g_fu_model.ts[0], sizeof g_fu_model.ts[0], "%s",
			 g_fu_list.q);
	/* record mode: a changed model (not its cursor alone: a line each move is noise), up to 600 a session */
	static char rec[6144], last[6144];
	static int recorded;
	if (recorded < 600 && SDL_GetAtomicInt(&g_fu_model_rec)) {
		int cur = g_fu_model.cursor;
		g_fu_model.cursor = 0;
		fut_record(&g_fu_model, rec, sizeof rec);
		g_fu_model.cursor = cur;
		if (strcmp(rec, last)) {
			memcpy(last, rec, sizeof last);
			fut_record(
				&g_fu_model, rec,
				sizeof rec); /* (with its cursor, as it is) */
			fu_log("model: %s", rec);
			++recorded;
		}
	}
	/* each unknown cell of the font, once: its texel box, so a phone's log can grow the table */
	static uint32_t said[128];
	static int nsaid;
	for (int i = 0; i < nq && nsaid < 128; ++i) {
		if (!q[i].tw || fut_cell(cells, ncells, &q[i]))
			continue;
		int ours = 0;
		for (int g = 0; g < ng && !ours; ++g)
			ours = gl[g].c == FUT_UNKNOWN &&
			       gl[g].tex == q[i].tex &&
			       gl[g].x0 == (float)q[i].x0 &&
			       gl[g].y0 == (float)q[i].y0;
		if (!ours)
			continue;
		int u = (int)(q[i].u0 * q[i].tw + 0.5f),
		    v = (int)(q[i].v0 * q[i].th + 0.5f),
		    w = (int)((q[i].u1 - q[i].u0) * q[i].tw + 0.5f),
		    h = (int)((q[i].v1 - q[i].v0) * q[i].th + 0.5f);
		uint32_t key = (uint32_t)u << 20 | (uint32_t)v << 8 |
			       (uint32_t)(w & 0xff);
		int seen = 0;
		for (int k = 0; k < nsaid && !seen; ++k)
			seen = said[k] == key;
		if (seen)
			continue;
		said[nsaid++] = key;
		fu_log("model: unknown letter in %s: sheet %ux%u texels u %d v %d w %d h %d",
		       g_fu_model.name, q[i].tw, q[i].th, u, v, w, h);
	}
}
/* (fullui-choices) an NPC's event menu named from the zone's dialog file (host/fullui_choices.h). The window's rows carry
 * no caption; the NPC's line before it (g_fu_talk) is an entry of the zone's dialog file and the menu entry follows it.
 * The rows are named only where the letters the game drew in them (g_fu_model.drawn, host/fullui_text.h) agree with one
 * placement of that menu's options: an event can hide options, so the file's order alone is never trusted. Read under
 * g_fu_lock (fullui_frame), given to Lua by modern_fullui_event_menu. Nothing is written to the game. */
static struct {
	int ok; /* the rows are named: this frame's window */
	uint32_t win; /* the window it is for */
	FucMenu m;
	int first,
		title_row; /* the option in row 0 (-1 the question), the question a row */
	int cursor_opt; /* the option under the cursor (0-based; -1 the question / none) */
	uint64_t good_at; /* when the rows last agreed */
	int loose; /* (r17n) a row was named through the loose match (fuc_row_loose): Lua keeps the game's menu */
} g_fu_ev;
/* (r17n) the alert card's title: the window's own words, never invented. In order: the NPC menu's question from the
 * dialog file, the handler's question (fu_question), the words the window paints (its model's texts: a system
 * message, fullui_sysmsg.h, whole or not at all), the NPC's line that asked it (only in the world: at the title / lobby
 * there is no NPC and an old line would be wrong), the home point prompt known from its name. 0: no words; the caller
 * hands the window back to the game (Onzozo's empty "Choose one" after a disconnect, 2026-12-09). */
static uint32_t
	unread_win; /* (r17n) the alert window in front whose words could not be read: the game's */
static int fu_alert_title(uint32_t front, const char *name, uint64_t since,
			  char *title, int cap)
{
	char who[64];
	title[0] = 0;
	if (g_fu_ev.ok && g_fu_ev.win == front &&
	    g_fu_ev.m.title
		    [0]) /* (fullui-choices) the menu's own question, from the file */
		snprintf(title, (size_t)cap, "%s", g_fu_ev.m.title);
	else if (fu_question(front, title, cap))
		;
	else if (g_fu_model.ok &&
		 fusm_text((const char (*)[FUSM_LINE])g_fu_model.ts,
			   g_fu_model.nt, (const char (*)[40])g_fu_list.cap,
			   g_fu_list.n, title, cap))
		;
	else if (xi_game_login_status() == 2)
		fullui_talk_text(who, sizeof who, title, (size_t)cap, since);
	if (!title[0] && !strncmp(name + 8, "dead", 4))
		snprintf(title, (size_t)cap, "%s",
			 "Return to your home point?");
	return title[0] != 0;
}
static struct {
	int zone;
	uint8_t *d;
	size_t n;
	uint32_t *off;
	int count;
} g_fu_dlg = { -1, NULL, 0, NULL, 0 };
/* (patch day) Full UI's own addresses come from meta/builds.json's "fullui" section (build.h): a build that lacks one,
 * or one carry could not map, leaves it 0 and the feature off (fu_rd of 0 fails; the floor call is not made) */
#ifdef FFXI_FU_MAP_TABLE
#define FU_MAP_TABLE FFXI_FU_MAP_TABLE /* 14-byte entries (fu_mapdat.h) */
#else
#define FU_MAP_TABLE 0u
#endif
#if defined(FFXI_FU_ZONE_PTR) && defined(FFXI_FU_ZONE_OFS)
#define FU_MAP_ZONE_PTR \
	FFXI_FU_ZONE_PTR /* [it] + zone_ofs: the zone the game is in (as its map, its <pos> read it) */
#define FU_MAP_ZONE_OFS FFXI_FU_ZONE_OFS
#else
#define FU_MAP_ZONE_PTR 0u
#define FU_MAP_ZONE_OFS 0u
#endif
#if defined(FFXI_FU_FLOOR_FN) && defined(FFXI_FU_FLOOR_THIS)
#define FU_MAP_FLOOR_FN \
	FFXI_FU_FLOOR_FN /* thiscall [FU_MAP_FLOOR_THIS] (x, height, y): the floor at that place */
#define FU_MAP_FLOOR_THIS FFXI_FU_FLOOR_THIS
#else
#define FU_MAP_FLOOR_FN 0u
#define FU_MAP_FLOOR_THIS 0u
#endif
#define FU_MAP_ZONE_PTR_EV FU_MAP_ZONE_PTR /* (the zone the game is in) */
#define FU_MAP_ZONE_OFS_EV FU_MAP_ZONE_OFS
static const uint8_t *fu_dlg_entry(void *ctx, int i, size_t *len)
{
	(void)ctx;
	if (i < 0 || i >= g_fu_dlg.count)
		return NULL;
	*len = g_fu_dlg.off[i + 1] - g_fu_dlg.off[i];
	return g_fu_dlg.d + g_fu_dlg.off[i];
}
/* the zone's dialog file, decoded once a zone (0 none) */
static int fu_dlg_load(int zone)
{
	if (zone == g_fu_dlg.zone)
		return g_fu_dlg.d != NULL;
	free(g_fu_dlg.d), free(g_fu_dlg.off);
	memset(&g_fu_dlg, 0, sizeof g_fu_dlg);
	g_fu_dlg.zone = zone;
	if (zone <= 0 || zone >= 1024)
		return 0;
	uint32_t fid = zone < 256 ? 6420u + (uint32_t)zone :
				    85590u + (uint32_t)zone - 256u;
	size_t n = 0;
	uint8_t *d = res_file_read(fid, &n);
	if (!d || n < 8 ||
	    ((d[0] | d[1] << 8 | d[2] << 16 | (uint32_t)d[3] << 24) &
	     0xf0000000u) != 0x10000000u) {
		free(d);
		fu_log("choices: zone %d has no dialog file (file %u)", zone,
		       fid);
		return 0;
	}
	for (size_t i = 4; i < n; ++i)
		d[i] ^= 0x80;
	uint32_t first = d[4] | d[5] << 8 | d[6] << 16 | (uint32_t)d[7] << 24;
	int count = (int)(first / 4);
	if (count <= 0 || 4 + (size_t)first > n ||
	    !(g_fu_dlg.off = malloc(sizeof(uint32_t) * ((size_t)count + 1)))) {
		free(d);
		return 0;
	}
	for (int i = 0; i < count; ++i) {
		const uint8_t *q = d + 4 + i * 4;
		uint32_t o =
			(q[0] | q[1] << 8 | q[2] << 16 | (uint32_t)q[3] << 24) +
			4;
		g_fu_dlg.off[i] = o > n ? (uint32_t)n : o;
	}
	g_fu_dlg.off[count] = (uint32_t)n;
	for (int i = 0; i < count;
	     ++i) /* (offsets out of order: an entry of none) */
		if (g_fu_dlg.off[i + 1] < g_fu_dlg.off[i])
			g_fu_dlg.off[i + 1] = g_fu_dlg.off[i];
	g_fu_dlg.d = d, g_fu_dlg.n = n, g_fu_dlg.count = count;
	fu_log("choices: zone %d's dialog file %u, %d entries", zone, fid,
	       count);
	return 1;
}
/* under g_fu_lock, after fu_model_build: name the rows of the window in front when its menu is found and agrees */
int xi_guarded(void (*fn)(void *ctx), void *ctx); /* (addons/core.c) */
static int
	g_fu_ev_off; /* (r17h) a fault in fu_event_menu: choices off for the session, the game's window as before */
static void fu_event_menu_now(uint32_t front, uint64_t since);
struct FuEvCall {
	uint32_t front;
	uint64_t since;
};
static void fu_event_menu_cb(void *c)
{
	struct FuEvCall *e = (struct FuEvCall *)c;
	fu_event_menu_now(e->front, e->since);
}
static void fu_event_menu(uint32_t front, uint64_t since)
{
	if (g_fu_ev_off)
		return;
	struct FuEvCall c = { front, since };
	if (xi_guarded(fu_event_menu_cb, &c)) {
		g_fu_ev_off = 1;
		memset(&g_fu_ev, 0, sizeof g_fu_ev);
		fu_log("choices: a fault naming the NPC menu: choices off for this session (the game's window as before)");
	}
}
static void fu_event_menu_now(uint32_t front, uint64_t since)
{
	static uint32_t cand_win;
	static char cand_talk[320];
	static FucMenu cand[4];
	static int ncand, said;
	static uint32_t
		quiet_win; /* (r17i) every query window says once why it was not named (r17h was silent here) */
	if (!front || g_fu_list.n <= 0 || !g_fu_model.ok) {
		if (front && g_fu_list.n > 0 && quiet_win != front)
			quiet_win = front,
			fu_log("choices: %.16s (%d items): its lettering was not read (no model), rows left as they are",
			       g_fu_list.name, g_fu_list.n);
		g_fu_ev.ok = 0, g_fu_ev.win = 0;
		return;
	}
	for (int i = 0; i < g_fu_list.n;
	     ++i) /* (a window with a caption of its own is not an event's menu) */
		if (g_fu_list.cap[i][0]) {
			if (quiet_win != front)
				quiet_win = front,
				fu_log("choices: %.16s has captions of its own (\"%.39s\" ..): not an event's menu",
				       g_fu_list.name, g_fu_list.cap[i]);
			g_fu_ev.ok = 0;
			return;
		}
	/* the NPC's newest line, said at most 15 s before the window opened */
	int last = (g_fu_talk.next + FU_NTALK - 1) % FU_NTALK;
	const char *talk = g_fu_talk.at[last] &&
					   g_fu_talk.at[last] + 15000 >= since ?
				   g_fu_talk.text[last] :
				   "";
	if (front != cand_win || strcmp(talk, cand_talk)) {
		cand_win = front, ncand = 0, said = 0;
		snprintf(cand_talk, sizeof cand_talk, "%s", talk);
		memset(&g_fu_ev, 0, sizeof g_fu_ev);
		uint32_t zp = 0;
		int32_t z = -1;
		if (!talk[0])
			fu_log("choices: %.16s opened with no NPC line in the last 15 s: not an event's menu",
			       g_fu_model.name);
		else if (!fu_rd(FU_MAP_ZONE_PTR_EV, &zp, 4) || !zp ||
			 !fu_rd(zp + FU_MAP_ZONE_OFS_EV, &z, 4))
			fu_log("choices: %.16s after \"%.80s\": the zone could not be read",
			       g_fu_model.name, talk);
		else if (fu_dlg_load((int)z)) {
			int found[4];
			uint64_t t0 = SDL_GetTicksNS();
			int nf = fuc_find(fu_dlg_entry, NULL, g_fu_dlg.count,
					  talk, found, 4);
			for (int k = 0; k < nf; ++k) {
				size_t len = 0;
				const uint8_t *e =
					fu_dlg_entry(NULL, found[k], &len);
				if (e &&
				    fuc_parse(e, len, found[k], &cand[ncand]))
					++ncand;
			}
			fu_log("choices: %.16s after \"%.80s\": %d menu%s in zone %d's dialog (%.1f ms)%s%s",
			       g_fu_model.name, talk, ncand,
			       ncand == 1 ? "" : "s", (int)z,
			       (double)(SDL_GetTicksNS() - t0) / 1e6,
			       ncand ? ", first " : "",
			       ncand ? cand[0].title : "");
			for (int k = 0; k < ncand; ++k)
				for (int o = 0; o < cand[k].nopt && o < 12; ++o)
					fu_log("choices:   menu %d option %d%s: %s",
					       cand[k].entry, o + 1,
					       cand[k].known[o] ?
						       "" :
						       " (not known)",
					       cand[k].opt[o]);
		}
	}
	if (!ncand) {
		g_fu_ev.ok = 0;
		return;
	}
	/* the rows' letters this frame */
	static char rows[MODERN_FU_NT][160];
	int n = g_fu_list.n < MODERN_FU_NT ? g_fu_list.n : MODERN_FU_NT,
	    any = 0;
	for (int i = 0; i < n; ++i) {
		snprintf(rows[i], sizeof rows[0], "%s", g_fu_model.drawn[i]);
		any |= rows[i][0] != 0;
	}
	int fits = 0, which = -1, first = 0, tr = 0;
	for (int k = 0; k < ncand;
	     ++k) /* strictly first, every candidate menu */
	{
		int f = 0, t = 0;
		if (fuc_align_strict(&cand[k], (const char (*)[160])rows, n, &f,
				     &t))
			++fits, which = k, first = f, tr = t;
	}
	int loose_now = 0;
	for (int k = 0; fits == 0 && k < ncand;
	     ++k) /* (r17m review) a row read through other text, only when none fits strictly */
	{
		int f = 0, t = 0;
		if (fuc_align(&cand[k], (const char (*)[160])rows, n, &f, &t))
			++fits, which = k, first = f, tr = t, loose_now = 1;
	}
	uint64_t now = SDL_GetTicks();
	if (fits != 1) {
		/* (a frame with no letters keeps the last agreement while the window stays: the query window letters its rows
         * only when they change - opening, scrolling - and then holds them, so most frames read nothing) */
		int keep = !any && g_fu_ev.win == front && g_fu_ev.good_at;
		if (!said) {
			said = 1;
			fu_log("choices: %.16s rows not named (%s): read \"%s\" | \"%s\" | \"%s\"",
			       g_fu_model.name,
			       fits > 1 ? "more than one placement fits" :
			       any ? "the letters disagree with every menu" :
				     "no letters read",
			       rows[0], n > 1 ? rows[1] : "",
			       n > 2 ? rows[2] : "");
		}
		if (any)
			g_fu_ev.good_at =
				0; /* (letters that agree with no placement - a scroll, a new page - end the last agreement) */
		if (!keep) {
			g_fu_ev.ok = 0;
			return;
		}
		first = g_fu_ev.first, tr = g_fu_ev.title_row;
		for (which = 0;
		     which < ncand && cand[which].entry != g_fu_ev.m.entry;
		     ++which)
			;
		if (which >= ncand) {
			g_fu_ev.ok = 0;
			return;
		}
	} else {
		static int said_entry = -1, said_first = -9, said_tr = -1;
		if (said_entry != cand[which].entry || said_first != first ||
		    said_tr != tr) {
			said_entry = cand[which].entry, said_first = first,
			said_tr = tr;
			if (tr)
				fu_log("choices: %.16s rows named from menu %d (%d options): row 1 the question",
				       g_fu_model.name, cand[which].entry,
				       cand[which].nopt);
			else
				fu_log("choices: %.16s rows named from menu %d (%d options): row 1 option %d",
				       g_fu_model.name, cand[which].entry,
				       cand[which].nopt, first + 1);
		}
		g_fu_ev.good_at = now;
	}
	const FucMenu *m = &cand[which];
	if (fits == 1)
		g_fu_ev.loose =
			loose_now; /* (a kept agreement keeps what it was) */
	g_fu_ev.ok = 1, g_fu_ev.win = front, g_fu_ev.m = *m,
	g_fu_ev.first = first, g_fu_ev.title_row = tr, g_fu_ev.cursor_opt = -1;
	/* each row its option's text (a known option only: one the event fills stays the letters read, or nothing) */
	for (int i = 0; i < n; ++i) {
		int o = first + i; /* (-1: the question) */
		const char *t = o < 0			   ? m->title :
				o < m->nopt && m->known[o] ? m->opt[o] :
							     NULL;
		if (o >= 0 && o < m->nopt && !m->known[o] &&
		    g_fu_model.drawn[i][0] &&
		    !strstr(g_fu_model.drawn[i], "\xef\xbf\xbd"))
			t = g_fu_model.drawn
				    [i]; /* (the letters read whole: the event's own words) */
		if (!t)
			continue;
		snprintf(g_fu_list.cap[i], sizeof g_fu_list.cap[0], "%s", t);
		snprintf(g_fu_model.text[i], sizeof g_fu_model.text[0], "%s",
			 t);
		g_fu_model.src[i] = 2;
		if (g_fu_list.item[i] == g_fu_list.cursor)
			g_fu_ev.cursor_opt = o;
	}
	if (m->title[0])
		snprintf(g_fu_list.q, sizeof g_fu_list.q, "%s", m->title);
}
/* (fullui-choices) the event menu in front, for Lua (xi.ui.event_menu): 1 named (its question, options, the option in
 * row 0 and under the cursor), 0 none */
int modern_fullui_event_loose(void)
{
	return g_fu_ev.ok && g_fu_ev.loose;
} /* (r17n) */
int modern_fullui_event_menu(char *title, size_t tcap, int *entry, int *first,
			     int *title_row, int *cursor_opt, int *nopt,
			     void (*opt)(void *ctx, int i, const char *text,
					 int known),
			     void *ctx, uint32_t *win)
{
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	int ok = g_fu_ev.ok && g_fu_ev.win == g_fu_cur_front;
	if (ok) {
		snprintf(title, tcap, "%s", g_fu_ev.m.title);
		*win = g_fu_ev.win; /* (r17h) the window instance: a choice under way is bound to it */
		*entry = g_fu_ev.m.entry, *first = g_fu_ev.first,
		*title_row = g_fu_ev.title_row,
		*cursor_opt = g_fu_ev.cursor_opt, *nopt = g_fu_ev.m.nopt;
		for (int i = 0; i < g_fu_ev.m.nopt; ++i)
			opt(ctx, i, g_fu_ev.m.opt[i], g_fu_ev.m.known[i]);
	}
	SDL_UnlockMutex(g_fu_lock);
	return ok;
}
/* (toggles) the parts of the menus' target (fractions) of the game's own HUD windows asked for: the chat logs (their
 * handlers' windows, as the help line's: handler + 8, its frame at + 0x3a), the party list; each with a margin for its
 * frame. n found */
static int fullui_game_part_clips(int gp, float (*out)[4], int cap)
{
	uint32_t mw = 0, mh = 0;
	if (!d3d8_fullui_texture(&mw, &mh) || !mw || !mh)
		return 0;
	uint32_t wins[5];
	int nw = 0, n = 0;
	if (gp & 1) {
		uint32_t h1 = rd32(LOG_INST), h2 = rd32(LOG2_INST);
		if (h1 && rd32(h1 + 8))
			wins[nw++] = rd32(h1 + 8);
		if (h2 && rd32(h2 + 8))
			wins[nw++] = rd32(h2 + 8);
	}
	if (gp & 2) {
		uint32_t p = fullui_find(FU_PARTY, 0);
		if (p && (int16_t)rd16(p + 0x54) != FU_HIDE_Y)
			wins[nw++] = p;
	}
	/* (12-11d) the game's own target bar and status icons (their layouts, as "hud windows:" logged them on the phone) */
	if (gp & 4) {
		uint32_t t = fullui_find("menu    targetwi", 0);
		if (t)
			wins[nw++] = t;
	}
	if (gp & 8) {
		uint32_t b = fullui_find("menu    buff    ", 0);
		if (b)
			wins[nw++] = b;
	}
	for (int i = 0; i < nw && n < cap; ++i) {
		int x0 = (int16_t)rd16(wins[i] + 0x3a) - 4,
		    y0 = (int16_t)rd16(wins[i] + 0x3c) - 14;
		int x1 = (int16_t)rd16(wins[i] + 0x3e) + 4,
		    y1 = (int16_t)rd16(wins[i] + 0x40) + 4;
		x0 = x0<0 ? 0 : x0,
			y0 = y0<0 ? 0 : y0, x1 = x1>(int) mw ? (int)mw : x1,
			y1 = y1>(int) mh ?
			     (int)mh :
			     y1;
		if (x1 - x0 < 8 || y1 - y0 < 8)
			continue;
		out[n][0] = (float)x0 / (float)mw,
		out[n][1] = (float)y0 / (float)mh,
		out[n][2] = (float)x1 / (float)mw,
		out[n][3] = (float)y1 / (float)mh;
		++n;
	}
	return n;
}
/* (toggles) read only: the game's open windows' layout names and frames, logged when the set changes (at most every
 * 10 s, in a zone): the target bar's and the status icons' names for the next Customize rows */
static void fullui_hud_names(void)
{
	static uint64_t last;
	static uint32_t last_hash;
	uint64_t now = SDL_GetTicks();
	if (modern_pregame() || now - last < 10000)
		return;
	last = now;
	char line[1400];
	size_t len = 0;
	uint32_t hash = 2166136261u;
	int n = 0;
	line[0] = 0;
	for (uint32_t node = rd32(MGR); node && n < 64;
	     node = rd32(node), ++n) {
		uint32_t w = rd32(node + 0x10), layout = w ? rd32(w + 4) : 0;
		if (!layout)
			continue;
		char nm[17];
		memcpy(nm, GUEST_PTR(layout + 0x46), 16), nm[16] = 0;
		for (int k = 0; k < 16; ++k)
			if ((unsigned char)nm[k] < 32 ||
			    (unsigned char)nm[k] > 126)
				nm[k] = '?';
		const char *sn = !memcmp(nm, "menu    ", 8) ? nm + 8 : nm;
		for (const char *c = sn; *c; ++c)
			hash = (hash ^ (unsigned char)*c) * 16777619u;
		if (len + 48 < sizeof line)
			len += (size_t)snprintf(line + len, sizeof line - len,
						" %.8s%s@%d,%d,%d,%d", sn,
						rd8(node + 0x14) ? "(h)" : "",
						(int16_t)rd16(w + 0x3a),
						(int16_t)rd16(w + 0x3c),
						(int16_t)rd16(w + 0x3e),
						(int16_t)rd16(w + 0x40));
	}
	if (hash != last_hash)
		last_hash = hash, fu_log("hud windows:%s", line);
}
#include "fu_safebox.h"
#ifdef FFXI_MOBILE
#include "display_fit.h"
#endif
/* (12-11h) the menus' target into the safe area while Full UI is on (fu_safebox.h): d3d8 fits the game's quad into the box,
 * records where it lands (xi.ui.menu_map: our keep-offs, row taps, the cluster follow), user32 maps the finger back. Off,
 * or no target, or nothing to fit: no box (the screen as before). The box logged when it changes. */
static float g_fu_box_now[4];
static int g_fu_box_has;
static void fullui_menu_box(uint32_t tex)
{
	float box[4], info[12];
	int has = 0;
#ifdef FFXI_MOBILE
	uint32_t mw = 0, mh = 0;
	if ((g_fu > 0 || g_fu_sess_auto) && tex &&
	    d3d8_fullui_texture(&mw, &mh) && mw &&
	    mh) /* (and the session's pad) */
		has = display_fit_menu_box((float)mw, (float)mh, box, info);
#else
	(void)tex, (void)info;
#endif
	if (has != g_fu_box_has ||
	    (has && memcmp(box, g_fu_box_now, sizeof box))) {
#ifdef FFXI_MOBILE
		if (has)
			fu_log("safe box: window %.0fx%.0f, safe %.0fx%.0f at %.0f,%.0f, status bar at %.0f,%.0f: the interface (%ux%u) "
			       "into %.1f,%.1f-%.1f,%.1f pt (%.3f of its size)",
			       info[0], info[1], info[4], info[5], info[2],
			       info[3], info[6], info[7], mw, mh, info[8],
			       info[9], info[10], info[11],
			       (info[10] - info[8]) / (float)mw);
		else
			fu_log("safe box: none (the interface as the game lays it)");
#endif
		if (has)
			memcpy(g_fu_box_now, box, sizeof box);
		g_fu_box_has = has;
	}
	d3d8_fullui_menu_box(has ? box : NULL);
}
/* (12-11h) the self-check for the next phone log: while a game window is in front (a menu session), each window of the
 * game's once a change (at most once a second): its rect in the menu target's pixels, where it lands on the screen and
 * whether that is inside the safe box, drawn (the whole layer is) or hidden by the game */
static void fullui_session_log(int mw, int mh)
{
	static uint32_t last_hash;
	static uint64_t last_at;
	char names[24][9];
	int rects[24][4], hid[24], nn = 0, n = 0;
	uint32_t hash = 2166136261u;
	for (uint32_t node = rd32(MGR); node && n < 64 && nn < 24;
	     node = rd32(node), ++n) {
		uint32_t w = rd32(node + 0x10), layout = w ? rd32(w + 4) : 0;
		if (!layout)
			continue;
		char nm[17];
		memcpy(nm, GUEST_PTR(layout + 0x46), 16), nm[16] = 0;
		const char *sn = !memcmp(nm, "menu    ", 8) ? nm + 8 : nm;
		int k = 0;
		for (; k < 8 && sn[k] && sn[k] != ' '; ++k)
			names[nn][k] = (unsigned char)sn[k] < 32 ||
						       (unsigned char)sn[k] >
							       126 ?
					       '?' :
					       sn[k];
		names[nn][k] = 0;
		rects[nn][0] = (int16_t)rd16(w + 0x3a),
		rects[nn][1] = (int16_t)rd16(w + 0x3c);
		rects[nn][2] = (int16_t)rd16(w + 0x3e),
		rects[nn][3] = (int16_t)rd16(w + 0x40);
		hid[nn] = rd8(node + 0x14) != 0;
		for (const char *q = names[nn]; *q; ++q)
			hash = (hash ^ (unsigned char)*q) * 16777619u;
		hash = (hash ^ (uint32_t)(hid[nn] + 2 * rects[nn][0] +
					  7 * rects[nn][1] + 13 * rects[nn][2] +
					  17 * rects[nn][3])) *
		       16777619u;
		++nn;
	}
	hash ^= (uint32_t)g_fu_box_has * 0x9e3779b9u;
	uint64_t now = SDL_GetTicks();
	if (hash == last_hash || now - last_at < 1000)
		return;
	last_hash = hash, last_at = now;
	float pr[4] = { 0, 0, 0, 0 }, bx[4] = { 0, 0, 1, 1 };
#ifdef FFXI_MOBILE
	display_fit_presented(pr);
#endif
	if (g_fu_box_has)
		memcpy(bx, g_fu_box_now, sizeof bx);
	FuBox p = { pr[0], pr[1], pr[2], pr[3] };
	FuBox sb = fu_map_rect(bx, p, (float)mw, (float)mh, 0, 0, (float)mw,
			       (float)mh);
	fu_log("menu session: %d windows, nothing masked; the interface at %.0f,%.0f-%.0f,%.0f pt (safe box %s)",
	       nn, sb.x0, sb.y0, sb.x1, sb.y1, g_fu_box_has ? "on" : "none");
	for (int i = 0; i < nn; ++i) {
		FuBox m = fu_map_rect(bx, p, (float)mw, (float)mh,
				      (float)rects[i][0], (float)rects[i][1],
				      (float)rects[i][2], (float)rects[i][3]);
		int inside = m.x0 >= sb.x0 - 0.5f && m.y0 >= sb.y0 - 0.5f &&
			     m.x1 <= sb.x1 + 0.5f && m.y1 <= sb.y1 + 0.5f;
		fu_log("  %-8s @%d,%d-%d,%d -> %.0f,%.0f-%.0f,%.0f pt %s: %s",
		       names[i], rects[i][0], rects[i][1], rects[i][2],
		       rects[i][3], m.x0, m.y0, m.x1, m.y1,
		       inside ? "inside the box" : "OUTSIDE the box",
		       hid[i] ? "hidden by the game" : "drawn");
	}
}
static void fullui_frame(void)
{
	if (!g_fu_checked)
		fullui_check();
	if (!g_scratch)
		g_scratch = gheap_alloc(64, 1);
	uint32_t gfx = rd32(DISP_GFX);
	uint32_t tex = gfx ? rd32(gfx + 0x1e0) : 0;
	static int said_none;
	if (!tex &&
	    !said_none) /* the menus the screen's size: nothing to lend (the game drew it on the picture) */
		said_none = 1,
		fu_log("the game has no menu target (its menus are the screen's size): nothing to show");
	/* (r17f2) a window whose rows Full UI cannot name (fu_pass_win, decided last frame) is the game's own: drawn by the
     * game on the picture where it always is, not lifted, no sheet over it */
	/* (toggles) the game's own HUD windows a Customize row asked for: the target shown inside each of them only (and the
     * window in front, as r17j); with the game's whole layer up already (a talk line not read, a window not clipped)
     * nothing to add */
	float gp_clips[6][4];
	int gp_n = 0;
	const int gp = modern_fullui_game_parts_on();
	if (gp & (1 | 2 | 4 | 8) && tex && !g_fu_talk_back &&
	    !g_fu_pass_win) /* (12-11h) a game window in front: the whole layer */
		gp_n = fullui_game_part_clips(gp, gp_clips, 5);
	d3d8_fullui_menu(
		tex,
		g_fu == 2 || g_fu_pass_win != 0 || g_fu_talk_back != 0 ||
			gp_n > 0); /* (r17n) a talk line not read: the game's own talk window too */
	fullui_menu_box(
		tex); /* (12-11h) the whole interface into the safe area (after d3d8_fullui_menu: it names the target) */
	d3d8_fullui_menu_clip(
		NULL); /* (12-11h) never a part of it: the game's window in front with all it opens */
	d3d8_fullui_menu_clips(g_fu != 2 ? (const float (*)[4])gp_clips : NULL,
			       g_fu != 2 ? gp_n : 0);
	fullui_hud_names();
	fullui_keys();
	if (!(gp & 2))
		g_fu_hide_until =
			SDL_GetTicks() +
			FU_HIDE_MS; /* asked each frame: back 2 s after these frames stop */
	{
		/* (r17j) the login cover's hush never outlives the login: 8 s in a zone with the game still hushed lifts it
         * (the card restores it on every way it goes; this is the net under that, outside the sign-in code) */
		static uint64_t zoned_since;
		uint32_t zp = 0;
		int32_t z = 0;
		if (dsound_hush() < 1.0f && fu_rd(FU_MAP_ZONE_PTR_EV, &zp, 4) &&
		    zp && fu_rd(zp + FU_MAP_ZONE_OFS_EV, &z, 4) && z > 0) {
			if (!zoned_since)
				zoned_since = SDL_GetTicks();
			else if (SDL_GetTicks() - zoned_since >= 8000)
				dsound_set_hush(1.0f),
					zoned_since = 0,
					fu_log("sound: the login's hush lifted (in zone %d for 8 s)",
					       (int)z);
		} else
			zoned_since = 0;
	}
	uint32_t front = g_fu_front_ok ? rd32(MGR + 0x54) : 0;
	if (front && !fullui_find(NULL, front))
		front = 0;
	uint32_t layout = front ? rd32(front + 4) : 0;
	char name[17] = "";
	if (layout)
		memcpy(name, GUEST_PTR(layout + 0x46), 16), name[16] = 0;
	if (front && !memcmp(name, FU_PARTY, 16))
		front = 0; /* (the party list: never shown) */
	if (front && (fu_win_class(name) & FU_WC_PROGRESS))
		front = 0; /* (r17o) a progress bar: no interaction, nothing of ours (no card, no OK / Back) */
	if (front && g_scratch)
		fullui_probe(front, name);
	/* (round 9) a window replaced by Full UI's own view: closed (Escape, again after 400 ms while it stays, three
     * times at most) and never lifted; the chat line never lifted */
	/* (only the floating layout has the popover's pages: the band layout keeps lifting the game's own) */
	fu_hold_frame();
	char held_short[9];
	snprintf(held_short, sizeof held_short, "%.8s", front ? name + 8 : "");
	for (int k = (int)strlen(held_short) - 1;
	     k >= 0 && held_short[k] == ' '; --k)
		held_short[k] = 0;
	/* (r17f3) Full UI drives it: kept open, not shown; (typing lane) and the windows offer_item walks through */
	const int held = front && (fu_held(name) ||
				   fu_offer_hides(&g_fu_offer, held_short));
	/* (r17g) the game's own window as Lua asked (menu_open's own): bound to its instance when it shows (within 3 s of
     * the ask), not replaced while it lives; released when that window is gone */
	if (g_fu_own_win && !fullui_find(NULL, g_fu_own_win))
		fu_log("the game's own window closed (%s)", g_fu_own_name),
			g_fu_own_win = 0, g_fu_own_name[0] = 0;
	if (!g_fu_own_win && g_fu_own_name[0] &&
	    SDL_GetTicks() - g_fu_own_at > 3000)
		g_fu_own_name[0] = 0;
	if (front && !g_fu_own_win && g_fu_own_name[0]) {
		char sn[9];
		snprintf(sn, sizeof sn, "%.8s", name + 8);
		for (int k = (int)strlen(sn) - 1; k >= 0 && sn[k] == ' '; --k)
			sn[k] = 0;
		if (!strcmp(sn, g_fu_own_name))
			g_fu_own_win = front,
			fu_log("the game's own window: %.16s, as asked (not replaced)",
			       name);
	}
	/* (fixes 12-11b) a window the game's own window opened (the trade's item list, a quantity) is the game's too */
	const int child = fu_child_of_game(
		front, g_fu_own_win,
		g_fu_own_win && fullui_find(NULL, g_fu_own_win), g_fu_pass_win,
		g_fu_pass_win && fullui_find(NULL, g_fu_pass_win));
	{
		static uint32_t child_logged;
		if (child && front != child_logged)
			fu_log("the game's own window: %.16s, opened from the game's own window under it (not replaced)",
			       name);
		child_logged = child ? front : 0;
	}
	const int own_win = front && (front == g_fu_own_win || child);
	const char *repl =
		front && !held && !own_win &&
				!SDL_GetAtomicInt(&g_fu_band_layout) ?
			fu_replaced_by(name) :
			NULL;
	if (repl && !strcmp(repl, "Actions") &&
	    (Uint32)SDL_GetTicks() - SDL_GetAtomicU32(&g_fu_game_menu_at) <
		    3000 &&
	    SDL_GetAtomicU32(&g_fu_game_menu_at))
		repl = NULL; /* (round 10) the player asked for the game's own (our page's Game menu row) */
	const int never = front && (fu_never_lift(name) || held);
	{
		static uint32_t repl_front;
		static uint64_t repl_at, repl_open, chain_until;
		static int repl_tries;
		uint64_t now_ms = SDL_GetTicks();
		/* (step B) the action menu a replaced window was opened from (playermo: Magic, Abilities on a mob) comes back
         * in front when ours closes the game's: closed as well, within 1.5 s of the replace, never lifted */
		if (front && !SDL_GetAtomicInt(&g_fu_band_layout) &&
		    now_ms < chain_until &&
		    !memcmp(name, "menu    playermo", 16) &&
		    (!repl || !strcmp(repl, "Actions"))) {
			repl = "";
			if (front != repl_front)
				repl_front = front, repl_at = 0, repl_tries = 0,
				repl_open = now_ms - 150,
				fu_log("replaced: %.16s, the menu it came from, closed too",
				       name);
		}
		FU_LOCK();
		snprintf(g_fu_front_short, sizeof g_fu_front_short, "%.8s",
			 front ? name + 8 : "");
		for (int k = (int)strlen(g_fu_front_short) - 1;
		     k >= 0 && g_fu_front_short[k] == ' '; --k)
			g_fu_front_short[k] = 0;
		if (repl && front != repl_front) {
			repl_front = front, repl_at = 0, repl_tries = 0,
			repl_open = now_ms, chain_until = now_ms + 1500;
			snprintf(g_fu_replace_page, sizeof g_fu_replace_page,
				 "%s", repl);
			fu_log("replaced: %.16s -> our %s page (the game's closed)",
			       name, repl);
		}
		if (!repl)
			repl_front = 0;
		if (repl && repl_tries < 3 && now_ms - repl_at >= 400 &&
		    now_ms - repl_open >= 150) {
			fu_key(0x01); /* DIK_ESCAPE */
			repl_at = now_ms, ++repl_tries;
		}
		FU_UNLOCK();
	}
	int c[4] = { 0, 0, 0, 0 };
	if (front)
		for (int k = 0; k < 4; ++k)
			c[k] = (int16_t)rd16(front + 0x3a + 2 * k);
	uint32_t mw = 0, mh = 0;
	GfxTex *t = d3d8_fullui_texture(&mw, &mh);
	static uint32_t last_front;
	static uint64_t front_since;
	static int last_talk;
	if (front != last_front)
		front_since = SDL_GetTicks(),
		SDL_SetAtomicInt(
			&g_fu_classic_show,
			0); /* (round 10) a new window: its sheet again */
	{
		/* (r17g watchdog) the classic 'show' never outlives its window: none in front for 1 s clears it (a 'show' asked
         * with no window yet, or a window that went while a sheet was down) */
		static uint64_t none_since;
		if (front)
			none_since = 0;
		else if (!none_since)
			none_since = SDL_GetTicks();
		else if (SDL_GetTicks() - none_since >= 1000 &&
			 SDL_GetAtomicInt(&g_fu_classic_show))
			SDL_SetAtomicInt(&g_fu_classic_show, 0),
				fu_log("classic show cleared: no window in front for 1 s");
	}
	int talk = front && !memcmp(name, "menu    rem4", 12);
	if (last_talk && !talk &&
	    front !=
		    last_front) /* the talk over: its lines are not shown again (never stale) */
	{
		/* (r17j) kept for the NPC's menu that follows (choices names it from the last line: r17i wiped the ring here,
         * between the talk window and its query, so every query said "no NPC line"); a talk window shows only newer */
		FU_LOCK();
		g_fu_talk_cut = SDL_GetTicks();
		FU_UNLOCK();
	}
	last_talk = talk;
	/* what kind: the talk window (rem4...: its text, from the chat log's lines); a window with items
     * (tiles); else the window as it is */
	int items[MODERN_FU_NT], rects[MODERN_FU_NT][4], n = 0;
	int pager = 0;
	d3d8_fullui_quads_frame(); /* (round 9) the game's draws into the menus' target: a new frame's list */
	if (front && !talk && t) {
		n = fullui_items(front, items, rects, MODERN_FU_NT);
		int wc[4];
		for (int k = 0; k < 4; ++k)
			wc[k] = (int16_t)rd16(front + 0x3a + 2 * k);
		n = fu_rows_filter(name, wc, items, rects, n, &pager);
	}
	int cursor = front ? (int16_t)rd16(front + 0x4c) : 0;
	if (t && front && !talk &&
	    !n) /* the whole window: the title above its frame too */
	{
		c[1] -= 14, c[0] -= 4, c[2] += 4, c[3] += 4;
		c[0] = c[0] < 0 ? 0 : c[0], c[1] = c[1] < 0 ? 0 : c[1];
		c[2] = c[2] > (int)mw ? (int)mw : c[2],
		c[3] = c[3] > (int)mh ? (int)mh : c[3];
	}
	int cw = c[2] - c[0], ch = c[3] - c[1];
	float q[MODERN_FU_NT][8];
	int nq = 0, keyed = 1;
	FU_LOCK();
	int tap = g_fu_s.tap, tx = g_fu_s.tx, ty = g_fu_s.ty,
	    titem = g_fu_s.titem, tonly = g_fu_s.tonly;
	uint32_t tfront = g_fu_s.tfront;
	g_fu_s.tap = 0, g_fu_s.tonly = 0, g_fu_s.tfront = 0;
	g_fu_cur_front = front;
	ModernFuView *v = &g_fu_s.v;
	float sc = g_fu_s.scale > 0.0f ? g_fu_s.scale : 1.0f;
	float T = g_fu_s.top, W = (float)g_fu_s.bw / sc,
	      H = (float)g_fu_s.bh / sc - T, gap = 8.0f; /* (under the strip) */
	float pad =
		W > 600.0f ?
			16.0f :
			12.0f; /* iOS's margins: the inner screen's, the cover's */
	const int passing = front && front == g_fu_pass_win && !repl &&
			    !never && !talk;
	/* (r17n) the talk bubble only over a line really read: none (empty) or one with U+FFFD in it is handed back - no
     * bubble, the band not raised for it, and the game draws its own talk window (fullui_frame: g_fu_talk_back).
     * (showcase) only while the bubble is on: /fullui bubble off is the story card exactly as before */
	int talk_unread = 0;
	if (talk && front && !repl && !never && modern_fullui_bubble_on()) {
		char tw_who[64], tw_say[sizeof v->talk];
		fullui_talk_card_text(tw_who, sizeof tw_who, tw_say,
				      sizeof tw_say, front_since);
		talk_unread = !fu_talk_readable(tw_say) ||
			      (tw_who[0] && !fu_talk_readable(tw_who));
	}
	if (talk && front && !repl && !never &&
	    (modern_fullui_game_parts_on() & 32))
		talk_unread =
			1; /* (toggles) Customize: the game's own talk window - drawn by the game, as a line not read */
	/* (fixes 12-11, Onzozo: "the ui flicks back and forth from the speech bubble in between paragraphs from the same npc")
     * one conversation, one look: a page that could not be read hands the rest of the conversation to the game's talk
     * window (never back to the bubble mid-way); the conversation is over once no talk window has been up for
     * FU_TALK_CONV_MS */
	{
		int said = 0;
		if (fu_talk_conv(&g_fu_talk_c, talk && front && !repl && !never,
				 talk_unread, modern_fullui_bubble_on(),
				 SDL_GetTicks(), &said))
			talk_unread = 1;
		if (said == 1)
			fu_log("talk: a page not read: the game's own talk window for the rest of this conversation");
		else if (said == 2)
			fu_log("talk: the conversation is over: the bubble again for the next one");
	}
	if ((talk_unread ? front : 0) != g_fu_talk_back) {
		if (talk_unread)
			fu_log("talk: no line read for %.16s (none, or a letter not read): the game's own talk window, no bubble",
			       name);
		else if (g_fu_talk_back)
			fu_log("talk: a line read: the bubble again");
		g_fu_talk_back = talk_unread ? front : 0;
	}
	int want = !front || repl || never || passing || talk_unread ? 0 :
		   talk		    ? MODERN_FU_TALK :
		   !t		    ? 0 :
		   n		    ? MODERN_FU_TILES :
		   cw > 8 && ch > 8 ? MODERN_FU_WHOLE :
				      0;
	int kind = !g_fu_s.shown || W < 120.0f ||
				   H < (SDL_GetAtomicInt(&g_fu_floating) ?
						56.0f :
						100.0f) ?
			   0 :
			   want;
	/* the band's height this window needs (points, the strip's included; touch.c raises the band to it, up
     * to the room it has said, fu_need): its rows at 48 (44 at least) and Back, a talk card's text (gui.cpp
     * measures it), a whole window fitted to the width over its row of buttons */
	/* round 5: a short choice in the floating layout is an alert card - the game's question as its title
     * (the NPC's line that asked it, a little before the window opened; else the window's own words), its
     * choices without a Back when one of them is the cancel (No, Cancel, Wait...), else a small close in the
     * corner; a longer list's popover only as wide as its captions need (touch.c caps it) */
	const int caps_ok = n > 0 && front ? fu_caps_ok(name, n) :
					     1; /* (round 8) */
#define fu_cap(nm, it) (caps_ok ? fu_name((nm), (it)) : NULL)
	const int floating = SDL_GetAtomicInt(&g_fu_floating);
	const int alert = floating && want == MODERN_FU_TILES && n > 0 &&
			  n <= 3 &&
			  !pager; /* (round 9: a page of a list is no alert) */
	int has_cancel = 0, maxc = 0;
	char title[240] = "";
	if (want == MODERN_FU_TILES)
		for (int i = 0; i < n; ++i) {
			const char *cap = fu_cap(name, items[i]);
			/* (round 8) a crop's own width: its lettering at a 48 tall tile's size (fu_layout's 0.55), in
             * letters of 9 points - not a guessed 12 (Onzozo: a short menu's popover far wider than its rows) */
			int ih = rects[i][3] - rects[i][1],
			    iw = rects[i][2] - rects[i][0];
			int len = cap ? (int)strlen(cap) :
				  ih > 0 ?
					(int)ceilf((float)iw * 48.0f * 0.55f /
						   (float)ih / 9.0f) :
					12;
			maxc = len > maxc ? len : maxc;
			if (cap && (!SDL_strcasecmp(cap, "No") ||
				    !SDL_strcasecmp(cap, "Cancel") ||
				    !SDL_strcasecmp(cap, "Wait") ||
				    !SDL_strcasecmp(cap, "Decline") ||
				    !SDL_strcasecmp(cap, "Quit") ||
				    !SDL_strcasecmp(cap, "Never mind")))
				has_cancel = 1;
		}
	/* (r17f) the generic list's copy: every item (not only a page of tiles), its caption when known */
	{
		memset(&g_fu_list, 0, sizeof g_fu_list);
		if (front) {
			memcpy(g_fu_list.name, name + 8, 8);
			for (int k = 7; k >= 0 && (g_fu_list.name[k] == ' ' ||
						   !g_fu_list.name[k]);
			     --k)
				g_fu_list.name[k] = 0;
		}
		g_fu_list.kind = want, g_fu_list.pager = pager,
		g_fu_list.cursor = cursor;
		if (front && n > 0)
			fu_question(front, g_fu_list.q,
				    (int)sizeof g_fu_list.q);
		for (int i = 0; front && i < n && i < MODERN_FU_NT; ++i) {
			const char *cap = fu_cap(name, items[i]);
			g_fu_list.item[i] = items[i];
			snprintf(g_fu_list.cap[i], sizeof g_fu_list.cap[0],
				 "%s", cap ? cap : "");
			memcpy(g_fu_list.rect[i], rects[i], sizeof rects[i]);
			g_fu_list.n = i + 1;
		}
		/* (typing lane) the list's place: its scroll bar's top (as the Addons page keeps the game's bar: window +0x88,
         * bar +0x14), 0 with no bar; read through fu_rd (guarded) */
		g_fu_list.top = 0;
		if (front && g_fu_list.n > 0) {
			uint32_t bar = 0, top = 0;
			if (fu_rd(front + 0x88, &bar, 4) && bar)
				g_fu_list.top = fu_rd(bar + 0x14, &top, 4) &&
								top < 0x1000 ?
							(int)top :
							-1;
		}
		fu_offer_frame(front);
		/* (r17f, D) Config pages (conf*): each item's help line from the game (part +0x4c), read on a window change and
         * twice a second; `on` stays unknown (-1) until a live capture shows where the page keeps its current values -
         * so each Config window logs its items' part bytes and the handler's rows once (docs/fullui-capture-list.md) */
		for (int i = 0; i < MODERN_FU_NT; ++i)
			g_fu_list.on[i] = -1;
		if (front && g_fu_list.n > 0 &&
		    !strncmp(g_fu_list.name, "conf", 4) &&
		    strcmp(g_fu_list.name, "configwi")) {
			static char hl[MODERN_FU_NT][64];
			static uint32_t hl_win;
			static int hl_n, hl_age;
			static char logged[16][9];
			if (front != hl_win || g_fu_list.n != hl_n ||
			    ++hl_age > 30) {
				hl_win = front, hl_n = g_fu_list.n, hl_age = 0;
				for (int i = 0; i < g_fu_list.n; ++i) {
					uint32_t
						part = fu_tc(
							"fullui_frame",
							WINDOW_PART, front, 1,
							(uint32_t[]){
								(uint32_t)g_fu_list
									.item[i] }),
						help = 0;
					hl[i][0] = 0;
					if (part &&
					    fu_rd(part + 0x4c, &help, 4))
						fu_str_at(help, hl[i],
							  (int)sizeof hl[0]);
				}
				int seen = 0, slot = -1;
				for (int k = 0; k < 16; ++k)
					if (!strcmp(logged[k], g_fu_list.name))
						seen = 1;
					else if (slot < 0 && !logged[k][0])
						slot = k;
				if (!seen && slot >= 0) {
					snprintf(logged[slot], sizeof logged[0],
						 "%s", g_fu_list.name);
					for (int i = 0; i < g_fu_list.n; ++i) {
						uint32_t part = fu_tc(
							"fullui_frame",
							WINDOW_PART, front, 1,
							(uint32_t[]){
								(uint32_t)g_fu_list
									.item[i] });
						uint8_t pb[0x70];
						char line[0x70 * 2 + 1];
						int k = 0;
						if (part &&
						    fu_rd(part, pb, sizeof pb))
							for (int b = 0;
							     b < (int)sizeof pb;
							     ++b)
								k += snprintf(
									line + k,
									sizeof line -
										(size_t)k,
									"%02x",
									pb[b]);
						line[k] = 0;
						fu_log("config capture %s: item %d cap \"%s\" help \"%s\" rect %d,%d-%d,%d cursor %d part %s",
						       g_fu_list.name,
						       g_fu_list.item[i],
						       g_fu_list.cap[i], hl[i],
						       g_fu_list.rect[i][0],
						       g_fu_list.rect[i][1],
						       g_fu_list.rect[i][2],
						       g_fu_list.rect[i][3],
						       g_fu_list.item[i] ==
							       g_fu_list.cursor,
						       k ? line : "-");
					}
					fullui_probe(front, name);
				}
			}
			for (int i = 0; i < g_fu_list.n; ++i)
				memcpy(g_fu_list.help[i], hl[i], sizeof hl[0]);
		}
		/* (r17f, B) no fixed captions at all: the event's own option text, when it can be found */
		int uncapped = 1;
		for (int i = 0; i < g_fu_list.n; ++i)
			if (g_fu_list.cap[i][0])
				uncapped = 0;
		g_fu_ev_rows =
			front && uncapped &&
			g_fu_list.n >
				0; /* (r17o) an NPC event menu: rows lettered by the event */
		if (front && uncapped && g_fu_list.n > 0) {
			static char ev[MODERN_FU_NT][40], evq[240];
			static uint32_t ev_win;
			static int ev_n, ev_got, ev_age;
			if (front != ev_win || g_fu_list.n != ev_n ||
			    ++ev_age >
				    30) /* (read again twice a second: the event may fill it late) */
				ev_win = front, ev_n = g_fu_list.n, ev_age = 0,
				ev_got = fu_choices(front, g_fu_list.n, ev, evq,
						    (int)sizeof evq);
			if (ev_got == g_fu_list.n) {
				for (int i = 0; i < g_fu_list.n; ++i)
					memcpy(g_fu_list.cap[i], ev[i], 40);
				if (evq[0])
					snprintf(g_fu_list.q,
						 sizeof g_fu_list.q, "%s", evq);
			}
		}
		fu_model_build(front, name);
		fu_event_menu(
			front,
			front_since); /* (fullui-choices) an NPC's menu named from the zone's dialog file */
		/* (r17n) an alert's words are decided before the pass: none read -> the window is the game's (its own window,
         * the cluster beside it), never a card titled "Choose one" with nothing under it. Kept for that window while it
         * stays in front (no back and forth); g_fu_list.handback tells Full UI's Lua why (fullui-fallbacks.log) */
		if (front != unread_win)
			unread_win = 0;
		g_fu_list.handback[0] = 0;
		if (alert && !unread_win &&
		    !fu_alert_title(front, name, front_since, title,
				    (int)sizeof title)) {
			unread_win = front;
			fu_log("alert: %.16s has no words Full UI can read (%d painted lines): the game's own window, not a card",
			       name, g_fu_model.nt);
		}
		if (unread_win) {
			snprintf(g_fu_list.handback, sizeof g_fu_list.handback,
				 "%s", "a message window with no words read");
			kind = 0; /* (this frame too: nothing of ours over it) */
		}
		/* (r17f2, Onzozo stuck in "Map / Choice 1..11") a window Full UI has no page for and cannot name every row of is left to
         * the game: Full UI's Lua says so (xi.ui.game_draws(name): no sheet of "Choice N"); the game draws it where it
         * always is and takes its own input. Asked again for each window (a new one in front clears it). */
		/* (r17o, Onzozo: selection menus "stay original menu with the up and down OK button") an NPC event menu: rows the
         * game letters from the event's message (named from the dialog file, g_fu_ev, or not named at all) - the game's
         * own window unless Full UI's Lua said card for it, or a page of Full UI's claims it (the auction's yes / no) */
		int ev_menu =
			front && g_fu_list.n > 0 &&
			((g_fu_ev.ok && g_fu_ev.win == front) || g_fu_ev_rows);
		int ev_native = ev_menu &&
				strcmp(g_fu_card_name, g_fu_list.name) &&
				strcmp(g_fu_claim, g_fu_list.name);
		uint32_t pass = front &&
						((g_fu_pass_name[0] &&
						  !strcmp(g_fu_pass_name,
							  g_fu_list.name)) ||
						 own_win ||
						 front == unread_win ||
						 ev_native) &&
						!talk && !repl && !never ?
					front :
					0;
		/* (r17f2, the never-leak rule on the host's side) the host's own tiles of a window with an item it cannot caption:
         * never lifted as tiles of loose lettering; the game's window as it is. Not where a sheet of Full UI's hides the
         * window (the router there: the game's window and our Back) nor a window a page claims. */
		if (!pass && front && !talk && !repl && !never &&
		    g_fu_list.n > 0) {
			int uncap = 0;
			for (int i = 0; i < g_fu_list.n; ++i)
				uncap += !g_fu_list.cap[i][0];
			if (uncap &&
			    !fu_sheet_hides(
				    g_fu_claim, g_fu_list.name, MODERN_FU_TILES,
				    g_fu_list.n,
				    SDL_GetAtomicInt(&g_fu_classic_mode),
				    SDL_GetAtomicInt(&g_fu_classic_show),
				    SDL_GetAtomicInt(&g_fu_floating)))
				pass = front;
		}
		if (front && strcmp(g_fu_pass_name, g_fu_list.name))
			g_fu_pass_name[0] = 0;
		if (front && strcmp(g_fu_card_name, g_fu_list.name))
			g_fu_card_name[0] =
				0; /* (r17o) asked again for each window */
		if (pass != g_fu_pass_win) {
			if (pass)
				fu_log("the game's own window: %.16s (%d rows, Full UI cannot name them all): drawn by the game, not lifted",
				       name, g_fu_list.n);
			else if (g_fu_pass_win)
				fu_log("the game's own window gone: Full UI again");
			g_fu_pass_win = pass;
		}
		g_fu_list.game_draws = pass != 0;
		if (pass && mw && mh)
			fullui_session_log(
				(int)mw,
				(int)mh); /* (12-11h) the self-check: each window, where it lands, drawn */
	}
	if (alert) {
		/* (r17n) the title was read before the pass (fu_alert_title); an alert with none never gets here (kind 0,
         * the window handed back): no invented "Choose one" */
		if (!title[0] && unread_win != front)
			fu_alert_title(front, name, front_since, title,
				       (int)sizeof title);
	}
	float title_h = 0.0f, alert_cw = 0.0f;
	int alert_cols = 1;
	if (alert) {
		float AW = W - 2 * pad;
		if (title[0]) /* (16 pt semibold: about 8.6 points a letter; a little spare) */
		{
			int lines = (int)ceilf((float)strlen(title) * 8.6f *
					       1.1f / (AW - 30.0f));
			lines = lines < 1 ? 1 : lines > 5 ? 5 : lines;
			title_h = (float)lines * 20.0f + 10.0f;
		}
		alert_cw = (AW - gap) * 0.5f;
		alert_cols = n == 2 && (float)maxc * 9.0f + 24.0f <= alert_cw ?
				     2 :
				     1;
		if (!has_cancel && !title_h)
			title_h =
				30.0f; /* (room for the close in the corner) */
	}
	{
		float R = g_fu_s.room > T ? g_fu_s.room - T : 0.0f, need = 0.0f,
		      AW = W - 2 * pad;
		if (alert && R > 0.0f) {
			int rows = (n + alert_cols - 1) / alert_cols;
			need = 2 * pad + title_h + (float)rows * 48.0f +
			       (float)(rows - 1) * gap;
		} else if (want == MODERN_FU_TILES && R > 0.0f) {
			int cells = n + 1;
			need = R;
			for (int cols = 1; cols <= 3; ++cols) {
				if (cols > 1 &&
				    ((AW - (float)(cols - 1) * gap) /
						     (float)cols <
					     140.0f ||
				     cols > cells))
					break;
				int rows = (cells + cols - 1) / cols;
				float h = 2 * pad + (float)rows * 48.0f +
					  (float)(rows - 1) * gap;
				if (h <= R &&
				    (rows <= 6 || cols == 3 ||
				     (AW - (float)cols * gap) /
						     (float)(cols + 1) <
					     140.0f)) /* (round 8: as fu_layout) */
				{
					need = h;
					break;
				}
			}
		} else if (want == MODERN_FU_TALK)
			need = g_fu_s.talk_h > 0.0f ? g_fu_s.talk_h : 92.0f;
		else if (want == MODERN_FU_WHOLE && cw > 0)
			need = 2 * pad + AW * (float)ch / (float)cw + gap +
			       44.0f;
		need = R > 0.0f && need > R ? R : need;
		SDL_SetAtomicInt(&g_fu_need,
				 need > 0.0f ? (int)ceilf(T + need) : 0);
		SDL_SetAtomicInt(&g_fu_need_kind, need > 0.0f ? want : 0);
		SDL_SetAtomicInt(&g_fu_need_n, want == MODERN_FU_TILES ? n : 0);
		/* the width the captions need: two columns of them (one for four or fewer), 140 at least each */
		float colw = (float)maxc * 9.0f + 46.0f;
		colw = colw < 160.0f ? 160.0f :
				       colw; /* (round 8: 160 at least) */
		int ncol =
			n + 1 > 6 ?
				2 :
				1; /* (round 8: two columns past six rows, as fu_layout) */
		SDL_SetAtomicInt(&g_fu_need_w,
				 want == MODERN_FU_TILES && !alert ?
					 (int)ceilf((float)ncol * colw +
						    (float)(ncol - 1) * gap +
						    2 * 16.0f) :
					 0);
	}
	/* (fixes 12-11) between two pages of one NPC the game closes its talk window and opens the next a few frames later:
     * the bubble held over the gap (its last page, taps doing nothing) instead of dropping to the band and back; any
     * other window in front, or FU_TALK_HOLD_MS without a page, ends it */
	static char held_who[sizeof v->talk_who], held_say[sizeof v->talk];
	{
		static int was_held;
		int hold = fu_talk_hold(
			&g_fu_talk_c, front != 0, kind, g_fu_s.shown,
			SDL_GetAtomicInt(&g_fu_shown_kind) == MODERN_FU_TALK,
			held_say[0] != 0, SDL_GetTicks());
		if (hold)
			kind = MODERN_FU_TALK;
		if (hold != was_held && hold)
			fu_log("talk: between pages: the bubble held");
		was_held = hold;
		g_fu_talk_held = hold;
	}
	memset(v, 0, sizeof *v);
	v->kind = kind, v->w = W, v->h = H + T, v->top = T, v->cursor = -1;
	v->floating = floating;
	v->alert = kind == MODERN_FU_TILES && alert;
	if (v->alert)
		snprintf(v->title, sizeof v->title, "%s", title);
	v->ox = v->floating ? (float)g_fu_s.bx / sc : 0.0f,
	v->oy = v->floating ? (float)g_fu_s.by / sc : 0.0f;
	float px = (float)g_fu_s.bx, py = (float)g_fu_s.by;
	if (kind == MODERN_FU_TALK) {
		if (g_fu_talk_held)
			memcpy(v->talk_who, held_who, sizeof held_who),
				memcpy(v->talk, held_say, sizeof held_say);
		else if (modern_fullui_bubble_on())
			fullui_talk_card_text(
				v->talk_who, sizeof v->talk_who, v->talk,
				sizeof v->talk,
				front_since); /* (r17n: its line breaks kept) */
		else
			fullui_talk_text(v->talk_who, sizeof v->talk_who,
					 v->talk, sizeof v->talk, front_since);
		if (!g_fu_talk_held)
			memcpy(held_who, v->talk_who, sizeof held_who),
				memcpy(held_say, v->talk, sizeof held_say);
	} else if (kind == MODERN_FU_TILES) {
		/* the tiles and their lettering (host/fullui_layout.h; round 7: each crop clipped to its own tile, every
         * tile inside the view - tests/fullui_layout_test.c):
         *   an alert: the title, then the choices (side by side when two short ones fit), 48 tall; Back only
         *   as the small close when no choice cancels
         *   else a grid of tiles, Back the last cell: as few columns as keep them 40 points tall or more (and
         *   140 wide), else three and a page of them around the cursor */
		static FuLayout lay;
		int has_cap[MODERN_FU_NT], ci = -1;
		for (int i = 0; i < n; ++i) {
			has_cap[i] = fu_cap(name, items[i]) != NULL;
			if (items[i] == cursor)
				ci = i;
		}
		FuLayoutIn li = { alert,
				  n,
				  alert_cols,
				  ci,
				  (const int (*)[4])rects,
				  has_cap,
				  W,
				  H,
				  T,
				  pad,
				  gap,
				  title_h,
				  alert_cw,
				  px,
				  py,
				  sc,
				  mw,
				  mh,
				  0 };
		/* (round 9) a list of names (rows wider than 96 of the menus' pixels, uncaptioned): one column */
		{
			int wide = 0, plain = 0;
			for (int i = 0; i < n; ++i)
				wide += rects[i][2] - rects[i][0] >= 96,
					plain += !has_cap[i];
			li.one_col = n > 0 && wide * 2 > n && plain * 2 > n;
		}
		fu_layout(&lay, &li);
		for (int k = 0; k < lay.nt && v->n < MODERN_FU_NT; ++k) {
			int i = lay.src[k];
			memcpy(v->tile[v->n], lay.tile[k], sizeof lay.tile[k]);
			g_fu_s.item[v->n] = items[i];
			if (items[i] == cursor)
				v->cursor = v->n;
			const char *cap = fu_cap(name, items[i]);
			if (cap) /* its caption in the system font when the window's is fixed (gui.cpp draws it) */
				snprintf(v->label[v->n], sizeof v->label[0],
					 "%s", cap);
			v->n++;
		}
		for (int k = 0; k < lay.nq; ++k)
			memcpy(q[nq++], lay.q[k], sizeof lay.q[k]);
		if (lay.back && pager &&
		    lay.back_r[2] >=
			    150.0f) /* (round 9) the pager: chevrons either side of Back */
		{
			float bx = lay.back_r[0], by = lay.back_r[1],
			      bw = lay.back_r[2], bh = lay.back_r[3];
			fu_btn(v, bx, by, 48.0f, bh, "prev",
			       0xcb /* DIK_LEFT */);
			fu_btn(v, bx + 48.0f + 6.0f, by,
			       bw - 2 * (48.0f + 6.0f), bh, "Back",
			       0x01 /* DIK_ESCAPE */);
			fu_btn(v, bx + bw - 48.0f, by, 48.0f, bh, "next",
			       0xcd /* DIK_RIGHT */);
		} else if (lay.back)
			fu_btn(v, lay.back_r[0], lay.back_r[1], lay.back_r[2],
			       lay.back_r[3], "Back", 0x01 /* DIK_ESCAPE */);
		if (alert && !has_cancel)
			fu_btn(v, W - 44.0f, T, 44.0f, 44.0f, "close",
			       0x01 /* DIK_ESCAPE */);
		g_fu_s.step = lay.step;
	} else if (kind == MODERN_FU_WHOLE) {
		/* the window as it is, fitted to the band's width over a row of - + OK Back */
		float fh = 44.0f, AW = W - 2 * pad, AH = H - 2 * pad - fh - gap;
		float rw = AW, rh = AW * (float)ch / (float)cw;
		if (rh > AH)
			rh = AH, rw = AH * (float)cw / (float)ch;
		float *r = v->win;
		r[0] = pad + (AW - rw) * 0.5f, r[1] = T + pad, r[2] = rw,
		r[3] = rh;
		float *qq = q[nq++];
		qq[0] = px + r[0] * sc, qq[1] = py + r[1] * sc, qq[2] = rw * sc,
		qq[3] = rh * sc;
		qq[4] = (float)c[0] / (float)mw,
		qq[5] = (float)c[1] / (float)mh, qq[6] = (float)cw / (float)mw,
		qq[7] = (float)ch / (float)mh;
		keyed = 0;
		memcpy(g_fu_s.crop, c, sizeof c);
		float by = T + H - pad - fh;
		/* (round 9) - and + only on a number's entry (a layout named for one); any other window: OK and Back */
		int numeric = strstr(name + 8, "num") != NULL ||
			      strstr(name + 8, "cnt") != NULL ||
			      strstr(name + 8, "qty") != NULL;
		if (numeric) {
			float bw4 = (AW - 3 * gap) / 4.0f;
			fu_btn(v, pad, by, bw4, fh, "-", 0xd0 /* DIK_DOWN */);
			fu_btn(v, pad + (bw4 + gap), by, bw4, fh, "+",
			       0xc8 /* DIK_UP */);
			fu_btn(v, pad + 2 * (bw4 + gap), by, bw4, fh, "OK",
			       0x1c /* DIK_RETURN */);
			fu_btn(v, pad + 3 * (bw4 + gap), by, bw4, fh, "Back",
			       0x01 /* DIK_ESCAPE */);
		} else {
			float bw2 = (AW - gap) / 2.0f;
			fu_btn(v, pad, by, bw2, fh, "OK",
			       0x1c /* DIK_RETURN */);
			fu_btn(v, pad + bw2 + gap, by, bw2, fh, "Back",
			       0x01 /* DIK_ESCAPE */);
		}
		g_fu_s.step = rh / (float)ch * 16.0f;
		g_fu_s.step = g_fu_s.step < 24.0f ? 24.0f : g_fu_s.step;
	}
	if (!kind)
		g_fu_s.down = 0;
	int bw = g_fu_s.bw, bh = g_fu_s.bh;
	FU_UNLOCK();
	fullui_party(SDL_GetTicks() < g_fu_hide_until);
	/* (r17f2) a window behind Full UI's sheet (claimed, or the classic view): its tiles are not drawn, nor its lettering */
	nq = fu_crops_n(nq, kind && fu_classic_hidden(kind));
	fu_crop(nq ? t : NULL, &q[0][0], nq, keyed, bw, bh);
	{
		/* (round 8) what was actually shown, once it is (the "in front" line comes on the window's first frame,
         * before the popover has its size: "not shown" there is no proof nothing showed) */
		static int last_kind, last_kind_n;
		SDL_SetAtomicInt(&g_fu_shown_kind, kind);
		if (kind != last_kind || (kind && v->n != last_kind_n)) {
			if (kind || last_kind)
				fu_log("shown: %s, %d tiles%s (%.16s)",
				       kind == MODERN_FU_TILES ?
					       (v->alert ? "an alert" :
							   "tiles") :
				       kind == MODERN_FU_TALK  ? "talk" :
				       kind == MODERN_FU_WHOLE ? "whole" :
								 "nothing",
				       v->n, floating ? ", floating" : "",
				       front ? name : "(none)");
			last_kind = kind, last_kind_n = v->n;
		}
	}
	if (front != last_front) {
		fu_log("in front: %.16s at %d,%d-%d,%d (menu target %ux%u, %llu draws kept off the picture): %s, %d items",
		       front ? name : "(none)", c[0], c[1], c[2], c[3], mw, mh,
		       (unsigned long long)d3d8_fullui_skipped(),
		       kind == MODERN_FU_TILES ? "tiles" :
		       kind == MODERN_FU_TALK  ? "talk" :
		       kind == MODERN_FU_WHOLE ? "whole" :
						 "not shown",
		       n);
		last_front = front;
	}
	if (tap && titem > 0 && front && !fu_bound_ok(tfront, front))
		fu_log("row tap: item %d asked on another window than %.16s: not done",
		       titem, name); /* (r17g) bound to its window */
	else if (tap && titem > 0 && front && !fu_item_in(items, n, titem))
		fu_log("pick: item %d is not one of %.16s's %d items: not done",
		       titem, name, n); /* (r17g) never a cursor it has not */
	else if (tap && titem > 0 && front) {
		fu_log("%s: item %d of %.16s%s", tfront ? "row tap" : "tile",
		       titem, name, tonly ? " (the cursor only)" : "");
		int faulted = cursor != titem &&
			      fu_guarded_thiscall(
				      WINDOW_CURSOR, front, 2,
				      (uint32_t[]){ (uint32_t)titem, 1 }, NULL);
		if (faulted)
			fu_log("row tap: the cursor move FAULTED inside the game: no Enter sent"),
				tonly = 1;
		if (!tonly) {
			FU_LOCK();
			fu_key(0x1c); /* DIK_RETURN: the next frame, after the cursor moved */
			FU_UNLOCK();
		}
	} else if (tap && titem == 0 && !fullui_tap(tx, ty)) {
		FU_LOCK();
		fu_key(0x1c); /* no item there (a window without): Enter as it is */
		FU_UNLOCK();
	}
}
#undef fu_cap

/* the band (any thread): where it is in its surface's pixels - the phone's screen, the Mac's bands'
 * window - its pixels a point, and whether it is up */
void modern_fullui_band(int x, int y, int w, int h, float scale, int shown)
{
	if (modern_fullui() <= 0)
		return;
	SDL_LockMutex(g_fu_lock);
	g_fu_s.bx = x, g_fu_s.by = y, g_fu_s.bw = w, g_fu_s.bh = h,
	g_fu_s.scale = scale, g_fu_s.shown = shown;
	SDL_UnlockMutex(g_fu_lock);
}

/* the chat line and the keyboard asked for (xi.ui.type; touch.c takes it on its next frame) */
static SDL_AtomicInt g_fu_type;
void modern_fullui_type(void)
{
	if (g_fu > 0)
		SDL_SetAtomicInt(&g_fu_type, 1);
}
int modern_fullui_type_take(void)
{
	return SDL_SetAtomicInt(&g_fu_type, 0);
}
/* (r17f1c) the text the compose bar opens with (xi.ui.type(prefix): "/t name ", "/p ", "/"); the game's thread both ways */
static char g_fu_type_text[128];
void modern_fullui_type_text(const char *t)
{
	snprintf(g_fu_type_text, sizeof g_fu_type_text, "%s", t ? t : "");
}
void modern_fullui_type_text_take(char *out, size_t n)
{
	snprintf(out, n, "%s", g_fu_type_text), g_fu_type_text[0] = 0;
}
/* (r17g) what the compose bar is open for (fu_type.h FU_PURPOSE_*; xi.ui.compose_purpose) and a field's text after Send
 * (xi.ui.compose_take: once). Never through the command queue (host64.c) */
static SDL_AtomicInt g_fu_compose_purpose;
static char g_fu_compose_field[512];
static int g_fu_compose_field_n;
void modern_fullui_compose_purpose_set(int p)
{
	SDL_SetAtomicInt(&g_fu_compose_purpose, p);
}
int modern_fullui_compose_purpose(void)
{
	return SDL_GetAtomicInt(&g_fu_compose_purpose);
}
/* (typing lane) the bar's look for a field: its chip's label ("Name", "Search") and the grey text in the empty field
 * (xi.ui.compose_purpose(p, label, placeholder)); a serial so host64.c sends the look to iOS's bar once per change */
static char g_fu_compose_label[32], g_fu_compose_hint[64];
static SDL_AtomicInt g_fu_compose_look;
void modern_fullui_compose_look_set(const char *label, const char *hint)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	snprintf(g_fu_compose_label, sizeof g_fu_compose_label, "%s",
		 label ? label : "");
	snprintf(g_fu_compose_hint, sizeof g_fu_compose_hint, "%s",
		 hint ? hint : "");
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
	SDL_AddAtomicInt(&g_fu_compose_look, 1);
}
int modern_fullui_compose_look(char *label, size_t ln, char *hint, size_t hn)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	snprintf(label, ln, "%s", g_fu_compose_label);
	snprintf(hint, hn, "%s", g_fu_compose_hint);
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
	return SDL_GetAtomicInt(&g_fu_compose_look);
}
void modern_fullui_compose_give(const char *t)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	snprintf(g_fu_compose_field, sizeof g_fu_compose_field, "%s",
		 t ? t : "");
	g_fu_compose_field_n = 1;
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
}
int modern_fullui_compose_take(char *out, size_t n)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	int got = g_fu_compose_field_n;
	if (got)
		snprintf(out, n, "%s", g_fu_compose_field),
			g_fu_compose_field_n = 0, g_fu_compose_field[0] = 0;
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
	return got;
}
/* (fullui-tray) the field's live text and the close request (modern.h) */
static char g_fu_compose_live[512];
static int g_fu_compose_live_up;
static SDL_AtomicInt g_fu_compose_close;
void modern_fullui_compose_live_set(const char *t, int up)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	snprintf(g_fu_compose_live, sizeof g_fu_compose_live, "%s",
		 (up && t) ? t : "");
	g_fu_compose_live_up = up ? 1 : 0;
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
}
int modern_fullui_compose_live(char *out, size_t n)
{
	if (g_fu_lock)
		SDL_LockMutex(g_fu_lock);
	int up = g_fu_compose_live_up;
	snprintf(out, n, "%s", g_fu_compose_live);
	if (g_fu_lock)
		SDL_UnlockMutex(g_fu_lock);
	return up;
}
void modern_fullui_compose_close(void)
{
	SDL_SetAtomicInt(&g_fu_compose_close, 1);
}
int modern_fullui_compose_close_take(void)
{
	return SDL_SetAtomicInt(&g_fu_compose_close, 0);
}
/* (round 9) Confirm on a mob: the addon arms it each frame it applies (a target mob, not engaged, the option on);
 * the pad's Confirm then is taken (touch.c) and the addon sends /attack <t> */
static SDL_AtomicInt g_fu_confirm_armed, g_fu_confirm_hit;
static SDL_AtomicU32 g_fu_confirm_at;
void modern_fullui_confirm_arm(int on)
{
	SDL_SetAtomicInt(&g_fu_confirm_armed, on != 0);
	SDL_SetAtomicU32(&g_fu_confirm_at, (Uint32)SDL_GetTicks());
}
int modern_fullui_confirm_take(void)
{
	/* armed within the last 250 ms (the addon still drawing) and Full UI on */
	if (g_fu <= 0 || !SDL_GetAtomicInt(&g_fu_confirm_armed) ||
	    (Uint32)SDL_GetTicks() - SDL_GetAtomicU32(&g_fu_confirm_at) > 250)
		return 0;
	SDL_SetAtomicInt(&g_fu_confirm_hit, 1);
	return 1;
}
int modern_fullui_confirm_hit(void)
{
	return SDL_SetAtomicInt(&g_fu_confirm_hit, 0);
}

/* (round 9) the keyboard only (the chat line is open already: the compose bar), touch.c takes it */
static SDL_AtomicInt g_fu_kb;
void modern_fullui_keyboard(void)
{
	if (g_fu > 0)
		SDL_SetAtomicInt(&g_fu_kb, 1);
}
int modern_fullui_keyboard_take(void)
{
	return SDL_SetAtomicInt(&g_fu_kb, 0);
}

/* (r17g-map2, after the second Drop crash: menu_open of "inventor" from the Items page killed the game) a guest call
 * Full UI queued, made under the crash guard (xi_guarded, addons/core.c): 1 it faulted. A fault inside the call is
 * recovered (the guest's state put back); a fault the call leaves for the game's own code to hit later is not. */
int xi_guarded(void (*fn)(void *ctx), void *ctx); /* (addons/core.c) */
struct FuCall {
	uint32_t fn, self, a[4];
	int n;
	uint32_t r;
};
static void fu_call_run(void *p)
{
	struct FuCall *c = (struct FuCall *)p;
	c->r = guest_thiscall(c->fn, c->self, c->n, c->a);
}
static int fu_guarded_thiscall(uint32_t fn, uint32_t self, int n,
			       const uint32_t *a, uint32_t *r)
{
	struct FuCall c = { fn, self, { 0, 0, 0, 0 }, n, 0 };
	memcpy(c.a, a, (size_t)n * 4);
	int bad = xi_guarded(fu_call_run, &c);
	if (r)
		*r = c.r;
	return bad;
}

/* (heal) Onzozo: the overlay must never take the game down. Every call Full UI's host side makes into the game's code
 * (a window's parts, its rects, its cursor, the party window's place) goes through fu_tc: under the crash guard, so a
 * fault in the game's code is recovered there and answers 0; and the whole of fullui_frame runs under the guard too
 * (fullui_frame_guarded), for a bad read of the game's memory in our own code. After a fault Full UI turns itself off
 * (the game's own windows back) and on again 3 s later; 3 faults in a session: left off (fu_guard.h fu_heal_tick).
 * Where the guard is not real (a build without the addon host) the call is made plainly, as before. */
static FuHeal g_fu_heal;
static void fu_host_fault(const char *site)
{
	fu_heal_fault(&g_fu_heal);
	/* (r17i) nothing queued survives the fault: no open, tap, pick or key re-fires after the restart */
	g_fu_open_want[0] = 0, g_fu_open_own = 0;
	g_fu_s.tap = 0, g_fu_s.tonly = 0, g_fu_s.tfront = 0, g_fu_s.nkeys = 0;
	g_fu_key = 0, g_fu_key_t = 0;
	memset(&g_fu_offer, 0, sizeof g_fu_offer),
		g_fu_offer.stage =
			FU_OFFER_IDLE; /* (typing) a hand-over in progress: dropped, never resumed */
	fu_log("host fault in %s (a call into the game's code, recovered): Full UI off, %s",
	       site,
	       g_fu_heal.faults >= FU_HEAL_MAX ?
		       "and left off (3 faults this session)" :
		       "on again in 3 s");
}
static uint32_t fu_tc(const char *site, uint32_t fn, uint32_t self, unsigned n,
		      const uint32_t *a)
{
	if (!xi_guard_real() || n > 4)
		return guest_thiscall(fn, self, n, a);
	uint32_t r = 0;
	if (fu_guarded_thiscall(fn, self, (int)n, a, &r)) {
		fu_host_fault(site);
		return 0;
	}
	return r;
}
static void fullui_frame(void);
static void fu_frame_run(void *p)
{
	(void)p;
	fullui_frame();
}
static void fullui_frame_guarded(void)
{
	if (!xi_guard_real() || !g_fu_lock) {
		fullui_frame();
		return;
	}
	g_fu_lock_depth = 0;
	if (xi_guarded(fu_frame_run, NULL)) {
		while (g_fu_lock_depth >
		       0) /* (the fault left our lock taken: given back) */
			FU_UNLOCK();
		fu_host_fault("fullui_frame");
	}
}
/* ---- (modes) the three ways to play (fu_mode.h): the host's own sheet and offer, answered on this thread ---- */
#ifdef FFXI_MOBILE
int touch_game_mode(void);
void touch_game_mode_set(int on);
#else
static int touch_game_mode(void)
{
	return 0;
}
static void touch_game_mode_set(int on)
{
	(void)on;
}
#endif
#ifdef FFXI_IOS
#include "ios_native.h"
#endif
static int g_mode_pending =
	-1; /* the sheet's pick, for Lua to save (xi.panel.ui_mode_pending) */
static int g_mode_noted; /* the "Full UI stopped" note, once a session */
const char *modern_ui_mode_pending(void)
{
	int m = g_mode_pending;
	g_mode_pending = -1;
	return m < 0 ? NULL : fu_mode_name(m);
}
/* a mode from the host's own sheet or offer: done here at once (Lua may be down), then told to Lua to keep */
static void modern_ui_mode_set(int m, const char *why)
{
	int fu, hide;
	fu_mode_apply(m, &fu, &hide);
	fu_log("mode: %s (%s)", fu_mode_name(m), why);
	g_fu_sess_pick = 1;
	if (fu > 0 && g_fu <= 0) {
		if (xi_addon_stopped("fullui"))
			xi_addon_revive("fullui");
		xi_addon_watch_retry("fullui");
	}
	if ((fu > 0) != (g_fu > 0))
		modern_fullui_set(fu);
	touch_game_mode_set(hide);
	g_mode_pending = m;
}
/* (hot-host) the Kraken button (touch.c, the UI thread): a mode asked for, done here at the game's next frame */
static SDL_AtomicInt g_mode_want = { -1 };
void modern_ui_mode_want(int m)
{
	SDL_SetAtomicInt(&g_mode_want, m);
}
/* (hot-fuback, fu_back.h) Full UI asked for with a game window in front: closed first as a player closes it, then Full
 * UI (FU_BACK_MODE: modern_ui_mode_set Touch; FU_BACK_TOGGLE: the Utility pop-up's switch). 1: the closing took it */
enum { FU_BACK_MODE = 0, FU_BACK_TOGGLE = 1 };
static int fu_back_ask(int then, const char *why);
static void fu_mode_frame(void)
{
	int w = SDL_SetAtomicInt(&g_mode_want, -1);
	if (w >= 0 && w <= 2 &&
	    !(w == FU_MODE_TOUCH &&
	      fu_back_ask(FU_BACK_MODE, "the Full UI button")))
		modern_ui_mode_set(w, "the Kraken button");
#ifdef FFXI_IOS
	int p = ios_native_mode_pick();
	if (p == 10)
		modern_ui_mode_set(FU_MODE_GAME,
				   "a controller connected: Game mode");
	else if (p >= 0 && p <= 2 &&
		 !(p == FU_MODE_TOUCH &&
		   fu_back_ask(FU_BACK_MODE, "the three-finger sheet")))
		modern_ui_mode_set(p, "the three-finger sheet");
#endif
}
/* ---- (12-11h, Onzozo 20:23) a game menu session: the Touch Controller for it, Full UI after (fu_session.h) ----
 * (hot-flap) THE one owner of the mode while the game's own windows are up: fu_sess_step decides, fu_sess_frame switches
 * (modern_fullui_set) and nothing else does for a session. The transition (Zoom / Fade / None, transition.txt) is drawn
 * from fu_k / strip_k on top of the state: gui.cpp scales and fades Full UI's layer, touch.c the strip; taps wait while
 * one runs (modern_fullui_busy). The box the game's interface is fitted into is one box for the whole session
 * (display_fit_set_session: the strip-up box, the picture never resized, so the game never re-lays its windows). */
#include "fu_session.h"
static FuSess g_fu_sess;
static int g_fu_sess_ready;
static SDL_AtomicInt
	g_fu_k = { 10000 },
	g_strip_k = { 10000 },
	g_fu_busy; /* x 10000 (read on the present's path and the UI thread) */
static SDL_AtomicInt g_tr_style = {
	-1
}; /* FU_TR_*, -1 not read yet (transition.txt) */
static void transition_path(char *out, size_t n)
{
#ifdef __ANDROID__
	const char *files = SDL_GetAndroidExternalStoragePath();
	snprintf(out, n, "%s/transition.txt", files ? files : ".");
#else
	const char *home = getenv("HOME");
	snprintf(out, n, "%s/Documents/transition.txt", home ? home : ".");
#endif
}
/* Customize > Transition (xi.panel.transition): 0 zoom (default), 1 fade, 2 none; set < 0 only asks. Kept in
 * Documents/transition.txt ("zoom" / "fade" / "none"; no file: zoom) */
int modern_fullui_transition(int set)
{
	int st = SDL_GetAtomicInt(&g_tr_style);
	if (st < 0) {
		char path[1100], line[32] = "";
		transition_path(path, sizeof path);
		FILE *f = fopen(path, "r");
		if (f) {
			if (!fgets(line, sizeof line, f))
				line[0] = 0;
			fclose(f);
		}
		st = f ? fu_tr_parse(line) : FU_TR_ZOOM;
		SDL_SetAtomicInt(&g_tr_style, st);
	}
	if (set >= FU_TR_ZOOM && set <= FU_TR_NONE && set != st) {
		char path[1100];
		transition_path(path, sizeof path);
		FILE *f = fopen(path, "w");
		if (f)
			fprintf(f, "%s\n", fu_tr_name(set)), fclose(f);
		SDL_SetAtomicInt(&g_tr_style, set), st = set;
		g_fu_sess.style = set;
		fu_log("transition: %s", fu_tr_name(set));
	}
	return st;
}
static void fu_look(int strip, SDL_AtomicInt *k, float *scale, float *alpha)
{
	int st = SDL_GetAtomicInt(&g_tr_style);
	fu_tr_look(st < 0 ? FU_TR_ZOOM : st, strip,
		   (float)SDL_GetAtomicInt(k) / 10000.0f, scale, alpha);
}
/* Full UI's layer (gui.cpp panel_render) and the strip (touch.c) as the transition draws them: scale about the piece's
 * own centre, alpha; 1, 1 at rest */
void modern_fullui_look(float *scale, float *alpha)
{
	fu_look(0, &g_fu_k, scale, alpha);
}
void modern_strip_look(float *scale, float *alpha)
{
	fu_look(1, &g_strip_k, scale, alpha);
}
int modern_fullui_busy(void)
{
	return SDL_GetAtomicInt(&g_fu_busy);
}
int modern_fullui_session(void)
{
	return g_fu_sess_auto;
}
/* (hot-flap guard) the game draws window w (its list node): not hidden in the list (+0x14), and, when the menus' target
 * took the game's draws last frame (d3d8_fullui_quads; the session's pad and Full UI keep the target on), a quad of them
 * inside its frame (+0x3a: x0 y0 x1 y1, the target's pixels). Only for the windows a session has had (holding it open
 * while something else is in front): the window IN FRONT counts on the game's own state alone (fu_front_hash). The
 * test checks itself (fu_drawn_check): no draw inside any window's frame for 60 frames, off for the run */
static FuDrawnCheck g_fu_drawn;
static int fu_win_inside(uint32_t w, const D3d8FuQuad *q, int nq)
{
	const int x0 = (int16_t)rd16(w + 0x3a), y0 = (int16_t)rd16(w + 0x3c),
		  x1 = (int16_t)rd16(w + 0x3e), y1 = (int16_t)rd16(w + 0x40);
	if (x1 <= x0 || y1 <= y0)
		return 0;
	for (int i = 0; i < nq; ++i)
		if (q[i].x0 < x1 && x0 < q[i].x1 && q[i].y0 < y1 &&
		    y0 < q[i].y1)
			return 1;
	return 0;
}
static int fu_win_drawn(uint32_t node, uint32_t w)
{
	if (!w || rd8(node + 0x14))
		return 0;
	int nq = 0;
	const D3d8FuQuad *q = d3d8_fullui_quads(&nq);
	if (nq <= 0 || g_fu_drawn.off)
		return 1; /* (no draws known, or the test off: the list's own flag only) */
	return fu_win_inside(w, q, nq);
}
/* once a frame: did any listed window's frame get a draw (the self-check) */
static void fu_drawn_frame(void)
{
	int nq = 0;
	const D3d8FuQuad *q = d3d8_fullui_quads(&nq);
	if (g_fu_drawn.off || nq <= 0)
		return;
	int any = 0, k = 0;
	for (uint32_t node = rd32(MGR); node && k < 64 && !any;
	     node = rd32(node), ++k) {
		uint32_t w = rd32(node + 0x10);
		any = w && rd32(w + 4) && fu_win_inside(w, q, nq);
	}
	if (fu_drawn_check(&g_fu_drawn, 1, any))
		fu_log("drawn test: no draws in any frame, off");
}
/* the window in front's name hash (0 none, or hidden in the game's list: the game's own state, no draw test); *hud: it
 * is one of the HUD's */
static uint32_t fu_front_hash(int *hud)
{
	*hud = 1;
	if (!g_fu_front_ok)
		return 0;
	uint32_t front = rd32(MGR + 0x54);
	if (!front || !fullui_find(NULL, front))
		return 0;
	uint32_t layout = rd32(front + 4);
	if (!layout)
		return 0;
	for (uint32_t nd = rd32(MGR), k = 0; nd && k < 64; nd = rd32(nd), ++k)
		if (rd32(nd + 0x10) == front) {
			if (rd8(nd + 0x14))
				return 0; /* (hidden in the list) */
			break;
		}
	char nm[17];
	memcpy(nm, GUEST_PTR(layout + 0x46), 16), nm[16] = 0;
	const char *sn = !memcmp(nm, "menu    ", 8) ? nm + 8 : nm;
	*hud = fu_sess_hud(sn);
	return fu_sess_hash(sn);
}
/* the game's open windows as a set: their names (never their rects), HUD left out, order-free; *latched_open: one of the
 * windows this session has had in front is still open (behind a HUD window, say) */
static uint32_t fu_sess_set(char *list, size_t n, int *latched_open)
{
	uint32_t set = 0;
	size_t at = 0;
	if (list && n)
		list[0] = 0;
	*latched_open = 0;
	int k = 0;
	for (uint32_t node = rd32(MGR); node && k < 64;
	     node = rd32(node), ++k) {
		uint32_t w = rd32(node + 0x10), layout = w ? rd32(w + 4) : 0;
		if (!layout)
			continue;
		char nm[17];
		memcpy(nm, GUEST_PTR(layout + 0x46), 16), nm[16] = 0;
		const char *sn = !memcmp(nm, "menu    ", 8) ? nm + 8 : nm;
		if (list && n && at + 10 < n) {
			int c = 0;
			if (at)
				list[at++] = ',';
			for (; c < 8 && sn[c] && sn[c] != ' '; ++c)
				list[at++] =
					(unsigned char)sn[c] < 32 ||
							(unsigned char)sn[c] >
								126 ?
						'?' :
						sn[c];
			list[at] = 0;
		}
		if (fu_sess_latched(&g_fu_sess, fu_sess_hash(sn)) &&
		    fu_win_drawn(node, w)) /* (guard: listed is not enough) */
			*latched_open = 1;
		if (!fu_sess_hud(sn))
			set += fu_sess_hash(sn) *
			       2654435761u; /* (a sum: the order the game lists them in never counts) */
	}
	return set;
}
/* a window the game owns in front: Full UI on, the one the host leaves to the game (never a talk, never one a page of ours
 * replaces); Full UI off, the window in front if it is not the HUD, or while one this session has had in front is still
 * open (whatever its rect does, whatever is in front of it): the pad never disagrees with Full UI about the session's
 * windows, and the session lasts until the whole set it had is closed */
static int fu_sess_menu(int latched_open)
{
	int hud = 1;
	uint32_t h = fu_front_hash(&hud);
	if (g_fu > 0) {
		if (g_fu_pass_win != 0 && h)
			fu_sess_latch(&g_fu_sess, h);
		return g_fu_pass_win != 0 ? FU_SS_FRONT : 0;
	}
	if (h && !hud)
		fu_sess_latch(&g_fu_sess, h);
	if (h != 0 && (!hud || fu_sess_latched(&g_fu_sess, h)))
		return FU_SS_FRONT;
	return latched_open ?
		       FU_SS_BEHIND :
		       0; /* (drawn behind a HUD window: the session lasts, the 2 s guard runs) */
}
/* ---- (hot-fuback) Full UI and the game's menus never together (fu_back.h): the Full UI button (the strip's, the
 * floating Kraken), the sheet's Touch, the Utility pop-up's switch, with a game window in front, close it first as a
 * player does (the game's Back, Escape, one window at a time, each checked closed, paced), then Full UI; a window Back
 * cannot close (an NPC's line, an event's question, a Yes/No that stays): the Touch Controller stays, the reason said
 * (a note, never the chat log). Only in the game; the switch itself is modern_ui_mode_set's, as before */
#include "fu_back.h"
static FuBack g_fu_back;
static int g_fu_back_then;
static int g_fu_back_key_t =
	-1; /* the Escape pressed: frames since (-1 none) */
/* the window in front: its name's hash (0 none) and fu_back.h's kind */
static uint32_t fu_back_front(int *kind)
{
	int hud = 1;
	char sn[9] = "";
	*kind = FU_BK_K_NONE;
	uint32_t h = fu_front_hash(&hud);
	if (!h || hud)
		return 0;
	uint32_t front = rd32(MGR + 0x54), layout = front ? rd32(front + 4) : 0;
	if (layout) {
		char nm[17];
		memcpy(nm, GUEST_PTR(layout + 0x46), 16), nm[16] = 0;
		snprintf(sn, sizeof sn, "%.8s",
			 !memcmp(nm, "menu    ", 8) ? nm + 8 : nm);
	}
	*kind = fu_back_kind(sn, 0);
	return h;
}
static int fu_back_ask(int then, const char *why)
{
	if (g_fu > 0 || g_fu_away || modern_pregame() || !g_fu_front_ok)
		return 0; /* (Full UI on already, before the game, the menus not found: as before) */
	int kind = 0, behind = 0;
	fu_back_front(&kind);
	if (kind == FU_BK_K_NONE)
		fu_sess_set(NULL, 0, &behind);
	if (kind == FU_BK_K_NONE && !behind && !g_fu_back.on)
		return 0; /* (no game window up: Full UI at once, as before) */
	fu_back_begin(&g_fu_back, (double)SDL_GetTicks() / 1000.0);
	g_fu_back_then = then;
	fu_log("Full UI asked (%s) with a game window in front: closing the game's windows first",
	       why);
	return 1;
}
static void fu_back_frame(int state)
{
	if (g_fu_back_key_t >= 0 &&
	    ++g_fu_back_key_t >=
		    3) /* (the press let go three frames on, as fullui_keys) */
		input_inject_key(0x01 /* DIK_ESCAPE */, 0),
			g_fu_back_key_t = -1;
	if (!g_fu_back.on)
		return;
	if (state != 2 || modern_pregame() || g_fu > 0 || touch_game_mode()) {
		fu_log("Full UI asked: the closing stopped (%s)",
		       g_fu > 0 ? "Full UI on already" :
				  "out of the game or Game mode");
		fu_back_cancel(&g_fu_back);
		return;
	}
	int kind = 0, behind = 0;
	uint32_t h = fu_back_front(&kind);
	if (kind == FU_BK_K_NONE)
		fu_sess_set(
			NULL, 0,
			&behind); /* (a window the session has had, still drawn behind the HUD's) */
	switch (fu_back_step(&g_fu_back, (double)SDL_GetTicks() / 1000.0, h,
			     kind, behind)) {
	case FU_BK_ESCAPE:
		if (g_fu_back_key_t < 0) {
			input_inject_key(0x01 /* DIK_ESCAPE */, 1),
				g_fu_back_key_t = 0;
			fu_log("Full UI asked: Back (Escape) on the game's window, press %d",
			       g_fu_back.presses);
		}
		break;
	case FU_BK_SWITCH:
		fu_log("Full UI asked: the game's windows closed (%d presses): Full UI",
		       g_fu_back.presses);
		if (g_fu_back_then == FU_BACK_TOGGLE) {
			xi_addon_watch_retry("fullui");
			modern_fullui_set(1);
		} else
			modern_ui_mode_set(
				FU_MODE_TOUCH,
				"the Full UI button, the game's windows closed first");
		break;
	case FU_BK_REFUSE: {
		const char *why = fu_back_why(g_fu_back.why);
		fu_log("Full UI asked: the game's window cannot be closed (%d presses): the Touch Controller stays - %s",
		       g_fu_back.presses, why);
#ifdef FFXI_IOS
		ios_native_note(
			why,
			"Full UI comes once the game's window is closed. The Touch Controller stays until then.");
#endif
		break;
	}
	default:
		break;
	}
}

static void fu_sess_switch(int touch)
{
	if (touch && xi_addon_stopped("fullui"))
		xi_addon_revive("fullui");
	modern_fullui_set(
		touch ? 1 :
			0); /* (never g_mode_pending: the session's pad is not saved as the player's mode) */
}
static void fu_sess_frame(int state)
{
	const int was = g_fu_sess_auto;
	if (!g_fu_sess_ready)
		fu_sess_init(&g_fu_sess, modern_fullui_transition(-1)),
			g_fu_sess_ready = 1;
	if (state != 2 || touch_game_mode() || g_fu_away || modern_pregame()) {
		if (g_fu_sess.phase != FU_SS_IDLE)
			fu_log("menu session: switch stopped (%s)",
			       state != 2 ? "out of the game" :
					    "Game mode or before the game");
		fu_sess_init(&g_fu_sess, modern_fullui_transition(-1));
		g_fu_sess_auto = 0;
		SDL_SetAtomicInt(&g_fu_k, 10000),
			SDL_SetAtomicInt(&g_strip_k, 10000),
			SDL_SetAtomicInt(&g_fu_busy, 0);
#ifdef FFXI_MOBILE
		display_fit_set_session(0);
#endif
	} else {
		char list[400];
		if (g_fu_sess_pick)
			fu_sess_pick(&g_fu_sess), g_fu_sess_pick = 0;
		int latched_open = 0;
		fu_drawn_frame();
		const uint32_t set =
			fu_sess_set(list, sizeof list, &latched_open);
		const int ph = g_fu_sess.phase,
			  menu = fu_sess_menu(latched_open),
			  held = g_fu_sess.held;
		FuSessOut o = fu_sess_step(&g_fu_sess,
					   (double)SDL_GetTicks() / 1000.0,
					   g_fu > 0 ? 0 : 1, menu, set);
		if (o.blink)
			fu_log("menu session: BLINK %d - the mode changed back within %.1f s (windows: %s; front %s)%s",
			       o.blink, FU_SS_BLINK_S, list[0] ? list : "none",
			       menu ? "the game's" : "none",
			       o.blink >= 2 ?
				       "; the mode pinned until every game window closes" :
				       "");
		if (o.to_pad)
			fu_log("menu session: the game's window in front, the Touch Controller for it (windows: %s; transition %s)",
			       list[0] ? list : "none",
			       fu_tr_name(g_fu_sess.style)),
				fu_sess_switch(0);
		if (o.guard)
			fu_log("menu session: ended by the %.0f s guard (still listed: %s)",
			       FU_SS_GUARD_S, list[0] ? list : "none");
		if (o.to_touch)
			fu_log("menu session over: Full UI again (windows: %s)",
			       list[0] ? list : "none"),
				fu_sess_switch(1);
		if (!held && g_fu_sess.held && ph != FU_SS_IDLE &&
		    g_fu_sess.phase == FU_SS_IDLE)
			fu_log("menu session: the player chose the mode, no switch until the session is over");
		g_fu_sess_auto = o.auto_pad;
		SDL_SetAtomicInt(&g_fu_k, (int)(o.fu_k * 10000.0f)),
			SDL_SetAtomicInt(&g_strip_k,
					 (int)(o.strip_k * 10000.0f));
		SDL_SetAtomicInt(&g_fu_busy, o.busy);
#ifdef FFXI_MOBILE
		display_fit_set_session(
			o.open ||
			menu); /* (one box: the strip-up box from the window's first frame to the session's end) */
#endif
	}
	if (g_fu > 0)
		return; /* (Full UI's frame lays the interface into the box itself) */
	d3d8_fullui_quads_frame(); /* (guard) Full UI off: the draws into the menus' target a frame at a time here (fullui_frame's own when on) */
	uint32_t gfx = rd32(DISP_GFX), tex = gfx ? rd32(gfx + 0x1e0) : 0;
	if (g_fu_sess_auto && tex) {
		/* the session's pad: the game's whole interface, fitted into the safe area (none of it under the clock) */
		d3d8_fullui_menu(tex, 1), d3d8_fullui_menu_clip(NULL),
			d3d8_fullui_menu_clips(NULL, 0);
		fullui_menu_box(tex);
		uint32_t mw = 0, mh = 0;
		if (d3d8_fullui_texture(&mw, &mh) && mw && mh &&
		    g_fu_sess.seen > 0)
			fullui_session_log((int)mw, (int)mh);
	} else if (was)
		d3d8_fullui_menu(0, 0),
			fullui_menu_box(
				0); /* (the player's own pad, or Full UI again: as the game lays it) */
}
/* Full UI down for the session in Touch: Touch Controller now (as before), and once, how to choose */
static void fu_mode_crash(void)
{
	if (!fu_crash_note(&g_mode_noted, FU_MODE_TOUCH) || touch_game_mode())
		return;
	fu_log("mode: Full UI down, Touch Controller (the note shown)");
	g_mode_pending = FU_MODE_PAD;
#ifdef FFXI_IOS
	ios_native_note(
		"Full UI stopped",
		"It hit a problem, so the original pad and bands are back (Touch Controller). Hold three fingers on the screen any time to choose how to play.");
#endif
}

/* once a frame (modern_frame): a fault's off and on again; the addon host's watchdog giving up on Full UI's addon */
static void fu_heal_frame(void)
{
	int r = fu_heal_tick(&g_fu_heal, g_fu, SDL_GetTicks());
	if (r < 0) {
		int left = SDL_GetAtomicInt(&g_fu_left);
		modern_fullui_set(0);
		if (r ==
		    -1) /* (hot-host) a restart, not the player's Touch Controller: no Kraken button for it */
			SDL_SetAtomicInt(&g_fu_left, left);
		if (r == -2)
			fu_mode_crash();
		xi_chat_write(
			207,
			r == -2 ?
				"[Full UI] hit a problem again and is left off (the game's own windows are back). Turn it on from the ... menu" :
				"[Full UI] hit a problem; restarting it (the game's own windows meanwhile)");
	} else if (r > 0) {
		fu_log("on again after a fault (%d this session)",
		       g_fu_heal.faults);
		modern_fullui_set(r);
	}
	if (g_fu > 0 && xi_addon_gave_up("fullui")) {
		fu_log("the watchdog left Full UI's addon down: Full UI off");
		modern_fullui_set(0);
		fu_mode_crash();
	}
}
/* (r17g-map2) the game windows Lua may open by name: those the phone's own logs show opening (2026-12-06/07), less
 * "inventor" (the Drop crash, 2026-12-08); every other name refused. After a fault: none, for the session. */
static const char *const FU_OPEN_OK[] = { "abimenu",  "configwi", "currency",
					  "equip",    "linkshel", "macro",
					  "map0",     "merit1",	  "mgcmenu",
					  "missionm", "quest00",  "region" };
static SDL_AtomicInt g_fu_open_off;
int modern_fullui_menu_allowed(const char *name)
{
	if (!fu_short_ok(name) || SDL_GetAtomicInt(&g_fu_open_off))
		return 0;
	for (size_t i = 0; i < sizeof FU_OPEN_OK / sizeof FU_OPEN_OK[0]; ++i)
		if (!strcmp(name, FU_OPEN_OK[i]))
			return 1;
	return 0;
}
/* MENU_OPEN by a layout's short name ("equip": "menu    equip   "), Full UI's menu page; 1 if it was asked.
 * Game's thread. Only names of the game's own menus (letters, digits, '_', up to 8). */
int modern_fullui_menu_open(const char *name, int own)
{
	if (g_fu <= 0 || !g_fu_lock || !fu_short_ok(name))
		return 0;
	if (!modern_fullui_menu_allowed(name)) {
		fu_log("menu open: %s refused (not one the phone has opened safely%s)",
		       name,
		       SDL_GetAtomicInt(&g_fu_open_off) ?
			       "; off after a fault" :
			       "");
		return 0;
	}
	SDL_LockMutex(g_fu_lock);
	snprintf(g_fu_open_want, sizeof g_fu_open_want, "%s", name);
	g_fu_open_own = own != 0;
	SDL_UnlockMutex(g_fu_lock);
	return 1;
}
/* (fullui-driver) a window the menu driver reached through the game's own menus, to be shown as the game's own (not
 * replaced by a page, Full UI's Back over it): bound to its instance as menu_open's own is, when it is in front within
 * 3 s. Opens nothing. The game's thread (an addon's call), as fullui_frame */
int modern_fullui_own(const char *name)
{
	if (g_fu <= 0 || !fu_short_ok(name))
		return 0;
	snprintf(g_fu_own_name, sizeof g_fu_own_name, "%s", name);
	g_fu_own_at = SDL_GetTicks(), g_fu_own_win = 0;
	fu_log("own: %s asked as the game's own (the menu driver reached it)",
	       name);
	return 1;
}
/* (fullui-driver, fallback telemetry) what the player sees of the game's own interface for the window in front now:
 * 0 none of it (a page of ours, a card, nothing open), 1 its rows lifted into Full UI's popover (the game's pictures),
 * 3 the game's own window as it is (drawn by the game: one Full UI cannot read, one asked as the game's own, or a
 * sheet's "show"). name: the window's short name ("" none) */
int modern_fullui_game_shown(char *name, size_t n)
{
	if (n)
		name[0] = 0;
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	uint32_t front = g_fu_cur_front;
	snprintf(name, n, "%s", g_fu_front_short);
	SDL_UnlockMutex(g_fu_lock);
	if (!front)
		return 0;
	if (front == g_fu_pass_win || front == g_fu_own_win)
		return 3;
	int kind = SDL_GetAtomicInt(&g_fu_shown_kind);
	if (!kind || fu_classic_hidden(kind) || kind == MODERN_FU_TALK)
		return 0;
	return kind == MODERN_FU_WHOLE ? 3 : 1;
}
/* (r17g) the queued open, from modern_frame (the host's own point of the frame, as its pages open theirs) */
static void fu_menu_open_now(void)
{
	char name[9];
	int own;
	SDL_LockMutex(g_fu_lock);
	snprintf(name, sizeof name, "%s", g_fu_open_want);
	own = g_fu_open_own;
	g_fu_open_want[0] = 0, g_fu_open_own = 0;
	SDL_UnlockMutex(g_fu_lock);
	if (!modern_fullui_menu_allowed(name))
		return;
	if (own)
		memcpy(g_fu_own_name, name, sizeof name),
			g_fu_own_at = SDL_GetTicks(), g_fu_own_win = 0;
	static uint32_t str;
	if (!str)
		str = gheap_alloc(32, 1);
	if (!str)
		return;
	char full[17];
	snprintf(full, sizeof full, "menu    %-8s", name);
	memcpy(GUEST_PTR(str), full, 16);
	wr8(str + 16, 0);
	fu_log("menu open: %s%s", name, own ? " (the game's own)" : "");
	if (fu_guarded_thiscall(MENU_OPEN, MGR, 3, (uint32_t[]){ str, 1, 0 },
				NULL)) {
		SDL_SetAtomicInt(&g_fu_open_off, 1);
		g_fu_own_name[0] = 0;
		fu_log("menu open: %s FAULTED inside the game's open: menu_open off for this session",
		       name);
	}
}

/* round 6 (Onzozo: "Don't use the crystal, make an iOS native modern style bottom"): iOS's look is Full UI's
 * default again; /fullui pad art opts into the crystal / job art. Full UI off: the art, always */
static SDL_AtomicInt g_fu_pad_art; /* (0: iOS's look, the default) */
void modern_fullui_pad_set(int ios)
{
	SDL_SetAtomicInt(&g_fu_pad_art, ios == 0);
}
int modern_fullui_pad_ios(void)
{
	return g_fu > 0 && !SDL_GetAtomicInt(&g_fu_pad_art);
}
/* Enter or Escape as the pad's Confirm / Cancel press them (the floating layout's Talk), the next frame */
/* (round 10) the game's own action menu, as the pad's Confirm opens it: not replaced by ours for 3 s */
void modern_fullui_game_menu(void)
{
	if (g_fu <= 0 || !g_fu_lock)
		return;
	SDL_SetAtomicU32(&g_fu_game_menu_at, (Uint32)SDL_GetTicks() | 1u);
	SDL_LockMutex(g_fu_lock);
	fu_key(0x1c); /* DIK_RETURN */
	SDL_UnlockMutex(g_fu_lock);
}

/* (fullui-map) the area map for the Map page, as the game's own map shows it: the client's map table (zone, floor,
 * scale, offsets; read once from the game's memory, each read checked), the zone the game is in, and for a zone of
 * several floors the floor under the player as the game's own map asks it (FU_MAP_FLOOR_FN, the raycast its arrow
 * uses), called here at the frame's safe point, twice a second at most, only while the Map page asks (xi.ui.map_image
 * in the last 2 s), only once the zone has held for 2 s (never mid zone change). Nothing is written. The picture is
 * the zone's map DAT (fu_mapidx.inc: the file; fu_mapdat.h: its check and decode). Addresses: 2026-09-03's.
 * (hardening) That floor is a raycast through the zone's collision mesh (0x10182860 into 0x1016a980; the game keeps no
 * floor of its own to read: its map and <pos> call the same function each time), so it stays a call, made only at the
 * safe point and only for a zone of several floors: its `this` and the collision it reaches checked readable first, the
 * places finite and inside the world, and the call under the crash guard (xi_guarded). A fault, or a call that
 * answers no floor the table has 10 times running, turns the lookup off for the session (g_fu_map_off): map_image
 * then answers off and the page gives way to the game's /map. One-floor zones (most) never call it. */
#define FU_MAP_PTS 24
static const struct {
	short zone, sub;
	const char *file;
} g_fu_mapidx[] = {
#include "fu_mapidx.inc"
};
static FuMapEntry g_fu_maps[FU_MAP_MAX];
static int g_fu_nmaps =
	-1; /* -1 not read yet; 0 not this build's table (no map, ever) */
static struct {
	float pos[3]; /* Ashita's X, Y (the ground) and Z (height), as the page gave them */
	Uint32 asked; /* when the page last asked (SDL ticks) */
	Uint32 every; /* (map2) the least time between looks: 500 ms, the mini map's 1000 */
	Uint32 tried; /* the last look */
	int zone, zone_at; /* the zone, and since when it held */
	int entry; /* the table's entry for here, -1 none */
	int npts; /* others the page shows (party, target): their floors, in a zone of several (-1 not known) */
	struct {
		int id, sub;
		float pos[3];
	} pts[FU_MAP_PTS];
} g_fu_where = {
	{ 0, 0, 0 }, 0, 500, 0, -1, 0, -1, 0, { { 0, 0, { 0, 0, 0 } } }
};

static void fu_map_table(void)
{
	if (g_fu_nmaps >= 0)
		return;
	int n = 0;
	uint8_t b[FU_MAP_ENTRY];
	while (FU_MAP_TABLE && n < FU_MAP_MAX &&
	       fu_rd(FU_MAP_TABLE + (uint32_t)n * FU_MAP_ENTRY, b, sizeof b) &&
	       fu_map_entry(b, &g_fu_maps[n]))
		++n;
	/* this build's table, by what it holds: hundreds of maps, East Ronfaure's one floor at scale 1 */
	int er = fu_map_find(g_fu_maps, n, 101, 0);
	g_fu_nmaps = (n >= 200 && er >= 0 && g_fu_maps[er].n == 1) ? n : 0;
	fu_log("map table: %d entries%s", n,
	       g_fu_nmaps ? "" : " - not this build's: no area maps");
}

int xi_guarded(void (*fn)(void *ctx), void *ctx); /* (addons/core.c) */
static SDL_AtomicInt
	g_fu_map_off; /* (hardening) 1: the floor lookup faulted this session; never called again */
int modern_fullui_map_off(void)
{
	return SDL_GetAtomicInt(&g_fu_map_off);
}
struct FuFloorCall {
	uint32_t self, a[3];
	int r;
};
static void fu_map_floor_call(void *p)
{
	struct FuFloorCall *c = (struct FuFloorCall *)p;
	c->r = (int)guest_thiscall(FU_MAP_FLOOR_FN, c->self, 3, c->a);
}
/* the game's floor at a place (Ashita's X, Y, Z), -1 when it cannot be asked (or the lookup is off) */
static int fu_map_floor_at(const float pos[3])
{
	if (SDL_GetAtomicInt(&g_fu_map_off))
		return -1;
	for (int i = 0; i < 3; ++i)
		if (!isfinite(pos[i]) ||
		    fabsf(pos[i]) >
			    20000.0f) /* (the world's places are within a few thousand) */
			return -1;
	uint32_t self = 0, probe = 0;
	uint8_t col[8];
	/* the object, its vtable, and the collision it rays through (this + 0x178 .. its last hit at + 0x34154) readable */
	if (!FU_MAP_FLOOR_FN || !FU_MAP_FLOOR_THIS ||
	    !fu_rd(FU_MAP_FLOOR_THIS, &self, 4) || !self ||
	    !fu_rd(self, &probe, 4) || !probe ||
	    !fu_rd(self + 0x178, col, sizeof col) ||
	    !fu_rd(self + 0x178 + 0x34154, &probe, 4))
		return -1;
	struct FuFloorCall c = { self, { 0, 0, 0 }, -1 };
	float g[3] = { pos[0], pos[2],
		       pos[1] }; /* the game's order: x, height, y */
	memcpy(c.a, g, sizeof c.a);
	if (xi_guarded(fu_map_floor_call, &c)) {
		SDL_SetAtomicInt(&g_fu_map_off, 1);
		fu_log("map: the floor lookup faulted: off for this session (the Map button opens the game's map)");
		return -1;
	}
	return c.r;
}

/* the frame's look (modern_frame, Full UI on) */
static void fu_map_frame(void)
{
	if (!g_fu_lock || SDL_GetAtomicInt(&g_fu_map_off))
		return;
	Uint32 now = (Uint32)SDL_GetTicks();
	SDL_LockMutex(g_fu_lock);
	int want = g_fu_where.asked && now - g_fu_where.asked < 2000 &&
		   now - g_fu_where.tried >=
			   (g_fu_where.every < 500 ? 500 : g_fu_where.every);
	float pos[3] = { g_fu_where.pos[0], g_fu_where.pos[1],
			 g_fu_where.pos[2] };
	if (want)
		g_fu_where.tried = now;
	SDL_UnlockMutex(g_fu_lock);
	if (!want)
		return;
	fu_map_table();
	int entry = -1, zone = -1;
	uint32_t zp = 0;
	int32_t z = -1;
	if (g_fu_nmaps > 0 && fu_rd(FU_MAP_ZONE_PTR, &zp, 4) && zp &&
	    fu_rd(zp + FU_MAP_ZONE_OFS, &z, 4) && z > 0 && z < 1024)
		zone = z;
	SDL_LockMutex(g_fu_lock);
	if (zone != g_fu_where.zone)
		g_fu_where.zone = zone, g_fu_where.zone_at = (int)now;
	int held = zone > 0 && now - (Uint32)g_fu_where.zone_at >= 2000;
	SDL_UnlockMutex(g_fu_lock);
	if (zone > 0) {
		int floors = fu_map_floors(g_fu_maps, g_fu_nmaps, zone);
		if (floors == 1)
			for (int i = 0; i < g_fu_nmaps; ++i)
				if (g_fu_maps[i].zone == zone)
					entry = i;
		int sub = floors > 1 && held ? fu_map_floor_at(pos) : -1;
		static int
			odd; /* answers that are no floor at all (not 0..99) in a row: the call is not what it was */
		if (floors > 1 && held && !SDL_GetAtomicInt(&g_fu_map_off)) {
			odd = (sub < -1 || sub >= 100) ? odd + 1 : 0;
			if (odd >= 10) {
				SDL_SetAtomicInt(&g_fu_map_off, 1);
				fu_log("map: the floor lookup answered %d ten times: off for this session",
				       sub);
			}
		}
		if (sub >= 100 || sub < -1)
			sub = -1;
		if (sub >= 0) {
			entry = fu_map_find(g_fu_maps, g_fu_nmaps, zone, sub);
			if (entry < 0)
				entry = fu_map_find(
					g_fu_maps, g_fu_nmaps, zone,
					0); /* as the game: floor 0 when there is no such floor */
		}
		/* the others' floors: as the game would draw them, each on its own floor (only a zone of several floors) */
		SDL_LockMutex(g_fu_lock);
		int np = g_fu_where.npts;
		float pp[FU_MAP_PTS][3];
		for (int i = 0; i < np; ++i)
			memcpy(pp[i], g_fu_where.pts[i].pos, sizeof pp[i]);
		SDL_UnlockMutex(g_fu_lock);
		int ps[FU_MAP_PTS];
		for (int i = 0; i < np; ++i) {
			int f = floors > 1 && held && entry >= 0 ?
					fu_map_floor_at(pp[i]) :
					-1;
			if (f >= 100)
				f = -1;
			if (f >= 0 &&
			    fu_map_find(g_fu_maps, g_fu_nmaps, zone, f) < 0)
				f = 0;
			ps[i] = f;
		}
		SDL_LockMutex(g_fu_lock);
		for (int i = 0; i < np && i < g_fu_where.npts; ++i)
			g_fu_where.pts[i].sub = ps[i];
		SDL_UnlockMutex(g_fu_lock);
	}
	SDL_LockMutex(g_fu_lock);
	g_fu_where.entry = entry;
	SDL_UnlockMutex(g_fu_lock);
}

/* the page's ask: where the player stands (Ashita's X, Y, Z); the answer comes at the next looks */
void modern_fullui_map_ask(float x, float y, float z, int n, const int *ids,
			   const float *pts, int every_ms)
{
	if (!g_fu_lock)
		return;
	SDL_LockMutex(g_fu_lock);
	g_fu_where.every = every_ms >= 1000 ? 1000 : 500;
	g_fu_where.pos[0] = x, g_fu_where.pos[1] = y, g_fu_where.pos[2] = z;
	g_fu_where.asked = (Uint32)SDL_GetTicks() | 1u;
	n = n < 0 ? 0 : n > FU_MAP_PTS ? FU_MAP_PTS : n;
	for (int i = 0; i < n; ++i) {
		if (g_fu_where.pts[i].id != ids[i] || i >= g_fu_where.npts)
			g_fu_where.pts[i].sub =
				-1; /* (another one here now: not known until the next look) */
		g_fu_where.pts[i].id = ids[i];
		memcpy(g_fu_where.pts[i].pos, pts + 3 * i,
		       sizeof g_fu_where.pts[i].pos);
	}
	g_fu_where.npts = n;
	SDL_UnlockMutex(g_fu_lock);
}
/* an other's floor as last looked (-1 not known; always -1 in a zone of one floor, where the page needs none) */
int modern_fullui_map_floor_of(int id)
{
	int f = -1;
	if (!g_fu_lock)
		return -1;
	SDL_LockMutex(g_fu_lock);
	for (int i = 0; i < g_fu_where.npts; ++i)
		if (g_fu_where.pts[i].id == id)
			f = g_fu_where.pts[i].sub;
	SDL_UnlockMutex(g_fu_lock);
	return f;
}

/* where the player is, on the map table: 1 and the entry and the zone's floors, else 0 (no table, no map here, not
 * known yet) */
int modern_fullui_map_where(FuMapEntry *e, int *floors)
{
	if (!g_fu_lock || g_fu_nmaps <= 0)
		return 0;
	SDL_LockMutex(g_fu_lock);
	int i = g_fu_where.entry;
	SDL_UnlockMutex(g_fu_lock);
	if (i < 0 || i >= g_fu_nmaps)
		return 0;
	*e = g_fu_maps[i];
	*floors = fu_map_floors(g_fu_maps, g_fu_nmaps, e->zone);
	return 1;
}

/* a floor's picture: 512 x 512 RGBA in rgba (512 * 512 * 4) from its map DAT, checked by the name it carries; 1 if
 * done */
int modern_fullui_map_pixels(int zone, int sub, uint8_t *rgba)
{
	const char *file = NULL;
	for (size_t i = 0; i < sizeof g_fu_mapidx / sizeof g_fu_mapidx[0]; ++i)
		if (g_fu_mapidx[i].zone == zone && g_fu_mapidx[i].sub == sub)
			file = g_fu_mapidx[i].file;
	if (!file) {
		fu_log("map %d/%d: no picture in the index", zone, sub);
		return 0;
	}
	char guest[1200], path[1200];
	snprintf(guest, sizeof guest, "%s\\%s", g_game, file);
	if (!vfs_overlay_path(guest, path, sizeof path) &&
	    !vfs_host_path(guest, path, sizeof path))
		return 0;
	size_t got = 0;
	uint8_t *d = plat_read_file(path, &got);
	const char *why = "unreadable";
	int ok = d && fu_mapdat_decode(d, got, zone, sub, rgba, &why);
	free(d);
	fu_log("map %d/%d: %s %s", zone, sub, file, ok ? "loaded" : why);
	return ok;
}

/* (r17f) the window in front's items (its generic list): fn per item, in the window's order; returns how many */
int modern_fullui_items(void (*fn)(void *ctx, int item, const char *cap,
				   const int rect[4], int cursor,
				   const char *help, int on),
			void *ctx, char *name, size_t ncap, int *kind,
			int *pager, char *q, size_t qcap)
{
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	snprintf(name, ncap, "%s", g_fu_list.name);
	snprintf(q, qcap, "%s", g_fu_list.q);
	*kind = g_fu_list.kind, *pager = g_fu_list.pager;
	int n = g_fu_list.n;
	for (int i = 0; i < n; ++i)
		fn(ctx, g_fu_list.item[i], g_fu_list.cap[i], g_fu_list.rect[i],
		   g_fu_list.item[i] == g_fu_list.cursor, g_fu_list.help[i],
		   g_fu_list.on[i]);
	SDL_UnlockMutex(g_fu_lock);
	return n;
}
/* (fullui-model) xi.ui.model(): 1 the window in front, 2 no window, 0 Full UI off; item(ctx, ...) per item (text
 * "" unread), word(ctx, ...) per other line of its words */
int modern_fullui_model(void *ctx, char *name, size_t ncap, int *n, int *cursor,
			void (*item)(void *ctx, int it, const int rect[4],
				     const char *text, int src,
				     const char *drawn, int grey, int cursor),
			void (*word)(void *ctx, int x, int y, const char *s,
				     uint32_t colour))
{
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	int ok = g_fu_model.ok ? 1 : 2;
	if (ok == 1) {
		snprintf(name, ncap, "%s", g_fu_model.name);
		*n = g_fu_model.n, *cursor = g_fu_model.cursor;
		for (int i = 0; i < g_fu_model.n; ++i)
			item(ctx, g_fu_model.item[i], g_fu_model.rect[i],
			     g_fu_model.text[i], g_fu_model.src[i],
			     g_fu_model.drawn[i], g_fu_model.grey[i],
			     g_fu_model.item[i] == g_fu_model.cursor);
		for (int i = 0; i < g_fu_model.nt; ++i)
			word(ctx, g_fu_model.tx[i], g_fu_model.ty[i],
			     g_fu_model.ts[i], g_fu_model.tcol[i]);
	}
	SDL_UnlockMutex(g_fu_lock);
	return ok;
}
void modern_fullui_model_record(int on)
{
	SDL_SetAtomicInt(&g_fu_model_rec, on ? 1 : 0);
}
/* (r17f2) the window in front is the game's own (no row named): Full UI shows no sheet for it */
int modern_fullui_game_draws(void)
{
	return g_fu > 0 && g_fu_pass_win != 0;
}
const char *modern_fullui_handback(void)
{
	return g_fu > 0 && g_fu_pass_win && g_fu_pass_win == unread_win ?
		       g_fu_list.handback :
		       "";
} /* (r17n) */
/* (r17f) choose an item of the window in front, as a tap on its tile does (the cursor to it, then Enter) */
const char *modern_fullui_pick(int item, const char *short_name)
{
	if (g_fu <= 0 || !g_fu_lock)
		return "Full UI is off";
	SDL_LockMutex(g_fu_lock);
	const char *why = g_fu_cur_front ?
				  fu_pick_check(g_fu_list.name, g_fu_list.item,
						g_fu_list.n, item, short_name) :
				  "no game window in front";
	if (!why) /* (r17g) bound to the window in front now: carried out only while it still is */
		g_fu_s.tap = 1, g_fu_s.titem = item, g_fu_s.tonly = 0,
		g_fu_s.tfront = g_fu_cur_front;
	SDL_UnlockMutex(g_fu_lock);
	if (why)
		fu_log("pick: item %d%s%s refused: %s", item,
		       short_name ? " of " : "", short_name ? short_name : "",
		       why);
	return why;
}
/* (r17g, Onzozo: the choice menus need the d-pad) a tap on a row of a game window shown as it is: only while the window in
 * front is still the one named (its short name now, its instance when done); cursor_only: the cursor to the row, no
 * Enter. 0: refused (another window in front, Full UI off) */
int modern_fullui_row_tap(const char *short_name, int item, int cursor_only)
{
	if (g_fu <= 0 || !g_fu_lock || item <= 0 || !short_name)
		return 0;
	SDL_LockMutex(g_fu_lock);
	int ok = g_fu_cur_front != 0 &&
		 !fu_pick_check(g_fu_list.name, g_fu_list.item, g_fu_list.n,
				item, short_name);
	if (ok)
		g_fu_s.tap = 1, g_fu_s.titem = item,
		g_fu_s.tonly = cursor_only != 0, g_fu_s.tfront = g_fu_cur_front;
	SDL_UnlockMutex(g_fu_lock);
	return ok;
}
/* (r17g) where the menus' target is on the picture: m = x0 y0 x1 y1 (fractions of the picture) u0 v0 u1 v1 (of the target),
 * *mw x *mh the target's pixels (xi.ui.items' rects are in them); 1 seen, 0 assumed (the whole target over the whole picture) */
int modern_fullui_menu_map(float m[8], int *mw, int *mh)
{
	uint32_t w = 0, h = 0;
	d3d8_fullui_texture(&w, &h);
	*mw = (int)w, *mh = (int)h;
	if (d3d8_fullui_composite(m))
		return 1;
	m[0] = m[1] = m[4] = m[5] = 0.0f, m[2] = m[3] = m[6] = m[7] = 1.0f;
	return 0;
}
void modern_fullui_press(int dik)
{
	/* (r17f: the arrows too - a number's step, a list's page) */
	if (g_fu <= 0 || !g_fu_lock ||
	    (dik != 0x1c && dik != 0x01 && dik != 0xc8 && dik != 0xd0 &&
	     dik != 0xcb && dik != 0xcd))
		return;
	SDL_LockMutex(g_fu_lock);
	fu_key((uint8_t)dik);
	SDL_UnlockMutex(g_fu_lock);
}
int modern_fullui_need_n(void)
{
	return g_fu > 0 ? SDL_GetAtomicInt(&g_fu_need_n) : 0;
}
int modern_fullui_need_w(void)
{
	return g_fu > 0 ? SDL_GetAtomicInt(&g_fu_need_w) : 0;
}
void modern_fullui_layout_set(int floating)
{
	SDL_SetAtomicInt(&g_fu_band_layout, !floating);
}
int modern_fullui_floating(void)
{
	return g_fu > 0 && !SDL_GetAtomicInt(&g_fu_band_layout);
}
/* (round 8) the floating popover's left and top, points (0, 0 none): the inner screen keeps its party stack beside it */
void modern_fullui_pop_xy(float *x, float *y)
{
	SDL_LockMutex(g_fu_lock);
	float sc = g_fu_s.scale > 0.0f ? g_fu_s.scale : 1.0f;
	int on = g_fu > 0 && g_fu_s.shown && SDL_GetAtomicInt(&g_fu_floating);
	*x = on ? (float)g_fu_s.bx / sc : 0.0f,
	*y = on ? (float)g_fu_s.by / sc : 0.0f;
	SDL_UnlockMutex(g_fu_lock);
}
/* (round 9) the window in front's short name ("" none) and, once, the page of ours that replaced it */
void modern_fullui_front(char *name, size_t ncap, char *page, size_t pcap)
{
	SDL_LockMutex(g_fu_lock);
	snprintf(name, ncap, "%s", g_fu > 0 ? g_fu_front_short : "");
	snprintf(page, pcap, "%s", g_fu > 0 ? g_fu_replace_page : "");
	g_fu_replace_page[0] = 0;
	SDL_UnlockMutex(g_fu_lock);
}
int modern_fullui_shown_kind(void)
{
	return g_fu > 0 ? SDL_GetAtomicInt(&g_fu_shown_kind) : 0;
}

/* (auto-login, host/autologin.c) the manager's window in front whatever Full UI's state, on the game's
 * thread: its layout's name (16 characters and a 0, "menu    dbnamese"), its cursor's item and its item
 * count; 0 for none, or when this build's getter is not the one known (fullui_check) */
int modern_front_window(char name[17], int *cursor, int *count)
{
	if (!FFXI_MODERN)
		return 0;
	if (!g_fu_checked)
		fullui_check();
	uint32_t w = g_fu_front_ok ? rd32(MGR + 0x54) : 0;
	uint32_t layout = w ? rd32(w + 4) : 0;
	if (!layout)
		return 0;
	memcpy(name, GUEST_PTR(layout + 0x46), 16);
	name[16] = 0;
	*cursor = (int16_t)rd16(w + 0x4c);
	*count = (int16_t)rd16(w + 0x58);
	return 1;
}

/* the window in front's cursor to item (1..its count), as a tap's (WINDOW_CURSOR); 1 if it is there */
int modern_front_cursor(int item)
{
	uint32_t w = FFXI_MODERN && g_fu_front_ok ? rd32(MGR + 0x54) : 0;
	if (!w || !rd32(w + 4) || item < 1 || item > (int16_t)rd16(w + 0x58))
		return 0;
	if ((int16_t)rd16(w + 0x4c) != item)
		fu_tc("modern_front_cursor", WINDOW_CURSOR, w, 2,
		      (uint32_t[]){ (uint32_t)item, 1 });
	return (int16_t)rd16(w + 0x4c) == item;
}
int modern_fullui_need_kind(void)
{
	return g_fu > 0 ? SDL_GetAtomicInt(&g_fu_need_kind) : 0;
}
void modern_fullui_float(int on)
{
	SDL_SetAtomicInt(&g_fu_floating, on != 0);
}
int modern_fullui_need(void)
{
	return g_fu > 0 ? SDL_GetAtomicInt(&g_fu_need) : 0;
}

/* the band's height at most (touch.c, points: to the picture's strip left above it) */
void modern_fullui_room(float pt)
{
	if (g_fu <= 0 || !g_fu_lock)
		return;
	SDL_LockMutex(g_fu_lock);
	g_fu_s.room = pt > 0.0f ? pt : 0.0f;
	SDL_UnlockMutex(g_fu_lock);
}

/* the talk card's height its text needs (gui.cpp, points, under the strip) */
void modern_fullui_talk_h(float pt)
{
	if (g_fu <= 0 || !g_fu_lock)
		return;
	SDL_LockMutex(g_fu_lock);
	g_fu_s.talk_h = pt > 0.0f ? pt : 0.0f;
	SDL_UnlockMutex(g_fu_lock);
}

void modern_fullui_top(float pt)
{
	if (g_fu <= 0 || !g_fu_lock)
		return;
	SDL_LockMutex(g_fu_lock);
	g_fu_s.top = pt > 0.0f ? pt : 0.0f;
	SDL_UnlockMutex(g_fu_lock);
}

int modern_fullui_showing(void)
{
	return g_fu > 0 && g_fu_s.v.kind != 0;
}

int modern_fullui_view(ModernFuView *v)
{
	if (g_fu <= 0 || !g_fu_lock)
		return 0;
	SDL_LockMutex(g_fu_lock);
	*v = g_fu_s.v;
	SDL_UnlockMutex(g_fu_lock);
	if (fu_classic_hidden(
		    v->kind)) /* (round 10) Full UI's classic-view sheet in its place: nothing to draw */
		v->kind = 0;
	return v->kind;
}

static int fu_in(const float *r, float x, float y)
{
	return r[2] > 0.0f && x >= r[0] && y >= r[1] && x < r[0] + r[2] &&
	       y < r[1] + r[3];
}

/* a finger (or the mouse) on the band, in its surface's pixels: kind 1 down, 0 moved, 2 up. 1 when it is
 * Full UI's: down while something is shown over the band, and that finger's moves and lift after. A
 * tap: a tile its item (cursor, Enter), a button its key, the talk window Enter, the whole window where it
 * landed; a drag up or down: Down or Up a tile's height at a time; a swipe across: Left or Right. */
int modern_fullui_touch(int kind, float px, float py)
{
	if (modern_fullui() <= 0)
		return 0;
	int mine = 0;
	SDL_LockMutex(g_fu_lock);
	ModernFuView *v = &g_fu_s.v;
	float sc = g_fu_s.scale > 0.0f ? g_fu_s.scale : 1.0f;
	float x = (px - (float)g_fu_s.bx) / sc,
	      y = (py - (float)g_fu_s.by) / sc; /* the band's points */
	if (kind == 1) {
		if (v->kind && !fu_classic_hidden(v->kind) && x >= 0.0f &&
		    y >= v->top && x < v->w && y < v->h)
			g_fu_s.down = 1, g_fu_s.moved = 0, g_fu_s.x0 = x,
			g_fu_s.y0 = g_fu_s.last_y = y, mine = 1;
	} else if (g_fu_s.down) {
		mine = 1;
		float step = g_fu_s.step > 8.0f ? g_fu_s.step : 40.0f;
		int lifted = px < -1e8f; /* (-1e9: let go elsewhere, no tap) */
		if (!lifted && (fabsf(x - g_fu_s.x0) > 10.0f ||
				fabsf(y - g_fu_s.y0) > 10.0f))
			g_fu_s.moved = 1;
		int across = fabsf(x - g_fu_s.x0) > 1.5f * fabsf(y - g_fu_s.y0);
		/* a drag up or down (talk: none): the list follows the finger - up, the cursor down a row; down, up */
		while (!lifted && v->kind != MODERN_FU_TALK && g_fu_s.moved &&
		       !across && y - g_fu_s.last_y <= -step)
			fu_key(0xd0 /* DIK_DOWN */), g_fu_s.last_y -= step;
		while (!lifted && v->kind != MODERN_FU_TALK && g_fu_s.moved &&
		       !across && y - g_fu_s.last_y >= step)
			fu_key(0xc8 /* DIK_UP */), g_fu_s.last_y += step;
		if (kind == 2) {
			g_fu_s.down = 0;
			float dx = x - g_fu_s.x0;
			if (!lifted && g_fu_s.moved && across &&
			    fabsf(dx) > 40.0f && v->kind != MODERN_FU_TALK)
				fu_key(dx > 0 ?
					       0xcd /* DIK_RIGHT */ :
					       0xcb /* DIK_LEFT */); /* a page, a tab, a number's step */
			else if (!lifted && !g_fu_s.moved) {
				float tx = g_fu_s.x0, ty = g_fu_s.y0;
				int done = 0;
				for (int b = 0; b < v->nbtn && !done; ++b)
					if (fu_in(v->btn[b], tx, ty))
						fu_key((uint8_t)v->btn_key[b]),
							done = 1;
				for (int i = 0; i < v->n && !done; ++i)
					if (fu_in(v->tile[i], tx, ty))
						g_fu_s.tap = 1,
						g_fu_s.titem = g_fu_s.item[i],
						done = 1;
				if (!done && v->kind == MODERN_FU_TALK) {
					if (!g_fu_talk_held) /* (fixes 12-11) held between pages: no window to answer (Enter would talk again) */
						fu_key(0x1c /* DIK_RETURN: the next line */);
					done = 1;
				}
				if (!done && v->kind == MODERN_FU_WHOLE &&
				    fu_in(v->win, tx, ty)) {
					const float *r = v->win;
					const int *c = g_fu_s.crop;
					float u = (tx - r[0]) / r[2],
					      w = (ty - r[1]) / r[3];
					g_fu_s.tx =
						c[0] +
						(int)(u * (float)(c[2] - c[0])),
					g_fu_s.ty =
						c[1] +
						(int)(w * (float)(c[3] - c[1]));
					g_fu_s.tap = 1, g_fu_s.titem = 0;
				}
			}
		}
	}
	SDL_UnlockMutex(g_fu_lock);
	return mine;
}

/* Back (Escape, the game's cancel) */
void modern_fullui_back(void)
{
	if (modern_fullui() <= 0)
		return;
	SDL_LockMutex(g_fu_lock);
	fu_key(0x01 /* DIK_ESCAPE */);
	SDL_UnlockMutex(g_fu_lock);
	fu_log("Back");
}

/* the manager's open windows in its list's order (which is in front: MGR +0x54, flagged) */
int modern_fullui_windows(void (*fn)(void *ctx, const char *name,
				     const int rect[4], int front),
			  void *ctx)
{
	if (modern_fullui() <= 0 || !FFXI_MODERN)
		return 0;
	uint32_t front = g_fu_front_ok ? rd32(MGR + 0x54) : 0;
	int n = 0, k = 0;
	for (uint32_t node = rd32(MGR); node && k < 512;
	     node = rd32(node), ++k) {
		uint32_t w = rd32(node + 0x10), layout = w ? rd32(w + 4) : 0;
		if (!w || rd8(node + 0x14) || !layout)
			continue;
		char name[17];
		memcpy(name, GUEST_PTR(layout + 0x46), 16);
		name[16] = 0;
		int r[4];
		for (int i = 0; i < 4; ++i)
			r[i] = (int16_t)rd16(w + 0x3a + 2 * i);
		fn(ctx, name, r, w == front);
		n++;
	}
	return n;
}

float modern_addon_scale(void)
{
	return g_addon_px < 0.5f ? 0.5f : g_addon_px > 4.0f ? 4.0f : g_addon_px;
}

void modern_menu_size(int *w, int *h)
{
	*w = g_menu_w, *h = g_menu_h;
}

void modern_window_size(int w, int h, int menu_w, int menu_h)
{
	w &= ~1, h &= ~1;
	if (w < 320 || h < 240 ||
	    (w == g_win_w && h == g_win_h && menu_w == g_menu_w &&
	     menu_h == g_menu_h))
		return;
	g_win_w = w, g_win_h = h;
	if (menu_w > 0 && menu_h > 0)
		menu_size(menu_w, menu_h, 1.0f, &g_menu_w,
			  &g_menu_h); /* in the interface's shape */
	else {
		float scale = g_scale.n ? g_scale.v[list_at(&g_scale)] : 1.0f;
		menu_size(w, h, scale, &g_menu_w, &g_menu_h);
	}
	g_display_live = 1; /* display_apply, after this frame's Present */
}

/*
 * Applies the window's mode and size between frames (after Present): the window
 * (user32), the back buffer (d3d8), then the game's own copies. Those are the
 * registry values it read at start, its graphics object's and first viewport
 * (made once at start), its scene's, and its device's present parameters.
 * Without a menu target (menus at the back buffer's size) the menus' size
 * follows. What the size decides at start (the menu target's size) stays until
 * the game restarts.
 */
static void display_apply(void)
{
	frametrace_presented(); /* the one hook after each present */
	uint32_t hwnd = g_display_live ? d3d8_window() : 0;
	if (!hwnd) /* nothing changed, or no device yet: kept for when there is one */
		return;
	g_display_live = 0;
	if (!FFXI_MODERN)
		return;
	int w = g_win_w, h = g_win_h, mw = g_menu_w, mh = g_menu_h;
	if (g_now_w) /* the size the window has already: the game drawn at it, the menus at the scale chosen */
	{
		w = g_now_w, h = g_now_h;
		menu_size(w, h, scale_now(), &mw, &mh);
	} else
		user32_set_window(hwnd, g_mode, w, h);
	if (!d3d8_resize((uint32_t)w, (uint32_t)h))
		return;
	wr32(DISP_WIN_W, (uint32_t)w), wr32(DISP_WIN_H, (uint32_t)h),
		wr32(DISP_MODE, (uint32_t)g_mode);
	uint32_t gfx = rd32(DISP_GFX), scene = rd32(DISP_SCENE),
		 dev = rd32(DISP_DEVICE);
	if (gfx) {
		wr32(gfx + 0x15c, (uint32_t)w), wr32(gfx + 0x160, (uint32_t)h);
		if (!rd8(gfx + 0x158))
			guest_thiscall(DISP_VIEWPORT, gfx, 0, NULL);
		else
			wr32(gfx + 0xa0, (uint32_t)w),
				wr32(gfx + 0xa4,
				     (uint32_t)
					     h); /* the screen's, under the others */
	}
	if (scene)
		wr16(scene + 0x10, (uint16_t)w),
			wr16(scene + 0x12, (uint16_t)h);
	if (dev)
		wr32(dev + 0xc, (uint32_t)w), wr32(dev + 0x10, (uint32_t)h),
			wr32(dev + 0x28, g_mode != 0);
	menu_apply(mw, mh);
	fprintf(stderr, "[modern] display now: mode %d, %dx%d, menus %dx%d%s\n",
		g_mode, w, h, mw, mh,
		g_now_w ? " (the window's size as the compositor keeps it)" :
			  "");
}

/*
 * user32_resize_hook: the compositor chose a size other than ours. Draw the
 * game at it from the next frame instead of stretching its picture.
 */
static void window_resized(uint32_t hwnd, int w, int h)
{
	uint32_t dev = d3d8_window();
	if (!dev ||
	    hwnd == dev) /* before the device: its window, made at the size the compositor keeps */
		g_now_w = w, g_now_h = h, g_display_live = 1;
}

/*
 * The game's own character shadows, Config > Shadows (option 58: 0 Normal, the
 * blob under each character; 1 Off; 2 High). Held at Off while the sun's
 * shadows are on and characters cast them. gameshadows decides the projected
 * one draw by draw (d3d8.c game_shadow_hidden): 0 auto, 1 always the game's, 2
 * never. Restored after two seconds without them (night, a Mog House, effects
 * off), so it doesn't flip every frame. The player's value is kept in
 * modern.cfg while held, because the game saves Off into cnf.dat at logout and
 * loads it with the character.
 */
static void game_shadows_follow(void)
{
	enum { SHADOWS = 58, OFF = 1 };
	static int idle;
	float mode = gfx_fx_get("gameshadows");
	int off = mode == 2.0f || (mode != 1.0f && gfx_sun_shadows_on());
	idle = off ? 0 : idle + 1;
	if (!off && (g_own_shadows < 0 || idle < 4))
		return;
	int cur = (int)guest_call(CONFIG_GET, 1, (uint32_t[]){ SHADOWS });
	if (cur < 0 || cur > 2) /* not yet: no config */
		return;
	int own = g_own_shadows;
	if (off && cur != OFF) {
		guest_call(CONFIG_SET, 2, (uint32_t[]){ SHADOWS, OFF });
		own = cur;
	} else if (!off) {
		if (cur == OFF)
			guest_call(CONFIG_SET, 2,
				   (uint32_t[]){ SHADOWS,
						 (uint32_t)g_own_shadows });
		own = -1;
	}
	if (own != g_own_shadows) {
		fprintf(stderr, "[modern] the game's shadows: %s\n",
			own >= 0 ? "off while the sun's are drawn" :
				   "the player's again");
		g_own_shadows = own, g_host_touched = 1;
		save();
	}
}

int modern_shadows(void)
{
	if (!FFXI_MODERN)
		return -1;
	if (g_own_shadows >= 0)
		return g_own_shadows;
	return (int)guest_call(CONFIG_GET, 1, (uint32_t[]){ 58 });
}

/* While held, the value waits here for game_shadows_follow to put back. */
void modern_set_shadows(int v)
{
	if (!FFXI_MODERN || v < 0 || v > 2)
		return;
	if (g_own_shadows >= 0) {
		if (v != g_own_shadows) {
			g_own_shadows = v;
			g_host_touched = 1;
			save();
		}
		return;
	}
	guest_call(CONFIG_SET, 2, (uint32_t[]){ 58, (uint32_t)v });
}

/*
 * The volumes shared with the launcher. The game keeps them per character in
 * cnf.dat and loads that file at login and at each zone change, without going
 * through CONFIG_SET. The Config menu's sliders do go through it, so the wrap
 * tells a player's change from a load: a change becomes modern.cfg's, and a
 * load is set back to modern.cfg's. The launcher writes the file while the
 * game runs, so it is read again when it changes.
 */
enum { VOLUME_IDS = 9 }; /* 9 sound effects, 10 music */
static const char *const VOLUME_KEYS[2] = { "effects_volume", "music_volume" };

static void volume_read(const char *path)
{
	char buf[64];

	for (int k = 0; k < 2; ++k) {
		long v = -1;

		if (cfg_value(path, VOLUME_KEYS[k], buf, sizeof(buf)))
			v = strtol(buf, NULL, 10);
		g_volume[k] = v >= 0 && v <= 100 ? (int)v : -1;
	}
}

#ifdef FFXI_WRAP_CONFIG_SET
static int g_volume_setting, g_volume_changed;
static SDL_Time g_volume_mtime;

static SDL_Time volume_file_time(const char *path)
{
	SDL_PathInfo info;

	return SDL_GetPathInfo(path, &info) ? info.modify_time : 0;
}

static void volume_wrap(Guest *g)
{
	uint32_t id = rt_arg(g, 0);
	int k = (int)id - VOLUME_IDS;

	RT_NEXT(config_set, volume_wrap, g);
	if (g_volume_setting || k < 0 || k > 1)
		return;

	uint32_t eax = g->eax;
	int v = (int)guest_call(CONFIG_GET, 1, (uint32_t[]){ id });

	g->eax = eax;
	if (v >= 0 && v <= 100 && v != g_volume[k]) {
		g_volume[k] = v;
		g_volume_changed = 1;
	}
}

static void volume_follow(void)
{
	char path[1100];
	uint8_t b[8];
	uint64_t when;

	join(g_data_dir, "modern.cfg", path, sizeof(path));
	if (g_volume_changed) {
		g_volume_changed = 0;
		g_host_touched = 1;
		save();
		g_volume_mtime = volume_file_time(path);
		fprintf(stderr,
			"[modern] volumes from the game's Config: effects %d, music %d\n",
			g_volume[0], g_volume[1]);
	}

	SDL_Time t = volume_file_time(path);

	if (t != g_volume_mtime) {
		g_volume_mtime = t;
		volume_read(path);
	}
	/* Not in the world yet: the lobby has its own volume. */
	if (xi_packet_last(0, 0x00A, b, sizeof(b), &when) < 8)
		return;
	for (int k = 0; k < 2; ++k) {
		uint32_t id = (uint32_t)(VOLUME_IDS + k);
		int cur = (int)guest_call(CONFIG_GET, 1, (uint32_t[]){ id });

		if (g_volume[k] < 0 || cur < 0 || cur > 100 ||
		    cur == g_volume[k])
			continue;
		g_volume_setting = 1;
		guest_call(CONFIG_SET, 2,
			   (uint32_t[]){ id, (uint32_t)g_volume[k] });
		g_volume_setting = 0;
		fprintf(stderr, "[modern] %s: %d -> %d (modern.cfg)\n",
			VOLUME_KEYS[k], cur, g_volume[k]);
	}
}
#endif

#ifdef FFXI_WII
/*
 * The PS2 client's limits (FFXI_PS2, on by default on the Wii): host64.c's
 * Data heap at the PS2's size, and the Config profile below.
 */
int xi_ps2_limits(void)
{
	static int on = -1;

	if (on < 0) {
		const char *e = getenv("FFXI_PS2");

		on = !e || !*e || strcmp(e, "0") != 0;
	}
	return on;
}

int xi_chars_cap_mode(void)
{
	static int mode = -1;

	if (mode < 0) {
#if defined(FFXI_HOOK_CHARS_CAP) && defined(FFXI_CHARS_DRAWN)
		const char *e = getenv("FFXI_WII_CHARCAP");

		mode = e && *e ? atoi(e) : xi_ps2_limits();
		if (mode < 0 || mode > 2)
			mode = 0;
#else
		mode = 0;
#endif
	}
	return mode;
}

/*
 * The Config profile: settings for a machine as small as the PS2, set as the
 * Config menu would after each zone-in and held for
 * FFXI_PS2_HOLD_SECS (120). The character's cnf.dat is read after the
 * defaults, so a value set in the lobby would not last. With FFXI_PS2 on:
 *   60 = 25   characters drawn, only with the character cap off
 *             (FFXI_WII_CHARCAP=0); with it on, host64.c's chars_cap sets
 *             the cap every frame and the profile leaves 60 alone
 *   62 = 10   draw distance: 0.7 of the zone's, and half of that in zones
 *             with a range over 500
 *   63 = 1    footstep effects off
 *   200 = 0   the blur effect off (a full-screen pass)
 * The PS2 itself drew more: 62 = 25 its whole zone, 63 = 0 its footsteps and
 * 58 = 2 a projected shadow for each character, with 64 = 3.
 * FFXI_PS2_<id>=<v> sets another value, FFXI_PS2_<id>=- leaves one alone.
 * The game saves its values into cnf.dat at logout, so the character's own
 * values are kept in <data dir>/ps2-<character id>.cfg the first time one is
 * changed, and put back once the profile no longer sets that id.
 */
enum {
	PS2_IDS = 300,
};
static short g_ps2_want[PS2_IDS], g_ps2_own[PS2_IDS]; /* -1 none */
static unsigned char g_ps2_tries[PS2_IDS];
static int g_ps2_ready, g_ps2_wants;
static uint32_t g_ps2_player; /* whose g_ps2_own is (the zone-in's id) */

static void ps2_own_path(uint32_t player, char *path, size_t n)
{
	char name[32];

	snprintf(name, sizeof(name), "ps2-%08x.cfg", (unsigned int)player);
	join(g_data_dir, name, path, n);
}

static void ps2_own_save(void)
{
	char path[1100];
	int any = 0;
	FILE *f;

	ps2_own_path(g_ps2_player, path, sizeof(path));
	for (int i = 0; i < PS2_IDS; ++i)
		any |= g_ps2_own[i] >= 0;
	if (!any) {
		remove(path);
		return;
	}
	f = fopen(path, "w");
	if (!f) {
		fprintf(stderr, "[ps2] cannot write %s\n", path);
		return;
	}
	fprintf(f,
		"# the character's own Config values while the PS2 profile holds them\n");
	for (int i = 0; i < PS2_IDS; ++i)
		if (g_ps2_own[i] >= 0)
			fprintf(f, "%d=%d\n", i, g_ps2_own[i]);
	fclose(f);
}

static void ps2_own_load(uint32_t player)
{
	char path[1100], line[64];
	int id, v, any = 0;
	FILE *f;

	g_ps2_player = player;
	for (int i = 0; i < PS2_IDS; ++i)
		g_ps2_own[i] = -1;
	ps2_own_path(player, path, sizeof(path));
	f = fopen(path, "r");
	if (!f)
		return;
	while (fgets(line, sizeof(line), f))
		if (sscanf(line, "%d=%d", &id, &v) == 2 && id >= 0 &&
		    id < PS2_IDS && v >= 0 && v < 0x8000) {
			g_ps2_own[id] = (short)v;
			any = 1;
		}
	fclose(f);
	if (any)
		fprintf(stderr,
			"[ps2] the character's own Config values are kept in %s\n",
			path);
}

static void ps2_setup(void)
{
	char list[256];
	int o = 0;

	g_ps2_ready = 1;
	for (int i = 0; i < PS2_IDS; ++i)
		g_ps2_want[i] = g_ps2_own[i] = -1;
	if (xi_ps2_limits()) {
		g_ps2_want[60] = xi_chars_cap_mode() ? -1 : 25;
		g_ps2_want[62] = 10;
		g_ps2_want[63] = 1;
		g_ps2_want[200] = 0;
	}
	for (int i = 0; i < PS2_IDS; ++i) {
		char name[32];
		const char *v;

		snprintf(name, sizeof(name), "FFXI_PS2_%d", i);
		v = getenv(name);
		if (v)
			g_ps2_want[i] = (short)(*v && *v != '-' ? atoi(v) : -1);
	}
	for (int i = 0; i < PS2_IDS; ++i)
		if (g_ps2_want[i] >= 0 && o < (int)sizeof(list) - 16)
			o += snprintf(list + o, sizeof(list) - (size_t)o,
				      " %d=%d", i, g_ps2_want[i]);
	g_ps2_wants = o > 0;
	if (o)
		fprintf(stderr, "[ps2] the Config profile:%s\n", list);
}

static int ps2_config_get(int id)
{
	return (int)guest_call(CONFIG_GET, 1, (uint32_t[]){ (uint32_t)id });
}

/* Whether the game has its Config yet (setting 60 is in its range). */
static int config_there(void)
{
	int v = ps2_config_get(60);

	return v >= 25 && v <= 51;
}

/* A zone-in: whose it is, and whether anything is to set or put back. */
static int ps2_zone_in(const uint8_t *b)
{
	static int loaded;
	uint32_t player = (uint32_t)b[4] | (uint32_t)b[5] << 8 |
			  (uint32_t)b[6] << 16 | (uint32_t)b[7] << 24;
	int any = 0;

	memset(g_ps2_tries, 0, sizeof(g_ps2_tries));
	if (!loaded || player != g_ps2_player) {
		ps2_own_load(player);
		loaded = 1;
	}
	for (int i = 0; i < PS2_IDS; ++i)
		any |= g_ps2_own[i] >= 0;
	return g_ps2_wants || any;
}

/* One Config id brought to the profile's value; 1 when g_ps2_own changed. */
static int ps2_config_one(int id)
{
	int want = g_ps2_want[id], own = g_ps2_own[id], changed = 0;
	int target = want >= 0 ? want : own;
	int cur, got;

	if (want < 0 && own < 0)
		return 0;
	cur = ps2_config_get(id);
	if (cur == target) {
		if (want >= 0)
			return 0;
		g_ps2_own[id] = -1;
		return 1;
	}
	/* The game does not take it, or the player keeps changing it. */
	if (g_ps2_tries[id] >= 3)
		return 0;
	g_ps2_tries[id]++;
	if (want >= 0 && own < 0 && cur >= 0 && cur < 0x8000) {
		g_ps2_own[id] = (short)cur;
		changed = 1;
	}
	guest_call(CONFIG_SET, 2,
		   (uint32_t[]){ (uint32_t)id, (uint32_t)target });
	got = ps2_config_get(id);
	fprintf(stderr, "[ps2] config %d: %d -> %d%s\n", id, cur, got,
		got != target ? " (not taken: out of its range?)" :
		want < 0      ? " (the character's own again)" :
				"");
	if (want < 0 && got == target) {
		g_ps2_own[id] = -1;
		changed = 1;
	}
	return changed;
}

static void ps2_config_follow(void)
{
	static uint64_t zone_when, seen_ms;
	static int open;
	const char *h = getenv("FFXI_PS2_HOLD_SECS");
	uint64_t hold = (uint64_t)(h && *h ? atoi(h) : 120) * 1000u;
	uint64_t when = 0, now = SDL_GetTicks();
	uint8_t b[8];
	int own_changed = 0;

	if (!g_ps2_ready)
		ps2_setup();
	if (xi_packet_last(0, 0x00A, b, sizeof(b), &when) < 8)
		return;
	if (when != zone_when) {
		zone_when = when;
		seen_ms = now;
		open = ps2_zone_in(b);
	}
	if (!open || now - seen_ms < 2000)
		return;
	if (now - seen_ms > hold) {
		open = 0;
		return;
	}
	if (!config_there())
		return;
	for (int id = 0; id < PS2_IDS; ++id)
		own_changed |= ps2_config_one(id);
	if (own_changed)
		ps2_own_save();
}

/*
 * levers.inc's Config levers. A lever's value becomes the profile's, so it
 * is held after each zone-in too.
 */
static int config_ready(void)
{
	return config_there() && g_ps2_player;
}

int xi_config_get(int id)
{
	if (!FFXI_MODERN || id < 0 || id >= PS2_IDS || !config_ready())
		return -1;
	return ps2_config_get(id);
}

int xi_config_want(int id)
{
	if (!FFXI_MODERN || id < 0 || id >= PS2_IDS)
		return -1;
	if (!g_ps2_ready)
		ps2_setup();
	return g_ps2_want[id];
}

int xi_config_lever(int id, int v)
{
	int cur, own, target, got;

	if (!FFXI_MODERN || id < 0 || id >= PS2_IDS || v >= 0x8000)
		return -2;
	/*
	 * game_shadows_follow holds 58 at Off while the host draws the sun's
	 * shadows, and would take the lever's value for the player's own.
	 */
	if (id == 58 && v >= 0) {
		float mode = gfx_fx_get("gameshadows");

		if (mode == 2.0f || (mode != 1.0f && gfx_sun_shadows_on())) {
			fprintf(stderr,
				"[ps2] config 58: not a lever while the sun's shadows are drawn\n");
			return -2;
		}
	}
	if (!g_ps2_ready)
		ps2_setup();
	g_ps2_want[id] = (short)(v < 0 ? -1 : v);
	if (v >= 0)
		g_ps2_wants = 1;
	if (!config_ready())
		return -1;
	cur = ps2_config_get(id);
	own = g_ps2_own[id];
	target = v >= 0 ? v : own;
	if (target < 0 || cur == target) {
		if (v < 0 && own >= 0) {
			g_ps2_own[id] = -1;
			ps2_own_save();
		}
		return 0;
	}
	if (v >= 0 && own < 0 && cur >= 0 && cur < 0x8000) {
		g_ps2_own[id] = (short)cur;
		ps2_own_save();
	}
	guest_call(CONFIG_SET, 2,
		   (uint32_t[]){ (uint32_t)id, (uint32_t)target });
	got = ps2_config_get(id);
	fprintf(stderr, "[ps2] config %d: %d -> %d (a lever%s)%s\n", id, cur,
		got, v < 0 ? ": the character's own again" : "",
		got != target ? " (not taken: out of its range?)" : "");
	if (got != target)
		return -2;
	if (v < 0) {
		g_ps2_own[id] = -1;
		ps2_own_save();
	}
	return 0;
}
#endif
/* ---- (fullui-config) the game's Config, read and set as its own Config menu does (fu_config.h) ----
 * Onzozo (2026-12-08): Config the way Windower's Config plugin and Ashita's config addon do it - the game's values read
 * and set directly, never its Config windows driven. Everything here is the game's own code or its own table:
 *   values, ranges     the config manager's table (CONFIG_GET's global; entries checked by their own id)
 *   setting one        CONFIG_SET, the setter every Config window's item calls (its range check, its callback; the
 *                      game writes cnf.dat at logout and when the app goes to the background)
 *   Chat Filters,      the game's own handler objects for those windows (made once at the game's start, never shown
 *   Effects            here): their load (vtable 9), row state, row cycle (vtable 11) and save (vtable 10), which only
 *                      read and write the handler's own fields and the config values; their rows' names from the
 *                      game's string table 0xb (the function those windows draw them with)
 *   Character Info     the game's own getter and setter (the setter tells the server, as the window does on close)
 *   Style Lock         CONFIG_SET and then the game's own lockstyle call, as Misc. 3's item does
 * The handlers and functions are found from the menu table (the windows' entries by name) and the windows' own code,
 * each by the bytes it is known by: a build where they differ has that part off (fu_cfg_find logs which). All of it
 * runs at the safe point (modern_frame, Full UI on) under the crash guard; a fault turns the Config page's host side
 * off for the session (the page says so; nothing else of Full UI's is touched). Lua asks (xi.ui.config_*); nothing
 * runs while no page asked within 2 s. */
typedef struct FuCfgReq {
	int kind, id;
	int32_t v;
} FuCfgReq;
static FuCfgSnap g_fu_cfg; /* under g_fu_lock */
static FuCfgReq g_fu_cfg_q[32];
static int g_fu_cfg_nq;
static Uint32 g_fu_cfg_want_at; /* a page asked (ms) */
static SDL_AtomicInt g_fu_cfg_off; /* a fault: off for the session */
static struct {
	int tried, mgr_ok;
	uint32_t mgr; /* the global holding the config manager */
	uint32_t str_fn; /* the game's string lookup (table, id) */
	uint32_t cf_h, cf_rows,
		cf_state_fn; /* Chat Filters: handler, its rows' table, its row state (thiscall row) */
	uint32_t fx_h, fx_rows; /* Effects: handler, its rows' table */
	uint32_t cf_load, cf_save, cf_cycle, fx_load, fx_save,
		fx_cycle; /* (r17l review) the windows' own vtable 17/18/19 */
	Uint32 pkt_at; /* (r17l review) the last Character Information / Style Lock call (they send) */
	uint32_t ci_get, ci_set; /* Character Information */
	uint32_t sl_fn; /* lockstyle */
} g_fu_cfgf;

static uint32_t fu_cfg_rel(uint32_t at)
{
	return at + 5 + rd32(at + 1);
} /* an E8 call's target */
/* a window's handler by its menu table entry's name ("menu    cfilter "): the entries are 0x2c apart around the second
 * conf1win's (ADVANCED_ENTRY), +0x20 the global holding the handler */
static uint32_t fu_cfg_handler(const char *name16)
{
	for (int k = -96; k <= 96; ++k) {
		uint32_t e = (uint32_t)((int32_t)ADVANCED_ENTRY + k * 0x2c),
			 g = 0, h = 0, vt = 0;
		char nm[16];
		if (!fu_rd(e, nm, 16) || memcmp(nm, name16, 16))
			continue;
		/* (r17k review) the handler and its vtable read validated (fu_rd), or none */
		if (!fu_rd(e + 0x20, &g, 4) || !g || !fu_rd(g, &h, 4) || !h ||
		    !fu_rd(h, &vt, 4) || !vt || !xi_mapped(vt, 48))
			return 0;
		return h;
	}
	return 0;
}
static void fu_cfg_find(void)
{
	g_fu_cfgf.tried = 1;
	static const uint8_t GET_HEAD[2] = { 0x8b,
					     0x0d }; /* mov ecx, [manager] */
	if (guest_is(CONFIG_GET, GET_HEAD, 2))
		g_fu_cfgf.mgr = rd32(CONFIG_GET + 2), g_fu_cfgf.mgr_ok = 1;
	/* Chat Filters: its draw (vtable 4) names its rows' table (lea ebp, [eax*4 + rows]), the string lookup (push 0xb;
     * call) and its row state (mov ecx, edi; push edx; call) */
	uint32_t h = fu_cfg_handler("menu    cfilter ");
	if (h) {
		uint32_t draw = rd32(rd32(h) + 16);
		static const uint8_t ROWS[3] = { 0x8d, 0x2c, 0x85 },
				     STR[3] = { 0x6a, 0x0b, 0xe8 },
				     STATE[4] = { 0x8b, 0xcf, 0x52, 0xe8 };
		if (guest_is(draw + 0x34, ROWS, 3) &&
		    guest_is(draw + 0x4c, STR, 3) &&
		    guest_is(draw + 0x73, STATE, 4)) {
			g_fu_cfgf.cf_h = h,
			g_fu_cfgf.cf_rows = rd32(draw + 0x37);
			g_fu_cfgf.str_fn = fu_cfg_rel(draw + 0x4e),
			g_fu_cfgf.cf_state_fn = fu_cfg_rel(draw + 0x76);
			/* (r17l review) load, save and cycle are vtable 17, 18 and 19 (FFXiMain 2026-11-02 0x10199520 / 560 / 650);
             * 9, 10 and 11, which r17k called, are the base class's empty stubs. Each is known by its bytes: load gets
             * 50 first (push 32h), save sets it (push 32h), cycle indexes the rows' own table. */
			uint32_t vt = rd32(h);
			static const uint8_t LOAD[5] = { 0x56, 0x6a, 0x32, 0x8b,
							 0xf1 },
					     SAVE[9] = { 0x56, 0x8b, 0xf1,
							 0x8b, 0x46, 0x30,
							 0x50, 0x6a, 0x32 },
					     CYC[12] = {
						     0x53, 0x56, 0x57, 0x8b,
						     0x7c, 0x24, 0x10, 0x8b,
						     0xf1, 0x8a, 0x04, 0xbd
					     };
			if (xi_mapped(vt, 80) &&
			    guest_is(rd32(vt + 68), LOAD, 5) &&
			    guest_is(rd32(vt + 72), SAVE, 9) &&
			    guest_is(rd32(vt + 76), CYC, 12) &&
			    rd32(rd32(vt + 76) + 12) == g_fu_cfgf.cf_rows)
				g_fu_cfgf.cf_load = rd32(vt + 68),
				g_fu_cfgf.cf_save = rd32(vt + 72),
				g_fu_cfgf.cf_cycle = rd32(vt + 76);
			else
				g_fu_cfgf.cf_h = 0;
		}
	}
	/* Effects: its draw names its rows' table (lea edi, [ecx*4 + rows]) */
	h = fu_cfg_handler("menu    fxfilter");
	if (h) {
		uint32_t draw = rd32(rd32(h) + 16);
		static const uint8_t ROWS[3] = { 0x8d, 0x3c, 0x8d };
		/* (r17l review) load, save, cycle: vtable 17, 18, 19 (0x10199940 / 960 / a50), known by 146 (push 92h) and
         * the rows' own table */
		uint32_t vt = rd32(h);
		static const uint8_t LOAD[6] = { 0x56, 0x68, 0x92,
						 0x00, 0x00, 0x00 },
				     SAVE[9] = { 0x8b, 0x41, 0x30, 0x50, 0x68,
						 0x92, 0x00, 0x00, 0x00 },
				     CYC[16] = { 0x56, 0x57, 0x8b, 0x7c,
						 0x24, 0x0c, 0x8b, 0xf1,
						 0x33, 0xc9, 0x8b, 0x46,
						 0x30, 0x8a, 0x0c, 0xbd };
		if (guest_is(draw + 0x31, ROWS, 3) && xi_mapped(vt, 80) &&
		    guest_is(rd32(vt + 68), LOAD, 6) &&
		    guest_is(rd32(vt + 72), SAVE, 9) &&
		    guest_is(rd32(vt + 76), CYC, 16) &&
		    rd32(rd32(vt + 76) + 16) == rd32(draw + 0x34)) {
			g_fu_cfgf.fx_h = h,
			g_fu_cfgf.fx_rows = rd32(draw + 0x34);
			g_fu_cfgf.fx_load = rd32(vt + 68),
			g_fu_cfgf.fx_save = rd32(vt + 72),
			g_fu_cfgf.fx_cycle = rd32(vt + 76);
		}
	}
	/* Misc.: its open (vtable 1) reads Character Information (push 0; mov [esi+30h], eax; call), its close (vtable 2)
     * sets it (cmp byte [ecx+3ch], 1; ...; push 0; call) */
	h = fu_cfg_handler("menu    conf3win");
	if (h) {
		uint32_t open = rd32(rd32(h) + 4), close = rd32(rd32(h) + 8);
		static const uint8_t OPEN[6] = { 0x6a, 0x00, 0x89,
						 0x46, 0x30, 0xe8 };
		static const uint8_t CLOSE[13] = { 0x80, 0x79, 0x3c, 0x01, 0x75,
						   0x0e, 0x8a, 0x41, 0x38, 0x50,
						   0x6a, 0x00, 0xe8 };
		if (guest_is(open + 0x12, OPEN, 6) &&
		    guest_is(close, CLOSE, 13))
			g_fu_cfgf.ci_get = fu_cfg_rel(open + 0x17),
			g_fu_cfgf.ci_set = fu_cfg_rel(close + 0xc);
	}
	/* Misc. 3: its items' handler (vtable 6) calls lockstyle (push 4; call) for Style Lock */
	h = fu_cfg_handler("menu    conf12wi");
	if (h) {
		uint32_t input = rd32(rd32(h) + 24);
		static const uint8_t SL[3] = { 0x6a, 0x04, 0xe8 };
		if (guest_is(input + 0x81, SL, 3))
			g_fu_cfgf.sl_fn = fu_cfg_rel(input + 0x83);
	}
	fu_log("config: manager %s, strings %s, Chat Filters %s, Effects %s, Character Information %s, Style Lock %s",
	       g_fu_cfgf.mgr_ok ? "found" : "NOT found",
	       g_fu_cfgf.str_fn ? "found" : "not found",
	       g_fu_cfgf.cf_h ? "found" : "not found",
	       g_fu_cfgf.fx_h ? "found" : "not found",
	       g_fu_cfgf.ci_get ? "found" : "not found",
	       g_fu_cfgf.sl_fn ? "found" : "not found");
}

/* at the safe point, under the guard: the asks carried out, then the snapshot made again */
static void fu_cfg_run(void *p)
{
	(void)p;
	if (!g_fu_cfgf.tried)
		fu_cfg_find();
	FuCfgReq q[32];
	SDL_LockMutex(g_fu_lock);
	int nq = g_fu_cfg_nq;
	memcpy(q, g_fu_cfg_q, sizeof(FuCfgReq) * (size_t)nq);
	g_fu_cfg_nq = 0;
	SDL_UnlockMutex(g_fu_lock);
	uint32_t mgr = 0,
		 tab = 0; /* (r17k review) validated reads: the manager, its table, the whole table mapped */
	if (!g_fu_cfgf.mgr_ok || !fu_rd(g_fu_cfgf.mgr, &mgr, 4) || !mgr ||
	    !fu_rd(mgr + 4, &tab, 4) || !tab ||
	    !xi_mapped(tab, (uint32_t)(FU_CFG_N * FU_CFG_ENTRY)))
		tab = 0;
	for (int i = 0; i < nq; ++i) {
		FuCfgReq *r = &q[i];
		if (!tab)
			break;
		if (r->kind == FU_CFG_SET) {
			uint32_t e = tab + (uint32_t)r->id * FU_CFG_ENTRY;
			if ((int)rd32(e + 4) != r->id ||
			    fu_cfg_check(r->id, r->v, 1,
					 (int32_t)rd32(e + 0x18),
					 (int32_t)rd32(e + 0x1c)))
				continue;
			if (r->id == 58 &&
			    g_own_shadows >=
				    0) /* (r17k review) Shadows while host64 holds it at Off: that path writes the
                                                    * host's own settings file, so it is read-only here (the Layout page's sun) */
			{
				fu_log("config: Shadows not set (the sun's shadows hold it; read-only here)");
				continue;
			}
			guest_call(CONFIG_SET, 2,
				   (uint32_t[]){ (uint32_t)r->id,
						 (uint32_t)r->v });
			fu_log("config: %d = %d", r->id, r->v);
		} else if (!FU_CFG_RO_HANDLERS &&
			   ((r->kind == FU_CFG_CYCLE_CHAT && g_fu_cfgf.cf_h) ||
			    (r->kind == FU_CFG_CYCLE_FX && g_fu_cfgf.fx_h))) {
			int cf = r->kind == FU_CFG_CYCLE_CHAT;
			uint32_t h = cf ? g_fu_cfgf.cf_h : g_fu_cfgf.fx_h;
			int n = (int)guest_thiscall(
				cf ? g_fu_cfgf.cf_load : g_fu_cfgf.fx_load, h,
				0,
				NULL); /* load: the values into its fields; its rows */
			if (r->id < 0 || r->id >= n || n > FU_CFG_ROWS)
				continue;
			guest_thiscall(
				cf ? g_fu_cfgf.cf_cycle : g_fu_cfgf.fx_cycle, h,
				1,
				(uint32_t[]){
					(uint32_t)r
						->id }); /* the row's next state */
			guest_thiscall(cf ? g_fu_cfgf.cf_save :
					    g_fu_cfgf.fx_save,
				       h, 0, NULL); /* save: CONFIG_SET each */
			fu_log("config: %s row %d changed",
			       r->kind == FU_CFG_CYCLE_CHAT ? "Chat Filters" :
							      "Effects",
			       r->id);
		} else if (!FU_CFG_RO_HANDLERS && r->kind == FU_CFG_CHARINFO &&
			   g_fu_cfgf.ci_set && (r->v == 0 || r->v == 1)) {
			/* (r17l review) the setter (0x100e4710) sends 0x0DC on every call; the window calls it only when the value
             * changed (cmp byte [ecx+3ch], 1), so this does too, and at most once a second */
			Uint32 now = (Uint32)SDL_GetTicks();
			if ((int)(guest_call(g_fu_cfgf.ci_get, 1,
					     (uint32_t[]){ 0 }) &
				  0xff) == r->v ||
			    (g_fu_cfgf.pkt_at && now - g_fu_cfgf.pkt_at < 1000))
				continue;
			g_fu_cfgf.pkt_at = now;
			guest_call(g_fu_cfgf.ci_set, 2,
				   (uint32_t[]){ 0, (uint32_t)r->v });
			fu_log("config: Character Information %s",
			       r->v ? "hidden" : "shown");
		} else if (!FU_CFG_RO_HANDLERS && r->kind == FU_CFG_STYLELOCK &&
			   g_fu_cfgf.sl_fn && (r->v == 0 || r->v == 1)) {
			/* Misc. 3's item: 191 set, then lockstyle 4 (Static), 1 (Static again while it was), 0 (Normal) */
			Uint32 now = (Uint32)
				SDL_GetTicks(); /* (r17l review) lockstyle sends: at most once a second */
			if (g_fu_cfgf.pkt_at && now - g_fu_cfgf.pkt_at < 1000)
				continue;
			g_fu_cfgf.pkt_at = now;
			int was = (int)guest_call(CONFIG_GET, 1,
						  (uint32_t[]){ 191 });
			guest_call(CONFIG_SET, 2,
				   (uint32_t[]){ 191, (uint32_t)r->v });
			guest_call(g_fu_cfgf.sl_fn, 3,
				   (uint32_t[]){ r->v ? (was == 1 ? 1u : 4u) :
							0u,
						 0, 0 });
			fu_log("config: Style Lock %s",
			       r->v ? "Static" : "Normal");
		}
	}
	/* the snapshot */
	static FuCfgSnap s;
	memset(&s, 0, sizeof s);
	s.charinfo = -1;
	if (tab) {
		s.ok = 1;
		for (int id = 0; id < FU_CFG_N; ++id) {
			uint32_t e = tab + (uint32_t)id * FU_CFG_ENTRY;
			if ((int)rd32(e + 4) != id)
				continue;
			s.have[id] = 1;
			s.v[id] = (int32_t)rd32(e + 8),
			s.lo[id] = (int32_t)rd32(e + 0x18),
			s.hi[id] = (int32_t)rd32(e + 0x1c);
			s.def[id] = (int32_t)rd32(e + 0x20);
		}
		if (g_own_shadows >= 0)
			s.v[58] = g_own_shadows;
	}
	if (g_fu_cfgf.cf_h && tab &&
	    xi_mapped(g_fu_cfgf.cf_rows, 4u * FU_CFG_ROWS)) {
		uint32_t h = g_fu_cfgf.cf_h;
		int n = (int)guest_thiscall(
			g_fu_cfgf.cf_load, h, 0,
			NULL); /* (r17l review) vtable 17, not 9's stub */
		if (n > 0 && n <= FU_CFG_ROWS) {
			s.cf_n = n;
			for (int i = 0; i < n; ++i) {
				s.cf_state[i] = (uint8_t)guest_thiscall(
					g_fu_cfgf.cf_state_fn, h, 1,
					(uint32_t[]){ (uint32_t)i });
				s.cf_str[i] =
					(uint16_t)(rd32(g_fu_cfgf.cf_rows +
							4u * (uint32_t)i) >>
						   16); /* (a row: mask byte, bit byte, its string) */
			}
		}
	}
	if (g_fu_cfgf.fx_h && tab &&
	    xi_mapped(g_fu_cfgf.fx_rows, 4u * FU_CFG_ROWS) &&
	    xi_mapped(g_fu_cfgf.fx_h + 0x30, 4)) {
		uint32_t h = g_fu_cfgf.fx_h;
		int n = (int)guest_thiscall(
			g_fu_cfgf.fx_load, h, 0,
			NULL); /* (r17l review) vtable 17, not 9's stub */
		if (n > 0 && n <= FU_CFG_ROWS) {
			s.fx_n = n;
			uint32_t bits = rd32(h + 0x30);
			for (int i = 0; i < n; ++i) {
				uint32_t row = rd32(g_fu_cfgf.fx_rows +
						    4u * (uint32_t)i);
				s.fx_on[i] =
					(uint8_t)((bits >> (row & 31)) & 1);
				s.fx_str[i] = (uint16_t)(row >> 16);
			}
		}
	}
	if (g_fu_cfgf.ci_get && tab)
		s.charinfo = (int)(guest_call(g_fu_cfgf.ci_get, 1,
					      (uint32_t[]){ 0 }) &
				   0xff),
		s.charinfo_ok = 1;
	s.stylelock_ok = g_fu_cfgf.sl_fn != 0;
	/* the strings (table 0xb), kept once read */
	if (g_fu_cfgf.str_fn)
		for (int id = 0; id < FU_CFG_STR_N; ++id) {
			if (g_fu_cfg.str_have[id]) {
				memcpy(s.str[id], g_fu_cfg.str[id],
				       FU_CFG_STR_LEN),
					s.str_have[id] = 1;
				continue;
			}
			uint32_t sp =
				guest_call(g_fu_cfgf.str_fn, 2,
					   (uint32_t[]){ 0xb, (uint32_t)id });
			if (sp && xi_mapped(sp, 1) &&
			    fu_cfg_clean(GUEST_PTR(sp),
					 xi_mapped(sp, 200) ? 200 : 1,
					 s.str[id], FU_CFG_STR_LEN))
				s.str_have[id] = 1;
		}
	SDL_LockMutex(g_fu_lock);
	s.seq = g_fu_cfg.seq + 1;
	memcpy(&g_fu_cfg, &s, sizeof s);
	SDL_UnlockMutex(g_fu_lock);
}
/* once a frame (modern_frame, Full UI on) */
static void fu_cfg_frame(void)
{
	static Uint32 last;
	if (!g_fu_lock || SDL_GetAtomicInt(&g_fu_cfg_off))
		return;
	Uint32 now = (Uint32)SDL_GetTicks();
	SDL_LockMutex(g_fu_lock);
	int want = g_fu_cfg_want_at && now - g_fu_cfg_want_at < 2000,
	    nq = g_fu_cfg_nq;
	SDL_UnlockMutex(g_fu_lock);
	if (!want || (!nq && now - last < 500))
		return;
	last = now;
	/* (r17k review) only under the guard: a build without the real guard never calls into the game for Config */
	if (!xi_guard_real() || xi_guarded(fu_cfg_run, NULL)) {
		SDL_SetAtomicInt(&g_fu_cfg_off, 1);
		SDL_LockMutex(g_fu_lock);
		g_fu_cfg_nq = 0, g_fu_cfg.ok = 0;
		SDL_UnlockMutex(g_fu_lock);
		fu_log(xi_guard_real() ?
			       "config: a fault reading or setting the game's Config: the Config page's settings off for this session" :
			       "config: no crash guard on this build: the Config page's host side off");
	}
}
/* Lua's side (lua_xi.c, the game's thread): the snapshot copied out (0: off after a fault, or Full UI off); an ask
 * queued (NULL) or why not */
int modern_fullui_config_snapshot(void *out, size_t cap)
{
	if (g_fu <= 0 || !g_fu_lock || SDL_GetAtomicInt(&g_fu_cfg_off) ||
	    cap < sizeof(FuCfgSnap))
		return 0;
	SDL_LockMutex(g_fu_lock);
	g_fu_cfg_want_at = (Uint32)SDL_GetTicks();
	if (!g_fu_cfg_want_at)
		g_fu_cfg_want_at = 1;
	memcpy(out, &g_fu_cfg, sizeof(FuCfgSnap));
	SDL_UnlockMutex(g_fu_lock);
	return 1;
}
size_t modern_fullui_config_size(void)
{
	return sizeof(FuCfgSnap);
}
const char *modern_fullui_config_ask(int kind, int id, int32_t v)
{
	if (g_fu <= 0 || !g_fu_lock)
		return "Full UI is off";
	if (SDL_GetAtomicInt(&g_fu_cfg_off))
		return "off after a fault this session";
	const char *why = NULL;
	SDL_LockMutex(g_fu_lock);
	if (kind == FU_CFG_SET && id == 65)
		why = "read-only in this build: change it in the game's own Config window"; /* (r17l review) its setter also arms the idle timer */
	else if (kind == FU_CFG_SET && id == 58 && g_own_shadows >= 0)
		why = "Shadows follow the Layout page's sun setting now"; /* (the run's own check, said to the page) */
	else if (kind == FU_CFG_SET)
		why = id >= 0 && id < FU_CFG_N ?
			      fu_cfg_check(id, v,
					   g_fu_cfg.ok && g_fu_cfg.have[id],
					   g_fu_cfg.lo[id], g_fu_cfg.hi[id]) :
			      "no such setting";
	else if (FU_CFG_RO_HANDLERS && kind != FU_CFG_SET)
		why = "read-only in this build: change it in the game's own Config window";
	else if (kind == FU_CFG_CYCLE_CHAT)
		why = id >= 0 && id < g_fu_cfg.cf_n ?
			      NULL :
			      "no such Chat Filters row";
	else if (kind == FU_CFG_CYCLE_FX)
		why = id >= 0 && id < g_fu_cfg.fx_n ? NULL :
						      "no such Effects row";
	else if (kind == FU_CFG_CHARINFO)
		why = g_fu_cfg.charinfo_ok && (v == 0 || v == 1) ?
			      NULL :
			      "Character Information not found on this build";
	else if (kind == FU_CFG_STYLELOCK)
		why = g_fu_cfg.stylelock_ok && (v == 0 || v == 1) ?
			      NULL :
			      "Style Lock not found on this build";
	else
		why = "no such ask";
	if (!why &&
	    g_fu_cfg_nq >= (int)(sizeof g_fu_cfg_q / sizeof g_fu_cfg_q[0]))
		why = "too many changes at once";
	if (!why) {
		g_fu_cfg_q[g_fu_cfg_nq++] = (FuCfgReq){ kind, id, v };
		g_fu_cfg_want_at = (Uint32)SDL_GetTicks();
		if (kind == FU_CFG_SET && id >= 0 && id < FU_CFG_N)
			g_fu_cfg.v[id] =
				v; /* (the page shows it at once; the next snapshot has the game's own) */
	}
	SDL_UnlockMutex(g_fu_lock);
	return why;
}
int modern_fullui_config_off(void)
{
	return SDL_GetAtomicInt(&g_fu_cfg_off);
}

/* (r17r) before a character is loaded (fu_pregame_hide): touch.c puts the band, its bar and the pad away, a Back
 * button left; 1 from the start until the first zone */
static SDL_AtomicInt g_pregame = { 1 };
int modern_pregame(void)
{
	return SDL_GetAtomicInt(&g_pregame);
}

void modern_frame(void)
{
	static int state; /* 0 waiting for the menus, 1 in, -1 not this build */
	static unsigned frames;
#if FFXI_MODERN && !defined(FFXI_WII)
	gil_sync();
#endif
	if (state == 2 &&
	    SDL_GetAtomicInt(&g_gp_want)) /* the touch controls' Pad */
	{
		SDL_SetAtomicInt(&g_gp_want, 0);
		if (!g_gp_open)
			open_page(PAGE_GAMEPAD);
	}
	/* (r17o) before the game - the title, the character list, the lobby's windows, logged out (login status 0) -
     * Full UI is put aside (its mode kept in g_fu_away): the game's screens drawn and operated exactly as with Full
     * UI off (no card, no chrome, the game's layer whole). Back as it was once the character is in a zone. Never a
     * press of ours there: this only stops drawing. */
	if (state == 2) {
		char wn[17];
		int cur, cnt;
		int lg = xi_game_login_status();
		int lobby = modern_front_window(wn, &cur, &cnt) &&
			    (fu_win_class(wn) & FU_WC_PREGAME);
		static FuPregame pg;
		pg.away =
			g_fu_away; /* (the player's switch may have changed it) */
		int was = g_fu,
		    to = fu_pregame_step(&pg, g_fu, lg, lobby, SDL_GetTicks());
		int hide = fu_pregame_hide(&pg, lg, lobby, SDL_GetTicks());
		if (hide != SDL_GetAtomicInt(&g_pregame))
			fu_log(hide ? "before the game: the band, its bar and the pad put away (a Back button only)" :
				      "in the game: the controls back"),
				SDL_SetAtomicInt(&g_pregame, hide);
		if (to == 0) {
			fu_log("before the game (login %d%s%.16s): Full UI put aside until a zone",
			       lg, lobby ? ", " : "", lobby ? wn : "");
			modern_fullui_set(0);
			g_fu_away = was;
		} else if (to > 0) {
			g_fu_away = 0;
			fu_log("in a zone again: Full UI back");
			modern_fullui_set(to);
		}
	} else if (SDL_GetAtomicInt(
			   &g_pregame)) /* (r17r) the menus not found (yet): never kept away in a zone - 3 s at login 2 */
	{
		static Uint64 in2;
		if (xi_game_login_status() != 2)
			in2 = 0;
		else if (!in2)
			in2 = SDL_GetTicks();
		else if (SDL_GetTicks() - in2 > 3000)
			fu_log("in a zone (the menus not found): the controls back"),
				SDL_SetAtomicInt(&g_pregame, 0);
	}
	if (SDL_SetAtomicInt(
		    &g_fu_toggle_want,
		    0)) /* (round 12) the Utility pop-up's Full UI switch */
	{
		/* (r17g) Full UI's addon stopped by a fault: the switch starts it again (Full UI stays on) */
		if (g_fu > 0 && xi_addon_stopped("fullui"))
			xi_addon_revive("fullui");
		else {
			if (g_fu <= 0)
				xi_addon_watch_retry(
					"fullui"); /* (heal) turned on again by the player: the watchdog's count emptied, the addon up */
			if (!(g_fu <= 0 && !g_fu_away &&
			      fu_back_ask(
				      FU_BACK_TOGGLE,
				      "the Utility menu's switch"))) /* (hot-fuback) */
				modern_fullui_set(
					g_fu > 0 || g_fu_away ?
						0 :
						1); /* (r17o: away before the game counts as on) */
		}
	}
	fu_heal_frame(); /* (heal) */
	fu_mode_frame(); /* (modes) the host's sheet / offer answered */
	fu_back_frame(
		state); /* (hot-fuback) Full UI asked with a game window in front: the windows closed first */
	fu_sess_frame(
		state); /* (12-11h) a game menu session: Touch Controller for it, Full UI after, sliding */
	if (state == 2 && g_fu > 0 && g_fu_lock && g_fu_open_want[0])
		fu_menu_open_now(); /* (r17g) xi.ui.menu_open's, queued */
	if (state == 2 && g_fu > 0)
		fu_map_frame(), fu_cfg_frame(),
			fullui_frame_guarded(); /* (fullui-map) the Map page's zone and floor first; (fullui-config) the Config page's asks; (heal) under the guard */
	else {
		SDL_SetAtomicInt(&g_fu_need, 0),
			SDL_SetAtomicInt(
				&g_fu_need_kind,
				0); /* (no window of Full UI's: the band down) */
		if (g_fu_party)
			fullui_party(0);
	}
#ifdef FFXI_WII
	if (state < 0 || ++frames % 30)
		return;
	if (FFXI_MODERN)
		ps2_config_follow();
	if (!g_scratch)
		g_scratch = gheap_alloc(64, 1);
#else
	if (state < 0 || ++frames % 30)
		return;
	if (!g_scratch)
		g_scratch = gheap_alloc(64, 1);
#endif
	if (frames == 30)
		quality_fill();
	if (state == 0) {
		/*
		 * Without this build's addresses there is nothing to call. A
		 * wrong address need not even be a function (FATAL: no
		 * translation).
		 */
		if (!FFXI_MODERN) {
			fprintf(stderr,
				"[modern] build %s has no menu addresses (recomp/meta/builds.json): no Config > Modern\n",
				FFXI_BUILD);
			state = -1,
			SDL_SetAtomicInt(
				&g_pregame,
				0); /* (r17r: no window names here: never put away) */
			return;
		}
		/*
		 * The menus are in once the Config list's layout is, or the
		 * lobby's Config window's.
		 */
		if (!find_layout(CONFIG_NAME) && !find_layout(LOBBY_NAME))
			return;
#ifdef FFXI_WII
		int ok = setup();

		sheet_done();
		if (!ok) {
			fprintf(stderr,
				"[modern] this build's menus are not the ones known: no Config > Modern\n");
#else
		if (!setup()) {
			fprintf(stderr,
				"[modern] this build's menus are not the ones known: no Config > Modern\n");
#endif
			state = -1,
			SDL_SetAtomicInt(&g_pregame, 0); /* never put away */
			return;
		}
		state = 1;
	}
	if (frames % 120 == 0 || state == 1) {
		install();
		state = 2;
		SDL_SetAtomicInt(&g_menus_in, 1);
	}
	game_shadows_follow();
#ifdef FFXI_WRAP_CONFIG_SET
	volume_follow();
#endif
}

int modern_font_textures(const char *data_dir)
{
	char dir[1024], path[1100], buf[16];

	if (data_dir) {
		SDL_strlcpy(dir, data_dir, sizeof(dir));
	} else {
		char *pref = SDL_GetPrefPath(XI_PREF_ORG, XI_PREF_APP);

		SDL_strlcpy(dir, pref ? pref : "", sizeof(dir));
		SDL_free(pref);
	}
	join(dir, "modern.cfg", path, sizeof(path));
	return !cfg_value(path, "font_textures", buf, sizeof(buf)) ||
	       atoi(buf) != 0;
}

void modern_init(const ModernSetup *setup)
{
	g_setup = *setup;
	modern_fullui();
	d3d8_set_after_present(display_apply);
	user32_resize_hook = window_resized;
	SDL_strlcpy(g_game, setup->game ? setup->game : "", sizeof g_game);
	if (setup->data_dir)
		SDL_strlcpy(g_data_dir, setup->data_dir, sizeof g_data_dir);
	else {
		/* The sign-in screen's default. */
		char *pref = SDL_GetPrefPath(XI_PREF_ORG, XI_PREF_APP);
		SDL_strlcpy(g_data_dir, pref ? pref : "", sizeof g_data_dir);
		SDL_free(pref);
	}
	g_ui_aspect = user32_ui_aspect();
	if (setup->settings_reg)
		SDL_strlcpy(g_settings_reg, setup->settings_reg,
			    sizeof g_settings_reg);
	g_win_w = settings_dword("0001", 1280),
	g_win_h = settings_dword("0002", 720);
	g_bg = settings_dword("0003", 4096);
	g_mode = settings_dword("0034", 1);
	g_menu_w = settings_dword("0037", g_win_w),
	g_menu_h = settings_dword("0038", g_win_h);
	char path[1100], buf[64];
	join(g_data_dir, "modern.cfg", path, sizeof path);
	padmap_init(
		g_data_dir); /* the controllers' own mappings (Config > Gamepad's Sticks) */
	{
		char cpath[1100]; /* (fullui-pad) each controller's face buttons and remap, by its name (Full UI's Controller page) */
		join(g_data_dir, "controllers.txt", cpath, sizeof cpath);
		input_pad_config_load(cpath);
	}
	user32_key_filter = pmap_key;
#if FFXI_MODERN && !defined(FFXI_WII)
	user32_game_event_hook = gil_event;
#endif
	if (!setup->fps_given && setup->fps_divisor &&
	    cfg_value(path, "fps_divisor", buf, sizeof buf)) {
		long d = strtol(buf, NULL, 10);
		if ((d >= 1 && d <= 4) || (d == 0 && frame_supported()))
			*setup->fps_divisor = (uint32_t)d;
		if (*setup->fps_divisor == 0 && setup->fps_limit &&
		    cfg_value(path, "fps_limit", buf, sizeof buf)) {
			long n = strtol(buf, NULL, 10);
			*setup->fps_limit = n >= 30 && n <= 1000 ? (uint32_t)n :
								   0u;
		}
	}
	g_ui_scale = saved_ui_scale(path);
	if (!setup->ui_aspect_given &&
	    cfg_value(path, "ui_aspect", buf, sizeof buf)) {
		float v = (float)atof(buf);
		if (v == 0.0f || (v >= 0.5f && v <= 8.0f))
			g_ui_aspect = v, user32_set_ui_aspect(v);
	}
	if (cfg_value(path, "hide", buf, sizeof buf)) {
		g_hide = (unsigned)strtoul(buf, NULL, 10) & ((1u << NHIDE) - 1);
		if (g_hide >> HIDE_OLD_MAGIC_TRUST & 1)
			g_hide = (g_hide & ~(1u << HIDE_OLD_MAGIC_TRUST)) |
				 1u << HIDE_TRUST;
	}
	if (!setup->nameplates_given && setup->nameplate_fix &&
	    cfg_value(path, "nameplates", buf, sizeof buf))
		*setup->nameplate_fix = atoi(buf) != 0;
	float sx, sy;
	if (!setup->nameplates_given && setup->nameplate_sx &&
	    cfg_value(path, "nameplate_scale", buf, sizeof buf) &&
	    sscanf(buf, "%fx%f", &sx, &sy) == 2 && sx >= 0.25f && sx <= 4.0f &&
	    sy >= 0.25f && sy <= 4.0f)
		*setup->nameplate_sx = sx, *setup->nameplate_sy = sy;
	if (cfg_value(path, "cmd_ctrl", buf, sizeof buf))
		user32_set_cmd_as_ctrl(atoi(buf) != 0);
	/* FFXI_HIRES_GLYPHS=0 wins over the file, for a run */
	if (cfg_value(path, "hires_glyphs", buf, sizeof(buf)) &&
	    !getenv("FFXI_HIRES_GLYPHS"))
		d3d8_set_hires_glyphs(atoi(buf) != 0);
	if (cfg_value(path, "vector_icons", buf, sizeof(buf)))
		d3d8_set_vector_icons(atoi(buf) != 0);
	d3d8_set_font_textures(modern_font_textures(g_data_dir));
	if (cfg_value(path, "addon_scale", buf, sizeof buf)) {
		float v = strtof(buf, NULL);
		if (v >= 0.5f && v <= 4.0f)
			g_addon_px = v;
	}
	if (cfg_value(path, "game_shadows", buf, sizeof buf)) {
		long v = strtol(buf, NULL, 10);
		if (v == 0 || v == 2)
			g_own_shadows = (int)v;
	}
	volume_read(path);
	struct savetext t = { NULL, 0, 0 };

	write_cfg(&t);
	savefile_open(&g_cfg_file, path, &t);
#ifdef FFXI_WRAP_CONFIG_SET
	g_volume_mtime = volume_file_time(path);
	if (FFXI_MODERN)
		RT_WRAP(config_set, RT_ORDER_NORMAL, volume_wrap);
#endif
}

/* Config > Advanced's pages for the touch menu (modern.h) */

static const Page *shown_page(int p)
{
	return p >= 0 && p < g_nadv ? &PAGES[g_adv_page[p]] : NULL;
}

int modern_pages(void)
{
	return SDL_GetAtomicInt(&g_menus_in) ? g_nadv : 0;
}

const char *modern_page_title(int p, const char **help)
{
	const Page *pg = shown_page(p);

	*help = pg ? pg->config_help : "";
	return pg ? pg->title : "";
}

void modern_page_show(int p)
{
	const Page *pg = shown_page(p);

	if (pg == &PAGES[PAGE_ADDONS] && g_addons)
		g_addon_n = g_addons->scan();
	if (pg == &PAGES[PAGE_GAMEPAD])
		padmap_open();
	lists_fill();
}

void modern_page_done(int p)
{
	const Page *pg = shown_page(p);

	if (pg == &PAGES[PAGE_ADDONS] && g_addons)
		g_addons->seen();
	if (pg == &PAGES[PAGE_GAMEPAD]) {
		padmap_listen(-1);
		g_pad_listen = -1;
		padmap_close();
	}
	save();
}

void modern_page_frame(int p)
{
	if (shown_page(p) == &PAGES[PAGE_GAMEPAD])
		modern_pad_window_frame();
}

static int addon_row(int i, struct ModernRow *out)
{
	static const char *const OPTS[3] = { "On", "Off", "Settings" };

	if (!g_addons || i >= g_addon_n)
		return 0;
	out->label = g_addons->name(i);
	out->help = g_addons->kind(i);
	out->kind = MODERN_ROW_CHOICE;
	out->opts = OPTS;
	out->n = g_addons->settings && g_addons->settings(i) ? 3 : 2;
	out->value = !g_addons->get(i);
	return 1;
}

int modern_page_row(int p, int i, struct ModernRow *out)
{
	const Page *pg = shown_page(p);
	const Row *r;
	const List *l;
	int c;

	memset(out, 0, sizeof(*out));
	if (!pg || i < 0)
		return 0;
	if (pg == &PAGES[PAGE_ADDONS])
		return addon_row(i, out);
	if (i >= pg->nrows)
		return 0;
	r = &pg->rows[i];
	out->label = r->label;
	out->help = r->help;
	if (r->kind == HEADER) {
		out->kind = MODERN_ROW_HEAD;
		return 1;
	}
	l = list_of(r->key);
	if (l == &g_reset) {
		out->kind = MODERN_ROW_BUTTON;
	} else if (l) {
		out->kind = MODERN_ROW_STEP;
		c = rec_key(r);
		if (c >= 0 && c == rec_now()) {
			SDL_strlcpy(out->text,
				    c >= PAD_ROW ? "Press..." : "Push...",
				    sizeof(out->text));
			out->help = c >= PAD_ROW ?
					    "Press the button on the gamepad." :
					    "Push that stick on the gamepad.";
		} else if (l->n) {
			SDL_strlcpy(out->text, l->text[(int)get(r)],
				    sizeof(out->text));
		}
	} else if (r->kind == SLIDER) {
		out->kind = MODERN_ROW_RANGE;
		out->n = SLIDER_STEPS;
		out->value = (int)lroundf(place(r) * SLIDER_STEPS);
		snprintf(out->text, sizeof(out->text), "%.3g", (double)get(r));
	} else {
		out->n = options(r);
		out->opts = r->opt;
		out->value = option(r);
		out->kind = MODERN_ROW_CHOICE;
		if (r->kind == TOGGLE && !strcmp(r->opt[0], "ON")) {
			out->kind = MODERN_ROW_SWITCH;
			out->value = out->value == 0;
		}
	}
	return 1;
}

/* Records a Gamepad row from the controller, as select on it does. */
static void pad_row_record(const Page *pg, int i)
{
	if (pg == &PAGES[PAGE_GAMEPAD])
		modern_pad_record(modern_pad_recording() == i ? -1 : i);
}

int modern_page_set(int p, int i, int v)
{
	const Page *pg = shown_page(p);
	const Row *r;
	const List *l;
	struct ModernRow now;

	if (!modern_page_row(p, i, &now))
		return 0;
	if (pg == &PAGES[PAGE_ADDONS]) {
		if (v == 2 && now.n == 3) {
			g_addons->open_settings(i);
			return 1;
		}
		if (v == 0 || v == 1)
			g_addons->set(i, v == 0);
		return 0;
	}
	r = &pg->rows[i];
	l = list_of(r->key);
	switch (now.kind) {
	case MODERN_ROW_SWITCH:
		set(r, r->val[v ? 0 : 1]);
		break;
	case MODERN_ROW_CHOICE:
		if (v >= 0 && v < now.n)
			set(r, r->val[v]);
		break;
	case MODERN_ROW_RANGE:
		slide(r, v);
		break;
	case MODERN_ROW_STEP:
		if (!v)
			pad_row_record(pg, i);
		else if (l == &g_pad)
			pad_step(atoi(r->key + 4), v);
		else if (l->n && pmap_ctl(r->key) >= 0)
			set(r, (float)(((int)get(r) + v + l->n) % l->n));
		else if (l->n)
			set(r, (float)SDL_clamp((int)get(r) + v, 0, l->n - 1));
		break;
	case MODERN_ROW_BUTTON:
		set(r, 0.0f);
		break;
	default:
		break;
	}
	return 0;
}

/*
 * /menu set and /menu dump (host/svc/cmd.c): the Config rows as a test
 * drives them, with no screen. A row's own rules run (Overall Quality,
 * Renderer), unlike /fx set.
 */
int modern_menu_set(const char *key, float v)
{
	for (int p = 0; p < NPAGES; ++p) {
		if (PAGES[p].rows == ADDON_ROWS)
			continue;
		for (int i = 0; i < PAGES[p].nrows; ++i) {
			const Row *r = &PAGES[p].rows[i];

			if (r->kind == HEADER || strcmp(r->key, key))
				continue;
			set(r, v);
			save();
			return 1;
		}
	}
	return 0;
}

void modern_menu_dump(void)
{
	for (int p = 0; p < NPAGES; ++p) {
		const char *head = PAGES[p].title;

		if (PAGES[p].rows == ADDON_ROWS)
			continue;
		for (int i = 0; i < PAGES[p].nrows; ++i) {
			const Row *r = &PAGES[p].rows[i];
			int o = r->kind == HEADER ? -1 : option(r);
			char shown[32];

			if (r->kind == HEADER) {
				head = r->label;
				continue;
			}
			if (o >= 0 && r->nopt)
				SDL_strlcpy(shown, r->opt[o], sizeof(shown));
			else if (r->kind == CHOICE || r->kind == TOGGLE)
				SDL_strlcpy(shown, "none", sizeof(shown));
			else
				snprintf(shown, sizeof(shown), "%g",
					 (double)get(r));
			fprintf(stderr, "[modern] menu: %s > %s = %s (%s=%g)\n",
				head, r->label, shown, r->key, (double)get(r));
		}
	}
}
