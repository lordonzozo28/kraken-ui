/*
 * The characters in the player's other games (peers.c). Each game tells the
 * others about its own character over ipc.h: at once when something changes,
 * at most 20 times a second, and once a second when nothing does.
 *
 * Mods use this header. Lua addons use xi.game.peers(). With no other game
 * there are no peers, and callers need no check for that.
 *
 * All calls are on the game thread.
 */
#ifndef XI_SVC_PEERS_H
#define XI_SVC_PEERS_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PEERS_MAX 17 /* an alliance, less this game */
#define PEER_BUFFS 32

enum peer_where {
	PEER_OUT, /* not in the world: the title, the lobby */
	PEER_ZONING, /* between two zones */
	PEER_IN,
};

/* A character. Text is as the game stores it (res_utf8). */
struct peer {
	uint64_t from; /* the game, as ipc.h tells senders apart */
	uint64_t seen_ns; /* when it was last heard */
	int where; /* enum peer_where */
	char name[17];
	uint32_t id; /* server id */
	uint16_t index; /* target index in its zone */
	uint16_t zone;
	float x, y, z, heading; /* the ground is x and y */
	uint32_t hp, hp_max, mp, mp_max, tp;
	uint8_t hpp, mpp; /* percent */
	uint8_t job, job_level, sub, sub_level, master_level;
	uint8_t status; /* entity status: 0 idle, 1 engaged, 2 or 3 dead */
	uint32_t target_id; /* 0: no target */
	uint16_t target_index;
	uint8_t target_hpp;
	char target_name[25];
	int nbuffs;
	uint16_t buffs[PEER_BUFFS]; /* status icon ids */
};

void peers_init(void);
void peers_frame(void);
/* Tells the others that this game is gone. */
void peers_shutdown(void);

/* The other games' characters, in the order they were first heard. */
int peers_count(void);
const struct peer *peers_at(int i);
/* By name, whatever its case. A character in the world comes first. */
const struct peer *peers_find(const char *name);
const struct peer *peers_from(uint64_t from);
/* This game's own, as the others get it. */
const struct peer *peers_self(void);

/* Reads this game's character (peers_game.c). p is zeroed. */
void peers_read(struct peer *p);

#ifdef __cplusplus
}
#endif

#endif
