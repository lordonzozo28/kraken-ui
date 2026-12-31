/*
 * Multi-box commands, in any of the player's games:
 *
 *	multibox follow [name]	follow that character, or the only other one
 *	multibox followme	the others follow this one
 *	multibox stop [all]	stop following, here or in every game
 *	multibox formation default|classic|triangle|rows
 *	multibox distance <yalms>
 *	multibox collision on|off	whether they block each other
 *	multibox party		invite the others, who join by themselves
 *	multibox panel		show or hide the other characters
 *	multibox reset		put the panel back in its place
 *
 * "mb" is short for "multibox". The other games get these on a channel of
 * their own: a letter, then a name or a setting where one is needed. The
 * games walk together, so a setting changed in one is changed in all.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "formation.h"
#include "multibox.h"

#define CHANNEL "multibox"
#define CHAT_MODE 207
#define MESSAGE 40
#define DISTANCE_MIN 0.5f
#define DISTANCE_MAX 20.0f
/* entity_t */
#define E_ID 0x78
#define E_ACTOR 0xa0
#define TELL_NS 2000000000ull

enum order {
	ORDER_FOLLOW = 'f', /* follow that character */
	ORDER_STOP = 's',
	ORDER_FOLLOWING = 'w', /* the sender follows that character, or none */
	ORDER_CROSSED = 'z', /* the sender crossed a zone line */
	ORDER_SETTING = 'c', /* key=value */
	ORDER_ASK = 'i', /* can that character join the sender's party? */
	ORDER_FREE = 'r', /* yes */
	ORDER_BUSY = 'b', /* no, it is in one */
};

struct follower {
	uint64_t from;
	char who[FOLLOW_NAME];
};

static struct {
	struct follower follower[PEERS_MAX];
	char told[FOLLOW_NAME];
	uint64_t told_ns;
	int panel;
	int collide;
	int ready; /* set up: a changed setting goes to the other games */
} g_mb;

static const struct config_row *shared_row(const char *key);

void multibox_say(const char *text)
{
	xi_chat_write(CHAT_MODE, text);
}

static void order(enum order o, const char *name)
{
	char msg[MESSAGE];
	int n = snprintf(msg, sizeof(msg), "%c%s", o, name);

	ipc_send(CHANNEL, msg, (size_t)n);
}

void multibox_ask(const char *name)
{
	order(ORDER_ASK, name);
}

static void follow(const char *name)
{
	const struct peer *p = peers_find(name);
	char line[96];

	if (!p) {
		snprintf(line, sizeof(line),
			 "Multi-box: %.16s is not in another of your games.",
			 name);
		multibox_say(line);
		return;
	}
	follow_start(p->name);
	snprintf(line, sizeof(line), "Multi-box: following %s.", p->name);
	multibox_say(line);
}

static void stop(void)
{
	if (!*follow_who())
		return;
	follow_stop();
	multibox_say("Multi-box: stopped following.");
}

static void note_follower(uint64_t from, const char *who)
{
	struct follower *f = NULL;

	for (int i = 0; i < PEERS_MAX; ++i) {
		struct follower *g = &g_mb.follower[i];

		if (g->from == from) {
			f = g;
			break;
		}
		if (!f && !peers_from(g->from))
			f = g;
	}
	if (!f)
		return;
	if (f->from != from || strcmp(f->who, who) != 0)
		party_follower(from);
	f->from = from;
	snprintf(f->who, sizeof(f->who), "%s", who);
}

int multibox_follows_me(uint64_t from)
{
	const char *me = peers_self()->name;

	for (int i = 0; i < PEERS_MAX; ++i)
		if (g_mb.follower[i].from == from)
			return *me && !strcmp(g_mb.follower[i].who, me);
	return 0;
}

/* By name, so each game counts the same without asking the others. */
int multibox_slot(const char *leader, const struct peer **before)
{
	const struct peer *me = peers_self();
	int slot = 0;

	*before = NULL;
	for (int i = 0; i < PEERS_MAX; ++i) {
		const struct follower *f = &g_mb.follower[i];
		const struct peer *p = peers_from(f->from);

		if (!p || strcmp(f->who, leader) != 0 || p->where != PEER_IN ||
		    p->zone != me->zone || strcmp(p->name, me->name) >= 0)
			continue;
		slot++;
		if (!*before || strcmp(p->name, (*before)->name) > 0)
			*before = p;
	}
	return slot;
}

/* The player's other characters here, for this one to walk through. */
static int own_actors(uint32_t *actors, int max)
{
	const struct peer *me = peers_self();
	int n = 0;

	for (int i = 0; !g_mb.collide && i < peers_count() && n < max; ++i) {
		const struct peer *p = peers_at(i);
		uint32_t ent, actor;

		if (p->where != PEER_IN || p->zone != me->zone)
			continue;
		ent = xi_game_entity(p->index);
		if (!ent || xi_game_rd32(ent + E_ID) != p->id)
			continue;
		actor = xi_game_rd32(ent + E_ACTOR);
		if (actor)
			actors[n++] = actor;
	}
	return n;
}

static void share(const char *key, float v)
{
	char msg[MESSAGE];

	if (!g_mb.ready)
		return;
	snprintf(msg, sizeof(msg), "%s=%g", key, (double)v);
	order(ORDER_SETTING, msg);
}

/* Another game's setting, now this one's too. */
static void take_setting(char *text)
{
	char *eq = strchr(text, '=');
	const struct config_row *r;

	if (!eq)
		return;
	*eq = 0;
	r = shared_row(text);
	if (!r)
		return;
	g_mb.ready = 0;
	config_set_float(r->section, r->key, (float)atof(eq + 1));
	r->changed((float)atof(eq + 1));
	g_mb.ready = 1;
}

static int for_me(const char *name)
{
	const char *me = peers_self()->name;

	return *me && !strcmp(name, me);
}

static void on_order(uint64_t from, const void *data, size_t size)
{
	char msg[MESSAGE] = "";
	const struct peer *p = peers_from(from);

	memcpy(msg, data, size < sizeof(msg) - 1 ? size : sizeof(msg) - 1);
	switch (msg[0]) {
	case ORDER_FOLLOW:
		follow(msg + 1);
		break;
	case ORDER_STOP:
		stop();
		break;
	case ORDER_FOLLOWING:
		note_follower(from, msg + 1);
		break;
	case ORDER_CROSSED:
		follow_crossed(from);
		break;
	case ORDER_SETTING:
		take_setting(msg + 1);
		break;
	case ORDER_ASK:
		if (p && for_me(msg + 1))
			order(party_asked(p->name) ? ORDER_FREE : ORDER_BUSY,
			      p->name);
		break;
	case ORDER_FREE:
	case ORDER_BUSY:
		if (for_me(msg + 1))
			party_answer(from, msg[0] == ORDER_FREE);
		break;
	default:
		break;
	}
}

void multibox_crossed(void)
{
	order(ORDER_CROSSED, "");
}

/* Again now and then, for a game that started later. */
static void tell(void)
{
	uint64_t now = life_now_ns();

	if (!ipc_peers() ||
	    (!strcmp(g_mb.told, follow_who()) && now - g_mb.told_ns < TELL_NS))
		return;
	snprintf(g_mb.told, sizeof(g_mb.told), "%s", follow_who());
	g_mb.told_ns = now;
	order(ORDER_FOLLOWING, g_mb.told);
}

static void set_distance(float v)
{
	follow_distance(v < DISTANCE_MIN ? DISTANCE_MIN :
			v > DISTANCE_MAX ? DISTANCE_MAX :
					   v);
	share("distance", v);
}

static void set_formation(float v)
{
	follow_formation(v);
	share("formation", v);
}

static void set_collision(float v)
{
	g_mb.collide = v != 0;
	share("collision", v);
}

static void set_party(float v)
{
	party_by_itself(v);
	share("party", v);
}

static void follow_command(const char *name)
{
	const struct peer *only = NULL;
	int n = 0;

	for (int i = 0; i < peers_count(); ++i) {
		if (peers_at(i)->name[0]) {
			only = peers_at(i);
			n++;
		}
	}
	if (*name)
		follow(name);
	else if (n == 1)
		follow(only->name);
	else
		multibox_say(
			n ? "Multi-box: follow whom? Give a name." :
			    "Multi-box: no other character is in the game.");
}

static void follow_me_command(void)
{
	const char *me = peers_self()->name;

	if (!*me || !ipc_peers()) {
		multibox_say("Multi-box: no other character is in the game.");
		return;
	}
	stop();
	order(ORDER_FOLLOW, me);
	multibox_say("Multi-box: the others follow you.");
}

static void distance_command(const char *arg)
{
	float v = (float)atof(arg);
	char line[64];

	if (!(v >= DISTANCE_MIN && v <= DISTANCE_MAX)) {
		multibox_say("Multi-box: the distance is 0.5 to 20 yalms.");
		return;
	}
	config_set_float("multibox", "distance", v);
	set_distance(v);
	snprintf(line, sizeof(line), "Multi-box: following at %.1f yalms.", v);
	multibox_say(line);
}

static void formation_command(const char *name)
{
	static const char *const NAMES[FORMATION_COUNT] = {
		"default", "classic", "triangle", "rows"
	};
	char line[64];

	for (int i = 0; i < FORMATION_COUNT; ++i) {
		if (strcmp(name, NAMES[i]) != 0)
			continue;
		config_set_float("multibox", "formation", (float)i);
		set_formation((float)i);
		snprintf(line, sizeof(line), "Multi-box: %s formation.", name);
		multibox_say(line);
		return;
	}
	multibox_say(
		"Multi-box: formation default, classic, triangle or rows.");
}

static void collision_command(const char *arg)
{
	int on = !strcmp(arg, "on");

	if (!on && strcmp(arg, "off") != 0) {
		multibox_say("Multi-box: collision on or off.");
		return;
	}
	config_set_int("multibox", "collision", on);
	set_collision((float)on);
	multibox_say(
		on ? "Multi-box: your characters block each other." :
		     "Multi-box: your characters walk through each other.");
}

static void party_command(void)
{
	if (!peers_self()->name[0] || !peers_count()) {
		multibox_say("Multi-box: no other character is in the game.");
		return;
	}
	party_form();
	multibox_say("Multi-box: inviting your other characters.");
}

static void help(void)
{
	multibox_say("/multibox follow [name], followme, stop [all]");
	multibox_say("/multibox formation default, classic, triangle or rows");
	multibox_say("/multibox collision on or off, distance <yalms>");
	multibox_say("/multibox party, panel, reset");
}

static void set_panel(float v)
{
	g_mb.panel = v != 0;
	view_show(v);
}

static int command(const char *line, int console)
{
	char w[3][256] = { "", "", "" };

	(void)console;
	xi_cmd_words(line, w, 3);
	if (!strcmp(w[1], "follow")) {
		follow_command(w[2]);
	} else if (!strcmp(w[1], "followme")) {
		follow_me_command();
	} else if (!strcmp(w[1], "stop")) {
		if (!strcmp(w[2], "all"))
			order(ORDER_STOP, "");
		stop();
	} else if (!strcmp(w[1], "distance")) {
		distance_command(w[2]);
	} else if (!strcmp(w[1], "formation")) {
		formation_command(w[2]);
	} else if (!strcmp(w[1], "collision")) {
		collision_command(w[2]);
	} else if (!strcmp(w[1], "party")) {
		party_command();
	} else if (!strcmp(w[1], "panel")) {
		set_panel(!g_mb.panel);
		config_set_int("multibox", "panel", g_mb.panel);
	} else if (!strcmp(w[1], "reset")) {
		view_reset();
	} else {
		help();
	}
	return 1;
}

static const struct config_row ROWS[] = {
	{ .label = "Other Characters",
	  .section = "multibox",
	  .key = "panel",
	  .nopt = 2,
	  .opt = { "Off", "On" },
	  .val = { 0, 1 },
	  .dflt = 1,
	  .help = "Your characters in other games. Shift+drag moves the list.",
	  .changed = set_panel },
	{ .label = "Formation",
	  .section = "multibox",
	  .key = "formation",
	  .nopt = FORMATION_COUNT,
	  .opt = { "Default", "Classic", "Triangle", "Rows" },
	  .val = { FORMATION_BEHIND, FORMATION_LINE, FORMATION_TRIANGLE,
		   FORMATION_ROWS },
	  .dflt = FORMATION_BEHIND,
	  .help = "Default: behind the leader. Classic: a line. Triangle: a V.",
	  .changed = set_formation },
	{ .label = "Follow Distance",
	  .section = "multibox",
	  .key = "distance",
	  .nopt = 5,
	  .opt = { "1", "2", "3", "5", "10" },
	  .val = { 1, 2, 3, 5, 10 },
	  .dflt = 2,
	  .help = "How far apart your characters walk, in yalms.",
	  .changed = set_distance },
	{ .label = "Collision",
	  .section = "multibox",
	  .key = "collision",
	  .nopt = 2,
	  .opt = { "Off", "On" },
	  .val = { 0, 1 },
	  .dflt = 0,
	  .help = "Off: your characters walk through each other.",
	  .changed = set_collision },
	{ .label = "Auto-Party",
	  .section = "multibox",
	  .key = "party",
	  .nopt = 2,
	  .opt = { "Off", "On" },
	  .val = { 0, 1 },
	  .dflt = 1,
	  .help = "Who follows a character is invited to its party, and joins.",
	  .changed = set_party },
};

/* The panel is each window's own. The rest is the same in every game. */
static const struct config_row *shared_row(const char *key)
{
	for (size_t i = 1; i < sizeof(ROWS) / sizeof(*ROWS); ++i)
		if (!strcmp(ROWS[i].key, key))
			return &ROWS[i];
	return NULL;
}

static void turned_off(void)
{
	stop();
	g_mb.ready = 0;
}

int mod_multibox(void)
{
	undo_call(turned_off);
	for (size_t i = 0; i < sizeof(ROWS) / sizeof(*ROWS); ++i) {
		const struct config_row *r = &ROWS[i];

		r->changed(config_get_float(r->section, r->key, r->dflt));
		config_row_add(r);
	}
	ipc_on(CHANNEL, on_order);
	follow_init();
	party_init();
	contact_pass(own_actors);
	g_mb.ready = 1;
	view_init();
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "multibox", tell);
	xi_cmd_add("mb", command);
	return xi_cmd_add("multibox", command);
}
