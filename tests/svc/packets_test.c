/*
 * Packets a client puts beside the one it handles (host/svc/packets.c),
 * without the game.
 */
#include "../../host/svc/packets.c"

static int g_fail, g_block;

#define CHECK(x)                                                             \
	do {                                                                 \
		if (!(x)) {                                                  \
			fprintf(stderr, "packets_test.c:%d: %s\n", __LINE__, \
				#x);                                         \
			g_fail = 1;                                          \
		}                                                            \
	} while (0)

/* What the packet service needs of the host. */
void xi_log(const char *fmt, ...)
{
	(void)fmt;
}

void xi_log_once(const char *key, const char *fmt, ...)
{
	(void)key;
	(void)fmt;
}

int xi_events_active(void)
{
	return 1;
}

uint64_t rt_monotonic_ns(void)
{
	return 0;
}

uint32_t gheap_alloc(uint32_t size, int zero)
{
	(void)size;
	(void)zero;
	return 0;
}

void gheap_free(uint32_t p)
{
	(void)p;
}

static int g_result;

/* Packet 0x1a gets 0x50 before it, twice, and 0x51 after it. */
void xi_raise(struct xi_event *e)
{
	const uint8_t before[8] = { 0x50, 4, 0, 0, 1 };
	const uint8_t after[70] = { 0x51, 0, 0, 0, 2 };

	if (e->id != 0x1a)
		return;
	g_result = xi_packet_beside(0, before, sizeof(before)) |
		   xi_packet_beside(0, before, sizeof(before)) |
		   xi_packet_beside(1, after, sizeof(after));
	e->blocked = g_block;
}

static size_t put(uint8_t *p, int id, int size, int seq)
{
	memset(p, 0, (size_t)size);
	p[0] = (uint8_t)id, p[1] = (uint8_t)(size / 4 << 1);
	p[2] = (uint8_t)seq, p[3] = (uint8_t)(seq >> 8);
	return (size_t)size;
}

static int is_packet(const uint8_t *p, int id, int size, int seq)
{
	return p[0] == id && packet_size(p) == (size_t)size &&
	       (p[2] | p[3] << 8) == seq;
}

int main(void)
{
	uint8_t in[256] = { 0 }, out[1024], *p = out + 0x1c;
	size_t n = 0x1c;

	/* the action is an old one sent again: its number is older */
	n += put(in + n, 0x15, 32, 0x201);
	n += put(in + n, 0x1a, 16, 0x1ff);
	n += put(in + n, 0x16, 8, 0x201);
	CHECK(xi_packets_process(1, in, n, out, sizeof(out)) == n + 16 + 72);
	CHECK(!g_result);
	CHECK(is_packet(p, 0x15, 32, 0x201));
	CHECK(is_packet(p + 32, 0x50, 8, 0x1ff) && p[36] == 1);
	CHECK(is_packet(p + 40, 0x50, 8, 0x1ff));
	CHECK(is_packet(p + 48, 0x1a, 16, 0x1ff));
	CHECK(is_packet(p + 64, 0x51, 72, 0x1ff) && p[68] == 2);
	CHECK(is_packet(p + 136, 0x16, 8, 0x201));

	/* no room: the packet itself still goes */
	CHECK(xi_packets_process(1, in, n, out, n) == n);
	CHECK(is_packet(p + 32, 0x1a, 16, 0x1ff));

	/* a blocked packet takes them with it */
	g_block = 1;
	CHECK(xi_packets_process(1, in, n, out, sizeof(out)) == n - 16);
	g_block = 0;

	/* only for what the game sends, and only while it is handled */
	CHECK(xi_packets_process(0, in, n, out, sizeof(out)) == n);
	CHECK(g_result == -1);
	CHECK(xi_packet_beside(0, in + 0x1c, 32) == -1);

	printf("packets_test: %s\n", g_fail ? "FAILED" : "ok");
	return g_fail;
}
