/*
 * Walks with the character of another game: behind it along the way it went,
 * or at a place of its own in the formation (formation.h). The walking is the
 * game's own auto-run, so it is as fast as the player's and the game sends it
 * as usual.
 *
 * When the other character crosses a zone line its game says so, and this one
 * walks to that place and on, over the line. In the new zone it goes on
 * following. After a warp it stays, and waits until both are in one zone.
 *
 * The player can always walk by hand. It follows again a second later.
 */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "formation.h"
#include "multibox.h"
#include "trail.h"

/* autofollow_t */
#define A_DELTA 0x0c /* x, height, y */
#define A_TARGET 0x20 /* index, server id: the game's own /follow */
#define A_RUNNING 0x29 /* u8 */
/* target_t */
#define T_BY_HAND 0x57 /* u8: the player moves the character */

#define STATUS_IDLE 0
#define STATUS_ENGAGED 1
#define STATUS_CHOCOBO 5
#define STATUS_MOUNT 85

#define PACKET_ACTION 0x1a
#define PACKET_ITEM 0x37
#define PACKET_ZONE_LINE 0x5e
#define ACTION_MAGIC 3
#define ACTION_SHOOT 16

#define MS 1000000ull
#define OVER_NS (4000 * MS) /* how long to walk on over a zone line */
#define BY_HAND_NS (1000 * MS)
#define MAGIC_NS (1000 * MS) /* the cast bar is up by then */
#define SHOOT_NS (3000 * MS)
/* Stopped, it starts again only this much farther away. */
#define SLACK 1.0f
#define TOO_FAR 60.0f
#define STILL_NS (250 * MS)
/* This far past its place, a follower takes the leader's way instead. */
#define ASTRAY 6.0f
/* Walking this long and getting nowhere is a wall. */
#define STUCK_NS (1000 * MS)
#define STUCK_MOVED 0.5f
#define DETOUR_NS (2500 * MS)

static struct {
	char who[FOLLOW_NAME];
	float distance;
	struct trail trail;
	int formation;
	uint64_t ahead; /* the game of the one walked behind */
	float at_x, at_y; /* where that one last was */
	uint64_t moved_ns;
	float walked; /* how far, in this zone */
	float mark_x, mark_y; /* this character, when last checked */
	uint64_t mark_ns;
	uint64_t detour_ns; /* on the leader's way until then */
	int together; /* the other was in this zone when last heard */
	uint64_t wait_ns;
	uint64_t over_ns; /* walking over a zone line since, or 0 */
	int running;
} g_f;

static void set_running(uint32_t af, int on)
{
	uint8_t v = (uint8_t)on;

	xi_game_wr(af + A_RUNNING, &v, 1);
	g_f.running = on;
}

static void halt(void)
{
	uint32_t af = xi_game_autofollow();

	if (g_f.running && af)
		set_running(af, 0);
	g_f.running = 0;
}

static void run(float dx, float dy)
{
	uint32_t af = xi_game_autofollow();
	float delta[3] = { dx, 0, dy };

	if (!af)
		return;
	xi_game_wr(af + A_DELTA, delta, sizeof(delta));
	set_running(af, 1);
}

static void wait_for(uint64_t ns)
{
	uint64_t until = life_now_ns() + ns;

	if (until > g_f.wait_ns)
		g_f.wait_ns = until;
}

static int can_walk(const struct peer *me)
{
	return !xi_game_casting(NULL) && life_now_ns() >= g_f.wait_ns &&
	       (me->status == STATUS_IDLE || me->status == STATUS_ENGAGED ||
		me->status == STATUS_CHOCOBO || me->status == STATUS_MOUNT);
}

/* Where the other went, noted even while this one cannot walk. */
static void watch(const struct peer *p)
{
	if (g_f.together) {
		g_f.walked += hypotf(p->x - g_f.at_x, p->y - g_f.at_y);
	} else {
		trail_clear(&g_f.trail);
		g_f.walked = 0;
	}
	g_f.together = 1;
	if (p->x != g_f.at_x || p->y != g_f.at_y)
		g_f.moved_ns = life_now_ns();
	g_f.at_x = p->x;
	g_f.at_y = p->y;
	trail_add(&g_f.trail, p->x, p->y);
}

static void behind(const struct peer *p, const struct peer *me)
{
	float d = hypotf(p->x - me->x, p->y - me->y), dx, dy;

	if (d <= g_f.distance + (g_f.running ? 0 : SLACK)) {
		if (d <= g_f.distance)
			trail_skip(&g_f.trail);
		halt();
		return;
	}
	if (d > TOO_FAR || !can_walk(me)) {
		halt();
		return;
	}
	if (!trail_next(&g_f.trail, me->x, me->y, &dx, &dy)) {
		dx = (p->x - me->x) / d;
		dy = (p->y - me->y) / d;
	}
	run(dx, dy);
}

/* Whether a wall is in the way of someone walking straight to its place. */
static int stuck(const struct peer *me)
{
	uint64_t now = life_now_ns();
	int nowhere;

	if (g_f.running && now - g_f.mark_ns < STUCK_NS)
		return 0;
	nowhere = g_f.running &&
		  hypotf(me->x - g_f.mark_x, me->y - g_f.mark_y) < STUCK_MOVED;
	g_f.mark_x = me->x;
	g_f.mark_y = me->y;
	g_f.mark_ns = now;
	return nowhere;
}

/*
 * To this character's place beside or behind the leader. Until the leader
 * has walked far enough the place may be back over the zone line both just
 * crossed, so it stays behind.
 */
static void in_place(const struct peer *p, const struct peer *me)
{
	const struct peer *before;
	float across, back, dx, dy, hx = g_f.trail.dx, hy = g_f.trail.dy;
	float d = hypotf(p->x - me->x, p->y - me->y), reach;
	uint64_t now = life_now_ns();

	if (!formation_place(g_f.formation, multibox_slot(g_f.who, &before),
			     &across, &back)) {
		behind(p, me);
		return;
	}
	across *= g_f.distance;
	back *= g_f.distance;
	reach = hypotf(across, back) + ASTRAY;
	if (stuck(me))
		g_f.detour_ns = now + DETOUR_NS;
	if (d > reach || g_f.walked < reach || now < g_f.detour_ns) {
		behind(p, me);
		return;
	}
	trail_trim(&g_f.trail, (int)reach);
	dx = p->x - hx * back + hy * across - me->x;
	dy = p->y - hy * back - hx * across - me->y;
	if (!can_walk(me) ||
	    !formation_step(dx, dy, hx, hy, now - g_f.moved_ns < STILL_NS,
			    g_f.running, &dx, &dy)) {
		halt();
		return;
	}
	run(dx, dy);
}

/* The leader, or in a line the follower before this one. */
static const struct peer *ahead(void)
{
	const struct peer *before = NULL;

	if (g_f.formation == FORMATION_LINE)
		multibox_slot(g_f.who, &before);
	return before ? before : peers_find(g_f.who);
}

/* The other has crossed a zone line at the end of the trail. */
static void over_the_line(const struct peer *me)
{
	uint64_t now = life_now_ns();
	float dx, dy;

	if (!can_walk(me)) {
		halt();
		return;
	}
	if (trail_next(&g_f.trail, me->x, me->y, &dx, &dy)) {
		g_f.over_ns = now;
	} else {
		dx = g_f.trail.dx;
		dy = g_f.trail.dy;
	}
	if (now - g_f.over_ns > OVER_NS || (dx == 0 && dy == 0)) {
		g_f.over_ns = 0;
		halt();
		return;
	}
	run(dx, dy);
}

void follow_crossed(uint64_t from)
{
	if (from == g_f.ahead && g_f.together)
		g_f.over_ns = life_now_ns();
}

static void step(void)
{
	const struct peer *p, *me = peers_self();

	if (!g_f.who[0])
		return;
	if (me->where != PEER_IN) {
		g_f.together = 0;
		g_f.over_ns = 0;
		halt();
		return;
	}
	if (xi_game_rd8(xi_game_target() + T_BY_HAND))
		wait_for(BY_HAND_NS);
	if (g_f.over_ns) {
		over_the_line(me);
		return;
	}
	p = ahead();
	if (p && p->from != g_f.ahead) {
		g_f.ahead = p->from;
		g_f.together = 0;
	}
	if (p && p->where == PEER_IN && p->zone == me->zone) {
		watch(p);
		in_place(p, me);
	} else {
		g_f.together = 0;
		halt();
	}
}

/* Moving breaks a cast, a shot or the use of an item. */
static void raise_event(struct xi_event *e, int kind)
{
	uint32_t what;

	(void)kind;
	if (strcmp(e->name, "packet_out") != 0 || e->blocked)
		return;
	what = e->size >= 12 ? e->data[10] | (uint32_t)e->data[11] << 8 : 0;
	if (e->id == PACKET_ZONE_LINE) {
		multibox_crossed();
		return;
	}
	if (e->id == PACKET_ACTION && what == ACTION_MAGIC)
		wait_for(MAGIC_NS);
	else if (e->id == PACKET_ITEM ||
		 (e->id == PACKET_ACTION && what == ACTION_SHOOT))
		wait_for(SHOOT_NS);
	else
		return;
	halt();
}

static int listens(const char *name)
{
	return !strcmp(name, "packet_out");
}

static int active(void)
{
	return g_f.who[0] || ipc_peers();
}

static const struct xi_events_client EVENTS = { raise_event, listens, active };

void follow_start(const char *name)
{
	static const uint32_t NOBODY[2];
	uint32_t af = xi_game_autofollow();

	follow_stop();
	snprintf(g_f.who, sizeof(g_f.who), "%s", name);
	if (af)
		xi_game_wr(af + A_TARGET, NOBODY, sizeof(NOBODY));
}

void follow_stop(void)
{
	halt();
	g_f.who[0] = 0;
	g_f.together = 0;
	g_f.wait_ns = 0;
	g_f.over_ns = 0;
	g_f.ahead = 0;
	g_f.detour_ns = 0;
}

const char *follow_who(void)
{
	return g_f.who;
}

void follow_distance(float yalms)
{
	g_f.distance = yalms;
}

void follow_formation(float formation)
{
	g_f.formation = (int)formation;
}

void follow_init(void)
{
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "multibox follow", step);
	xi_events_add(&EVENTS);
}
