/*
 * The wall: one window that shows several games, each still a program of its
 * own (docs/wall.md). macOS only so far.
 *
 *	wall [--name NAME] [--restart PROGRAM] [--layout grid|big]
 *	     [--size WxH] [--key ACTION=KEYS]... [--launcher] [--commands]
 *	     [--background]
 *
 * Games started with FFXI_WALL=NAME:<key> show up in it. One of them is
 * active and gets the keyboard and the mouse. PROGRAM is run with a tile's
 * key to start its game again.
 *
 * --launcher is how the launcher runs it (launcher/src-tauri/src/wall.rs). The
 * wall writes "restart KEY" to standard output and reads commands from standard
 * input, which closes when the launcher quits. It ends with its last tile.
 *
 * --commands reads test commands from standard input (command()).
 * --background opens no window: "save" still draws one.
 */
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <crt_externs.h> /* _NSGetEnviron */
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include "layout.h"
#include "link.h"
#include "view.h"

#define TILES 16
#define SEC 1000000000ull
/* A game with no new picture for this long is called stuck. */
#define STUCK_NS (5 * SEC)
/* How long "Wait" keeps that quiet. A slow zone load is over by then. */
#define PATIENCE_NS (30 * SEC)
#define START_NS (90 * SEC)

/* The strip with a tile's name, before the display's scale. */
#define BAR 22

#define COL_ACTIVE 0xE8C36AFF
#define COL_ALL 0xE8743AFF
#define COL_IDLE 0x2A2D34FF
#define COL_BAD 0xC2503CFF
#define COL_TEXT 0xE8E8ECFF
#define COL_DIM 0x9A9DA6FF
#define COL_BUTTON 0x353A45FF

enum state {
	NEW, /* connected, has not said which tile it is */
	LIVE,
	CRASHED,
	STARTING, /* asked for again, not there yet */
};

struct tile {
	enum state state;
	int fd; /* -1: no game */
	pid_t pid;
	uint32_t serial; /* tells connections apart */
	struct wall_reader in;
	char key[WALL_KEY_MAX + 1], name[WALL_KEY_MAX + 1];
	int place;
	int front; /* it was told that it is in front */
	int bye, restart; /* it said it ends; start it again once gone */
	int was_active; /* when it crashed, and none was chosen since */
	uint64_t since; /* when the state began */
	uint64_t shown, quiet_until; /* last picture; "Wait" was pressed */
	int cursor;
	/* a picture to take, and the ones to give back (a bit each) */
	int have;
	uint32_t generation, index, freed;
	struct view_picture *pic;
	/* what this game was told is down */
	uint8_t keys[SDL_SCANCODE_COUNT];
	uint32_t buttons;
	int dropped; /* input did not fit: let go of everything */
	/* where it was last drawn, in pixels */
	struct rect box, view, button[2];
	int told_w, told_h; /* the view's size, as the game knows it */
};

enum action { NEXT, PREVIOUS, LAYOUT, ALL, GAME, ACTIONS };
static const char *const ACTION_NAMES[ACTIONS] = { "next", "previous", "layout",
						   "all", "game" };
/* GAME has no key of its own: 1 to 9 with its modifiers. */
static struct {
	SDL_Scancode key;
	uint16_t mods;
} g_binds[ACTIONS] = {
	{ SDL_SCANCODE_GRAVE, SDL_KMOD_CTRL },
	{ SDL_SCANCODE_GRAVE, SDL_KMOD_CTRL | SDL_KMOD_SHIFT },
	{ SDL_SCANCODE_RETURN, SDL_KMOD_GUI },
	{ SDL_SCANCODE_B, SDL_KMOD_GUI },
	{ SDL_SCANCODE_UNKNOWN, SDL_KMOD_GUI },
};

static struct tile g_tiles[TILES]; /* in the order they are shown */
static int g_ntiles;
static int g_active = -1, g_big;
static int g_all; /* every game gets the keyboard and the mouse */
static int g_chosen; /* the player chose the active game */
static enum layout g_layout = LAYOUT_BIG;
static SDL_Window *g_win;
static int g_focused = 1, g_running = 1;
static float g_mx, g_my; /* pixels */
static uint8_t g_swallowed[SDL_SCANCODE_COUNT];
static uint32_t g_serial;
static const char *g_restart;
static int g_launched; /* --launcher */
static int g_launcher; /* and it is still there */
static int g_commands;
static int g_used; /* a game has been here */
static char g_save[1024];
static int g_width, g_height; /* 0: most of the display */

static uint64_t now_ns(void)
{
	return SDL_GetTicksNS() + SEC; /* never 0 */
}

/* ---- pictures given back ------------------------------------------------- */

struct taken {
	uint32_t serial, generation, index;
};
static pthread_mutex_t g_done_lock = PTHREAD_MUTEX_INITIALIZER;
static struct taken g_done[TILES * WALL_PICTURES * 4];
static int g_ndone;

/* On one of Metal's threads. */
static void copied(void *arg)
{
	struct taken *t = arg;

	pthread_mutex_lock(&g_done_lock);
	if (g_ndone < (int)(sizeof(g_done) / sizeof(*g_done)))
		g_done[g_ndone++] = *t;
	pthread_mutex_unlock(&g_done_lock);
	free(t);
}

static void give_back(struct tile *t, uint32_t generation, uint32_t index)
{
	if (generation == t->generation && index < WALL_PICTURES)
		t->freed |= 1u << index;
}

/* ---- games --------------------------------------------------------------- */

/* Input that does not fit is dropped: that game is not reading. */
static void send_to(struct tile *t, const struct wall_msg *m)
{
	if (t->fd >= 0 && !wall_send(t->fd, m))
		t->dropped = 1;
}

static int live(int i)
{
	return i >= 0 && i < g_ntiles && g_tiles[i].state == LIVE;
}

static void tell_places(void)
{
	for (int i = 0; i < g_ntiles; ++i) {
		struct wall_msg m = { .type = WALL_PLACE,
				      .a = g_tiles[i].place,
				      .b = i == g_active,
				      .c = g_tiles[i].told_w,
				      .d = g_tiles[i].told_h };

		if (live(i))
			send_to(&g_tiles[i], &m);
	}
}

static void focus(struct tile *t, int on)
{
	struct wall_msg m = { .type = WALL_FOCUS, .a = on };

	send_to(t, &m);
	memset(t->keys, 0, sizeof(t->keys));
	t->buttons = 0;
	t->front = on;
}

/* Whether the player's input goes to this game. */
static int listens(int i)
{
	return live(i) && g_focused && (g_all || i == g_active);
}

/* Tell the games that begin or stop getting the input. */
static void refocus(void)
{
	for (int i = 0; i < g_ntiles; ++i)
		if (live(i) && g_tiles[i].front != listens(i))
			focus(&g_tiles[i], listens(i));
}

/* i -1: no game gets the input. */
static void activate(int i)
{
	if (i == g_active || (i >= 0 && !live(i)))
		return;
	g_active = i;
	if (i >= 0) {
		g_big = i;
		for (int k = 0; k < g_ntiles; ++k)
			g_tiles[k].was_active = 0;
	}
	refocus();
	tell_places();
}

static void choose(int i)
{
	if (live(i))
		g_chosen = 1;
	activate(i);
}

static void step(int by)
{
	int usable[TILES];

	for (int i = 0; i < g_ntiles; ++i)
		usable[i] = live(i);
	choose(layout_next(usable, g_ntiles, g_active, by));
}

static void remove_tile(int i)
{
	struct tile *t = &g_tiles[i];
	int was = i == g_active;

	if (t->fd >= 0)
		close(t->fd);
	view_forget(t->pid);
	view_drop(t->pic);
	memmove(t, t + 1, (size_t)(--g_ntiles - i) * sizeof(*t));
	if (was)
		g_active = -1;
	else if (g_active > i)
		g_active--;
	if (g_big > i)
		g_big--;
	if (g_big >= g_ntiles)
		g_big = g_ntiles ? g_ntiles - 1 : 0;
	if (was)
		step(1);
}

static int can_restart(void)
{
	return g_launcher || g_restart;
}

static void start_again(struct tile *t)
{
	char *args[3] = { (char *)g_restart, t->key, NULL };
	pid_t pid;

	if (!can_restart())
		return;
	t->state = STARTING;
	t->since = now_ns();
	if (g_launcher) {
		printf("restart %s\n", t->key);
		return;
	}
	if (posix_spawn(&pid, g_restart, NULL, NULL, args, *_NSGetEnviron())) {
		fprintf(stderr, "[wall] cannot run %s\n", g_restart);
		t->state = CRASHED;
	}
}

/* The game's end of the socket closed. */
static void gone(int i)
{
	struct tile *t = &g_tiles[i];
	int restart = t->restart;

	if (t->state == NEW || (t->bye && !restart)) {
		remove_tile(i);
		return;
	}
	printf("[wall] %s crashed\n", t->key);
	close(t->fd);
	view_forget(t->pid);
	t->fd = -1;
	t->state = CRASHED;
	t->since = now_ns();
	t->have = 0, t->freed = 0, t->restart = 0, t->bye = 0;
	t->front = 0;
	if (i == g_active) {
		/* typing must not land on another character by itself */
		g_active = -1;
		t->was_active = 1;
	}
	if (restart)
		start_again(t);
}

static int by_place(const void *a, const void *b)
{
	const struct tile *x = a, *y = b;

	return (x->place > y->place) - (x->place < y->place);
}

/* The tile a game asked for by name. The connection moves to it. */
static void hello(int i, const struct wall_msg *m)
{
	struct tile n = g_tiles[i], *t = NULL;
	char active_key[WALL_KEY_MAX + 1] = "";
	int place = m->b, want = 0, waiting = 0;

	if (m->a != WALL_VERSION || !m->text[0]) {
		fprintf(stderr, "[wall] a game of another version\n");
		remove_tile(i);
		return;
	}
	for (int k = 0; k < g_ntiles; ++k)
		if (g_tiles[k].state != NEW && !strcmp(g_tiles[k].key, m->text))
			t = &g_tiles[k];
	if (t && t->fd >= 0) {
		fprintf(stderr, "[wall] %s is here already\n", m->text);
		remove_tile(i);
		return;
	}
	if (t) {
		want = t->was_active;
		n.place = t->place;
		n.pic = t->pic;
		memcpy(n.name, t->name, sizeof(n.name));
		*t = n;
		/* its connection is the found tile's from here on */
		g_tiles[i].fd = -1, g_tiles[i].pid = -1;
		remove_tile(i);
		if (t > &g_tiles[i])
			--t;
	} else {
		t = &g_tiles[i];
		if (place < 0)
			for (int k = 0; k < g_ntiles; ++k)
				if (k != i && g_tiles[k].place > place)
					place = g_tiles[k].place;
		t->place = place < 0 ? 0 : m->b >= 0 ? place : place + 1;
	}
	strlcpy(t->key, m->text, sizeof(t->key));
	t->state = LIVE;
	t->since = now_ns();
	t->shown = 0;
	t->was_active = 0;
	g_used = 1;
	printf("[wall] %s joined\n", t->key);
	/* sorting moves tiles: find the active and the big one again */
	for (int k = 0; k < g_ntiles; ++k)
		waiting |= g_tiles[k].was_active;
	/* m->c: it was active in a wall that is gone */
	if ((m->c && !g_chosen) || (g_active < 0 && (want || !waiting)))
		strlcpy(active_key, m->text, sizeof(active_key));
	else if (g_active >= 0)
		strlcpy(active_key, g_tiles[g_active].key, sizeof(active_key));
	g_active = -1;
	qsort(g_tiles, (size_t)g_ntiles, sizeof(*g_tiles), by_place);
	for (int k = 0; k < g_ntiles; ++k)
		if (active_key[0] && !strcmp(g_tiles[k].key, active_key))
			activate(k);
	refocus();
	tell_places();
}

static void message(int i, const struct wall_msg *m)
{
	struct tile *t = &g_tiles[i];

	if (t->state == NEW) {
		if (m->type == WALL_HELLO)
			hello(i, m);
		return;
	}
	switch (m->type) {
	case WALL_NAME:
		strlcpy(t->name, m->text, sizeof(t->name));
		break;
	case WALL_PICTURE:
		if ((uint32_t)m->b >= WALL_PICTURES)
			break;
		if (t->generation != (uint32_t)m->a)
			t->generation = (uint32_t)m->a, t->freed = 0;
		else if (t->have) /* a newer one, before that was taken */
			give_back(t, t->generation, t->index);
		t->index = (uint32_t)m->b;
		t->have = 1;
		break;
	case WALL_CURSOR:
		t->cursor = m->a;
		break;
	case WALL_WARP:
		if (i == g_active && g_focused && g_win) {
			float d = SDL_GetWindowPixelDensity(g_win);

			SDL_WarpMouseInWindow(
				g_win, (t->view.x + m->x * t->view.w) / d,
				(t->view.y + m->y * t->view.h) / d);
		}
		break;
	case WALL_BYE:
		t->bye = 1;
		break;
	default:
		break;
	}
}

static void accept_games(int listener)
{
	int fd;

	while ((fd = wall_accept(listener)) >= 0) {
		struct tile *t = &g_tiles[g_ntiles];
		socklen_t n = sizeof(t->pid);

		if (g_ntiles == TILES) {
			close(fd);
			continue;
		}
		memset(t, 0, sizeof(*t));
		t->fd = fd;
		t->state = NEW;
		t->cursor = 1;
		t->place = 1 << 20;
		t->serial = ++g_serial;
		if (getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &t->pid, &n)) {
			close(fd);
			continue;
		}
		g_ntiles++;
	}
}

static void read_games(void)
{
	/* a message can move or remove tiles: follow the connection */
	uint32_t serials[TILES];
	int n = g_ntiles;

	for (int i = 0; i < n; ++i)
		serials[i] = g_tiles[i].fd >= 0 ? g_tiles[i].serial : 0;
	for (int k = 0; k < n; ++k)
		for (;;) {
			struct wall_msg m;
			int i = 0, got;

			while (i < g_ntiles &&
			       (g_tiles[i].fd < 0 ||
				g_tiles[i].serial != serials[k]))
				++i;
			if (!serials[k] || i == g_ntiles)
				break;
			got = wall_recv(g_tiles[i].fd, &g_tiles[i].in, &m);
			if (got > 0)
				message(i, &m);
			else if (got < 0)
				gone(i);
			if (got <= 0)
				break;
		}
}

static void take_pictures(void)
{
	pthread_mutex_lock(&g_done_lock);
	for (int k = 0; k < g_ndone; ++k)
		for (int i = 0; i < g_ntiles; ++i)
			if (g_tiles[i].serial == g_done[k].serial)
				give_back(&g_tiles[i], g_done[k].generation,
					  g_done[k].index);
	g_ndone = 0;
	pthread_mutex_unlock(&g_done_lock);

	for (int i = 0; i < g_ntiles; ++i) {
		struct tile *t = &g_tiles[i];

		if (t->have) {
			struct taken *a = malloc(sizeof(*a));

			t->have = 0;
			if (a)
				*a = (struct taken){ t->serial, t->generation,
						     t->index };
			if (a && view_take(&t->pic, t->pid, t->generation,
					   t->index, copied, a)) {
				t->shown = now_ns();
				t->quiet_until = 0;
			} else {
				free(a);
				give_back(t, t->generation, t->index);
			}
		}
		for (uint32_t k = 0; k < WALL_PICTURES; ++k) {
			struct wall_msg m = { .type = WALL_FREE,
					      .a = (int32_t)t->generation,
					      .b = (int32_t)k };

			/* kept until it fits, or the game would wait for it */
			if (t->fd >= 0 && (t->freed & 1u << k) &&
			    wall_send(t->fd, &m) > 0)
				t->freed &= ~(1u << k);
		}
		if (t->dropped && t->fd >= 0) {
			t->dropped = 0;
			focus(t, 0);
			if (!t->dropped && listens(i))
				focus(t, 1);
		}
		if (t->state == STARTING && now_ns() - t->since > START_NS)
			t->state = CRASHED;
	}
}

static int stuck(const struct tile *t)
{
	uint64_t now = now_ns();

	return t->state == LIVE && t->shown && now - t->shown > STUCK_NS &&
	       now > t->quiet_until;
}

/* ---- input --------------------------------------------------------------- */

static uint16_t both_sides(uint16_t mods)
{
	uint16_t out = 0;

	for (int i = 0; i < 4; ++i) {
		static const uint16_t M[4] = { SDL_KMOD_SHIFT, SDL_KMOD_CTRL,
					       SDL_KMOD_ALT, SDL_KMOD_GUI };

		if (mods & M[i])
			out |= M[i];
	}
	return out;
}

static int hotkey(SDL_Scancode sc, uint16_t mods)
{
	mods = both_sides(mods);
	if (sc >= SDL_SCANCODE_1 && sc <= SDL_SCANCODE_9 &&
	    mods == g_binds[GAME].mods) {
		choose((int)(sc - SDL_SCANCODE_1));
		return 1;
	}
	for (int a = 0; a < GAME; ++a) {
		if (sc != g_binds[a].key || mods != g_binds[a].mods)
			continue;
		if (a == LAYOUT)
			g_layout = g_layout == LAYOUT_GRID ? LAYOUT_BIG :
							     LAYOUT_GRID;
		else if (a == ALL)
			g_all = !g_all, refocus();
		else
			step(a == NEXT ? 1 : -1);
		return 1;
	}
	return 0;
}

static float unit(float v)
{
	return v < 0 ? 0 : v > 1 ? 1 : v;
}

static void point(const struct tile *t, struct wall_msg *m)
{
	m->x = t->view.w > 0 ? unit((g_mx - t->view.x) / t->view.w) : 0;
	m->y = t->view.h > 0 ? unit((g_my - t->view.y) / t->view.h) : 0;
}

/* To each game that gets the input. */
static void send_all(const struct wall_msg *m)
{
	for (int i = 0; i < g_ntiles; ++i)
		if (listens(i))
			send_to(&g_tiles[i], m);
}

static void send_button(struct wall_msg *m)
{
	uint32_t bit = SDL_BUTTON_MASK(m->a);

	point(&g_tiles[g_active], m);
	for (int i = 0; i < g_ntiles; ++i) {
		struct tile *t = &g_tiles[i];

		if (!listens(i) || (!m->d && !(t->buttons & bit)))
			continue;
		t->buttons = m->d ? t->buttons | bit : t->buttons & ~bit;
		send_to(t, m);
	}
}

static void on_key(const SDL_KeyboardEvent *e)
{
	struct wall_msg m = { .type = WALL_KEY,
			      .a = (int32_t)e->scancode,
			      .b = (int32_t)e->key,
			      .c = (int32_t)e->mod,
			      .d = e->down ? (e->repeat ? 2 : 1) : 0 };

	if (e->scancode >= SDL_SCANCODE_COUNT)
		return;
	if (g_swallowed[e->scancode]) {
		g_swallowed[e->scancode] = e->down;
		return;
	}
	if (e->down && !e->repeat && hotkey(e->scancode, e->mod)) {
		g_swallowed[e->scancode] = 1;
		return;
	}
	for (int i = 0; i < g_ntiles; ++i) {
		struct tile *t = &g_tiles[i];

		/* a release goes only to the games that saw the press */
		if (!listens(i) ||
		    ((!e->down || e->repeat) && !t->keys[e->scancode]))
			continue;
		t->keys[e->scancode] = e->down;
		send_to(t, &m);
	}
}

/* In parts that fit a message, never cutting a character. */
static void on_text(const char *s)
{
	while (*s) {
		struct wall_msg m = { .type = WALL_TEXT };
		size_t n = strnlen(s, WALL_KEY_MAX);

		while (n && (s[n] & 0xC0) == 0x80)
			--n;
		if (!n)
			return;
		memcpy(m.text, s, n);
		send_all(&m);
		s += n;
	}
}

static void press_button(struct tile *t, int which)
{
	if (t->state == CRASHED) {
		if (which == 0 && can_restart())
			start_again(t);
		else
			remove_tile((int)(t - g_tiles));
	} else if (stuck(t)) {
		if (which == 0) {
			t->quiet_until = now_ns() + PATIENCE_NS;
		} else {
			t->restart = can_restart();
			kill(t->pid, SIGKILL);
		}
	}
}

static void on_button(int button, int down)
{
	struct wall_msg m = { .type = WALL_BUTTON, .a = button, .d = down };
	struct tile *t = live(g_active) ? &g_tiles[g_active] : NULL;

	if (button < 1 || button > 31)
		return;
	if (!down) {
		if (t)
			send_button(&m);
		return;
	}
	for (int i = 0; i < g_ntiles; ++i) {
		struct tile *o = &g_tiles[i];

		if (!rect_has(o->box, g_mx, g_my))
			continue;
		for (int b = 0; b < 2; ++b)
			if (rect_has(o->button[b], g_mx, g_my)) {
				press_button(o, b);
				return;
			}
		if (i != g_active) {
			/* the click only chooses the game */
			choose(i);
			return;
		}
		if (t && rect_has(t->view, g_mx, g_my))
			send_button(&m);
		return;
	}
}

static void on_pointer(enum wall_type type, float dx, float dy)
{
	struct wall_msg m = { .type = type, .dx = dx, .dy = dy };
	struct tile *t = live(g_active) ? &g_tiles[g_active] : NULL;

	/* a drag goes on outside the tile */
	if (!t || (!t->buttons && !rect_has(t->view, g_mx, g_my)))
		return;
	/* the same spot in each picture */
	point(t, &m);
	send_all(&m);
}

/*
 * The player closed the window: its games end with it, at once. The launcher
 * ends those that have not joined yet.
 */
static void close_all(void)
{
	printf("closed\n");
	for (int i = 0; i < g_ntiles; ++i)
		if (g_tiles[i].fd >= 0 && g_tiles[i].pid > 0)
			kill(g_tiles[i].pid, SIGKILL);
	g_running = 0;
}

static void on_event(const SDL_Event *e)
{
	float d = g_win ? SDL_GetWindowPixelDensity(g_win) : 1;

	switch (e->type) {
	case SDL_EVENT_QUIT:
	case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
		close_all();
		break;
	case SDL_EVENT_WINDOW_FOCUS_GAINED:
	case SDL_EVENT_WINDOW_FOCUS_LOST:
		g_focused = e->type == SDL_EVENT_WINDOW_FOCUS_GAINED;
		memset(g_swallowed, 0, sizeof(g_swallowed));
		refocus();
		break;
	case SDL_EVENT_KEY_DOWN:
	case SDL_EVENT_KEY_UP:
		on_key(&e->key);
		break;
	case SDL_EVENT_TEXT_INPUT:
		on_text(e->text.text);
		break;
	case SDL_EVENT_MOUSE_MOTION:
		g_mx = e->motion.x * d, g_my = e->motion.y * d;
		on_pointer(WALL_MOTION, 0, 0);
		break;
	case SDL_EVENT_MOUSE_BUTTON_DOWN:
	case SDL_EVENT_MOUSE_BUTTON_UP:
		g_mx = e->button.x * d, g_my = e->button.y * d;
		on_button(e->button.button, e->button.down);
		break;
	case SDL_EVENT_MOUSE_WHEEL:
		on_pointer(WALL_WHEEL, e->wheel.x, e->wheel.y);
		break;
	default:
		break;
	}
}

static void pointer_shape(void)
{
	static int hidden;
	struct tile *t = live(g_active) ? &g_tiles[g_active] : NULL;
	int hide = t && !t->cursor && !stuck(t) &&
		   rect_has(t->view, g_mx, g_my);

	if (hide == hidden)
		return;
	hidden = hide;
	if (hide)
		SDL_HideCursor();
	else
		SDL_ShowCursor();
}

/* ---- drawing ------------------------------------------------------------- */

static void buttons(struct tile *t, const char *a, const char *b, float s,
		    float y)
{
	const char *label[2] = { a, b };
	float px = 15 * s, pad = 14 * s, gap = 10 * s, w[2], total = 0;

	for (int i = 0; i < 2; ++i) {
		w[i] = label[i] ? view_text_width(label[i], px) + 2 * pad : 0;
		total += w[i] + (i && label[i] ? gap : 0);
	}
	float x = t->box.x + (t->box.w - total) / 2;

	for (int i = 0; i < 2; ++i) {
		struct rect r = { x, y, w[i], 28 * s };

		if (!label[i])
			continue;
		t->button[i] = r;
		view_fill(r, rect_has(r, g_mx, g_my) ? COL_ACTIVE : COL_BUTTON);
		view_text(label[i], x + pad, y + (r.h - px) / 2, px, COL_TEXT);
		x += w[i] + gap;
	}
}

static void middle_text(const struct tile *t, const char *s, float px, float y)
{
	view_text(s, t->box.x + (t->box.w - view_text_width(s, px)) / 2, y, px,
		  COL_TEXT);
}

static void draw_tile(struct tile *t, int active, float s)
{
	float line = 2 * s, bar = BAR * s, w, h;
	struct rect in = t->box;
	int bad = t->state == CRASHED || stuck(t);
	const char *note = t->state == STARTING ? "Starting" :
			   t->state == CRASHED	? "Crashed" :
			   bad			? "Not responding" :
			   !t->shown		? "Starting" :
			   g_all && active	? "Input goes to every game" :
						  "";
	uint32_t colour = g_all ? COL_ALL : active ? COL_ACTIVE : COL_IDLE;

	memset(t->button, 0, sizeof(t->button));
	view_fill(in, bad ? COL_BAD : colour);
	in = (struct rect){ in.x + line, in.y + line, in.w - 2 * line,
			    in.h - 2 * line };
	view_fill(in, 0x101216FF);
	view_text(t->name[0] ? t->name : t->key, in.x + 6 * s,
		  in.y + (bar - 14 * s) / 2, 14 * s,
		  active ? COL_ACTIVE : COL_TEXT);
	view_text(note, in.x + in.w - view_text_width(note, 13 * s) - 6 * s,
		  in.y + (bar - 13 * s) / 2, 13 * s, COL_DIM);
	in.y += bar;
	in.h -= bar;
	view_size(t->pic, &w, &h);
	t->view = layout_fit(in, w, h);
	view_draw(t->pic, t->view, bad || t->state != LIVE ? 0.35f : 1);
	if (!bad)
		return;

	float y = in.y + in.h / 2 - 30 * s;

	if (t->state == CRASHED) {
		middle_text(t, "This game crashed.", 17 * s, y);
		buttons(t, can_restart() ? "Restart" : "Close",
			can_restart() ? "Close" : NULL, s, y + 30 * s);
	} else {
		middle_text(t, "This game is not responding.", 17 * s, y);
		buttons(t, "Wait",
			can_restart() ? "Force restart" : "Force quit", s,
			y + 30 * s);
	}
}

static void draw(void)
{
	struct rect r[TILES];
	int w = g_width, h = g_height, order[TILES], n = 0, big = 0;
	int resized = 0;
	struct tile_shape shape = { 16.0f / 9.0f, 0 };
	float s = 1, pw = 0, ph = 0;

	if (g_win) {
		SDL_GetWindowSizeInPixels(g_win, &w, &h);
		s = SDL_GetWindowDisplayScale(g_win);
		if (s <= 0)
			s = 1;
	}
	if (!view_begin(w, h))
		return;
	for (int i = 0; i < g_ntiles; ++i) {
		if (g_tiles[i].state == NEW)
			continue;
		if (i == g_big)
			big = n;
		order[n++] = i;
	}
	/* the games share their settings, so their pictures share a shape */
	if (n)
		view_size(g_tiles[order[big]].pic, &pw, &ph);
	if (pw > 0 && ph > 0)
		shape.aspect = pw / ph;
	shape.bar = BAR * s;
	layout_tiles(g_layout, n, big, (float)w, (float)h, 3 * s, shape, r);
	for (int k = 0; k < n; ++k) {
		struct tile *t = &g_tiles[order[k]];

		t->box = r[k];
		draw_tile(t, order[k] == g_active, s);
		if (t->told_w != (int)t->view.w ||
		    t->told_h != (int)t->view.h) {
			t->told_w = (int)t->view.w;
			t->told_h = (int)t->view.h;
			resized = 1;
		}
	}
	if (resized)
		tell_places();
	if (!n) {
		const char *none = "Waiting for a game";
		float px = 20 * s;

		view_text(none, ((float)w - view_text_width(none, px)) / 2,
			  ((float)h - px) / 2, px, COL_DIM);
	}
	view_end(g_save[0] ? g_save : NULL);
	if (g_save[0])
		printf("saved %s\n", g_save);
	g_save[0] = 0;
}

/* ---- test commands ------------------------------------------------------- */

static int parse_keys(const char *s, SDL_Scancode *key, uint16_t *mods)
{
	static const struct {
		const char *name;
		uint16_t mod;
	} M[] = { { "shift", SDL_KMOD_SHIFT },
		  { "ctrl", SDL_KMOD_CTRL },
		  { "alt", SDL_KMOD_ALT },
		  { "cmd", SDL_KMOD_GUI } };
	char buf[64], *part, *rest = buf;

	strlcpy(buf, s, sizeof(buf));
	*key = SDL_SCANCODE_UNKNOWN, *mods = 0;
	while ((part = strsep(&rest, "+"))) {
		int found = 0;

		for (size_t i = 0; i < sizeof(M) / sizeof(*M); ++i)
			if (!SDL_strcasecmp(part, M[i].name)) {
				*mods |= M[i].mod;
				found = 1;
			}
		if (!found)
			*key = SDL_GetScancodeFromName(part);
		if (!found && *key == SDL_SCANCODE_UNKNOWN)
			return 0;
	}
	return 1;
}

static void fake_key(const char *keys, int down, int up)
{
	SDL_Event e;
	SDL_Scancode sc;
	uint16_t mods;

	if (!parse_keys(keys, &sc, &mods)) {
		printf("? %s\n", keys);
		return;
	}
	SDL_zero(e);
	e.key.scancode = sc;
	e.key.mod = mods;
	e.key.key = SDL_GetKeyFromScancode(sc, mods, false);
	if (down) {
		e.type = SDL_EVENT_KEY_DOWN;
		e.key.down = true;
		on_event(&e);
	}
	if (up) {
		e.type = SDL_EVENT_KEY_UP;
		e.key.down = false;
		on_event(&e);
	}
}

static void print_state(void)
{
	static const char *const S[] = { "new", "live", "crashed", "starting" };

	printf("state active=%d all=%d layout=%s", g_active, g_all,
	       g_layout == LAYOUT_BIG ? "big" : "grid");
	for (int i = 0; i < g_ntiles; ++i) {
		const struct tile *t = &g_tiles[i];

		printf(" | %s name=%s %s pid=%d", t->key, t->name,
		       stuck(t) ? "stuck" : S[t->state], (int)t->pid);
		printf(" box=%.0f,%.0f,%.0f,%.0f", t->box.x, t->box.y, t->box.w,
		       t->box.h);
		printf(" view=%.0f,%.0f,%.0f,%.0f", t->view.x, t->view.y,
		       t->view.w, t->view.h);
		printf(" restart=%.0f,%.0f", t->button[0].x, t->button[0].y);
	}
	printf("\n");
}

static struct tile *by_key(const char *key)
{
	for (int i = 0; i < g_ntiles; ++i)
		if (g_tiles[i].state != NEW && !strcmp(g_tiles[i].key, key))
			return &g_tiles[i];
	return NULL;
}

/*
 * The launcher's:
 *	closing KEY	it is about to stop this game: that is no crash
 *	failed KEY	the game it was asked for does not come
 *	idle		it runs no game: end if there is nothing to show
 * For tests:
 *	tap KEYS | down KEYS | up KEYS	such as ctrl+tab
 *	text WORDS
 *	move X Y | press X Y | release X Y	pixels, left button
 *	save FILE.png | state | quit
 */
static void command(const char *line)
{
	char what[16] = "";
	int used = 0;
	float x = 0, y = 0;
	struct tile *t;

	if (sscanf(line, "%15s%n", what, &used) != 1)
		return;
	line += used + (line[used] == ' ');
	if (!strcmp(what, "closing")) {
		t = by_key(line);
		if (t)
			t->bye = 1;
	} else if (!strcmp(what, "failed")) {
		t = by_key(line);
		if (t && t->state == STARTING)
			t->state = CRASHED;
	} else if (!strcmp(what, "idle")) {
		if (!g_ntiles)
			g_running = 0;
	} else if (!strcmp(what, "tap")) {
		fake_key(line, 1, 1);
	} else if (!strcmp(what, "down")) {
		fake_key(line, 1, 0);
	} else if (!strcmp(what, "up")) {
		fake_key(line, 0, 1);
	} else if (!strcmp(what, "text")) {
		on_text(line);
	} else if (!strcmp(what, "save")) {
		strlcpy(g_save, line, sizeof(g_save));
	} else if (!strcmp(what, "state")) {
		print_state();
	} else if (!strcmp(what, "quit")) {
		close_all();
	} else if (sscanf(line, "%f %f", &x, &y) == 2) {
		g_mx = x;
		g_my = y;
		on_pointer(WALL_MOTION, 0, 0);
		if (!strcmp(what, "press"))
			on_button(1, 1);
		else if (!strcmp(what, "release"))
			on_button(1, 0);
	} else {
		printf("? %s\n", what);
	}
}

static void read_commands(void)
{
	static char buf[4096];
	static size_t n;
	ssize_t got = read(STDIN_FILENO, buf + n, sizeof(buf) - 1 - n);
	char *nl;

	if (got > 0)
		n += (size_t)got;
	else if (!got)
		g_commands = g_launcher = 0;
	buf[n] = 0;
	while ((nl = strchr(buf, '\n'))) {
		*nl = 0;
		command(buf);
		n -= (size_t)(nl + 1 - buf);
		memmove(buf, nl + 1, n + 1);
	}
	if (n == sizeof(buf) - 1)
		n = 0;
}

/* ---- the program --------------------------------------------------------- */

static int bind_key(const char *s)
{
	const char *eq = strchr(s, '=');

	for (int a = 0; eq && a < ACTIONS; ++a)
		if (strlen(ACTION_NAMES[a]) == (size_t)(eq - s) &&
		    !strncmp(s, ACTION_NAMES[a], (size_t)(eq - s)))
			return parse_keys(eq + 1, &g_binds[a].key,
					  &g_binds[a].mods);
	return 0;
}

static int usage(void)
{
	fprintf(stderr,
		"options: wall [--name NAME] [--restart PROGRAM]\n"
		"            [--layout grid|big] [--size WxH]\n"
		"            [--key next|previous|layout|all|game=KEYS]...\n"
		"            [--launcher] [--commands] [--background]\n");
	return 2;
}

/* Sleeps until something happens, or a frame's time without a window. */
static void rest(int listener)
{
	struct pollfd p[TILES + 2];
	nfds_t n = 0;

	p[n++] = (struct pollfd){ listener, POLLIN, 0 };
	if (g_commands)
		p[n++] = (struct pollfd){ STDIN_FILENO, POLLIN, 0 };
	for (int i = 0; i < g_ntiles; ++i)
		if (g_tiles[i].fd >= 0)
			p[n++] = (struct pollfd){ g_tiles[i].fd, POLLIN, 0 };
	poll(p, n, 4);
}

int main(int argc, char **argv)
{
	const char *name = "main";
	int background = 0, listener;

	for (int i = 1; i < argc; ++i) {
		const char *a = argv[i], *v = i + 1 < argc ? argv[i + 1] : NULL;

		if (!strcmp(a, "--commands")) {
			g_commands = 1;
			continue;
		}
		if (!strcmp(a, "--launcher")) {
			g_commands = g_launcher = g_launched = 1;
			continue;
		}
		if (!strcmp(a, "--background")) {
			background = 1;
			continue;
		}
		if (!v)
			return usage();
		++i;
		if (!strcmp(a, "--name"))
			name = v;
		else if (!strcmp(a, "--restart"))
			g_restart = v;
		else if (!strcmp(a, "--layout"))
			g_layout = !strcmp(v, "big") ? LAYOUT_BIG : LAYOUT_GRID;
		else if (!strcmp(a, "--size") &&
			 sscanf(v, "%dx%d", &g_width, &g_height) == 2)
			;
		else if (strcmp(a, "--key") || !bind_key(v))
			return usage();
	}
	setvbuf(stdout, NULL, _IOLBF, 0);
	signal(SIGCHLD, SIG_IGN); /* the programs --restart runs */
	signal(SIGPIPE, SIG_IGN); /* the launcher may quit first */
	if (background)
		SDL_SetHint(SDL_HINT_MAC_BACKGROUND_APP, "1");
	if (!SDL_Init(SDL_INIT_VIDEO)) {
		fprintf(stderr, "[wall] %s\n", SDL_GetError());
		return 1;
	}
	if (g_width <= 0 || g_height <= 0) {
		SDL_Rect r = { 0, 0, 1600, 900 };

		SDL_GetDisplayUsableBounds(SDL_GetPrimaryDisplay(), &r);
		g_width = r.w * 9 / 10, g_height = r.h * 9 / 10;
	}
	if (!background) {
		g_win = SDL_CreateWindow("FINAL FANTASY XI", g_width, g_height,
					 SDL_WINDOW_RESIZABLE |
						 SDL_WINDOW_METAL |
						 SDL_WINDOW_HIGH_PIXEL_DENSITY);
		if (!g_win) {
			fprintf(stderr, "[wall] %s\n", SDL_GetError());
			return 1;
		}
		SDL_StartTextInput(g_win);
	}
	/* the pictures' port first: a game looks for it once connected */
	if (!view_init(g_win, name))
		return 1;
	listener = wall_listen(name);
	if (listener < 0) {
		fprintf(stderr, "[wall] cannot open the wall %s\n", name);
		return 1;
	}
	if (g_commands)
		fcntl(STDIN_FILENO, F_SETFL,
		      fcntl(STDIN_FILENO, F_GETFL) | O_NONBLOCK);
	printf("[wall] ready\n");

	while (g_running) {
		SDL_Event e;
		int seen = g_win && !(SDL_GetWindowFlags(g_win) &
				      (SDL_WINDOW_OCCLUDED | SDL_WINDOW_HIDDEN |
				       SDL_WINDOW_MINIMIZED));

		while (SDL_PollEvent(&e))
			on_event(&e);
		if (g_commands)
			read_commands();
		accept_games(listener);
		read_games();
		if (g_launched && g_used && !g_ntiles)
			g_running = 0;
		view_surfaces();
		take_pictures();
		if (seen) {
			pointer_shape();
			draw(); /* waits for the display */
		} else {
			static uint64_t drawn;

			/* tiles keep their places, for the test commands */
			if (g_save[0] ||
			    (background && now_ns() - drawn > SEC / 10)) {
				drawn = now_ns();
				draw();
			}
			rest(listener);
		}
	}
	return 0;
}
