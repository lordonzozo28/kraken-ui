/*
 * The other games' characters (peers.h).
 *
 * A message is a list of fields, each a tag (u8), its length (u8) and its
 * bytes. Every message has all of them, so one that was missed does not
 * matter. A game skips tags it does not know and reads the part it knows of
 * a longer field, so different versions of the client work together. Tags
 * and the fields in them never change meaning. An empty message says the
 * game has quit.
 */
#include "peers.h"

#include <ctype.h>
#include <string.h>

#include "ipc.h"
#include "ipc_link.h"
#include "life.h"

#define CHANNEL "char"
#define WIRE_MAX 512
#define MS 1000000ull
#define SEND_NS (50 * MS)
#define IDLE_NS (1000 * MS)
/* A game may stall this long while it loads a zone. */
#define GONE_NS (15000 * MS)

enum tag {
	TAG_WHERE = 1, /* where u8 */
	TAG_NAME, /* text */
	TAG_IDS, /* id u32, index u16, zone u16 */
	TAG_PLACE, /* x, y, z, heading f32 */
	TAG_VITALS, /* hp, hp_max, mp, mp_max, tp u32, hpp, mpp u8 */
	TAG_JOBS, /* job, level, sub, level, master level u8 */
	TAG_STATUS, /* u8 */
	TAG_TARGET, /* id u32, index u16, hpp u8, then its name */
	TAG_BUFFS, /* u16 each */
};

static struct peer g_peers[PEERS_MAX];
static int g_npeers;
static struct peer g_self;
static uint8_t g_sent[WIRE_MAX];
static size_t g_nsent;
static uint64_t g_sent_ns;
static int g_games; /* how many games the last message went to */

struct writer {
	uint8_t *p;
	uint8_t *len;
};

static void w8(struct writer *w, uint32_t v)
{
	*w->p++ = (uint8_t)v;
	++*w->len;
}

static void w16(struct writer *w, uint32_t v)
{
	w8(w, v);
	w8(w, v >> 8);
}

static void w32(struct writer *w, uint32_t v)
{
	w16(w, v);
	w16(w, v >> 16);
}

static void wf32(struct writer *w, float f)
{
	uint32_t v;

	memcpy(&v, &f, sizeof(v));
	w32(w, v);
}

static void wtext(struct writer *w, const char *s)
{
	while (*s)
		w8(w, (uint8_t)*s++);
}

static void begin(struct writer *w, enum tag tag)
{
	*w->p++ = (uint8_t)tag;
	w->len = w->p++;
	*w->len = 0;
}

static size_t pack(const struct peer *p, uint8_t out[WIRE_MAX])
{
	struct writer w = { out, NULL };
	int i;

	begin(&w, TAG_WHERE);
	w8(&w, (uint32_t)p->where);
	begin(&w, TAG_NAME);
	wtext(&w, p->name);
	begin(&w, TAG_IDS);
	w32(&w, p->id);
	w16(&w, p->index);
	w16(&w, p->zone);
	begin(&w, TAG_PLACE);
	wf32(&w, p->x);
	wf32(&w, p->y);
	wf32(&w, p->z);
	wf32(&w, p->heading);
	begin(&w, TAG_VITALS);
	w32(&w, p->hp);
	w32(&w, p->hp_max);
	w32(&w, p->mp);
	w32(&w, p->mp_max);
	w32(&w, p->tp);
	w8(&w, p->hpp);
	w8(&w, p->mpp);
	begin(&w, TAG_JOBS);
	w8(&w, p->job);
	w8(&w, p->job_level);
	w8(&w, p->sub);
	w8(&w, p->sub_level);
	w8(&w, p->master_level);
	begin(&w, TAG_STATUS);
	w8(&w, p->status);
	begin(&w, TAG_TARGET);
	w32(&w, p->target_id);
	w16(&w, p->target_index);
	w8(&w, p->target_hpp);
	wtext(&w, p->target_name);
	begin(&w, TAG_BUFFS);
	for (i = 0; i < p->nbuffs; ++i)
		w16(&w, p->buffs[i]);
	return (size_t)(w.p - out);
}

/* Reads past the end of a field give 0. */
struct reader {
	const uint8_t *p, *end;
};

static uint8_t r8(struct reader *r)
{
	return r->p < r->end ? *r->p++ : 0;
}

static uint16_t r16(struct reader *r)
{
	uint16_t v = r8(r);

	return (uint16_t)(v | r8(r) << 8);
}

static uint32_t r32(struct reader *r)
{
	uint32_t v = r16(r);

	return v | (uint32_t)r16(r) << 16;
}

static float rf32(struct reader *r)
{
	uint32_t v = r32(r);
	float f;

	memcpy(&f, &v, sizeof(f));
	return f - f == 0 ? f : 0; /* no infinity, no NaN */
}

static void rtext(struct reader *r, char *out, size_t cap)
{
	size_t n = (size_t)(r->end - r->p);

	if (n > cap - 1)
		n = cap - 1;
	memcpy(out, r->p, n);
	out[n] = 0;
}

static void read_field(struct peer *p, int tag, struct reader *r)
{
	switch (tag) {
	case TAG_WHERE:
		p->where = r8(r);
		if (p->where > PEER_IN)
			p->where = PEER_OUT;
		break;
	case TAG_NAME:
		rtext(r, p->name, sizeof(p->name));
		break;
	case TAG_IDS:
		p->id = r32(r);
		p->index = r16(r);
		p->zone = r16(r);
		break;
	case TAG_PLACE:
		p->x = rf32(r);
		p->y = rf32(r);
		p->z = rf32(r);
		p->heading = rf32(r);
		break;
	case TAG_VITALS:
		p->hp = r32(r);
		p->hp_max = r32(r);
		p->mp = r32(r);
		p->mp_max = r32(r);
		p->tp = r32(r);
		p->hpp = r8(r);
		p->mpp = r8(r);
		break;
	case TAG_JOBS:
		p->job = r8(r);
		p->job_level = r8(r);
		p->sub = r8(r);
		p->sub_level = r8(r);
		p->master_level = r8(r);
		break;
	case TAG_STATUS:
		p->status = r8(r);
		break;
	case TAG_TARGET:
		p->target_id = r32(r);
		p->target_index = r16(r);
		p->target_hpp = r8(r);
		rtext(r, p->target_name, sizeof(p->target_name));
		break;
	case TAG_BUFFS:
		while (r->end - r->p >= 2 && p->nbuffs < PEER_BUFFS)
			p->buffs[p->nbuffs++] = r16(r);
		break;
	default:
		break;
	}
}

static void unpack(struct peer *p, const uint8_t *b, size_t n)
{
	const uint8_t *end = b + n;

	while (end - b >= 2 && end - b - 2 >= b[1]) {
		struct reader r = { b + 2, b + 2 + b[1] };

		read_field(p, b[0], &r);
		b += 2 + b[1];
	}
}

static int slot(uint64_t from)
{
	int i;

	for (i = 0; i < g_npeers; ++i)
		if (g_peers[i].from == from)
			return i;
	return -1;
}

static void drop(int i)
{
	--g_npeers;
	memmove(&g_peers[i], &g_peers[i + 1],
		(size_t)(g_npeers - i) * sizeof(g_peers[0]));
}

static void on_char(uint64_t from, const void *data, size_t size)
{
	struct peer p = { .from = from, .seen_ns = life_now_ns() };
	int i = slot(from);

	if (!size) {
		if (i >= 0)
			drop(i);
		return;
	}
	if (i < 0) {
		if (g_npeers == PEERS_MAX)
			return;
		i = g_npeers++;
	}
	unpack(&p, data, size);
	g_peers[i] = p;
}

void peers_init(void)
{
	ipc_on(CHANNEL, on_char);
}

/* While zoning the game has no character to read: the last one stands. */
static void read_self(void)
{
	struct peer p;

	memset(&p, 0, sizeof(p));
	peers_read(&p);
	if (p.where == PEER_ZONING && g_self.where != PEER_OUT)
		g_self.where = PEER_ZONING;
	else
		g_self = p;
}

void peers_frame(void)
{
	uint8_t msg[WIRE_MAX];
	uint64_t now = life_now_ns();
	int games = ipc_peers(), i;
	size_t n;

	read_self();
	for (i = g_npeers - 1; i >= 0; --i)
		if (now - g_peers[i].seen_ns > GONE_NS || !games)
			drop(i);
	if (!games) {
		g_games = 0;
		return;
	}
	if (games == g_games && now - g_sent_ns < SEND_NS)
		return;
	n = pack(&g_self, msg);
	if (games == g_games && now - g_sent_ns < IDLE_NS && n == g_nsent &&
	    !memcmp(msg, g_sent, n))
		return;
	ipc_send(CHANNEL, msg, n);
	memcpy(g_sent, msg, n);
	g_nsent = n;
	g_sent_ns = now;
	g_games = games;
}

void peers_shutdown(void)
{
	ipc_send(CHANNEL, "", 0);
}

int peers_count(void)
{
	return g_npeers;
}

const struct peer *peers_at(int i)
{
	return i >= 0 && i < g_npeers ? &g_peers[i] : NULL;
}

const struct peer *peers_from(uint64_t from)
{
	return peers_at(slot(from));
}

static int same_name(const char *a, const char *b)
{
	while (*a && tolower((uint8_t)*a) == tolower((uint8_t)*b))
		++a, ++b;
	return !*a && !*b;
}

const struct peer *peers_find(const char *name)
{
	const struct peer *out = NULL;
	int i;

	for (i = 0; *name && i < g_npeers; ++i) {
		const struct peer *p = &g_peers[i];

		if (same_name(p->name, name) && (!out || p->where > out->where))
			out = p;
	}
	return out;
}

const struct peer *peers_self(void)
{
	return &g_self;
}
