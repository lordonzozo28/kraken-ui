/* This game's own character, for the other games (peers.h). */
#include <string.h>

#include "game.h"
#include "peers.h"

/* partymember_t */
#define P_NAME 0x06
#define P_ID 0x18
#define P_HP 0x24
#define P_MP 0x28
#define P_TP 0x2c
#define P_HPP 0x30 /* u8 */
#define P_MPP 0x31 /* u8 */
#define P_ZONE 0x32 /* u16 */
#define P_MASTER 0x71 /* u8 */
/* player_t */
#define Y_HP_MAX 0x00
#define Y_MP_MAX 0x04
#define Y_JOBS 0x08 /* u8: job, level, sub job, level */
#define Y_BUFFS 0x3f8 /* u16 each */
/* entity_t */
#define E_POS 0x04 /* x, height, y */
#define E_ID 0x78
#define E_NAME 0x7c
#define E_HEADING 0xe4
#define E_HPP 0xec /* u8 */
#define E_STATUS 0x170
/* target_t: two entries, the subtarget cursor's first while it is up */
#define T_ENTRY 0x28
#define T_ACTIVE 0x20 /* u8 */
#define T_SUBTARGET 0x52 /* u8 */

#define NO_BUFF 255

static uint32_t rd32(uint32_t base, uint32_t ofs)
{
	return base ? xi_game_rd32(base + ofs) : 0;
}

static uint8_t rd8(uint32_t base, uint32_t ofs)
{
	return base ? xi_game_rd8(base + ofs) : 0;
}

static float rdf(uint32_t a)
{
	float f = 0;

	xi_game_rd(a, &f, sizeof(f));
	return f;
}

static void read_place(struct peer *p, uint32_t ent)
{
	p->x = rdf(ent + E_POS);
	p->z = rdf(ent + E_POS + 4);
	p->y = rdf(ent + E_POS + 8);
	p->heading = rdf(ent + E_HEADING);
	p->status = (uint8_t)rd32(ent, E_STATUS);
}

/* The target behind a subtarget cursor, as the player sees it. */
static void read_target(struct peer *p)
{
	uint32_t t = xi_game_target(), ent;

	if (rd8(t, T_SUBTARGET))
		t += T_ENTRY;
	if (!rd8(t, T_ACTIVE))
		return;
	p->target_index = (uint16_t)rd32(t, 0);
	ent = xi_game_entity(p->target_index);
	if (!ent)
		return;
	p->target_id = rd32(ent, E_ID);
	p->target_hpp = rd8(ent, E_HPP);
	xi_game_rd(ent + E_NAME, p->target_name, sizeof(p->target_name) - 1);
}

static void read_buffs(struct peer *p, uint32_t player)
{
	uint16_t icons[PEER_BUFFS];
	int i;

	if (!player || !xi_game_rd(player + Y_BUFFS, icons, sizeof(icons)))
		return;
	for (i = 0; i < PEER_BUFFS; ++i)
		if (icons[i] != NO_BUFF && icons[i] != 0xffff)
			p->buffs[p->nbuffs++] = icons[i];
}

void peers_read(struct peer *p)
{
	uint32_t member = xi_game_party_member(0), player = xi_game_player();
	int32_t index = xi_game_player_index();

	p->where = xi_game_login_status();
	if (p->where != PEER_IN || !member)
		return;
	xi_game_rd(member + P_NAME, p->name, sizeof(p->name) - 1);
	p->id = rd32(member, P_ID);
	p->index = (uint16_t)index;
	p->zone = xi_game_rd16(member + P_ZONE);
	p->hp = rd32(member, P_HP);
	p->mp = rd32(member, P_MP);
	p->tp = rd32(member, P_TP);
	p->hpp = rd8(member, P_HPP);
	p->mpp = rd8(member, P_MPP);
	p->hp_max = rd32(player, Y_HP_MAX);
	p->mp_max = rd32(player, Y_MP_MAX);
	p->job = rd8(player, Y_JOBS);
	p->job_level = rd8(player, Y_JOBS + 1);
	p->sub = rd8(player, Y_JOBS + 2);
	p->sub_level = rd8(player, Y_JOBS + 3);
	p->master_level = rd8(member, P_MASTER);
	read_place(p, xi_game_entity((uint32_t)index));
	read_target(p);
	read_buffs(p, player);
}
