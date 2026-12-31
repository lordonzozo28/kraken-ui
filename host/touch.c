/*
 * Touch controls on iOS and Android (docs/platforms/ios-dev.md,
 * docs/platforms/android-dev.md): an on-screen gamepad for play without a
 * controller or keyboard, plus Back everywhere.
 *
 * The gamepad is SDL's virtual one. The game sees an Xbox pad like any
 * other (input.c, dinput.c), with its own button mapping (ffxi.reg
 * padsin000). gfx_set_touch_shapes draws it: the Metal back end over the
 * frame on iOS, a view over the game's surface on Android
 * (platforms/android/android_overlay.c).
 *   - The left stick floats. It starts where the thumb lands in the lower
 *     left, and moves the player.
 *   - A drag anywhere else turns the camera (the right stick).
 *   - Face buttons (PlayStation shapes, like FFXI's console pads), D-pad,
 *     L1/R1, L2/R2 (the macro palette), SELECT and START.
 *   - A quick tap off the controls clicks there, for menus and targets.
 *
 * The controls show from the start, since the sign-in screen reads a pad
 * too. While shown, our pad is the game's first pad (input_prefer_pad).
 * Using a real controller hides them and gives the game that controller.
 * Touching the screen brings them back.
 *
 * Back (Escape) is also iOS's swipe in from the left edge, and Android's
 * Back gesture or button (SDL's AC_BACK). Escape is released KEY_MS after
 * the press. The game reads the keyboard once a frame and would miss a
 * press and release in the same frame.
 *
 * Layouts are in points. On iOS these are window coordinates. On Android
 * window coordinates are pixels, and points (dp) are pixels over the
 * display density (g_scale).
 *
 * While the controls are up, SDL's mouse events made from touches are
 * dropped, since fingers are handled here. A real pointer (the
 * simulator's from a Mac, an iPad trackpad) counts as one more finger.
 *
 * Finger events arrive on the main thread through an event watch. The
 * controls are laid out and drawn from there and from the game's frame
 * (touch_frame). g_lock keeps the two apart.
 */
#include <math.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <SDL3/SDL.h>

#include "../runtime/portable/gfx.h"
#include "gwin.h"
#include "../runtime/portable/winapi/input.h"
#include "../runtime/portable/padface.h" /* the face buttons by position: one table, ours and a real controller's */
#include "display_fit.h"
#include "modern.h"
#include "addons.h" /* xi_panel_*: the addons' touch panel (gui.cpp) */
#include "svc/packets.h" /* xi_packet_tap: the network bars count the game's packets */
#include "frame.h" /* frame_cam_zoom: the camera's distance, for a pinch on the game */
#include "../runtime/portable/winapi/k32.h" /* reg_get_string: the game's pad map; k32_last_macro_file: the macro set's file */
#include "../runtime/portable/winapi/dsound.h" /* dsound_muted: the pop-up's Mute */
#include <sys/stat.h>
#include "fu_mode.h" /* (modes) the three ways to play: Game mode, the three-finger sheet, the controller offer */
#include "fu_strip.h" /* (strip) Touch Controller turned: the strip along the foot, its maths */
#include "fu_kraken.h" /* (hot-host) the Kraken button: Touch Controller back to Touch in one tap */
#define FM_STRIP_WITH_LAYOUT
#include "fu_matte_strip.h" /* (matte) the strip turned: one picture from the plate's parts */
#include "fu_matte_stick.h" /* (matte) a stick drawn in layers */
#include "fu_matte.h" /* (matte) the matte black pad: the concept's plate, its places */
#include "addons/host.h"
#include "mods/mods.h"
#include "svc/events.h"
#include "svc/keys.h"
#include "touch.h"
#include "fu_skins.h" /* (hot-strip) job pad skins off by default: the strip's backdrop Full UI's glass */
#ifdef FFXI_IOS
#include "ios_compose.h" /* (round 17) Full UI's native compose bar */
#include "ios_native.h" /* (modes) the mode sheet, the controller offer */
#else
static int ios_compose_active(void)
{
	return 0;
}
#endif

#include "fu_type.h" /* (r17f1) the typing request's decision */
int xi_chat_typing(
	void); /* the game's chat line is being typed in (addons hooks.c / addons_none.c) */
void xi_sound_reset(
	const char *
		why); /* lua_xi.c: the sound output reset (iPhone: its audio session too) */
#ifdef FFXI_IOS
void ios_hinge_watch(
	SDL_Window *win); /* ios_hinge.m: a foldable's hinge, for display_fit.c */
void ios_view_check(
	SDL_Window *win); /* ios_hinge.m: the game's view over the whole window */
#endif

void touch_init(void);
void touch_frame(int in_game);
static void refresh(SDL_Window *win);
static void draw(void);

/* iOS back gesture. Android's comes from the system as AC_BACK. */
#ifdef __ANDROID__
#define BACK_SWIPE 0
#else
#define BACK_SWIPE 1
#endif
#define EDGE 0.12f /* back gesture starts this close to the left edge */
#define SWIPE 0.15f /* and travels this far across */
enum {
	SWIPE_NS = 800000000,
	TAP_NS = 250000000, /* a tap lifts within this */
	TAP_MOVE = 10, /* and moves less than this many points */
	FLICK_NS = 300000000, /* a swipe lifts within this */
	FLICK = 80, /* and moves at least this many points across */
	KEY_MS = 80,
	CLICK_MS = 50,
	STICK = 58, /* the left stick's base, radius in points */
	KNOB = 24,
	LOOK = 60, /* points of drag for the camera at full speed */
	FACE = 25, /* a face button's radius */
	FACE_GAP = 47, /* from the cluster's centre */
	DPAD = 21,
	DPAD_GAP = 36,
	PILL_W = 30,
	PILL_H = 15,
	TOGGLE = 44, /* points: Apple's smallest tap target */
	TOGGLE_MARGIN =
		16, /* from the safe area's corner where there is no bar (an iPad) */
	BAR_TOP =
		44, /* down a phone's bar: clear of its rounded screen corner (~62 points) */
	FU_PIC =
		64, /* Full UI: the picture's strip left above the band raised (a tap there lowers it) */
};
#define EDIT_HOLD_NS \
	600000000 /* hold the toggle this long to edit the layout */
#define TALL_FOOT \
	0.175f /* tall screen: stick and face buttons this far up, by height */

/* what each control does */
enum Ctl {
	C_NONE,
	C_STICK,
	C_LOOK,
	C_BUTTON, /* gamepad button btn */
	C_TRIGGER,
	C_KEY, /* a keyboard key: btn the scancode */
	C_TOGGLE, /* the controls shown or hidden; held: the layout edited */
	C_PREBACK, /* (r17r) before a character is loaded: Back (the game's Escape, one a tap); held: the pad on demand */
	C_LOCK, /* the layout locked, or being edited */
	C_PADCFG, /* Config > Gamepad (host/modern.c): the buttons' and sticks' mapping */
	C_RESET, /* editing: every group back in its place */
	C_DONE, /* editing: the layout kept */
	C_DRAG, /* editing: a finger moving a group */
	C_MACRO, /* portrait: a macro, the modifier (mod) held with a number key (btn) */
	C_MODSWAP, /* portrait: the macro row's Ctrl or Alt */
	C_PANEL, /* portrait: a finger on the addons' touch panel (the band above the pad): theirs */
	C_FULLUI, /* ... on the game's window Full UI shows over the band (modern_fullui_touch): Full UI's */
	C_READOUT, /* Full UI on: a finger on the readout box - a swipe across, the D-pad's left or right (targets) */
	C_BAND, /* editing: a finger moving the band's foot (its share of the panel) */
	C_TYPE, /* the chat line and iOS's keyboard together (touch_keyboard_requested) */
	C_TRUSTS, /* portrait, R1's place: the band's Trusts view on or off (xi_panel_trusts_toggle) */
	C_PINCH, /* two fingers on the game: the camera's distance (frame_cam_zoom), apart for nearer */
	C_UTIL, /* portrait, the utility row: an addon's slot (btn 1-4, xi.panel.utility); tap / hold queued */
	C_MORE, /* portrait, the utility row's last place: the pop-up (Type, Trusts, Hide UI, Ctrl, Alt, Mount) */
	C_LATCH, /* the pop-up's Ctrl / Alt: the trigger (btn its axis) held until tapped again */
	C_MOUNT, /* the pop-up's Mount: queued for the addon (slot 0, xi.panel.utility_events) */
	C_SOUND, /* the pop-up's Sound reset (btn 0) and Mute (btn 1, lit while muted; kept across launches) */
	C_FDISC, /* landscape B: a thumb on a disc's rim, its button held (ox: the button; group: 0 left, 1 right) */
	C_PPINCH, /* (fullui-map) two fingers on a page that asks for a pinch (the Map page): xi_panel_pinch_set */
	C_KRAKEN, /* (hot-host) Touch Controller entered from Touch: a tap, Touch again (fu_kraken.h) */
	C_MOD, /* a finger a mod took (host/mods) */
};

/* the groups that move together when the layout is edited */
enum Group {
	G_NONE,
	G_STICK,
	G_DPAD,
	G_FACE, /* and Target */
	G_LEFT, /* L1, L2 */
	G_RIGHT,
	G_MENU, /* SELECT, START */
	G_COUNT,
};

typedef struct Control {
	enum Ctl ctl;
	int btn; /* SDL_GamepadButton, or the trigger's axis */
	int kind, sym; /* how it is drawn */
	const char *label;
	float x, y, hw, hh; /* points */
	int group;
	int mod; /* C_MACRO: the modifier's scancode */
	int hold; /* sent only once held HOLD_SEND_MS (Logout, Shutdown): pulses while held */
	int hold_ms; /* a hold control's own time (Run: 300); 0 HOLD_SEND_MS */
	int pop; /* one of the utility row's pop-up controls */
} Control;

static SDL_Mutex *g_lock;
static Control g_ctl[GFX_TOUCH_MAX];
static int g_nctl;
static int g_shown; /* the controls are up (the game, no real controller) */
static int g_hidden; /* put away with the toggle */
static int
	g_pre_pad; /* (r17r) before the game: the pad brought up by holding Back (until the game) */
/* (r17r, Onzozo at the character list: "We need to get rid of all the unnecessary stuff on the screen") before a character
 * is loaded (modern_pregame: the title, the character list, the lobby's windows and bar, the fades) the band, its bar,
 * the weapon-skill ring, the readout and the pad are put away as with the toggle - a tap is the game's own click on its
 * rows - and one small Back button (the game's Escape) sits in a corner. Holding it brings the pad. */
static int pre_hidden(void);
static float g_density = 1.0f; /* the window's pixels a point */
static float g_scale =
	1.0f; /* window units per point (Android: density, iOS: 1) */
static float g_stick_x, g_stick_y; /* the stick's resting place */
#ifdef __ANDROID__
/*
 * A second screen below the game's (the AYN Thor's): the pad drawn there
 * (GameActivity's PadScreen), the game alone on the top one. The layout runs
 * as on a tall portrait window: the top screen's points, then the pad screen
 * scaled to the same width below them. top is the top screen's height in
 * points, k the pad screen's pixels a point.
 */
static struct {
	SDL_AtomicInt w, h; /* the pad screen's pixels, 0 when there is none */
	int on;
	float top, k;
} g_dual;
#define PAD_TOUCH ((SDL_TouchID)0x58490002)
#else
static const struct { int on; } g_dual;
#endif
static float g_stick_r = STICK; /* its radius: a portrait panel's is smaller */
static int
	g_rstick; /* portrait: a right stick drawn for the camera, at g_rstick_x/y */
static int g_macro_alt; /* the macro row sends Alt+n, else Ctrl+n */
enum {
	PSTICK = 34, /* a portrait panel's sticks, at their smallest */
};
static float g_rstick_x, g_rstick_y,
	g_rstick_r = PSTICK; /* the camera's stick, and its radius */
static int g_more; /* portrait: the utility row's pop-up is open */
static int g_latch[2]; /* the pop-up's Ctrl (L2) and Alt (R2) latched down */
#define ROW_HOLD_NS \
	300000000 /* the utility row (Run, the slots, the pop-up's dots): a quick tap does nothing */
#define UTIL_HOLD_NS \
	800000000 /* a utility slot held this long: its long press (<t>); released before, <me> */
static float
	g_row_foot; /* portrait (iOS): the utility row's foot; the discs take touches up to it */
static int
	g_land; /* landscape (iOS, Onzozo's mockup L5): the game whole, the band a panel at its foot's middle */
static float
	g_pad_slack; /* portrait: the height under the discs the pad does not use (layout_portrait) */
static float
	g_pad_k; /* portrait: the pad's scale (layout_portrait), kept when the band grows */
static SDL_FRect
	g_readout; /* portrait: the readout box between the discs (xi.panel.readout); display only */
static int
	g_fan; /* landscape layout B ("thumb discs and fans"): one disc a thumb, the band's fans */
static struct {
	float x, y, r;
} g_fdisc[2]; /* layout B's discs: left (move, the D-pad on its rim), right (camera, face buttons) */
static float g_fk; /* layout B's scale: the window's width / 678 */
/* (strip) Touch Controller turned (Onzozo, 9 Dec: "for horizontal, maybe it's just a bottom 1/6 of the screen"): the picture
 * above a strip along the foot holding the pad and the band (layout_strip, fu_strip.h); layout B kept as "classic" */
static int g_strip; /* laid out now */
static FuStrip g_sl; /* its rects, points */
static SDL_AtomicInt g_land_style = {
	-1
}; /* the saved choice: 1 the strip (the default), 0 classic; -1 not read yet */
/* portrait (iOS): the utility row's Run */
static int is_run(const Control *c)
{
	return c->ctl == C_BUTTON && c->hold &&
	       c->btn == SDL_GAMEPAD_BUTTON_LEFT_SHOULDER &&
	       g_row_foot > 0.0f && c->y < g_row_foot && !c->pop;
}
static int
	g_run_addon; /* Run's press went to the addon that runs (xi.panel.utility's run), not the game */

static int g_editing; /* the layout is being edited (the toggle held) */
/* asked for from any thread, done on the game's thread (touch_frame) */
static SDL_AtomicInt g_ask_arrange;
static int g_swipe; /* a swipe for the game's frame to raise: 1, -1 or 0 */

static int pre_hidden(void)
{
	return modern_pregame() && !g_pre_pad && !g_editing;
}
static int g_group; /* the group add() puts controls in */
static float g_off[G_COUNT]
		  [2]; /* each group's offset, as a fraction of the safe area */
static char g_shape[32]; /* window size in points ("874x402"); one layout each */
static SDL_Window *g_win; /* the window last laid out for */
static SDL_FRect g_safe; /* its safe area, in points */
/* portrait, with the controls up and an addon's panel page (xi_panel_pages): a band across the top of
 * the panel under the game, the addons' (gui.cpp draws it, gfx_metal.m shows it), the pad laid out in
 * what is left below. g_band_frac of the panel's height, kept with the layout. */
#define BAND_FRAC 0.46f
#define BAND_MIN 0.2f
#define BAND_MAX 0.6f
#define BAND_GRIP \
	16.0f /* editing: points either side of the band's foot that move it */
static float g_band_frac = BAND_FRAC;
/* portrait: the D-pad and the face buttons each one disc, a touch anywhere on it the button in its
 * direction from the centre (no gaps to miss, no two buttons sharing a touch) */
typedef struct Disc {
	float x, y, r; /* points; r 0: none */
	int group;
} Disc;
static Disc g_disc[2];
static float
	g_panel_top; /* portrait: where the panel starts (the game's foot), points */
/* the last press, shown at the game's corner a moment (the thumb covers the button) */
static char g_echo[12];
static Uint64 g_echo_until;
static SDL_AtomicInt
	g_kb_request; /* Type pressed: host64's chat_keyboard brings iOS's keyboard */
static void
fu_type_request(int keyboard_only); /* (r17f1c) the pad's Type with iOS's bar */
#ifdef FFXI_IOS
void ios_haptic_tick(void); /* ios_hinge.m */
#endif
static SDL_FRect g_band; /* in points; h 0: none */
static float g_band_room; /* the panel's height the band takes its share of */

/* the fingers on the screen */
typedef struct Finger {
	SDL_FingerID id;
	int ctl; /* index into g_ctl, or -1 for the stick (floating) / the camera */
	enum Ctl what;
	float x0, y0, x, y; /* points */
	Uint64 t0;
	int group; /* C_DRAG: the group, and its move when the finger landed */
	float ox, oy;
	int sent; /* a hold control: its press sent (held long enough) */
	int stage; /* a utility row slot: 1 past ROW_HOLD_NS, 2 past UTIL_HOLD_NS (a haptic tick each) */
} Finger;
static Finger g_fingers[10];

static SDL_JoystickID g_vid;
static SDL_Joystick *g_pad;
static int g_down[SDL_GAMEPAD_BUTTON_COUNT];

/* --- Escape and clicks ----------------------------------------------------------------------- */
static Uint32 SDLCALL escape_up(void *window_id, SDL_TimerID timer,
				Uint32 interval)
{
	(void)timer, (void)interval;
	SDL_Event k;
	SDL_zero(k);
	k.type = SDL_EVENT_KEY_UP;
	k.key.windowID = (SDL_WindowID)(uintptr_t)window_id;
	k.key.scancode = SDL_SCANCODE_ESCAPE;
	k.key.key = SDLK_ESCAPE;
	SDL_PushEvent(&k);
	return 0;
}

static void escape(SDL_WindowID window, const char *why)
{
	SDL_Event k;
	SDL_zero(k);
	k.type = SDL_EVENT_KEY_DOWN;
	k.key.windowID = window;
	k.key.scancode = SDL_SCANCODE_ESCAPE;
	k.key.key = SDLK_ESCAPE;
	k.key.down = true;
	SDL_PushEvent(&k);
	SDL_AddTimer(KEY_MS, escape_up, (void *)(uintptr_t)window);
	fprintf(stderr, "[touch] %s: Escape\n", why);
}

/*
 * Game frames drawn so far (touch_frame). A press is released only after
 * its minimum time and after the game draws two frames with it down. The
 * game reads mouse, pad and keyboard once a frame. When frames are slow
 * (the simulator, a phone loading), a press and release could both fall
 * between two reads and be missed. The wait is capped at WAIT_MS, since
 * screens with no game frames (sign-in) would hold it down forever.
 */
static SDL_AtomicInt g_frames;
enum {
	SEEN_FRAMES = 2,
	RECHECK_MS = 16, /* how often a waiting release checks again */
	WAIT_MS = 400,
};
static int seen(int frame, Uint64 at)
{
	return SDL_GetAtomicInt(&g_frames) - frame >= SEEN_FRAMES ||
	       SDL_GetTicks() - at >= WAIT_MS;
}

#define CLICK_MOUSE \
	((SDL_MouseID)0x58490001) /* our clicks; keep_event passes them on */
static struct {
	SDL_WindowID window;
	float x, y;
	int frame; /* g_frames at the press */
	Uint64 at; /* and SDL_GetTicks */
} g_click;

static Uint32 SDLCALL click_up(void *unused, SDL_TimerID timer, Uint32 interval)
{
	(void)unused, (void)timer, (void)interval;
	if (!seen(g_click.frame, g_click.at))
		return RECHECK_MS; /* the game has not seen it down yet */
	SDL_Event m;
	SDL_zero(m);
	m.type = SDL_EVENT_MOUSE_BUTTON_UP;
	m.button.which = CLICK_MOUSE;
	m.button.windowID = g_click.window;
	m.button.button = SDL_BUTTON_LEFT;
	m.button.clicks = 1;
	m.button.x = g_click.x, m.button.y = g_click.y;
	SDL_PushEvent(&m);
	return 0;
}

/*
 * A left click at (x, y) in points. It is sent as a mouse click, not a
 * touch, so the filter keeps it.
 */
static void click(SDL_WindowID window, float x, float y)
{
	x *= g_scale, y *= g_scale; /* the window's coordinates */
	g_click.window = window, g_click.x = x, g_click.y = y,
	g_click.frame = SDL_GetAtomicInt(&g_frames),
	g_click.at = SDL_GetTicks();
	SDL_Event m;
	SDL_zero(m);
	m.type = SDL_EVENT_MOUSE_MOTION;
	m.motion.which = CLICK_MOUSE;
	m.motion.windowID = window;
	m.motion.x = x, m.motion.y = y;
	SDL_PushEvent(&m);
	SDL_zero(m);
	m.type = SDL_EVENT_MOUSE_BUTTON_DOWN;
	m.button.which = CLICK_MOUSE;
	m.button.windowID = window;
	m.button.button = SDL_BUTTON_LEFT;
	m.button.down = true;
	m.button.clicks = 1;
	m.button.x = x, m.button.y = y;
	SDL_PushEvent(&m);
	SDL_AddTimer(CLICK_MS, click_up, NULL);
}

/* --- the virtual pad -------------------------------------------------------------------------- */
/*
 * What the fingers want of the pad. Fingers set it here, and pad_update
 * puts it on the pad.
 *
 * On Android, touches arrive in an event watch on the UI thread, which
 * holds SDL's event-watch lock. Setting the pad there would take the
 * joystick lock. The game thread holds that lock in SDL_UpdateJoysticks
 * while it pushes the pad's events and waits for the watch lock, so the
 * two threads would deadlock. Instead, fingers only record what they
 * want under g_want_lock, which guards nothing else and calls nothing
 * while held. The pad applies it in its own Update, on the thread that
 * polls it, with the joystick lock already held.
 */
static SDL_Mutex *g_want_lock;
static Sint16 g_want_axis[SDL_GAMEPAD_AXIS_COUNT] = {
	[SDL_GAMEPAD_AXIS_LEFT_TRIGGER] = SDL_JOYSTICK_AXIS_MIN,
	[SDL_GAMEPAD_AXIS_RIGHT_TRIGGER] = SDL_JOYSTICK_AXIS_MIN
};
static bool g_want_button[SDL_GAMEPAD_BUTTON_COUNT];

static void want_axis(int a, Sint16 v)
{
	SDL_LockMutex(g_want_lock);
	g_want_axis[a] = v;
	SDL_UnlockMutex(g_want_lock);
}

static void want_button(int b, bool down)
{
	SDL_LockMutex(g_want_lock);
	g_want_button[b] = down;
	SDL_UnlockMutex(g_want_lock);
}

static void SDLCALL pad_update(void *unused)
{
	(void)unused;
	static Sint16 axis_set
		[SDL_GAMEPAD_AXIS_COUNT]; /* last sent; all on the first call */
	static int button_set[SDL_GAMEPAD_BUTTON_COUNT];
	static int first = 1;
	SDL_Joystick *pad = SDL_GetJoystickFromID(g_vid);
	if (!pad)
		return;
	Sint16 a[SDL_GAMEPAD_AXIS_COUNT];
	bool b[SDL_GAMEPAD_BUTTON_COUNT];
	SDL_LockMutex(g_want_lock);
	memcpy(a, g_want_axis, sizeof a);
	memcpy(b, g_want_button, sizeof b);
	SDL_UnlockMutex(g_want_lock);
	for (int i = 0; i < SDL_GAMEPAD_AXIS_COUNT; ++i)
		if (first || a[i] != axis_set[i])
			axis_set[i] = a[i],
			SDL_SetJoystickVirtualAxis(pad, i, a[i]);
	for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; ++i)
		if (first || (int)b[i] != button_set[i])
			button_set[i] = b[i],
			SDL_SetJoystickVirtualButton(pad, i, b[i]);
	first = 0;
}

/*
 * Call only on SDL's main thread (the game's), never from a touch on the
 * UI thread. See above.
 */
static void pad_attach(void)
{
	if (g_pad || !SDL_IsMainThread())
		return;
	SDL_VirtualJoystickDesc d;
	SDL_INIT_INTERFACE(&d);
	d.Update = pad_update;
	d.type = SDL_JOYSTICK_TYPE_GAMEPAD;
	d.vendor_id = 0x045E,
	d.product_id =
		0x028E; /* Xbox 360 pad, as the game expects from XInput */
	d.naxes = SDL_GAMEPAD_AXIS_COUNT, d.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
	d.axis_mask = (1u << SDL_GAMEPAD_AXIS_COUNT) - 1;
	d.button_mask = (1u << SDL_GAMEPAD_BUTTON_COUNT) -
			1; /* all buttons, with SDL's indices */
	d.name = "Touch controls";
	g_vid = SDL_AttachVirtualJoystick(&d);
	g_pad = g_vid ? SDL_OpenJoystick(g_vid) : NULL;
	memset(g_down, 0, sizeof g_down);
	if (!g_pad)
		fprintf(stderr, "[touch] no virtual pad: %s\n", SDL_GetError());
}

/* Releases every button and trigger. sticks() handles the sticks. */
static void pad_release(void)
{
	for (int b = 0; b < SDL_GAMEPAD_BUTTON_COUNT; ++b)
		want_button(b, false);
	want_axis(SDL_GAMEPAD_AXIS_LEFT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
	want_axis(SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, SDL_JOYSTICK_AXIS_MIN);
	memset(g_down, 0, sizeof g_down);
	g_latch[0] = g_latch[1] = 0;
}

static Sint16 axis(float v)
{
	return (Sint16)(v < -1.0f ? -32768 : v > 1.0f ? 32767 : v * 32767.0f);
}

/*
 * A real controller is in use once any pad but ours has a button pressed
 * or a stick past its dead zone, until the screen is touched again. A
 * connected but idle controller (one a Mac shares with the simulator)
 * does not hide the controls.
 */
static SDL_AtomicInt g_pad_used;
/* (modes) Game mode: nothing of ours drawn (pad, bands, Full UI's layer, the bars, the echo); touches the game's own */
static SDL_AtomicInt g_game_hide;
int touch_game_mode(void)
{
	return SDL_GetAtomicInt(&g_game_hide);
}
/* in force only in the game: before it (the sign-in, the character list) the pre-game Back stays as it is */
static int game_hidden(void)
{
	return SDL_GetAtomicInt(&g_game_hide) && !modern_pregame();
}

static void controller_event(const SDL_Event *e)
{
	SDL_JoystickID id = e->type == SDL_EVENT_GAMEPAD_BUTTON_DOWN ?
				    e->gbutton.which :
				    e->gaxis.which;
	if (id == g_vid)
		return;
	if (e->type == SDL_EVENT_GAMEPAD_AXIS_MOTION &&
	    abs(e->gaxis.value) < 12000)
		return;
	if (SDL_GetAtomicInt(&g_pad_used))
		return;
	fprintf(stderr, "[touch] controller in use: %s\n",
		SDL_GetGamepadNameForID(id));
	SDL_SetAtomicInt(&g_pad_used, 1);
	SDL_LockMutex(g_lock);
	refresh(SDL_GetKeyboardFocus());
	SDL_UnlockMutex(g_lock);
}

/* --- layout ------------------------------------------------------------------------------------- */
static void add(enum Ctl ctl, int btn, int kind, int sym, const char *label,
		float x, float y, float hw, float hh)
{
	if (g_nctl < GFX_TOUCH_MAX)
		g_ctl[g_nctl++] = (Control){ ctl, btn, kind, sym, label,
					     x,	  y,   hw,   hh,  g_group };
}

/*
 * --- Edited layouts ---
 * Saved in Documents/touch-layout.txt, one line per moved group:
 * "<shape> <group> <dx> <dy>". The move is a fraction of the safe area.
 * Each window shape (phone, iPad) keeps its own layout.
 */
static void layout_path(char *out, size_t n)
{
#ifdef __ANDROID__
	const char *files =
		SDL_GetAndroidExternalStoragePath(); /* the app's files folder, beside run.args */
	snprintf(out, n, "%s/touch-layout.txt", files ? files : ".");
#else
	const char *home = getenv("HOME");
	snprintf(out, n, "%s/Documents/touch-layout.txt", home ? home : ".");
#endif
}

/* (strip) the landscape style for Touch Controller: Documents/touch-land.txt, "strip" (no file: the default) or "classic" */
static void land_path(char *out, size_t n)
{
#ifdef __ANDROID__
	const char *files = SDL_GetAndroidExternalStoragePath();
	snprintf(out, n, "%s/touch-land.txt", files ? files : ".");
#else
	const char *home = getenv("HOME");
	snprintf(out, n, "%s/Documents/touch-land.txt", home ? home : ".");
#endif
}

static int land_style(void)
{
	int v = SDL_GetAtomicInt(&g_land_style);
	if (v >= 0)
		return v;
	char path[1100], line[32] = "";
	land_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (f) {
		if (!fgets(line, sizeof line, f))
			line[0] = 0;
		fclose(f);
	}
	v = fu_strip_parse(line);
	SDL_SetAtomicInt(&g_land_style, v);
	return v;
}

/* (strip) set: 1 the strip, 0 classic (kept), -1 only asked; the style now. Lua's xi.panel.land_style, the Utility menu */
int touch_land_style(int set)
{
	if (set >= 0 && set != land_style()) {
		char path[1100];
		land_path(path, sizeof path);
		FILE *f = fopen(path, "w");
		if (f)
			fputs(set ? "strip\n" : "classic\n", f), fclose(f);
		SDL_SetAtomicInt(&g_land_style, set ? 1 : 0);
		fprintf(stderr, "[touch] Touch Controller turned: %s\n",
			set ? "the strip along the foot" :
			      "classic (discs and fans)");
	}
	return land_style();
}

/* The window in points (w, h), and g_scale for it */
static int window_points(SDL_Window *win, int *w, int *h)
{
	int cw = 0, ch = 0;
	*w = *h = 0;
	if (!win || !SDL_GetWindowSize(win, &cw, &ch) || cw <= 0 || ch <= 0)
		return 0;
#ifdef __ANDROID__
	/*
	 * Use the display's density, which SDL knows from the start. The
	 * window's own scale is 1 until after the first layout.
	 */
	float k = SDL_GetDisplayContentScale(SDL_GetDisplayForWindow(win));
	g_scale = k > 0.0f ? k : 1.0f;
#endif
	*w = (int)lroundf((float)cw / g_scale),
	*h = (int)lroundf((float)ch / g_scale);
#ifdef __ANDROID__
	int pw = SDL_GetAtomicInt(&g_dual.w), ph = SDL_GetAtomicInt(&g_dual.h);
	g_dual.on = pw > 0 && ph > 0 && *w > *h;
	if (g_dual.on) {
		g_dual.top = (float)*h;
		g_dual.k = (float)pw / (float)*w;
		*h += (int)lroundf((float)ph / g_dual.k);
	}
#endif
	return 1;
}

static void load_layout(void)
{
	char path[1100], line[128], shape[32];
	int g;
	float dx, dy;
	float frac;
	memset(g_off, 0, sizeof g_off);
	g_band_frac = BAND_FRAC;
	layout_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (!f)
		return;
	while (fgets(line, sizeof line, f))
		if (sscanf(line, "%31s %d %f %f", shape, &g, &dx, &dy) == 4 &&
		    !strcmp(shape, g_shape) && g > 0 && g < G_COUNT)
			g_off[g][0] = dx, g_off[g][1] = dy;
		else if (sscanf(line, "%31s band %f", shape, &frac) == 2 &&
			 !strcmp(shape, g_shape)) /* the band's share */
			g_band_frac = SDL_clamp(frac, BAND_MIN, BAND_MAX);
	fclose(f);
}

static void save_layout(void)
{
	char path[1100], line[128], shape[32], kept[4096] = "";
	layout_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (f) /* the other shapes' lines, as they were */
	{
		while (fgets(line, sizeof line, f))
			if (sscanf(line, "%31s", shape) == 1 &&
			    strcmp(shape, g_shape) &&
			    strlen(kept) + strlen(line) < sizeof kept)
				strcat(kept, line);
		fclose(f);
	}
	if (!(f = fopen(path, "w")))
		return;
	fputs(kept, f);
	for (int g = 1; g < G_COUNT; ++g)
		if (g_off[g][0] || g_off[g][1])
			fprintf(f, "%s %d %.4f %.4f\n", g_shape, g, g_off[g][0],
				g_off[g][1]);
	if (g_band_frac != BAND_FRAC)
		fprintf(f, "%s band %.4f\n", g_shape, g_band_frac);
	fclose(f);
}

/* --- FFXI's names for the controls ------------------------------------------------------------------
 * Each control is labelled by what it does in the game: the function the game's pad map (registry
 * padsin000, Config > Gamepad) gives its button. padsin000 is a function each, the button that does
 * it: under XInput 0 B, 1 X, 2 Y, 3 A, 4 right, 5 left, 6 up, 7 down, 8 LB, 9 LT, 11 RB, 12 RT,
 * 14 Start, 15 Back (host/modern.c). */
static const char *const FUNC_NAME[32] = {
	"Autorun", "Ctrl",     "View",	 "Alt",	     "Lock On", "Cancel",
	"Menu",	   "Confirm",  "Window", "Hide UI",  "Move",	"Move",
	"Logout",  NULL,       NULL,	 NULL,	     NULL,	NULL,
	NULL,	   NULL,       NULL,	 "Up",	     "Down",	"Left",
	"Right",   "Keyboard", "Move",	 "Shutdown", "NPC",	NULL,
	"Jump",	   "Map",
};
static int g_padsin[32];
static int g_npadsin;

static void read_pad_map(void)
{
	char v[256];
	g_npadsin = 0;
	if (!reg_get_string(
		    "HKEY_LOCAL_MACHINE\\SOFTWARE\\PlayOnlineUS\\SquareEnix\\FinalFantasyXI",
		    "padsin000", v, sizeof v))
		snprintf(
			v, sizeof v,
			"8,9,13,12,10,0,1,3,2,15,-1,-1,14,-33,-33,32,32,-36,-36,35,35,6,7,5,4,11,-1");
	for (char *p = v; *p && g_npadsin < 32;) {
		g_padsin[g_npadsin++] = (int)strtol(p, &p, 10);
		while (*p == ',' || *p == ' ')
			++p;
	}
}

/* the game's XInput number of a control's button (C_BUTTON: an SDL button; C_TRIGGER: an axis) */
static int xinput_code(enum Ctl ctl, int btn)
{
	if (ctl == C_TRIGGER)
		return btn == SDL_GAMEPAD_AXIS_LEFT_TRIGGER ? 9 : 12;
	if (padface_pos(btn) >=
	    0) /* a face button: its position's code (padface.h) */
		return PADFACE[padface_pos(btn)].code;
	switch (btn) {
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
	default:
		return -1;
	}
}

/* what the button does in the game; "-" when the map gives it nothing */
static const char *func_label(enum Ctl ctl, int btn)
{
	int code = xinput_code(ctl, btn);
	for (int f = 0; code >= 0 && f < g_npadsin; ++f)
		if (g_padsin[f] == code && FUNC_NAME[f])
			return FUNC_NAME[f];
	return "-";
}

/* a pad button labelled by its function */
static void add_fn(enum Ctl ctl, int btn, int kind, float x, float y, float hw,
		   float hh)
{
	const char *label = func_label(ctl, btn);
	add(ctl, btn, kind, 0, label, x, y, hw, hh);
	if (!strcmp(label, "Logout") ||
	    !strcmp(label, "Shutdown")) /* never by a stray tap: held */
		g_ctl[g_nctl - 1].hold = 1;
}

/* --- the macro set's names: the file the game last opened of USER/<id>/mcr*.dat (k32_io.c), 24
 * bytes of header then 20 macros of 380 bytes (4, 6 lines of 61, the name in 9, 1): 0-9 Ctrl 1-0,
 * 10-19 Alt 1-0 */
enum {
	MCR_SIZE = 7624,
	MCR_HEAD = 24,
	MCR_EACH = 380,
	MCR_NAME = 4 + 6 * 61,
};
static char g_mcr_name[20][10];
static int g_mcr_seen = -1;
static char g_mcr_path[1400];
static time_t g_mcr_mtime;
static off_t g_mcr_size;

/* the names again when the game opened another macro file, or the one it has changed (a macro edited) */
static int macro_names_update(void)
{
	char path[1400];
	int n = k32_last_macro_file(path, sizeof path);
	struct stat st;
	if (!n || stat(path, &st) != 0)
		return 0;
	if (n == g_mcr_seen && !strcmp(path, g_mcr_path) &&
	    st.st_mtime == g_mcr_mtime && st.st_size == g_mcr_size)
		return 0;
	g_mcr_seen = n, g_mcr_mtime = st.st_mtime, g_mcr_size = st.st_size;
	snprintf(g_mcr_path, sizeof g_mcr_path, "%s", path);
	memset(g_mcr_name, 0, sizeof g_mcr_name);
	FILE *f = fopen(path, "rb");
	unsigned char buf[MCR_SIZE];
	size_t got = f ? fread(buf, 1, sizeof buf, f) : 0;
	if (f)
		fclose(f);
	if (got < MCR_SIZE)
		return 1;
	for (int m = 0; m < 20; ++m) {
		const unsigned char *name =
			buf + MCR_HEAD + m * MCR_EACH + MCR_NAME;
		int k = 0;
		for (int i = 0; i < 8 && name[i]; ++i)
			g_mcr_name[m][k++] = name[i] >= 0x20 && name[i] < 0x7f ?
						     (char)name[i] :
						     '?';
		while (k > 0 && g_mcr_name[m][k - 1] == ' ')
			--k;
		g_mcr_name[m][k] = 0;
	}
	const char *base = strrchr(path, '/');
	fprintf(stderr,
		"[touch] macro set %s: Ctrl %s %s %s ... Alt %s %s %s ...\n",
		base ? base + 1 : path, g_mcr_name[0], g_mcr_name[1],
		g_mcr_name[2], g_mcr_name[10], g_mcr_name[11], g_mcr_name[12]);
	return 1;
}

/* the macro row's label for number key n (0: 1 ... 9: 0): its name in the set, else the number */
static const char *macro_label(int n)
{
	static const char *digits[10] = { "1", "2", "3", "4", "5",
					  "6", "7", "8", "9", "0" };
	const char *name = g_mcr_name[(g_macro_alt ? 10 : 0) + n];
	return name[0] ? name : digits[n];
}

/* A portrait window's panel under the game (display_fit.c), laid out as a PlayStation pad held
 * upright: along its top the macro row (Ctrl or Alt, then 1 to 0: the game's macro palettes), under
 * it L2 L1, Create, Chat (the chat line, with iOS's keyboard), Options and R1 R2; then the D-pad on
 * the left and the face buttons on the right with the two sticks between them, the move stick and the
 * camera's, Target above them. foot is the safe area's foot, py the panel's top, in points. */
static int g_matte; /* the portrait pad is laid out on the plate */
static float
	g_stick_zone; /* (matte) a thumb starts a stick this close to its well's centre, points */
#ifdef FFXI_IOS
/* (matte) the matte black pad (fu_matte.h): the look is on, no job skin over it, the pad drawn with its pictures */
int xi_gui_pad_skins(int set);
int xi_gui_pad_look(int set);
void ios_pad_strip_plate(int pw, int ph, const FmStripPart *p, int n); /* ios_main.c: the turned strip's picture */
void xi_panel_set_backing(const unsigned char *rgba, int w, int h); /* gui.cpp: the picture behind the band (NULL: none) */
static int g_mstrip; /* (matte) the strip laid out in the matte look */
static float g_mwell; /* its stick well's half-size, points */
void ios_pad_plate(float band_rows); /* ios_main.c: the plate's picture for a band this many of its rows tall */
static float g_full_w, g_full_h; /* the window, whole: the plate fills its width and stands on its real foot */
void xi_panel_set_plate(float band_rows);
void xi_panel_set_tabs(int show); /* gui.cpp: the band's tab row (matte: none) */
void xi_panel_set_keys(const float *cx, float cy, float r); /* gui.cpp: the quick keys' icons' places (r 0: none) */
int xi_panel_key_icon(int slot); /* that slot's key has an icon: its name moves aside */
static FuMatte g_mt;
static int matte_want(void)
{
	return xi_gui_pad_look(-1) && !xi_gui_pad_skins(-1) &&
	       !modern_fullui_pad_ios();
}
static void layout_matte(float sx, float sw, float foot)
{
	(void)sx, (void)sw, (void)foot; /* (the safe area's: the plate is the whole window's, as its picture is drawn) */
	FuMatte m = fu_matte(0.0f, g_full_w, g_full_h);
	sx = 0.0f, sw = g_full_w, foot = g_full_h;
	g_mt = m;
	float u = m.u;
	g_pad_k = sw / 466.0f;
	g_pad_slack = 0.0f;
	float ky = fm_y(&m, FM_KEY_Y);
	g_group = G_NONE; /* on the plate: nothing moves (the layout's editor leaves it be) */
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, GFX_TOUCH_PILL, 0,
	    "Run", fm_x(&m, FM_KEY_X[0]), ky, FM_KEY_HW * u, fmaxf(FM_KEY_HH * u, 20.0f));
	g_ctl[g_nctl - 1].hold = 1, g_ctl[g_nctl - 1].hold_ms = 300;
	for (int i = 1; i <= 3; ++i)
		add(C_UTIL, i, GFX_TOUCH_PILL, 0, NULL, fm_x(&m, FM_KEY_X[i]),
		    ky, FM_KEY_HW * u, fmaxf(FM_KEY_HH * u, 20.0f));
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", fm_x(&m, FM_TYPE_X),
	    fm_y(&m, FM_TYPE_Y), FM_TYPE_HW * u, fmaxf(FM_TYPE_HH * u, 22.0f));
	float cr = fmaxf(FM_CORNER_R * u, 20.0f); /* the corner's button is small: its touch a finger's */
	add(C_MORE, 0, GFX_TOUCH_PILL, 0, "\xe2\x80\xa2\xe2\x80\xa2\xe2\x80\xa2",
	    fmaxf(fm_x(&m, FM_MORE_X), sx + cr), fminf(fm_y(&m, FM_CORNER_Y), foot - cr), cr, cr);
	if (g_more) /* the pop-up: two rows of six over the glass's foot, as the crystal pad's */
	{
		float cell = (FM_W - 2.0f * FM_IN_X) / 6.0f, pw = cell * 0.44f * u,
		      ph = FM_KEY_HH * u, py2 = fm_y(&m, FM_BODY - FM_IN_FOOT) - ph - 4.0f,
		      py3 = py2 - 2.0f * ph - 6.0f, px[6];
		for (int i = 0; i < 6; ++i)
			px[i] = fm_x(&m, FM_IN_X + cell * ((float)i + 0.5f));
		int first = g_nctl;
		add(C_UTIL, 4, GFX_TOUCH_PILL, 0, NULL, px[0], py2, pw, ph);
		add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", px[1], py2, pw, ph);
		add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK, GFX_TOUCH_PILL, px[2], py2, pw, ph);
		add(C_LATCH, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, GFX_TOUCH_PILL, 0, "Ctrl", px[3], py2, pw, ph);
		add(C_LATCH, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, GFX_TOUCH_PILL, 0, "Alt", px[4], py2, pw, ph);
		add(C_MOUNT, 0, GFX_TOUCH_PILL, 0, "Mount", px[5], py2, pw, ph);
		add(C_SOUND, 0, GFX_TOUCH_PILL, 0, "Sound reset", px[4], py3, pw, ph);
		add(C_SOUND, 1, GFX_TOUCH_PILL, 0, "Mute", px[5], py3, pw, ph);
		add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI", px[0], py3, pw, ph);
		for (int i = first; i < g_nctl; ++i)
			g_ctl[i].pop = 1;
	}
	g_row_foot = fm_y(&m, FM_TYPE_Y) + FM_TYPE_HH * u;
	float cy = fm_y(&m, FM_PAD_Y), dx = fm_x(&m, FM_DPAD_X), fx = fm_x(&m, FM_FACE_X);
	g_disc[0] = (Disc){ dx, cy, FM_DPAD_R * u, G_DPAD };
	g_disc[1] = (Disc){ fx, cy, FM_FACE_R * u, G_FACE };
	float off = FM_DPAD_OFF * u, br = FM_DPAD_BR * u;
	g_group = G_DPAD;
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_UP, GFX_TOUCH_BUTTON, GFX_SYM_UP, NULL, dx, cy - off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_DOWN, GFX_TOUCH_BUTTON, GFX_SYM_DOWN, NULL, dx, cy + off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_LEFT, GFX_TOUCH_BUTTON, GFX_SYM_LEFT, NULL, dx - off, cy, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, GFX_TOUCH_BUTTON, GFX_SYM_RIGHT, NULL, dx + off, cy, br, br);
	g_group = G_FACE;
	off = FM_FACE_OFF * u, br = FM_FACE_BR * u;
	add_fn(C_BUTTON, PADFACE[PADFACE_TOP].sdl, GFX_TOUCH_PILL, fx, cy - off, br, br);
	add_fn(C_BUTTON, PADFACE[PADFACE_BOTTOM].sdl, GFX_TOUCH_PILL, fx, cy + off, br, br);
	add_fn(C_BUTTON, PADFACE[PADFACE_LEFT].sdl, GFX_TOUCH_PILL, fx - off, cy, br, br);
	add_fn(C_BUTTON, PADFACE[PADFACE_RIGHT].sdl, GFX_TOUCH_PILL, fx + off, cy, br, br);
	g_stick_r = g_rstick_r = fmaxf(FM_STICK_R * u, 22.0f), g_rstick = 1;
	g_stick_x = fm_x(&m, FM_STICK_LX), g_rstick_x = fm_x(&m, FM_STICK_RX);
	g_stick_y = g_rstick_y = fm_y(&m, FM_STICK_Y);
	g_group = G_NONE;
	g_stick_zone = fmaxf(g_stick_r * 1.6f, FM_WELL_R * u * 1.05f);
	g_readout = (SDL_FRect){ 0, 0, 0, 0 };
}
#endif

static void layout_portrait(float sx, float sw, float foot, float py,
			    float kfix)
{
#ifdef FFXI_IOS
	g_matte = matte_want() && g_full_w > 0.0f;
	if (g_matte) {
		layout_matte(sx, sw, foot);
		return;
	}
#endif
	float cx = sx + sw * 0.5f, H = foot - py;
	(void)cx;
	/* drawn for the Duo's cover screen's panel: 466 points wide, 183 high under the band */
	float k = fminf(H / 183.0f, sw / 466.0f);
	k = k < 0.6f ? 0.6f : k > 1.8f ? 1.8f : k;
	if (kfix >
	    0.0f) /* the band grew into the pad's spare height: the pad keeps its size */
		k = kfix;
	g_pad_k = k;
	float kr = k > 1.3f ? 1.3f : k;
	float rh = 13.0f * kr;
	/* the row along the top: Ctrl, Autorun, Hide UI, Type, Trusts, Alt (by the game's map); no Logout.
     * R1 does nothing in the game's map here: its place is the Trusts view's button */
	float ry = py + 4.0f + rh, u = sw / 466.0f;
#ifdef FFXI_IOS
	/* the crystal pad: six equal pills across (the picture's shape, 161 by 56 with its ornaments: the
     * body hw, the picture 1.12 of it) */
	float cell = sw / 6.0f, pw = cell * 0.44f, ph = pw * 1.12f / 2.875f;
	if (ph < 9.0f)
		ph = 9.0f;
	ry = py + 5.0f + ph;
	float px[6];
	for (int i = 0; i < 6; ++i)
		px[i] = sx + cell * (i + 0.5f);
	/* the utility row (Onzozo's "util" board): Run, held 300 ms (no stray Autorun), the first three slots
     * an addon fills (xi.panel.utility: the job's Sneak / Invisible / jigs...), Type (Onzozo: "exposed on
     * the front"), and the pop-up with the rest (the fourth slot, the warp item; Trusts, Hide UI, Ctrl
     * and Alt latched, Mount) */
	g_group = G_LEFT;
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, GFX_TOUCH_PILL, 0,
	    "Run", px[0], ry, pw, ph);
	g_ctl[g_nctl - 1].hold = 1, g_ctl[g_nctl - 1].hold_ms = 300;
	g_group = G_MENU;
	for (int i = 1; i <= 3; ++i)
		add(C_UTIL, i, GFX_TOUCH_PILL, 0, NULL, px[i], ry, pw, ph);
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", px[4], ry, pw, ph);
	g_group = G_RIGHT;
	add(C_MORE, 0, GFX_TOUCH_PILL, 0,
	    "\xe2\x80\xa2\xe2\x80\xa2\xe2\x80\xa2", px[5], ry, pw, ph);
	if (g_more) /* the pop-up: a row of six just above, over the band's foot */
	{
		float py2 = ry - 2.0f * ph - 6.0f;
		int first = g_nctl;
		g_group = G_NONE;
		add(C_UTIL, 4, GFX_TOUCH_PILL, 0, NULL, px[0], py2, pw,
		    ph); /* the warp item: the least used */
		add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", px[1], py2, pw,
		    ph);
		add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK, GFX_TOUCH_PILL, px[2],
		       py2, pw, ph);
		add(C_LATCH, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, GFX_TOUCH_PILL, 0,
		    "Ctrl", px[3], py2, pw, ph);
		add(C_LATCH, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, GFX_TOUCH_PILL, 0,
		    "Alt", px[4], py2, pw, ph);
		add(C_MOUNT, 0, GFX_TOUCH_PILL, 0, "Mount", px[5], py2, pw, ph);
		float py3 =
			py2 - 2.0f * ph -
			6.0f; /* the sound's two, a row above at the right */
		add(C_SOUND, 0, GFX_TOUCH_PILL, 0, "Sound reset", px[4], py3,
		    pw, ph);
		add(C_SOUND, 1, GFX_TOUCH_PILL, 0, "Mute", px[5], py3, pw, ph);
		add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI", px[0], py3, pw,
		    ph); /* (round 12) Full UI on / off, lit while on */
		for (int i = first; i < g_nctl; ++i)
			g_ctl[i].pop = 1;
	}
	rh = ph;
	g_row_foot = ry + ph;
#else
	g_group = G_LEFT;
	add_fn(C_TRIGGER, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, GFX_TOUCH_PILL,
	       sx + 36 * u, ry, 26 * u, rh);
	add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, GFX_TOUCH_PILL,
	       sx + 102 * u, ry, 34 * u, rh);
	g_group = G_MENU;
	add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK, GFX_TOUCH_PILL, sx + 192 * u,
	       ry, 32 * u, rh);
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", sx + 274 * u, ry, 32 * u, rh);
	g_group = G_RIGHT;
	add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", sx + 369 * u, ry, 29 * u,
	    rh);
	add_fn(C_TRIGGER, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, GFX_TOUCH_PILL,
	       sx + 430 * u, ry, 26 * u, rh);
#endif
	/* the two discs at the sides, as big as the height under the row allows */
	float top = ry + rh + 6.0f, bottom = 8.0f;
	float R = fminf((foot - bottom - top) * 0.5f, 60.0f * k);
	R = fminf(R, sw * 0.14f);
	if (R < 34.0f)
		R = 34.0f;
	g_pad_slack = fmaxf(
		0.0f,
		(foot - bottom) -
			(top +
			 2.0f * R)); /* the discs capped: room left under them */
	float cy = top + R;
	float dx = sx + 18.0f * u + R, fx = sx + sw - 18.0f * u - R;
	g_disc[0] = (Disc){ dx, cy, R, G_DPAD };
	g_disc[1] = (Disc){ fx, cy, R, G_FACE };
	float off = R * 0.62f, br = R * 0.3f;
	g_group = G_DPAD;
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_UP, GFX_TOUCH_BUTTON, GFX_SYM_UP,
	    NULL, dx, cy - off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_DOWN, GFX_TOUCH_BUTTON,
	    GFX_SYM_DOWN, NULL, dx, cy + off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_LEFT, GFX_TOUCH_BUTTON,
	    GFX_SYM_LEFT, NULL, dx - off, cy, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, GFX_TOUCH_BUTTON,
	    GFX_SYM_RIGHT, NULL, dx + off, cy, br, br);
	g_group = G_FACE;
	float fw = R * 0.42f, fh = R * 0.22f;
	add_fn(C_BUTTON, PADFACE[PADFACE_TOP].sdl, GFX_TOUCH_PILL, fx, cy - off,
	       fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_BOTTOM].sdl, GFX_TOUCH_PILL, fx,
	       cy + off, fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_LEFT].sdl, GFX_TOUCH_PILL, fx - off,
	       cy, fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_RIGHT].sdl, GFX_TOUCH_PILL, fx + off,
	       cy, fw, fh);
	/* the sticks between the discs, wide apart (thumbs never meet), Target above between them */
	float inl = dx + R, inr = fx - R, span = inr - inl;
	float sr = fminf(span * 0.2f, 32.0f * k);
	if (sr < 22.0f)
		sr = 22.0f;
	float sy = foot - bottom - sr - 4.0f;
	if (sy < cy)
		sy = cy;
	g_stick_r = sr, g_rstick_r = sr, g_rstick = 1;
	g_stick_x = inl + span * 0.21f, g_stick_y = sy;
	g_rstick_x = inr - span * 0.21f, g_rstick_y = sy;
	g_group = G_NONE;
#ifdef FFXI_IOS
	/* no Target (Onzozo: "useless"): in its place the readout box (xi.panel.readout), display only, from
     * under the utility row down to above the sticks' rings, between the discs */
	(void)kr;
	float rx0 = dx + R + 8.0f, rx1 = fx - R - 8.0f, ry0 = g_row_foot + 6.0f,
	      ry1 = sy - sr - 6.0f;
	if (rx1 - rx0 > 40.0f && ry1 - ry0 > 20.0f)
		g_readout = (SDL_FRect){ rx0, ry0, rx1 - rx0, ry1 - ry0 };
#else
	float ty = fminf(sy - sr - 6.0f - rh, top + rh);
	add(C_KEY, SDL_SCANCODE_F8, GFX_TOUCH_PILL, 0, "Target", sx + sw * 0.5f,
	    ty, 28 * kr, rh);
#endif
}

#ifdef FFXI_IOS
/* Landscape layout B, "thumb discs and fans" (Onzozo, 2026-12-02; landb-pending/HOST-SPEC.md): the game
 * whole; one see-through disc a thumb at the foot's corners (left: the move stick, the D-pad on its
 * rim; right: the camera, the face buttons on its rim; a drag is the stick, a tap or a hold on the rim
 * the button); the band a see-through panel the width of the foot, whose tiles xi_band lays out as
 * two fans of five round tiles around the discs and a strip between them (xi.panel.fan); Utility on
 * the strip's right end, its menu above. 678 by 466 points scaled by the width (k). */
#ifdef FFXI_IOS
static int g_float;
static int
	g_drawer; /* (round 14) Full UI's drawer model is laid out (layout_drawer) */
static SDL_FRect
	g_drawer_rect; /* the pad's drawer while it is up (points); w 0 shut */
static int touch_drawer_model(void)
{
	return g_drawer;
}
/* the addon that draws the drawer's handle has not drawn for 2 s (stopped, failed, unloaded): the drawer open */
static int touch_drawer_orphan(void)
{
	static int beats = -1;
	static Uint64 at;
	int b = xi_panel_drawer_beats();
	Uint64 now = SDL_GetTicks();
	if (b != beats)
		beats = b, at = now;
	return now - at > 2000;
}
/* (round 10) Full UI's floating layout in landscape (layout B's discs where they are, its fans of band pages gone):
 * the floating layer over the whole picture (down to iOS's keyboard while it is up: the compose bar on it), the
 * pad's parts and the safe area's sides told to the addon as places to keep clear of (xi.panel.avoid), Utility and
 * Type on the strip as ever, a lifted game window's popover between the discs */
static void layout_fan_float(int w, int h, float k)
{
	float d = g_density, kb = display_fit_keyboard(),
	      foot = kb > 0.0f ? (float)h - kb : (float)h;
	g_float = 1;
	g_band = (SDL_FRect){ 0, 0, 0, 0 };
	g_panel_top = foot;
	display_fit_set_floor(0.0f);
	xi_panel_set_float(1);
	xi_panel_set_safe_top(g_safe.y);
	xi_panel_set_rect(0.0f, 0.0f, (float)w * d, foot * d, d);
	xi_panel_set_band_h((int)(foot * d));
	xi_panel_set_readout(0, 0, 0, 0);
	xi_panel_set_area(0, 0, 0, 0);
	int n = 0;
	if (kb <= 0.0f) {
		/* the discs out to their rims' marks (1.6 R), the strip with Utility and Type */
		for (int i = 0; i < 2; ++i) {
			float r = g_fdisc[i].r * 1.6f;
			xi_panel_set_avoid(n++, g_fdisc[i].x - r,
					   g_fdisc[i].y - r, 2.0f * r,
					   (float)h - (g_fdisc[i].y - r));
		}
		xi_panel_set_avoid(n++, 240.0f * k, (float)h - 26.0f * k,
				   198.0f * k, 26.0f * k);
	}
	if (g_safe.x > 0.0f)
		xi_panel_set_avoid(n++, 0.0f, 0.0f, g_safe.x, (float)h);
	if (g_safe.x + g_safe.w < (float)w - 0.5f)
		xi_panel_set_avoid(n++, g_safe.x + g_safe.w, 0.0f,
				   (float)w - (g_safe.x + g_safe.w), (float)h);
	modern_fullui_float(1);
	/* a lifted window: between the discs (their rims' width in from each side), under the status bar, above the strip */
	float side = SDL_max(g_safe.x, 176.0f * k),
	      pw = SDL_min((float)w - 2.0f * side, 480.0f);
	float top = g_safe.y + 8.0f,
	      bot = foot - (kb > 0.0f ? 8.0f : 30.0f * k), R = bot - top;
	modern_fullui_room(R);
	float need = (float)modern_fullui_need(), ph = need > R ? R : need;
	int kind = modern_fullui_need_kind();
	/* (round 11) a talk and a short choice both at the foot, where the story card was (the thumbs' reach); a list in the middle */
	int alert_l = kind == MODERN_FU_TILES && modern_fullui_need_n() > 0 &&
		      modern_fullui_need_n() <= 3;
	float px = ((float)w - pw) * 0.5f,
	      py = (kind == MODERN_FU_TALK || alert_l) ? bot - ph :
							 top + (R - ph) * 0.5f;
	modern_fullui_band((int)(px * d), (int)(py * d), (int)(pw * d),
			   (int)(ph * d), d, need > 0.0f);
	if (kb > 0.0f)
		return;
	float sx0 = 240.0f * k, sy0 = (float)h - 24.0f * k, sw0 = 198.0f * k,
	      sh0 = 20.0f * k;
	g_group = G_NONE;
	add(C_MORE, 0, GFX_TOUCH_PILL, 0, "Utility", sx0 + sw0 - 23.0f * k,
	    sy0 + sh0 * 0.5f, 21.0f * k, 8.0f * k);
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", sx0 + sw0 - 63.0f * k,
	    sy0 + sh0 * 0.5f, 16.0f * k, 8.0f * k);
}
#endif

static void layout_fan(int w, int h)
{
	float k = (float)w / 678.0f;
	g_fk = k;
	g_land = 1, g_fan = 1;
	xi_panel_set_land(1), xi_panel_set_fan(1);
	float ph = 232.0f * k,
	      py = (float)h -
		   ph; /* 232: the fans' top tiles inside it (Onzozo: the fans further out) */
	if (xi_panel_pages() > 0)
		g_band = (SDL_FRect){ 0, py, (float)w, ph };
	float d = g_density;
	xi_panel_set_rect(g_band.x * d, g_band.y * d, g_band.w * d,
			  g_band.h * d, g_band.h > 0 ? d : 1.0f);
	xi_panel_set_area((int)(g_band.x * d), (int)(g_band.y * d),
			  (int)(g_band.w * d), (int)(g_band.h * d));
	g_fdisc[0].x = 93.0f * k, g_fdisc[0].y = (float)h - 82.0f * k,
	g_fdisc[0].r = 50.0f * k;
	g_fdisc[1].x = (float)w - 93.0f * k, g_fdisc[1].y = g_fdisc[0].y,
	g_fdisc[1].r = 50.0f * k;
	/* the sticks the discs become: their reach the disc's; the old floating stick nowhere */
	g_stick_r = g_rstick_r = 50.0f * k, g_rstick = 0;
	g_stick_x = g_stick_y = -10000.0f;
#ifdef FFXI_IOS
	for (int i = 0; i < 6; ++i)
		xi_panel_set_avoid(i, 0, 0, 0, 0);
	if (modern_fullui_floating()) {
		layout_fan_float(w, h, k);
		return;
	}
#endif
	if (g_band.h <= 0)
		return;
	/* Utility: the strip's right 46k; its 3 by 3 menu above the strip */
	float sx0 = 240.0f * k, sy0 = (float)h - 24.0f * k, sw0 = 198.0f * k,
	      sh0 = 20.0f * k;
	g_group = G_NONE;
	add(C_MORE, 0, GFX_TOUCH_PILL, 0, "Utility", sx0 + sw0 - 23.0f * k,
	    sy0 + sh0 * 0.5f, 21.0f * k, 8.0f * k);
	/* Type beside it on the strip (Onzozo: "exposed on the front"); xi_land leaves the strip's right 84 */
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", sx0 + sw0 - 63.0f * k,
	    sy0 + sh0 * 0.5f, 16.0f * k, 8.0f * k);
	if (g_more) {
		float cw = sw0 / 3.0f, hw = cw * 0.5f - 3.0f * k,
		      hh = 10.5f * k;
		int first = g_nctl;
		for (int i = 0; i < 9; ++i) {
			float x = sx0 + cw * (float)(i % 3) + cw * 0.5f,
			      y = sy0 - 14.0f * k -
				  (float)(2 - i / 3) * 25.0f * k;
			if (i ==
			    0) /* Sound reset, a row above the menu's top (Mute in Type's old place) */
				add(C_SOUND, 0, GFX_TOUCH_PILL, 0,
				    "Sound reset", x, y - 25.0f * k, hw, hh);
			if (i ==
			    2) /* (round 12) Full UI on / off, above the menu's right column, lit while on */
				add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI", x,
				    y - 25.0f * k, hw, hh);
			if (i == 1 &&
			    modern_fullui() <=
				    0) /* (strip) Touch Controller's strip along the foot, above the middle column */
				add(C_SOUND, 3, GFX_TOUCH_PILL, 0, "Strip pad",
				    x, y - 25.0f * k, hw, hh);
			if (i <= 4)
				add(C_UTIL, i, GFX_TOUCH_PILL, 0,
				    i == 0 ? "Run" : NULL, x, y, hw, hh);
			else if (i ==
				 5) /* Type is on the strip / the bar now */
				add(C_SOUND, 1, GFX_TOUCH_PILL, 0, "Mute", x, y,
				    hw, hh);
			else if (i == 6)
				add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", x,
				    y, hw, hh);
			else if (i == 7)
				add(C_MOUNT, 0, GFX_TOUCH_PILL, 0, "Mount", x,
				    y, hw, hh);
			else
				add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK,
				       GFX_TOUCH_PILL, x, y, hw, hh);
		}
		for (int i = first; i < g_nctl; ++i)
			g_ctl[i].pop = 1;
	}
}

/* layout B: the panel's part of the screen, where its fingers go (the ten fan slots, the strip left of
 * Utility); anything else on the panel's rectangle falls through to the discs and the camera */
static int fan_hit(float x, float y)
{
	if (!g_fan || g_band.h <= 0)
		return 0;
	float k = g_fk, sr = 24.0f * k + 4.0f;
	/* xi_land's FAN_R / FAN_ANGLES (Onzozo: "move them outside of the circles more"): change both */
	static const float A[5] = { 84, 114, 144, 174, 204 };
	for (int d = 0; d < 2; ++d)
		for (int i = 0; i < 5; ++i) {
			float a = A[i] * (float)M_PI / 180.0f,
			      cx = g_fdisc[d].x, cy = g_fdisc[d].y;
			float px = d == 1 ? cx + 124.0f * k * cosf(a) :
					    cx - 124.0f * k * cosf(a),
			      py = cy - 124.0f * k * sinf(a);
			if ((x - px) * (x - px) + (y - py) * (y - py) <=
			    sr * sr)
				return 1;
		}
	int w = 0, h = 0;
	if (!g_win || !window_points(g_win, &w, &h))
		return 0;
	float sx0 = 240.0f * k, sy0 = (float)h - 24.0f * k,
	      sw0 = 198.0f * k - 46.0f * k, sh0 = 20.0f * k;
	return x >= sx0 && x < sx0 + sw0 && y >= sy0 && y < sy0 + sh0;
}

/* layout B: the disc under a point (out to 1.60 x its radius, the rim zone's edge: the D-pad / face marks sit
 * at 1.22 R, outside the circle), or -1. The fan tiles are hit first where they overlap. */
static int fan_disc(float x, float y)
{
	for (int d = 0; d < 2 && g_fan; ++d) {
		float dx = x - g_fdisc[d].x, dy = y - g_fdisc[d].y,
		      r = g_fdisc[d].r * 1.60f;
		if (g_fdisc[d].r > 0.0f && dx * dx + dy * dy <= r * r)
			return d;
	}
	return -1;
}

/* layout B: the button of the rim's quarter a finger landed on (left: the D-pad; right: the face
 * buttons), or -1 in the centre zone (inside 0.45 R: the stick) */
static int fan_button(int d, float x, float y)
{
	float dx = x - g_fdisc[d].x, dy = y - g_fdisc[d].y;
	if (dx * dx + dy * dy < (0.45f * g_fdisc[d].r) * (0.45f * g_fdisc[d].r))
		return -1;
	int across = fabsf(dx) > fabsf(dy);
	if (d == 0)
		return across ? (dx > 0 ? SDL_GAMEPAD_BUTTON_DPAD_RIGHT :
					  SDL_GAMEPAD_BUTTON_DPAD_LEFT) :
				(dy > 0 ? SDL_GAMEPAD_BUTTON_DPAD_DOWN :
					  SDL_GAMEPAD_BUTTON_DPAD_UP);
	return PADFACE[across ? (dx > 0 ? PADFACE_RIGHT : PADFACE_LEFT) :
				(dy > 0 ? PADFACE_BOTTOM : PADFACE_TOP)]
		.sdl;
}


/* Landscape (Onzozo's mockup L5, drawn for the Duo's cover screen on its side, 678 by 466 points; any
 * other size scaled to it): the game edge to edge; the D-pad and the face disc low at the sides, the
 * two sticks see-through over the game's chat log (move, tapped: Heal)
 * and its party list (camera, tapped: first person); the addons' band a panel at the foot's middle
 * (xi_band draws its bar and a 6-column page there), Utility on its bar opening a menu above it (Run, the
 * utility addon's slots, Type, Trusts, Mount, Hide UI) that fires on a tap. No utility row, no pills
 * along the top. */
static void layout_landscape(int w, int h)
{
	float kx = (float)w / 678.0f, ky = (float)h / 466.0f, k = fminf(kx, ky);
#define LX(v) ((v) * kx)
#define LY(v) ((v) * ky)
	g_land = 1;
	xi_panel_set_land(1);
	/* the band */
	if (xi_panel_pages() > 0)
		g_band = (SDL_FRect){ LX(250.0f), LY(336.0f),
				      LX(576.0f) - LX(250.0f),
				      (float)h - LY(336.0f) }; /* from the
                                                                         * chat log to the party list, bar and two rows (Onzozo) */
	float d = g_density;
	xi_panel_set_rect(g_band.x * d, g_band.y * d, g_band.w * d,
			  g_band.h * d, g_band.h > 0 ? d : 1.0f);
	xi_panel_set_area((int)(g_band.x * d), (int)(g_band.y * d),
			  (int)(g_band.w * d), (int)(g_band.h * d));
	/* the discs and their buttons, as in portrait */
	float R = 44.0f * k, off = R * 0.62f, br = R * 0.3f;
	float dx = LX(70.0f), fx = LX(608.0f),
	      cy = LY(190.0f); /* above the game's command menu at the left edge (Onzozo) */
	/* the face disc bigger (Onzozo: "bigger and easier to hit"), a little higher to keep clear of its stick;
     * a touch anywhere in a button's quarter of it is that button (hit's disc rule) */
	float FR = 52.0f * k, fcy = LY(184.0f), foff = FR * 0.62f;
	g_disc[0] = (Disc){ dx, cy, R, G_DPAD };
	g_disc[1] = (Disc){ fx, fcy, FR, G_FACE };
	g_group = G_DPAD;
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_UP, GFX_TOUCH_BUTTON, GFX_SYM_UP,
	    NULL, dx, cy - off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_DOWN, GFX_TOUCH_BUTTON,
	    GFX_SYM_DOWN, NULL, dx, cy + off, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_LEFT, GFX_TOUCH_BUTTON,
	    GFX_SYM_LEFT, NULL, dx - off, cy, br, br);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, GFX_TOUCH_BUTTON,
	    GFX_SYM_RIGHT, NULL, dx + off, cy, br, br);
	g_group = G_FACE;
	float fw = FR * 0.42f, fh = FR * 0.22f;
	add_fn(C_BUTTON, PADFACE[PADFACE_TOP].sdl, GFX_TOUCH_PILL, fx,
	       fcy - foff, fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_BOTTOM].sdl, GFX_TOUCH_PILL, fx,
	       fcy + foff, fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_LEFT].sdl, GFX_TOUCH_PILL, fx - foff,
	       fcy, fw, fh);
	add_fn(C_BUTTON, PADFACE[PADFACE_RIGHT].sdl, GFX_TOUCH_PILL, fx + foff,
	       fcy, fw, fh);
	g_group = G_NONE; /* no Target (Onzozo: "useless") */
	/* the sticks, see-through over the chat log and the party list */
	g_stick_r = g_rstick_r = 46.0f * k, g_rstick = 1;
	/* staggered as on a PlayStation pad: each stick below the disc and toward the middle, about 24 pt
     * clear of it (Onzozo: stacked straight under, they were too close) */
	g_stick_x = LX(130.0f), g_stick_y = LY(400.0f);
	g_rstick_x = LX(544.0f), g_rstick_y = LY(400.0f);
	if (g_band.h <= 0)
		return;
	/* Utility on the band's bar, its right end; the menu above the bar while it is open */
	float bar = 22.0f * k;
	add(C_MORE, 0, GFX_TOUCH_PILL, 0, "Utility",
	    g_band.x + g_band.w - 24.0f * k, g_band.y + bar * 0.5f, 21.0f * k,
	    8.0f * k);
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type",
	    g_band.x + g_band.w - 64.0f * k, g_band.y + bar * 0.5f, 16.0f * k,
	    8.0f * k); /* (Onzozo: on the front) */
	if (g_more) {
		float cw = g_band.w / 3.0f,
		      rows[3] = { g_band.y - 67.0f * k, g_band.y - 42.0f * k,
				  g_band.y - 17.0f * k };
		float hw = cw * 0.5f - 3.0f * k, hh = 10.5f * k;
		int first = g_nctl;
		for (int i = 0; i < 9; ++i) {
			float x = g_band.x + cw * (float)(i % 3) + cw * 0.5f,
			      y = rows[i / 3];
			if (i ==
			    0) /* Sound reset, a row above the menu's top (Mute in Type's old place) */
				add(C_SOUND, 0, GFX_TOUCH_PILL, 0,
				    "Sound reset", x, y - 25.0f * k, hw, hh);
			if (i ==
			    2) /* (round 12) Full UI on / off, above the menu's right column, lit while on */
				add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI", x,
				    y - 25.0f * k, hw, hh);
			if (i <=
			    4) /* Run, the addon's three slots, the warp item */
				add(C_UTIL, i, GFX_TOUCH_PILL, 0,
				    i == 0 ? "Run" : NULL, x, y, hw, hh);
			else if (i ==
				 5) /* Type is on the strip / the bar now */
				add(C_SOUND, 1, GFX_TOUCH_PILL, 0, "Mute", x, y,
				    hw, hh);
			else if (i == 6)
				add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", x,
				    y, hw, hh);
			else if (i == 7)
				add(C_MOUNT, 0, GFX_TOUCH_PILL, 0, "Mount", x,
				    y, hw, hh);
			else
				add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK,
				       GFX_TOUCH_PILL, x, y, hw, hh);
		}
		for (int i = first; i < g_nctl; ++i)
			g_ctl[i].pop = 1;
	}
#undef LX
#undef LY
}

/* (strip) Touch Controller turned, the strip (fu_strip.h): the picture above it (display_fit_set_strip, set by layout),
 * along the foot the move stick's zone, the D-pad (an upside-down T), the band's panel (its tiles one row: xi_strip.lua),
 * the face buttons 2 x 2 and Utility over Type; every target 44 points or more. The Utility menu over the picture's
 * foot at the right, a tap each (as landscape's). */
static int kraken_want(void); /* (hot-host, below) */
int ios_kraken_art(void); /* ios_main.c */
int xi_gui_pad_skins(
	int set); /* (hot-strip) gui.cpp: job pad skins on / off, -1 asks */
int xi_gui_pad_look(int set); /* (matte) gui.cpp: the matte black pad on / off, -1 asks */
static void layout_strip(int w, int h, float sx, float sw)
{
	FuStrip *s = &g_sl;
	fu_strip_layout((float)w, (float)h, sx, sw, s);
	g_strip = 1;
	{
		int m = matte_want();
		if (g_mstrip && !m) /* the look left: the band's picture with it */
			xi_panel_set_backing(NULL, 0, 0), ios_pad_strip_plate(0, 0, NULL, 0);
		g_mstrip = m;
	}
	xi_panel_set_land(1), xi_panel_set_fan(0), xi_panel_set_strip(1);
	g_panel_top = s->top;
	g_rstick = 0, g_stick_r = s->stick_r;
	g_stick_x = s->stick.x + s->stick.w * 0.5f,
	g_stick_y = s->stick.y + s->stick.h * 0.5f;
	if (xi_panel_pages() > 0)
		g_band = (SDL_FRect){ s->band.x, s->band.y, s->band.w,
				      s->band.h };
	float d = g_density;
	xi_panel_set_rect(g_band.x * d, g_band.y * d, g_band.w * d,
			  g_band.h * d, g_band.h > 0 ? d : 1.0f);
	xi_panel_set_area(
		0, (int)(s->top * d), (int)((float)w * d),
		(int)(s->h * d)); /* the backdrop's picture: the whole strip */
	static const int DB[4] = { SDL_GAMEPAD_BUTTON_DPAD_UP,
				   SDL_GAMEPAD_BUTTON_DPAD_DOWN,
				   SDL_GAMEPAD_BUTTON_DPAD_LEFT,
				   SDL_GAMEPAD_BUTTON_DPAD_RIGHT };
	static const int DS[4] = { GFX_SYM_UP, GFX_SYM_DOWN, GFX_SYM_LEFT,
				   GFX_SYM_RIGHT };
	const int FB[4] = { PADFACE[PADFACE_TOP].sdl,
			    PADFACE[PADFACE_BOTTOM].sdl,
			    PADFACE[PADFACE_LEFT].sdl,
			    PADFACE[PADFACE_RIGHT].sdl };
#define MID(r) \
	(r).x + (r).w * 0.5f, (r).y + (r).h * 0.5f, (r).w * 0.5f, (r).h * 0.5f
	g_group = G_NONE;
	for (int k = 0; k < 4; ++k)
		add(C_BUTTON, DB[k], GFX_TOUCH_BUTTON, DS[k], NULL,
		    MID(s->dpad[k]));
	for (int k = 0; k < 4; ++k)
		add_fn(C_BUTTON, FB[k], GFX_TOUCH_PILL, MID(s->face[k]));
	add(C_MORE, 0, GFX_TOUCH_PILL, 0, "Utility", MID(s->util));
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", MID(s->type));
	if (kraken_want()) /* (hot-strip) back to Full UI: the Kraken's emblem over "Full UI", the D-pad's top-left corner (layout_kraken
                        * puts no floating one while the strip is up) */
	{
		ios_kraken_art();
		add(C_KRAKEN, 0, GFX_TOUCH_ART, GFX_ART_KRAKEN, "Kraken UI",
		    MID(s->fullui));
	}
#undef MID
	if (g_more) /* the menu: three columns over the picture's foot at the right, rows of 44 points */
	{
		float cw = fminf(104.0f, (sw - 16.0f) / 3.0f),
		      hw = cw * 0.5f - 3.0f, hh = 22.0f,
		      x0 = sx + sw - 3.0f * cw;
		float y2 = s->top - 8.0f - hh; /* the menu's last row */
		int first = g_nctl;
		for (int i = 0; i < 9; ++i) {
			float x = x0 + cw * (float)(i % 3) + cw * 0.5f,
			      y = y2 - (float)(2 - i / 3) * 48.0f;
			if (i ==
			    0) /* Sound reset, a row above the menu's top */
				add(C_SOUND, 0, GFX_TOUCH_PILL, 0,
				    "Sound reset", x, y - 48.0f, hw, hh);
			if (i ==
			    1) /* (strip) back to the layout before: the discs and the fans */
				add(C_SOUND, 3, GFX_TOUCH_PILL, 0,
				    "Classic pad", x, y - 48.0f, hw, hh);
			if (i == 2) /* Full UI on / off, lit while on */
				add(C_SOUND, 2, GFX_TOUCH_PILL, 0, "Kraken UI", x,
				    y - 48.0f, hw, hh);
			if (i <= 4)
				add(C_UTIL, i, GFX_TOUCH_PILL, 0,
				    i == 0 ? "Run" : NULL, x, y, hw, hh);
			else if (i == 5)
				add(C_SOUND, 1, GFX_TOUCH_PILL, 0, "Mute", x, y,
				    hw, hh);
			else if (i == 6)
				add(C_TRUSTS, 0, GFX_TOUCH_PILL, 0, "Trusts", x,
				    y, hw, hh);
			else if (i == 7)
				add(C_MOUNT, 0, GFX_TOUCH_PILL, 0, "Mount", x,
				    y, hw, hh);
			else
				add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK,
				       GFX_TOUCH_PILL, x, y, hw, hh);
		}
		for (int i = first; i < g_nctl; ++i)
			g_ctl[i].pop = 1;
	}
}
#else
#define g_float 0
static int fan_hit(float x, float y)
{
	(void)x, (void)y;
	return 0;
}
#endif

/* A tapped button lets go after a short hold, so the game sees the press. */
static Uint32 SDLCALL fan_release(void *data, SDL_TimerID timer,
				  Uint32 interval)
{
	(void)timer, (void)interval;
	int b = (int)(intptr_t)data;
	SDL_LockMutex(g_lock);
	g_down[b] = 0, want_button(b, false);
	SDL_UnlockMutex(g_lock);
	return 0;
}

/* g_float (above layout_fan): Full UI's floating layout is up (layout_float): the band's rect is the picture's, not a band */
#ifdef FFXI_IOS
/* Full UI's floating layout (layout, portrait): the band laid out as ever has given the pad its place;
 * now the picture goes down to the pad's top (g_band's foot), the panel is a see-through layer over all
 * of the picture (its fingers only on what Lua says it drew there, xi_panel_hit), and a game window
 * lifted onto it is a popover sized to its rows (modern_fullui_need), a talk a card at the foot, a short
 * choice an alert in the middle */
static void layout_float(float sx, float sy, float sw, int h)
{
	float d = g_density, ptop = g_band.y + g_band.h;
	g_float = 1;
	g_panel_top = ptop;
	display_fit_set_floor(ptop);
	g_band = (SDL_FRect){ sx, 0.0f, sw, ptop };
	xi_panel_set_float(1);
	xi_panel_set_safe_top(
		sy); /* (round 8) the floating layer's stacks start under it */
	xi_panel_set_rect(sx * d, 0.0f, sw * d, (float)h * d, d);
	xi_panel_set_band_h((int)(ptop * d));
	if (g_readout.h > 0 && !g_hidden)
		xi_panel_set_readout((int)((g_readout.x - sx) * d),
				     (int)(g_readout.y * d),
				     (int)(g_readout.w * d),
				     (int)(g_readout.h * d));
	else
		xi_panel_set_readout(0, 0, 0, 0);
	xi_panel_set_area(0, (int)(ptop * d), (int)((sx + sw) * d),
			  (int)(((float)h - ptop) * d));
	/* the popover: under the status bar, above the pad, 8 points in from the edges */
	float top = sy + 8.0f, bot = ptop - 8.0f, R = bot - top;
	int kind = modern_fullui_need_kind(), n = modern_fullui_need_n();
	float need = (float)modern_fullui_need();
	int narrow = sw < 520.0f;
	/* round 5: as wide as its captions need (modern_fullui_need_w), at most 3/4 of the cover's width (the
     * picture's left edge stays in sight) and 0.62 of the inner screen's, 200 at least */
	float cap = narrow ? roundf(sw * 0.75f) : roundf(sw * 0.62f),
	      nw = (float)modern_fullui_need_w();
	float pw = nw > 0.0f ? SDL_max(200.0f, SDL_min(cap, nw)) : cap;
	int alert = kind == MODERN_FU_TILES && n > 0 &&
		    n <= 3; /* yes / no: a card in the middle */
	if (kind == MODERN_FU_TALK)
		pw = narrow ? sw - 16.0f : roundf(sw * 0.72f);
	else if (alert)
		pw = SDL_min(sw - 32.0f, 320.0f);
	modern_fullui_float(1);
	modern_fullui_room(R);
	float ph = need > R ? R : need, px = sx + sw - 8.0f - pw, py = bot - ph;
	if (kind == MODERN_FU_TALK)
		px = sx + (sw - pw) * 0.5f;
	else if (alert) /* (round 11) at the foot, where the story card was: the question the NPC just asked, its choices under it */
		px = sx + (sw - pw) * 0.5f, py = bot - ph;
	modern_fullui_band((int)(px * d), (int)(py * d), (int)(pw * d),
			   (int)(ph * d), d, need > 0.0f);
}

/* (step B) Full UI's floating layout while iOS's keyboard is up: the layer from the top down to the keyboard
 * (the addon's H: its compose bar sits on it), the picture down to the compose bar's top (the bar's 44 points
 * and 8 above and under it), no pad controls; fingers on the layer only where it drew (g_panel_top: the keys
 * are iOS's own) */
enum { FU_COMPOSE_ROOM = 60 };
static void layout_float_typing(float sx, float sy, float sw, int h, float kb)
{
	float d = g_density, ktop = (float)h - kb;
	g_float = 1;
	g_panel_top = ktop;
	g_band = (SDL_FRect){ sx, 0.0f, sw, ktop };
	display_fit_set_floor((
		float)h); /* (round 17, Onzozo: "it doesn't smush the page, it just covers the page") the picture
                                      * whole: iOS's keyboard and our bar cover its foot, as in any app */
	xi_panel_set_float(1);
	xi_panel_set_safe_top(sy);
	xi_panel_set_rect(sx * d, 0.0f, sw * d, ktop * d, d);
	xi_panel_set_band_h((int)(ktop * d));
	xi_panel_set_readout(0, 0, 0, 0);
	xi_panel_set_area(0, 0, 0, 0);
	modern_fullui_float(1);
	modern_fullui_room(ktop - FU_COMPOSE_ROOM - sy - 16.0f);
	modern_fullui_band(0, 0, 0, 0, d, 0);
}
#endif

#ifdef FFXI_IOS
/* (round 14) Full UI's drawer model (Onzozo, 7 Dec: "the face and directional buttons a floating drawer that slides up
 * from the bottom when wanted via a toggle, the rest of the game just touch and left and right side of screen
 * invisible sticks"; and in portrait too, no utility row): the picture the whole window in either orientation, the
 * floating layer over all of it (its fingers only where it drew, xi_panel_hit); a finger anywhere else is the game's -
 * on the left half the move stick, floating from where it landed, on the right half the camera, a quick tap a click
 * (the game's targets). The D-pad and the face buttons only while the addon has the drawer open (xi.panel.drawer):
 * two discs at the ends of a drawer along the safe area's foot, its middle the addon's (its band sits on top of it).
 * The addon draws the drawer's glass and its handle; the drawer's rect is told back (xi_panel_set_drawer_up) and is
 * a place the layer's elements keep clear of (xi.panel.avoid). */
static void layout_drawer(int w, int h, float sx, float sy, float sw, float sh,
			  int open)
{
	float d = g_density, kb = display_fit_keyboard();
	int portrait = h > w;
	g_nctl = 0;
	g_drawer = 1;
	g_land = 0, g_fan = 0, g_rstick = 0, g_row_foot = 0;
	g_readout = (SDL_FRect){ 0, 0, 0, 0 };
	g_drawer_rect = (SDL_FRect){ 0, 0, 0, 0 };
	memset(g_disc, 0, sizeof g_disc);
	for (int i = 0; i < 6; ++i)
		xi_panel_set_avoid(i, 0, 0, 0, 0);
	if (kb > 0.0f && portrait &&
	    (float)h - kb >
		    sy + 120.0f) /* typing upright: as before (the compose bar over the keys) */
	{
		layout_float_typing(
			sx, sy, sw, h,
			kb); /* (the addon lays out for typing as before: no drawer told) */
		return;
	}
	float foot = kb > 0.0f ? (float)h - kb : (float)h;
	g_float = 1;
	g_panel_top = foot;
	g_band = (SDL_FRect){ 0, 0, (float)w, foot };
	/* the picture whole (display_fit_panel_top: no split); (round 15) turned with the keyboard up, down to the compose
     * bar's room above it (display_fit_land_floor), so the keys never hide the character and nothing is under them */
	display_fit_set_floor((
		float)h); /* (round 17) typing too: the keyboard covers the picture, the picture never resized */
	xi_panel_set_float(1);
	xi_panel_set_safe_top(sy);
	xi_panel_set_rect(0.0f, 0.0f, (float)w * d, foot * d, d);
	xi_panel_set_band_h((int)(foot * d));
	xi_panel_set_readout(0, 0, 0, 0);
	xi_panel_set_area(0, 0, 0, 0);
	int na = 0;
	if (sx >
	    0.5f) /* the safe area's sides (turned: the island, the corners) */
		xi_panel_set_avoid(na++, 0.0f, 0.0f, sx, (float)h);
	if (sx + sw < (float)w - 0.5f)
		xi_panel_set_avoid(na++, sx + sw, 0.0f, (float)w - (sx + sw),
				   (float)h);
	float bottom = sy + sh; /* above the home indicator */
	if (open && kb <= 0.0f) {
		float R = portrait ? SDL_clamp(sw * 0.115f, 40.0f, 54.0f) :
				     SDL_clamp(sh * 0.15f, 42.0f, 56.0f);
		float dh = 2.0f * R + 20.0f,
		      dw = portrait ? sw - 12.0f : SDL_min(sw - 12.0f, 760.0f);
		float dx0 = sx + (sw - dw) * 0.5f, dy0 = bottom - dh - 4.0f;
		g_drawer_rect = (SDL_FRect){ dx0, dy0, dw, dh };
		/* (round 15) two floating clusters, not a slab: the places kept clear are the discs' ends only; the middle is
         * the picture's (the layer draws nothing there, so a finger there is a stick, as anywhere else) */
		xi_panel_set_avoid(na++, dx0, dy0, 2.0f * R + 20.0f,
				   (float)h - dy0);
		xi_panel_set_avoid(na++, dx0 + dw - (2.0f * R + 20.0f), dy0,
				   2.0f * R + 20.0f, (float)h - dy0);
		float cy = dy0 + dh * 0.5f, dx = dx0 + 10.0f + R,
		      fx = dx0 + dw - 10.0f - R;
		g_disc[0] = (Disc){ dx, cy, R, G_DPAD };
		g_disc[1] = (Disc){ fx, cy, R, G_FACE };
		float off = R * 0.62f, br = R * 0.3f;
		g_group = G_DPAD;
		add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_UP, GFX_TOUCH_BUTTON,
		    GFX_SYM_UP, NULL, dx, cy - off, br, br);
		add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_DOWN, GFX_TOUCH_BUTTON,
		    GFX_SYM_DOWN, NULL, dx, cy + off, br, br);
		add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_LEFT, GFX_TOUCH_BUTTON,
		    GFX_SYM_LEFT, NULL, dx - off, cy, br, br);
		add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, GFX_TOUCH_BUTTON,
		    GFX_SYM_RIGHT, NULL, dx + off, cy, br, br);
		g_group = G_FACE;
		float fw = R * 0.42f, fh = R * 0.22f;
		add_fn(C_BUTTON, PADFACE[PADFACE_TOP].sdl, GFX_TOUCH_PILL, fx,
		       cy - off, fw, fh);
		add_fn(C_BUTTON, PADFACE[PADFACE_BOTTOM].sdl, GFX_TOUCH_PILL,
		       fx, cy + off, fw, fh);
		add_fn(C_BUTTON, PADFACE[PADFACE_LEFT].sdl, GFX_TOUCH_PILL,
		       fx - off, cy, fw, fh);
		add_fn(C_BUTTON, PADFACE[PADFACE_RIGHT].sdl, GFX_TOUCH_PILL,
		       fx + off, cy, fw, fh);
		g_group = G_NONE;
	}
	xi_panel_set_drawer_up(kb <= 0.0f, g_drawer_rect.x, g_drawer_rect.y,
			       g_drawer_rect.w, g_drawer_rect.h);
	/* the sticks: floating, invisible at rest (draw: a faint ring under the thumb) */
	g_stick_r = g_rstick_r = 56.0f;
	g_stick_x = g_stick_y = -10000.0f;
	modern_fullui_float(1);
	/* a lifted game window: under the status bar, above the drawer (or the foot); upright at the right as before,
     * turned in the middle; a talk and a short choice at the foot */
	float top = sy + 8.0f,
	      bot = (g_drawer_rect.w > 0.0f ?
			     g_drawer_rect.y :
			     (kb > 0.0f ? foot : bottom - 44.0f)) -
		    8.0f;
	float R2 = bot - top;
	modern_fullui_room(R2);
	int kind = modern_fullui_need_kind(), n = modern_fullui_need_n();
	float need = (float)modern_fullui_need(), ph = need > R2 ? R2 : need;
	int narrow = sw < 520.0f,
	    alert = kind == MODERN_FU_TILES && n > 0 && n <= 3;
	float cap = narrow ? roundf(sw * 0.75f) :
			     roundf(sw * (portrait ? 0.62f : 0.5f)),
	      nw = (float)modern_fullui_need_w();
	float pw = nw > 0.0f ? SDL_max(200.0f, SDL_min(cap, nw)) : cap;
	if (kind == MODERN_FU_TALK)
		pw = narrow ? sw - 16.0f : SDL_min(roundf(sw * 0.72f), 560.0f);
	else if (alert)
		pw = SDL_min(sw - 32.0f, 320.0f);
	float px = portrait ? sx + sw - 8.0f - pw : sx + (sw - pw) * 0.5f,
	      py = portrait ? bot - ph : top + (R2 - ph) * 0.5f;
	if (kind == MODERN_FU_TALK || alert)
		px = sx + (sw - pw) * 0.5f, py = bot - ph;
	modern_fullui_band((int)(px * d), (int)(py * d), (int)(pw * d),
			   (int)(ph * d), d, need > 0.0f);
}
#endif

/* The controls for the window as it is now; the Back button only, off the game */
static void layout_body(SDL_Window *win, int controls);
static void layout_kraken(SDL_Window *win, int controls);
/* (strip) laid out, then the strip's height told to display_fit once (the picture above it; 0 the whole window) */
static void layout(SDL_Window *win, int controls)
{
	layout_body(win, controls);
	layout_kraken(win, controls);
	display_fit_set_strip(g_strip && !g_dual.on ? g_sl.h : 0.0f);
}

/* display_fit.c: a second screen has the bands (the game's screen is the picture alone, edge to edge) */
int touch_dual_on(void)
{
	return g_dual.on;
}

static void layout_body(SDL_Window *win, int controls)
{
	int w = 0, h = 0, pw = 0;
	SDL_Rect safe;
	SDL_GetWindowSizeInPixels(win, &pw, NULL);
	if (!window_points(win, &w, &h) || !SDL_GetWindowSafeArea(win, &safe))
		return;
	g_density = (float)pw / (float)w;
#ifdef __ANDROID__
	if (g_dual.on)
		safe = (SDL_Rect){ 0, 0, (int)((float)w * g_scale),
				   (int)((float)h * g_scale) };
#endif
#ifdef FFXI_IOS
	ios_hinge_watch(win); /* once */
#endif
	g_nctl = 0;
	g_band = (SDL_FRect){ 0, 0, 0, 0 };
	g_band_room = 0;
	memset(g_disc, 0, sizeof g_disc);
	g_row_foot = 0;
	g_land = 0, g_fan = 0, g_strip = 0;
#ifdef FFXI_IOS
	g_drawer = 0, g_drawer_rect = (SDL_FRect){ 0, 0, 0, 0 };
	xi_panel_set_drawer_up(0, 0, 0, 0, 0);
#endif
	g_readout = (SDL_FRect){ 0, 0, 0, 0 };
	xi_panel_set_readout(0, 0, 0, 0), xi_panel_set_band_h(0),
		xi_panel_set_safe_top(0.0f);
	xi_panel_set_land(0), xi_panel_set_fan(0), xi_panel_set_strip(0);
	memset(g_fdisc, 0, sizeof g_fdisc);
	g_panel_top = 0;
#ifdef FFXI_IOS
	xi_panel_set_tabs(1), xi_panel_set_plate(0.0f), xi_panel_set_keys(NULL, 0.0f, 0.0f), g_matte = 0;
#endif
	read_pad_map(); /* the labels from the game's map as it is now (Config > Gamepad may change it) */
	g_win = win;
	float sx = (float)safe.x / g_scale, sy = (float)safe.y / g_scale,
	      sw = (float)safe.w / g_scale, sh = (float)safe.h / g_scale;
	g_safe = (SDL_FRect){ sx, sy, sw, sh };
#ifdef FFXI_IOS
	{ /* (pill) iOS's status bar as the setting has it */
		extern int xi_gui_status_bar_hide(int set);
		extern void ios_native_status_bar_hide(int hide);
		static int sb_said = -1;
		int hide = xi_gui_status_bar_hide(-1);
		if (hide != sb_said)
			sb_said = hide, ios_native_status_bar_hide(hide);
	}
	g_full_w = (float)w, g_full_h = (float)h;
#endif
	char shape[32];
	snprintf(shape, sizeof shape, "%dx%d", w, h);
	if (strcmp(shape, g_shape)) /* new window shape: load its layout */
		snprintf(g_shape, sizeof g_shape, "%s", shape), load_layout();
	g_group = G_NONE;
	/* portrait: the game in the top of the safe area (display_fit.c), the controls in the panel below it */
	float split = display_fit_panel_top_base(
		w, h,
		sy); /* portrait, or a laptop's fold (Full UI's floor: below) */
#ifdef __ANDROID__
	if (g_dual.on)
		split = g_dual.top;
#endif
	int portrait = split > 0.0f;
	float py = portrait ? split : sy; /* the panel's top */
	/* the toggle: in a phone's black bar left of the game, else in the safe area's top-left corner (over
     * the game's corner in portrait, as on an iPad, leaving the panel to the pad) */
	int bar = !portrait && sx >= TOGGLE + 8;
	float tx = bar ? sx * 0.5f : sx + TOGGLE_MARGIN + TOGGLE * 0.5f;
	float ty = sy + (bar ? BAR_TOP : TOGGLE_MARGIN) + TOGGLE * 0.5f;
	/* portrait has none: the pad has its own half of the screen, and the button sat over the game's
     * corner (Onzozo: "the floating controller bubble"); put away there, they come back */
	if (pre_hidden()) /* (r17r) before the game: Back alone, at the foot of the left bar or the safe area's bottom-left corner */
	{
		float by = sy + sh - (bar ? BAR_TOP : TOGGLE_MARGIN) -
			   TOGGLE * 0.5f;
		add(C_PREBACK, 0, GFX_TOUCH_BUTTON, GFX_SYM_NONE, "Back", tx,
		    by, TOGGLE * 0.5f, TOGGLE * 0.5f);
	} else if (!portrait)
		add(C_TOGGLE, 0, GFX_TOUCH_BUTTON, GFX_SYM_PAD, NULL, tx, ty,
		    TOGGLE * 0.5f, TOGGLE * 0.5f);
	else if (g_hidden && !g_editing)
		g_hidden = 0;
	xi_panel_set_area(0, 0, 0, 0);
	modern_fullui_band(0, 0, 0, 0, 1.0f,
			   0); /* Full UI: the portrait band's, below */
#ifdef FFXI_IOS
	if (!portrait ||
	    !controls) /* (Full UI's floating layout: portrait only) */
		display_fit_set_floor(0.0f), xi_panel_set_float(0),
			modern_fullui_float(0), g_float = 0;
#endif
	if (!controls) {
		xi_panel_set_rect(0, 0, 0, 0, 1.0f);
		return;
	}
#ifdef FFXI_IOS
	{
		int d_on = 0, d_open = 0;
		xi_panel_drawer_get(&d_on, &d_open);
		if (d_on && modern_fullui_floating() &&
		    !display_fit_laptop(w, h) && !g_editing) {
			layout_drawer(w, h, sx, sy, sw, sh,
				      d_open || touch_drawer_orphan());
			return;
		}
	}
#endif
	g_stick_r = STICK, g_rstick = 0;
	if (portrait) {
		/* the addons' band across the panel's top, the pad below it */
		g_panel_top = py;
		float kb =
			display_fit_keyboard(); /* typing: the pad above iOS's keyboard, no band */
#ifdef FFXI_IOS
		/* (matte) the plate stays where it is and the band stays on its screen: the keyboard covers the pad */
		if (matte_want() && !modern_fullui_floating())
			kb = 0.0f;
#endif
		float foot = kb > 0.0f ? (float)h - kb : sy + sh;
		float room = foot - py;
		/* Full UI's floating layout (/fullui layout float, its default): the pad where it is, the picture
         * down to its top (display_fit_set_floor: a taller game, rendered so), and over the picture a
         * see-through layer of floating elements whose fingers are theirs only where they are */
		int fu_float = modern_fullui_floating() && room > 0 &&
			       kb <= 0.0f && !g_fan;
#ifdef FFXI_IOS
		/* (step B) Full UI floating, iOS's keyboard up: no pad, no utility row; the floating layer down to the
         * keyboard's top, its compose bar on that foot (the addon's), the picture down to the bar's top */
		if (modern_fullui_floating() && kb > 0.0f && !g_fan &&
		    (float)h - kb > sy + 120.0f) {
			layout_float_typing(sx, sy, sw, h, kb);
			return;
		}
#endif
		if ((xi_panel_pages() > 0 || fu_float) && room > 0 &&
		    kb <= 0.0f) {
			g_band_room = room;
			g_band = (SDL_FRect){ sx, py, sw,
					      roundf(room * g_band_frac) };
			if (xi_panel_expanded() &&
			    !fu_float) /* an addon's full view: over the game too, under the status bar */
				g_band = (SDL_FRect){ sx, sy, sw,
						      py + g_band.h - sy };
			if (xi_panel_expanded() && modern_fullui() > 0 &&
			    !fu_float) /* Full UI: a strip of the picture left above it, a tap there lowers it */
				g_band = (SDL_FRect){ sx, sy + FU_PIC, sw,
						      g_band.y + g_band.h -
							      (sy + FU_PIC) };
#ifdef __ANDROID__
			if (g_dual.on) /* the second screen is the band's alone, the game never under it */
				g_band = (SDL_FRect){ sx, py, sw, room };
#endif
		}
		float d = g_density;
		int n0 = g_nctl;
#ifdef __ANDROID__
		if (!g_dual.on) /* the handheld's own controls are the pad */
#endif
			layout_portrait(sx, sw, foot,
					g_band.h > 0 ? g_band.y + g_band.h :
						       py,
					0.0f);
#ifdef FFXI_IOS
		/* (matte) the band is the plate's screen: down to the body's top, whatever its saved share */
		if (g_matte && g_band.h > 0 && (!xi_panel_expanded() || fu_float))
			g_band.h = fmaxf(fm_y(&g_mt, FM_BODY) - g_band.y, 40.0f);
		/* the pad at its size, anchored to the foot; the height under its discs given to the band (on
         * top of the band's saved share), so the screen's foot is not left empty */
		if (g_band.h > 0 && (!xi_panel_expanded() || fu_float) &&
		    g_pad_slack > 2.0f) {
			float k0 = g_pad_k, grow = floorf(g_pad_slack);
			g_nctl = n0, g_readout = (SDL_FRect){ 0, 0, 0, 0 };
			g_band.h += grow;
			layout_portrait(sx, sw, foot, g_band.y + g_band.h, k0);
		}
		/* Full UI: a game window lifted onto the band raises it (its foot where it is, the pad as it is) to
         * the height the window needs (modern_fullui_need), up to the picture's strip; down when it closes */
		if (fu_float && g_band.h > 0) {
			layout_float(sx, sy, sw, h);
			return;
		}
		display_fit_set_floor(0.0f), xi_panel_set_float(0),
			modern_fullui_float(0), g_float = 0;
		if (g_band.h > 0 && modern_fullui() > 0 && kb <= 0.0f) {
			float bot = g_band.y + g_band.h, top = sy + FU_PIC;
			modern_fullui_room(bot - top);
			float need = (float)modern_fullui_need();
			if (!xi_panel_expanded() && need > g_band.h)
				g_band.y = SDL_max(top, bot - need),
				g_band.h = bot - g_band.y;
		}
		/* the panel: the band, and under it the readout box (one surface down to the foot; its fingers
         * only in the band, in_band) */
		float pfoot = g_readout.h > 0 ? (float)h : g_band.y + g_band.h;
		SDL_FRect pb = g_band; /* what the addons draw in: (matte) inside the screen's glass */
		if (g_matte && g_band.h > 0 && !xi_panel_expanded()) {
			float ix = FM_IN_X * g_mt.u, it = FM_IN_TOP * g_mt.u, ib = FM_IN_FOOT * g_mt.u;
			if (g_band.h > it + ib + 40.0f)
				pb = (SDL_FRect){ g_band.x + ix, g_band.y + it, g_band.w - 2.0f * ix, g_band.h - it - ib };
		}
		float pscale = d; /* (matte) the band FM_BAND_UNITS wide inside the glass, on every screen */
		if (g_matte && g_band.h > 0 && !xi_panel_expanded())
			pscale = d * pb.w / FM_BAND_UNITS;
		xi_panel_set_tabs(!g_matte);
		if (g_matte && g_band.h > 0) {
			float kx[3];
			for (int i = 0; i < 3; ++i)
				kx[i] = fm_x(&g_mt, FM_KEY_X[i + 1] - FM_KEY_ICON_DX) * d;
			xi_panel_set_keys(kx, fm_y(&g_mt, FM_KEY_Y - 1.0f) * d, FM_KEY_ICON_R * g_mt.u * d);
		} else
			xi_panel_set_keys(NULL, 0.0f, 0.0f);
		xi_panel_set_plate(g_matte && g_band.h > 0 ? fm_band_rows(&g_mt, fm_y(&g_mt, FM_BODY) - py) : 0.0f);
		xi_panel_set_rect(pb.x * d, pb.y * d, pb.w * d,
				  g_band.h > 0 ? (pfoot - pb.y) * d : 0,
				  g_band.h > 0 ? pscale : 1.0f);
		xi_panel_set_band_h(g_band.h > 0 ? (int)(pb.h * d) : 0);
		modern_fullui_band((int)(g_band.x * d), (int)(g_band.y * d),
				   (int)(g_band.w * d), (int)(g_band.h * d), d,
				   g_band.h > 0 && !xi_panel_expanded() &&
					   kb <= 0.0f);
		if (g_band.h > 0 && g_readout.h > 0 && !g_hidden && kb <= 0.0f)
			xi_panel_set_readout(
				(int)((g_readout.x - pb.x) * d),
				(int)((g_readout.y - pb.y) * d),
				(int)(g_readout.w * d), (int)(g_readout.h * d));
		else
			xi_panel_set_readout(0, 0, 0, 0);
#else
		/* two screens: the band shrinks onto the smaller one (g_dual.k / d); its units grown to match,
		 * a little bigger than the system's for fingers */
		float pk = g_dual.on && g_dual.k > 0.0f ? 1.25f * d / g_dual.k :
							  1.0f;
		xi_panel_set_rect(g_band.x * d, g_band.y * d, g_band.w * d,
				  g_band.h * d, g_band.h > 0 ? d * pk : 1.0f);
#endif
		xi_panel_set_area(
			0, (int)(py * d), (int)(w * d),
			(int)((h - py) * d)); /* to the screen's foot */
		return;
	}
#ifdef FFXI_IOS
	if (!display_fit_laptop(w, h)) {
		if (getenv("FFXI_LAND_L5")) /* the layout before B */
			layout_landscape(w, h);
		else if (land_style() && modern_fullui() <= 0 &&
			 !modern_fullui_floating()) /* (strip) Touch Controller: the strip */
			layout_strip(w, h, sx, sw);
		else
			layout_fan(w, h);
		return;
	}
#endif
	xi_panel_set_rect(0, 0, 0, 0, 1.0f);
	/* the lock beside it: under it in a phone's bar, right of it on an iPad */
	add(C_LOCK, 0, GFX_TOUCH_BUTTON,
	    g_editing ? GFX_SYM_UNLOCK : GFX_SYM_LOCK, NULL,
	    bar ? tx : tx + TOGGLE + 10, bar ? ty + TOGGLE + 10 : ty,
	    TOGGLE * 0.5f, TOGGLE * 0.5f);
	/* Config > Gamepad past the lock, hidden with the rest. */
	add(C_PADCFG, 0, GFX_TOUCH_BUTTON, GFX_SYM_NONE, "Pad",
	    bar ? tx : tx + 2 * (TOGGLE + 10),
	    bar ? ty + 2 * (TOGGLE + 10) : ty, TOGGLE * 0.5f, TOGGLE * 0.5f);
	/*
	 * Group positions. On a phone: the top row along the top, the D-pad
	 * upper left, the stick and face buttons in the lower corners. On a
	 * tall screen (iPad): all near the thumbs at the bottom, the stick
	 * and face buttons TALL_FOOT of the height up, the rest above them.
	 */
	float left =
		sx +
		(bar ? 0.0f :
		       3 * TOGGLE + 20 +
				 TOGGLE_MARGIN); /* the top row right of an iPad's toggle, lock and Pad */
	float top = sy + PILL_H + 10.0f;
	float fx, fy, dx, dy, ly, l2x, l1x, ry, r2x, r1x, sel_y;
	float sel_x = sx + sw * 0.5f;
	if (sh > 600) {
		float cy = sy + sh - sh * TALL_FOOT;
		fx = sx + sw - FACE_GAP - FACE - 60, fy = cy;
		g_stick_x = sx + STICK + 70, g_stick_y = cy;
		dx = g_stick_x, dy = cy - STICK - 40 - DPAD_GAP - DPAD;
		ly = dy - DPAD_GAP - DPAD - 24 - PILL_H, l2x = dx - PILL_W - 8,
		l1x = dx + PILL_W + 8;
		ry = fy - FACE_GAP - FACE - 10 - 3 * PILL_H - 16,
		r1x = fx - PILL_W - 8, r2x = fx + PILL_W + 8;
		sel_y = sy + sh - PILL_H - 24;
	} else {
		fx = sx + sw - FACE_GAP - FACE - 18,
		fy = sy + sh - FACE_GAP - FACE - 14;
		g_stick_x = sx + STICK + 26, g_stick_y = sy + sh - STICK - 18;
		dx = sx + DPAD_GAP + DPAD + 18,
		dy = top + PILL_H + 14 + DPAD_GAP + DPAD;
		ly = ry = top;
		sel_y = sy + sh - PILL_H -
			10; /* SELECT START and Chat at the foot, the top row the macros' */
		l2x = left + 16 + PILL_W, l1x = left + 28 + 3 * PILL_W;
		r2x = sx + sw - 16 - PILL_W, r1x = sx + sw - 28 - 3 * PILL_W;
	}
	g_group = G_LEFT;
	add_fn(C_TRIGGER, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, GFX_TOUCH_PILL, l2x,
	       ly, PILL_W, PILL_H);
	add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, GFX_TOUCH_PILL, l1x,
	       ly, PILL_W, PILL_H);
	g_group = G_RIGHT;
	add_fn(C_TRIGGER, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, GFX_TOUCH_PILL, r2x,
	       ry, PILL_W, PILL_H);
	add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, GFX_TOUCH_PILL, r1x,
	       ry, PILL_W, PILL_H);
	g_group = G_MENU;
	add_fn(C_BUTTON, SDL_GAMEPAD_BUTTON_BACK, GFX_TOUCH_PILL, sel_x - 44,
	       sel_y, 36, PILL_H);
	add(C_TYPE, 0, GFX_TOUCH_PILL, 0, "Type", sel_x + 44, sel_y, 36,
	    PILL_H); /* no Logout */
	/* the face buttons, Target above them */
	g_group = G_FACE;
	add_fn(C_BUTTON, PADFACE[PADFACE_TOP].sdl, GFX_TOUCH_PILL, fx,
	       fy - FACE_GAP, FACE * 1.45f, FACE * 0.8f);
	add(C_KEY, SDL_SCANCODE_F8, GFX_TOUCH_PILL, 0, "Target", fx,
	    fy - FACE_GAP - FACE - 10 - PILL_H, 34, PILL_H);
	add_fn(C_BUTTON, PADFACE[PADFACE_BOTTOM].sdl, GFX_TOUCH_PILL, fx,
	       fy + FACE_GAP, FACE * 1.45f, FACE * 0.8f);
	add_fn(C_BUTTON, PADFACE[PADFACE_LEFT].sdl, GFX_TOUCH_PILL,
	       fx - FACE_GAP, fy, FACE * 1.45f, FACE * 0.8f);
	add_fn(C_BUTTON, PADFACE[PADFACE_RIGHT].sdl, GFX_TOUCH_PILL,
	       fx + FACE_GAP, fy, FACE * 1.45f, FACE * 0.8f);
	/* the D-pad, above the stick's place */
	g_group = G_DPAD;
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_UP, GFX_TOUCH_BUTTON, GFX_SYM_UP,
	    NULL, dx, dy - DPAD_GAP, DPAD, DPAD);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_DOWN, GFX_TOUCH_BUTTON,
	    GFX_SYM_DOWN, NULL, dx, dy + DPAD_GAP, DPAD, DPAD);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_LEFT, GFX_TOUCH_BUTTON,
	    GFX_SYM_LEFT, NULL, dx - DPAD_GAP, dy, DPAD, DPAD);
	add(C_BUTTON, SDL_GAMEPAD_BUTTON_DPAD_RIGHT, GFX_TOUCH_BUTTON,
	    GFX_SYM_RIGHT, NULL, dx + DPAD_GAP, dy, DPAD, DPAD);
	/* Chat beside START: the chat line, with iOS's keyboard */
	g_group = G_MENU;
	add(C_KEY, SDL_SCANCODE_SPACE, GFX_TOUCH_PILL, 0, "Chat",
	    sel_x + 44 + 36 + 8 + 24, sel_y, 24, PILL_H);
	/* the macro row along the top, as in portrait: Ctrl or Alt, then 1 to 0; on a phone between the
     * shoulders (the safe area keeps it off the Dynamic Island's side), on a tall screen right of the
     * toggle, lock and Pad */
	{
		static const char *digits[10] = { "1", "2", "3", "4", "5",
						  "6", "7", "8", "9", "0" };
		float x0 = sh > 600 ? left + 8 : l1x + PILL_W + 12,
		      x1 = sh > 600 ? sx + sw - 8 : r1x - PILL_W - 12;
		(void)digits;
		float cell = (x1 - x0) / 11.0f, my = sh > 600 ? top : ly;
		if (cell > 44.0f)
			x0 += (cell - 44.0f) * 5.5f, cell = 44.0f;
		if (cell >= 22.0f) {
			g_group = G_NONE;
			add(C_MODSWAP, 0, GFX_TOUCH_PILL, 0,
			    g_macro_alt ? "Alt" : "Ctrl", x0 + cell * 0.5f, my,
			    cell * 0.45f, PILL_H);
			for (int k = 0; k < 10; ++k) {
				add(C_MACRO, SDL_SCANCODE_1 + k, GFX_TOUCH_PILL,
				    0, macro_label(k), x0 + cell * (k + 1.5f),
				    my, cell * 0.45f, PILL_H);
				g_ctl[g_nctl - 1].mod =
					g_macro_alt ? SDL_SCANCODE_LALT :
						      SDL_SCANCODE_LCTRL;
			}
		}
	}
	/* each group where the player moved it, kept on the screen */
	for (int i = 0; i < g_nctl; ++i) {
		Control *c = &g_ctl[i];
		if (!c->group)
			continue;
		c->x = SDL_clamp(c->x + g_off[c->group][0] * sw, c->hw,
				 (float)w - c->hw);
		c->y = SDL_clamp(c->y + g_off[c->group][1] * sh, c->hh,
				 (float)h - c->hh);
	}
	g_stick_x = SDL_clamp(g_stick_x + g_off[G_STICK][0] * sw, (float)STICK,
			      (float)w - STICK);
	g_stick_y = SDL_clamp(g_stick_y + g_off[G_STICK][1] * sh, (float)STICK,
			      (float)h - STICK);
	if (g_editing) /* Reset and Done, in the middle */
	{
		g_group = G_NONE;
		add(C_RESET, 0, GFX_TOUCH_PILL, 0, "Reset", sx + sw * 0.5f - 48,
		    sy + sh * 0.5f, 40, 18);
		add(C_DONE, 0, GFX_TOUCH_PILL, 0, "Done", sx + sw * 0.5f + 48,
		    sy + sh * 0.5f, 40, 18);
	}
}

/*
 * The group under a point while editing: anywhere in the box around its
 * controls (including the D-pad's middle), or on the stick's rest spot.
 */
static int group_at(float x, float y)
{
	for (int g = G_STICK + 1; g < G_COUNT; ++g) {
		float x0 = 1e9f, y0 = 1e9f, x1 = -1e9f, y1 = -1e9f;
		for (int i = 0; i < g_nctl; ++i)
			if (g_ctl[i].group == g) {
				const Control *c = &g_ctl[i];
				x0 = SDL_min(x0, c->x - c->hw),
				x1 = SDL_max(x1, c->x + c->hw);
				y0 = SDL_min(y0, c->y - c->hh),
				y1 = SDL_max(y1, c->y + c->hh);
			}
		if (x >= x0 - 6 && x <= x1 + 6 && y >= y0 - 6 && y <= y1 + 6)
			return g;
	}
	float dx = x - g_stick_x, dy = y - g_stick_y;
	return dx * dx + dy * dy <= STICK * STICK ? G_STICK : G_NONE;
}

/* 1 while a mod's sheet (host/mods) is over the controls. */
static int covered(void)
{
	return !g_editing && mods_sheet_up();
}

float touch_corner(void)
{
	return 0;
}

static int hit(float x, float y)
{
	if (covered())
		return -1;
	for (int d = 0; d < 2;
	     ++d) /* on a disc: the button in that direction */
	{
		const Disc *k = &g_disc[d];
		float ddx = x - k->x, ddy = y - k->y,
		      dist = sqrtf(ddx * ddx + ddy * ddy);
		if (k->r <= 0.0f)
			continue;
		/* portrait (iOS): the gap between the utility row and a disc is the disc's top button (Up, or
         * the face disc's North: Window) -- the discs' touch areas grown up to the row, drawn the same */
		int above = g_row_foot > 0.0f && y >= g_row_foot && y < k->y &&
			    fabsf(ddx) <= k->r && dist > k->r * 1.12f;
		if (dist > k->r * 1.12f && !above)
			continue;
		if (above)
			ddx = 0.0f, ddy = -k->r, dist = k->r;
		int best = -1;
		float best_dot = -2.0f;
		for (int i = 0; i < g_nctl; ++i) {
			const Control *c = &g_ctl[i];
			if (c->group != k->group || c->ctl != C_BUTTON)
				continue;
			float cxv = c->x - k->x, cyv = c->y - k->y,
			      cl = sqrtf(cxv * cxv + cyv * cyv);
			float dot =
				dist > 0.5f && cl > 0.0f ?
					(cxv * ddx + cyv * ddy) / (cl * dist) :
					0.0f;
			if (dot > best_dot)
				best_dot = dot, best = i;
		}
		if (best >= 0)
			return best;
	}
	/* a little past the edge still counts, more in a portrait panel (its controls packed close): the
     * nearest of those in reach, by how far past its edge the finger is */
	float slop = g_rstick ? 14.0f : 6.0f, best_d = 1e9f;
	int best = -1;
	for (int i = 0; i < g_nctl; ++i) {
		const Control *c = &g_ctl[i];
		float ox = fabsf(x - c->x) - c->hw,
		      oy = fabsf(y - c->y) - c->hh;
		if (ox > slop || oy > slop)
			continue;
		if (g_float && y < g_panel_top && !c->pop &&
		    (ox > 0.0f ||
		     oy > 0.0f)) /* (round 12) the floating layer's: the
                                                         * pad's slop never reaches up over it (the dock's foot, its handle) */
			continue;
		float d = fmaxf(ox, 0.0f) + fmaxf(oy, 0.0f);
		if (d < best_d)
			best_d = d, best = i;
	}
	return best;
}

/* The stick floats from around its rest spot, wherever it was moved. */
/* (matte) the foot of the screen, where the system's swipe up begins */
static int edge_clear(float y, int h)
{
#ifdef FFXI_IOS
	return (g_strip ? g_mstrip : g_matte) && y > (float)h - FM_EDGE_CLEAR;
#else
	(void)y, (void)h;
	return 0;
#endif
}

static int stick_zone(float x, float y, int w, int h)
{
	(void)w;
	if (edge_clear(y, h))
		return 0;
	if (g_strip) /* (strip) its zone, all of it */
		return fu_strip_in(&g_sl.stick, x, y);
	float dx = x - g_stick_x, dy = y - g_stick_y,
	      z = g_stick_r * (g_rstick ? 1.6f : 2.2f);
	if (g_matte && g_stick_zone > 0.0f) /* the well, whole */
		z = g_stick_zone;
	return dx * dx + dy * dy <= z * z;
}

/* portrait: on the camera's stick */
static int rstick_zone(float x, float y)
{
	float dx = x - g_rstick_x, dy = y - g_rstick_y, z = g_rstick_r * 1.6f;
	if (g_matte && g_stick_zone > 0.0f)
		z = g_stick_zone;
	return g_rstick && dx * dx + dy * dy <= z * z;
}

/* Type was pressed since the last call: 1 the keyboard up with the chat line, 2 put away (host64's
 * chat_keyboard); 0 neither */
int touch_keyboard_requested(void)
{
	return SDL_SetAtomicInt(&g_kb_request, 0);
}

/* The keyboard bar's hide key, from UIKit's thread: 3 to chat_keyboard. */
void touch_keyboard_hide(void)
{
	SDL_SetAtomicInt(&g_kb_request, 3);
}

/* --- the game server's connection, for the status bar's icon: when its last packet came in (a tap on
 * the packets the game decrypts, from the network's thread) */
static SDL_AtomicInt
	g_net_last; /* SDL_GetTicks of the last, low 31 bits; 0 none yet */
static int g_in_game; /* touch_frame has run: the game is up */

/* (Kraken UI, Onzozo 13 Dec: "only one menu to control it") THE mode menu: the Kraken button, the Utility pop-up's
 * Kraken UI pill, three fingers held and Full UI's own Kraken card (xi.panel.mode_menu) all open this one sheet */
void touch_mode_menu(const char *who)
{
	int cur = fu_mode_now(modern_fullui(), SDL_GetAtomicInt(&g_game_hide));
	fprintf(stderr, "[touch] the Kraken UI menu (%s, now %s)\n", who,
		fu_mode_name(cur));
#ifdef FFXI_IOS
	ios_native_mode_sheet(cur);
#elif defined(__ANDROID__)
	extern void android_mode_menu(int cur); /* android_overlay.c */
	android_mode_menu(cur);
#endif
}
/* (hot-host) the Kraken button (fu_kraken.h): in the game, in Touch Controller, the pad up */
#ifdef FFXI_IOS
int ios_kraken_art(
	void); /* ios_main.c: its emblem handed to gfx (GFX_ART_KRAKEN) once the addons' folders are known */
#endif
static int kraken_want(void)
{
#ifdef FFXI_IOS
	return fu_kraken_show(g_in_game, modern_pregame(), modern_fullui(),
			      1 /* (Kraken UI) always: it is the way to the menu */,
			      modern_fullui_away() != 0,
			      game_hidden(), g_shown, g_editing);
#else
	return 0;
#endif
}
/* after the layout (layout): the toggle's mirror, clear of everything the layout put down (fu_kraken_place) */
static void layout_kraken(SDL_Window *win, int controls)
{
#ifdef FFXI_IOS
	static FuRect said = { -1, -1, 0, 0 };
	int w = 0, h = 0;
	if (!controls || !kraken_want() || !win ||
	    !window_points(win, &w, &h) || g_nctl >= GFX_TOUCH_MAX ||
	    g_strip) /* (hot-strip) the strip: its own */
	{
		said.x = -1;
		return;
	}
	if (g_matte && h > w) /* (matte) the plate's right corner button is the mode switch: always there */
	{
		float cr = fmaxf(FM_CORNER_R * g_mt.u, 20.0f),
		      cx = fminf(fm_x(&g_mt, FM_MODE_X), g_mt.x0 + FM_W * g_mt.u - cr),
		      cy = fminf(fm_y(&g_mt, FM_CORNER_Y), (float)h - cr);
		ios_kraken_art();
		int prev = g_group;
		g_group = G_NONE;
		add(C_KRAKEN, 0, GFX_TOUCH_ART, GFX_ART_KRAKEN, NULL, cx, cy, cr, cr);
		g_group = prev;
		return;
	}
	FuRect busy[GFX_TOUCH_MAX + 16];
	int n = 0;
	for (int i = 0; i < g_nctl; ++i) /* every control, the toggle too */
		busy[n++] = (FuRect){ g_ctl[i].x - g_ctl[i].hw,
				      g_ctl[i].y - g_ctl[i].hh,
				      2.0f * g_ctl[i].hw, 2.0f * g_ctl[i].hh };
	for (int k = 0; k < 2; ++k) {
		float r = g_disc[k].r * 1.12f; /* the discs as hit() reaches */
		if (g_disc[k].r > 0.0f)
			busy[n++] = (FuRect){ g_disc[k].x - r, g_disc[k].y - r,
					      2.0f * r, 2.0f * r };
		r = g_fdisc[k].r *
		    1.6f; /* layout B's, to the rim zone's edge */
		if (g_fan && g_fdisc[k].r > 0.0f)
			busy[n++] = (FuRect){ g_fdisc[k].x - r,
					      g_fdisc[k].y - r, 2.0f * r,
					      2.0f * r };
	}
	if (g_stick_x > -1000.0f) /* the sticks' resting places */
		busy[n++] = (FuRect){ g_stick_x - g_stick_r,
				      g_stick_y - g_stick_r, 2.0f * g_stick_r,
				      2.0f * g_stick_r };
	if (g_rstick)
		busy[n++] = (FuRect){ g_rstick_x - g_rstick_r,
				      g_rstick_y - g_rstick_r,
				      2.0f * g_rstick_r, 2.0f * g_rstick_r };
	if (g_band.h > 0.0f)
		busy[n++] = (FuRect){ g_band.x, g_band.y, g_band.w, g_band.h };
	if (g_readout.h > 0.0f)
		busy[n++] = (FuRect){ g_readout.x, g_readout.y, g_readout.w,
				      g_readout.h };
	if (g_strip) /* the whole strip along the foot */
		busy[n++] = (FuRect){ 0.0f, g_sl.top, (float)w, g_sl.h };
	else if (g_panel_top > 0.0f &&
		 !g_land) /* portrait (or a laptop's fold): the whole panel under the picture */
		busy[n++] = (FuRect){ 0.0f, g_panel_top, (float)w,
				      (float)h - g_panel_top };
	if (h > w &&
	    g_safe.y >=
		    30.0f) /* the connection's bars (draw): the status bar's line, else the top right corner */
		busy[n++] = (FuRect){ (float)w - 141.0f, g_safe.y * 0.5f - 7.0f,
				      18.0f, 18.0f };
	else
		busy[n++] = (FuRect){ g_safe.x + g_safe.w - 27.0f,
				      g_safe.y + 5.0f, 18.0f, 18.0f };
	FuRect r;
	if (!fu_kraken_place((float)w, (float)h, g_safe.x, g_safe.y, g_safe.w,
			     g_safe.h, busy, n, &r)) {
		if (said.x != -2.0f)
			said.x = -2.0f,
			fprintf(stderr,
				"[touch] the Kraken button: nowhere free on %dx%d\n",
				w, h);
		return;
	}
	ios_kraken_art();
	int prev = g_group;
	g_group = G_NONE;
	add(C_KRAKEN, 0, GFX_TOUCH_ART, GFX_ART_KRAKEN, NULL, r.x + r.w * 0.5f,
	    r.y + r.h * 0.5f, r.w * 0.5f, r.h * 0.5f);
	g_group = prev;
	if (r.x != said.x || r.y != said.y)
		said = r,
		fprintf(stderr,
			"[touch] the Kraken button at %.0f,%.0f on %dx%d (Touch Controller from Touch)\n",
			r.x, r.y, w, h);
#else
	(void)win, (void)controls;
#endif
}

static void net_tap(const uint8_t *p, size_t n)
{
	(void)p, (void)n;
	SDL_SetAtomicInt(&g_net_last, (int)((SDL_GetTicks() & 0x7fffffff) | 1));
}

/* 0 to 4 bars: how fresh the server's packets are (it sends several a second in a zone) */
static int net_bars(void)
{
	int last = SDL_GetAtomicInt(&g_net_last);
	if (!last)
		return -1; /* none yet: no icon */
	Uint32 age = (Uint32)((SDL_GetTicks() & 0x7fffffff) - (Uint32)last) &
		     0x7fffffff;
	return age < 1500  ? 4 :
	       age < 3000  ? 3 :
	       age < 6000  ? 2 :
	       age < 12000 ? 1 :
			     0;
}

/* on the addons' band (portrait) */
static int in_band(float x, float y)
{
	return g_band.h > 0 && x >= g_band.x && x < g_band.x + g_band.w &&
	       y >= g_band.y && y < g_band.y + g_band.h;
}

/* editing: on the band's foot, which moves it */
static int on_band_foot(float y)
{
	return g_band.h > 0 && fabsf(y - (g_band.y + g_band.h)) <= BAND_GRIP;
}

/* --- fingers ------------------------------------------------------------------------------------- */
static Finger *finger(SDL_FingerID id)
{
	for (int i = 0; i < 10; ++i)
		if (g_fingers[i].id == id)
			return &g_fingers[i];
	return NULL;
}

static void key(SDL_WindowID window, SDL_Scancode sc, int down)
{
	SDL_Event k;
	SDL_zero(k);
	k.type = down ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
	k.key.windowID = window;
	k.key.scancode = sc;
	k.key.key = SDL_GetKeyFromScancode(sc, SDL_KMOD_NONE, false);
	k.key.down = down != 0;
	SDL_PushEvent(&k);
}

/* a key tapped as the keyboard's (the bar over iOS's keyboard, ios_hinge.m: Tab, Shift+Tab, the
 * arrows): down now, up KEY_MS later, Shift around it when asked */
static Uint32 SDLCALL key_tap_up(void *arg, SDL_TimerID timer, Uint32 interval)
{
	(void)timer, (void)interval;
	uintptr_t v = (uintptr_t)arg;
	SDL_WindowID w = g_win ? SDL_GetWindowID(g_win) : 0;
	key(w, (SDL_Scancode)(v & 0xffff), 0);
	if (v >> 16)
		key(w, SDL_SCANCODE_LSHIFT, 0);
	return 0;
}
void touch_key_tap(int scancode, int shift)
{
	SDL_WindowID w = g_win ? SDL_GetWindowID(g_win) : 0;
	if (shift)
		key(w, SDL_SCANCODE_LSHIFT, 1);
	key(w, (SDL_Scancode)scancode, 1);
	SDL_AddTimer(KEY_MS, key_tap_up,
		     (void *)(uintptr_t)((unsigned)scancode |
					 (shift ? 0x10000u : 0u)));
	fprintf(stderr, "[touch] keyboard bar: %s%s\n", shift ? "Shift+" : "",
		SDL_GetScancodeName((SDL_Scancode)scancode));
}

/* (fullui-driver) a game function's button pressed on our pad as a player's thumb would (Full UI's menu driver:
 * xi.ui.pad('menu') opens the main menu through the game's own input, never a window opened cold by name). func is
 * padsin000's function (6 Main Menu, 8 Active Window, 5 Cancel, 7 Confirm); its button the map's, as the labels
 * read it. Down now, up PAD_PULSE_MS later (the game reads the pad once a frame). 0 when it cannot be pressed: no
 * pad of ours, the controls put away or a real controller the game's, the function on no button, or a pulse still
 * down. Only the wanted state is set (want_button): the pad takes it on its own thread, as a finger's. */
enum { PAD_PULSE_MS = 120 };
static SDL_AtomicInt g_pulse_btn = { -1 };
static Uint32 SDLCALL pad_pulse_up(void *unused, SDL_TimerID id,
				   Uint32 interval)
{
	(void)unused, (void)id, (void)interval;
	int b = SDL_GetAtomicInt(&g_pulse_btn);
	if (b >= 0)
		want_button(b, false);
	SDL_SetAtomicInt(&g_pulse_btn, -1);
	return 0;
}
/* (r17h) fingers on the game's own controls now (the stick, the camera, a button, a trigger, a key, a macro, the readout's
 * swipe): the menu driver presses nothing while the player does, and stops. Full UI's own panel is not counted */
int touch_game_fingers(void)
{
	int n = 0;
	for (int i = 0; i < (int)(sizeof g_fingers / sizeof g_fingers[0]);
	     ++i) {
		enum Ctl w = g_fingers[i].what;
		if (g_fingers[i].id &&
		    (w == C_STICK || w == C_LOOK || w == C_BUTTON ||
		     w == C_TRIGGER || w == C_KEY || w == C_MACRO ||
		     w == C_READOUT))
			++n;
	}
	return n;
}
int touch_pad_function(int func)
{
	if (!g_lock || !g_pad || !g_shown || func < 0 || func >= g_npadsin ||
	    SDL_GetAtomicInt(&g_pulse_btn) >= 0)
		return 0;
	if (touch_game_fingers()) /* (r17h) the player's thumb on the controls: never a pulse under it */
	{
		fprintf(stderr,
			"[touch] pad function %d: refused, a finger on the controls\n",
			func);
		return 0;
	}
	static const int BTN[] = { SDL_GAMEPAD_BUTTON_SOUTH,
				   SDL_GAMEPAD_BUTTON_EAST,
				   SDL_GAMEPAD_BUTTON_WEST,
				   SDL_GAMEPAD_BUTTON_NORTH,
				   SDL_GAMEPAD_BUTTON_LEFT_SHOULDER,
				   SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER,
				   SDL_GAMEPAD_BUTTON_START,
				   SDL_GAMEPAD_BUTTON_BACK,
				   SDL_GAMEPAD_BUTTON_LEFT_STICK,
				   SDL_GAMEPAD_BUTTON_RIGHT_STICK };
	int want = g_padsin[func], btn = -1;
	for (size_t i = 0; i < sizeof BTN / sizeof BTN[0] && btn < 0; ++i)
		if (xinput_code(C_BUTTON, BTN[i]) == want)
			btn = BTN[i];
	if (btn <
	    0) /* (a trigger or a D-pad direction: not a menu's button in any map the game ships) */
	{
		fprintf(stderr,
			"[touch] pad function %d: on no button of ours (map %d)\n",
			func, want);
		return 0;
	}
	SDL_SetAtomicInt(&g_pulse_btn, btn);
	want_button(btn, true);
	if (!SDL_AddTimer(PAD_PULSE_MS, pad_pulse_up, NULL))
		want_button(btn, false), SDL_SetAtomicInt(&g_pulse_btn, -1);
	fprintf(stderr, "[touch] pad function %d (%s) pressed for Full UI\n",
		func, FUNC_NAME[func] ? FUNC_NAME[func] : "?");
	return 1;
}

/* A control's press as the game sees it: buttons and triggers on our pad, a key as the keyboard's. Held
 * at least HOLD_MS: the pad and the keyboard are read once a frame, and a quick tap (a click in the
 * simulator) would go down and up between two reads, seen by neither. */
enum {
	HOLD_MS = 80,
};
static Uint64
	g_pressed_at[GFX_TOUCH_MAX]; /* SDL_GetTicks of each control's press */
static int g_pressed_frame[GFX_TOUCH_MAX]; /* and g_frames then */
static SDL_WindowID g_key_window;

/* the D-pad while the chat line is typed in: the arrow keys (Up / Down the game's own history of what
 * was typed, Left / Right the cursor), not the pad's buttons, which the game's chat line ignores */
static int g_dpad_key[4]; /* each D-pad direction went down as its arrow key */
static int dpad_dir(int btn)
{
	switch (btn) {
	case SDL_GAMEPAD_BUTTON_DPAD_UP:
		return 0;
	case SDL_GAMEPAD_BUTTON_DPAD_DOWN:
		return 1;
	case SDL_GAMEPAD_BUTTON_DPAD_LEFT:
		return 2;
	case SDL_GAMEPAD_BUTTON_DPAD_RIGHT:
		return 3;
	default:
		return -1;
	}
}
static const SDL_Scancode DPAD_ARROW[4] = { SDL_SCANCODE_UP, SDL_SCANCODE_DOWN,
					    SDL_SCANCODE_LEFT,
					    SDL_SCANCODE_RIGHT };

static void apply(const Control *c, int down)
{
	int dir = c->ctl == C_BUTTON ? dpad_dir(c->btn) : -1;
	if (dir >= 0 &&
	    ((down && xi_chat_typing()) || (!down && g_dpad_key[dir]))) {
		g_dpad_key[dir] = down;
		key(g_key_window, DPAD_ARROW[dir], down);
		return;
	}
	if (c->ctl == C_KEY)
		key(g_key_window, (SDL_Scancode)c->btn, down);
	else if (c->ctl ==
		 C_MACRO) /* the modifier down first and up last, as a hand does */
	{
		if (down)
			key(g_key_window, (SDL_Scancode)c->mod, 1),
				key(g_key_window, (SDL_Scancode)c->btn, 1);
		else
			key(g_key_window, (SDL_Scancode)c->btn, 0),
				key(g_key_window, (SDL_Scancode)c->mod, 0);
	} else if (is_run(c) &&
		   (down ? xi_panel_util_run_get(NULL) : g_run_addon)) {
		/* held: a real auto-run (the utility addon: forward the way you face, or stopped), not the game's
         * Autorun, which only keeps a run going */
		if (down)
			g_run_addon = 1, xi_panel_util_event(0, 4);
		else
			g_run_addon = 0;
	} else if (c->ctl == C_BUTTON) {
		/* (round 9) Full UI's Confirm on a mob you are not fighting: the addon's /attack <t> (it armed it this
         * frame), not the game's action menu; the press and its release both kept from the game */
		static int confirm_kept[SDL_GAMEPAD_BUTTON_COUNT];
		const char *fn = func_label(C_BUTTON, c->btn);
		if (down && fn && !strcmp(fn, "Confirm") &&
		    modern_fullui_confirm_take()) {
			confirm_kept[c->btn] = 1;
			return;
		}
		if (!down && confirm_kept[c->btn]) {
			confirm_kept[c->btn] = 0;
			return;
		}
		g_down[c->btn] = down, want_button(c->btn, down);
	} else if (c->ctl ==
		   C_TRIGGER) /* the axis's whole range is the trigger's: up at its minimum */
		want_axis(c->btn,
			  down ? SDL_JOYSTICK_AXIS_MAX : SDL_JOYSTICK_AXIS_MIN);
}

typedef struct {
	Control c; /* a copy: the layout may be rebuilt since */
	int frame; /* g_frames at the press */
	Uint64 at; /* and SDL_GetTicks */
} Release;

static Uint32 SDLCALL release_later(void *release, SDL_TimerID timer,
				    Uint32 interval)
{
	(void)timer, (void)interval;
	Release *r = (Release *)release;
	if (!seen(r->frame, r->at))
		return RECHECK_MS;
	SDL_LockMutex(g_lock);
	Control c = r->c;
	SDL_free(r);
	apply(&c, 0);
	SDL_UnlockMutex(g_lock);
	return 0;
}

static void type_press(SDL_WindowID window);
static void press_key(const Control *c, int i, int down, SDL_WindowID window);

static void press(int i, int down, SDL_WindowID window)
{
	const Control *c = &g_ctl[i];
	if (c->ctl == C_MODSWAP) /* Ctrl or Alt: the row says which */
	{
		if (down)
			g_macro_alt = !g_macro_alt, layout(g_win, 1);
		return;
	}
	if (c->ctl ==
	    C_TYPE) /* the chat line opened (Space) and iOS's keyboard asked for */
	{
		if (down)
			type_press(window);
		return;
	}
	if (c->ctl != C_KEY && c->ctl != C_BUTTON && c->ctl != C_TRIGGER &&
	    c->ctl != C_MACRO)
		return;
	press_key(c, i, down, window);
}

/* Type: the chat line opened (Space) and the keyboard asked for; again while typing, both put away */
static void type_press(SDL_WindowID window)
{
	{
#ifdef FFXI_IOS
		/* (r17f1c) Full UI floating with iOS's bar: the bar alone (no Space); again while it is up: put away */
		if (modern_fullui_floating() && ios_compose_enabled()) {
			if (ios_compose_active())
				SDL_SetAtomicInt(&g_kb_request, 2);
			else
				fu_type_request(0);
			ios_haptic_tick();
			return;
		}
#endif
		{
			g_key_window = window;
			SDL_Window *w = SDL_GetWindowFromID(window);
			if (w && SDL_TextInputActive(w) &&
			    !SDL_ScreenKeyboardShown(w) &&
			    display_fit_keyboard() <= 0.0f &&
			    !ios_compose_active())
				SDL_StopTextInput(w),
					fprintf(stderr,
						"[touch] Type: a stale text input (no keyboard shown) stopped\n"); /* (r17f1) */
			if (display_fit_keyboard() > 0.0f ||
			    (w && SDL_TextInputActive(w)) ||
			    ios_compose_active()) {
				/* again while typing: the line closed (Escape) and the keyboard put away, typed or not */
				escape(window, "Type again");
				SDL_SetAtomicInt(&g_kb_request, 2);
			} else if (xi_chat_typing()) {
				/* the line is open, its keyboard hidden: no Space into its text */
				SDL_SetAtomicInt(&g_kb_request, 1);
			} else {
				key(window, SDL_SCANCODE_SPACE, 1),
					SDL_AddTimer(
						KEY_MS, key_tap_up,
						(void *)(uintptr_t)
							SDL_SCANCODE_SPACE); /* (r17f1b) held */
				SDL_SetAtomicInt(&g_kb_request, 1);
			}
#ifdef FFXI_IOS
			ios_haptic_tick();
#endif
		}
	}
}

/* the second screen's keyboard button (android_overlay.c): Type, for the game's window */
void touch_dual_type(void)
{
	if (g_win)
		type_press(SDL_GetWindowID(g_win));
}

/* the second screen's Kraken sheet (android_overlay.c): 0 the Trusts view on or off, 1-4 a tap on
 * the utility addon's slot (its quick actions) */
static SDL_AtomicInt g_dual_edit;

/* the sheet asked for the band's page editor; read once by the band */
int touch_dual_edit_take(void)
{
	return SDL_CompareAndSwapAtomicInt(&g_dual_edit, 1, 0);
}

/* the Gear Builder on the upper screen: 1 asked for, 2 open */
static SDL_AtomicInt g_dual_gear;

/* op 0: Full UI takes the request, true once; op 1: its page closed */
int touch_dual_gear(int op)
{
	if (op == 0)
		return SDL_CompareAndSwapAtomicInt(&g_dual_gear, 1, 2);
	SDL_SetAtomicInt(&g_dual_gear, 0);
	return 0;
}

void touch_dual_kraken(int what)
{
	if (what == 6)
		SDL_SetAtomicInt(&g_dual_gear, 1);
	else if (what == 5)
		SDL_SetAtomicInt(&g_dual_edit, 1);
	else if (what == 0)
		xi_panel_trusts_toggle();
	else if (what >= 1 && what <= 4)
		xi_panel_util_event(what, 1);
}

/* a utility slot's label for the sheet; 0 when no addon fills it */
int touch_dual_util_label(int i, char *label, int n)
{
	return xi_panel_util_get(i - 1, label, n, NULL, NULL, NULL);
}

int touch_dual_trusts(void)
{
	return xi_panel_trusts();
}

static void press_key(const Control *c, int i, int down, SDL_WindowID window)
{
	if (down) /* the press shown at the game's corner, and felt */
	{
		const char *what = c->label		   ? c->label :
				   c->sym == GFX_SYM_UP	   ? "Up" :
				   c->sym == GFX_SYM_DOWN  ? "Down" :
				   c->sym == GFX_SYM_LEFT  ? "Left" :
				   c->sym == GFX_SYM_RIGHT ? "Right" :
							     "";
		snprintf(g_echo, sizeof g_echo, "%s", what);
		g_echo_until = SDL_GetTicks() + 700;
#ifdef FFXI_IOS
		ios_haptic_tick();
#endif
	}
	g_key_window = window;
	Uint64 now = SDL_GetTicks(), held = now - g_pressed_at[i];
	if (down)
		g_pressed_at[i] = now,
		g_pressed_frame[i] = SDL_GetAtomicInt(&g_frames), apply(c, 1);
	else if (held >= HOLD_MS && seen(g_pressed_frame[i], g_pressed_at[i]))
		apply(c, 0);
	else {
		Release *later = (Release *)SDL_malloc(sizeof *later);
		later->c = *c, later->frame = g_pressed_frame[i],
		later->at = g_pressed_at[i];
		SDL_AddTimer(held < HOLD_MS ? (Uint32)(HOLD_MS - held) :
					      RECHECK_MS,
			     release_later, later);
	}
}

/* Sets the sticks from the fingers on them. */
static void sticks(void)
{
	float lx = 0, ly = 0, rx = 0, ry = 0;
	for (int i = 0; i < 10; ++i) {
		const Finger *f = &g_fingers[i];
		if (!f->id)
			continue;
		float dx = f->x - f->x0, dy = f->y - f->y0;
		if (f->what == C_STICK) {
			float len = sqrtf(dx * dx + dy * dy);
			if (len > g_stick_r)
				dx *= g_stick_r / len, dy *= g_stick_r / len;
			lx = dx / g_stick_r, ly = dy / g_stick_r;
		} else if (f->what == C_LOOK &&
			   f->group ==
				   1) /* on the camera's stick: its own reach */
		{
			float len = sqrtf(dx * dx + dy * dy);
			if (len > g_rstick_r)
				dx *= g_rstick_r / len, dy *= g_rstick_r / len;
			rx = dx / g_rstick_r, ry = dy / g_rstick_r;
		} else if (f->what == C_LOOK)
			rx = dx / LOOK, ry = dy / LOOK;
	}
	want_axis(SDL_GAMEPAD_AXIS_LEFTX, axis(lx));
	want_axis(SDL_GAMEPAD_AXIS_LEFTY, axis(ly)); /* SDL: down is positive */
	want_axis(SDL_GAMEPAD_AXIS_RIGHTX, axis(rx));
	want_axis(SDL_GAMEPAD_AXIS_RIGHTY, axis(ry));
}

/* portrait: a quick tap on a stick clicks it in, as a controller's L3 and R3 (the game's own buttons,
 * so its pad map decides what they do: by default Heal / Lock On and the first person view). Pressed
 * STICK_CLICK_MS, felt, and shown a moment on the stick: its knob lit and what it did above it. */
enum {
	STICK_CLICK_MS = 100,
	STICK_FLASH_MS = 600,
};
static Uint64
	g_click_until[2]; /* SDL_GetTicks: the left stick's flash, the right's */
static char g_click_label[2][12];

/* what a stick's click does, in a few words: the game's function for its button */
static const char *stick_click_label(int btn)
{
	int code = xinput_code(C_BUTTON, btn);
	for (int f = 0; code >= 0 && f < g_npadsin; ++f)
		if (g_padsin[f] == code)
			return f == 4	    ? "Heal" :
			       f == 2	    ? "1st person" :
			       FUNC_NAME[f] ? FUNC_NAME[f] :
					      "-";
	return btn == SDL_GAMEPAD_BUTTON_LEFT_STICK ? "L3" : "R3";
}

static void stick_click(int right, SDL_WindowID window)
{
	Control c;
	memset(&c, 0, sizeof c);
	c.ctl = C_BUTTON, c.btn = right ? SDL_GAMEPAD_BUTTON_RIGHT_STICK :
					  SDL_GAMEPAD_BUTTON_LEFT_STICK;
	g_key_window = window;
	apply(&c, 1);
	Control *later = (Control *)SDL_malloc(sizeof *later);
	*later = c;
	SDL_AddTimer(STICK_CLICK_MS, release_later, later);
	snprintf(g_click_label[right], sizeof g_click_label[right], "%s",
		 stick_click_label(c.btn));
	g_click_until[right] = SDL_GetTicks() + STICK_FLASH_MS;
	fprintf(stderr, "[touch] %s stick clicked: %s\n",
		right ? "right" : "left", g_click_label[right]);
#ifdef FFXI_IOS
	ios_haptic_tick();
#endif
}

/* a hold control (Logout): pressed once a finger has stayed on it this long */
enum {
	HOLD_SEND_MS = 600,
};
typedef struct HoldWait {
	SDL_FingerID id;
	int ctl;
	SDL_WindowID window;
} HoldWait;

static Uint32 SDLCALL held_long(void *data, SDL_TimerID timer, Uint32 interval)
{
	(void)timer, (void)interval;
	HoldWait w = *(HoldWait *)data;
	SDL_free(data);
	SDL_LockMutex(g_lock);
	Finger *f = finger(w.id);
	if (f && f->ctl == w.ctl && !f->sent && !g_editing && w.ctl < g_nctl &&
	    g_ctl[w.ctl].hold && hit(f->x, f->y) == w.ctl) {
		f->sent = 1;
		press(w.ctl, 1, w.window);
		fprintf(stderr, "[touch] %s held: sent\n", g_ctl[w.ctl].label);
		draw();
	}
	SDL_UnlockMutex(g_lock);
	return 0;
}

/* a pinch: two fingers that landed on the game (not on the pad's camera stick), their spread then
 * and the camera's distance then */
static float g_pinch_d0, g_pinch_z0;

static float pinch_spread(void)
{
	const Finger *p[2];
	int n = 0;
	for (int i = 0; i < 10 && n < 2; ++i)
		if (g_fingers[i].id && g_fingers[i].what == C_PINCH)
			p[n++] = &g_fingers[i];
	if (n < 2)
		return 0.0f;
	float dx = p[0]->x - p[1]->x, dy = p[0]->y - p[1]->y;
	return sqrtf(dx * dx + dy * dy);
}

/* (fullui-map) a pinch on a page that asks for one (xi_panel_pinch_wanted: the Map page, drawn in the last moment): a
 * second finger while one is on the panel makes the two a pinch; the page reads their spread over the spread then
 * (xi_panel_pinch_set). The first finger's press stays where it was (its moves no longer sent) until one lifts: then the
 * pinch ends and that press is let go (the page takes no tap from it). Nothing changes for any other page. */
static float g_ppinch_d0;
static float ppinch_spread(void)
{
	const Finger *p[2];
	int n = 0;
	for (int i = 0; i < 10 && n < 2; ++i)
		if (g_fingers[i].id && g_fingers[i].what == C_PPINCH)
			p[n++] = &g_fingers[i];
	if (n < 2)
		return 0.0f;
	float dx = p[0]->x - p[1]->x, dy = p[0]->y - p[1]->y;
	return sqrtf(dx * dx + dy * dy);
}
static int ppinch_start(Finger *f)
{
	if (!xi_panel_pinch_wanted())
		return 0;
	for (int i = 0; i < 10; ++i)
		if (&g_fingers[i] != f && g_fingers[i].id &&
		    g_fingers[i].what == C_PANEL) {
			g_fingers[i].what = C_PPINCH;
			f->ctl = -1, f->what = C_PPINCH;
			g_ppinch_d0 = ppinch_spread();
			xi_panel_pinch_set(1, 1.0f);
			return 1;
		}
	return 0;
}

/* on the game itself: portrait's top half, or anywhere off the controls in landscape */
#ifndef FFXI_IOS
static int touch_drawer_model(void)
{
	return 0;
}
static int touch_drawer_orphan(void)
{
	return 0;
}
#endif
static int on_game(float y)
{
	return g_panel_top <= 0.0f || y < g_panel_top;
}

/* A finger at x, y (points) for the mods. 1 if a mod has it. */
static int mod_pointer(SDL_FingerID id, int phase, float x, float y)
{
	int ww = 0, wh = 0;
	float ux, uy;

	if (!g_win || !SDL_GetWindowSize(g_win, &ww, &wh))
		return 0;
	xi_window_to_ui(x * g_scale, y * g_scale, ww, wh, &ux, &uy);
	return mods_pointer((int)(id & 0x7FFFFFFF), phase, ux, uy);
}

static void finger_down(const SDL_TouchFingerEvent *e, float x, float y, int w,
			int h)
{
	Finger *f = finger(0);
	if (!f)
		return;
	int i = hit(x, y);
	if (!g_editing && mod_pointer(e->fingerID, MOD_DOWN, x, y)) {
		*f = (Finger){ e->fingerID, -1,		  C_MOD, x, y, x,
			       y,	    e->timestamp, 0,	 0, 0 };
		return;
	}
	*f =
		(Finger){ e->fingerID,	i, C_NONE, x, y, x, y,
			  e->timestamp, 0, 0,	   0 };
	if (ppinch_start(
		    f)) /* (fullui-map) a second finger on a page that pinches */
		return;
	if (g_more && !g_editing &&
	    (i < 0 || (!g_ctl[i].pop && g_ctl[i].ctl != C_MORE))) {
		g_more = 0;
		f->ctl = -1;
		if (g_win)
			layout(g_win, 1);
		return;
	}
	if (g_editing && (i < 0 || g_ctl[i].ctl != C_TOGGLE) &&
	    on_band_foot(y)) /* the band's foot: its share */
	{
		f->ctl = -1, f->what = C_BAND, f->ox = g_band_frac;
		return;
	}
	if (g_editing) /* the toggle, Reset, Done, or a group to move: nothing reaches the game */
	{
		int g = i >= 0 && g_ctl[i].group ? g_ctl[i].group :
			i < 0			 ? group_at(x, y) :
						   G_NONE;
		if (g)
			f->ctl = -1, f->what = C_DRAG, f->group = g,
			f->ox = g_off[g][0], f->oy = g_off[g][1];
		else if (i >= 0)
			f->what = g_ctl[i].ctl;
		return;
	}
	if (i >= 0) {
		f->what = g_ctl[i].ctl;
		if (g_shown &&
		    g_ctl[i].hold) /* sent once held long enough (held_long) */
		{
			HoldWait *w = (HoldWait *)SDL_malloc(sizeof *w);
			w->id = e->fingerID, w->ctl = i,
			w->window = e->windowID;
			SDL_AddTimer(g_ctl[i].hold_ms > 0 ?
					     (Uint32)g_ctl[i].hold_ms :
					     HOLD_SEND_MS,
				     held_long, w);
		} else if (g_shown)
			press(i, 1, e->windowID);
	}
#ifdef FFXI_IOS
	else if (g_shown && g_float && y < g_panel_top &&
		 modern_fullui_touch(1, x * g_density, y * g_density))
		f->ctl = -1,
		f->what =
			C_FULLUI; /* Full UI's floating layout: on a lifted window's popover */
	else if (g_shown && g_float && y < g_panel_top &&
		 xi_panel_hit(x * g_density, y * g_density))
		f->ctl = -1, f->what = C_PANEL,
		xi_panel_touch(1, x * g_density,
			       y * g_density); /* on a floating element */
#endif
	else if (g_shown && !g_fan && modern_fullui() > 0 &&
		 xi_panel_expanded() && g_band.h > 0 && y < g_band.y)
		f->ctl = -1, f->what = C_NONE,
		xi_panel_expand(
			0); /* Full UI: a tap on the picture above its raised page lowers it */
	else if (g_shown && !g_float &&
		 (g_fan ? fan_hit(x, y) :
			  in_band(x,
				  y))) /* the addons' panel: theirs, never the game's
                                                                    * (layout B: its fan slots and strip only) */
	{
		f->ctl = -1, f->what = C_PANEL;
		if (!g_fan &&
		    modern_fullui_touch(1, x * g_density, y * g_density))
			f->what =
				C_FULLUI; /* Full UI's window over the band: a tap, a drag */
		else
			xi_panel_touch(1, x * g_density, y * g_density);
	}
#ifdef FFXI_IOS
	else if (g_shown && g_fan &&
		 fan_disc(x, y) >=
			 0) /* layout B: a thumb on a disc, by where it landed (Onzozo:
                                                          * no careful presses): the rim a button, the centre the stick */
	{
		int d = fan_disc(x, y), b = fan_button(d, x, y);
		f->ctl = -1;
		if (b >=
		    0) /* the rim zone: that quarter's button, down now and held until the finger lifts, whatever it does */
		{
			f->what = C_FDISC, f->group = d, f->ox = (float)b,
			f->stage = 2;
			g_down[b] = 1, want_button(b, true);
			ios_haptic_tick();
		} else /* the centre zone: the stick at once, floating from where the thumb landed (left: move, right: the camera) */
		{
			f->what = d == 0 ? C_STICK : C_LOOK, f->group = d;
			sticks();
		}
	}
#endif
	else if (g_shown && g_strip && y >= g_panel_top &&
		 !stick_zone(x, y, w,
			     h)) /* (strip) between its controls: nothing */
		f->ctl = -1, f->what = C_NONE;
	else if (g_shown && !g_fan && g_readout.h > 0 && modern_fullui() > 0 &&
		 x >= g_readout.x && y >= g_readout.y &&
		 x < g_readout.x + g_readout.w &&
		 y < g_readout.y + g_readout.h && !stick_zone(x, y, w, h) &&
		 !rstick_zone(x, y))
		f->ctl = -1,
		f->what =
			C_READOUT; /* Full UI: the readout box, a swipe across cycles targets */
#ifdef FFXI_IOS
	else if (g_shown &&
		 g_drawer) /* (round 14) the drawer model: the left half the move stick, the right the camera, both
                                   * floating from where the finger landed; a quick tap either side a click (finger_up) */
	{
		f->what = x < (float)w * 0.5f ? C_STICK : C_LOOK;
		if (f->what == C_LOOK && frame_cam_zoom_supported())
			for (int i = 0; i < 10;
			     ++i) /* a second finger on the right half: the two pinch */
			{
				Finger *o = &g_fingers[i];
				if (o != f && o->id && o->what == C_LOOK) {
					o->what = f->what = C_PINCH;
					g_pinch_d0 = pinch_spread(),
					g_pinch_z0 = frame_cam_zoom_get();
					sticks();
					break;
				}
			}
	}
#endif
	else if (g_shown && edge_clear(y, h))
		f->ctl = -1, f->what = C_NONE;
	else if (g_shown) {
		f->what = stick_zone(x, y, w, h) ? C_STICK : C_LOOK;
		if (f->what == C_LOOK && rstick_zone(x, y))
			f->group =
				1; /* the camera's stick, drawn under the thumb */
		if (f->what == C_LOOK && !f->group && on_game(y) &&
		    frame_cam_zoom_supported())
			for (int i = 0; i < 10;
			     ++i) /* a second finger on the game: the two pinch, no camera turn, no tap */
			{
				Finger *o = &g_fingers[i];
				if (o != f && o->id && o->what == C_LOOK &&
				    !o->group && on_game(o->y0)) {
					o->what = f->what = C_PINCH;
					g_pinch_d0 = pinch_spread(),
					g_pinch_z0 = frame_cam_zoom_get();
					sticks();
					break;
				}
			}
	}
}

/*
 * A finger moved (g_lock held). A dragged group follows it, and a stick
 * finger moves its stick.
 */
static void finger_moved(Finger *f, float x, float y)
{
	f->x = x, f->y = y;
	if (f->what == C_MOD) {
		mod_pointer(f->id, MOD_MOVE, x, y);
		return;
	}
	if (f->what ==
	    C_FDISC) /* layout B: a rim button stays that button, wherever the finger slides */
		return;
	if (f->what == C_PANEL)
		xi_panel_touch(0, x * g_density, y * g_density);
	else if (f->what == C_PPINCH) {
		float d = ppinch_spread();
		if (g_ppinch_d0 > 8.0f && d > 1.0f)
			xi_panel_pinch_set(1, d / g_ppinch_d0);
	} else if (f->what == C_FULLUI)
		modern_fullui_touch(0, x * g_density, y * g_density);
	else if (f->what == C_BAND && g_band_room > 0 && g_win) {
		g_band_frac = SDL_clamp(f->ox + (y - f->y0) / g_band_room,
					BAND_MIN, BAND_MAX);
		layout(g_win, 1);
	} else if (f->what == C_DRAG && g_safe.w > 0 && g_win) {
		g_off[f->group][0] = f->ox + (x - f->x0) / g_safe.w;
		g_off[f->group][1] = f->oy + (y - f->y0) / g_safe.h;
		layout(g_win, 1);
	} else if (f->what == C_STICK || f->what == C_LOOK) {
		if (f->what == C_STICK && modern_fullui() > 0 &&
		    xi_panel_expanded() &&
		    fabsf(x - f->x0) + fabsf(y - f->y0) > 12.0f)
			xi_panel_expand(
				0); /* Full UI: moving off with the stick lowers a raised page */
		sticks();
	} else if (f->what == C_PINCH && g_pinch_d0 > 8.0f) {
		float d = pinch_spread();
		if (d >
		    1.0f) /* fingers apart: nearer (a smaller distance), together: further */
			frame_cam_zoom(g_pinch_z0 * g_pinch_d0 / d);
	}
}

static void finger_up_row(const SDL_TouchFingerEvent *e, Finger *f, float x,
			  float y);
static void finger_up(const SDL_TouchFingerEvent *e, Finger *f, float x,
		      float y)
{
	if (f->what == C_MOD) {
		mod_pointer(f->id,
			    e->type == SDL_EVENT_FINGER_CANCELED ? MOD_CANCEL :
								   MOD_UP,
			    x, y);
		memset(f, 0, sizeof(*f));
		return;
	}
	if (f->what ==
	    C_PPINCH) /* (fullui-map) the pinch ends: the press let go, the other finger does nothing more */
	{
		for (int i = 0; i < 10; ++i)
			if (&g_fingers[i] != f && g_fingers[i].id &&
			    g_fingers[i].what == C_PPINCH)
				g_fingers[i].what = C_NONE,
				g_fingers[i].ctl = -1;
		xi_panel_pinch_set(0, 1.0f);
		xi_panel_touch(2, x * g_density, y * g_density);
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what ==
	    C_FDISC) /* layout B: a rim button, down since touch-down, let go (held at least 80 ms so the game sees it) */
	{
		int b = (int)f->ox;
		if (b >= 0) {
			Uint64 held =
				e->timestamp > f->t0 ?
					(e->timestamp - f->t0) / 1000000ull :
					80ull;
			if (held >= 80ull)
				g_down[b] = 0, want_button(b, false);
			else
				SDL_AddTimer((Uint32)(80ull - held),
					     fan_release, (void *)(intptr_t)b);
		}
		memset(f, 0, sizeof *f);
		return;
	}
	/* a pop-up control used (not Ctrl / Alt, which latch with the pop-up open): the pop-up closes */
	int pop = f->ctl >= 0 && f->ctl < g_nctl && g_ctl[f->ctl].pop &&
		  g_ctl[f->ctl].ctl != C_LATCH && hit(x, y) == f->ctl;
	finger_up_row(e, f, x, y);
	if (pop && g_more) {
		g_more = 0;
		if (g_win)
			layout(g_win, 1);
	}
}

static void finger_up_row(const SDL_TouchFingerEvent *e, Finger *f, float x,
			  float y)
{
	int over = f->ctl >= 0 &&
		   hit(x, y) ==
			   f->ctl; /* as iOS's buttons: on release, over it */
	if ((f->what == C_UTIL || f->what == C_MORE || f->what == C_LATCH ||
	     f->what == C_MOUNT || f->what == C_SOUND) &&
	    !g_editing) {
		const Control *c = &g_ctl[f->ctl];
		Uint64 held = e->timestamp - f->t0;
		int armed = f->what == C_LATCH || f->what == C_MOUNT ||
			    f->what == C_SOUND || g_land || g_strip ||
			    held >= ROW_HOLD_NS; /* the row's: held 300 ms;
                                                                                     * landscape's menu: a tap */
		if (!armed)
			over = 0;
		if (over && f->what == C_UTIL &&
		    c->btn ==
			    0) /* landscape's Run: the utility addon's auto-run */
			xi_panel_util_event(0, 4);
		else if (over &&
			 f->what ==
				 C_UTIL) /* the addon's: released 300-800 ms <me>, held on to 800 <t> */
			xi_panel_util_event(c->btn,
					    held >= UTIL_HOLD_NS ? 2 : 1);
		else if (over && f->what == C_MORE) {
			g_more = !g_more;
			if (g_win)
				layout(g_win, 1);
		} else if (over &&
			   f->what ==
				   C_LATCH) /* Ctrl / Alt: the trigger held down until tapped again */
		{
			int k = c->btn == SDL_GAMEPAD_AXIS_RIGHT_TRIGGER;
			g_latch[k] = !g_latch[k];
			want_axis(c->btn, g_latch[k] ? SDL_JOYSTICK_AXIS_MAX :
						       SDL_JOYSTICK_AXIS_MIN);
			fprintf(stderr, "[touch] %s %s\n", k ? "Alt" : "Ctrl",
				g_latch[k] ? "latched" : "released");
		} else if (over && f->what == C_MOUNT)
			xi_panel_util_event(0, 3);
		else if (over && f->what == C_SOUND &&
			 c->btn ==
				 0) /* Sound reset: the session and the output again */
			xi_sound_reset("the Utility menu");
		else if (over && f->what == C_SOUND &&
			 c->btn ==
				 3) /* (strip) Touch Controller turned: the strip or classic, kept */
		{
			touch_land_style(!land_style());
			g_more = 0;
			if (g_win)
				layout(g_win, 1);
		} else if (over && f->what == C_SOUND &&
			   c->btn ==
				   2) /* (round 12) Full UI: on or off (the game's thread does it) */
		{
			g_more = 0;
			touch_mode_menu("the Utility pop-up");
			if (g_win)
				layout(g_win, 1);
		} else if (over &&
			   f->what == C_SOUND) /* Mute: on or off, kept */
			dsound_set_muted(!dsound_muted());
#ifdef FFXI_IOS
		if (over)
			ios_haptic_tick();
#endif
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what ==
	    C_READOUT) /* a swipe across: the D-pad's left or right tapped, as its own press is */
	{
		float dx = x - f->x0, dy = y - f->y0;
		if (fabsf(dx) > 24.0f && fabsf(dx) > 1.5f * fabsf(dy)) {
			int b = dx > 0 ? SDL_GAMEPAD_BUTTON_DPAD_RIGHT :
					 SDL_GAMEPAD_BUTTON_DPAD_LEFT;
			g_down[b] = 1, want_button(b, true);
			SDL_AddTimer(80, fan_release, (void *)(intptr_t)b);
#ifdef FFXI_IOS
			ios_haptic_tick();
#endif
		}
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what == C_PANEL || f->what == C_FULLUI) {
		if (f->what == C_FULLUI)
			modern_fullui_touch(2, x * g_density, y * g_density);
		else
			xi_panel_touch(2, x * g_density, y * g_density);
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what ==
	    C_PINCH) /* the other finger stays down doing nothing until it lifts */
	{
		for (int i = 0; i < 10; ++i)
			if (&g_fingers[i] != f && g_fingers[i].id &&
			    g_fingers[i].what == C_PINCH)
				g_fingers[i].what = C_NONE;
		fprintf(stderr, "[touch] camera distance x%.2f\n",
			frame_cam_zoom_get());
		memset(f, 0, sizeof *f);
		sticks();
		return;
	}
	if (f->what == C_BAND) {
		save_layout();
		memset(f, 0, sizeof *f);
		refresh(SDL_GetWindowFromID(e->windowID));
		return;
	}
	if (f->what == C_PREBACK) {
		if (over &&
		    e->timestamp - f->t0 >=
			    EDIT_HOLD_NS) /* held: the pad, until the game */
			g_pre_pad = 1,
			fprintf(stderr,
				"[touch] before the game: Back held, the pad up\n");
		else if (over)
			escape(e->windowID, "Back (before the game)");
		memset(f, 0, sizeof *f);
		refresh(SDL_GetWindowFromID(e->windowID));
		return;
	}
	if (f->what == C_TOGGLE && over) {
		if (g_editing) /* a tap while editing: done */
			g_editing = 0, save_layout();
		else if (e->timestamp - f->t0 >=
			 EDIT_HOLD_NS) /* held: edit the layout */
			g_editing = 1, g_hidden = 0;
		else
			g_hidden = !g_hidden;
		memset(f, 0, sizeof *f);
		refresh(SDL_GetWindowFromID(e->windowID));
		return;
	}
	if (f->what ==
	    C_KRAKEN) /* (hot-host) Touch again, as the three-finger sheet's Touch (the game's thread does it) */
	{
		if (over && !g_editing) {
			touch_mode_menu("the Kraken button");
#ifdef FFXI_IOS
			ios_haptic_tick();
#endif
		}
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what == C_TRUSTS && !g_editing) {
		if (over) {
			xi_panel_trusts_toggle();
			fprintf(stderr, "[touch] Trusts view %s\n",
				xi_panel_trusts() ? "on" : "off");
#ifdef FFXI_IOS
			ios_haptic_tick();
#endif
		}
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what == C_PADCFG && over && !g_editing) {
		modern_open_gamepad();
		memset(f, 0, sizeof *f);
		return;
	}
	if (f->what == C_LOCK &&
	    over) /* unlock edits the layout; lock keeps it */
	{
		if (g_editing)
			save_layout();
		g_editing = !g_editing;
		memset(f, 0, sizeof *f);
		refresh(SDL_GetWindowFromID(e->windowID));
		return;
	}
	if (f->what == C_DRAG ||
	    ((f->what == C_RESET || f->what == C_DONE) && over)) {
		if (f->what == C_RESET)
			memset(g_off, 0, sizeof g_off);
		if (f->what == C_DONE)
			g_editing = 0;
		save_layout();
		memset(f, 0, sizeof *f);
		refresh(SDL_GetWindowFromID(e->windowID));
		return;
	}
	if (g_editing) {
		memset(f, 0, sizeof *f);
		return;
	}
	int tapped = (f->what == C_STICK || f->what == C_LOOK) &&
		     e->timestamp - f->t0 < TAP_NS &&
		     fabsf(x - f->x0) < TAP_MOVE && fabsf(y - f->y0) < TAP_MOVE;
	if (f->ctl >= 0 && (!g_ctl[f->ctl].hold || f->sent))
		press(f->ctl, 0, e->windowID);
	else if (tapped && g_rstick &&
		 (f->what == C_STICK ||
		  f->group == 1)) /* portrait: on a stick, its click */
		stick_click(f->what == C_LOOK, e->windowID);
	else if (tapped &&
		 !(g_strip &&
		   f->what ==
			   C_STICK)) /* (strip: a tap on the stick's zone, nothing) */
		click(e->windowID, x,
		      y); /* a tap on the game: its menus, its targets */
	else if (f->what == C_LOOK && f->group != 1 &&
		 e->timestamp - f->t0 < FLICK_NS && fabsf(x - f->x0) >= FLICK &&
		 fabsf(x - f->x0) > 2 * fabsf(y - f->y0))
		g_swipe = x > f->x0 ? 1 : -1; /* off the sticks: a swipe */
	memset(f, 0, sizeof *f);
	sticks();
}

/*
 * A mouse or trackpad pointer (the simulator's from a Mac, an iPad's)
 * acts as one more finger while its left button is down (g_lock held).
 * Returns 0 when the event is ours, 1 when it is the game's.
 */
#define POINTER_FINGER ((SDL_FingerID) - 2)

static int pointer(const SDL_Event *e)
{
	Finger *f = finger(POINTER_FINGER);
	if (e->type == SDL_EVENT_MOUSE_MOTION) {
		if (!f)
			return 1; /* hovering: the game's cursor */
		finger_moved(f, e->motion.x / g_scale, e->motion.y / g_scale);
		draw();
		return 0;
	}
	SDL_TouchFingerEvent t;
	SDL_zero(t);
	t.fingerID = POINTER_FINGER, t.timestamp = e->button.timestamp,
	t.windowID = e->button.windowID;
	int w = 0, h = 0;
	window_points(SDL_GetWindowFromID(t.windowID), &w, &h);
	float x = e->button.x / g_scale, y = e->button.y / g_scale;
	if (e->type == SDL_EVENT_MOUSE_BUTTON_DOWN && !f)
		finger_down(&t, x, y, w, h);
	else if (e->type == SDL_EVENT_MOUSE_BUTTON_UP && f)
		finger_up(&t, f, x, y);
	draw();
	return 0;
}

/*
 * While the controls are up, fingers own the mouse. SDL's mouse events
 * made from touches are dropped, and a pointer counts as a finger. Only
 * our own clicks (click()) reach the game.
 */
static bool SDLCALL keep_event(void *unused, SDL_Event *e)
{
	(void)unused;
	int button = e->type == SDL_EVENT_MOUSE_BUTTON_DOWN ||
		     e->type == SDL_EVENT_MOUSE_BUTTON_UP;
	if (!button && e->type != SDL_EVENT_MOUSE_MOTION)
		return true;
	SDL_MouseID which = button ? e->button.which : e->motion.which;
	if (which == CLICK_MOUSE)
		return true;
	/* the sign-in screen (the game not up yet): the phone's own touches, as they are (Onzozo: a tap on
     * a field had to be quick and still to count, a long press for Paste never did) */
	if (!g_in_game)
		return true;
	float x = (button ? e->button.x : e->motion.x) / g_scale,
	      y = (button ? e->button.y : e->motion.y) / g_scale;
	SDL_LockMutex(g_lock);
	int keep;
	int i = hit(x, y);
	if (!g_shown &&
	    !(i >= 0 &&
	      (g_ctl[i].ctl == C_TOGGLE || g_ctl[i].ctl == C_PREBACK)) &&
	    !finger(POINTER_FINGER))
		keep = 1; /* hidden: only the toggle is ours */
	else if (which == SDL_TOUCH_MOUSEID)
		keep = 0;
	else if (button && e->button.button != SDL_BUTTON_LEFT)
		keep = 1;
	else
		keep = pointer(e);
	SDL_UnlockMutex(g_lock);
	return keep;
}

/* ---- (modes) three fingers held still on the picture, in the game: iOS's sheet of the three ways to play. Needs no
 * Lua (a broken Full UI must not trap anyone); hidden before the game (the sign-in and the character list are not ours) */
static FuHold g_hold;
static Uint32 SDLCALL mode_hold_timer(void *unused, SDL_TimerID id,
				      Uint32 interval)
{
	(void)unused, (void)id, (void)interval;
	SDL_LockMutex(g_lock);
	int go = fu_hold_check(&g_hold, (double)SDL_GetTicksNS() / 1e9) &&
		 g_in_game && !modern_pregame();
	SDL_UnlockMutex(g_lock);
	if (go) {
		touch_mode_menu("three fingers held");
	}
	return 0;
}
static void mode_hold_event(const SDL_Event *e, float x, float y)
{
	long long id = (long long)e->tfinger.fingerID;
	if (e->type == SDL_EVENT_FINGER_DOWN) {
		fu_hold_down(&g_hold, id, x, y, (double)SDL_GetTicksNS() / 1e9);
		if (g_hold.n == 3 && !g_hold.extra)
			SDL_AddTimer((Uint32)(FU_HOLD_S * 1000.0) + 30,
				     mode_hold_timer, NULL);
	} else if (e->type == SDL_EVENT_FINGER_MOTION)
		fu_hold_move(&g_hold, id, x, y);
	else
		fu_hold_up(&g_hold, id);
}
/* (modes) Game mode on or off (Lua's xi.panel.game_mode, the host's own sheet): the controls follow at once */
void touch_game_mode_set(int on)
{
	if (!!on == SDL_GetAtomicInt(&g_game_hide))
		return;
	SDL_SetAtomicInt(&g_game_hide, !!on);
	fprintf(stderr, "[touch] Game mode %s\n",
		on ? "on: nothing of ours drawn" : "off");
	SDL_LockMutex(g_lock);
	refresh(g_win);
	SDL_UnlockMutex(g_lock);
}
/* (modes) a real controller connecting: Game mode offered, once a connection */
static FuPadOffer g_offer;
static void controller_added(const SDL_Event *e)
{
	SDL_JoystickID id = e->gdevice.which;
	int ours = id == g_vid || SDL_IsJoystickVirtual(id);
	if (e->type == SDL_EVENT_GAMEPAD_REMOVED) {
		fu_offer_gone(&g_offer, (unsigned)id);
		return;
	}
	int cur = fu_mode_now(modern_fullui(), SDL_GetAtomicInt(&g_game_hide));
	if (!fu_offer_should(&g_offer, (unsigned)id, ours, cur,
			     g_in_game && !modern_pregame()))
		return;
	/* (Kraken UI) nothing pops up and nothing switches: a real controller just works in every mode (its first
	 * press puts the on-screen pad away, a touch brings it back); Game mode is picked from the one menu */
	const char *name = SDL_GetGamepadNameForID(id);
	fprintf(stderr, "[touch] controller connected (%s)\n",
		name ? name : "?");
}

static bool SDLCALL touch(void *unused, SDL_Event *e)
{
	static SDL_FingerID
		swiping; /* the finger that started at the edge, else 0 */
	static float sx0, sy0;
	static Uint64 start;
	(void)unused;
	if (e->type == SDL_EVENT_WINDOW_SHOWN ||
	    e->type == SDL_EVENT_WINDOW_SAFE_AREA_CHANGED ||
	    e->type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED ||
	    e->type == SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED ||
	    e->type == SDL_EVENT_WINDOW_RESIZED) {
		SDL_LockMutex(g_lock);
		refresh(SDL_GetWindowFromID(e->window.windowID));
		SDL_UnlockMutex(g_lock);
		return true;
	}
	if (e->type == SDL_EVENT_GAMEPAD_BUTTON_DOWN ||
	    e->type == SDL_EVENT_GAMEPAD_AXIS_MOTION) {
		controller_event(e);
		return true;
	}
	if (e->type == SDL_EVENT_GAMEPAD_ADDED ||
	    e->type == SDL_EVENT_GAMEPAD_REMOVED) {
		controller_added(e);
		return true;
	}
	if (e->type == SDL_EVENT_KEY_DOWN &&
	    e->key.scancode == SDL_SCANCODE_AC_BACK && !e->key.repeat) {
		escape(e->key.windowID, "Back");
		return true;
	}
	if (e->type == SDL_EVENT_SCREEN_KEYBOARD_SHOWN ||
	    e->type == SDL_EVENT_SCREEN_KEYBOARD_HIDDEN) {
		SDL_LockMutex(g_lock);
		draw(); /* dimmed, or back */
		SDL_UnlockMutex(g_lock);
		return true;
	}
	if (e->type != SDL_EVENT_FINGER_DOWN &&
	    e->type != SDL_EVENT_FINGER_MOTION &&
	    e->type != SDL_EVENT_FINGER_UP &&
	    e->type != SDL_EVENT_FINGER_CANCELED)
		return true;
	if (!g_in_game)
		return true; /* the sign-in screen's touches are its own (keep_event): no stick, no pad, no taps made into clicks */
	if (e->type == SDL_EVENT_FINGER_DOWN && SDL_GetAtomicInt(&g_pad_used) &&
	    !game_hidden() && !g_dual.on) {
		SDL_SetAtomicInt(
			&g_pad_used,
			0); /* back to the touch controls; this touch only brings them */
		SDL_LockMutex(g_lock);
		refresh(SDL_GetWindowFromID(e->tfinger.windowID));
		SDL_UnlockMutex(g_lock);
		return true;
	}
	int w = 0, h = 0;
	window_points(SDL_GetWindowFromID(e->tfinger.windowID), &w, &h);
	float x = e->tfinger.x * (float)w, y = e->tfinger.y * (float)h;
#ifdef __ANDROID__
	if (g_dual.on)
		y = e->tfinger.touchID == PAD_TOUCH ?
			    g_dual.top +
				    e->tfinger.y * ((float)h - g_dual.top) :
			    e->tfinger.y * g_dual.top;
#endif
	SDL_LockMutex(g_lock);
	if (e->type == SDL_EVENT_FINGER_DOWN && modern_fullui_busy()) {
		/* (hot-flap) a game menu session's transition running (~220 ms): a new finger waits (nothing it could hit is where
         * it will rest yet); fingers already down still move and lift */
		SDL_UnlockMutex(g_lock);
		return true;
	}
	mode_hold_event(e, x, y);
	Finger *f = finger(e->tfinger.fingerID);
	if (e->type == SDL_EVENT_FINGER_DOWN) {
		if (!swiping && BACK_SWIPE && !touch_drawer_model() &&
		    e->tfinger.x < EDGE && hit(x, y) < 0 &&
		    !(g_float ? xi_panel_hit(x * g_density, y * g_density) :
				in_band(x, y)))
			swiping = e->tfinger.fingerID, sx0 = e->tfinger.x,
			sy0 = e->tfinger.y, start = e->tfinger.timestamp;
		else if (swiping)
			swiping = 0; /* a second finger: not the back gesture */
		finger_down(&e->tfinger, x, y, w, h);
	} else if (e->type == SDL_EVENT_FINGER_MOTION) {
		if (f)
			finger_moved(f, x, y);
		if (e->tfinger.fingerID == swiping) {
			float dx = e->tfinger.x - sx0,
			      dy = fabsf(e->tfinger.y - sy0);
			if (e->tfinger.timestamp - start > SWIPE_NS)
				swiping = 0;
			else if (dx >= SWIPE && dx > dy) {
				swiping = 0;
				if (f && f->what == C_FDISC &&
				    f->ox >=
					    0.0f) /* a disc's rim button held: let it go first */
					g_down[(int)f->ox] = 0,
					want_button((int)f->ox, false);
				if (f) /* not a click, not the stick: the gesture's */
					f->what = C_NONE, f->ctl = -1, sticks();
				escape(e->tfinger.windowID,
				       "swipe from the left edge");
			}
		}
	} else if (f) {
		if (e->tfinger.fingerID == swiping)
			swiping = 0;
		if (e->type == SDL_EVENT_FINGER_CANCELED)
			f->t0 = 0; /* never a tap */
		finger_up(&e->tfinger, f, x, y);
	}
	draw(); /* draw now: the sign-in screen has no frame hook */
	SDL_UnlockMutex(g_lock);
	return true;
}

#ifdef FFXI_IOS
/* (hot-art) the strip's stroked outline (fu_strip.h FU_STRIP_STROKE_*): a ring just outside a body bw by bh (half
 * sizes, pixels; round where they are equal) centred at x, y, the accent while pressed */
static void strip_stroke(GfxTouchShape *s, int *n, float x, float y, float bw,
			 float bh, int pressed, float alpha, float d)
{
	if (*n >= GFX_TOUCH_MAX)
		return;
	float o = fu_strip_stroke_r(0.0f) * d;
	s[(*n)++] =
		(GfxTouchShape){ x,
				 y,
				 bw + o,
				 bh + o,
				 GFX_TOUCH_STROKE,
				 (int)(FU_STRIP_STROKE_PT * d * 100.0f + 0.5f),
				 pressed != 0,
				 (pressed ? 1.0f : FU_STRIP_STROKE_ALPHA) *
					 alpha,
				 "" };
}
#endif

/* --- drawing ------------------------------------------------------------------------------------ */
#ifdef FFXI_IOS
/* (matte) a stick's layers (fu_matte_stick.h) in a well of radius r at cx, cy
 * (pixels), tilted nx, ny. Let go, it springs back. Returns the new count. */
static int matte_stick(GfxTouchShape *s, int n, int which, float cx, float cy,
		       float r, float nx, float ny, int held, float alpha)
{
	static const int ART[] = {
		[FM_SL_SHADOW] = GFX_ART_STICK_SHADOW,
		[FM_SL_NECK] = GFX_ART_STICK_NECK,
		[FM_SL_CAP] = GFX_ART_STICK_L,
		[FM_SL_GLOSS] = GFX_ART_STICK_GLOSS,
	};
	static FmSpring spring[2];
	static Uint64 at[2];
	Uint64 now = SDL_GetTicks();
	FmStickLayer l[FM_SL_MAX];

	fm_spring_step(&spring[which], nx, ny, held,
		       at[which] ? (float)(now - at[which]) / 1000.0f : 0.0f);
	at[which] = now;
	int nl = fm_stick_layers(cx, cy, r, spring[which].x, spring[which].y,
				 l);
	for (int i = 0; i < nl && n < GFX_TOUCH_MAX; ++i) {
		int art = ART[l[i].what];
		if (art == GFX_ART_STICK_L && which)
			art = GFX_ART_STICK_R;
		s[n++] = (GfxTouchShape){ l[i].x, l[i].y, l[i].hw, l[i].hh,
					  GFX_TOUCH_ART, art, 0,
					  l[i].a * alpha, "" };
	}
	return n;
}
#endif

static void draw(void)
{
	GfxTouchShape s[GFX_TOUCH_MAX];
	int n = 0;
	float d = g_density;
	int pressed[GFX_TOUCH_MAX] = { 0 }, holding[GFX_TOUCH_MAX] = { 0 },
	    dragged = G_NONE;
	const Finger *stick = NULL;
	const Finger *look = NULL; /* portrait: a thumb on the camera's stick */
	for (int i = 0; i < 10; ++i) {
		if (g_fingers[i].id && g_fingers[i].what == C_LOOK &&
		    g_fingers[i].group == 1)
			look = &g_fingers[i];
		if (g_fingers[i].id && g_fingers[i].ctl >= 0 &&
		    g_fingers[i].ctl < g_nctl) {
			if (g_ctl[g_fingers[i].ctl].hold && !g_fingers[i].sent)
				holding[g_fingers[i].ctl] =
					1; /* not yet: it pulses */
			else
				pressed[g_fingers[i].ctl] = 1;
		}
		if (g_fingers[i].id && g_fingers[i].what == C_DRAG)
			dragged = g_fingers[i].group;
		if (g_fingers[i].id && g_fingers[i].what == C_STICK)
			stick = &g_fingers[i];
	}
	/* Dim while iOS's keyboard is up. It covers the lower half. */
	SDL_Window *focus = SDL_GetKeyboardFocus();
	/* and iOS's keyboard really over the window (display_fit_keyboard, from UIKit's own notifications): the
     * game's chat line can stay open after a turn with no keyboard up, which left the pad faint until a zone */
	int typing = focus && SDL_TextInputActive(focus) &&
		     SDL_ScreenKeyboardShown(focus) && xi_chat_typing() &&
		     display_fit_keyboard() > 0.0f;
	static int was_typing = -1;
	if (typing != was_typing) {
		if (was_typing >= 0)
			fprintf(stderr,
				"[touch] %s (keyboard %d, text input %d)\n",
				typing ? "dimmed for typing" : "full again",
				focus && SDL_ScreenKeyboardShown(focus),
				focus && SDL_TextInputActive(focus));
		was_typing = typing;
	}
	float fade = typing ? 0.15f : 1.0f;
#ifdef FFXI_IOS
	if (g_matte && !g_land && !g_strip && !g_fan) /* the band is lit on the plate's screen */
		fade = 1.0f;
#endif
#ifdef FFXI_IOS
	/* the portrait pad in crystal and mythril (assets/crystal, gfx_metal.m's pictures): the picture behind
     * the band and the pad, the D-pad a silver compass, the face buttons gems with their names under
     * them, the sticks' bases, the pills; the plain shapes where a picture is missing */
	/* Full UI (round 6: iOS's look its default again, /fullui pad art for the pictures): the shapes in iOS's
     * native look (gfx_metal.m ios_ctl), no pictures - the same controls, touch areas and holds where they are */
	int fu_ios = modern_fullui_pad_ios() && !g_fan && !g_land;
	const int skins =
		g_strip ?
			xi_gui_pad_skins(-1) :
			1; /* (hot-strip) off (the default): Full UI's glass behind the strip;
                                                            * (hot-art) its buttons crystal's art either way, stroked */
	gfx_set_touch_ios(fu_ios || fu_skins_ios_look(g_strip, skins));
	int art = !fu_ios && g_shown && (g_disc[0].r > 0.0f || g_fan) &&
		  (g_panel_top > 0.0f || g_land) && g_win;
	const int mat = art && g_matte && !g_land && !g_strip && !g_fan; /* (matte) on the plate */
	if (mat) /* the plate's picture for the band as tall as it is now */
		ios_pad_plate(fm_band_rows(&g_mt, fm_y(&g_mt, FM_BODY) - g_panel_top));
	if (art) {
		int ww = 0, wh = 0;
		window_points(g_win, &ww, &wh);
		float top = g_panel_top;
		if (!g_land) /* landscape: the game behind it all, no backdrop */
			s[n++] = (GfxTouchShape){ ww * 0.5f * d,
						  (top + wh) * 0.5f * d,
						  ww * 0.5f * d,
						  (wh - top) * 0.5f * d,
						  GFX_TOUCH_ART,
						  GFX_ART_BG,
						  0,
						  1.0f,
						  "" };
		if (!g_fan) /* layout B draws its own discs (below) */
			s[n++] = (GfxTouchShape){ g_disc[0].x * d,
						  g_disc[0].y * d,
						  g_disc[0].r * 1.06f * d,
						  g_disc[0].r * 1.06f * d,
						  GFX_TOUCH_ART,
						  GFX_ART_DPAD,
						  0,
						  typing ? 0.8f : fade,
						  "" };
	}
	if (g_shown && g_strip &&
	    n < GFX_TOUCH_MAX) /* (strip) the panel's picture behind the strip, as portrait's behind its pad */
	{
		int ww = 0, wh = 0;
		float W = g_win && window_points(g_win, &ww, &wh) ?
				  (float)ww :
				  g_safe.x * 2.0f + g_safe.w;
		if (g_mstrip) /* (matte) the strip's own picture: body, the band's glass, keys, the stick's well */
		{
			FmStripPart part[12];
			int np = fm_strip_parts(&g_sl, d, kraken_want(), part, &g_mwell);
			ios_pad_strip_plate((int)(W * d), (int)(g_sl.h * d), part, np);
		}
		if (fu_look_backdrop(skins, xi_gui_pad_look(-1)) == FU_BACKDROP_ART)
			s[n++] =
				(GfxTouchShape){ W * 0.5f * d,
						 (g_sl.top + g_sl.h * 0.5f) * d,
						 W * 0.5f * d,
						 g_sl.h * 0.5f * d,
						 GFX_TOUCH_ART,
						 GFX_ART_BG,
						 0,
						 1.0f,
						 "" };
		else /* (hot-strip) Full UI's dark glass, its accent along the top (hot-flap: it zooms with the strip, below) */
			s[n++] =
				(GfxTouchShape){ W * 0.5f * d,
						 (g_sl.top + g_sl.h * 0.5f) * d,
						 W * 0.5f * d,
						 g_sl.h * 0.5f * d,
						 GFX_TOUCH_PANEL,
						 0,
						 0,
						 1.0f,
						 "" };
	}
	/* Full UI's iOS pad: the D-pad's disc is the control itself, its four segments lit by the directions held */
	int dpad_down = 0;
	for (int i = 0; i < g_nctl && fu_ios; ++i)
		if (g_ctl[i].group == G_DPAD && g_ctl[i].ctl == C_BUTTON &&
		    (pressed[i] || holding[i] || g_down[g_ctl[i].btn]))
			dpad_down |=
				g_ctl[i].btn == SDL_GAMEPAD_BUTTON_DPAD_UP ?
					GFX_PRESS_UP :
				g_ctl[i].btn == SDL_GAMEPAD_BUTTON_DPAD_DOWN ?
					GFX_PRESS_DOWN :
				g_ctl[i].btn == SDL_GAMEPAD_BUTTON_DPAD_LEFT ?
					GFX_PRESS_LEFT :
					GFX_PRESS_RIGHT;
	for (int k = 0; k < 2 && g_shown && !art;
	     ++k) /* the discs under their buttons */
		if (g_disc[k].r > 0.0f)
			/* the discs drawn whole, quarters marked (Onzozo's mockups); Android's overlay draws a plain ring */
			s[n++] =
				(GfxTouchShape){ g_disc[k].x * d,
						 g_disc[k].y * d,
						 g_disc[k].r * d,
						 g_disc[k].r * d,
						 GFX_TOUCH_RING,
						 k ? GFX_SYM_DISC_FACE :
						     GFX_SYM_DISC,
						 k ? 0 : dpad_down,
						 (fu_ios ? 1.0f : 0.95f) * fade,
						 "" };
#else
	const int art = 0, fu_ios = 0;
	for (int k = 0; k < 2 && g_shown;
	     ++k) /* the discs under their buttons */
		if (g_disc[k].r > 0.0f)
			s[n++] = (GfxTouchShape){ g_disc[k].x * d,
						  g_disc[k].y * d,
						  g_disc[k].r * d,
						  g_disc[k].r * d,
						  GFX_TOUCH_RING,
						  0,
						  0,
						  0.75f * fade,
						  "" };
#endif
	for (int i = 0; i < g_nctl && n < GFX_TOUCH_MAX - 6; ++i) {
		const Control *c = &g_ctl[i];
		GfxTouchShape *t = &s[n++];
		memset(t, 0, sizeof *t);
		t->x = c->x * d, t->y = c->y * d, t->hw = c->hw * d,
		t->hh = c->hh * d;
		t->kind = c->kind, t->sym = c->sym,
		t->pressed = pressed[i] || (c->group && c->group == dragged);
		int lit =
			0; /* (Full UI's iOS pad: latched / active, apart from a finger on it) */
		if (c->ctl == C_TRUSTS &&
		    xi_panel_trusts()) /* lit while the band is the Trusts view */
			t->pressed = 1, lit = 1;
#ifdef FFXI_IOS
		if (g_disc[0].r > 0.0f &&
		    (c->group == G_DPAD ||
		     c->group ==
			     G_FACE)) /* on its disc: the arrow or name alone */
			t->kind = GFX_TOUCH_INK, t->alpha = fade;
#endif
		t->alpha = 0.85f * fade;
		if (g_editing &&
		    c->group) /* editing: the groups that move pulse */
			t->alpha = 0.7f +
				   0.25f * sinf((float)SDL_GetTicks() / 160.0f);
		if (holding[i]) /* a hold control held, not yet long enough: a quick pulse */
			t->alpha = (0.55f + 0.4f * sinf((float)SDL_GetTicks() /
							60.0f)) *
				   fade,
			t->pressed = 1;
		if (c->label)
			snprintf(t->label, sizeof t->label, "%s", c->label);
#ifdef FFXI_IOS
		if (mat && c->ctl == C_KRAKEN) /* (matte) the plate's corner button is the switch: "UI" on it, small (the Kraken's
                                                * emblem is not round: it hid the button) */
		{
			float r = FM_CORNER_R * g_mt.u * d;
			t->x = fm_x(&g_mt, FM_MODE_X) * d, t->y = fm_y(&g_mt, FM_CORNER_Y) * d;
			t->kind = GFX_TOUCH_ART, t->sym = GFX_ART_PILL, t->pressed = 0, t->hw = r * 2.5f, t->hh = r, t->alpha = fade;
			snprintf(t->label, sizeof t->label, "UI");
			continue;
		}
#endif
		int util_used = 1;
		if (c->ctl == C_UTIL &&
		    c->btn == 0) /* landscape's Run: lit while auto-running */
		{
			int run_lit = 0;
			if (xi_panel_util_run_get(&run_lit) && run_lit)
				t->pressed = 1, lit = 1;
		} else if (c->ctl ==
			   C_UTIL) /* the addon's slot: its label, or its recast in seconds; lit; warning pulses */
		{
			char lab[16] = "";
			float cd = 0;
			int lit = 0, warn = 0;
			util_used = xi_panel_util_get(
				c->btn - 1, lab, sizeof lab, &cd, &lit, &warn);
			if (cd > 0.5f)
				snprintf(t->label, sizeof t->label,
					 cd >= 60 ? "%.0fm" : "%.0fs",
					 cd >= 60 ? ceilf(cd / 60.0f) :
						    ceilf(cd));
			else
				snprintf(t->label, sizeof t->label, "%s", lab);
			if (lit || warn)
				t->pressed = 1;
			lit = lit || warn;
		}
		if (c->ctl == C_LATCH &&
		    g_latch[c->btn == SDL_GAMEPAD_AXIS_RIGHT_TRIGGER])
			t->pressed = 1, lit = 1;
		if (c->ctl == C_SOUND && c->btn == 1 &&
		    dsound_muted()) /* Mute: lit while muted */
			t->pressed = 1, lit = 1;
		if (c->ctl == C_MORE && (g_more || g_latch[0] || g_latch[1]))
			t->pressed = 1, lit = 1;
		int run_lit = 0;
		if (is_run(c) && xi_panel_util_run_get(&run_lit) &&
		    run_lit) /* lit while auto-running */
			t->pressed = 1, lit = 1;
#ifdef FFXI_IOS
		if (art &&
		    c->group ==
			    G_DPAD) /* in the compass's picture: a light where it is pressed */
		{
			if (!t->pressed) {
				--n;
				continue;
			}
			t->kind = GFX_TOUCH_GLOW, t->sym = 0, t->label[0] = 0,
			t->hw = t->hh = c->hw * 1.6f * d;
			t->x = (g_disc[0].x + (c->x - g_disc[0].x) * 0.95f) * d,
			t->y = (g_disc[0].y + (c->y - g_disc[0].y) * 0.95f) * d;
		} else if (art && c->group == G_FACE &&
			   c->ctl ==
				   C_BUTTON) /* a gem, its name under it: the four raised a little */
		{
			const Disc *k = &g_disc[1];
			float g =
				k->r *
				(g_land ?
					 0.4f :
					 0.3f); /* landscape: bigger gems, no names (Onzozo) */
			if (g_land)
				t->label[0] = 0;
			t->kind = GFX_TOUCH_ART;
			t->sym = c->btn == SDL_GAMEPAD_BUTTON_NORTH ?
					 GFX_ART_TRIANGLE :
				 c->btn == SDL_GAMEPAD_BUTTON_WEST ?
					 GFX_ART_SQUARE :
				 c->btn == SDL_GAMEPAD_BUTTON_EAST ?
					 GFX_ART_CIRCLE :
					 GFX_ART_CROSS;
			t->x = c->x * d,
			t->y = (k->y + (c->y - k->y) * 0.82f - k->r * 0.1f) * d;
			t->hw = t->hh = g * d;
			if (mat) /* (matte) the button's own picture where the plate has it, no name */
				t->y = c->y * d, t->hw = t->hh = FM_FACE_ART * g_mt.u * d, t->label[0] = 0;
		} else if (art && c->kind == GFX_TOUCH_PILL &&
			   !(mat && c->pop)) /* a mythril pill, lit pressed (and Trusts while its view is up);
                                              * (matte) the pop-up's keys are not on the plate: the plain shape, the look's greys */
		{
			t->kind = GFX_TOUCH_ART,
			t->sym = t->pressed ? GFX_ART_PILL_LIT : GFX_ART_PILL;
			t->hw = c->hw * 1.12f * d,
			t->hh = c->hw * 1.12f / 2.875f * d;
			if (mat) /* (matte) the key is in the plate: its lit picture over it pressed, its name in capitals */
			{
				float u = g_mt.u, kh = c->ctl == C_TYPE ? FM_TYPE_HH * u : c->ctl == C_MORE ? FM_CORNER_R * u : FM_KEY_HH * u;
				for (char *p = t->label; *p; ++p)
					if (*p >= 'a' && *p <= 'z')
						*p = (char)(*p - 32);
				int down = t->pressed != 0;
				GfxTouchShape lab = *t; /* the name: small, across the key (gfx sizes a label by its shape's width) */
				lab.sym = GFX_ART_PILL, lab.pressed = 0, lab.hw = kh * 2.5f * d, lab.hh = kh * d, lab.alpha = fade;
				if (c->ctl == C_TYPE) /* right of the keyboard painted on the key */
					lab.x += 26.0f * u * d;
				if (is_run(c) || (c->ctl == C_UTIL && c->btn >= 1 && c->btn <= 3 && xi_panel_key_icon(c->btn - 1)))
					lab.x += 20.0f * u * d; /* right of the key's icon (Run's is painted on the plate) */
				if (down && c->ctl != C_MORE && n < GFX_TOUCH_MAX) /* the lit key over the plate's, then its name */
				{
					t->sym = GFX_ART_PILL_LIT, t->label[0] = 0, t->alpha = fade;
					t->hw = (c->ctl == C_TYPE ? FM_TYPE_HW + 4.0f : FM_KEY_HW + 4.0f) * u * d,
					t->hh = (c->ctl == C_TYPE ? FM_TYPE_HH + 4.0f : FM_KEY_HH + 4.0f) * u * d;
					s[n++] = lab;
				} else
					*t = lab;
				continue;
			}
			if (!holding[i])
				t->pressed =
					pressed[i] ||
					(c->group &&
					 c->group ==
						 dragged); /* lit, not brightened, for Trusts */
			if (!g_editing && !holding[i])
				t->alpha = fade;
		} else if (art && !holding[i] && !g_editing)
			t->alpha =
				fade; /* always there, whole (Onzozo: the pad is always visible) */
#endif
#ifdef FFXI_IOS
		if (fu_ios) /* Full UI's iOS pad (round 6): the same controls and touch areas, drawn as iOS would */
		{
			int fing =
				pressed[i] || holding[i] ||
				(c->group && c->group == dragged) ||
				((c->group == G_DPAD || c->group == G_FACE) &&
				 c->ctl == C_BUTTON && g_down[c->btn]);
			t->pressed = (lit ? GFX_PRESS_LIT : 0) |
				     (fing ? GFX_PRESS_FINGER : 0);
			if (c->kind == GFX_TOUCH_PILL &&
			    !(c->group ==
			      G_FACE)) /* a capsule a little wider than the touch area's body */
				t->hw = c->hw * 1.04f * d,
				t->hh = c->hh * 1.02f * d;
			if (holding[i] && !g_editing)
				t->alpha =
					fade; /* (the hold's bar fills under it: no pulse) */
			if (c->group == G_FACE && c->ctl == C_BUTTON &&
			    g_disc[1].r >
				    0.0f) /* a round button in the diamond, its glyph */
			{
				const char *lb = c->label ? c->label : "";
				t->kind = GFX_TOUCH_INK;
				t->hw = t->hh = g_disc[1].r * 0.36f * d;
				t->sym = !strcmp(lb, "Confirm") ?
						 GFX_SYM_CHECK :
					 !strcmp(lb, "Cancel") ? GFX_SYM_XMARK :
					 !strcmp(lb, "Menu")   ? GFX_SYM_MENU :
					 !strcmp(lb, "Target") ? GFX_SYM_SCOPE :
								 GFX_SYM_NONE;
				int slot =
					c->btn == SDL_GAMEPAD_BUTTON_NORTH ? 1 :
					c->btn == SDL_GAMEPAD_BUTTON_SOUTH ? 2 :
					c->btn == SDL_GAMEPAD_BUTTON_WEST  ? 3 :
									     4;
				t->pressed = (fing ? GFX_PRESS_FINGER : 0) |
					     (slot << 4);
				if (!holding[i] && !g_editing)
					t->alpha = fade;
			}
			if (c->group == G_DPAD && !holding[i] &&
			    !g_editing) /* the chevrons, whole (the disc shows the press) */
				t->alpha = fade;
		}
#endif
#ifdef FFXI_IOS
		if (g_strip && g_mstrip && !fu_ios && !c->pop) /* (matte) the keys are in the strip's picture: a light on a
                                                                * pressed one, its name small; the face buttons their pictures */
		{
			int pr = t->pressed != 0 || (c->ctl == C_BUTTON && g_down[c->btn]);
			int gem = c->ctl != C_BUTTON		       ? -1 :
				  c->btn == SDL_GAMEPAD_BUTTON_NORTH ? GFX_ART_TRIANGLE :
				  c->btn == SDL_GAMEPAD_BUTTON_WEST  ? GFX_ART_SQUARE :
				  c->btn == SDL_GAMEPAD_BUTTON_EAST  ? GFX_ART_CIRCLE :
				  c->btn == SDL_GAMEPAD_BUTTON_SOUTH ? GFX_ART_CROSS :
								       -1;
			t->kind = GFX_TOUCH_ART, t->alpha = fade;
			if (gem >= 0) {
				t->sym = gem, t->label[0] = 0, t->pressed = pr;
				t->hw = t->hh = fminf(c->hw, c->hh) * d; /* (its collar inside its place) */
			} else {
				const char *name = c->ctl == C_KRAKEN ? "UI" : c->ctl == C_MORE ? "UTILITY" : c->ctl == C_TYPE ? "TYPE" : "";
				GfxTouchShape lab = *t; /* (gfx sizes a name by its shape's width) */
				lab.sym = GFX_ART_PILL, lab.pressed = 0, lab.hw = c->hw * 0.74f * d, lab.hh = c->hh * 0.4f * d;
				snprintf(lab.label, sizeof lab.label, "%s", name);
				if (pr) {
					t->sym = GFX_ART_PILL_LIT, t->label[0] = 0, t->pressed = 0;
					t->hw = (c->hw - 2.0f) * d, t->hh = (c->hh - 2.0f) * d;
					if (*name && n < GFX_TOUCH_MAX)
						s[n++] = lab;
				} else if (*name)
					*t = lab;
				else {
					--n;
					continue;
				}
			}
		} else if (g_strip && !fu_ios &&
		    !c->pop) /* (hot-art) the strip's own buttons: crystal's art (the loaded set's), stroked */
		{
			int pr = t->pressed != 0 ||
				 (c->ctl == C_BUTTON && g_down[c->btn]);
			float bw = t->hw,
			      bh = t->kind == GFX_TOUCH_PILL ?
					   fminf(t->hw, t->hh) :
					   t->hw; /* touch_fs's body: hw, min(hw, hh) round */
			int gem = c->ctl == C_BUTTON ?
					  (c->btn == SDL_GAMEPAD_BUTTON_NORTH ?
						   GFX_ART_TRIANGLE :
					   c->btn == SDL_GAMEPAD_BUTTON_WEST ?
						   GFX_ART_SQUARE :
					   c->btn == SDL_GAMEPAD_BUTTON_EAST ?
						   GFX_ART_CIRCLE :
					   c->btn == SDL_GAMEPAD_BUTTON_SOUTH ?
						   GFX_ART_CROSS :
						   -1) :
					  -1;
			if (gem >=
			    0) /* a face button: crystal's painted gem filling its place, no name (landscape's rule, Onzozo) */
			{
				t->kind = GFX_TOUCH_ART, t->sym = gem,
				t->label[0] = 0, t->pressed = pr;
				t->hw = t->hh = fminf(c->hw, c->hh) *
						FU_STRIP_GEM_K * d;
				if (!holding[i] && !g_editing)
					t->alpha = fade;
				bw = bh = t->hw * FU_STRIP_GEM_RIM;
			} else if (c->ctl ==
				   C_KRAKEN) /* gfx_metal's strip Full UI button: a body 0.9 of its place */
				bw = t->hw * FU_STRIP_KRAKEN_K,
				bh = fminf(t->hw, t->hh) * FU_STRIP_KRAKEN_K;
			else /* crystal's glass body (touch_fs), a little in from its place: the ring fits between two of a block */
			{
				t->hw *= FU_STRIP_BODY_K,
					t->hh *= FU_STRIP_BODY_K;
				bw = t->hw, bh = t->kind == GFX_TOUCH_PILL ?
							 fminf(t->hw, t->hh) :
							 t->hw;
			}
			strip_stroke(s, &n, t->x, t->y, bw, bh, pr, t->alpha,
				     d);
		}
#endif
		(void)lit;
		if (c->ctl == C_UTIL && !util_used)
			t->alpha *= 0.4f; /* an empty slot: dim */
		if (typing && c->group == G_DPAD &&
		    !holding[i]) /* typing: the D-pad is the history's arrows, shown */
			t->alpha = 0.9f;
	}
#ifdef FFXI_IOS
	/* the utility row held: a thin gold bar filling along the pill's foot -- full at 300 ms for Run and
     * the dots; a slot's fills to 800 ms (its <t>), a tick mark at 300 (released after it: <me>) */
	for (int i = 0; i < 10 && g_row_foot > 0.0f; ++i) {
		Finger *f = &g_fingers[i];
		if (!f->id || f->ctl < 0 || f->ctl >= g_nctl || g_editing ||
		    n > GFX_TOUCH_MAX - 2)
			continue;
		const Control *c = &g_ctl[f->ctl];
		int run = c->ctl == C_BUTTON && c->hold &&
			  c->kind == GFX_TOUCH_PILL && c->y < g_row_foot &&
			  !c->pop;
		if (!(c->ctl == C_UTIL || c->ctl == C_MORE ||
		      (run && !f->sent)) ||
		    hit(f->x, f->y) != f->ctl)
			continue;
		Uint64 held = SDL_GetTicksNS() - f->t0;
		float full = c->ctl == C_UTIL ? (float)UTIL_HOLD_NS :
						(float)ROW_HOLD_NS;
		float k = SDL_clamp((float)held / full, 0.0f, 1.0f);
		int stage = held >= UTIL_HOLD_NS && c->ctl == C_UTIL ? 2 :
			    held >= ROW_HOLD_NS			     ? 1 :
								       0;
		if (stage >
		    f->stage) /* a tick as it arms, and again at a slot's long press */
		{
			f->stage = stage;
			if (!run)
				ios_haptic_tick();
		}
		float bw = c->hw * 0.9f, bh = 1.1f,
		      by = c->y + c->hw * 1.12f / 2.875f * 0.78f,
		      x0 = c->x - bw;
		if (k > 0.0f)
			s[n++] = (GfxTouchShape){ (x0 + bw * k) * d,
						  by * d,
						  bw * k * d,
						  bh * d,
						  GFX_TOUCH_BAR,
						  0,
						  stage > 0,
						  fade,
						  "" };
		if (c->ctl == C_UTIL) /* the mark: where <me> begins */
			s[n++] = (GfxTouchShape){
				(x0 + 2.0f * bw * (float)ROW_HOLD_NS /
					      (float)UTIL_HOLD_NS) *
					d,
				by * d,
				0.6f * d,
				2.4f * d,
				GFX_TOUCH_BAR,
				1,
				1,
				fade,
				""
			};
	}
#endif
#ifdef FFXI_IOS
	if (g_shown &&
	    g_drawer) /* (round 14) the drawer model's sticks: nothing at rest; under a thumb a faint ring where it
                              * landed and the knob (the camera's too, a little fainter) */
	{
		for (int i = 0; i < 10 && n < GFX_TOUCH_MAX - 2; ++i) {
			const Finger *f = &g_fingers[i];
			if (!f->id ||
			    !(f->what == C_STICK || f->what == C_LOOK))
				continue;
			float r = f->what == C_STICK ? g_stick_r : g_rstick_r,
			      dx = f->x - f->x0, dy = f->y - f->y0,
			      len = sqrtf(dx * dx + dy * dy);
			if (len < (float)TAP_MOVE &&
			    SDL_GetTicksNS() - f->t0 < TAP_NS)
				continue; /* (maybe a tap: no ring yet) */
			if (len > r)
				dx *= r / len, dy *= r / len;
			float a = (f->what == C_STICK ? 0.32f : 0.22f) * fade,
			      kr = KNOB * r / STICK;
			s[n++] = (GfxTouchShape){ f->x0 * d,
						  f->y0 * d,
						  r * d,
						  r * d,
						  GFX_TOUCH_RING,
						  0,
						  0,
						  a,
						  "" };
			s[n++] = (GfxTouchShape){ (f->x0 + dx) * d,
						  (f->y0 + dy) * d,
						  kr * d,
						  kr * d,
						  GFX_TOUCH_KNOB,
						  0,
						  1,
						  a * 1.4f,
						  "" };
		}
	} else if (g_shown &&
		   g_fan) /* layout B: the two discs, clear (Onzozo: "make the circles transparent"): a hairline ring at
                           * rest, the stick's art and knob only under a thumb driving it; the D-pad / face marks
                           * just outside the circle */
	{
		const Finger *on[2] = { NULL, NULL };
		for (int i = 0; i < 10; ++i) {
			const Finger *f = &g_fingers[i];
			if (!f->id)
				continue;
			if (f->what == C_FDISC)
				on[f->group] = f;
			else if (f->what == C_STICK)
				on[0] = f;
			else if (f->what == C_LOOK && f->group == 1)
				on[1] = f;
		}
		for (int k = 0; k < 2 && n < GFX_TOUCH_MAX - 6; ++k) {
			float cx = g_fdisc[k].x, cy = g_fdisc[k].y,
			      r = g_fdisc[k].r,
			      a = (on[k] ? 0.9f : 0.45f) * fade;
			int driving = on[k] && on[k]->what != C_FDISC;
			if (driving)
				s[n++] = (GfxTouchShape){ cx * d,
							  cy * d,
							  r * 1.25f * d,
							  r * 1.25f * d,
							  GFX_TOUCH_ART,
							  k ? GFX_ART_STICK_R :
							      GFX_ART_STICK_L,
							  0,
							  a,
							  "" };
			else
				s[n++] = (GfxTouchShape){
					cx * d, cy * d,		r * d,
					r * d,	GFX_TOUCH_RING, 0,
					0,	0.2f * fade,	""
				};
			float m = 1.22f * r,
			      g = 0.24f *
				  r; /* the marks just outside the circle (the rim zone: 0.45 R to 1.60 R) */
			int held = on[k] && on[k]->what == C_FDISC &&
						   on[k]->stage == 2 ?
					   (int)on[k]->ox :
					   -1;
			if (k == 0) /* four small arrows on the rim */
			{
				static const int B[4] = {
					SDL_GAMEPAD_BUTTON_DPAD_UP,
					SDL_GAMEPAD_BUTTON_DPAD_DOWN,
					SDL_GAMEPAD_BUTTON_DPAD_LEFT,
					SDL_GAMEPAD_BUTTON_DPAD_RIGHT
				};
				static const int Y[4] = { GFX_SYM_UP,
							  GFX_SYM_DOWN,
							  GFX_SYM_LEFT,
							  GFX_SYM_RIGHT };
				static const float ox[4] = { 0, 0, -1, 1 },
						   oy[4] = { -1, 1, 0, 0 };
				for (int j = 0; j < 4; ++j)
					s[n++] = (GfxTouchShape){
						(cx + ox[j] * m) * d,
						(cy + oy[j] * m) * d,
						g * d,
						g * d,
						GFX_TOUCH_INK,
						Y[j],
						held == B[j] || g_down[B[j]],
						a,
						""
					};
			} else /* the four face gems small on the rim */
			{
				static const int B[4] = {
					SDL_GAMEPAD_BUTTON_NORTH,
					SDL_GAMEPAD_BUTTON_SOUTH,
					SDL_GAMEPAD_BUTTON_WEST,
					SDL_GAMEPAD_BUTTON_EAST
				};
				static const int G[4] = { GFX_ART_TRIANGLE,
							  GFX_ART_CROSS,
							  GFX_ART_SQUARE,
							  GFX_ART_CIRCLE };
				static const float ox[4] = { 0, 0, -1, 1 },
						   oy[4] = { -1, 1, 0, 0 };
				for (int j = 0; j < 4; ++j)
					s[n++] = (GfxTouchShape){
						(cx + ox[j] * m) * d,
						(cy + oy[j] * m) * d,
						g * d,
						g * d,
						GFX_TOUCH_ART,
						G[j],
						held == B[j] || g_down[B[j]],
						a,
						""
					};
			}
			if (on[k] &&
			    on[k]->what !=
				    C_FDISC) /* the stick: its knob under the thumb, from where it landed */
			{
				float dx = on[k]->x - on[k]->x0,
				      dy = on[k]->y - on[k]->y0,
				      len = sqrtf(dx * dx + dy * dy);
				if (len > r)
					dx *= r / len, dy *= r / len;
				float kr = KNOB * r / STICK;
				s[n++] = (GfxTouchShape){ (on[k]->x0 + dx) * d,
							  (on[k]->y0 + dy) * d,
							  kr * d,
							  kr * d,
							  GFX_TOUCH_KNOB,
							  GFX_SYM_MYTHRIL,
							  1,
							  fade,
							  "" };
			}
		}
	} else
#endif
		if (g_shown) {
		/* the stick: where the thumb landed while it is down, else at rest, fainter */
		float bx = stick ? stick->x0 : g_stick_x,
		      by = stick ? stick->y0 : g_stick_y, kx = bx, ky = by;
		if (stick) {
			float dx = stick->x - bx, dy = stick->y - by,
			      len = sqrtf(dx * dx + dy * dy);
			if (len > g_stick_r)
				dx *= g_stick_r / len, dy *= g_stick_r / len;
			kx += dx, ky += dy;
		}
		float a = (stick ? 0.9f : 0.5f) * fade;
		if (g_editing)
			a = 0.7f + 0.25f * sinf((float)SDL_GetTicks() / 160.0f);
		float kr = KNOB * g_stick_r / STICK;
		if (g_land &&
		    !g_editing) /* landscape: over the game, nearly invisible (Onzozo): a faint ring, a little more under the thumb */
		{
			float la = (stick ? 0.35f : 0.1f) * fade;
			s[n++] = (GfxTouchShape){ bx * d,
						  by * d,
						  g_stick_r * d,
						  g_stick_r * d,
						  GFX_TOUCH_RING,
						  0,
						  0,
						  la,
						  "" };
			if (stick)
				s[n++] = (GfxTouchShape){
					kx * d, ky * d,		kr * d,
					kr * d, GFX_TOUCH_KNOB, 0,
					1,	0.45f * fade,	""
				};
		}
#ifdef FFXI_IOS
		else if (mat) /* (matte) the well is in the plate: the stick in it, tilted the thumb's way */
			n = matte_stick(s, n, 0, g_stick_x * d, g_stick_y * d, FM_WELL_R * g_mt.u * d,
					(kx - bx) / g_stick_r, (ky - by) / g_stick_r, stick != NULL,
					g_editing ? a : fade);
#endif
		else if (art) /* the bases' pictures, whole at rest (their domes the knobs); a blue knob under the thumb */
		{
			float ba =
				g_editing ?
					a :
					fade * (g_land && !stick ?
							0.45f :
							1.0f); /* landscape: see-through over the game */
			s[n++] = (GfxTouchShape){ bx * d,
						  by * d,
						  g_stick_r * 1.25f * d,
						  g_stick_r * 1.25f * d,
						  GFX_TOUCH_ART,
						  GFX_ART_STICK_L,
						  0,
						  ba,
						  "" };
			if (stick)
				s[n++] = (GfxTouchShape){ kx * d,
							  ky * d,
							  kr * d,
							  kr * d,
							  GFX_TOUCH_KNOB,
							  GFX_SYM_MYTHRIL,
							  1,
							  ba,
							  "" };
		}
#ifdef FFXI_IOS
		else if (g_strip && g_mstrip) /* (matte) the well is in the strip's picture: the rubber cap in it, leaning
                                               * half the thumb's way so it stays by its well */
			n = matte_stick(s, n, 0, g_stick_x * d, g_stick_y * d, g_mwell * d, (kx - bx) / g_stick_r,
					(ky - by) / g_stick_r, stick != NULL, g_editing ? a : fade);
		else if (g_strip) /* (hot-art) the strip: crystal's mythril bezel where the thumb is (at rest in its zone), stroked;
                           * the mythril knob under the thumb */
		{
			float ba = g_editing ? a : fade,
			      br = g_stick_r * FU_STRIP_STICK_K * d;
			s[n++] = (GfxTouchShape){
				bx * d,		 by * d, br, br, GFX_TOUCH_ART,
				GFX_ART_STICK_L, 0,	 ba, ""
			};
			strip_stroke(
				s, &n, bx * d + br * FU_STRIP_STICK_OX,
				by * d + br * FU_STRIP_STICK_OY,
				br * FU_STRIP_STICK_RIM,
				br * FU_STRIP_STICK_RIM, stick != NULL, ba,
				d); /* (round the bezel's own centre, a little off the picture's) */
			if (stick && n < GFX_TOUCH_MAX)
				s[n++] = (GfxTouchShape){ kx * d,
							  ky * d,
							  kr * d,
							  kr * d,
							  GFX_TOUCH_KNOB,
							  GFX_SYM_MYTHRIL,
							  1,
							  ba,
							  "" };
		}
#endif
		else if (fu_ios) /* Full UI's iOS pad: a translucent thumb pad always there, its knob whole */
		{
			float ia = g_editing ? a : fade;
			s[n++] = (GfxTouchShape){ bx * d,
						  by * d,
						  g_stick_r * d,
						  g_stick_r * d,
						  GFX_TOUCH_RING,
						  0,
						  stick ? GFX_PRESS_FINGER : 0,
						  ia,
						  "" };
			s[n++] = (GfxTouchShape){ kx * d,
						  ky * d,
						  kr * d,
						  kr * d,
						  GFX_TOUCH_KNOB,
						  0,
						  stick ? GFX_PRESS_FINGER : 0,
						  ia * (stick ? 1.0f : 0.9f),
						  "" };
		} else {
			s[n++] = (GfxTouchShape){ bx * d,
						  by * d,
						  g_stick_r * d,
						  g_stick_r * d,
						  GFX_TOUCH_RING,
						  0,
						  0,
						  a,
						  "" };
			s[n++] = (GfxTouchShape){ kx * d,
						  ky * d,
						  kr * d,
						  kr * d,
						  GFX_TOUCH_KNOB,
						  0,
						  stick != NULL,
						  a,
						  "" };
		}
		if (g_rstick &&
		    n <= GFX_TOUCH_MAX -
				    2) /* the camera's: at rest, its knob under the thumb */
		{
			float rx = g_rstick_x, ry = g_rstick_y;
			if (look) {
				float dx = look->x - look->x0,
				      dy = look->y - look->y0,
				      len = sqrtf(dx * dx + dy * dy);
				if (len > g_rstick_r)
					dx *= g_rstick_r / len,
						dy *= g_rstick_r / len;
				rx += dx, ry += dy;
			}
			float ra = (look ? 0.9f : 0.5f) * fade;
			if (g_land && !g_editing) {
				s[n++] =
					(GfxTouchShape){ g_rstick_x * d,
							 g_rstick_y * d,
							 g_rstick_r * d,
							 g_rstick_r * d,
							 GFX_TOUCH_RING,
							 0,
							 0,
							 (look ? 0.35f : 0.1f) *
								 fade,
							 "" };
				if (look)
					s[n++] = (GfxTouchShape){
						rx * d, ry * d,		kr * d,
						kr * d, GFX_TOUCH_KNOB, 0,
						1,	0.45f * fade,	""
					};
			}
#ifdef FFXI_IOS
			else if (mat) /* (matte) the camera's stick */
				n = matte_stick(s, n, 1, g_rstick_x * d, g_rstick_y * d, FM_WELL_R * g_mt.u * d,
						(rx - g_rstick_x) / g_rstick_r, (ry - g_rstick_y) / g_rstick_r,
						look != NULL, g_editing ? ra : fade);
#endif
			else if (art) {
				s[n++] = (GfxTouchShape){
					g_rstick_x * d,
					g_rstick_y * d,
					g_rstick_r * 1.25f * d,
					g_rstick_r * 1.25f * d,
					GFX_TOUCH_ART,
					GFX_ART_STICK_R,
					0,
					g_editing ? ra :
						    fade * (g_land && !look ?
								    0.45f :
								    1.0f),
					""
				};
				if (look)
					s[n++] = (GfxTouchShape){
						rx * d,
						ry * d,
						kr * d,
						kr * d,
						GFX_TOUCH_KNOB,
						GFX_SYM_MYTHRIL,
						1,
						fade,
						""
					};
			} else if (fu_ios) {
				float ia = g_editing ? ra : fade;
				s[n++] = (GfxTouchShape){
					g_rstick_x * d,
					g_rstick_y * d,
					g_rstick_r * d,
					g_rstick_r * d,
					GFX_TOUCH_RING,
					0,
					look ? GFX_PRESS_FINGER : 0,
					ia,
					""
				};
				s[n++] = (GfxTouchShape){
					rx * d,
					ry * d,
					kr * d,
					kr * d,
					GFX_TOUCH_KNOB,
					0,
					look ? GFX_PRESS_FINGER : 0,
					ia * (look ? 1.0f : 0.9f),
					""
				};
			} else {
				s[n++] = (GfxTouchShape){ g_rstick_x * d,
							  g_rstick_y * d,
							  g_rstick_r * d,
							  g_rstick_r * d,
							  GFX_TOUCH_RING,
							  0,
							  0,
							  ra,
							  "" };
				s[n++] = (GfxTouchShape){ rx * d,
							  ry * d,
							  kr * d,
							  kr * d,
							  GFX_TOUCH_KNOB,
							  0,
							  look != NULL,
							  ra,
							  "" };
			}
		}
	}
	/* a stick clicked in (stick_click): its knob lit at rest and what it did above it, fading */
	for (int k = 0; k < 2 && g_shown && g_rstick; ++k) {
		Uint64 now = SDL_GetTicks();
		if (now >= g_click_until[k] || n > GFX_TOUCH_MAX - 3)
			continue;
		float a =
			(float)(g_click_until[k] - now) / STICK_FLASH_MS * fade;
		float bx = k ? g_rstick_x : g_stick_x,
		      by = k ? g_rstick_y : g_stick_y,
		      r = k ? g_rstick_r : g_stick_r;
		float kr = KNOB * r / STICK;
		s[n++] = (GfxTouchShape){ bx * d,
					  by * d,
					  r * 0.9f * d,
					  r * 0.9f * d,
					  GFX_TOUCH_GLOW,
					  0,
					  1,
					  a,
					  "" };
		s[n++] = (GfxTouchShape){ bx * d,
					  by * d,
					  kr * 1.15f * d,
					  kr * 1.15f * d,
					  GFX_TOUCH_KNOB,
					  art ? GFX_SYM_MYTHRIL : 0,
					  1,
					  a,
					  "" };
		float lw = 40.0f,
		      ly = by - r * 1.25f -
			   10.0f; /* a lit pill over the base's picture */
		GfxTouchShape t =
			art ? (GfxTouchShape){ bx * d,
					       ly * d,
					       lw * 1.12f * d,
					       lw * 1.12f / 2.875f * d,
					       GFX_TOUCH_ART,
					       GFX_ART_PILL_LIT,
					       1,
					       a,
					       "" } :
			      (GfxTouchShape){ bx * d,
					       ly * d,
					       lw * d,
					       13.0f * d,
					       GFX_TOUCH_PILL,
					       0,
					       1,
					       a,
					       "" };
		snprintf(t.label, sizeof t.label, "%s", g_click_label[k]);
		s[n++] = t;
	}
	/* the last press, a moment, at the game's bottom right (above the panel) */
	if (g_echo[0] && SDL_GetTicks() < g_echo_until && n < GFX_TOUCH_MAX &&
	    g_disc[1].r > 0.0f && !touch_drawer_model() && !game_hidden()) {
		float ex = g_safe.x + g_safe.w - 48.0f,
		      ey = g_panel_top - 22.0f;
		float a = (float)(g_echo_until - SDL_GetTicks()) / 700.0f;
		GfxTouchShape t = { ex * d,    ey * d,		 38.0f * d,
				    13.0f * d, GFX_TOUCH_PILL,	 0,
				    1,	       0.3f + 0.65f * a, "" };
		snprintf(t.label, sizeof t.label, "%s", g_echo);
		s[n++] = t;
	}
	/* the connection to the game server, beside iOS's own in the status bar (portrait: left of its
     * signal bars and the Duo cover screen's time pill), else in the game's top right corner */
#ifdef FFXI_IOS /* Android's overlay has no such symbol */
	int bars = g_in_game && !game_hidden() ? net_bars() : -1;
#else
	int bars = -1;
#endif
	if (bars >= 0 && n < GFX_TOUCH_MAX && g_win) {
		int ww = 0, wh = 0;
		window_points(g_win, &ww, &wh);
		float ix, iy, ir = 9.0f;
		if (wh > ww &&
		    g_safe.y >=
			    30.0f) /* the status bar's line, between the island and iOS's icons */
			ix = (float)ww - 132.0f, iy = g_safe.y * 0.5f + 2.0f;
		else
			ix = g_safe.x + g_safe.w - 18.0f, iy = g_safe.y + 14.0f;
		s[n++] = (GfxTouchShape){ ix * d,
					  iy * d,
					  ir * d,
					  ir * d,
					  GFX_TOUCH_BUTTON,
					  GFX_SYM_SIGNAL,
					  bars,
					  1.0f,
					  "" };
	}
	/* (hot-flap) a game menu session's transition (modern_strip_look; 1, 1 at rest): the strip, its glass and its controls,
     * from the strip's top down, scaled about the strip's own centre and faded as one piece - nothing travels across the
     * screen. Cosmetic only: the hit rects stay where the strip rests, and taps wait while it runs (touch_event) */
	if (g_strip) {
		float zs = 1.0f, za = 1.0f;
		modern_strip_look(&zs, &za);
		int ww = 0, wh = 0;
		if ((zs < 1.0f || za < 1.0f) && g_win &&
		    window_points(g_win, &ww, &wh)) {
			const float cx = (float)ww * 0.5f * d,
				    cy = (g_sl.top + g_sl.h * 0.5f) * d;
			for (int i = 0; i < n; ++i)
				if (s[i].y + s[i].hh >= g_sl.top * d - 0.5f) {
					s[i].x = cx + (s[i].x - cx) * zs,
					s[i].y = cy + (s[i].y - cy) * zs;
					s[i].hw *= zs, s[i].hh *= zs,
						s[i].alpha *= za;
				}
		}
	}
#ifdef __ANDROID__
	if (g_dual.on) {
		GfxTouchShape pad[GFX_TOUCH_MAX];
		int np = 0, nt = 0;
		float k = g_dual.k / d, top = g_dual.top * d;
		for (int i = 0; i < n; ++i) {
			if (s[i].y < top) {
				s[nt++] = s[i];
				continue;
			}
			pad[np] = s[i];
			pad[np].x *= k, pad[np].y = (s[i].y - top) * k;
			pad[np].hw *= k, pad[np].hh *= k;
			++np;
		}
		(void)nt; /* the top screen is the game's alone: nothing of ours over it */
		gfx_set_touch_shapes(s, 0);
		gfx_set_pad_shapes(pad, np);
		return;
	}
#endif
	gfx_set_touch_shapes(s, n);
}

/*
 * Updates the controls (g_lock held). They are up while no real
 * controller is in use, and then our pad is the game's first pad. Lays
 * them out for win (NULL keeps the last layout) and draws them. Runs from
 * the start, since the sign-in screen reads a pad's D-pad, confirm, back
 * and START.
 */
static void refresh(SDL_Window *win)
{
	if (g_pre_pad && !modern_pregame())
		g_pre_pad =
			0; /* (r17r) in the game: the pad as the player keeps it */
	int show =
		((!SDL_GetAtomicInt(&g_pad_used) && !g_hidden) || g_editing) &&
		!pre_hidden() && !game_hidden();
#ifdef __ANDROID__
	if (g_dual.on) /* two screens: the band stays up beside a controller, there is no pad to give way */
		show = (!g_hidden || g_editing) && !pre_hidden() &&
		       !game_hidden();
#endif
	if (show != g_shown) {
		g_shown = show;
		if (!show) {
			for (int i = 0; i < 10;
			     ++i) /* a finger on the addons' panel let go there too */
				if (g_fingers[i].id &&
				    g_fingers[i].what == C_PANEL)
					xi_panel_touch(
						2, g_fingers[i].x * g_density,
						g_fingers[i].y * g_density);
				else if (g_fingers[i].id &&
					 g_fingers[i].what == C_FULLUI)
					modern_fullui_touch(
						2, -1e9f,
						-1e9f); /* (lifted off it: no tap) */
			memset(g_fingers, 0, sizeof g_fingers), sticks(),
				pad_release();
		}
		input_prefer_pad(show && !g_dual.on ? (uint32_t)g_vid : 0);
		fprintf(stderr, "[touch] controls %s\n",
			show	      ? "on" :
			game_hidden() ? "off (Game mode)" :
			pre_hidden()  ? "off (before the game: Back only)" :
			g_hidden      ? "off (put away)" :
					"off (a controller in use)");
	}
	/* pad_attach runs on the game thread only */
	if (g_shown && !g_pad && !g_dual.on) {
		pad_attach();
		if (g_pad)
			input_prefer_pad((uint32_t)g_vid);
	}
	if (macro_names_update() && !win)
		win = g_win; /* another set's names on the row */
	if (win)
		layout(win, g_shown);
	draw();
}

/* (r17f1) Full UI's typing request (xi.ui.type / xi.ui.keyboard), every decision logged. r17f on the phone: the chat
 * button's taps reached the host and nothing came up, no keyboard, no compose bar, no log line - the request was
 * dropped while SDL still marked text input active with no keyboard on the screen (a stale state: ios_hinge's
 * "SDL keyboard 238: put back" after each turn). A stale state is stopped here, then the request goes on; the
 * line not open 700 ms after the Space gets one more Space, then the log says so. */
static Uint64 g_fu_type_at; /* the Space's time; 0 none watched */
static int g_fu_type_tries;
static void fu_type_space(void)
{
	SDL_WindowID wid = SDL_GetWindowID(g_win);
	g_key_window = wid;
	/* (r17f1b) held KEY_MS, as touch_key_tap: down and up in one go fell between two of the game's keyboard reads, so the
     * chat line never opened (phone log: "the chat line never opened (2 Spaces)" after every Type) */
	key(wid, SDL_SCANCODE_SPACE, 1);
	SDL_AddTimer(KEY_MS, key_tap_up, (void *)(uintptr_t)SDL_SCANCODE_SPACE);
}
static void fu_type_request(int keyboard_only)
{
	char pre[128];
	modern_fullui_type_text_take(pre, sizeof pre);
#ifdef FFXI_IOS
	/* (r17f1c, Onzozo: "the keyboard keeps going away") Full UI floating with iOS's bar: the bar alone, up in this frame
     * with the prefix in it. No Space, no game chat line: Send runs the line through the command queue (host64.c
     * chat_keyboard), and the bar stays until the player puts it away. Already up: the prefix put in. */
	if (modern_fullui_floating() && ios_compose_enabled()) {
		if (ios_compose_active()) {
			if (pre[0])
				ios_compose_set_text(pre);
			fprintf(stderr,
				"[touch] type %llu ms: the bar already up%s%s\n",
				(unsigned long long)SDL_GetTicks(),
				pre[0] ? ", the prefix put in: " : "", pre);
		} else {
			if (SDL_TextInputActive(g_win))
				SDL_StopTextInput(g_win);
			ios_compose_show(g_win, 1, pre);
			fprintf(stderr,
				"[touch] type %llu ms: the native bar up (\"%s\"), no Space\n",
				(unsigned long long)SDL_GetTicks(), pre);
		}
		return;
	}
#endif
	float kb = display_fit_keyboard();
	int tia = SDL_TextInputActive(g_win) ? 1 : 0,
	    shown = SDL_ScreenKeyboardShown(g_win) ? 1 : 0;
	int comp = ios_compose_active(), line = xi_chat_typing();
	int d = fu_type_decide(kb, tia, shown, comp, line, keyboard_only);
	const char *what = "already typing: left as it is";
	if (d != FU_TYPE_ALREADY) {
		if (d &
		    FU_TYPE_STOP_STALE) /* marked active with no keyboard to show for it: stopped, so the keyboard can come again */
			SDL_StopTextInput(g_win);
		if ((d & 7) == FU_TYPE_SPACE) {
			fu_type_space();
			g_fu_type_at = SDL_GetTicks(), g_fu_type_tries = 1;
			what = tia ? "stale text input stopped; Space sent, the keyboard asked for" :
				     "Space sent, the keyboard asked for";
		} else
			what = tia ? "stale text input stopped; the keyboard asked for the open line" :
				     "the keyboard asked for the open line";
		g_key_window = SDL_GetWindowID(g_win);
		SDL_SetAtomicInt(&g_kb_request, 1);
	}
	fprintf(stderr,
		"[touch] type %s: keyboard %.0f pt, text input %d, shown %d, compose bar %d, line open %d -> %s\n",
		keyboard_only ? "(keyboard)" : "request", kb, tia, shown, comp,
		line, what);
}
static void fu_type_watch(void)
{
	if (!g_fu_type_at || !g_win)
		return;
	Uint64 ms = SDL_GetTicks() - g_fu_type_at;
	if (xi_chat_typing()) {
		fprintf(stderr,
			"[touch] type: the chat line open after %d ms (%d Space%s)\n",
			(int)ms, g_fu_type_tries,
			g_fu_type_tries > 1 ? "s" : "");
		SDL_SetAtomicInt(
			&g_kb_request,
			1); /* again now the line is open: host64's compose bar waits for the line */
		g_fu_type_at = 0;
	} else if (ms > 700) {
		if (g_fu_type_tries < 2) {
			fu_type_space();
			g_fu_type_at = SDL_GetTicks(), ++g_fu_type_tries;
			fprintf(stderr,
				"[touch] type: the chat line not open after 700 ms: Space again\n");
		} else {
			fprintf(stderr,
				"[touch] type: the chat line never opened (2 Spaces): given up\n");
			g_fu_type_at = 0;
		}
	}
}

/* Each frame of the game (host64's present hook): laid out again twice a second (the window may
 * have turned), drawn every frame */
/* A swipe to the mods, on the game's thread. */
static void raise_swipe(int dir)
{
	struct xi_event e = { .name = "swipe", .x = dir };

	if (xi_any_listens("swipe"))
		xi_raise(&e);
}

void touch_arrange(void)
{
	SDL_SetAtomicInt(&g_ask_arrange, 1);
}

void touch_frame(int in_game)
{
	static int frames, had_pages = -1;
	int swipe;
	(void)in_game;
	SDL_AddAtomicInt(&g_frames, 1);
#ifdef __ANDROID__
	/* two screens: the game's own view and menus on top, never Full UI over it (Touch Controller: the
	 * bands below); Full UI turned on (its saved mode, a menu) is turned off again, at most every 2 s */
	{
		static Uint64 last;
		Uint64 now = SDL_GetTicks();
		if (SDL_GetAtomicInt(&g_dual_gear) == 2 && modern_fullui() == 0)
			SDL_SetAtomicInt(&g_dual_gear, 0);
		if (g_dual.on && !modern_pregame() && modern_fullui() > 0 &&
		    !SDL_GetAtomicInt(&g_dual_gear) && now - last > 2000) {
			last = now;
			modern_ui_mode_want(FU_MODE_PAD);
		}
	}
#endif
	if (!g_lock)
		return;
	if (!g_in_game) /* the game is up: its packets counted from now (net_bars) */
	{
		g_in_game = 1, xi_packet_tap(net_tap);
		/* (r17f1) a text input left on from before the game (sign-in's fields) with no keyboard shown: stopped on our
         * side, so the first Type is not taken for "already typing" */
		if (g_win && SDL_TextInputActive(g_win) &&
		    !SDL_ScreenKeyboardShown(g_win))
			SDL_StopTextInput(g_win),
				fprintf(stderr,
					"[touch] in game: a stale text input (no keyboard shown) stopped\n");
	}
	static int had_need = -1;
	/* Full UI: the band raised to a game window's (layout), the popover's kind, the floating layout on */
	int need = modern_fullui_need() * 64 + modern_fullui_need_kind() * 8 +
		   (modern_fullui_need_n() <= 3) * 2 +
		   modern_fullui_floating() + modern_fullui_need_w() * 65536;
	if (modern_fullui_need() > 0 &&
	    xi_panel_expanded()) /* a game window lifted: the band's own full view down for it */
		xi_panel_expand(0);
	int pages = (xi_panel_pages() > 0) | (xi_panel_expanded() << 1) |
		    (land_style() << 2); /* the band in or out, or over the
                                                         * game; (strip) Touch Controller turned's style changed (/ui strip) */
	pages |=
		kraken_want()
		<< 3; /* (hot-host) the Kraken button wanted or not: laid out at once (0 while Full UI was never on) */
	if (modern_fullui_type_take() &&
	    g_win) /* Full UI's chat chips (xi.ui.type): as Type, when not typing already */
		fu_type_request(0);
	if (modern_fullui_keyboard_take() &&
	    g_win) /* (round 9) the compose bar: the keyboard for the line already open */
		fu_type_request(1);
	fu_type_watch();
	static int had_laptop = -1;
	SDL_LockMutex(g_lock);
	if (SDL_SetAtomicInt(&g_ask_arrange, 0))
		g_editing = 1, g_hidden = 0;
	int ww = 0, wh = 0;
	int lap = g_win && window_points(g_win, &ww, &wh) &&
		  display_fit_laptop(ww, wh); /* folded or opened: again */
	static float had_kb = -1.0f;
	float kb = display_fit_keyboard();
	SDL_Window *kfocus = SDL_GetKeyboardFocus();
	if (kb > 0.0f && !(kfocus && SDL_TextInputActive(kfocus)) &&
	    !ios_compose_active()) /* no text being typed: no keyboard (a stale frame); (round 17) the native bar's field types */
		display_fit_set_keyboard(0.0f), kb = 0.0f;
	if (kb != had_kb)
		fprintf(stderr,
			"[touch] keyboard over the window: %.0f points\n", kb);
	static int had_drawer = -1;
	int dgen =
		xi_panel_drawer_get(NULL, NULL) * 2 +
		touch_drawer_orphan(); /* (round 14) the drawer model asked for, its
                                                       * drawer opened or shut, or the addon stopped drawing (its handle gone) */
	static int had_pre = -1;
	int pre =
		pre_hidden(); /* (r17r) into the game or out to the title: laid out at once */
	if (pages != had_pages || lap != had_laptop || kb != had_kb ||
	    need != had_need || dgen != had_drawer || pre != had_pre)
		had_pages = pages, had_laptop = lap, had_kb = kb,
		had_need = need, had_drawer = dgen, had_pre = pre,
		refresh(SDL_GetKeyboardFocus());
	else if (frames++ % 30 == 0) {
		refresh(SDL_GetKeyboardFocus());
#ifdef FFXI_IOS
		if (frames % 60 ==
		    1) /* about every second: the view still the whole window */
			ios_view_check(g_win);
#endif
	} else
		draw();
	swipe = g_swipe;
	g_swipe = 0;
	SDL_UnlockMutex(g_lock);
	if (swipe)
		raise_swipe(swipe);
#ifdef FFXI_IOS
	if (frames % 600 ==
	    0) /* log guest memory vs the 2 GB window (gwin.c) */
	{
		static uint32_t said;
		GwinStats s;
		gwin_stats(&s);
		if (s.top > said)
			said = s.top,
			fprintf(stderr,
				"[touch] guest memory: %llu MB committed, peak %llu MB, top %08x of 80000000\n",
				(unsigned long long)(s.committed >> 20),
				(unsigned long long)(s.committed_peak >> 20),
				s.top);
	}
#endif
}

#ifdef __ANDROID__
/* the pad screen's size in pixels (0, 0: gone), from the UI thread */
void touch_dual_screen(int w, int h)
{
	SDL_SetAtomicInt(&g_dual.w, w), SDL_SetAtomicInt(&g_dual.h, h);
	SDL_Window *win = g_win;
	if (!win) {
		int n = 0;
		SDL_Window **all = SDL_GetWindows(&n);
		win = all && n > 0 ? all[0] : NULL;
		SDL_free(all);
	}
	if (!win)
		return;
	SDL_Event e = { 0 };
	e.type = SDL_EVENT_WINDOW_RESIZED;
	e.window.windowID = SDL_GetWindowID(win);
	SDL_PushEvent(&e);
}

/* A finger on the pad screen (x, y in its pixels), as SDL's own fingers */
void touch_pad_finger(int action, long long id, float x, float y)
{
	int w = SDL_GetAtomicInt(&g_dual.w), h = SDL_GetAtomicInt(&g_dual.h);
	SDL_Window *win = g_win;
	if (w <= 0 || h <= 0 || !win)
		return;
	SDL_Event e = { 0 };
	e.type = action == 0 ? SDL_EVENT_FINGER_DOWN :
		 action == 1 ? SDL_EVENT_FINGER_MOTION :
		 action == 2 ? SDL_EVENT_FINGER_UP :
			       SDL_EVENT_FINGER_CANCELED;
	e.tfinger.timestamp = SDL_GetTicksNS();
	e.tfinger.touchID = PAD_TOUCH;
	e.tfinger.fingerID = (SDL_FingerID)(0x50000000 + id);
	e.tfinger.x = x / (float)w;
	e.tfinger.y = y / (float)h;
	e.tfinger.pressure = action == 2 ? 0.0f : 1.0f;
	e.tfinger.windowID = SDL_GetWindowID(win);
	SDL_PushEvent(&e);
}
#endif

void touch_init(void)
{
	g_lock = SDL_CreateMutex();
	g_want_lock = SDL_CreateMutex();
	SDL_SetEventFilter(keep_event, NULL);
	SDL_AddEventWatch(touch, NULL);
}
