/* Gear rules in words (geartext.h). */
#include <stdio.h>
#include <string.h>

#include "geartext.h"

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

enum { TEXT = 96, MAX_LEVEL = 99, MAX_TP = 3000 };

static const struct {
	const char *name, *help;
} MOMENTS[GEAR_MOMENTS] = {
	[GEAR_IDLE] = { "Idle", "Out of battle, on your feet." },
	[GEAR_FIGHTING] = { "Fighting", "Weapon drawn, between actions." },
	[GEAR_RESTING] = { "Resting", "While you /heal." },
	[GEAR_BEFORE_CAST] = { "Before a cast",
			       "Worn as the spell starts. Fast Cast goes here." },
	[GEAR_CASTING] = { "Casting", "Worn when the spell lands." },
	[GEAR_BEFORE_SHOT] = { "Before a shot",
			       "Worn as you aim. Snapshot goes here." },
	[GEAR_SHOOTING] = { "Shooting", "Worn when the shot lands." },
	[GEAR_WEAPON_SKILL] = { "Weapon skill",
				"Worn before the skill goes out." },
	[GEAR_JOB_ABILITY] = { "Job ability",
			       "Worn before the ability goes out." },
	[GEAR_USING_ITEM] = { "Using an item",
			      "Worn before the item is used." },
	[GEAR_PET_ACTS] = { "Pet acts", "Worn while your pet readies a move." },
	[GEAR_ANY_TIME] = { "Any time",
			    "Checked last, on top of every other moment." },
};

static const char *const SLOTS[GEAR_SLOTS] = {
	"Main", "Sub",	"Range", "Ammo",  "Head",  "Body",   "Hands",  "Legs",
	"Feet", "Neck", "Waist", "Ear 1", "Ear 2", "Ring 1", "Ring 2", "Back",
};

/* The words as the player reads them, in the order of the keys' words. */
static const char *const YES_NO[] = { "No", "Yes" };
static const char *const SIDES[] = { "Allies", "Enemies" };
static const char *const JOBS[] = { "WAR", "MNK", "WHM", "BLM", "RDM", "THF",
				    "PLD", "DRK", "BST", "BRD", "RNG", "SAM",
				    "NIN", "DRG", "SMN", "BLU", "COR", "PUP",
				    "DNC", "SCH", "GEO", "RUN" };
static const char *const KINDS[] = { "Spell", "Weapon skill", "Ability",
				     "Shot",  "Item",	      "Monster move" };
static const char *const MAGIC[] = { "White", "Black", "Summoning", "Ninjutsu",
				     "Song",  "Blue",  "Geomancy",  "Trust" };
static const char *const ELEMENTS[] = { "Fire",	 "Ice",	    "Wind",
					"Earth", "Thunder", "Water",
					"Light", "Dark",    "Clear" };
static const char *const DAYS[] = { "Firesday",	 "Iceday",	 "Windsday",
				    "Earthsday", "Lightningday", "Watersday",
				    "Lightsday", "Darksday" };
static const char *const MATCHES[] = { "Day", "Weather" };
static const char *const TARGETS[] = { "Myself", "Party", "Alliance",
				       "Player", "Enemy", "NPC" };
static const char *const TIMES[] = { "Day", "Night", "Dusk to dawn" };
static const char *const MOONS[] = {
	"New Moon",  "Waxing Crescent", "First Quarter", "Waxing Gibbous",
	"Full Moon", "Waning Gibbous",	"Last Quarter",	 "Waning Crescent",
};

struct def {
	uint8_t key, group;
	uint16_t arg;
	const char *label;
	int lo, hi, step, start;
	const char *yes, *no;
	const char *const *words;
	size_t nwords;
};

static const struct def DEFS[] = {
	{ GEAR_K_HPP, GEAR_G_YOU, 0, "HP %", 0, 100, 5, 50 },
	{ GEAR_K_MPP, GEAR_G_YOU, 0, "MP %", 0, 100, 5, 50 },
	{ GEAR_K_TP, GEAR_G_YOU, 0, "TP", 0, MAX_TP, 250, 1000 },
	{ GEAR_K_MOVING, GEAR_G_YOU, 0, "Moving", 0, 0, 0, 0, "Moving",
	  "Not moving", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_SUB_JOB, GEAR_G_YOU, 0, "Support job", 0, 0, 0, 0, NULL, NULL,
	  JOBS, ARRAY_SIZE(JOBS) },
	{ GEAR_K_WORN, GEAR_G_YOU, 0, "Main weapon" },
	{ GEAR_K_WORN, GEAR_G_YOU, 1, "Sub weapon or shield" },
	{ GEAR_K_WORN, GEAR_G_YOU, 2, "Ranged weapon" },
	{ GEAR_K_WORN, GEAR_G_YOU, 3, "Ammo" },
	{ GEAR_K_HP, GEAR_G_YOU, 0, "HP", 0, 3000, 50, 1000 },
	{ GEAR_K_MP, GEAR_G_YOU, 0, "MP", 0, 3000, 50, 100 },
	{ GEAR_K_LEVEL, GEAR_G_YOU, 0, "Level", 1, MAX_LEVEL, 1, 75 },
	{ GEAR_K_SUB_LEVEL, GEAR_G_YOU, 0, "Support job level", 0, 59, 1, 37 },
	{ GEAR_K_BUFF, GEAR_G_BUFFS, 0, "Buff or ailment" },
	{ GEAR_K_BUFF_COUNT, GEAR_G_BUFFS, 0, "How many of one buff", 0, 10, 1,
	  1 },
	{ GEAR_K_BUFF_TIME, GEAR_G_BUFFS, 0, "Time left on a buff", 0, 600, 5,
	  10 },
	{ GEAR_K_INDI, GEAR_G_BUFFS, 0, "Indi spell on me", 0, 0, 0, 0,
	  "An Indi spell is on me", "No Indi spell is on me", YES_NO,
	  ARRAY_SIZE(YES_NO) },
	{ GEAR_K_INDI_ELEMENT, GEAR_G_BUFFS, 0, "Indi spell's element", 0, 0, 0,
	  0, NULL, NULL, ELEMENTS, 8 },
	{ GEAR_K_INDI_ENEMY, GEAR_G_BUFFS, 0, "Indi spell is for", 0, 0, 0, 0,
	  "The Indi spell on me weakens enemies",
	  "The Indi spell on me helps allies", SIDES, ARRAY_SIZE(SIDES) },
	{ GEAR_K_ACTION, GEAR_G_ACTION, 0, "Spell, skill or ability" },
	{ GEAR_K_ACTION_KIND, GEAR_G_ACTION, 0, "Kind of action", 0, 0, 0, 0,
	  NULL, NULL, KINDS, 5 },
	{ GEAR_K_SKILL, GEAR_G_ACTION, 0, "Magic skill" },
	{ GEAR_K_MAGIC_TYPE, GEAR_G_ACTION, 0, "Magic type", 0, 0, 0, 0, NULL,
	  NULL, MAGIC, ARRAY_SIZE(MAGIC) },
	{ GEAR_K_ABILITY_TYPE, GEAR_G_ACTION, 0, "Ability type" },
	{ GEAR_K_ELEMENT, GEAR_G_ACTION, 0, "Element", 0, 0, 0, 0, NULL, NULL,
	  ELEMENTS, 8 },
	{ GEAR_K_ELEMENT_IS, GEAR_G_ACTION, 0, "Element matches", 0, 0, 0, 0,
	  NULL, NULL, MATCHES, ARRAY_SIZE(MATCHES) },
	{ GEAR_K_MP_COST, GEAR_G_ACTION, 0, "MP cost", 0, 500, 5, 50 },
	{ GEAR_K_MP_AFTER, GEAR_G_ACTION, 0, "MP after it", 0, 3000, 50, 100 },
	{ GEAR_K_MPP_AFTER, GEAR_G_ACTION, 0, "MP % after it", 0, 100, 5, 50 },
	{ GEAR_K_TARGET, GEAR_G_TARGET, 0, "Target is", 0, 0, 0, 0, NULL, NULL,
	  TARGETS, ARRAY_SIZE(TARGETS) },
	{ GEAR_K_TARGET_HPP, GEAR_G_TARGET, 0, "Target HP %", 0, 100, 5, 50 },
	{ GEAR_K_TARGET_DISTANCE, GEAR_G_TARGET, 0, "Target distance", 10, 500,
	  10, 150 },
	{ GEAR_K_TARGET_NAME, GEAR_G_TARGET, 0, "Target name" },
	{ GEAR_K_TARGET_BUFF, GEAR_G_TARGET, 0, "Buff on my target" },
	{ GEAR_K_PET, GEAR_G_PET, 0, "Pet is out", 0, 0, 0, 0, "Pet is out",
	  "No pet is out", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_PET_NAME, GEAR_G_PET, 0, "Pet name" },
	{ GEAR_K_PET_HPP, GEAR_G_PET, 0, "Pet HP %", 0, 100, 5, 50 },
	{ GEAR_K_PET_TP, GEAR_G_PET, 0, "Pet TP", 0, MAX_TP, 250, 1000 },
	{ GEAR_K_PET_FIGHTING, GEAR_G_PET, 0, "Pet is fighting", 0, 0, 0, 0,
	  "Pet is fighting", "Pet is not fighting", YES_NO,
	  ARRAY_SIZE(YES_NO) },
	{ GEAR_K_PET_DISTANCE, GEAR_G_PET, 0, "Pet distance", 10, 500, 10,
	  150 },
	{ GEAR_K_PET_ACTION, GEAR_G_PET, 0, "Pet's move" },
	{ GEAR_K_PET_ACTION_KIND, GEAR_G_PET, 0, "Kind of pet move", 0, 0, 0, 0,
	  NULL, NULL, KINDS, ARRAY_SIZE(KINDS) },
	{ GEAR_K_PET_ABILITY_TYPE, GEAR_G_PET, 0, "Pet move type" },
	{ GEAR_K_PET_SKILL, GEAR_G_PET, 0, "Pet's magic skill" },
	{ GEAR_K_AUTO_HEAD, GEAR_G_PET, 0, "Automaton head" },
	{ GEAR_K_AUTO_FRAME, GEAR_G_PET, 0, "Automaton frame" },
	{ GEAR_K_AUTO_PART, GEAR_G_PET, 0, "Automaton attachment" },
	{ GEAR_K_PARTY, GEAR_G_PARTY, 0, "In a party", 0, 0, 0, 0, "In a party",
	  "Not in a party", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_PARTY_SIZE, GEAR_G_PARTY, 0, "Party size", 1, 6, 1, 3 },
	{ GEAR_K_PARTY_BUFF, GEAR_G_PARTY, 0, "Buff on a party member" },
	{ GEAR_K_ALLIANCE, GEAR_G_PARTY, 0, "In an alliance", 0, 0, 0, 0,
	  "In an alliance", "Not in an alliance", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_DAY, GEAR_G_WORLD, 0, "Day", 0, 0, 0, 0, NULL, NULL, DAYS,
	  ARRAY_SIZE(DAYS) },
	{ GEAR_K_WEATHER, GEAR_G_WORLD, 0, "Weather", 0, 0, 0, 0, NULL, NULL,
	  ELEMENTS, ARRAY_SIZE(ELEMENTS) },
	{ GEAR_K_DOUBLE_WEATHER, GEAR_G_WORLD, 0, "Double weather", 0, 0, 0, 0,
	  "Double weather", "Not double weather", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_TIME, GEAR_G_WORLD, 0, "Time of day", 0, 0, 0, 0, NULL, NULL,
	  TIMES, ARRAY_SIZE(TIMES) },
	{ GEAR_K_CLOCK, GEAR_G_WORLD, 0, "Clock", 0, 23 * 60 + 30, 30,
	  18 * 60 },
	{ GEAR_K_MOON, GEAR_G_WORLD, 0, "Moon", 0, 0, 0, 0, NULL, NULL, MOONS,
	  ARRAY_SIZE(MOONS) },
	{ GEAR_K_MOON_PERCENT, GEAR_G_WORLD, 0, "Moon %", 0, 100, 5, 50 },
	{ GEAR_K_TOWN, GEAR_G_WORLD, 0, "In a town", 0, 0, 0, 0, "In a town",
	  "Not in a town", YES_NO, ARRAY_SIZE(YES_NO) },
	{ GEAR_K_AREA, GEAR_G_WORLD, 0, "Area" },
};

/* What each job asks for first, before the general ones. By job id - 1. */
static const uint8_t JOB_ACTING[][3] = {
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_ACTION }, /* WAR */
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_ACTION }, /* MNK */
	{ GEAR_K_SKILL, GEAR_K_TARGET, GEAR_K_TARGET_BUFF }, /* WHM */
	{ GEAR_K_SKILL, GEAR_K_ELEMENT_IS, GEAR_K_MPP_AFTER }, /* BLM */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_ACTION }, /* RDM */
	{ GEAR_K_BUFF, GEAR_K_ACTION, GEAR_K_TP }, /* THF */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_HPP }, /* PLD */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_TP }, /* DRK */
	{ GEAR_K_PET_ACTION, GEAR_K_BUFF, GEAR_K_ACTION }, /* BST */
	{ GEAR_K_ACTION, GEAR_K_BUFF, GEAR_K_WORN }, /* BRD */
	{ GEAR_K_BUFF, GEAR_K_TARGET_DISTANCE, GEAR_K_ACTION }, /* RNG */
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_ACTION }, /* SAM */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_ELEMENT_IS }, /* NIN */
	{ GEAR_K_BUFF, GEAR_K_ACTION, GEAR_K_PET }, /* DRG */
	{ GEAR_K_PET_ABILITY_TYPE, GEAR_K_PET_ACTION, GEAR_K_BUFF }, /* SMN */
	{ GEAR_K_ACTION, GEAR_K_BUFF, GEAR_K_SKILL }, /* BLU */
	{ GEAR_K_ABILITY_TYPE, GEAR_K_BUFF, GEAR_K_ELEMENT }, /* COR */
	{ GEAR_K_BUFF_COUNT, GEAR_K_PET_TP, GEAR_K_AUTO_FRAME }, /* PUP */
	{ GEAR_K_ABILITY_TYPE, GEAR_K_BUFF, GEAR_K_TP }, /* DNC */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_ELEMENT_IS }, /* SCH */
	{ GEAR_K_SKILL, GEAR_K_BUFF, GEAR_K_PET }, /* GEO */
	{ GEAR_K_BUFF, GEAR_K_BUFF_COUNT, GEAR_K_SKILL }, /* RUN */
};
static const uint8_t JOB_STANDING[][3] = {
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_WORN }, /* WAR */
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_HPP }, /* MNK */
	{ GEAR_K_MPP, GEAR_K_BUFF, GEAR_K_MOVING }, /* WHM */
	{ GEAR_K_MPP, GEAR_K_BUFF, GEAR_K_MOVING }, /* BLM */
	{ GEAR_K_MPP, GEAR_K_MOVING, GEAR_K_BUFF }, /* RDM */
	{ GEAR_K_BUFF, GEAR_K_MOVING, GEAR_K_TP }, /* THF */
	{ GEAR_K_HPP, GEAR_K_BUFF, GEAR_K_MPP }, /* PLD */
	{ GEAR_K_BUFF, GEAR_K_MPP, GEAR_K_WORN }, /* DRK */
	{ GEAR_K_PET, GEAR_K_PET_FIGHTING, GEAR_K_BUFF }, /* BST */
	{ GEAR_K_MPP, GEAR_K_BUFF, GEAR_K_MOVING }, /* BRD */
	{ GEAR_K_BUFF, GEAR_K_WORN, GEAR_K_MOVING }, /* RNG */
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_HPP }, /* SAM */
	{ GEAR_K_TIME, GEAR_K_MOVING, GEAR_K_BUFF }, /* NIN */
	{ GEAR_K_PET, GEAR_K_PET_HPP, GEAR_K_BUFF }, /* DRG */
	{ GEAR_K_PET, GEAR_K_PET_NAME, GEAR_K_MPP }, /* SMN */
	{ GEAR_K_BUFF, GEAR_K_MPP, GEAR_K_TP }, /* BLU */
	{ GEAR_K_BUFF, GEAR_K_WORN, GEAR_K_TP }, /* COR */
	{ GEAR_K_PET, GEAR_K_PET_FIGHTING, GEAR_K_BUFF_COUNT }, /* PUP */
	{ GEAR_K_BUFF, GEAR_K_TP, GEAR_K_HPP }, /* DNC */
	{ GEAR_K_BUFF, GEAR_K_MPP, GEAR_K_WEATHER }, /* SCH */
	{ GEAR_K_PET, GEAR_K_INDI, GEAR_K_INDI_ENEMY }, /* GEO */
	{ GEAR_K_BUFF, GEAR_K_HPP, GEAR_K_TP }, /* RUN */
};
static const uint8_t ACTING[] = { GEAR_K_ACTION, GEAR_K_BUFF, GEAR_K_SKILL,
				  GEAR_K_TARGET, GEAR_K_MPP,  GEAR_K_TP };
static const uint8_t STANDING[] = {
	GEAR_K_MOVING, GEAR_K_BUFF, GEAR_K_HPP,
	GEAR_K_MPP,    GEAR_K_TOWN, GEAR_K_SUB_JOB,
};

_Static_assert(ARRAY_SIZE(JOB_ACTING) == ARRAY_SIZE(JOBS), "one per job");
_Static_assert(ARRAY_SIZE(JOB_STANDING) == ARRAY_SIZE(JOBS), "one per job");

const char *gear_moment_name(int moment)
{
	return moment >= 0 && moment < GEAR_MOMENTS ? MOMENTS[moment].name : "";
}

const char *gear_moment_help(int moment)
{
	return moment >= 0 && moment < GEAR_MOMENTS ? MOMENTS[moment].help : "";
}

const char *gear_slot_name(int slot)
{
	return slot >= 0 && slot < GEAR_SLOTS ? SLOTS[slot] : "";
}

int gear_key_acts(int key)
{
	return key >= GEAR_K_ACTION && key <= GEAR_K_MPP_AFTER;
}

/* --- the conditions to pick ---------------------------------------------- */

static const struct def *def_of(int key, int arg)
{
	for (size_t i = 0; i < ARRAY_SIZE(DEFS); ++i)
		if (DEFS[i].key == key &&
		    (key != GEAR_K_WORN || DEFS[i].arg == arg))
			return &DEFS[i];
	return NULL;
}

static void fill(struct gear_pick *out, const struct def *d)
{
	memset(out, 0, sizeof(*out));
	snprintf(out->label, sizeof(out->label), "%s", d->label);
	out->key = d->key;
	out->group = d->group;
	out->arg = d->arg;
	out->lo = d->lo;
	out->hi = d->hi;
	out->step = d->step;
	out->start = d->start;
	out->yes = d->yes;
	out->no = d->no;
}

static void fill_mode(struct gear_pick *out, const struct gear_profile *p,
		      int mode)
{
	memset(out, 0, sizeof(*out));
	snprintf(out->label, sizeof(out->label), "%s mode",
		 mode < p->modes ? p->mode[mode].name : "");
	out->key = GEAR_K_MODE;
	out->group = GEAR_G_MODES;
	out->arg = (uint16_t)mode;
}

void gear_pick_of(const struct gear_profile *p, const struct gear_cond *c,
		  struct gear_pick *out)
{
	const struct def *d = def_of(c->key, c->arg);

	if (c->key == GEAR_K_MODE) {
		fill_mode(out, p, c->arg);
		return;
	}
	if (d) {
		fill(out, d);
		return;
	}
	/* a worn piece in a slot that the picker does not list */
	memset(out, 0, sizeof(*out));
	out->key = c->key;
	out->group = GEAR_G_YOU;
	out->arg = c->arg;
	snprintf(out->label, sizeof(out->label), "%s piece",
		 gear_slot_name(c->arg));
}

static int add_key(struct gear_pick *out, int n, int key)
{
	const struct def *d = def_of(key, 0);

	for (int i = 0; i < n; ++i)
		if (out[i].key == key)
			return n;
	if (d && n < GEAR_PICKS)
		fill(&out[n++], d);
	return n;
}

static int job_picks(int job, uint16_t when, struct gear_pick *out)
{
	int acts = (when & GEAR_ACTING) != 0, n = 0;
	const uint8_t *all = acts ? ACTING : STANDING;

	if (job >= 1 && job <= (int)ARRAY_SIZE(JOBS))
		for (int i = 0; i < 3; ++i)
			n = add_key(out, n,
				    acts ? JOB_ACTING[job - 1][i] :
					   JOB_STANDING[job - 1][i]);
	for (size_t i = 0; i < ARRAY_SIZE(ACTING); ++i)
		n = add_key(out, n, all[i]);
	return n;
}

_Static_assert(ARRAY_SIZE(ACTING) == ARRAY_SIZE(STANDING), "read as one");

int gear_picks(const struct gear_profile *p, int group, int job, uint16_t when,
	       struct gear_pick out[GEAR_PICKS])
{
	int n = 0;

	if (group == GEAR_G_JOB)
		return job_picks(job, when, out);
	if (group == GEAR_G_MODES) {
		for (; n < p->modes; ++n)
			fill_mode(&out[n], p, n);
		return n;
	}
	for (size_t i = 0; i < ARRAY_SIZE(DEFS) && n < GEAR_PICKS; ++i)
		if (DEFS[i].group == group)
			fill(&out[n++], &DEFS[i]);
	return n;
}

/* --- sentences ----------------------------------------------------------- */

/* Adds t whole, or nothing. */
static void add(char *out, size_t n, const char *t)
{
	size_t at = strlen(out), len = strlen(t);

	if (at + len < n)
		memcpy(out + at, t, len + 1);
}

static int is_distance(int key)
{
	return key == GEAR_K_TARGET_DISTANCE || key == GEAR_K_PET_DISTANCE;
}

static void number_text(int key, int32_t v, char *out, size_t n)
{
	if (key == GEAR_K_BUFF_TIME && v == GEAR_NO_END)
		snprintf(out, n, "without end");
	else if (key == GEAR_K_BUFF_TIME)
		snprintf(out, n, "%d s", v);
	else if (key == GEAR_K_CLOCK)
		snprintf(out, n, "%d:%02d", v / 60, v % 60);
	else if (is_distance(key) && v % 10)
		snprintf(out, n, "%d.%d", v / 10, v % 10);
	else
		snprintf(out, n, "%d", is_distance(key) ? v / 10 : v);
}

void gear_value_text(const struct gear_profile *p, int key, int arg,
		     const struct gear_value *v, gear_namer name, char *out,
		     size_t n)
{
	const struct gear_key_info *k = gear_key_info(key);
	const struct def *d = def_of(key, arg);
	size_t word;

	out[0] = 0;
	if (!k)
		return;
	switch (k->kind) {
	case GEAR_NUMBER:
		number_text(key, v->n, out, n);
		break;
	case GEAR_WORD:
		word = (size_t)(v->n - k->first);
		if (d && word < d->nwords)
			snprintf(out, n, "%s", d->words[word]);
		break;
	case GEAR_TEXT:
		snprintf(out, n, "%s", v->text);
		break;
	case GEAR_MODE:
		if (arg < p->modes && v->n >= 0 && v->n < p->mode[arg].count)
			snprintf(out, n, "%s", p->mode[arg].value[v->n]);
		break;
	default:
		name(key, v->n, out, n);
	}
}

/* "Sleep or Doom". Values that read the same are said once. */
static void values_text(const struct gear_profile *p, const struct gear_cond *c,
			gear_namer name, char *out, size_t n)
{
	char t[GEAR_VALUES][TEXT];

	for (int i = 0; i < c->count && i < GEAR_VALUES; ++i) {
		int k = 0;

		gear_value_text(p, c->key, c->arg, &c->value[i], name, t[i],
				TEXT);
		while (k < i && strcmp(t[k], t[i]) != 0)
			++k;
		if (k < i)
			continue;
		if (i)
			add(out, n, " or ");
		add(out, n, t[i]);
	}
}

static void count_text(const struct gear_cond *c, gear_namer name, char *out,
		       size_t n)
{
	char buff[TEXT], t[TEXT + 32];

	name(GEAR_K_BUFF, c->arg, buff, sizeof(buff));
	snprintf(t, sizeof(t), "%s than %d %s on me",
		 c->op == GEAR_OVER ? "More" : "Fewer", c->value[0].n, buff);
	add(out, n, t);
}

static void time_text(const struct gear_cond *c, gear_namer name, char *out,
		      size_t n)
{
	char buff[TEXT], t[TEXT + 40];

	name(GEAR_K_BUFF, c->arg, buff, sizeof(buff));
	snprintf(t, sizeof(t), "%s has %s %d s left", buff,
		 c->op == GEAR_OVER ? "over" : "under", c->value[0].n);
	add(out, n, t);
}

/* What goes around the values of a gear_key_many() key. */
static void many_text(const struct gear_profile *p, const struct gear_cond *c,
		      gear_namer name, char *out, size_t n)
{
	int is = c->op == GEAR_IS;

	if (c->key == GEAR_K_AUTO_PART)
		add(out, n, is ? "Automaton has " : "Automaton does not have ");
	values_text(p, c, name, out, n);
	if (c->key == GEAR_K_BUFF)
		add(out, n, is ? " is on me" : " is not on me");
	else if (c->key == GEAR_K_TARGET_BUFF)
		add(out, n, is ? " is on my target" : " is not on my target");
	else if (c->key == GEAR_K_PARTY_BUFF)
		add(out, n,
		    is ? " is on a party member" : " is on no party member");
}

static void add_cond(const struct gear_profile *p, const struct gear_cond *c,
		     gear_namer name, char *out, size_t n)
{
	struct gear_pick k;
	char v[TEXT];

	gear_pick_of(p, c, &k);
	if (c->key == GEAR_K_BUFF_COUNT) {
		count_text(c, name, out, n);
		return;
	}
	if (c->key == GEAR_K_BUFF_TIME) {
		time_text(c, name, out, n);
		return;
	}
	if (k.yes && c->count == 1) {
		add(out, n,
		    (c->value[0].n != 0) == (c->op == GEAR_IS) ? k.yes : k.no);
		return;
	}
	if (gear_key_many(c->key)) {
		many_text(p, c, name, out, n);
		return;
	}
	if (c->key == GEAR_K_ELEMENT_IS) {
		add(out, n,
		    c->op == GEAR_IS ? "Element matches " :
				       "Element does not match ");
		values_text(p, c, name, out, n);
		return;
	}
	add(out, n, k.label);
	if (c->op == GEAR_UNDER || c->op == GEAR_OVER) {
		number_text(c->key, c->value[0].n, v, sizeof(v));
		add(out, n, c->op == GEAR_UNDER ? " under " : " over ");
		add(out, n, v);
		return;
	}
	add(out, n,
	    c->key == GEAR_K_TARGET ? (c->op == GEAR_IS ? " " : " not ") :
	    c->op == GEAR_IS	    ? " is " :
				      " is not ");
	values_text(p, c, name, out, n);
}

void gear_cond_text(const struct gear_profile *p, const struct gear_cond *c,
		    gear_namer name, char *out, size_t n)
{
	out[0] = 0;
	add_cond(p, c, name, out, n);
}

void gear_rule_text(const struct gear_profile *p, const struct gear_rule *r,
		    gear_namer name, char *out, size_t n)
{
	out[0] = 0;
	for (int i = 0; i < r->count; ++i) {
		if (i)
			add(out, n, ", and ");
		add_cond(p, &r->cond[i], name, out, n);
	}
	if (!r->count)
		add(out, n, "Always");
}

static void targets_text(int32_t bits, char *out, size_t n)
{
	for (size_t i = 0; i < ARRAY_SIZE(TARGETS); ++i) {
		if (!(bits >> i & 1))
			continue;
		if (out[0])
			add(out, n, ", ");
		add(out, n, TARGETS[i]);
	}
}

void gear_now_text(const struct gear_profile *p, const struct gear_cond *c,
		   const struct gear_state *s, gear_namer name, char *out,
		   size_t n)
{
	struct gear_value v = { 0 };
	char t[TEXT * 2] = "";
	const char *text = NULL;

	switch (c->key) {
	case GEAR_K_BUFF:
		snprintf(t, sizeof(t), "%d on", s->buffs);
		break;
	case GEAR_K_TARGET_BUFF:
		if (s->known >> GEAR_K_TARGET_BUFF & 1)
			snprintf(t, sizeof(t), "%d on", s->target_buffs);
		break;
	case GEAR_K_PARTY_BUFF:
		if (s->known >> GEAR_K_PARTY_BUFF & 1)
			snprintf(t, sizeof(t), "%d on", s->party_buffs);
		break;
	case GEAR_K_AUTO_PART:
		if (s->known >> GEAR_K_AUTO_PART & 1)
			snprintf(t, sizeof(t), "%d in", s->attachments);
		break;
	case GEAR_K_TARGET_NAME:
		text = s->target_name;
		break;
	case GEAR_K_PET_NAME:
		text = s->pet_name;
		break;
	case GEAR_K_TIME:
		if (s->known >> GEAR_K_CLOCK & 1)
			number_text(GEAR_K_CLOCK, s->value[GEAR_K_CLOCK], t,
				    sizeof(t));
		break;
	case GEAR_K_MODE:
		if (c->arg < p->modes)
			text = p->mode[c->arg].value[p->mode[c->arg].now];
		break;
	case GEAR_K_TARGET:
		if (gear_cond_now(c, s, &v.n))
			targets_text(v.n, t, sizeof(t));
		break;
	case GEAR_K_WORN:
		if (gear_cond_now(c, s, &v.n) && v.n)
			gear_value_text(p, c->key, c->arg, &v, name, t,
					sizeof(t));
		break;
	default:
		if (gear_cond_now(c, s, &v.n))
			gear_value_text(p, c->key, c->arg, &v, name, t,
					sizeof(t));
	}
	if (!text)
		text = t;
	if (text[0])
		snprintf(out, n, "now %s", text);
	else
		snprintf(out, n, "nothing now");
}
