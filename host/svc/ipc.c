/*
 * Messages between games (ipc.h): the channels, and a message's bytes. The
 * links carry them (ipc_link.h).
 *
 * A message is the sender's id (u64), the channel's length (u8), the
 * channel, then the data.
 */
#include "ipc.h"

#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "../../runtime/runtime.h" /* rt_monotonic_ns */
#include "ipc_link.h"
#include "undo.h"

#define IPC_CHANNELS 16
#define LINKS_MAX 3

static const struct ipc_link *const LINKS[LINKS_MAX + 1] = {
#if PLAT_MANY_GAMES
	&ipc_local,
#endif
	NULL,
};

static struct {
	const char *name;
	ipc_fn fn;
} g_channels[IPC_CHANNELS];
static int g_nchannels;
static uint64_t g_self;
static int g_on[LINKS_MAX]; /* the links that opened */

static void undo(void *channel, void *fn)
{
	for (int i = 0; i < g_nchannels; ++i)
		if (!strcmp(g_channels[i].name, channel) &&
		    (void *)g_channels[i].fn == fn)
			g_channels[i].fn = NULL;
}

int ipc_on(const char *channel, ipc_fn fn)
{
	int i;

	for (i = 0; i < g_nchannels; ++i)
		if (!strcmp(g_channels[i].name, channel))
			break;
	if (i == IPC_CHANNELS || strlen(channel) > IPC_CHANNEL_MAX)
		return -1;
	g_channels[i].name = channel;
	g_channels[i].fn = fn;
	if (i == g_nchannels)
		g_nchannels++;
	undo_add(undo, (void *)channel, (void *)fn);
	return 0;
}

/* Tells games apart. It is not a secret. */
static uint64_t make_id(void)
{
	uint64_t x = rt_monotonic_ns() ^ (uint64_t)time(NULL) << 32 ^
		     (uint64_t)(uintptr_t)&x;

	x = (x ^ x >> 30) * 0xBF58476D1CE4E5B9ull;
	x = (x ^ x >> 27) * 0x94D049BB133111EBull;
	return x ^ x >> 31;
}

void ipc_init(const char *data_dir)
{
	uint32_t group = 2166136261u;
	const char *c;
	size_t i;

	if (g_self)
		return;
	g_self = make_id() | 1;
	for (c = data_dir ? data_dir : ""; *c; ++c)
		group = (group ^ (uint8_t)*c) * 16777619u;
	for (i = 0; LINKS[i]; ++i)
		g_on[i] = LINKS[i]->open(group);
}

void ipc_frame(void)
{
	size_t i;

	for (i = 0; LINKS[i]; ++i)
		if (g_on[i])
			LINKS[i]->frame();
}

void ipc_shutdown(void)
{
	size_t i;

	for (i = 0; LINKS[i]; ++i)
		if (g_on[i]) {
			LINKS[i]->close();
			g_on[i] = 0;
		}
}

int ipc_peers(void)
{
	size_t i;
	int n = 0;

	for (i = 0; LINKS[i]; ++i)
		if (g_on[i])
			n += LINKS[i]->peers();
	return n;
}

int ipc_send(const char *channel, const void *data, size_t size)
{
	size_t len = strlen(channel), i;
	uint8_t *msg;
	int sent = 0;

	if (len > IPC_CHANNEL_MAX || size > IPC_MESSAGE_MAX || !ipc_peers())
		return 0;
	msg = malloc(IPC_WIRE_HEAD + len + size);
	if (!msg)
		return 0;
	ipc_put32(msg, (uint32_t)g_self);
	ipc_put32(msg + 4, (uint32_t)(g_self >> 32));
	msg[8] = (uint8_t)len;
	memcpy(msg + IPC_WIRE_HEAD, channel, len);
	memcpy(msg + IPC_WIRE_HEAD + len, data, size);
	for (i = 0; LINKS[i]; ++i)
		if (g_on[i])
			sent += LINKS[i]->send(msg, IPC_WIRE_HEAD + len + size);
	free(msg);
	return sent;
}

void ipc_receive(const uint8_t *msg, size_t size)
{
	const uint8_t *name = msg + IPC_WIRE_HEAD;
	uint64_t from;
	size_t len;
	int i;

	if (size < IPC_WIRE_HEAD || size - IPC_WIRE_HEAD < msg[8])
		return;
	len = msg[8];
	from = ipc_get32(msg) | (uint64_t)ipc_get32(msg + 4) << 32;
	for (i = 0; i < g_nchannels; ++i)
		if (g_channels[i].fn && strlen(g_channels[i].name) == len &&
		    !memcmp(g_channels[i].name, name, len)) {
			g_channels[i].fn(from, name + len,
					 size - IPC_WIRE_HEAD - len);
			return;
		}
}
