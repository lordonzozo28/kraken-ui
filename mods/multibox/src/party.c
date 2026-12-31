/*
 * Gets the player's characters into one party. The one who invites asks
 * another game first. When that character is free it is invited, and its
 * game joins by itself.
 */
#include <stdio.h>
#include <string.h>

#include "multibox.h"

/* partymember_t */
#define P_ID 0x18
#define P_ACTIVE 0x7a /* u8 */
#define PARTY 6

/* the invitation: its kind, and the name of who sent it */
#define PACKET_INVITED 0xdc
#define INVITED_KIND 0x0b
#define INVITED_BY 0x0c
#define KIND_PARTY 0

#define MS 1000000ull
#define BETWEEN_NS (1500 * MS) /* two invitations */
#define AGAIN_NS (8000 * MS) /* the same character */
#define JOIN_NS (500 * MS)
#define EXPECT_NS (15000 * MS)
#define TRIES 3

enum answer { ANSWER_NONE, ANSWER_FREE, ANSWER_BUSY };

struct guest {
	uint64_t from;
	uint64_t asked_ns;
	int tries;
	enum answer answer;
};

static struct {
	int by_itself; /* invite who follows this character */
	int all; /* the player asked for every character */
	uint64_t next_ns;
	struct guest guest[PEERS_MAX];
	char host[FOLLOW_NAME]; /* who asked this game last */
	uint64_t host_ns;
	uint64_t join_ns; /* when to join, or 0 */
} g_p;

/* How many are in this party, 0 alone. id: is that character one? */
static int party_size(uint32_t id, int *has)
{
	int n = 0;

	*has = 0;
	for (uint32_t i = 0; i < PARTY; ++i) {
		uint32_t m = xi_game_party_member(i);

		if (!m || !xi_game_rd8(m + P_ACTIVE))
			continue;
		n++;
		if (id && xi_game_rd32(m + P_ID) == id)
			*has = 1;
	}
	return n > 1 ? n : 0;
}

static struct guest *guest(uint64_t from)
{
	struct guest *free = NULL;

	for (int i = 0; i < PEERS_MAX; ++i) {
		struct guest *t = &g_p.guest[i];

		if (t->from == from)
			return t;
		if (!free && !peers_from(t->from))
			free = t;
	}
	if (free)
		*free = (struct guest){ .from = from };
	return free;
}

static void give_up(struct guest *t, const struct peer *p, const char *why)
{
	char line[96];

	t->tries = TRIES + 1;
	snprintf(line, sizeof(line), "Multi-box: %.16s %s.", p->name, why);
	multibox_say(line);
}

/* 1 while this character may still join. */
static int invite(const struct peer *p, uint64_t now)
{
	struct guest *t = guest(p->from);
	char line[64];

	if (!t || t->tries > TRIES)
		return 0;
	if (p->where != PEER_IN)
		return p->where == PEER_ZONING;
	if (t->answer == ANSWER_BUSY) {
		give_up(t, p, "is already in a party");
		return 0;
	}
	if (t->answer == ANSWER_FREE) {
		t->answer = ANSWER_NONE;
		snprintf(line, sizeof(line), "/pcmd add %s", p->name);
		xi_chat_queue_game(0, line);
		g_p.next_ns = now + BETWEEN_NS;
		return 1;
	}
	if (t->tries && now - t->asked_ns < AGAIN_NS)
		return 1;
	if (t->tries == TRIES) {
		give_up(t, p, "did not join");
		return 0;
	}
	t->tries++;
	t->asked_ns = now;
	multibox_ask(p->name);
	return 1;
}

static void step(void)
{
	uint64_t now = life_now_ns();
	int left = 0, has;

	if (g_p.join_ns && now >= g_p.join_ns) {
		g_p.join_ns = 0;
		xi_chat_queue_game(0, "/join");
	}
	if (peers_self()->where != PEER_IN || now < g_p.next_ns ||
	    (!g_p.all && !g_p.by_itself))
		return;
	for (int i = 0; i < peers_count(); ++i) {
		const struct peer *p = peers_at(i);

		if (!p->name[0] || !(g_p.all || multibox_follows_me(p->from)))
			continue;
		if (party_size(p->id, &has) >= PARTY) {
			g_p.all = 0;
			return;
		}
		if (has)
			continue;
		left |= invite(p, now);
		if (now < g_p.next_ns)
			return;
	}
	if (!left)
		g_p.all = 0;
}

void party_form(void)
{
	memset(g_p.guest, 0, sizeof(g_p.guest));
	g_p.all = 1;
	g_p.next_ns = 0;
}

void party_follower(uint64_t from)
{
	struct guest *t = guest(from);

	if (t)
		*t = (struct guest){ .from = from };
}

int party_asked(const char *host)
{
	int has;

	snprintf(g_p.host, sizeof(g_p.host), "%s", host);
	g_p.host_ns = life_now_ns();
	return !party_size(0, &has);
}

void party_answer(uint64_t from, int is_free)
{
	struct guest *t = guest(from);

	if (t)
		t->answer = is_free ? ANSWER_FREE : ANSWER_BUSY;
}

void party_by_itself(float on)
{
	g_p.by_itself = on != 0;
}

/* An invitation from another of the player's characters is taken. */
static void raise_event(struct xi_event *e, int kind)
{
	char name[FOLLOW_NAME] = "";
	const struct peer *p;

	(void)kind;
	if (strcmp(e->name, "packet_in") != 0 || e->id != PACKET_INVITED ||
	    e->size < INVITED_BY + 16 || e->data[INVITED_KIND] != KIND_PARTY)
		return;
	memcpy(name, e->data + INVITED_BY, 16);
	p = peers_find(name);
	if (!p || p->where != PEER_IN)
		return;
	if (g_p.by_itself || (!strcmp(g_p.host, p->name) &&
			      life_now_ns() - g_p.host_ns < EXPECT_NS))
		g_p.join_ns = life_now_ns() + JOIN_NS;
}

static int listens(const char *name)
{
	return !strcmp(name, "packet_in");
}

static int active(void)
{
	return peers_count() > 0;
}

static const struct xi_events_client EVENTS = { raise_event, listens, active };

void party_init(void)
{
	int on = g_p.by_itself;

	memset(&g_p, 0, sizeof(g_p));
	g_p.by_itself = on;
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "multibox party", step);
	xi_events_add(&EVENTS);
}
