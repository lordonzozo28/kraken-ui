/*
 * The game's side of the wall (link.h).
 *
 * The game draws each frame into one of a few pictures both programs can
 * see. A thread reads the wall's messages. The wall's input becomes SDL
 * events, so the rest of the game cannot tell it from its own window's.
 *
 * Without a wall for OWN_WINDOW_NS the game shows its own window, and goes
 * back once there is a wall again.
 */
#include "wall_game.h"

#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <SDL3/SDL.h>
#include <mach/mach.h>
#include <poll.h>
#include <pthread.h>
#include <servers/bootstrap.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "../../runtime/portable/gfx.h"
#include "../../runtime/portable/winapi/dsound.h"
#include "../../runtime/portable/winapi/user32.h"
#include "../../runtime/runtime.h" /* rt_monotonic_ns */
#include "../svc/life.h"
#include "../svc/peers.h"
#include "link.h"

#define OWN_WINDOW_NS 10000000000ull
#define RETRY_US 250000
#define NAME_NS 1000000000ull
/* How long a frame waits for the wall to give a picture back. */
#define WAIT_NS 100000000ull
#define QUEUE 512
/* The extra picture is never sent: frames go there when the wall is stuck. */
#define SPARE WALL_PICTURES

struct picture {
	IOSurfaceRef surface;
	id<MTLTexture> tex;
	int busy; /* being drawn, or with the wall */
};

static char g_wall[32], g_key[WALL_KEY_MAX + 1];
static atomic_int g_on = 1; /* shown in the wall, not in a window */
/* As of the last WALL_PLACE. The active game alone is heard. */
static atomic_int g_active, g_shown_w, g_shown_h;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_freed = PTHREAD_COND_INITIALIZER;
/* under g_lock */
static int g_fd = -1;
static mach_port_t g_port = MACH_PORT_NULL;
static struct picture g_pic[WALL_PICTURES + 1];
static uint32_t g_generation, g_w, g_h;
static int g_stuck; /* the wall kept every picture: do not wait for it */
static struct wall_msg g_in[QUEUE];
static unsigned int g_in_head, g_in_tail;

/* the window's thread */
static float g_mx = 0.5f, g_my = 0.5f;
static uint32_t g_buttons;
static bool g_keys[SDL_SCANCODE_COUNT];
static int g_cursor = 1;

static int tell(const struct wall_msg *m)
{
	return g_fd >= 0 && wall_send(g_fd, m) > 0;
}

/* ---- pictures ------------------------------------------------------------ */

struct port_msg {
	mach_msg_header_t head;
	mach_msg_body_t body;
	mach_msg_port_descriptor_t port;
	struct wall_surface s;
};

static void send_surface(uint32_t i)
{
	struct port_msg m;

	if (g_port == MACH_PORT_NULL || !g_pic[i].surface)
		return;
	memset(&m, 0, sizeof(m));
	m.head.msgh_bits = MACH_MSGH_BITS_SET(MACH_MSG_TYPE_COPY_SEND, 0, 0,
					      MACH_MSGH_BITS_COMPLEX);
	m.head.msgh_size = sizeof(m);
	m.head.msgh_remote_port = g_port;
	m.body.msgh_descriptor_count = 1;
	m.port.name = IOSurfaceCreateMachPort(g_pic[i].surface);
	m.port.disposition = MACH_MSG_TYPE_MOVE_SEND;
	m.port.type = MACH_MSG_PORT_DESCRIPTOR;
	m.s.generation = g_generation, m.s.index = i;
	if (mach_msg(&m.head, MACH_SEND_MSG | MACH_SEND_TIMEOUT, sizeof(m), 0,
		     MACH_PORT_NULL, 100, MACH_PORT_NULL) != KERN_SUCCESS)
		mach_msg_destroy(&m.head);
}

static int make_pictures(id<MTLDevice> dev, uint32_t w, uint32_t h)
{
	size_t row =
		IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, (size_t)w * 4);
	NSDictionary *d = @{
		(id)kIOSurfaceWidth: @(w),
		(id)kIOSurfaceHeight: @(h),
		(id)kIOSurfaceBytesPerElement: @4,
		(id)kIOSurfaceBytesPerRow: @(row),
		(id)kIOSurfacePixelFormat: @((uint32_t)'BGRA'),
	};
	MTLTextureDescriptor *td = [MTLTextureDescriptor
		texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
					     width:w
					    height:h
					 mipmapped:NO];

	td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
	td.storageMode = MTLStorageModeShared;
	g_generation++;
	g_w = g_h = 0;
	for (int i = 0; i <= SPARE; ++i) {
		struct picture *p = &g_pic[i];

		[p->tex release];
		if (p->surface)
			CFRelease(p->surface);
		p->busy = 0;
		p->surface = IOSurfaceCreate((CFDictionaryRef)d);
		p->tex = p->surface ? [dev newTextureWithDescriptor:td
							  iosurface:p->surface
							      plane:0] :
				      nil;
		if (!p->tex)
			return 0;
	}
	g_w = w, g_h = h;
	for (uint32_t i = 0; i < WALL_PICTURES; ++i)
		send_surface(i);
	return 1;
}

static int free_picture(void)
{
	for (int i = 0; i < WALL_PICTURES; ++i)
		if (!g_pic[i].busy)
			return i;
	return SPARE;
}

/* gfx_share: what the next frame is drawn into. */
static void *share_target(void *device, uint32_t w, uint32_t h, uint64_t *frame)
{
	static uint64_t last;
	int i = SPARE;
	void *tex = NULL;

	if (!atomic_load(&g_on))
		return NULL;
	pthread_mutex_lock(&g_lock);
	if ((w == g_w && h == g_h) ||
	    make_pictures((id<MTLDevice>)device, w, h)) {
		struct timespec t = { 0, WAIT_NS };

		if (g_fd >= 0)
			i = free_picture();
		if (i == SPARE && g_fd >= 0 && !g_stuck) {
			while (g_fd >= 0 && free_picture() == SPARE)
				if (pthread_cond_timedwait_relative_np(
					    &g_freed, &g_lock, &t)) {
					g_stuck = 1;
					break;
				}
			i = g_fd >= 0 ? free_picture() : SPARE;
		}
		g_pic[i].busy = 1;
		*frame = (uint64_t)g_generation << 32 | (uint32_t)i;
		tex = g_pic[i].tex;
	}
	pthread_mutex_unlock(&g_lock);
	/* nothing else holds an uncapped game back without a wall */
	if (i == SPARE) {
		uint64_t now = rt_monotonic_ns();

		if (now - last < 16000000ull)
			usleep((useconds_t)((16000000ull - (now - last)) /
					    1000));
		last = rt_monotonic_ns();
	}
	return tex;
}

/* gfx_share: the GPU has finished the frame. On one of Metal's threads. */
static void share_ready(uint64_t frame)
{
	uint32_t i = (uint32_t)frame;
	struct wall_msg m = { .type = WALL_PICTURE,
			      .a = (int32_t)(frame >> 32),
			      .b = (int32_t)i };

	pthread_mutex_lock(&g_lock);
	if (i != SPARE && frame >> 32 == g_generation && !tell(&m))
		g_pic[i].busy = 0;
	pthread_mutex_unlock(&g_lock);
}

/*
 * gfx_share: the active game is drawn at its full size, the others no larger
 * than they need. In eighths, and smaller only once the size has settled, so a
 * swap or a drag of the wall's edge does not make every target again and again.
 */
#define SETTLE_MS 250

static float share_scale(uint32_t full_w, uint32_t full_h)
{
	static float now = 1.0f, next = 1.0f;
	static uint64_t since;
	int w = atomic_load(&g_shown_w), h = atomic_load(&g_shown_h);
	float part = 1.0f;

	if (atomic_load(&g_on) && !atomic_load(&g_active) && w > 0 && h > 0) {
		part = SDL_max((float)w / (float)full_w,
			       (float)h / (float)full_h);
		part = SDL_ceilf(part * 8.0f - 0.05f) / 8.0f;
		part = SDL_clamp(part, 0.125f, 1.0f);
	}
	if (part != next)
		next = part, since = SDL_GetTicks();
	if (next > now || SDL_GetTicks() - since >= SETTLE_MS)
		now = next;
	return now;
}

static const struct gfx_share SHARE = { share_target, share_ready,
					share_scale };

/* ---- the wall's messages ------------------------------------------------- */

static void handle(const struct wall_msg *m, int *place, int *active)
{
	switch (m->type) {
	case WALL_FREE:
		if ((uint32_t)m->a == g_generation && m->b >= 0 &&
		    m->b < WALL_PICTURES) {
			g_pic[m->b].busy = 0;
			g_stuck = 0;
			pthread_cond_signal(&g_freed);
		}
		break;
	case WALL_PLACE:
		*place = m->a, *active = m->b;
		atomic_store(&g_active, m->b);
		atomic_store(&g_shown_w, m->c);
		atomic_store(&g_shown_h, m->d);
		break;
	default:
		if (g_in_tail - g_in_head < QUEUE)
			g_in[g_in_tail++ % QUEUE] = *m;
	}
}

static int say_hello(int fd, int place, int active)
{
	struct wall_msg m = {
		.type = WALL_HELLO, .a = WALL_VERSION, .b = place, .c = active
	};
	char service[64];

	strlcpy(m.text, g_key, sizeof(m.text));
	if (!wall_service(g_wall, service, sizeof(service)) ||
	    bootstrap_look_up(bootstrap_port, service, &g_port) != KERN_SUCCESS)
		return 0;
	g_fd = fd;
	if (!tell(&m))
		return 0;
	for (uint32_t i = 0; i < WALL_PICTURES; ++i) {
		g_pic[i].busy = 0;
		send_surface(i);
	}
	g_stuck = 0;
	return 1;
}

static void hang_up(int fd)
{
	struct wall_msg blur = { .type = WALL_FOCUS };

	g_fd = -1;
	if (g_port != MACH_PORT_NULL)
		mach_port_deallocate(mach_task_self(), g_port);
	g_port = MACH_PORT_NULL;
	close(fd);
	/* let go of the keys: their releases will never come */
	if (g_in_tail - g_in_head < QUEUE)
		g_in[g_in_tail++ % QUEUE] = blur;
	pthread_cond_broadcast(&g_freed);
}

static void *link_thread(void *arg)
{
	uint64_t lost = rt_monotonic_ns();
	int place = -1, active = 0;

	(void)arg;
	pthread_setname_np("wall");
	for (;;) {
		int fd = wall_connect(g_wall), up = 0;
		struct wall_reader r = { 0 };
		struct wall_msg m;

		if (fd >= 0) {
			pthread_mutex_lock(&g_lock);
			up = say_hello(fd, place, active);
			if (!up)
				hang_up(fd);
			pthread_mutex_unlock(&g_lock);
		}
		if (up) {
			fprintf(stderr, "[wall] in %s\n", g_wall);
			atomic_store(&g_on, 1);
		}
		while (up) {
			struct pollfd p = { fd, POLLIN, 0 };
			int got;

			poll(&p, 1, -1);
			pthread_mutex_lock(&g_lock);
			while ((got = wall_recv(fd, &r, &m)) > 0)
				handle(&m, &place, &active);
			if (got < 0)
				hang_up(fd), up = 0;
			pthread_mutex_unlock(&g_lock);
			if (!up) {
				fprintf(stderr, "[wall] %s is gone\n", g_wall);
				lost = rt_monotonic_ns();
			}
		}
		if (atomic_load(&g_on) &&
		    rt_monotonic_ns() - lost > OWN_WINDOW_NS) {
			fprintf(stderr, "[wall] no wall: own window\n");
			atomic_store(&g_on, 0);
		}
		usleep(RETRY_US);
	}
	return NULL;
}

/* ---- the game's window (user32_remote) ------------------------------------ */

static int remote_on(void)
{
	int on = atomic_load(&g_on);
	static int was = 1;

	if (on != was)
		[NSApp setActivationPolicy:
				on ? NSApplicationActivationPolicyAccessory :
				     NSApplicationActivationPolicyRegular];
	was = on;
	dsound_mute(on && !atomic_load(&g_active));
	return on;
}

static void push_event(const struct wall_msg *m, SDL_Window *win)
{
	/* SDL keeps the pointer, not the text, until the event is read */
	static char text[QUEUE][sizeof(m->text)];
	static unsigned int ntext;
	SDL_WindowID id = SDL_GetWindowID(win);
	SDL_Event e;
	int w = 0, h = 0;

	SDL_GetWindowSize(win, &w, &h);
	SDL_zero(e);
	e.common.timestamp = SDL_GetTicksNS();
	e.window.windowID = id; /* the same place in all these events */
	if (m->type == WALL_MOTION || m->type == WALL_BUTTON ||
	    m->type == WALL_WHEEL)
		g_mx = m->x, g_my = m->y;
	switch (m->type) {
	case WALL_FOCUS:
		e.type = m->a ? SDL_EVENT_WINDOW_FOCUS_GAINED :
				SDL_EVENT_WINDOW_FOCUS_LOST;
		if (!m->a) {
			memset(g_keys, 0, sizeof(g_keys));
			g_buttons = 0;
			SDL_SetModState(SDL_KMOD_NONE);
		}
		break;
	case WALL_KEY:
		if (m->a <= 0 || m->a >= SDL_SCANCODE_COUNT)
			return;
		e.type = m->d ? SDL_EVENT_KEY_DOWN : SDL_EVENT_KEY_UP;
		e.key.scancode = (SDL_Scancode)m->a;
		e.key.key = (SDL_Keycode)m->b;
		e.key.mod = (SDL_Keymod)m->c;
		e.key.down = m->d != 0;
		e.key.repeat = m->d == 2;
		g_keys[m->a] = m->d != 0;
		SDL_SetModState((SDL_Keymod)m->c);
		break;
	case WALL_TEXT: {
		char *t = text[ntext++ % QUEUE];

		memcpy(t, m->text, sizeof(m->text));
		e.type = SDL_EVENT_TEXT_INPUT;
		e.text.text = t;
		break;
	}
	case WALL_MOTION:
		e.type = SDL_EVENT_MOUSE_MOTION;
		e.motion.x = m->x * (float)w, e.motion.y = m->y * (float)h;
		e.motion.state = g_buttons;
		break;
	case WALL_BUTTON:
		if (m->a < 1 || m->a > 31)
			return;
		e.type = m->d ? SDL_EVENT_MOUSE_BUTTON_DOWN :
				SDL_EVENT_MOUSE_BUTTON_UP;
		e.button.button = (Uint8)m->a;
		e.button.down = m->d != 0;
		e.button.clicks = 1;
		e.button.x = m->x * (float)w, e.button.y = m->y * (float)h;
		if (m->d)
			g_buttons |= SDL_BUTTON_MASK(m->a);
		else
			g_buttons &= ~SDL_BUTTON_MASK(m->a);
		break;
	case WALL_WHEEL:
		e.type = SDL_EVENT_MOUSE_WHEEL;
		e.wheel.x = m->dx, e.wheel.y = m->dy;
		e.wheel.mouse_x = m->x * (float)w;
		e.wheel.mouse_y = m->y * (float)h;
		break;
	default:
		return;
	}
	SDL_PushEvent(&e);
}

static void tell_name(void)
{
	static uint64_t last;
	uint64_t now = rt_monotonic_ns();
	const struct peer *me;
	struct wall_msg m = { .type = WALL_NAME };

	if (now - last < NAME_NS)
		return;
	last = now;
	me = peers_self();
	if (!me || !me->name[0])
		return;
	strlcpy(m.text, me->name, sizeof(m.text));
	pthread_mutex_lock(&g_lock);
	tell(&m);
	pthread_mutex_unlock(&g_lock);
}

static void remote_pump(void *window)
{
	struct wall_msg m;

	for (;;) {
		pthread_mutex_lock(&g_lock);
		int any = g_in_head != g_in_tail;

		if (any)
			m = g_in[g_in_head++ % QUEUE];
		pthread_mutex_unlock(&g_lock);
		if (!any)
			break;
		push_event(&m, (SDL_Window *)window);
		if (m.type == WALL_FOCUS && m.a) {
			/* a new wall does not know how the pointer was */
			struct wall_msg c = { .type = WALL_CURSOR,
					      .a = g_cursor };

			pthread_mutex_lock(&g_lock);
			tell(&c);
			pthread_mutex_unlock(&g_lock);
		}
	}
	tell_name();
}

static uint32_t remote_mouse(void *window, float *x, float *y)
{
	int w = 0, h = 0;

	SDL_GetWindowSize((SDL_Window *)window, &w, &h);
	*x = g_mx * (float)w, *y = g_my * (float)h;
	return g_buttons;
}

static const bool *remote_keys(int *n)
{
	*n = SDL_SCANCODE_COUNT;
	return g_keys;
}

static void remote_cursor(int shown)
{
	struct wall_msg m = { .type = WALL_CURSOR, .a = shown };

	if (shown == g_cursor)
		return;
	g_cursor = shown;
	pthread_mutex_lock(&g_lock);
	tell(&m);
	pthread_mutex_unlock(&g_lock);
}

static void remote_warp(void *window, float x, float y)
{
	struct wall_msg m = { .type = WALL_WARP };
	int w = 0, h = 0;

	SDL_GetWindowSize((SDL_Window *)window, &w, &h);
	if (w <= 0 || h <= 0)
		return;
	m.x = g_mx = x / (float)w, m.y = g_my = y / (float)h;
	pthread_mutex_lock(&g_lock);
	tell(&m);
	pthread_mutex_unlock(&g_lock);
}

static const struct user32_remote REMOTE = {
	remote_on,   remote_pump,   remote_mouse,
	remote_keys, remote_cursor, remote_warp,
};

/* A game that ends without this has crashed, as far as the wall can tell. */
static void say_bye(void)
{
	struct wall_msg m = { .type = WALL_BYE };

	pthread_mutex_lock(&g_lock);
	tell(&m);
	pthread_mutex_unlock(&g_lock);
}

void wall_game_init(void)
{
	const char *e = getenv("FFXI_WALL"), *colon = e ? strchr(e, ':') : NULL;
	pthread_t t;

	if (!e || !*e)
		return;
	if (colon && colon - e < (int)sizeof(g_wall)) {
		memcpy(g_wall, e, (size_t)(colon - e));
		strlcpy(g_key, colon + 1, sizeof(g_key));
	}
	if (!wall_name_ok(g_wall) || !g_key[0]) {
		fprintf(stderr, "[wall] FFXI_WALL is not <wall>:<key>\n");
		return;
	}
	SDL_SetHint(SDL_HINT_MAC_BACKGROUND_APP, "1");
	/* macOS slows a program that shows no window */
	[[[NSProcessInfo processInfo]
		beginActivityWithOptions:
			NSActivityUserInitiatedAllowingIdleSystemSleep |
			NSActivityLatencyCritical
				  reason:@"Playing"] retain];
	gfx_share = &SHARE;
	user32_remote = &REMOTE;
	life_add(LIFE_SHUTDOWN, LIFE_ORDER_LATE, "wall", say_bye);
	if (!pthread_create(&t, NULL, link_thread, NULL))
		pthread_detach(t);
}
