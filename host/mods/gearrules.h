/*
 * Gear rules: what to wear, and when (gearrules.c).
 *
 * A profile holds one job's sets, rules and modes. A rule wears a set at
 * some moments (a cast, a weapon skill, idling) when all its conditions
 * hold. gear_resolve() answers which piece each slot gets, and which rule
 * put it there.
 *
 * This is plain data and logic. The caller fills struct gear_state from the
 * game and wears the result. gearfile.c saves profiles.
 */
#ifndef MOD_GEARRULES_H
#define MOD_GEARRULES_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
	GEAR_SLOTS = 16, /* the game's slot ids: main 0 to back 15 */
	GEAR_NAME = 48, /* bytes of UTF-8, zero-ended */
	GEAR_AUGS = 5,
	GEAR_VALUES = 8, /* per condition */
	GEAR_CONDS = 8, /* per rule */
	GEAR_RULES = 128,
	GEAR_SETS = 64,
	GEAR_MODES = 8,
	GEAR_MODE_VALUES = 8,
	GEAR_BUFFS = 32,
	GEAR_PARTY_BUFFS = 5 * GEAR_BUFFS,
	GEAR_ATTACHMENTS = 12,
	GEAR_NO_END = 0x7fffffff, /* the time left of a lasting buff */
	/* main, sub and range: changing one of these loses your TP */
	GEAR_WEAPONS = 1 << 0 | 1 << 1 | 1 << 2,
};

enum gear_moment {
	GEAR_IDLE,
	GEAR_FIGHTING,
	GEAR_RESTING,
	GEAR_BEFORE_CAST,
	GEAR_CASTING,
	GEAR_BEFORE_SHOT,
	GEAR_SHOOTING,
	GEAR_WEAPON_SKILL,
	GEAR_JOB_ABILITY,
	GEAR_USING_ITEM,
	GEAR_PET_ACTS,
	GEAR_ANY_TIME, /* only in rules: checked last, at every moment */
	GEAR_MOMENTS,
};

/*
 * What a condition looks at. The action keys are known only while acting,
 * the pet keys only with a pet out, and so on.
 */
enum gear_key {
	GEAR_K_HP,
	GEAR_K_HPP,
	GEAR_K_MP,
	GEAR_K_MPP,
	GEAR_K_TP,
	GEAR_K_MOVING,
	GEAR_K_LEVEL,
	GEAR_K_SUB_JOB,
	GEAR_K_SUB_LEVEL,
	GEAR_K_WORN, /* arg: slot. Values: item ids */
	GEAR_K_BUFF, /* values: status ids */
	GEAR_K_BUFF_COUNT, /* arg: status id */
	GEAR_K_BUFF_TIME, /* arg: status id. Seconds left */
	GEAR_K_INDI, /* an Indi spell is on you, yours or another's */
	GEAR_K_INDI_ELEMENT, /* enum gear_element */
	GEAR_K_INDI_ENEMY, /* it works on enemies, not on allies */
	GEAR_K_ACTION, /* values: gear_action() */
	GEAR_K_ACTION_KIND, /* enum gear_action_kind */
	GEAR_K_SKILL, /* the spell's skill id */
	GEAR_K_MAGIC_TYPE, /* ResSpell type, 1-8 */
	GEAR_K_ABILITY_TYPE, /* ResAbility type */
	GEAR_K_ELEMENT, /* enum gear_element */
	GEAR_K_ELEMENT_IS, /* enum gear_match */
	GEAR_K_MP_COST,
	GEAR_K_MP_AFTER,
	GEAR_K_MPP_AFTER,
	GEAR_K_TARGET, /* enum gear_target. In the state: their bits */
	GEAR_K_TARGET_HPP,
	GEAR_K_TARGET_DISTANCE, /* tenths of a yalm */
	GEAR_K_TARGET_NAME,
	GEAR_K_TARGET_BUFF, /* known for you and your party */
	GEAR_K_PET, /* a pet is out */
	GEAR_K_PET_NAME,
	GEAR_K_PET_HPP,
	GEAR_K_PET_TP,
	GEAR_K_PET_FIGHTING,
	GEAR_K_PET_DISTANCE, /* tenths of a yalm */
	GEAR_K_PET_ACTION, /* as GEAR_K_ACTION */
	GEAR_K_PET_ACTION_KIND,
	GEAR_K_PET_ABILITY_TYPE,
	GEAR_K_PET_SKILL,
	GEAR_K_AUTO_HEAD, /* the automaton's parts. Values: item ids */
	GEAR_K_AUTO_FRAME,
	GEAR_K_AUTO_PART,
	GEAR_K_PARTY,
	GEAR_K_ALLIANCE,
	GEAR_K_PARTY_SIZE,
	GEAR_K_PARTY_BUFF, /* on any member but you */
	GEAR_K_AREA, /* zone id */
	GEAR_K_TOWN,
	GEAR_K_DAY, /* the day's enum gear_element */
	GEAR_K_WEATHER, /* enum gear_element, or GEAR_CLEAR */
	GEAR_K_DOUBLE_WEATHER,
	GEAR_K_TIME, /* enum gear_time */
	GEAR_K_CLOCK, /* Vana'diel minutes past midnight */
	GEAR_K_MOON, /* enum gear_moon */
	GEAR_K_MOON_PERCENT,
	GEAR_K_MODE, /* arg: mode. Values: the mode's value numbers */
	GEAR_KEYS,
};

enum gear_op {
	GEAR_IS, /* any of the values */
	GEAR_NOT, /* none of the values */
	GEAR_UNDER,
	GEAR_OVER,
};

/* The game's order, as in ResSpell. */
enum gear_element {
	GEAR_FIRE,
	GEAR_ICE,
	GEAR_WIND,
	GEAR_EARTH,
	GEAR_THUNDER,
	GEAR_WATER,
	GEAR_LIGHT,
	GEAR_DARK,
	GEAR_CLEAR, /* weather only: none */
};

enum gear_action_kind {
	GEAR_ACT_SPELL,
	GEAR_ACT_WEAPON_SKILL,
	GEAR_ACT_ABILITY,
	GEAR_ACT_SHOT,
	GEAR_ACT_ITEM,
	GEAR_ACT_MOB_SKILL,
};

enum gear_match { GEAR_MATCH_DAY, GEAR_MATCH_WEATHER };

enum gear_target {
	GEAR_T_SELF,
	GEAR_T_PARTY,
	GEAR_T_ALLIANCE,
	GEAR_T_PLAYER,
	GEAR_T_ENEMY,
	GEAR_T_NPC,
};

enum gear_time {
	GEAR_DAYTIME, /* 6:00 to 18:00 */
	GEAR_NIGHT, /* 18:00 to 6:00 */
	GEAR_DUSK_TO_DAWN, /* 17:00 to 7:00 */
};

enum gear_moon {
	GEAR_NEW_MOON,
	GEAR_WAXING_CRESCENT,
	GEAR_FIRST_QUARTER,
	GEAR_WAXING_GIBBOUS,
	GEAR_FULL_MOON,
	GEAR_WANING_GIBBOUS,
	GEAR_LAST_QUARTER,
	GEAR_WANING_CRESCENT,
};

/* One action as a condition's value: a spell and an ability share ids. */
static inline int32_t gear_action(enum gear_action_kind kind, uint16_t id)
{
	return (int32_t)kind << 16 | id;
}

struct gear_value {
	int32_t n;
	char text[25]; /* the name keys only */
};

struct gear_cond {
	uint8_t key; /* enum gear_key */
	uint8_t op; /* enum gear_op */
	uint8_t count; /* values used */
	uint16_t arg;
	struct gear_value value[GEAR_VALUES];
};

struct gear_rule {
	uint16_t when; /* bits of enum gear_moment */
	uint8_t set;
	uint8_t on;
	uint8_t count; /* conditions used */
	struct gear_cond cond[GEAR_CONDS];
};

enum gear_piece_kind {
	GEAR_LEAVE, /* another rule decides */
	GEAR_ITEM,
	GEAR_EMPTY, /* take the piece off */
};

struct gear_piece {
	uint8_t kind; /* enum gear_piece_kind */
	int8_t order; /* higher goes on first */
	uint8_t augs;
	uint16_t id;
	uint16_t aug[GEAR_AUGS]; /* tells pieces with one id apart */
};

struct gear_set {
	char name[GEAR_NAME];
	struct gear_piece slot[GEAR_SLOTS];
};

struct gear_mode {
	char name[GEAR_NAME];
	uint8_t count;
	uint8_t now; /* not saved: a mode starts at its first value */
	char value[GEAR_MODE_VALUES][GEAR_NAME];
};

/* About 250 KB. Keep it off the stack. */
struct gear_profile {
	int on;
	int broken; /* its file has an error: gear_save() leaves it alone */
	uint16_t locks; /* slots no rule may change. Not saved */
	int rules, sets, modes;
	struct gear_rule rule[GEAR_RULES];
	struct gear_set set[GEAR_SETS];
	struct gear_mode mode[GEAR_MODES];
};

/*
 * The game as the rules see it. A key with many values at once, such as
 * GEAR_K_TARGET_BUFF, has them in a list. Zero it, then gear_know() what is
 * known.
 */
struct gear_state {
	uint8_t moment; /* enum gear_moment */
	uint8_t base; /* GEAR_IDLE, GEAR_FIGHTING or GEAR_RESTING */
	uint16_t blocked; /* slots the game has locked */
	uint64_t known; /* bits of enum gear_key */
	int32_t value[GEAR_KEYS];
	int32_t max_mp;
	char target_name[25], pet_name[25]; /* empty: unknown */
	int buffs;
	uint16_t buff[GEAR_BUFFS];
	/* the first status with each one's name: there are two Hastes */
	uint16_t buff_like[GEAR_BUFFS];
	int32_t buff_left[GEAR_BUFFS]; /* seconds, or -1 when unknown */
	int target_buffs, party_buffs, attachments;
	uint16_t target_buff[GEAR_BUFFS];
	uint16_t party_buff[GEAR_PARTY_BUFFS];
	uint16_t attachment[GEAR_ATTACHMENTS];
	uint16_t worn[GEAR_SLOTS]; /* item ids, 0 for none */
};

enum gear_fit {
	GEAR_NO,
	GEAR_UNDERNEATH, /* fits what the action goes on top of */
	GEAR_FITS,
};

struct gear_result {
	struct gear_piece slot[GEAR_SLOTS];
	int16_t by[GEAR_SLOTS]; /* the rule each piece is from, or -1 */
	uint8_t fit[GEAR_RULES]; /* enum gear_fit */
};

static inline void gear_know(struct gear_state *s, enum gear_key key,
			     int32_t value)
{
	s->known |= 1ull << key;
	s->value[key] = value;
}

/* 1 for a key whose arg is a status. */
static inline int gear_key_of_buff(int key)
{
	return key == GEAR_K_BUFF_COUNT || key == GEAR_K_BUFF_TIME;
}

/* 1 for a key that has many values at once, such as your buffs. */
static inline int gear_key_many(int key)
{
	return key == GEAR_K_BUFF || key == GEAR_K_TARGET_BUFF ||
	       key == GEAR_K_PARTY_BUFF || key == GEAR_K_AUTO_PART;
}

void gear_init(struct gear_profile *p); /* empty, and on */

/*
 * A condition on something unknown never holds, "is not" included: with no
 * pet, the pet's name neither is nor is not Ifrit.
 */
int gear_cond_holds(const struct gear_profile *p, const struct gear_cond *c,
		    const struct gear_state *s);
/*
 * What a condition's key is now. 0 when unknown, or when it is not one
 * number: the keys of gear_key_many(), names, the element's matches, the
 * time of day, modes.
 */
int gear_cond_now(const struct gear_cond *c, const struct gear_state *s,
		  int32_t *v);
/* 1 if the condition makes sense: its op, its values, its mode. */
int gear_cond_ok(const struct gear_profile *p, const struct gear_cond *c);
/* The first of a rule's conditions that does not hold, or -1. */
int gear_rule_fails(const struct gear_profile *p, const struct gear_rule *r,
		    const struct gear_state *s);

/*
 * Rules that fit go on in order, so a later rule wins a slot. "Any time"
 * rules go on last. An action in a fight goes on top of the fighting rules,
 * and a pet's action on top of what you are doing.
 */
void gear_resolve(const struct gear_profile *p, const struct gear_state *s,
		  struct gear_result *out);

/*
 * Editing. The adders return the new index, or -1 when full or when the
 * name is not usable (gear_name_ok) or taken.
 */
int gear_name_ok(const char *name); /* fits, not empty, no quote or control */
int gear_set_add(struct gear_profile *p, const char *name);
int gear_set_find(const struct gear_profile *p, const char *name); /* or -1 */
/* 0, or -1 when the name is not usable or another set has it. */
int gear_set_rename(struct gear_profile *p, int set, const char *name);
int gear_set_uses(const struct gear_profile *p, int set); /* rules */
int gear_set_delete(struct gear_profile *p, int set); /* -1 while used */
/*
 * Adds a set made elsewhere. Its name is made usable, and gets a number if
 * another set has it. -1 when full.
 */
int gear_set_import(struct gear_profile *p, const struct gear_set *from);
int gear_mode_add(struct gear_profile *p, const char *name);
int gear_mode_find(const struct gear_profile *p, const char *name); /* or -1 */
int gear_mode_value_add(struct gear_profile *p, int mode, const char *name);
int gear_mode_value_find(const struct gear_profile *p, int mode,
			 const char *name); /* or -1 */
int gear_mode_uses(const struct gear_profile *p, int mode); /* rules */
int gear_mode_delete(struct gear_profile *p, int mode); /* -1 while used */
/* As gear_set_rename. */
int gear_mode_rename(struct gear_profile *p, int mode, const char *name);
int gear_mode_value_rename(struct gear_profile *p, int mode, int value,
			   const char *name);
/* The rules that ask for one value of a mode. */
int gear_mode_value_uses(const struct gear_profile *p, int mode, int value);
/* -1 while used, and for a mode's last value. */
int gear_mode_value_delete(struct gear_profile *p, int mode, int value);
int gear_rule_add(struct gear_profile *p, uint16_t when, int set);
void gear_rule_delete(struct gear_profile *p, int rule);
void gear_rule_move(struct gear_profile *p, int from, int to);
/*
 * Moves a rule one place earlier (-1) or later (1) among the moment's rules.
 * Returns its new index, the old one when it is at the end.
 */
int gear_rule_step(struct gear_profile *p, int rule, int moment, int by);
int gear_rule_cond_add(struct gear_profile *p, int rule,
		       const struct gear_cond *c);

/* How a key's values are given. */
enum gear_key_kind {
	GEAR_NUMBER, /* takes under and over */
	GEAR_WORD, /* one of the key's words */
	GEAR_ID, /* a game id */
	GEAR_ACTION, /* gear_action() */
	GEAR_TEXT,
	GEAR_MODE, /* a value of the mode in arg */
};

struct gear_key_info {
	const char *name; /* in files */
	uint8_t kind; /* enum gear_key_kind */
	int first; /* the first word's value */
	const char *const *words; /* NULL-ended, for GEAR_WORD */
};

const struct gear_key_info *gear_key_info(int key);

#ifdef __cplusplus
}
#endif
#endif
