/* Lists from the game for the gear rules' screens (gearlist.h). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "eqsets.h"
#include "gearlist.h"
#include "gearstate.h"
#include "gearwear.h"
#include "mods.h"
#include "../svc/game.h"
#include "../svc/res.h"

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

enum {
	/* player_t */
	PL_MAIN_JOB = 0x8,
	PL_MAIN_LEVEL = 0x9,
	PL_SUB_JOB = 0xa,
	PL_SU_LEVEL = 0x4e,
	/* entity_t */
	ENT_NAME = 0x7c,
	ENT_HPP = 0xec,
	ENT_RACE = 0xef,
	ENT_SPAWN_FLAGS = 0x1d0,
	SPAWN_MONSTER = 0x10,
	ITEM_EXTRA = 0x10,

	ABILITY = 0x200, /* where job abilities start in the game's table */
	WEAPON_SKILLS = 0x100,
	TYPE_PET_COMMAND = 2,
	TYPE_WEAPON_SKILL = 3,
	TYPE_RAGE = 6,
	TYPE_WARD = 10,
	TYPE_READY = 18,
	SPELL_TRUST = 8,
	JOB_BST = 9,
	JOB_SMN = 15,
	NEARBY = 24,
};

/* Every bag that can hold gear, the ones it is worn from first. */
static const struct {
	uint8_t bag, worn;
	const char *name;
} BAGS[] = {
	{ 0, 1, "Inventory" },	 { 8, 1, "Wardrobe" },
	{ 10, 1, "Wardrobe 2" }, { 11, 1, "Wardrobe 3" },
	{ 12, 1, "Wardrobe 4" }, { 13, 1, "Wardrobe 5" },
	{ 14, 1, "Wardrobe 6" }, { 15, 1, "Wardrobe 7" },
	{ 16, 1, "Wardrobe 8" }, { 5, 0, "Mog Satchel" },
	{ 6, 0, "Mog Sack" },	 { 7, 0, "Mog Case" },
	{ 1, 0, "Mog Safe" },	 { 9, 0, "Mog Safe 2" },
	{ 2, 0, "Storage" },	 { 4, 0, "Mog Locker" },
};

/* The magic skills, by the ids that spells have. */
static const struct {
	uint8_t id;
	const char *name;
} SKILLS[] = {
	{ 33, "Healing" },   { 34, "Enhancing" }, { 35, "Enfeebling" },
	{ 36, "Elemental" }, { 32, "Divine" },	  { 37, "Dark" },
	{ 38, "Summoning" }, { 39, "Ninjutsu" },  { 40, "Singing" },
	{ 41, "String" },    { 42, "Wind" },	  { 43, "Blue Magic" },
	{ 44, "Geomancy" },  { 45, "Handbell" },
};

/* ResAbility's types. */
static const struct {
	uint8_t id;
	const char *name;
} TYPES[] = {
	{ 1, "Job ability" },
	{ 2, "Pet command" },
	{ 3, "Weapon skill" },
	{ 6, "Blood Pact: Rage" },
	{ 10, "Blood Pact: Ward" },
	{ 18, "Ready" },
	{ 8, "Phantom Roll" },
	{ 9, "Quick Draw" },
	{ 11, "Samba" },
	{ 12, "Waltz" },
	{ 13, "Step" },
	{ 14, "Flourishes I" },
	{ 17, "Flourishes II" },
	{ 19, "Flourishes III" },
	{ 16, "Jig" },
	{ 15, "Stratagem" },
	{ 21, "Rune" },
	{ 22, "Ward" },
	{ 23, "Effusion" },
};

/* Those a pet uses: both blood pacts, and Ready. */
static const uint8_t PET_TYPES[] = { 6, 10, 18 };

/* The statuses each job's rules look at, by their English names. */
enum { JOB_BUFFS = 12 };
static const char *const JOB_BUFF[][JOB_BUFFS] = {
	{ "Berserk", "Warcry", "Aggressor", "Defender", "Retaliation",
	  "Restraint", "Blood Rage", "Mighty Strikes", "Brazen Rush" },
	{ "Impetus", "Footwork", "Hundred Fists", "Counterstance", "Focus",
	  "Dodge", "Boost", "Perfect Counter", "Inner Strength" },
	{ "Afflatus Solace", "Afflatus Misery", "Divine Caress", "Divine Seal",
	  "Light Arts", "Asylum" },
	{ "Mana Wall", "Manafont", "Manawell", "Elemental Seal", "Cascade",
	  "Enmity Douse", "Subtle Sorcery" },
	{ "Saboteur", "Composure", "Chainspell", "Stymie", "Spontaneity",
	  "Enfire", "Enblizzard", "Enaero", "Enstone", "Enthunder", "Enwater" },
	{ "Sneak Attack", "Trick Attack", "Feint", "Hide", "Conspirator",
	  "Bully", "Perfect Dodge", "Assassin's Charge" },
	{ "Sentinel", "Majesty", "Divine Emblem", "Rampart", "Fealty",
	  "Holy Circle", "Invincible", "Reprisal", "Cover", "Palisade" },
	{ "Souleater", "Last Resort", "Dark Seal", "Nether Void",
	  "Arcane Circle", "Blood Weapon", "Scarlet Delirium",
	  "Soul Enslavement" },
	{ "Killer Instinct", "Unleash", "Familiar", "Run Wild", "Spur" },
	{ "Troubadour", "Nightingale", "Soul Voice", "Pianissimo", "Marcato",
	  "Tenuto", "Clarion Call" },
	{ "Barrage", "Velocity Shot", "Double Shot", "Sharpshot",
	  "Unlimited Shot", "Camouflage", "Overkill", "Hover Shot",
	  "Decoy Shot" },
	{ "Hasso", "Seigan", "Meikyo Shisui", "Sekkanoki", "Third Eye",
	  "Sengikori", "Hagakure", "Warding Circle", "Yaegasumi" },
	{ "Yonin", "Innin", "Futae", "Issekigan", "Sange", "Mikage",
	  "Copy Image", "Migawari" },
	{ "Spirit Surge", "Ancient Circle", "Fly High", "Spirit Bond" },
	{ "Avatar's Favor", "Astral Flow", "Astral Conduit", "Apogee",
	  "Mana Cede" },
	{ "Burst Affinity", "Chain Affinity", "Diffusion", "Efflux",
	  "Azure Lore", "Unbridled Learning", "Convergence",
	  "Unbridled Wisdom" },
	{ "Triple Shot", "Snake Eye", "Crooked Cards", "Fold", "Bust" },
	{ "Fire Maneuver", "Ice Maneuver", "Wind Maneuver", "Earth Maneuver",
	  "Thunder Maneuver", "Water Maneuver", "Light Maneuver",
	  "Dark Maneuver", "Overdrive", "Overload" },
	{ "Climactic Flourish", "Striking Flourish", "Ternary Flourish",
	  "Saber Dance", "Fan Dance", "Building Flourish", "Haste Samba",
	  "Presto", "Grand Pas" },
	{ "Light Arts", "Dark Arts", "Addendum: White", "Addendum: Black",
	  "Klimaform", "Sublimation: Activated", "Sublimation: Complete",
	  "Ebullience", "Rapture", "Perpetuance", "Immanence", "Tabula Rasa" },
	{ "Entrust", "Bolster", "Blaze of Glory", "Theurgic Focus",
	  "Collimated Fervor", "Indicolure" },
	{ "Valiance", "Battuta", "Embolden", "Swordplay", "Vallation", "Pflug",
	  "Ignis", "Gelus", "Flabra", "Tellus", "Sulpor", "Unda" },
};

/* Statuses any job may ask for. */
static const char *const COMMON[] = {
	"Doom",	   "Weakness",	 "Sleep",     "Petrification", "Stun",
	"Terror",  "Silence",	 "Paralysis", "Curse",	       "Haste",
	"Refresh", "Regen",	 "Phalanx",   "Stoneskin",     "Invisible",
	"Sneak",   "Reive Mark",
};

static int lang(void)
{
	return xi_game_language() == 0 ? 1 : 0;
}

/* A game name in the player's language, else in the other. */
static void say(const char *const name[2], char *out, size_t n)
{
	int l = lang();
	const char *t = name[l] && name[l][0] ? name[l] : name[!l];

	out[0] = 0;
	if (t)
		res_utf8(t, (size_t)-1, out, n, 0);
}

static void action_name(int32_t value, char *out, size_t n)
{
	uint16_t id = (uint16_t)value;
	const ResAbility *a = NULL;
	const ResSpell *s;
	const ResItem *it;
	const char *t;

	switch (value >> 16) {
	case GEAR_ACT_SPELL:
		s = res_spell(id);
		if (s)
			say(s->name, out, n);
		return;
	case GEAR_ACT_WEAPON_SKILL:
		a = res_ability(id);
		break;
	case GEAR_ACT_ABILITY:
		a = res_ability((uint32_t)ABILITY + id);
		break;
	case GEAR_ACT_SHOT:
		snprintf(out, n, "Ranged attack");
		return;
	case GEAR_ACT_ITEM:
		it = res_item(id);
		if (it)
			say(it->name, out, n);
		return;
	case GEAR_ACT_MOB_SKILL:
		/* the game's table starts at the first move past the skills */
		t = id >= WEAPON_SKILLS ?
			    res_string("monsters.abilities",
				       (uint32_t)id - WEAPON_SKILLS,
				       RES_LANG_DEFAULT) :
			    NULL;
		if (t)
			res_utf8(t, (size_t)-1, out, n, 0);
		return;
	}
	if (a)
		say(a->name, out, n);
}

void gear_name(int key, int32_t value, char *out, size_t n)
{
	const ResStatus *st;
	const ResItem *it;
	const ResZone *z;

	out[0] = 0;
	switch (key) {
	case GEAR_K_WORN:
	case GEAR_K_AUTO_HEAD:
	case GEAR_K_AUTO_FRAME:
	case GEAR_K_AUTO_PART:
		it = res_item((uint32_t)value);
		if (it)
			say(it->name, out, n);
		break;
	case GEAR_K_BUFF:
	case GEAR_K_BUFF_COUNT:
	case GEAR_K_BUFF_TIME:
	case GEAR_K_TARGET_BUFF:
	case GEAR_K_PARTY_BUFF:
		st = res_status((uint32_t)value);
		if (st)
			say(st->name, out, n);
		/* the game writes some of them small, such as "sleep" */
		if (n && out[0] >= 'a' && out[0] <= 'z')
			out[0] -= 'a' - 'A';
		break;
	case GEAR_K_ACTION:
	case GEAR_K_PET_ACTION:
		action_name(value, out, n);
		break;
	case GEAR_K_SKILL:
	case GEAR_K_PET_SKILL:
		for (size_t i = 0; i < ARRAY_SIZE(SKILLS); ++i)
			if (SKILLS[i].id == value)
				snprintf(out, n, "%s", SKILLS[i].name);
		break;
	case GEAR_K_ABILITY_TYPE:
	case GEAR_K_PET_ABILITY_TYPE:
		for (size_t i = 0; i < ARRAY_SIZE(TYPES); ++i)
			if (TYPES[i].id == value)
				snprintf(out, n, "%s", TYPES[i].name);
		break;
	case GEAR_K_AREA:
		z = res_zone((uint32_t)value);
		if (z)
			say(z->name, out, n);
		break;
	default:
		break;
	}
	if (!out[0])
		snprintf(out, n, "#%d", value & 0xffff);
}

/* --- gear ----------------------------------------------------------------- */

struct wearer {
	int job, level, own_level, su_level, race;
};

static int read_wearer(struct wearer *w)
{
	int32_t i = xi_game_player_index();
	uint32_t pl = xi_game_player();
	uint32_t e = i > 0 ? xi_game_entity((uint32_t)i) : 0;

	if (!pl || !e || !xi_game_inventory())
		return 0;
	w->job = xi_game_rd8(pl + PL_MAIN_JOB);
	w->own_level = xi_game_rd8(pl + PL_MAIN_LEVEL);
	w->level = mods_equip_level();
	if (w->level <= 0)
		w->level = w->own_level;
	w->su_level = xi_game_rd8(pl + PL_SU_LEVEL);
	w->race = xi_game_rd8(e + ENT_RACE);
	return 1;
}

static int read_piece(int bag, int index, struct gear_piece *out)
{
	uint32_t it = xi_game_container_item((uint32_t)bag, (uint32_t)index);
	uint16_t id = it ? xi_game_rd16(it) : 0;
	uint8_t extra[GEAR_EXTRA];

	memset(out, 0, sizeof(*out));
	if (!id || id == 0xffff ||
	    !xi_game_rd(it + ITEM_EXTRA, extra, sizeof(extra)))
		return 0;
	out->kind = GEAR_ITEM;
	out->id = id;
	out->augs = (uint8_t)gear_item_augs(extra, out->aug);
	return 1;
}

static int same_piece(const struct gear_piece *a, const struct gear_piece *b)
{
	return a->id == b->id && a->augs == b->augs &&
	       !memcmp(a->aug, b->aug, a->augs * sizeof(a->aug[0]));
}

static int by_fit(const void *pa, const void *pb)
{
	const struct gear_owned *a = pa, *b = pb;
	const ResItem *ra, *rb;
	int d;

	if (a->fits != b->fits)
		return b->fits - a->fits;
	ra = res_item(a->piece.id);
	rb = res_item(b->piece.id);
	d = rb->item_level - ra->item_level;
	if (!d)
		d = rb->level - ra->level;
	if (!d)
		d = strcmp(a->name, b->name);
	return d ? d : a->bag - b->bag;
}

static void why_not(const ResItem *r, const struct wearer *w, size_t bag,
		    struct gear_owned *o)
{
	o->why[0] = 0;
	if (r->level > w->level)
		snprintf(o->why, sizeof(o->why), "Needs level %d", r->level);
	else if (r->superior_level > w->su_level)
		snprintf(o->why, sizeof(o->why), "Needs Superior %d",
			 r->superior_level);
	else if (!BAGS[bag].worn)
		snprintf(o->why, sizeof(o->why), "%s: move it to wear it",
			 BAGS[bag].name);
	else if (!mods_wardrobe_open(BAGS[bag].bag))
		snprintf(o->why, sizeof(o->why), "%s: not open",
			 BAGS[bag].name);
	o->fits = !o->why[0];
}

int gear_owned(int slot, struct gear_owned *out, int cap)
{
	struct wearer w;
	int n = 0;

	if (!read_wearer(&w))
		return 0;
	for (size_t b = 0; b < ARRAY_SIZE(BAGS); ++b) {
		int max = xi_game_container_max(BAGS[b].bag);

		for (int i = 1; i <= max && i <= 80 && n < cap; ++i) {
			struct gear_owned *o = &out[n];
			const ResItem *r;
			int k = 0;

			if (!read_piece(BAGS[b].bag, i, &o->piece))
				continue;
			r = res_item(o->piece.id);
			if (!r || !r->level || !(r->slots >> slot & 1) ||
			    !(r->jobs >> w.job & 1) ||
			    !(r->races >> w.race & 1))
				continue;
			why_not(r, &w, b, o);
			while (k < n && !same_piece(&out[k].piece, &o->piece))
				++k;
			/* the copy that can be worn stands for the others */
			if (k < n && (out[k].fits || !o->fits))
				continue;
			o->bag = BAGS[b].bag;
			say(r->name, o->name, sizeof(o->name));
			if (k < n)
				out[k] = *o;
			else
				++n;
		}
	}
	qsort(out, (size_t)n, sizeof(out[0]), by_fit);
	return n;
}

void gear_copy_worn(struct gear_piece out[GEAR_SLOTS])
{
	struct gear_place worn[GEAR_SLOTS];

	gear_state_worn(worn);
	for (int s = 0; s < GEAR_SLOTS; ++s) {
		memset(&out[s], 0, sizeof(out[s]));
		if (worn[s].index)
			read_piece(worn[s].bag, worn[s].index, &out[s]);
	}
}

/* --- the game's sets ------------------------------------------------------ */

struct held {
	uint16_t id;
	uint8_t bag, index;
};

/* What every bag holds, the ones gear is worn from first. */
static int read_held(struct held *out, int cap)
{
	int n = 0;

	for (size_t b = 0; b < ARRAY_SIZE(BAGS); ++b) {
		int max = xi_game_container_max(BAGS[b].bag);

		for (int i = 1; i <= max && i <= 80 && n < cap; ++i) {
			uint16_t id = gear_state_item_id(BAGS[b].bag, i);

			if (id)
				out[n++] = (struct held){ id, BAGS[b].bag,
							  (uint8_t)i };
		}
	}
	return n;
}

/*
 * A set names a place in a bag. The item there is the one it means, unless
 * it was moved since. Then any with its id has to do. Returns 0 if you have
 * none.
 */
static int find_piece(uint16_t id, int bag, int index, const struct held *held,
		      int nheld, struct gear_piece *out)
{
	int i = 0;

	if (index && read_piece(bag, index, out) && out->id == id)
		return 1;
	while (i < nheld && held[i].id != id)
		++i;
	if (i < nheld && read_piece(held[i].bag, held[i].index, out))
		return 1;
	memset(out, 0, sizeof(*out));
	out->kind = GEAR_ITEM;
	out->id = id;
	return 0;
}

/* Returns 0 for a set with no gear in it. */
static int read_game_set(const struct eqset *from, const struct held *held,
			 int nheld, struct gear_game_set *out)
{
	uint32_t pl = xi_game_player();
	int job = pl ? xi_game_rd8(pl + PL_MAIN_JOB) : 0, used = 0;

	memset(out, 0, sizeof(*out));
	for (int s = 0; s < GEAR_SLOTS; ++s) {
		struct gear_piece *g = &out->set.slot[s];
		const ResItem *r;

		if (from->slot[s].kind == EQSET_EMPTY) {
			g->kind = GEAR_EMPTY;
		} else if (from->slot[s].kind == EQSET_ITEM &&
			   from->slot[s].id) {
			used = 1;
			r = res_item(from->slot[s].id);
			if (!find_piece(from->slot[s].id, from->slot[s].bag,
					from->slot[s].index, held, nheld, g))
				out->lost |= (uint16_t)(1u << s);
			if (!r || !(r->jobs >> job & 1))
				out->others |= (uint16_t)(1u << s);
		}
	}
	return used;
}

int gear_game_sets(struct gear_game_set *out, int cap)
{
	static struct eqset page[EQSET_PER_PAGE];
	static struct held held[ARRAY_SIZE(BAGS) * 80];
	int nheld = read_held(held, ARRAY_SIZE(held)), n = 0;

	for (int i = 0; i < EQSET_PAGES * EQSET_PER_PAGE && n < cap; ++i) {
		const struct eqset *from = &page[i % EQSET_PER_PAGE];
		char *name = out[n].set.name;

		if (i % EQSET_PER_PAGE == 0 &&
		    !eqsets_load(i / EQSET_PER_PAGE, page)) {
			i += EQSET_PER_PAGE - 1;
			continue;
		}
		if (!read_game_set(from, held, nheld, &out[n]))
			continue;
		out[n].number = i + 1;
		res_utf8(from->name, (size_t)-1, name, GEAR_NAME, 0);
		/* the game's own name for one without */
		if (!name[0])
			snprintf(name, GEAR_NAME, "Set%03d", i + 1);
		++n;
	}
	return n;
}

/* --- options -------------------------------------------------------------- */

struct list {
	struct gear_option *out;
	int n, cap, key;
};

/* Adds a value once. Names the game leaves out are not for the player. */
static void add_named(struct list *l, int32_t v, const char *name)
{
	struct gear_option *o = &l->out[l->n];

	if (l->n == l->cap || !name[0] || strchr("#.(", name[0]))
		return;
	for (int i = 0; i < l->n; ++i)
		if (l->out[i].value.n == v || !strcmp(l->out[i].name, name))
			return;
	memset(o, 0, sizeof(*o));
	o->value.n = v;
	snprintf(o->name, sizeof(o->name), "%s", name);
	++l->n;
}

static void add_id(struct list *l, int32_t v)
{
	char name[64];

	gear_name(l->key, v, name, sizeof(name));
	add_named(l, v, name);
}

/* Names go by text. Those the rules' file can't hold are left out. */
static void add_text(struct list *l, const char *t)
{
	struct gear_option *o = &l->out[l->n];

	if (l->n == l->cap || !gear_name_ok(t) ||
	    strlen(t) >= sizeof(o->value.text))
		return;
	for (int i = 0; i < l->n; ++i)
		if (!strcmp(l->out[i].value.text, t))
			return;
	memset(o, 0, sizeof(*o));
	snprintf(o->value.text, sizeof(o->value.text), "%s", t);
	snprintf(o->name, sizeof(o->name), "%s", t);
	++l->n;
}

static int by_name(const void *pa, const void *pb)
{
	const struct gear_option *a = pa, *b = pb;

	return strcmp(a->name, b->name);
}

static void sort_from(struct list *l, int from)
{
	qsort(l->out + from, (size_t)(l->n - from), sizeof(l->out[0]), by_name);
}

static void add_status(struct list *l, int32_t id)
{
	add_id(l, gear_status_like(id));
}

/* What is on the one the condition is about, then the likely ones. */
static void add_statuses(struct list *l, int job, const struct gear_state *now)
{
	int from, others = 1;

	if (l->key == GEAR_K_TARGET_BUFF)
		for (int i = 0; i < now->target_buffs; ++i)
			add_status(l, now->target_buff[i]);
	else if (l->key == GEAR_K_PARTY_BUFF)
		for (int i = 0; i < now->party_buffs; ++i)
			add_status(l, now->party_buff[i]);
	else
		others = 0;
	/* time runs only for what is on */
	for (int i = 0; l->key == GEAR_K_BUFF_TIME && i < now->buffs; ++i)
		add_status(l, now->buff[i]);
	if (!others && job >= 1 && job <= (int)ARRAY_SIZE(JOB_BUFF))
		for (int i = 0; i < JOB_BUFFS && JOB_BUFF[job - 1][i]; ++i)
			add_status(l, res_string_find("buffs.names",
						      JOB_BUFF[job - 1][i],
						      RES_LANG_EN));
	for (int i = 0; !others && i < now->buffs; ++i)
		add_status(l, now->buff[i]);
	for (size_t i = 0; i < ARRAY_SIZE(COMMON); ++i)
		add_status(l, res_string_find("buffs.names", COMMON[i],
					      RES_LANG_EN));
	from = l->n;
	for (uint32_t i = 1; i < res_string_count("buffs.names", RES_LANG_EN);
	     ++i)
		add_id(l, (int32_t)i);
	sort_from(l, from);
}

/* The parts in the automaton, then the game's others. */
static void add_automaton(struct list *l, const struct gear_state *now)
{
	int first = l->key == GEAR_K_AUTO_HEAD	? GEAR_HEADS :
		    l->key == GEAR_K_AUTO_FRAME ? GEAR_FRAMES :
						  GEAR_PARTS;
	int count = l->key == GEAR_K_AUTO_PART ? 0x100 : 0x20, from;

	if (l->key != GEAR_K_AUTO_PART && now->known >> l->key & 1)
		add_id(l, now->value[l->key]);
	for (int i = 0; l->key == GEAR_K_AUTO_PART && i < now->attachments; ++i)
		add_id(l, now->attachment[i]);
	from = l->n;
	for (int i = 0; i < count; ++i) {
		const ResItem *r = res_item((uint32_t)(first + i));

		if (r && !res_unnamed(r->name))
			add_id(l, first + i);
	}
	sort_from(l, from);
}

static int learns(const ResSpell *s, int job)
{
	return job > 0 && job < 24 && s->levels[job] > 0;
}

static void add_spells(struct list *l, int job, int sub)
{
	int from = l->n;

	for (uint32_t i = 1; i < res_spell_count(); ++i) {
		const ResSpell *s = res_spell(i);

		if (s && !res_unnamed(s->name) && s->type != SPELL_TRUST &&
		    (learns(s, job) || learns(s, sub)) &&
		    xi_game_spell_known(i))
			add_id(l, gear_action(GEAR_ACT_SPELL, (uint16_t)i));
	}
	sort_from(l, from);
}

/* The game lists only what the weapon in hand can do, so the rest follow. */
static void add_weapon_skills(struct list *l)
{
	int from = l->n;

	for (int mine = 1; mine >= 0; --mine) {
		for (uint32_t i = 1; i < WEAPON_SKILLS; ++i) {
			const ResAbility *a = res_ability(i);

			if (a && !res_unnamed(a->name) &&
			    a->type == TYPE_WEAPON_SKILL &&
			    (!mine || xi_game_ability_bit(i) == 1))
				add_id(l, gear_action(GEAR_ACT_WEAPON_SKILL,
						      (uint16_t)i));
		}
		sort_from(l, from);
		from = l->n;
	}
}

static void add_abilities(struct list *l)
{
	int from = l->n;

	for (uint32_t i = 1; i < res_ability_count() - ABILITY; ++i) {
		const ResAbility *a = res_ability(ABILITY + i);

		if (a && !res_unnamed(a->name) &&
		    xi_game_ability_bit(ABILITY + i) == 1)
			add_id(l, gear_action(GEAR_ACT_ABILITY, (uint16_t)i));
	}
	sort_from(l, from);
}

static void add_items(struct list *l)
{
	int from = l->n, max = xi_game_container_max(0);

	for (int i = 1; i <= max && i <= 80; ++i) {
		uint32_t it = xi_game_container_item(0, (uint32_t)i);
		uint16_t id = it ? xi_game_rd16(it) : 0;
		const ResItem *r = id ? res_item(id) : NULL;

		if (r && (r->kind == RES_ITEM_USABLE || r->max_charges))
			add_id(l, gear_action(GEAR_ACT_ITEM, id));
	}
	sort_from(l, from);
}

static void add_actions(struct list *l, uint16_t when, int job, int sub)
{
	const unsigned int CASTS = 1u << GEAR_BEFORE_CAST | 1u << GEAR_CASTING,
			   SKILLS_ = 1u << GEAR_WEAPON_SKILL,
			   USES = 1u << GEAR_JOB_ABILITY,
			   ITEMS = 1u << GEAR_USING_ITEM;
	unsigned int w = when & (CASTS | SKILLS_ | USES | ITEMS);

	if (!w)
		w = CASTS | SKILLS_ | USES | ITEMS;
	if (w & CASTS)
		add_spells(l, job, sub);
	if (w & SKILLS_)
		add_weapon_skills(l);
	if (w & USES)
		add_abilities(l);
	if (w & ITEMS)
		add_items(l);
}

/* Blood Pacts and Ready moves. The ability list has no jobs in it. */
static void add_pet_moves(struct list *l, int job, int sub)
{
	int smn = job == JOB_SMN || sub == JOB_SMN;
	int bst = job == JOB_BST || sub == JOB_BST;
	int from = l->n;

	for (uint32_t i = 1; i < res_ability_count() - ABILITY; ++i) {
		const ResAbility *a = res_ability(ABILITY + i);
		int pact, ready;

		if (!a || res_unnamed(a->name))
			continue;
		pact = a->type == TYPE_RAGE || a->type == TYPE_WARD;
		ready = a->type == TYPE_READY;
		if ((pact && (smn || !bst)) || (ready && (bst || !smn)))
			add_id(l, gear_action(GEAR_ACT_ABILITY, (uint16_t)i));
	}
	sort_from(l, from);
}

static void add_areas(struct list *l, const struct gear_state *now)
{
	int from;

	if (now->known >> GEAR_K_AREA & 1)
		add_id(l, now->value[GEAR_K_AREA]);
	from = l->n;
	for (uint32_t i = 1; i < res_string_count("zones.names", RES_LANG_EN);
	     ++i)
		add_id(l, (int32_t)i);
	sort_from(l, from);
}

static void add_worn(struct list *l, int slot)
{
	struct gear_owned *own = calloc(GEAR_OWNED, sizeof(*own));
	int n = own ? gear_owned(slot, own, GEAR_OWNED) : 0;

	for (int i = 0; i < n; ++i)
		add_named(l, own[i].piece.id, own[i].name);
	free(own);
}

/* Your target, then the monsters around you. */
static void add_targets(struct list *l, const struct gear_state *now)
{
	int from;

	add_text(l, now->target_name);
	from = l->n;
	for (uint32_t i = 1; i < xi_game_entity_count(); ++i) {
		uint32_t e = xi_game_entity(i);
		char name[25] = { 0 };

		if (l->n - from >= NEARBY)
			break;
		if (e && xi_game_rd32(e + ENT_SPAWN_FLAGS) & SPAWN_MONSTER &&
		    xi_game_rd8(e + ENT_HPP) &&
		    xi_game_rd(e + ENT_NAME, name, 24))
			add_text(l, name);
	}
	sort_from(l, from);
}

static void add_pets(struct list *l, const struct gear_state *now)
{
	static const char *const PETS[] = {
		"Carbuncle",   "Fenrir",      "Ifrit",	       "Titan",
		"Leviathan",   "Garuda",      "Shiva",	       "Ramuh",
		"Diabolos",    "Cait Sith",   "Siren",	       "Alexander",
		"Odin",	       "Atomos",      "FireSpirit",    "IceSpirit",
		"AirSpirit",   "EarthSpirit", "ThunderSpirit", "WaterSpirit",
		"LightSpirit", "DarkSpirit",  "Luopan",
	};

	add_text(l, now->pet_name);
	for (size_t i = 0; i < ARRAY_SIZE(PETS); ++i)
		add_text(l, PETS[i]);
}

static void add_words(struct list *l, const struct gear_profile *p,
		      const struct gear_pick *k)
{
	const struct gear_key_info *info = gear_key_info(k->key);
	int n = 0;

	if (info->kind == GEAR_MODE)
		n = k->arg < p->modes ? p->mode[k->arg].count : 0;
	else
		while (info->words[n])
			++n;
	for (int i = 0; i < n; ++i) {
		struct gear_value v = { .n = info->first + i };
		char name[64];

		gear_value_text(p, k->key, k->arg, &v, gear_name, name,
				sizeof(name));
		add_named(l, v.n, name);
	}
}

int gear_options(const struct gear_profile *p, const struct gear_pick *k,
		 uint16_t when, const struct gear_state *now,
		 struct gear_option *out, int cap)
{
	struct list l = { out, 0, cap, k->key };
	uint32_t pl = xi_game_player();
	int job = pl ? xi_game_rd8(pl + PL_MAIN_JOB) : 0;
	int sub = pl ? xi_game_rd8(pl + PL_SUB_JOB) : 0;

	switch (k->key) {
	case GEAR_K_BUFF:
	case GEAR_K_BUFF_COUNT:
	case GEAR_K_BUFF_TIME:
	case GEAR_K_TARGET_BUFF:
	case GEAR_K_PARTY_BUFF:
		add_statuses(&l, job, now);
		break;
	case GEAR_K_AUTO_HEAD:
	case GEAR_K_AUTO_FRAME:
	case GEAR_K_AUTO_PART:
		add_automaton(&l, now);
		break;
	case GEAR_K_WORN:
		add_worn(&l, k->arg);
		break;
	case GEAR_K_ACTION:
		add_actions(&l, when, job, sub);
		break;
	case GEAR_K_PET_ACTION:
		add_pet_moves(&l, job, sub);
		break;
	case GEAR_K_SKILL:
	case GEAR_K_PET_SKILL:
		for (size_t i = 0; i < ARRAY_SIZE(SKILLS); ++i)
			add_id(&l, SKILLS[i].id);
		break;
	case GEAR_K_ABILITY_TYPE:
		for (size_t i = 0; i < ARRAY_SIZE(TYPES); ++i)
			add_id(&l, TYPES[i].id);
		break;
	case GEAR_K_PET_ABILITY_TYPE:
		for (size_t i = 0; i < ARRAY_SIZE(PET_TYPES); ++i)
			add_id(&l, PET_TYPES[i]);
		break;
	case GEAR_K_AREA:
		add_areas(&l, now);
		break;
	case GEAR_K_TARGET_NAME:
		add_targets(&l, now);
		break;
	case GEAR_K_PET_NAME:
		add_pets(&l, now);
		break;
	default:
		if (gear_key_info(k->key)->kind != GEAR_NUMBER)
			add_words(&l, p, k);
	}
	return l.n;
}

int gear_same_name(int key, int32_t value, int32_t *out, int cap)
{
	char want[64], name[64];
	uint32_t count = 0;
	int n = 1;

	out[0] = value;
	if (gear_key_many(key) && key != GEAR_K_AUTO_PART)
		count = res_string_count("buffs.names", RES_LANG_EN);
	else if (key == GEAR_K_AREA)
		count = res_string_count("zones.names", RES_LANG_EN);
	gear_name(key, value, want, sizeof(want));
	for (uint32_t i = 1; i < count && n < cap; ++i) {
		if ((int32_t)i == value)
			continue;
		gear_name(key, (int32_t)i, name, sizeof(name));
		if (!strcmp(name, want))
			out[n++] = (int32_t)i;
	}
	return n;
}
