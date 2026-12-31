/* Which gear the rules put on (gearrules.h). */
#include <stdio.h>
#include <string.h>

#include "gearrules.h"

static const char *const YES_NO[] = { "no", "yes", NULL };
static const char *const KINDS[] = { "spell", "weapon_skill", "ability", "shot",
				     "item",  "mob_skill",    NULL };
static const char *const MAGIC[] = { "white",	 "black", "summoning",
				     "ninjutsu", "song",  "blue",
				     "geomancy", "trust", NULL };
static const char *const ELEMENTS[] = { "fire",	 "ice",	    "wind",
					"earth", "thunder", "water",
					"light", "dark",    NULL };
static const char *const WEATHERS[] = { "fire",	   "ice",   "wind",  "earth",
					"thunder", "water", "light", "dark",
					"clear",   NULL };
static const char *const MATCHES[] = { "day", "weather", NULL };
static const char *const TARGETS[] = { "self",	"party", "alliance", "player",
				       "enemy", "npc",	 NULL };
static const char *const TIMES[] = { "day", "night", "dusk_to_dawn", NULL };
static const char *const MOONS[] = {
	"new",	"waxing_crescent", "first_quarter", "waxing_gibbous",
	"full", "waning_gibbous",  "last_quarter",  "waning_crescent",
	NULL
};
static const char *const JOBS[] = { "war", "mnk", "whm", "blm", "rdm", "thf",
				    "pld", "drk", "bst", "brd", "rng", "sam",
				    "nin", "drg", "smn", "blu", "cor", "pup",
				    "dnc", "sch", "geo", "run", NULL };

static const struct gear_key_info KEYS[GEAR_KEYS] = {
	[GEAR_K_HP] = { "hp", GEAR_NUMBER },
	[GEAR_K_HPP] = { "hpp", GEAR_NUMBER },
	[GEAR_K_MP] = { "mp", GEAR_NUMBER },
	[GEAR_K_MPP] = { "mpp", GEAR_NUMBER },
	[GEAR_K_TP] = { "tp", GEAR_NUMBER },
	[GEAR_K_MOVING] = { "moving", GEAR_WORD, 0, YES_NO },
	[GEAR_K_LEVEL] = { "level", GEAR_NUMBER },
	[GEAR_K_SUB_JOB] = { "sub_job", GEAR_WORD, 1, JOBS },
	[GEAR_K_SUB_LEVEL] = { "sub_level", GEAR_NUMBER },
	[GEAR_K_WORN] = { "worn", GEAR_ID },
	[GEAR_K_BUFF] = { "buff", GEAR_ID },
	[GEAR_K_BUFF_COUNT] = { "buff_count", GEAR_NUMBER },
	[GEAR_K_BUFF_TIME] = { "buff_time", GEAR_NUMBER },
	[GEAR_K_INDI] = { "indi", GEAR_WORD, 0, YES_NO },
	[GEAR_K_INDI_ELEMENT] = { "indi_element", GEAR_WORD, 0, ELEMENTS },
	[GEAR_K_INDI_ENEMY] = { "indi_enemy", GEAR_WORD, 0, YES_NO },
	[GEAR_K_ACTION] = { "action", GEAR_ACTION },
	[GEAR_K_ACTION_KIND] = { "action_kind", GEAR_WORD, 0, KINDS },
	[GEAR_K_SKILL] = { "skill", GEAR_ID },
	[GEAR_K_MAGIC_TYPE] = { "magic_type", GEAR_WORD, 1, MAGIC },
	[GEAR_K_ABILITY_TYPE] = { "ability_type", GEAR_ID },
	[GEAR_K_ELEMENT] = { "element", GEAR_WORD, 0, ELEMENTS },
	[GEAR_K_ELEMENT_IS] = { "element_matches", GEAR_WORD, 0, MATCHES },
	[GEAR_K_MP_COST] = { "mp_cost", GEAR_NUMBER },
	[GEAR_K_MP_AFTER] = { "mp_after", GEAR_NUMBER },
	[GEAR_K_MPP_AFTER] = { "mpp_after", GEAR_NUMBER },
	[GEAR_K_TARGET] = { "target", GEAR_WORD, 0, TARGETS },
	[GEAR_K_TARGET_HPP] = { "target_hpp", GEAR_NUMBER },
	[GEAR_K_TARGET_DISTANCE] = { "target_distance", GEAR_NUMBER },
	[GEAR_K_TARGET_NAME] = { "target_name", GEAR_TEXT },
	[GEAR_K_TARGET_BUFF] = { "target_buff", GEAR_ID },
	[GEAR_K_PET] = { "pet", GEAR_WORD, 0, YES_NO },
	[GEAR_K_PET_NAME] = { "pet_name", GEAR_TEXT },
	[GEAR_K_PET_HPP] = { "pet_hpp", GEAR_NUMBER },
	[GEAR_K_PET_TP] = { "pet_tp", GEAR_NUMBER },
	[GEAR_K_PET_FIGHTING] = { "pet_fighting", GEAR_WORD, 0, YES_NO },
	[GEAR_K_PET_DISTANCE] = { "pet_distance", GEAR_NUMBER },
	[GEAR_K_PET_ACTION] = { "pet_action", GEAR_ACTION },
	[GEAR_K_PET_ACTION_KIND] = { "pet_action_kind", GEAR_WORD, 0, KINDS },
	[GEAR_K_PET_ABILITY_TYPE] = { "pet_ability_type", GEAR_ID },
	[GEAR_K_PET_SKILL] = { "pet_skill", GEAR_ID },
	[GEAR_K_AUTO_HEAD] = { "automaton_head", GEAR_ID },
	[GEAR_K_AUTO_FRAME] = { "automaton_frame", GEAR_ID },
	[GEAR_K_AUTO_PART] = { "automaton_attachment", GEAR_ID },
	[GEAR_K_PARTY] = { "party", GEAR_WORD, 0, YES_NO },
	[GEAR_K_ALLIANCE] = { "alliance", GEAR_WORD, 0, YES_NO },
	[GEAR_K_PARTY_SIZE] = { "party_size", GEAR_NUMBER },
	[GEAR_K_PARTY_BUFF] = { "party_buff", GEAR_ID },
	[GEAR_K_AREA] = { "area", GEAR_ID },
	[GEAR_K_TOWN] = { "town", GEAR_WORD, 0, YES_NO },
	[GEAR_K_DAY] = { "day", GEAR_WORD, 0, ELEMENTS },
	[GEAR_K_WEATHER] = { "weather", GEAR_WORD, 0, WEATHERS },
	[GEAR_K_DOUBLE_WEATHER] = { "double_weather", GEAR_WORD, 0, YES_NO },
	[GEAR_K_TIME] = { "time", GEAR_WORD, 0, TIMES },
	[GEAR_K_CLOCK] = { "clock", GEAR_NUMBER },
	[GEAR_K_MOON] = { "moon", GEAR_WORD, 0, MOONS },
	[GEAR_K_MOON_PERCENT] = { "moon_percent", GEAR_NUMBER },
	[GEAR_K_MODE] = { "mode", GEAR_MODE },
};

_Static_assert(GEAR_KEYS <= 64, "gear_state.known has a bit per key");
_Static_assert(GEAR_MOMENTS <= 16, "gear_rule.when has a bit per moment");

const struct gear_key_info *gear_key_info(int key)
{
	return key >= 0 && key < GEAR_KEYS ? &KEYS[key] : NULL;
}

void gear_init(struct gear_profile *p)
{
	memset(p, 0, sizeof(*p));
	p->on = 1;
}

/* --- conditions ---------------------------------------------------------- */

static int known(const struct gear_state *s, int key)
{
	return s->known >> key & 1;
}

static int is_buff(const struct gear_state *s, int i, int id)
{
	return s->buff[i] == id || (id && s->buff_like[i] == id);
}

static int buff_count(const struct gear_state *s, int id)
{
	int n = 0;

	for (int i = 0; i < s->buffs && i < GEAR_BUFFS; ++i)
		n += is_buff(s, i, id);
	return n;
}

/* The longest time left among a status's copies, or -1. */
static int32_t buff_left(const struct gear_state *s, int id)
{
	int32_t left = -1;

	for (int i = 0; i < s->buffs && i < GEAR_BUFFS; ++i)
		if (is_buff(s, i, id) && s->buff_left[i] > left)
			left = s->buff_left[i];
	return left;
}

/* Whether one of a gear_key_many() key's values is id. */
static int has(const struct gear_state *s, int key, int id)
{
	const uint16_t *list = s->attachment;
	int n = s->attachments;

	if (key == GEAR_K_BUFF)
		return buff_count(s, id) > 0;
	if (key == GEAR_K_TARGET_BUFF)
		list = s->target_buff, n = s->target_buffs;
	else if (key == GEAR_K_PARTY_BUFF)
		list = s->party_buff, n = s->party_buffs;
	for (int i = 0; i < n; ++i)
		if (list[i] == id)
			return 1;
	return 0;
}

/*
 * The value a condition's key has. Some come from others, so the caller
 * fills in each fact once. Returns 0 when unknown.
 */
static int value_of(const struct gear_cond *c, const struct gear_state *s,
		    int32_t *v)
{
	switch (c->key) {
	case GEAR_K_BUFF_COUNT:
		*v = buff_count(s, c->arg);
		return 1;
	case GEAR_K_BUFF_TIME:
		*v = buff_left(s, c->arg);
		return *v >= 0;
	case GEAR_K_WORN:
		*v = s->worn[c->arg];
		return 1;
	case GEAR_K_ACTION_KIND:
		*v = s->value[GEAR_K_ACTION] >> 16;
		return known(s, GEAR_K_ACTION);
	case GEAR_K_PET_ACTION_KIND:
		*v = s->value[GEAR_K_PET_ACTION] >> 16;
		return known(s, GEAR_K_PET_ACTION);
	case GEAR_K_MP_AFTER:
	case GEAR_K_MPP_AFTER:
		if (!known(s, GEAR_K_MP) || !known(s, GEAR_K_MP_COST))
			return 0;
		*v = s->value[GEAR_K_MP] - s->value[GEAR_K_MP_COST];
		if (*v < 0)
			*v = 0;
		if (c->key == GEAR_K_MP_AFTER)
			return 1;
		if (s->max_mp <= 0)
			return 0;
		*v = *v * 100 / s->max_mp;
		return 1;
	default:
		*v = s->value[c->key];
		return known(s, c->key);
	}
}

int gear_cond_now(const struct gear_cond *c, const struct gear_state *s,
		  int32_t *v)
{
	if (gear_key_many(c->key))
		return 0;
	switch (c->key) {
	case GEAR_K_TARGET_NAME:
	case GEAR_K_PET_NAME:
	case GEAR_K_ELEMENT_IS:
	case GEAR_K_TIME:
	case GEAR_K_MODE:
		return 0;
	default:
		return value_of(c, s, v);
	}
}

static int time_is(int minute, int time)
{
	switch (time) {
	case GEAR_DAYTIME:
		return minute >= 6 * 60 && minute < 18 * 60;
	case GEAR_NIGHT:
		return minute < 6 * 60 || minute >= 18 * 60;
	default:
		return minute < 7 * 60 || minute >= 17 * 60;
	}
}

/* 1 or 0, or -1 when unknown. */
static int value_holds(const struct gear_cond *c, const struct gear_value *w,
		       const struct gear_state *s)
{
	const char *name;
	int32_t v;
	int key;

	if (gear_key_many(c->key)) {
		if (c->key != GEAR_K_BUFF && !known(s, c->key))
			return -1;
		return has(s, c->key, w->n);
	}
	switch (c->key) {
	case GEAR_K_TARGET_NAME:
	case GEAR_K_PET_NAME:
		name = c->key == GEAR_K_PET_NAME ? s->pet_name : s->target_name;
		return name[0] ? !strcmp(name, w->text) : -1;
	case GEAR_K_ELEMENT_IS:
		key = w->n == GEAR_MATCH_DAY ? GEAR_K_DAY : GEAR_K_WEATHER;
		if (!known(s, GEAR_K_ELEMENT) || !known(s, key))
			return -1;
		return s->value[GEAR_K_ELEMENT] == s->value[key];
	case GEAR_K_TIME:
		if (!known(s, GEAR_K_CLOCK))
			return -1;
		return time_is(s->value[GEAR_K_CLOCK], w->n);
	case GEAR_K_TARGET:
		if (!known(s, GEAR_K_TARGET))
			return -1;
		return s->value[GEAR_K_TARGET] >> w->n & 1;
	default:
		return value_of(c, s, &v) ? v == w->n : -1;
	}
}

int gear_cond_holds(const struct gear_profile *p, const struct gear_cond *c,
		    const struct gear_state *s)
{
	int any = 0, unknown = 0;
	int32_t v;

	if (!gear_cond_ok(p, c))
		return 0;
	if (c->op == GEAR_UNDER)
		return value_of(c, s, &v) && v < c->value[0].n;
	if (c->op == GEAR_OVER)
		return value_of(c, s, &v) && v > c->value[0].n;
	for (int i = 0; i < c->count; ++i) {
		int h = c->key == GEAR_K_MODE ?
				p->mode[c->arg].now == c->value[i].n :
				value_holds(c, &c->value[i], s);

		any |= h == 1;
		unknown |= h < 0;
	}
	return c->op == GEAR_IS ? any : !any && !unknown;
}

static int word_ok(const struct gear_key_info *k, int32_t n)
{
	for (int i = 0; k->words[i]; ++i)
		if (n == k->first + i)
			return 1;
	return 0;
}

int gear_cond_ok(const struct gear_profile *p, const struct gear_cond *c)
{
	const struct gear_key_info *k = gear_key_info(c->key);

	if (!k || !c->count || c->count > GEAR_VALUES)
		return 0;
	if (k->kind == GEAR_NUMBER)
		return c->count == 1 &&
		       (c->op == GEAR_UNDER || c->op == GEAR_OVER);
	if (c->op != GEAR_IS && c->op != GEAR_NOT)
		return 0;
	if (c->key == GEAR_K_WORN && c->arg >= GEAR_SLOTS)
		return 0;
	if (c->key == GEAR_K_MODE && c->arg >= p->modes)
		return 0;
	for (int i = 0; i < c->count; ++i) {
		const struct gear_value *v = &c->value[i];

		if (k->kind == GEAR_WORD && !word_ok(k, v->n))
			return 0;
		if (k->kind == GEAR_TEXT && !gear_name_ok(v->text))
			return 0;
		if (k->kind == GEAR_MODE &&
		    (v->n < 0 || v->n >= p->mode[c->arg].count))
			return 0;
	}
	return 1;
}

/* --- resolving ----------------------------------------------------------- */

int gear_rule_fails(const struct gear_profile *p, const struct gear_rule *r,
		    const struct gear_state *s)
{
	for (int i = 0; i < r->count; ++i)
		if (!gear_cond_holds(p, &r->cond[i], s))
			return i;
	return -1;
}

static int rule_holds(const struct gear_profile *p, const struct gear_rule *r,
		      const struct gear_state *s)
{
	return r->on && r->set < p->sets && gear_rule_fails(p, r, s) < 0;
}

/* Puts on every fitting rule of one moment, in order. */
static void wear(const struct gear_profile *p, const struct gear_state *s,
		 int moment, enum gear_fit fit, struct gear_result *out)
{
	uint16_t skip = p->locks | s->blocked;

	for (int i = 0; i < p->rules; ++i) {
		const struct gear_rule *r = &p->rule[i];

		if (!(r->when >> moment & 1))
			continue;
		/* it goes on last, so not here as well */
		if (moment != GEAR_ANY_TIME && r->when >> GEAR_ANY_TIME & 1)
			continue;
		if (!rule_holds(p, r, s))
			continue;
		out->fit[i] = (uint8_t)fit;
		for (int k = 0; k < GEAR_SLOTS; ++k) {
			const struct gear_piece *g = &p->set[r->set].slot[k];

			if (g->kind == GEAR_LEAVE || skip >> k & 1)
				continue;
			out->slot[k] = *g;
			out->by[k] = (int16_t)i;
		}
	}
}

void gear_resolve(const struct gear_profile *p, const struct gear_state *s,
		  struct gear_result *out)
{
	memset(out, 0, sizeof(*out));
	for (int k = 0; k < GEAR_SLOTS; ++k)
		out->by[k] = -1;
	if (!p->on)
		return;
	if (s->moment > GEAR_RESTING &&
	    (s->base == GEAR_FIGHTING || s->moment == GEAR_PET_ACTS))
		wear(p, s, s->base, GEAR_UNDERNEATH, out);
	if (s->moment < GEAR_ANY_TIME)
		wear(p, s, s->moment, GEAR_FITS, out);
	wear(p, s, GEAR_ANY_TIME, GEAR_FITS, out);
}

/* --- editing ------------------------------------------------------------- */

int gear_name_ok(const char *name)
{
	size_t n = strlen(name);

	if (!n || n >= GEAR_NAME)
		return 0;
	for (size_t i = 0; i < n; ++i)
		if ((unsigned char)name[i] < 0x20 || name[i] == '"')
			return 0;
	return 1;
}

int gear_set_find(const struct gear_profile *p, const char *name)
{
	for (int i = 0; i < p->sets; ++i)
		if (!strcmp(p->set[i].name, name))
			return i;
	return -1;
}

int gear_set_add(struct gear_profile *p, const char *name)
{
	struct gear_set *s = &p->set[p->sets];

	if (p->sets == GEAR_SETS || !gear_name_ok(name) ||
	    gear_set_find(p, name) >= 0)
		return -1;
	memset(s, 0, sizeof(*s));
	strcpy(s->name, name);
	return p->sets++;
}

int gear_set_rename(struct gear_profile *p, int set, const char *name)
{
	int other = gear_set_find(p, name);

	if (set < 0 || set >= p->sets || !gear_name_ok(name) ||
	    (other >= 0 && other != set))
		return -1;
	strcpy(p->set[set].name, name);
	return 0;
}

int gear_set_uses(const struct gear_profile *p, int set)
{
	int n = 0;

	for (int i = 0; i < p->rules; ++i)
		n += p->rule[i].set == set;
	return n;
}

int gear_set_delete(struct gear_profile *p, int set)
{
	if (set < 0 || set >= p->sets || gear_set_uses(p, set))
		return -1;
	memmove(&p->set[set], &p->set[set + 1],
		sizeof(p->set[0]) * (size_t)(p->sets - set - 1));
	--p->sets;
	for (int i = 0; i < p->rules; ++i)
		if (p->rule[i].set > set)
			--p->rule[i].set;
	return 0;
}

int gear_set_import(struct gear_profile *p, const struct gear_set *from)
{
	enum { NUMBER = 3 }; /* bytes kept for " 64" */
	char base[GEAR_NAME - NUMBER], name[GEAR_NAME];
	size_t n = strnlen(from->name, sizeof(base) - 1);
	int set;

	/* a cut must not split a letter */
	while (n && (from->name[n] & 0xc0) == 0x80)
		--n;
	for (size_t i = 0; i < n; ++i) {
		char c = from->name[i];

		base[i] = c == '"' ? '\'' : (unsigned char)c < 0x20 ? ' ' : c;
	}
	while (n && base[n - 1] == ' ')
		--n;
	base[n] = 0;
	if (!n)
		strcpy(base, "Set");
	strcpy(name, base);
	for (int k = 2; gear_set_find(p, name) >= 0; ++k)
		snprintf(name, sizeof(name), "%s %d", base, k);
	set = gear_set_add(p, name);
	if (set >= 0)
		memcpy(p->set[set].slot, from->slot, sizeof(from->slot));
	return set;
}

int gear_mode_find(const struct gear_profile *p, const char *name)
{
	for (int i = 0; i < p->modes; ++i)
		if (!strcmp(p->mode[i].name, name))
			return i;
	return -1;
}

int gear_mode_add(struct gear_profile *p, const char *name)
{
	struct gear_mode *m = &p->mode[p->modes];

	if (p->modes == GEAR_MODES || !gear_name_ok(name) ||
	    gear_mode_find(p, name) >= 0)
		return -1;
	memset(m, 0, sizeof(*m));
	strcpy(m->name, name);
	return p->modes++;
}

int gear_mode_value_find(const struct gear_profile *p, int mode,
			 const char *name)
{
	if (mode < 0 || mode >= p->modes)
		return -1;
	for (int i = 0; i < p->mode[mode].count; ++i)
		if (!strcmp(p->mode[mode].value[i], name))
			return i;
	return -1;
}

int gear_mode_value_add(struct gear_profile *p, int mode, const char *name)
{
	struct gear_mode *m;

	if (mode < 0 || mode >= p->modes || !gear_name_ok(name) ||
	    gear_mode_value_find(p, mode, name) >= 0)
		return -1;
	m = &p->mode[mode];
	if (m->count == GEAR_MODE_VALUES)
		return -1;
	strcpy(m->value[m->count], name);
	return m->count++;
}

int gear_mode_uses(const struct gear_profile *p, int mode)
{
	int n = 0;

	for (int i = 0; i < p->rules; ++i) {
		const struct gear_rule *r = &p->rule[i];
		int used = 0;

		for (int k = 0; k < r->count; ++k)
			used |= r->cond[k].key == GEAR_K_MODE &&
				r->cond[k].arg == mode;
		n += used;
	}
	return n;
}

int gear_mode_delete(struct gear_profile *p, int mode)
{
	if (mode < 0 || mode >= p->modes || gear_mode_uses(p, mode))
		return -1;
	memmove(&p->mode[mode], &p->mode[mode + 1],
		sizeof(p->mode[0]) * (size_t)(p->modes - mode - 1));
	--p->modes;
	for (int i = 0; i < p->rules; ++i) {
		struct gear_rule *r = &p->rule[i];

		for (int k = 0; k < r->count; ++k)
			if (r->cond[k].key == GEAR_K_MODE &&
			    r->cond[k].arg > mode)
				--r->cond[k].arg;
	}
	return 0;
}

int gear_mode_rename(struct gear_profile *p, int mode, const char *name)
{
	int other = gear_mode_find(p, name);

	if (mode < 0 || mode >= p->modes || !gear_name_ok(name) ||
	    (other >= 0 && other != mode))
		return -1;
	strcpy(p->mode[mode].name, name);
	return 0;
}

int gear_mode_value_rename(struct gear_profile *p, int mode, int value,
			   const char *name)
{
	int other = gear_mode_value_find(p, mode, name);

	if (mode < 0 || mode >= p->modes || value < 0 ||
	    value >= p->mode[mode].count || !gear_name_ok(name) ||
	    (other >= 0 && other != value))
		return -1;
	strcpy(p->mode[mode].value[value], name);
	return 0;
}

int gear_mode_value_uses(const struct gear_profile *p, int mode, int value)
{
	int n = 0;

	for (int i = 0; i < p->rules; ++i) {
		const struct gear_rule *r = &p->rule[i];
		int used = 0;

		for (int k = 0; k < r->count; ++k) {
			const struct gear_cond *c = &r->cond[k];

			if (c->key != GEAR_K_MODE || c->arg != mode)
				continue;
			for (int v = 0; v < c->count; ++v)
				used |= c->value[v].n == value;
		}
		n += used;
	}
	return n;
}

int gear_mode_value_delete(struct gear_profile *p, int mode, int value)
{
	struct gear_mode *m;

	if (mode < 0 || mode >= p->modes)
		return -1;
	m = &p->mode[mode];
	if (value < 0 || value >= m->count || m->count == 1 ||
	    gear_mode_value_uses(p, mode, value))
		return -1;
	memmove(m->value[value], m->value[value + 1],
		sizeof(m->value[0]) * (size_t)(m->count - value - 1));
	--m->count;
	if (m->now == value)
		m->now = 0;
	else if (m->now > value)
		--m->now;
	for (int i = 0; i < p->rules; ++i) {
		struct gear_rule *r = &p->rule[i];

		for (int k = 0; k < r->count; ++k) {
			struct gear_cond *c = &r->cond[k];

			if (c->key != GEAR_K_MODE || c->arg != mode)
				continue;
			for (int v = 0; v < c->count; ++v)
				c->value[v].n -= c->value[v].n > value;
		}
	}
	return 0;
}

int gear_rule_add(struct gear_profile *p, uint16_t when, int set)
{
	struct gear_rule *r = &p->rule[p->rules];

	if (p->rules == GEAR_RULES || set < 0 || set >= p->sets || !when ||
	    when >> GEAR_MOMENTS)
		return -1;
	memset(r, 0, sizeof(*r));
	r->when = when;
	r->set = (uint8_t)set;
	r->on = 1;
	return p->rules++;
}

void gear_rule_delete(struct gear_profile *p, int rule)
{
	if (rule < 0 || rule >= p->rules)
		return;
	memmove(&p->rule[rule], &p->rule[rule + 1],
		sizeof(p->rule[0]) * (size_t)(p->rules - rule - 1));
	--p->rules;
}

void gear_rule_move(struct gear_profile *p, int from, int to)
{
	struct gear_rule r;

	if (from < 0 || from >= p->rules || to < 0 || to >= p->rules)
		return;
	r = p->rule[from];
	if (from < to)
		memmove(&p->rule[from], &p->rule[from + 1],
			sizeof(r) * (size_t)(to - from));
	else
		memmove(&p->rule[to + 1], &p->rule[to],
			sizeof(r) * (size_t)(from - to));
	p->rule[to] = r;
}

int gear_rule_step(struct gear_profile *p, int rule, int moment, int by)
{
	int to = rule + by;

	while (to >= 0 && to < p->rules && !(p->rule[to].when >> moment & 1))
		to += by;
	if (rule < 0 || rule >= p->rules || to < 0 || to >= p->rules)
		return rule;
	gear_rule_move(p, rule, to);
	return to;
}

int gear_rule_cond_add(struct gear_profile *p, int rule,
		       const struct gear_cond *c)
{
	struct gear_rule *r;

	if (rule < 0 || rule >= p->rules || !gear_cond_ok(p, c))
		return -1;
	r = &p->rule[rule];
	if (r->count == GEAR_CONDS)
		return -1;
	r->cond[r->count] = *c;
	return r->count++;
}
