/*
 * Gear rules: wears the sets the player's rules ask for (gearrules.h).
 *
 * The game sends its packets in buffers, a few times a second. An action
 * goes out untouched, with the gear to start it right before it and the
 * gear to finish it right after. When nothing is being done, each buffer
 * may carry the gear for idling, fighting or resting.
 *
 * Nothing here ever stops an action. If gear can't be worked out, the
 * action goes without it.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gear.h"
#include "gearcmd.h"
#include "gearfile.h"
#include "gearlist.h"
#include "gearpage.h"
#include "gearstate.h"
#include "geartext.h"
#include "mods.h"
#include "plat.h"
#include "../svc/cmd.h"
#include "../svc/events.h"
#include "../svc/game.h"
#include "../svc/packets.h"
#include "../svc/res.h"
#include "../svc/xi.h"

enum {
	OUT_ACTION = 0x1a,
	OUT_USE_ITEM = 0x37,
	OUT_EQUIP = 0x50,
	OUT_EQUIP_SET = 0x51,
	IN_ZONE = 0x0a,
	IN_ACTION = 0x28,

	/* OUT_ACTION's kinds, at 0x0a */
	DO_SPELL = 3,
	DO_WEAPON_SKILL = 7,
	DO_ABILITY = 9,
	DO_SHOT = 16,

	/* milliseconds */
	SENT_WAIT = 1500, /* for the server to answer an equip packet */
	WEAPON_SKILL_WAIT = 3000,
	ABILITY_WAIT = 2500,
	SHOT_WAIT = 10500,
	PET_WAIT = 4000,
	CAST_EXTRA = 1000, /* after the cast time */
	START_WAIT = 2000, /* for the server to say that you started */
	REPEAT_WAIT = 30000,

	REPEATS = 8,
	OWN = 16,
	CHAT_MODE = 121,
	HAND_TO_HAND = 1, /* a weapon's skill */
};

/* An action sent, and the gear sent around it, in case it is sent again. */
struct repeat {
	uint64_t when;
	size_t size, gear[2];
	uint8_t action[32];
	uint8_t packets[2][GEAR_PACKETS];
};

struct slot {
	struct gear_place sent; /* on its way until sent_until */
	uint64_t sent_until;
	struct gear_tries tries;
};

/* The game at each moment of something done. */
struct done {
	int n;
	struct gear_state s[2];
};

struct gear_mod {
	struct gear_profile profile;
	struct gear_item items[GEAR_ITEMS];
	uint32_t id; /* whose profile it is, 0 for none */
	int job;
	unsigned int serial; /* counts the profiles loaded */
	char path[1024], error[160];
	int yields; /* an addon changes gear too */
	int trying, try_base; /* gear_try_on: the set or -1, and since when */
	struct gear_doing you, pet;
	int you_started; /* the server said so */
	uint64_t you_wait; /* how long the action may take */
	uint64_t you_from, you_until, pet_until;
	struct slot slot[GEAR_SLOTS];
	struct repeat repeat[REPEATS];
	int next_repeat;
	/* our packets the event bus has yet to show us */
	uint8_t own[OWN][72];
	int next_own;
	/* gear_last */
	uint64_t last_when;
	char last_action[64], last_sets[160];
	struct done done[GEAR_DONE]; /* the latest first */
	int trace; /* FFXI_GEAR_TRACE: log what is sent */
};

static const char YIELDS[] =
	"Gear rules are off: an addon is changing your gear.";

static struct gear_mod *G;
static int g_on;

static uint64_t now_ms(void)
{
	return rt_monotonic_ns() / 1000000ull;
}

static uint16_t le16(const uint8_t *p)
{
	return (uint16_t)(p[0] | p[1] << 8);
}

static uint32_t le32(const uint8_t *p)
{
	return le16(p) | (uint32_t)le16(p + 2) << 16;
}

/* n bits (up to 32) from bit `bit` on, lowest first. 0 past the end. */
static uint32_t bits(const uint8_t *p, size_t size, size_t bit, int n)
{
	uint32_t v = 0;

	if (bit + (size_t)n > size * 8)
		return 0;
	for (int i = 0; i < n; ++i, ++bit)
		v |= (uint32_t)(p[bit / 8] >> (bit % 8) & 1) << i;
	return v;
}

static void say(const char *utf8)
{
	char line[256];

	res_sjis(utf8, line, sizeof(line));
	xi_chat_write(CHAT_MODE, line);
}

/* --- the profile ---------------------------------------------------------- */

static void forget(void)
{
	G->you.on = G->pet.on = 0;
	G->trying = -1;
	G->last_when = 0;
	memset(G->slot, 0, sizeof(G->slot));
	memset(G->repeat, 0, sizeof(G->repeat));
}

static void load(const char *name, uint32_t id, int job)
{
	char line[256];
	struct gear_error err;

	forget();
	memset(G->done, 0, sizeof(G->done));
	G->id = id;
	G->job = job;
	G->error[0] = 0;
	++G->serial;
	if (gear_path(G->path, sizeof(G->path), xi_data_dir(), name, id, job)) {
		G->path[0] = 0;
		gear_init(&G->profile);
		G->profile.on = 0;
		return;
	}
	switch (gear_load(&G->profile, G->path, &err)) {
	case GEAR_LOADED:
		xi_log("gear rules: %s, %d rules, %d sets", G->path,
		       G->profile.rules, G->profile.sets);
		break;
	case GEAR_NO_FILE:
		break;
	case GEAR_BAD_FILE:
		snprintf(G->error, sizeof(G->error), "Line %d of its file: %s",
			 err.line, err.what);
		xi_log("gear rules: %s: %s", G->path, G->error);
		snprintf(line, sizeof(line),
			 "Gear rules are off for this job. %s", G->error);
		say(line);
		break;
	}
}

static void frame(void)
{
	uint32_t pl = xi_game_player(), me = xi_game_party_member(0);
	char name[19] = { 0 };
	uint32_t id;
	int job;

	gear_page_frame();
	if (!G || !pl || !me || !(xi_game_rd8(pl + 0x1ec) & 1))
		return;
	job = xi_game_rd8(pl + 0x8);
	id = xi_game_rd32(me + 0x18);
	if (!job || !id || (id == G->id && job == G->job) ||
	    !xi_game_rd(me + 0x6, name, 18) || !name[0])
		return;
	load(name, id, job);
}

/* --- sending -------------------------------------------------------------- */

/* What you wear once the server has answered the packets sent. */
static void worn_soon(struct gear_place worn[GEAR_SLOTS], uint64_t now)
{
	gear_state_worn(worn);
	for (int s = 0; s < GEAR_SLOTS; ++s) {
		struct slot *t = &G->slot[s];

		if (now >= t->sent_until)
			continue;
		if (worn[s].index == t->sent.index &&
		    (!worn[s].index || worn[s].bag == t->sent.bag))
			t->sent_until = 0;
		else
			worn[s] = t->sent;
	}
}

/* Puts the set being tried on over what the rules want. */
static void try_on(struct gear_result *want)
{
	if (G->trying < 0 || G->trying >= G->profile.sets)
		return;
	for (int s = 0; s < GEAR_SLOTS; ++s) {
		const struct gear_piece *g = &G->profile.set[G->trying].slot[s];

		if (g->kind != GEAR_LEAVE)
			want->slot[s] = *g;
	}
}

/* Great swords, great axes, scythes, polearms, great katana and staves. */
static int two_handed(const ResItem *it)
{
	const uint32_t SKILLS = 1u << 4 | 1u << 6 | 1u << 7 | 1u << 8 |
				1u << 10 | 1u << 12;

	return it->skill < 32 && SKILLS >> it->skill & 1;
}

/* Whether the server would take one piece off to put the other on. */
static int clashes(int slot, uint16_t id, uint16_t other_id)
{
	const ResItem *a = res_item(id), *b = res_item(other_id);
	const ResItem *main, *sub;

	if (!a || !b)
		return 0;
	if (slot >= 2) /* range and ammo */
		return a->skill != b->skill;
	/* main is what the main hand has, sub the other */
	main = slot ? b : a;
	sub = slot ? a : b;
	if (main->skill == HAND_TO_HAND)
		return 1;
	/* both hands go with a grip and nothing else */
	return two_handed(main) != (!sub->skill && !sub->shield_size);
}

/*
 * A locked slot must keep its piece, so a piece for its partner that would
 * push it off is left out as well. Returns those partners.
 */
static uint16_t guard_locks(const struct gear_state *s,
			    const struct gear_piece want[GEAR_SLOTS])
{
	uint16_t out = 0;

	for (int slot = 0; slot < 4; ++slot) {
		int partner = slot ^ 1;

		if (G->profile.locks >> partner & 1 && s->worn[partner] &&
		    want[slot].kind == GEAR_ITEM &&
		    want[slot].id != s->worn[slot] &&
		    clashes(slot, want[slot].id, s->worn[partner]))
			out |= (uint16_t)(1u << slot);
	}
	return out;
}

/* Keeps the action and the sets that went on for it, for gear_last. */
static void note(int moment, const struct gear_result *r)
{
	const struct gear_doing *a = moment == GEAR_PET_ACTS ? &G->pet :
							       &G->you;
	uint64_t seen = 0;
	size_t n = 0;

	for (int i = 0; i < G->profile.rules; ++i) {
		int set = G->profile.rule[i].set;

		if (r->fit[i] != GEAR_FITS || seen >> set & 1)
			continue;
		seen |= 1ull << set;
		if (n < sizeof(G->last_sets))
			n += (size_t)snprintf(G->last_sets + n,
					      sizeof(G->last_sets) - n, "%s%s",
					      n ? ", " : "",
					      G->profile.set[set].name);
	}
	if (!n)
		return;
	G->last_when = now_ms();
	if (a->id)
		gear_name(GEAR_K_ACTION, gear_action(a->kind, a->id),
			  G->last_action, sizeof(G->last_action));
	else
		snprintf(G->last_action, sizeof(G->last_action), "%s",
			 gear_moment_name(moment));
}

static int same_action(const struct gear_state *a, const struct gear_state *b)
{
	int key = a->moment == GEAR_PET_ACTS ? GEAR_K_PET_ACTION :
					       GEAR_K_ACTION;

	return a->value[key] == b->value[key] &&
	       (a->moment == GEAR_PET_ACTS) == (b->moment == GEAR_PET_ACTS);
}

/* Keeps the game as it is in an action, for gear_done. */
static void remember(const struct gear_state *s)
{
	struct done *d = G->done;
	int i = 0;

	if (d->n == 1 && s->moment == d->s[0].moment + 1 &&
	    (s->moment == GEAR_CASTING || s->moment == GEAR_SHOOTING)) {
		d->s[d->n++] = *s;
		return;
	}
	/* an action is in the list once */
	while (i < GEAR_DONE - 1 && d[i].n && !same_action(&d[i].s[0], s))
		++i;
	memmove(&d[1], &d[0], (size_t)i * sizeof(d[0]));
	d->n = 1;
	d->s[0] = *s;
}

/* The packets for one moment, for GEAR_PACKETS bytes at out. */
static size_t dress(int moment, int base, int at_once, uint8_t *out)
{
	struct gear_change change[GEAR_CHANGES];
	struct gear_place worn[GEAR_SLOTS];
	struct gear_state state;
	struct gear_result want;
	uint64_t now = now_ms();
	uint16_t skip, missing, changed = 0;
	int n;

	worn_soon(worn, now);
	gear_state_read(&state, moment, base, &G->you, &G->pet, worn);
	gear_resolve(&G->profile, &state, &want);
	if (moment <= GEAR_RESTING) {
		try_on(&want);
	} else {
		remember(&state);
		note(moment, &want);
	}
	skip = state.blocked | G->profile.locks |
	       guard_locks(&state, want.slot);
	for (int s = 0; s < GEAR_SLOTS; ++s)
		if (gear_resting(&G->slot[s].tries, &want.slot[s], now))
			skip |= 1u << s;
	n = gear_plan(want.slot, G->items,
		      gear_state_items(want.slot, G->items), worn, skip, change,
		      &missing);
	for (int i = 0; i < n; ++i) {
		struct slot *t = &G->slot[change[i].slot];

		t->sent = change[i].to;
		t->sent_until = now + SENT_WAIT;
		if (!(changed >> change[i].slot & 1))
			gear_tried(&t->tries, &want.slot[change[i].slot], now);
		changed |= 1u << change[i].slot;
		if (G->trace)
			xi_log("gear: moment %d slot %d gets bag %d item %d (%d)",
			       moment, change[i].slot, change[i].to.bag,
			       change[i].to.index,
			       gear_state_item_id(change[i].to.bag,
						  change[i].to.index));
	}
	for (int s = 0; s < GEAR_SLOTS; ++s)
		if (!((skip | changed | missing) >> s & 1) &&
		    now >= G->slot[s].sent_until)
			gear_worn(&G->slot[s].tries, &want.slot[s], now);
	return gear_packets(change, n, at_once, out);
}

static size_t packet_size(const uint8_t *p)
{
	return (size_t)(p[1] >> 1) * 4;
}

static void put_beside(int after, const uint8_t *p, size_t n)
{
	for (size_t i = 0; i < n; i += packet_size(p + i))
		xi_packet_beside(after, p + i, packet_size(p + i));
}

/* --- actions -------------------------------------------------------------- */

static uint64_t cast_wait(uint32_t quarters)
{
	return quarters * 250ull + CAST_EXTRA;
}

/* What an outgoing packet starts, if gear goes with it. Returns 1 if so. */
static int read_action(uint32_t id, const uint8_t *p, size_t n,
		       struct gear_doing *a, uint64_t *wait, int moment[2])
{
	const ResSpell *sp;
	const ResItem *it;

	memset(a, 0, sizeof(*a));
	a->on = 1;
	moment[0] = moment[1] = -1;
	if (id == OUT_USE_ITEM && n >= 0x11) {
		a->kind = GEAR_ACT_ITEM;
		a->id = gear_state_item_id(p[0x10], p[0x0e]);
		a->target = le16(p + 0x0c);
		it = res_item(a->id);
		*wait = cast_wait(it ? it->cast_time : 0);
		moment[0] = GEAR_USING_ITEM;
		return a->id != 0;
	}
	if (id != OUT_ACTION || n < 0x0e)
		return 0;
	a->target = le16(p + 0x08);
	a->id = le16(p + 0x0c);
	switch (le16(p + 0x0a)) {
	case DO_SPELL:
		a->kind = GEAR_ACT_SPELL;
		sp = res_spell(a->id);
		*wait = cast_wait(sp ? sp->cast_time : 0);
		moment[0] = GEAR_BEFORE_CAST;
		moment[1] = GEAR_CASTING;
		return 1;
	case DO_WEAPON_SKILL:
		a->kind = GEAR_ACT_WEAPON_SKILL;
		*wait = WEAPON_SKILL_WAIT;
		moment[0] = GEAR_WEAPON_SKILL;
		return 1;
	case DO_ABILITY:
		a->kind = GEAR_ACT_ABILITY;
		*wait = ABILITY_WAIT;
		moment[0] = GEAR_JOB_ABILITY;
		return 1;
	case DO_SHOT:
		a->kind = GEAR_ACT_SHOT;
		a->id = 0;
		*wait = SHOT_WAIT;
		moment[0] = GEAR_BEFORE_SHOT;
		moment[1] = GEAR_SHOOTING;
		return 1;
	default:
		return 0;
	}
}

static struct repeat *find_repeat(const uint8_t *p, size_t n, uint64_t now)
{
	for (int i = 0; i < REPEATS; ++i) {
		struct repeat *r = &G->repeat[i];

		if (r->size == n && now - r->when < REPEAT_WAIT &&
		    !memcmp(r->action, p, n))
			return r;
	}
	return NULL;
}

static void you_from(uint64_t now)
{
	G->you_from = now;
	G->you_until = now + G->you_wait;
}

static void on_action(const struct xi_event *e)
{
	struct gear_doing doing;
	struct repeat *r;
	uint64_t wait, now = now_ms();
	int moment[2], base;

	if (!read_action(e->id, e->data, e->size, &doing, &wait, moment) ||
	    e->size > sizeof(r->action))
		return;
	/* the game's own packets are the same down to the number when resent */
	r = e->injected ? NULL : find_repeat(e->data, e->size, now);
	if (G->trace)
		xi_log("gear: action %d %d, number %u%s", doing.kind, doing.id,
		       e->sequence, r ? ", again" : "");
	if (!r) {
		base = gear_state_base();
		if (base < 0)
			return;
		G->trying = -1;
		G->you = doing;
		G->you_started = 0;
		G->you_wait = wait;
		you_from(now);
		r = &G->repeat[G->next_repeat++ % REPEATS];
		r->when = now;
		r->size = e->size;
		memcpy(r->action, e->data, e->size);
		for (int i = 0; i < 2; ++i)
			r->gear[i] = moment[i] < 0 ? 0 :
						     dress(moment[i], base, !i,
							   r->packets[i]);
	}
	put_beside(0, r->packets[0], r->gear[0]);
	put_beside(1, r->packets[1], r->gear[1]);
}

/* Kinds the server announces when they start, as well as when they end. */
static int has_start(void)
{
	return G->you.kind == GEAR_ACT_SPELL || G->you.kind == GEAR_ACT_SHOT ||
	       G->you.kind == GEAR_ACT_ITEM;
}

static int still_doing(uint64_t now)
{
	if (!G->you.on)
		return 0;
	/* one that never starts was refused */
	if (now >= G->you_until ||
	    (has_start() && !G->you_started && now >= G->you_from + START_WAIT))
		G->you.on = 0;
	return G->you.on;
}

/* Whether a buffer holds an action that is not one sent before. */
static int starts_action(const uint8_t *p, size_t size, uint64_t now)
{
	struct gear_doing doing;
	uint64_t wait;
	int moment[2];

	for (size_t n; size >= 4; p += n, size -= n) {
		n = packet_size(p);
		if (n < 4 || n > size)
			break;
		if (read_action(le16(p) & 0x1ff, p, n, &doing, &wait, moment) &&
		    !find_repeat(p, n, now))
			return 1;
	}
	return 0;
}

static void on_buffer(const struct xi_event *e)
{
	uint8_t packets[GEAR_PACKETS];
	uint64_t now = now_ms();
	int base = gear_state_base();
	size_t n;

	if (base < 0 || still_doing(now) ||
	    starts_action(e->chunk, e->chunk_size, now))
		return;
	if (base != G->try_base)
		G->trying = -1;
	if (G->pet.on && now >= G->pet_until)
		G->pet.on = 0;
	n = dress(G->pet.on ? GEAR_PET_ACTS : base, base, 0, packets);
	for (size_t i = 0; i < n; i += packet_size(packets + i)) {
		size_t size = packet_size(packets + i);
		uint8_t *own = G->own[G->next_own++ % OWN];

		memset(own, 0, sizeof(G->own[0]));
		memcpy(own, packets + i, size);
		xi_packet_inject(1, packets + i, size);
	}
}

/* --- the server's word on actions ----------------------------------------- */

enum {
	/* IN_ACTION, in bits */
	ACT_KIND = 82, /* 4 */
	ACT_PARAM = 86, /* 16 */
	ACT_TARGET = 150, /* 32 */
	ACT_ID = 213, /* 17 */
	ACT_MESSAGE = 230, /* 10 */
	KIND_READIES = 7,
	KIND_CASTS = 8,
	KIND_USES = 9,
	KIND_AIMS = 12,
	PARAM_STOPPED = 28787,
	MESSAGE_MOB_SKILL = 43,
};

static int starts(int kind)
{
	return kind == KIND_CASTS || kind == KIND_USES || kind == KIND_AIMS;
}

static int stopped(int kind, const uint8_t *p, size_t n)
{
	return starts(kind) && bits(p, n, ACT_PARAM, 16) == PARAM_STOPPED;
}

static void on_pet(int kind, const uint8_t *p, size_t n)
{
	uint32_t id = bits(p, n, ACT_ID, 17);
	const ResSpell *sp;
	int32_t target;

	if (kind == 4 || kind == 11 || kind == 13 || stopped(kind, p, n)) {
		G->pet.on = 0;
		return;
	}
	if ((kind != KIND_READIES && kind != KIND_CASTS) || !id || id > 0xffff)
		return;
	target = xi_game_entity_by_server_id(bits(p, n, ACT_TARGET, 32));
	G->pet.on = 1;
	G->pet.id = (uint16_t)id;
	G->pet.target = target > 0 ? (uint32_t)target : 0;
	G->pet_until = now_ms() + PET_WAIT;
	if (kind == KIND_CASTS) {
		G->pet.kind = GEAR_ACT_SPELL;
		sp = res_spell(id);
		G->pet_until = now_ms() + cast_wait(sp ? sp->cast_time : 0);
	} else if (bits(p, n, ACT_MESSAGE, 10) == MESSAGE_MOB_SKILL) {
		G->pet.kind = GEAR_ACT_MOB_SKILL;
	} else {
		G->pet.kind = GEAR_ACT_ABILITY;
	}
}

static void on_server_action(const uint8_t *p, size_t n)
{
	/* a finished shot, weapon skill, spell, item, or ability */
	const uint32_t DONE = 1u << 2 | 1u << 3 | 1u << 4 | 1u << 5 | 1u << 6 |
			      1u << 14 | 1u << 15;
	uint32_t me = xi_game_party_member(0), who, pet, index;
	int kind;

	if (n < 16 || !me)
		return;
	who = le32(p + 5);
	kind = (int)bits(p, n, ACT_KIND, 4);
	if (who == xi_game_rd32(me + 0x18)) {
		if (DONE >> kind & 1 || stopped(kind, p, n)) {
			G->you.on = 0;
		} else if (starts(kind) && G->you.on) {
			G->you_started = 1;
			you_from(now_ms());
		}
		return;
	}
	pet = xi_game_pet(NULL, NULL, &index) ? xi_game_entity(index) : 0;
	if (pet && who == xi_game_rd32(pet + 0x78))
		on_pet(kind, p, n);
}

/* --- the event bus -------------------------------------------------------- */

static int is_own(const struct xi_event *e)
{
	for (int i = 0; i < OWN; ++i)
		if (e->size <= sizeof(G->own[i]) &&
		    !memcmp(G->own[i], e->data, 2) &&
		    !memcmp(G->own[i] + 4, e->data + 4, e->size - 4))
			return 1;
	return 0;
}

static void on_event(struct xi_event *e, int kind)
{
	(void)kind;
	if (!g_on || !G || e->size < 4)
		return;
	if (!strcmp(e->name, "packet_in")) {
		gear_state_in(e->id, e->data, e->size);
		if (e->id == IN_ZONE)
			forget();
		else if (e->id == IN_ACTION)
			on_server_action(e->data, e->size);
		return;
	}
	if (strcmp(e->name, "packet_out"))
		return;
	gear_state_out(e->id, e->data, e->size);
	if (G->yields ||
	    (G->trying < 0 && (!G->profile.on || !G->profile.rules)))
		return;
	if (e->injected && (e->id == OUT_EQUIP || e->id == OUT_EQUIP_SET) &&
	    !is_own(e)) {
		G->yields = 1;
		say(YIELDS);
		return;
	}
	if (!e->injected && e->data == e->chunk)
		on_buffer(e);
	if (!e->blocked)
		on_action(e);
}

static int listens(const char *name)
{
	return g_on &&
	       (!strcmp(name, "packet_in") || !strcmp(name, "packet_out"));
}

static int active(void)
{
	return g_on;
}

static void turn_rules(int on, char text[GEAR_SAY])
{
	if (!gear_profile_now() || G->profile.broken) {
		snprintf(text, GEAR_SAY, "This job's rules can't be used. %s",
			 G->error);
		return;
	}
	G->yields = 0;
	G->profile.on = on;
	snprintf(text, GEAR_SAY,
		 gear_profile_save() ? "Gear rules are %s, but not saved." :
				       "Gear rules are %s.",
		 on ? "on" : "off");
}

static int command(const char *line, int console)
{
	(void)console;
	char utf8[1024], text[GEAR_SAY];
	char words[GEAR_WORDS][256];
	int n, set = -1;

	if (!g_on || !G)
		return 0;
	res_utf8(xi_cmd_rest(line, 1), (size_t)-1, utf8, sizeof(utf8), 0);
	n = xi_cmd_words(utf8, words, GEAR_WORDS);
	switch (gear_command(&G->profile, words, n, &set, text)) {
	case GEAR_ASK_OPEN:
		return gear_page_open(0);
	case GEAR_ASK_RELOAD:
		G->id = 0;
		G->yields = 0;
		snprintf(text, sizeof(text), "Gear rules are read again.");
		break;
	case GEAR_ASK_ON:
		turn_rules(1, text);
		break;
	case GEAR_ASK_OFF:
		turn_rules(0, text);
		break;
	case GEAR_ASK_WEAR:
		if (G->yields) {
			snprintf(text, sizeof(text), "%s", YIELDS);
			break;
		}
		gear_try_on(set);
		snprintf(text, sizeof(text), "%s is on until you act.",
			 G->profile.set[set].name);
		break;
	case GEAR_ASK_NOTHING:
		break;
	}
	if (text[0])
		say(text);
	return 1;
}

/*
 * Called every frame, not from turn: what is added while the touch mod is being
 * turned on goes for good when it is turned off (undo.h).
 */
static void listen(void)
{
	static const struct xi_events_client CLIENT = { on_event, listens,
							active };
	static int added;

	if (added)
		return;
	added = 1;
	xi_events_add(&CLIENT);
	xi_cmd_add("gear", command);
}

static void tick(void)
{
	listen();
	frame();
}

static void turn(int on)
{
	if (on && !G) {
		G = calloc(1, sizeof(*G));
		if (!G)
			return;
		gear_init(&G->profile);
		G->trying = -1;
		G->trace = getenv("FFXI_GEAR_TRACE") != NULL;
	}
	g_on = on;
	gear_page_on(on);
	if (G) {
		/* the file is read on the next frame */
		G->id = 0;
		G->yields = 0;
	}
}

/* --- for the screens (gear.h) --------------------------------------------- */

struct gear_profile *gear_profile_now(void)
{
	return g_on && G && G->id && G->path[0] ? &G->profile : NULL;
}

unsigned int gear_profile_serial(void)
{
	return G ? G->serial : 0;
}

int gear_profile_job(void)
{
	return G ? G->job : 0;
}

const char *gear_profile_error(void)
{
	return G ? G->error : "";
}

int gear_profile_save(void)
{
	return gear_profile_now() ? gear_save(&G->profile, G->path) : -1;
}

int gear_yields(void)
{
	return G && G->yields;
}

void gear_yields_clear(void)
{
	if (G)
		G->yields = 0;
}

void gear_state_now(struct gear_state *s)
{
	struct gear_place worn[GEAR_SLOTS];
	int base = gear_state_base();

	if (base < 0)
		base = GEAR_IDLE;
	gear_state_worn(worn);
	gear_state_read(s, base, base, &G->you, &G->pet, worn);
}

void gear_try_on(int set)
{
	if (!G)
		return;
	G->trying = set;
	G->try_base = gear_state_base();
}

void gear_preview(const struct gear_state *s, struct gear_result *r,
		  uint16_t *missing, uint16_t *kept)
{
	struct gear_change change[GEAR_CHANGES];
	struct gear_place worn[GEAR_SLOTS];
	struct gear_profile *p = &G->profile;
	int on = p->on;

	p->on = 1;
	gear_resolve(p, s, r);
	p->on = on;
	*kept = guard_locks(s, r->slot);
	gear_state_worn(worn);
	gear_plan(r->slot, G->items, gear_state_items(r->slot, G->items), worn,
		  p->locks | s->blocked | *kept, change, missing);
}

int gear_done(int i, int part, struct gear_state *s)
{
	if (!G || i < 0 || i >= GEAR_DONE || part >= G->done[i].n)
		return 0;
	*s = G->done[i].s[part];
	return 1;
}

int64_t gear_last(const char **action, const char **sets)
{
	if (!G || !G->last_when)
		return -1;
	*action = G->last_action;
	*sets = G->last_sets;
	return (int64_t)(now_ms() - G->last_when);
}

const struct mod MOD_GEAR = {
	.key = "gear",
	.name = "Gear Rules",
	.help = "Wears your sets when their rules fit.",
	.on = turn,
	.frame = tick,
	.draw = gear_page_draw,
	.pointer = gear_page_pointer,
};
