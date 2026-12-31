/*
 * Inside the ipc service: how messages travel. ipc.c packs a message and
 * hands it to every link of the platform. A link carries whole messages to
 * the other games it can reach, in order, and knows nothing of what is in
 * them.
 */
#ifndef XI_SVC_IPC_LINK_H
#define XI_SVC_IPC_LINK_H

#include "../../runtime/portable/plat.h"
#include "ipc.h"

/* sender id, channel length, channel, data */
#define IPC_WIRE_HEAD 9
#define IPC_WIRE_MAX (IPC_WIRE_HEAD + IPC_CHANNEL_MAX + IPC_MESSAGE_MAX)

struct ipc_link {
	/* group: only games with the same one hear each other. 0 is failure. */
	int (*open)(uint32_t group);
	void (*frame)(void);
	/* Must not block. Returns how many games it was queued for. */
	int (*send)(const void *msg, size_t size);
	int (*peers)(void);
	void (*close)(void);
};

extern const struct ipc_link ipc_local;

/* A link calls this from its frame() with each whole message. */
void ipc_receive(const uint8_t *msg, size_t size);

/* Numbers on the wire are little-endian. The Wii is not. */
static inline void ipc_put32(uint8_t *p, uint32_t v)
{
	p[0] = (uint8_t)v;
	p[1] = (uint8_t)(v >> 8);
	p[2] = (uint8_t)(v >> 16);
	p[3] = (uint8_t)(v >> 24);
}

static inline uint32_t ipc_get32(const uint8_t *p)
{
	return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 |
	       (uint32_t)p[3] << 24;
}

#endif
