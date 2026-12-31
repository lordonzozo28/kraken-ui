/*
 * Messages between the player's games (ipc.c). Lua addons use it for
 * Windower's IPC. Mods can add channels of their own.
 *
 * Games on one computer hear each other when they share a data folder and
 * run as the same user (ipc_local.c). Where only one game can run nothing is
 * sent, and callers need no check for that.
 *
 * All calls are on the game thread. A message arrives in a later frame, in
 * the order its sender sent it.
 */
#ifndef XI_SVC_IPC_H
#define XI_SVC_IPC_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define IPC_CHANNEL_MAX 63
#define IPC_MESSAGE_MAX (1u << 20)

/*
 * from tells senders apart, for as long as they run. data is valid only
 * during the call and is not zero-terminated. The sender may be another
 * version of the client on another kind of machine, so check the size, and
 * pack numbers byte by byte instead of sending structs.
 */
typedef void (*ipc_fn)(uint64_t from, const void *data, size_t size);

/* data_dir picks the group of games that hear each other. */
void ipc_init(const char *data_dir);
/* Sends and receives. Call every frame. */
void ipc_frame(void);
void ipc_shutdown(void);

/* One handler per channel. channel must outlive it. 0, or -1 if full. */
int ipc_on(const char *channel, ipc_fn fn);

/*
 * Sends to every other game, never to this one. Returns how many it was
 * queued for. A game that has stopped reading misses the message.
 */
int ipc_send(const char *channel, const void *data, size_t size);

/* How many other games are connected. */
int ipc_peers(void);

#ifdef __cplusplus
}
#endif

#endif
