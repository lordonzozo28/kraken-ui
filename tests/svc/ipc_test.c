/*
 * Messages between games (host/svc/ipc.c), with real processes. Each test
 * has a group name of its own, so a running game never hears it.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../host/svc/ipc.h"
#include "proc.h"

void rt_log(const char *fmt, ...)
{
	(void)fmt;
}

#define BURST 20000
#define BIG IPC_MESSAGE_MAX

static int g_fail;
static int g_got, g_order_bad, g_big_ok;
static uint64_t g_from;

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "ipc_test: %s\n", what);
		g_fail = 1;
	}
}

/* Replies with the same bytes. */
static void on_ask(uint64_t from, const void *data, size_t size)
{
	(void)from;
	ipc_send("reply", data, size);
}

static void on_quit(uint64_t from, const void *data, size_t size)
{
	(void)from, (void)data, (void)size;
	ipc_shutdown();
	_exit(0);
}

static void on_reply(uint64_t from, const void *data, size_t size)
{
	int n;

	g_from = from;
	if (size == BIG) {
		const char *p = data;

		g_big_ok = p[0] == 'x' && p[BIG - 1] == 'x';
		return;
	}
	if (size != sizeof(n))
		return;
	memcpy(&n, data, sizeof(n));
	if (n != g_got)
		g_order_bad = 1;
	g_got++;
}

/* The other game: this program again, as "ipc_test <group> <reads>". */
static void child(const char *group, int reads)
{
	time_limit();
	ipc_on("ask", on_ask);
	ipc_on("quit", on_quit);
	ipc_init(group);
	for (;;) {
		if (reads)
			ipc_frame();
		sleep_1ms();
	}
}

static int wait_for(const int *v, int want, int ms)
{
	while (*v != want && ms--) {
		ipc_frame();
		sleep_1ms();
	}
	return *v == want;
}

static int wait_peers(int want)
{
	int ms = 5000;

	while (ipc_peers() != want && ms--) {
		ipc_frame();
		sleep_1ms();
	}
	return ipc_peers() == want;
}

int main(int argc, char **argv)
{
	char group[64], other[72];
	proc_t a, b;
	int i;
	char *big;

	if (argc == 3)
		child(argv[1], atoi(argv[2]));
	time_limit();
	big = malloc(BIG);
	snprintf(group, sizeof(group), "ipc_test-%d", (int)getpid());
	snprintf(other, sizeof(other), "%s-other", group);
	ipc_on("reply", on_reply);

	a = spawn(argv[0], group, "1");
	b = spawn(argv[0], other, "1");
	ipc_init(group);
	need(wait_peers(1), "did not find the one game in its group");

	for (i = 0; i < BURST; ++i)
		if (!ipc_send("ask", &i, sizeof(i)))
			break;
	need(i == BURST, "a message was not queued");
	need(wait_for(&g_got, BURST, 10000), "replies were lost");
	need(!g_order_bad, "replies came out of order");
	need(g_from != 0, "no sender");

	memset(big, 'x', BIG);
	need(ipc_send("ask", big, BIG) == 1, "the big message was refused");
	need(wait_for(&g_big_ok, 1, 5000), "the big message was lost");
	need(!ipc_send("ask", big, (size_t)BIG + 1), "too big was accepted");

	end(a);
	need(wait_peers(0), "still connected to a killed game");
	end(b);

	/* a game that never reads must not block or fill the memory */
	a = spawn(argv[0], group, "0");
	need(wait_peers(1), "did not find a new game");
	for (i = 0; i < 64 && ipc_send("ask", big, BIG); ++i)
		ipc_frame();
	need(i < 64, "the queue has no limit");
	end(a);
	need(wait_peers(0), "still connected to a stuck game");

	a = spawn(argv[0], group, "1");
	need(wait_peers(1), "did not find the last game");
	ipc_send("quit", "", 0);
	ipc_shutdown();
	need(!exit_code(a), "a message sent at exit was lost");
	free(big);
	puts(g_fail ? "ipc_test: FAIL" : "ipc_test: ok");
	return g_fail;
}
