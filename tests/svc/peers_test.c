/*
 * The other games' characters (host/svc/peers.c), with a real process as
 * the other game. peers_read and the clock are this test's: it has no game to
 * read, and a silent game takes 15 s to go.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../host/svc/ipc.h"
#include "../../host/svc/life.h"
#include "../../host/svc/peers.h"
#include "proc.h"

void rt_log(const char *fmt, ...)
{
	(void)fmt;
}

static int g_fail;
static struct peer g_me;
static uint64_t g_now_ns = 1;

static const struct peer OTHER = {
	.where = PEER_IN,
	.name = "Second",
	.id = 0x89abcdef,
	.index = 0x401,
	.zone = 230,
	.x = -12.5f,
	.y = 300.25f,
	.z = -8,
	.heading = 1.5f,
	.hp = 1234,
	.hp_max = 2000,
	.mp = 70000,
	.mp_max = 70001,
	.tp = 3000,
	.hpp = 61,
	.mpp = 99,
	.job = 1,
	.job_level = 99,
	.sub = 13,
	.sub_level = 49,
	.master_level = 20,
	.status = 1,
	.target_id = 0x01000001,
	.target_index = 77,
	.target_hpp = 42,
	.target_name = "Goblin Smithy",
	.nbuffs = 3,
	.buffs = { 33, 40, 602 },
};

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "peers_test: %s\n", what);
		g_fail = 1;
	}
}

uint64_t life_now_ns(void)
{
	return g_now_ns;
}

void peers_read(struct peer *p)
{
	*p = g_me;
}

static void run(int ms)
{
	while (ms-- > 0) {
		ipc_frame();
		peers_frame();
		sleep_1ms();
		g_now_ns += 1000000;
	}
}

/* Tells this game what to do: a letter for each step of the test. */
static void on_step(uint64_t from, const void *data, size_t size)
{
	uint8_t junk[300];

	(void)from;
	switch (size ? *(const char *)data : 0) {
	case 'm': /* moves */
		g_me.x += 1;
		break;
	case 'z': /* zones: there is nothing to read meanwhile */
		memset(&g_me, 0, sizeof(g_me));
		g_me.where = PEER_ZONING;
		break;
	case 'o': /* logs out */
		memset(&g_me, 0, sizeof(g_me));
		break;
	case 'b': /* back */
		g_me = OTHER;
		break;
	case 'j': /* damaged messages */
		for (int i = 0; i < 2000; ++i) {
			size_t n = 1 + (size_t)rand() % sizeof(junk);

			for (size_t k = 0; k < n; ++k)
				junk[k] =
					(uint8_t)(k % 7 ? rand() : rand() % 11);
			ipc_send("char", junk, n);
		}
		ipc_send("junk sent", "", 0);
		break;
	case 'q':
		peers_shutdown();
		ipc_shutdown();
		_exit(0);
	default:
		break;
	}
}

static int g_junk;

static void on_junk(uint64_t from, const void *data, size_t size)
{
	(void)from, (void)data, (void)size;
	g_junk = 1;
}

static void child(const char *group)
{
	time_limit();
	g_me = OTHER;
	ipc_on("step", on_step);
	peers_init();
	ipc_init(group);
	for (;;)
		run(1000);
}

/* The other character once cond holds, or NULL after 5 s. */
static const struct peer *until(int (*cond)(const struct peer *p))
{
	for (int ms = 0; ms < 5000; ++ms) {
		const struct peer *p = peers_at(0);

		if (cond(p))
			return p;
		run(1);
	}
	return NULL;
}

static int wait_gone(void)
{
	for (int ms = 0; ms < 5000 && peers_count(); ++ms)
		run(1);
	return !peers_count();
}

static int here(const struct peer *p)
{
	return p && p->where == PEER_IN;
}

static int moved(const struct peer *p)
{
	return p && p->x == OTHER.x + 1;
}

static int zoning(const struct peer *p)
{
	return p && p->where == PEER_ZONING;
}

static int out(const struct peer *p)
{
	return p && p->where == PEER_OUT;
}

static int junk_over(const struct peer *p)
{
	(void)p;
	return g_junk;
}

static int same(const struct peer *a, const struct peer *b)
{
	struct peer x = *a, y = *b;

	x.from = y.from = x.seen_ns = y.seen_ns = 0;
	return !memcmp(&x, &y, sizeof(x));
}

int main(int argc, char **argv)
{
	const struct peer *p;
	char group[64];
	proc_t other;

	if (argc > 2)
		child(argv[1]);
	time_limit();
	snprintf(group, sizeof(group), "peers_test-%d", (int)getpid());
	ipc_on("junk sent", on_junk);
	peers_init();
	ipc_init(group);
	run(5);
	need(!peers_count() && !peers_find("Second"), "a peer from nowhere");

	other = spawn(argv[0], group, "1");
	p = until(here);
	need(p && same(p, &OTHER), "the other character came changed");
	need(p && peers_find("sECOND") == p && peers_from(p->from) == p &&
		     !peers_find("Sec") && !peers_find("Seconds") &&
		     !peers_find(""),
	     "find");

	ipc_send("step", "m", 1);
	need(until(moved) != NULL, "a move did not come");

	ipc_send("step", "z", 1);
	p = until(zoning);
	need(p && p->zone == OTHER.zone && !strcmp(p->name, OTHER.name),
	     "zoning forgot the character");
	ipc_send("step", "o", 1);
	p = until(out);
	need(p && !p->name[0], "logged out");
	ipc_send("step", "b", 1);
	need(until(here) != NULL, "back in the world");

	ipc_send("step", "j", 1);
	need(until(junk_over) != NULL, "damaged messages");
	ipc_send("step", "m", 1);
	p = until(moved);
	need(p && peers_count() == 1 && p->nbuffs == OTHER.nbuffs,
	     "well again after damaged messages");

	g_now_ns += 16000000000ull;
	peers_frame();
	need(!peers_count(), "a silent game is still there");
	need(until(here) != NULL, "a silent game did not come back");

	ipc_send("step", "q", 1);
	need(wait_gone(), "a game that quit is still there");
	need(!exit_code(other), "the other game's exit");

	other = spawn(argv[0], group, "1");
	need(until(here) != NULL, "a second start");
	end(other);
	need(wait_gone(), "a killed game is still there");

	ipc_shutdown();
	if (!g_fail)
		printf("peers_test: ok\n");
	return g_fail;
}
