/* Reading the game for the gear rules (gearstate.h). */
#include <math.h>
#include <string.h>

#include <SDL3/SDL.h>

#include "gearstate.h"
#include "mods.h"
#include "../svc/game.h"
#include "../svc/packets.h"
#include "../svc/res.h"

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

enum {
	/* player_t */
	PL_MP_MAX = 0x4,
	PL_MAIN_JOB = 0x8,
	PL_MAIN_LEVEL = 0x9,
	PL_SUB_JOB = 0xa,
	PL_SUB_LEVEL = 0xb,
	PL_SU_LEVEL = 0x4e,
	PL_LOADED = 0x1ec, /* bit 0x10: the timers are valid */
	PL_ICONS = 0x2cc, /* i16[32], with the timers below */
	PL_TIMERS = 0x30c, /* u32[32], 1/60 s on the game clock */
	PL_BUFFS = 0x3f8, /* i16[32] */
	NO_TIMER = 0x7fffffff,
	STATUSES = 1024,
	/* partystatusicons_t: rows that start with a server id */
	SI_SIZE = 0x30,
	SI_ROWS = 5,
	NO_ICON = 0xff,
	/* partymember_t */
	PM_SERVER_ID = 0x18,
	PM_INDEX = 0x1c,
	PM_HP = 0x24,
	PM_MP = 0x28,
	PM_TP = 0x2c,
	PM_HPP = 0x30,
	PM_MPP = 0x31,
	PM_ZONE = 0x32,
	PM_ACTIVE = 0x7a,
	PARTY_ROWS = 6,
	ALLIANCE_ROWS = 18,
	/* entity_t */
	ENT_NAME = 0x7c,
	ENT_DISTANCE = 0xd8, /* squared */
	ENT_HPP = 0xec,
	ENT_RACE = 0xef,
	ENT_STATUS = 0x170,
	ENT_SPAWN_FLAGS = 0x1d0,
	SPAWN_PC = 0x01,
	SPAWN_MONSTER = 0x10,
	STATUS_IDLE = 0,
	STATUS_FIGHTING = 1,
	STATUS_RESTING = 33,
	/* target_t: two entries. The second holds the target during a pick. */
	TGT_ENTRY = 40,
	TGT_SAVED = 0x52,
	TGT_PICKING = 0xc4,
	INV_EQUIPMENT = 0x101ec, /* 8 bytes per slot: +4 index, +5 bag */
	/* item_t */
	ITEM_FLAGS = 0x8,
	ITEM_EXTRA = 0x10,
	ITEM_WORN = 5, /* other flags: in your bazaar, a linkshell in use */
	/* who an action may be used on, in ResSpell and ResAbility */
	ON_SELF = 0x01,
	ON_ENEMY = 0x20,
	/* packets */
	IN_ZONE = 0x0a,
	IN_WEATHER = 0x57,
	IN_STATUS = 0x37,
	STATUS_INDI = 0x58, /* INDI_ bits */
	INDI_ELEMENT = 0x07,
	INDI_ENEMY = 0x08,
	INDI_ON = 0x40,
	IN_JOB = 0x44,
	JOB_ID = 4,
	JOB_PARTS = 8, /* head, frame, attachments */
	JOB_PUP = 18,
	OUT_POSITION = 0x15,
	WEATHERS = 20,
	DAY_SECONDS = 3456, /* a Vana'diel day in the clock's seconds */
	MOON_DAYS = 84,
	/* The clock starts in the year 886. The moon counts from year 0. */
	FIRST_DAY = 886 * 360,
};

static const uint8_t BAGS[] = { 8, 10, 11, 12, 13, 14, 15, 16, 0 };

/* The game's weathers from 4 on, in pairs of one and two of an element. */
static const uint8_t WEATHER[] = {
	GEAR_FIRE, GEAR_WATER,	 GEAR_EARTH, GEAR_WIND,
	GEAR_ICE,  GEAR_THUNDER, GEAR_LIGHT, GEAR_DARK,
};
static const uint8_t DAY[] = {
	GEAR_FIRE, GEAR_EARTH,	 GEAR_WATER, GEAR_WIND,
	GEAR_ICE,  GEAR_THUNDER, GEAR_LIGHT, GEAR_DARK,
};
/* The Scholar storms, 178-185 and 589-596, which act as weather. */
static const uint8_t STORM[] = {
	GEAR_FIRE,    GEAR_ICE,	  GEAR_WIND,  GEAR_EARTH,
	GEAR_THUNDER, GEAR_WATER, GEAR_LIGHT, GEAR_DARK,
};

static struct {
	int weather; /* the game's number + 1, 0 when unknown */
	int placed, moving;
	uint8_t place[12];
	int indi; /* INDI_ bits, or -1 when unknown */
	int has_parts;
	uint8_t part[2 + GEAR_ATTACHMENTS];
} S = { .indi = -1 };

void gear_state_in(uint32_t id, const uint8_t *p, size_t n)
{
	if (id == IN_STATUS && n > STATUS_INDI)
		S.indi = p[STATUS_INDI];
	if (id == IN_JOB && n >= JOB_PARTS + sizeof(S.part) &&
	    p[JOB_ID] == JOB_PUP) {
		S.has_parts = 1;
		memcpy(S.part, p + JOB_PARTS, sizeof(S.part));
	}
	if (id == IN_ZONE && n >= 0x6a)
		S.weather = (p[0x68] | p[0x69] << 8) + 1;
	else if (id == IN_WEATHER && n >= 9)
		S.weather = p[8] + 1;
	else
		return;
	if (S.weather > WEATHERS)
		S.weather = 0;
}

void gear_state_out(uint32_t id, const uint8_t *p, size_t n)
{
	if (id != OUT_POSITION || n < 4 + sizeof(S.place))
		return;
	S.moving = S.placed && memcmp(S.place, p + 4, sizeof(S.place));
	S.placed = 1;
	memcpy(S.place, p + 4, sizeof(S.place));
}

/* The last weather the game was told, for a mod turned on since. */
static void find_weather(void)
{
	uint8_t zone[0x200], weather[0x200];
	uint64_t zone_when = 0, weather_when = 0;
	size_t z = xi_packet_last(0, IN_ZONE, zone, sizeof(zone), &zone_when);
	size_t w = xi_packet_last(0, IN_WEATHER, weather, sizeof(weather),
				  &weather_when);

	if (w && (!z || weather_when >= zone_when))
		gear_state_in(IN_WEATHER, weather, w);
	else if (z)
		gear_state_in(IN_ZONE, zone, z);
}

/* The last packet of an id, for a mod turned on since. */
static void find_packet(uint16_t id)
{
	uint8_t p[0x200];
	size_t n = xi_packet_last(0, id, p, sizeof(p), NULL);

	if (n)
		gear_state_in(id, p, n);
}

int gear_status_like(int id)
{
	static uint16_t first[STATUSES];
	static int read;

	if (id <= 0 || id >= STATUSES)
		return id;
	for (int i = 1; !read && i < STATUSES; ++i) {
		const char *t =
			res_string("buffs.names", (uint32_t)i, RES_LANG_EN);
		int k = i;

		if (t && t[0] && t[0] != '.')
			k = res_string_find("buffs.names", t, RES_LANG_EN);
		first[i] = (uint16_t)(k > 0 && k < i ? k : i);
	}
	read = 1;
	return first[id];
}

static uint32_t own_entity(void)
{
	int32_t i = xi_game_player_index();

	return i > 0 ? xi_game_entity((uint32_t)i) : 0;
}

int gear_state_base(void)
{
	uint32_t e = own_entity();

	if (!e || !xi_game_inventory() || !xi_game_player())
		return -1;
	switch (xi_game_rd32(e + ENT_STATUS)) {
	case STATUS_IDLE:
		return GEAR_IDLE;
	case STATUS_FIGHTING:
		return GEAR_FIGHTING;
	case STATUS_RESTING:
		return GEAR_RESTING;
	default:
		return -1;
	}
}

static int distance(uint32_t e)
{
	float d;

	if (!xi_game_rd(e + ENT_DISTANCE, &d, sizeof(d)) || !(d >= 0) ||
	    d > 1e6f)
		return -1;
	return (int)(sqrtf(d) * 10);
}

static void read_name(char out[25], uint32_t e)
{
	if (!xi_game_rd(e + ENT_NAME, out, 24))
		out[0] = 0;
	out[24] = 0;
}

/* Seconds left of the status in a place of the buff window, or -1. */
static int32_t buff_left(uint32_t pl, uint32_t i, int id, double now)
{
	uint32_t t = xi_game_rd32(pl + PL_TIMERS + 4 * i);
	int32_t left;

	if (now < 0 || !(xi_game_rd8(pl + PL_LOADED) & 0x10) ||
	    xi_game_rd16(pl + PL_ICONS + 2 * i) != id)
		return -1;
	if (t == NO_TIMER)
		return GEAR_NO_END;
	/* both clocks have wrapped, their difference has not */
	left = (int32_t)(t - (uint32_t)(uint64_t)(now * 60));
	return left > 0 ? (left + 59) / 60 : 0;
}

static void read_buffs(struct gear_state *s, uint32_t pl)
{
	double now = xi_game_vana_seconds();

	for (uint32_t i = 0; i < GEAR_BUFFS; ++i) {
		int id = (int16_t)xi_game_rd16(pl + PL_BUFFS + 2 * i);

		if (id <= 0 || id == NO_ICON)
			continue;
		s->buff[s->buffs] = (uint16_t)id;
		s->buff_like[s->buffs] = (uint16_t)gear_status_like(id);
		s->buff_left[s->buffs++] = buff_left(pl, i, id, now);
	}
	if (S.indi < 0)
		find_packet(IN_STATUS);
	if (S.indi < 0)
		return;
	gear_know(s, GEAR_K_INDI, (S.indi & INDI_ON) != 0);
	if (S.indi & INDI_ON) {
		gear_know(s, GEAR_K_INDI_ELEMENT, S.indi & INDI_ELEMENT);
		gear_know(s, GEAR_K_INDI_ENEMY, (S.indi & INDI_ENEMY) != 0);
	}
}

static void read_automaton(struct gear_state *s, uint32_t pl)
{
	if (xi_game_rd8(pl + PL_MAIN_JOB) != JOB_PUP &&
	    xi_game_rd8(pl + PL_SUB_JOB) != JOB_PUP)
		return;
	if (!S.has_parts)
		find_packet(IN_JOB);
	if (!S.has_parts)
		return;
	/* a frame's number counts from the first head */
	gear_know(s, GEAR_K_AUTO_HEAD, GEAR_HEADS + S.part[0]);
	gear_know(s, GEAR_K_AUTO_FRAME, GEAR_HEADS + S.part[1]);
	gear_know(s, GEAR_K_AUTO_PART, 1);
	for (int i = 0; i < GEAR_ATTACHMENTS; ++i)
		if (S.part[2 + i])
			s->attachment[s->attachments++] =
				(uint16_t)(GEAR_PARTS + S.part[2 + i]);
}

static void read_you(struct gear_state *s)
{
	uint32_t pl = xi_game_player(), me = xi_game_party_member(0);
	int level = mods_equip_level();

	if (me) {
		gear_know(s, GEAR_K_HP, (int32_t)xi_game_rd32(me + PM_HP));
		gear_know(s, GEAR_K_HPP, xi_game_rd8(me + PM_HPP));
		gear_know(s, GEAR_K_MP, (int32_t)xi_game_rd32(me + PM_MP));
		gear_know(s, GEAR_K_MPP, xi_game_rd8(me + PM_MPP));
		gear_know(s, GEAR_K_TP, (int32_t)xi_game_rd32(me + PM_TP));
		gear_know(s, GEAR_K_AREA, xi_game_rd16(me + PM_ZONE));
	}
	if (S.placed)
		gear_know(s, GEAR_K_MOVING, S.moving);
	if (!pl)
		return;
	s->max_mp = (int32_t)xi_game_rd32(pl + PL_MP_MAX);
	if (level <= 0)
		level = xi_game_rd8(pl + PL_MAIN_LEVEL);
	gear_know(s, GEAR_K_LEVEL, level);
	gear_know(s, GEAR_K_SUB_JOB, xi_game_rd8(pl + PL_SUB_JOB));
	gear_know(s, GEAR_K_SUB_LEVEL, xi_game_rd8(pl + PL_SUB_LEVEL));
	read_buffs(s, pl);
	read_automaton(s, pl);
}

static int is_town(int zone)
{
	/* Past and present cities, outposts of the south, and Adoulin. */
	static const uint16_t TOWNS[] = {
		26,  48,  50,  53,  80,	 87,  94,  230, 231, 232, 233,
		234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244,
		245, 246, 247, 248, 249, 250, 252, 256, 257, 280, 284,
	};

	for (size_t i = 0; i < ARRAY_SIZE(TOWNS); ++i)
		if (TOWNS[i] == zone)
			return 1;
	return 0;
}

static enum gear_moon moon_phase(int day)
{
	/* the day each phase ends, counted from the full moon's second */
	static const struct {
		uint8_t end, phase;
	} P[] = {
		{ 3, GEAR_FULL_MOON },	    { 17, GEAR_WANING_GIBBOUS },
		{ 25, GEAR_LAST_QUARTER },  { 38, GEAR_WANING_CRESCENT },
		{ 45, GEAR_NEW_MOON },	    { 58, GEAR_WAXING_CRESCENT },
		{ 66, GEAR_FIRST_QUARTER }, { 80, GEAR_WAXING_GIBBOUS },
	};

	for (size_t i = 0; i < ARRAY_SIZE(P); ++i)
		if (day < P[i].end)
			return P[i].phase;
	return GEAR_FULL_MOON;
}

static void read_world(struct gear_state *s)
{
	double t = xi_game_vana_seconds();
	int weather;

	if (s->known >> GEAR_K_AREA & 1)
		gear_know(s, GEAR_K_TOWN, is_town(s->value[GEAR_K_AREA]));
	if (t >= 0) {
		int64_t day = (int64_t)(t / DAY_SECONDS);
		int moon = (int)((day + FIRST_DAY + 26) % MOON_DAYS);
		int from_new = moon > 42 ? moon - 42 : 42 - moon;

		gear_know(s, GEAR_K_DAY, DAY[day % 8]);
		gear_know(s, GEAR_K_CLOCK,
			  (int)(fmod(t, DAY_SECONDS) * 1440 / DAY_SECONDS));
		gear_know(s, GEAR_K_MOON, moon_phase(moon));
		gear_know(s, GEAR_K_MOON_PERCENT, (from_new * 100 + 21) / 42);
	}
	if (!S.weather)
		find_weather();
	weather = S.weather - 1;
	if (weather >= 0) {
		gear_know(s, GEAR_K_WEATHER,
			  weather < 4 ? GEAR_CLEAR : WEATHER[weather / 2 - 2]);
		gear_know(s, GEAR_K_DOUBLE_WEATHER, weather > 4 && weather & 1);
	}
	for (int i = 0; i < s->buffs; ++i) {
		int one = s->buff[i] - 178, two = s->buff[i] - 589;

		if (one >= 0 && one < 8) {
			gear_know(s, GEAR_K_WEATHER, STORM[one]);
			gear_know(s, GEAR_K_DOUBLE_WEATHER, 0);
		} else if (two >= 0 && two < 8) {
			gear_know(s, GEAR_K_WEATHER, STORM[two]);
			gear_know(s, GEAR_K_DOUBLE_WEATHER, 1);
		}
	}
}

/* The party row of an entity, or -1. */
static int party_row(uint32_t index)
{
	for (uint32_t i = 0; index && i < ALLIANCE_ROWS; ++i) {
		uint32_t m = xi_game_party_member(i);

		if (m && xi_game_rd8(m + PM_ACTIVE) &&
		    xi_game_rd32(m + PM_INDEX) == index)
			return (int)i;
	}
	return -1;
}

/*
 * A party member's statuses, or -1 when the game was not told: a trust, or
 * someone in another area.
 */
static int member_buffs(uint32_t row, uint16_t out[GEAR_BUFFS])
{
	uint32_t m = xi_game_party_member(row), t = xi_game_party_icons();
	uint32_t me = xi_game_party_member(0), e = 0;
	uint32_t id = m ? xi_game_rd32(m + PM_SERVER_ID) : 0;
	int16_t icons[GEAR_BUFFS];
	int n = 0;

	if (!t || !id || !me || !xi_game_rd8(m + PM_ACTIVE) ||
	    xi_game_rd16(m + PM_ZONE) != xi_game_rd16(me + PM_ZONE))
		return -1;
	while (e < SI_ROWS && xi_game_rd32(t + e * SI_SIZE) != id)
		++e;
	if (e == SI_ROWS || !xi_game_party_member_icons(e, icons))
		return -1;
	for (int i = 0; i < GEAR_BUFFS; ++i)
		if (icons[i] > 0 && icons[i] != NO_ICON)
			out[n++] = (uint16_t)icons[i];
	return n;
}

static void read_party_buffs(struct gear_state *s)
{
	for (uint32_t row = 1; row < PARTY_ROWS; ++row) {
		int n = member_buffs(row, s->party_buff + s->party_buffs);

		if (n < 0)
			continue;
		gear_know(s, GEAR_K_PARTY_BUFF, 1);
		s->party_buffs += n;
	}
}

static void read_party(struct gear_state *s)
{
	int size = 0, alliance = 0;

	for (uint32_t i = 0; i < ALLIANCE_ROWS; ++i) {
		uint32_t m = xi_game_party_member(i);

		if (!m || !xi_game_rd8(m + PM_ACTIVE))
			continue;
		if (i < PARTY_ROWS)
			++size;
		else
			alliance = 1;
	}
	if (!size)
		return;
	gear_know(s, GEAR_K_PARTY, size > 1);
	gear_know(s, GEAR_K_PARTY_SIZE, size);
	gear_know(s, GEAR_K_ALLIANCE, alliance);
	read_party_buffs(s);
}

static uint32_t current_target(void)
{
	uint32_t t = xi_game_target();

	if (!t)
		return 0;
	if (!xi_game_rd32(t + TGT_PICKING))
		return xi_game_rd32(t);
	return xi_game_rd8(t + TGT_SAVED) ? xi_game_rd32(t + TGT_ENTRY) : 0;
}

static void read_target_buffs(struct gear_state *s, int row)
{
	int n = s->buffs;

	s->known &= ~(1ull << GEAR_K_TARGET_BUFF);
	if (row > 0 && row < PARTY_ROWS)
		n = member_buffs((uint32_t)row, s->target_buff);
	else if (row == 0)
		memcpy(s->target_buff, s->buff, sizeof(s->buff));
	else
		return;
	s->target_buffs = n > 0 ? n : 0;
	if (n >= 0)
		gear_know(s, GEAR_K_TARGET_BUFF, 1);
}

static void read_target(struct gear_state *s, uint32_t index)
{
	uint32_t e = index ? xi_game_entity(index) : 0, flags;
	int row, d, bits;

	if (!e)
		return;
	flags = xi_game_rd32(e + ENT_SPAWN_FLAGS);
	row = party_row(index);
	bits = flags & SPAWN_PC	     ? 1 << GEAR_T_PLAYER :
	       flags & SPAWN_MONSTER ? 1 << GEAR_T_ENEMY :
				       1 << GEAR_T_NPC;
	if ((int32_t)index == xi_game_player_index())
		bits |= 1 << GEAR_T_SELF;
	if (row >= 0 && row < PARTY_ROWS)
		bits |= 1 << GEAR_T_PARTY;
	else if (row >= 0)
		bits |= 1 << GEAR_T_ALLIANCE;
	gear_know(s, GEAR_K_TARGET, bits);
	read_target_buffs(s, row);
	gear_know(s, GEAR_K_TARGET_HPP, xi_game_rd8(e + ENT_HPP));
	d = distance(e);
	if (d >= 0)
		gear_know(s, GEAR_K_TARGET_DISTANCE, d);
	read_name(s->target_name, e);
}

static void read_action(struct gear_state *s, const struct gear_doing *a)
{
	const ResAbility *ab = NULL;
	const ResSpell *sp;

	gear_know(s, GEAR_K_ACTION, gear_action(a->kind, a->id));
	switch (a->kind) {
	case GEAR_ACT_SPELL:
		sp = res_spell(a->id);
		if (!sp)
			return;
		gear_know(s, GEAR_K_SKILL, sp->skill);
		gear_know(s, GEAR_K_MAGIC_TYPE, sp->type);
		gear_know(s, GEAR_K_MP_COST, sp->mp_cost);
		if (sp->element <= GEAR_DARK)
			gear_know(s, GEAR_K_ELEMENT, sp->element);
		return;
	case GEAR_ACT_WEAPON_SKILL:
		ab = res_ability(a->id);
		break;
	case GEAR_ACT_ABILITY:
		ab = res_ability(0x200u + a->id);
		break;
	default:
		break;
	}
	if (!ab)
		return;
	gear_know(s, GEAR_K_ABILITY_TYPE, ab->type);
	if (ab->mp_cost && ab->mp_cost != 0xffff)
		gear_know(s, GEAR_K_MP_COST, ab->mp_cost);
	if (ab->element <= GEAR_DARK)
		gear_know(s, GEAR_K_ELEMENT, ab->element);
}

static void read_pet_action(struct gear_state *s, const struct gear_doing *a)
{
	gear_know(s, GEAR_K_PET_ACTION, gear_action(a->kind, a->id));
	if (a->kind == GEAR_ACT_ABILITY) {
		const ResAbility *ab = res_ability(0x200u + a->id);

		if (ab)
			gear_know(s, GEAR_K_PET_ABILITY_TYPE, ab->type);
	} else if (a->kind == GEAR_ACT_SPELL) {
		const ResSpell *sp = res_spell(a->id);

		if (sp)
			gear_know(s, GEAR_K_PET_SKILL, sp->skill);
	}
}

static void read_pet(struct gear_state *s, const struct gear_doing *a)
{
	uint32_t tp = 0, index = 0, e = 0;
	int d;

	if (xi_game_pet(NULL, &tp, &index))
		e = xi_game_entity(index);
	if (e && !xi_game_rd8(e + ENT_HPP))
		e = 0;
	gear_know(s, GEAR_K_PET, e != 0);
	if (!e)
		return;
	read_name(s->pet_name, e);
	gear_know(s, GEAR_K_PET_HPP, xi_game_rd8(e + ENT_HPP));
	gear_know(s, GEAR_K_PET_TP, (int32_t)tp);
	gear_know(s, GEAR_K_PET_FIGHTING,
		  xi_game_rd32(e + ENT_STATUS) == STATUS_FIGHTING);
	d = distance(e);
	if (d >= 0)
		gear_know(s, GEAR_K_PET_DISTANCE, d);
	if (a->on)
		read_pet_action(s, a);
}

void gear_state_read(struct gear_state *s, int moment, int base,
		     const struct gear_doing *you, const struct gear_doing *pet,
		     const struct gear_place worn[GEAR_SLOTS])
{
	memset(s, 0, sizeof(*s));
	s->moment = (uint8_t)moment;
	s->base = (uint8_t)base;
	s->blocked = (uint16_t)mods_equip_block();
	read_you(s);
	read_world(s);
	read_party(s);
	read_target(s, you->on ? you->target : current_target());
	if (you->on)
		read_action(s, you);
	read_pet(s, pet);
	for (int i = 0; i < GEAR_SLOTS; ++i)
		s->worn[i] = gear_state_item_id(worn[i].bag, worn[i].index);
}

/* Whether an action is for enemies and not for yourself. */
static int for_enemies(const struct gear_doing *a)
{
	const ResAbility *ab;
	const ResSpell *sp;
	int targets = 0;

	switch (a->kind) {
	case GEAR_ACT_SPELL:
		sp = res_spell(a->id);
		targets = sp ? sp->targets : 0;
		break;
	case GEAR_ACT_ABILITY:
		ab = res_ability(0x200u + a->id);
		targets = ab ? ab->targets : 0;
		break;
	case GEAR_ACT_WEAPON_SKILL:
	case GEAR_ACT_SHOT:
		return 1;
	default:
		return 0;
	}
	return (targets & (ON_SELF | ON_ENEMY)) == ON_ENEMY;
}

static void suppose_target(struct gear_state *s, int enemy)
{
	int bits = s->known >> GEAR_K_TARGET & 1 ? s->value[GEAR_K_TARGET] : 0;

	if (bits && (bits >> GEAR_T_ENEMY & 1) == enemy)
		return;
	s->known &=
		~(1ull << GEAR_K_TARGET_DISTANCE | 1ull << GEAR_K_TARGET_BUFF);
	s->target_name[0] = 0;
	if (enemy) {
		gear_know(s, GEAR_K_TARGET, 1 << GEAR_T_ENEMY);
		gear_know(s, GEAR_K_TARGET_HPP, 100);
	} else {
		read_target(s, (uint32_t)xi_game_player_index());
	}
}

void gear_state_suppose(struct gear_state *s, int moment, int base,
			const struct gear_doing *a)
{
	static const struct gear_doing NOTHING;
	struct gear_place worn[GEAR_SLOTS];
	int pet = moment == GEAR_PET_ACTS;
	struct gear_doing you = pet ? NOTHING : *a;

	gear_state_worn(worn);
	you.target = current_target();
	gear_state_read(s, moment, base, &you, &NOTHING, worn);
	if (pet) {
		gear_know(s, GEAR_K_PET, 1);
		if (a->on)
			read_pet_action(s, a);
	} else if (a->on) {
		suppose_target(s, for_enemies(a));
	} else if (base == GEAR_FIGHTING) {
		suppose_target(s, 1);
	}
}

uint16_t gear_state_item_id(int bag, int index)
{
	uint32_t it =
		index ? xi_game_container_item((uint32_t)bag, (uint32_t)index) :
			0;

	return it ? xi_game_rd16(it) : 0;
}

void gear_state_worn(struct gear_place worn[GEAR_SLOTS])
{
	uint32_t inv = xi_game_inventory();

	memset(worn, 0, GEAR_SLOTS * sizeof(worn[0]));
	for (uint32_t s = 0; inv && s < GEAR_SLOTS; ++s) {
		uint32_t e = inv + INV_EQUIPMENT + 8 * s;

		worn[s].index = xi_game_rd8(e + 4);
		worn[s].bag = xi_game_rd8(e + 5);
	}
}

struct wearer {
	int job, level, su_level, race;
};

static int can_wear(const ResItem *r, const struct wearer *w)
{
	return r && r->slots && r->jobs >> w->job & 1 &&
	       r->races >> w->race & 1 && r->level <= w->level &&
	       r->superior_level <= w->su_level;
}

int gear_state_items(const struct gear_piece want[GEAR_SLOTS],
		     struct gear_item items[GEAR_ITEMS])
{
	uint32_t pl = xi_game_player(), e = own_entity();
	struct wearer w;
	int n = 0;

	if (!pl || !e)
		return 0;
	w.job = xi_game_rd8(pl + PL_MAIN_JOB);
	w.su_level = xi_game_rd8(pl + PL_SU_LEVEL);
	w.race = xi_game_rd8(e + ENT_RACE);
	w.level = mods_equip_level();
	if (w.level <= 0)
		w.level = xi_game_rd8(pl + PL_MAIN_LEVEL);

	for (size_t b = 0; b < sizeof(BAGS); ++b) {
		int cap = xi_game_container_max(BAGS[b]);

		if (!mods_wardrobe_open(BAGS[b]))
			continue;
		for (int i = 1; i <= cap && i <= 80 && n < GEAR_ITEMS; ++i) {
			uint32_t it =
				xi_game_container_item(BAGS[b], (uint32_t)i);
			uint16_t id = it ? xi_game_rd16(it) : 0;
			struct gear_item *out = &items[n];
			uint8_t extra[GEAR_EXTRA], flags;
			const ResItem *r;
			int s = 0;

			while (id && s < GEAR_SLOTS &&
			       (want[s].kind != GEAR_ITEM || want[s].id != id))
				++s;
			if (!id || s == GEAR_SLOTS)
				continue;
			flags = xi_game_rd8(it + ITEM_FLAGS);
			if ((flags && flags != ITEM_WORN) ||
			    !xi_game_rd(it + ITEM_EXTRA, extra, sizeof(extra)))
				continue;
			r = res_item(id);
			if (!can_wear(r, &w))
				continue;
			out->id = id;
			out->slots = r->slots;
			out->bag = BAGS[b];
			out->index = (uint8_t)i;
			out->augs = (uint8_t)gear_item_augs(extra, out->aug);
			++n;
		}
	}
	return n;
}
