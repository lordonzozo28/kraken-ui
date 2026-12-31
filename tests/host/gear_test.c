/*
 * The gear rules (host/mods/gearrules.c), their files (gearfile.c) and
 * putting the gear on (gearwear.c). Run with a folder to write in.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../host/mods/gearcmd.h"
#include "../../host/mods/gearfile.h"
#include "../../host/mods/gearrules.h"
#include "../../host/mods/geartext.h"
#include "../../host/mods/gearwear.h"
#include "plat.h"

enum { MAIN = 0, HEAD = 4, HANDS = 6, LEGS = 7, NECK = 9, WAIST = 10 };
enum { SABOTEUR = 454, DOOM = 15 };

static int g_fail;
static struct gear_profile g_p, g_q;
static struct gear_error g_err;

#define CHECK(x)                                                               \
	do {                                                                   \
		if (!(x)) {                                                    \
			fprintf(stderr, "gear_test.c:%d: %s\n", __LINE__, #x); \
			g_fail = 1;                                            \
		}                                                              \
	} while (0)

static const char RDM[] =
	"gear 1\n"
	"on yes\n"
	"mode \"Melee\" \"Normal\" \"Accuracy\"\n"
	"set \"Idle\"\n\tmain 1\n\thead 2\n\tlegs 3\n"
	"set \"Moving\"\n\tlegs 4\n"
	"set \"Melee\"\n\tmain 5\n\thead 6\n\twaist 7\n"
	"set \"Accuracy\"\n\twaist 8\n"
	"set \"Enfeebling\"\n\thead 9\n\thands 10\n"
	"set \"Saboteur\"\n\thands 11 order 5 augs 512 1025\n"
	"set \"Obi\"\n\twaist 12\n"
	"set \"Doom\"\n\tneck 13\n\thead empty\n"
	"set \"Pet\"\n\thands 14\n"
	"rule \"Doom\" on\n\twhen any_time\n\tif buff is 15\n"
	"rule \"Idle\" on\n\twhen idle\n"
	"rule \"Moving\" on\n\twhen idle\n\tif moving is yes\n"
	"rule \"Melee\" on\n\twhen fighting\n"
	"rule \"Accuracy\" on\n\twhen fighting\n"
	"\tif mode \"Melee\" is \"Accuracy\"\n"
	"rule \"Enfeebling\" on\n\twhen casting\n\tif skill is 35\n"
	"rule \"Saboteur\" on\n\twhen casting\n\tif skill is 35\n"
	"\tif buff is 454\n"
	"rule \"Obi\" on\n\twhen casting\n\tif element_matches is day weather\n"
	"rule \"Pet\" on\n\twhen pet_acts\n";

static int parse(const char *text)
{
	return gear_parse(&g_p, text, strlen(text), &g_err);
}

static struct gear_result resolve(const struct gear_state *s)
{
	struct gear_result r;

	gear_resolve(&g_p, s, &r);
	return r;
}

static struct gear_state cast(int skill, int element)
{
	struct gear_state s = { .moment = GEAR_CASTING };

	gear_know(&s, GEAR_K_SKILL, skill);
	gear_know(&s, GEAR_K_ELEMENT, element);
	gear_know(&s, GEAR_K_ACTION, gear_action(GEAR_ACT_SPELL, 57));
	return s;
}

static void layers(void)
{
	struct gear_state s = { 0 };
	struct gear_result r;

	CHECK(!parse(RDM));
	r = resolve(&s);
	CHECK(r.slot[LEGS].id == 3 && r.by[LEGS] == 1);
	CHECK(r.slot[HANDS].kind == GEAR_LEAVE && r.by[HANDS] == -1);

	gear_know(&s, GEAR_K_MOVING, 1);
	r = resolve(&s);
	CHECK(r.slot[LEGS].id == 4 && r.slot[HEAD].id == 2);
	CHECK(r.fit[1] == GEAR_FITS && r.fit[2] == GEAR_FITS && !r.fit[3]);

	/* listed first, but worn last */
	s.buff[s.buffs++] = DOOM;
	r = resolve(&s);
	CHECK(r.slot[NECK].id == 13 && r.slot[HEAD].kind == GEAR_EMPTY);
	CHECK(r.by[HEAD] == 0);

	g_p.locks = 1 << NECK;
	s.blocked = 1 << HEAD;
	r = resolve(&s);
	CHECK(r.by[NECK] == -1 && r.by[HEAD] == -1 && r.by[LEGS] == 2);

	g_p.locks = 0;
	g_p.rule[2].on = 0;
	CHECK(resolve(&s).slot[LEGS].id == 3);
	g_p.on = 0;
	r = resolve(&s);
	CHECK(r.by[LEGS] == -1 && !r.fit[1]);
}

static void actions(void)
{
	struct gear_state s = cast(35, GEAR_ICE);
	struct gear_result r;

	CHECK(!parse(RDM));
	r = resolve(&s);
	CHECK(r.slot[HANDS].id == 10 && r.slot[MAIN].kind == GEAR_LEAVE);
	s.buff[s.buffs++] = SABOTEUR;
	r = resolve(&s);
	CHECK(r.slot[HANDS].id == 11 && r.slot[HANDS].order == 5);
	CHECK(r.slot[HEAD].id == 9);

	/* in a fight, the slots no casting rule has keep the melee gear */
	s.base = GEAR_FIGHTING;
	g_p.mode[0].now = 1;
	r = resolve(&s);
	CHECK(r.slot[MAIN].id == 5 && r.slot[HEAD].id == 9);
	CHECK(r.slot[WAIST].id == 8 && r.fit[4] == GEAR_UNDERNEATH);

	gear_know(&s, GEAR_K_DAY, GEAR_ICE);
	CHECK(resolve(&s).slot[WAIST].id == 12);
	gear_know(&s, GEAR_K_DAY, GEAR_FIRE);
	CHECK(resolve(&s).slot[WAIST].id == 8);
	gear_know(&s, GEAR_K_WEATHER, GEAR_ICE);
	CHECK(resolve(&s).slot[WAIST].id == 12);

	memset(&s, 0, sizeof(s));
	s.moment = GEAR_PET_ACTS;
	r = resolve(&s);
	CHECK(r.slot[HANDS].id == 14 && r.slot[LEGS].id == 3);
}

/* Whether "if <cond>" holds in s. -1 if it does not parse. */
static int holds(const char *cond, const struct gear_state *s)
{
	char text[512];

	snprintf(text, sizeof(text),
		 "gear 1\nmode \"M\" \"A\" \"B\" \"C\"\nset \"S\"\n"
		 "rule \"S\" on\nwhen idle\nif %s\n",
		 cond);
	if (parse(text))
		return -1;
	return gear_cond_holds(&g_p, &g_p.rule[0].cond[0], s);
}

static void conditions(void)
{
	struct gear_state s = { 0 };

	/* nothing is known: neither side holds */
	CHECK(holds("mpp under 50", &s) == 0);
	CHECK(holds("mpp over 50", &s) == 0);
	CHECK(holds("skill not 35", &s) == 0);
	CHECK(holds("pet_name not \"Ifrit\"", &s) == 0);
	CHECK(holds("element_matches not day", &s) == 0);
	CHECK(holds("action_kind not spell", &s) == 0);
	/* your own buffs, gear and modes always are */
	CHECK(holds("buff not 15 16", &s) == 1);
	CHECK(holds("worn main not 5", &s) == 1);
	CHECK(holds("mode \"M\" is \"A\" \"C\"", &s) == 1);
	CHECK(holds("mode \"M\" not \"A\" \"C\"", &s) == 0);

	gear_know(&s, GEAR_K_MPP, 50);
	CHECK(holds("mpp under 50", &s) == 0);
	CHECK(holds("mpp under 51", &s) == 1);
	CHECK(holds("mpp over 50", &s) == 0);

	s.buff[0] = s.buff[1] = 523;
	s.buffs = 2;
	CHECK(holds("buff is 15 523", &s) == 1);
	CHECK(holds("buff not 15 523", &s) == 0);
	CHECK(holds("buff_count 523 over 1", &s) == 1);
	CHECK(holds("buff_count 523 over 2", &s) == 0);

	/* a buff that is not on, or whose time is unknown, never holds */
	CHECK(holds("buff_time 33 under 10", &s) == 0);
	CHECK(holds("buff_time 33 over 10", &s) == 0);
	s.buff_left[0] = s.buff_left[1] = -1;
	CHECK(holds("buff_time 523 under 10", &s) == 0);
	/* of two copies, the one that lasts longest counts */
	s.buff_left[1] = 9;
	CHECK(holds("buff_time 523 under 10", &s) == 1);
	s.buff_left[0] = 30;
	CHECK(holds("buff_time 523 under 10", &s) == 0);
	CHECK(holds("buff_time 523 over 29", &s) == 1);
	s.buff_left[0] = GEAR_NO_END;
	CHECK(holds("buff_time 523 over 600", &s) == 1);
	/* two ids with one name */
	s.buff[0] = 580;
	s.buff_like[0] = 33;
	CHECK(holds("buff_count 33 over 0", &s) == 1);
	CHECK(holds("buff_time 580 over 600", &s) == 1);
	CHECK(holds("buff_time 33 over 600", &s) == 1);
	CHECK(holds("buff_count 0 over 0", &s) == 0);

	CHECK(holds("target_buff not 15", &s) == 0);
	CHECK(holds("party_buff not 15", &s) == 0);
	CHECK(holds("automaton_attachment not 8450", &s) == 0);
	gear_know(&s, GEAR_K_TARGET_BUFF, 1);
	gear_know(&s, GEAR_K_PARTY_BUFF, 1);
	gear_know(&s, GEAR_K_AUTO_PART, 1);
	CHECK(holds("target_buff not 15", &s) == 1);
	s.target_buff[s.target_buffs++] = 15;
	s.party_buff[s.party_buffs++] = 2;
	s.attachment[s.attachments++] = 8450;
	CHECK(holds("target_buff is 15 2", &s) == 1);
	CHECK(holds("party_buff is 15", &s) == 0);
	CHECK(holds("party_buff not 15 2", &s) == 0);
	CHECK(holds("automaton_attachment is 8450", &s) == 1);

	gear_know(&s, GEAR_K_INDI, 0);
	CHECK(holds("indi is no", &s) == 1);
	CHECK(holds("indi_enemy is no", &s) == 0);

	gear_know(&s, GEAR_K_MP, 100);
	CHECK(holds("mp_after under 50", &s) == 0);
	gear_know(&s, GEAR_K_MP_COST, 60);
	CHECK(holds("mp_after under 50", &s) == 1);
	CHECK(holds("mpp_after under 50", &s) == 0);
	s.max_mp = 400;
	CHECK(holds("mpp_after under 11", &s) == 1);
	CHECK(holds("mpp_after under 10", &s) == 0);

	gear_know(&s, GEAR_K_ACTION, gear_action(GEAR_ACT_ABILITY, 57));
	CHECK(holds("action is spell 57", &s) == 0);
	CHECK(holds("action is spell 57 ability 57", &s) == 1);
	CHECK(holds("action_kind is ability", &s) == 1);

	gear_know(&s, GEAR_K_TARGET, 1 << GEAR_T_PLAYER | 1 << GEAR_T_PARTY);
	CHECK(holds("target is party", &s) == 1);
	CHECK(holds("target is player", &s) == 1);
	CHECK(holds("target not enemy npc", &s) == 1);
	CHECK(holds("target not player", &s) == 0);

	strcpy(s.pet_name, "Ifrit");
	CHECK(holds("pet_name is \"Shiva\" \"Ifrit\"", &s) == 1);
	CHECK(holds("pet_name not \"Shiva\"", &s) == 1);

	s.worn[MAIN] = 5;
	CHECK(holds("worn main is 4 5", &s) == 1);
	gear_know(&s, GEAR_K_SUB_JOB, 13);
	CHECK(holds("sub_job is nin", &s) == 1);
	gear_know(&s, GEAR_K_WEATHER, GEAR_CLEAR);
	CHECK(holds("weather is clear", &s) == 1);

	gear_know(&s, GEAR_K_CLOCK, 17 * 60);
	CHECK(holds("time is day", &s) == 1);
	CHECK(holds("time is dusk_to_dawn", &s) == 1);
	gear_know(&s, GEAR_K_CLOCK, 18 * 60);
	CHECK(holds("time is day", &s) == 0);
	CHECK(holds("time is night", &s) == 1);
	gear_know(&s, GEAR_K_CLOCK, 6 * 60);
	CHECK(holds("time is day", &s) == 1);
	CHECK(holds("time is dusk_to_dawn", &s) == 1);
	gear_know(&s, GEAR_K_CLOCK, 7 * 60);
	CHECK(holds("time is dusk_to_dawn", &s) == 0);
}

static void bad(const char *text, int line)
{
	if (!parse(text) || g_err.line != line || !g_err.what[0]) {
		fprintf(stderr, "gear_test: want an error on line %d of:\n%s\n",
			line, text);
		g_fail = 1;
	}
	CHECK(g_p.broken && !g_p.on && !g_p.rules && !g_p.sets);
}

#define SET "gear 1\nset \"S\"\n"
#define RULE SET "rule \"S\" on\nwhen idle\n"

static void errors(void)
{
	bad("", 0);
	bad("hello\n", 1);
	bad("gear 2\n", 1);
	bad(SET "head 1\nhead 2\n", 4);
	bad(SET "head 0\n", 3);
	bad(SET "head 70000\n", 3);
	bad(SET "head 1 augs\n", 3);
	bad(SET "head 1 augs 1 2 3 4 5 6\n", 3);
	bad(SET "head 1 purple\n", 3);
	bad(SET "hat 1\n", 3);
	bad(SET "set \"S\"\n", 3);
	bad("gear 1\nset \"\"\n", 2);
	bad("gear 1\nset \"S\n", 2);
	bad("gear 1\nset S\n", 2);
	bad("gear 1\nmode \"M\"\n", 2);
	bad("gear 1\nwhen idle\n", 2);
	bad(SET "rule \"T\" on\n", 3);
	bad(SET "rule \"S\" on\n", 3);
	bad(SET "rule \"S\" on\nwhen lunch\n", 4);
	bad(RULE "when casting\n", 5);
	bad(RULE "if luck over 7\n", 5);
	bad(RULE "if mpp is 50\n", 5);
	bad(RULE "if mpp under 50 60\n", 5);
	bad(RULE "if mpp under\n", 5);
	bad(RULE "if mpp under 5x\n", 5);
	bad(RULE "if moving is maybe\n", 5);
	bad(RULE "if skill under 5\n", 5);
	bad(RULE "if buff is\n", 5);
	bad(RULE "if buff is 1 2 3 4 5 6 7 8 9\n", 5);
	bad(RULE "if mode \"M\" is \"A\"\n", 5);
	bad(RULE "if action is spell\n", 5);
	bad(RULE "if pet_name is Ifrit\n", 5);
}

static void files(const char *dir)
{
	char path[512];
	PlatFile *f;
	char *a, *b;

	CHECK(!parse(RDM));
	a = gear_format(&g_p);
	CHECK(a && !gear_parse(&g_q, a, strlen(a), &g_err));
	CHECK(!memcmp(&g_p, &g_q, sizeof(g_p)));
	b = gear_format(&g_q);
	CHECK(a && b && !strcmp(a, b));
	free(a);
	free(b);

	/* a file edited in a Windows editor */
	CHECK(!parse("\xef\xbb\xbfgear 1\r\n\r\nset \"S\"\r\n\thead 1\r\n"));
	CHECK(g_p.sets == 1 && g_p.set[0].slot[HEAD].id == 1);

	CHECK(gear_path(path, sizeof(path), dir, "Vael", 7, 0) == -1);
	CHECK(gear_path(path, sizeof(path), dir, "Vael", 7, 23) == -1);
	CHECK(gear_path(path, 10, dir, "Vael", 7, 5) == -1);
	CHECK(!gear_path(path, sizeof(path), dir, "Vael", 7, 5));
	CHECK(strstr(path, "/gear/Vael_7/rdm.txt"));
	plat_unlink(path);
	CHECK(gear_load(&g_p, path, &g_err) == GEAR_NO_FILE);
	CHECK(g_p.on && !g_p.broken);

	CHECK(!parse(RDM));
	CHECK(!gear_save(&g_p, path));
	CHECK(!gear_save(&g_p, path)); /* over the first */
	CHECK(gear_load(&g_q, path, &g_err) == GEAR_LOADED);
	CHECK(!memcmp(&g_p, &g_q, sizeof(g_p)));

	/* a rule that never fits any moment could not be read back */
	g_p.rule[0].when = 0;
	CHECK(gear_save(&g_p, path));
	CHECK(gear_load(&g_q, path, &g_err) == GEAR_LOADED);

	f = plat_file_open(path, PLAT_WRITE | PLAT_TRUNCATE);
	CHECK(f && plat_file_write(f, "gear 1\noops\n", 12) == 12);
	if (f)
		plat_file_close(f);
	CHECK(gear_load(&g_q, path, &g_err) == GEAR_BAD_FILE);
	CHECK(g_err.line == 2);
	CHECK(gear_save(&g_q, path)); /* the player's file stays */
	plat_unlink(path);
}

static void editing(void)
{
	struct gear_cond c = { .key = GEAR_K_MODE, .count = 1 };
	int s, m;

	CHECK(!parse(RDM));
	CHECK(gear_set_add(&g_p, "Idle") == -1);
	CHECK(gear_set_add(&g_p, "a \"b\"") == -1);
	s = gear_set_find(&g_p, "Moving");
	CHECK(gear_set_uses(&g_p, s) == 1);
	CHECK(gear_set_delete(&g_p, s) == -1);
	gear_rule_delete(&g_p, 2);
	CHECK(!gear_set_delete(&g_p, s));
	/* the later rules still point at their own sets */
	CHECK(!strcmp(g_p.set[g_p.rule[2].set].name, "Melee"));
	CHECK(!strcmp(g_p.set[g_p.rule[7].set].name, "Pet"));

	gear_rule_move(&g_p, 0, 2);
	CHECK(!strcmp(g_p.set[g_p.rule[0].set].name, "Idle"));
	CHECK(!strcmp(g_p.set[g_p.rule[2].set].name, "Doom"));
	gear_rule_move(&g_p, 2, 0);
	CHECK(!strcmp(g_p.set[g_p.rule[0].set].name, "Doom"));
	CHECK(!strcmp(g_p.set[g_p.rule[1].set].name, "Idle"));

	m = gear_mode_add(&g_p, "Casting");
	CHECK(m == 1 && !gear_mode_value_add(&g_p, m, "Resistant"));
	c.arg = (uint16_t)m;
	CHECK(gear_rule_cond_add(&g_p, 0, &c) == 1);
	CHECK(gear_mode_uses(&g_p, 0) == 1);
	CHECK(gear_mode_delete(&g_p, 0) == -1);
	gear_rule_delete(&g_p, 3);
	CHECK(!gear_mode_delete(&g_p, 0));
	CHECK(g_p.rule[0].cond[1].arg == 0);
	CHECK(!strcmp(g_p.mode[0].name, "Casting"));

	gear_init(&g_p);
	CHECK(gear_rule_add(&g_p, 1, 0) == -1); /* no set yet */
	for (int i = 0; i < GEAR_SETS; ++i) {
		char name[16];

		snprintf(name, sizeof(name), "Set %d", i);
		CHECK(gear_set_add(&g_p, name) == i);
	}
	CHECK(gear_set_add(&g_p, "More") == -1);
	for (int i = 0; i < GEAR_RULES; ++i)
		CHECK(gear_rule_add(&g_p, 1, 0) == i);
	CHECK(gear_rule_add(&g_p, 1, 0) == -1);
}

/* Damaged files must be refused or read, never crash. */
static void damage(void)
{
	static char text[sizeof(RDM)];
	const size_t n = sizeof(RDM) - 1;

	srand(1);
	for (int i = 0; i < 20000; ++i) {
		size_t cut = (size_t)rand() % n + 1;

		memcpy(text, RDM, n);
		for (int k = rand() % 4; k >= 0; --k)
			text[(size_t)rand() % n] = (char)(rand() % 256);
		if (!gear_parse(&g_p, text, cut, &g_err)) {
			char *s = gear_format(&g_p);

			CHECK(s && !gear_parse(&g_q, s, strlen(s), &g_err));
			free(s);
		}
	}
}

/* One item of a plan's list. */
static struct gear_item item(int id, uint32_t slots, int bag, int index)
{
	return (struct gear_item){ .id = (uint16_t)id,
				   .slots = (uint16_t)slots,
				   .bag = (uint8_t)bag,
				   .index = (uint8_t)index };
}

static int g_changes;
static struct gear_change g_change[GEAR_CHANGES];
static uint16_t g_missing;

/* Plans, checks what the server would refuse, and wears the result. */
static void plan(const struct gear_piece *want, const struct gear_item *items,
		 int n, struct gear_place *worn, uint16_t skip)
{
	g_changes = gear_plan(want, items, n, worn, skip, g_change, &g_missing);
	CHECK(g_changes <= GEAR_CHANGES);
	for (int i = 0; i < g_changes; ++i) {
		const struct gear_change *c = &g_change[i];

		CHECK(!(skip >> c->slot & 1));
		for (int s = 0; c->to.index && s < GEAR_SLOTS; ++s)
			CHECK(worn[s].index != c->to.index ||
			      worn[s].bag != c->to.bag);
		worn[c->slot] = c->to;
	}
}

static int is_change(int i, int slot, int bag, int index)
{
	return i < g_changes && g_change[i].slot == slot &&
	       g_change[i].to.bag == bag && g_change[i].to.index == index;
}

static void wear(void)
{
	enum { EAR1 = 11, EAR2, RING1, RING2 };
	const uint32_t RINGS = 1u << RING1 | 1u << RING2;
	struct gear_piece want[GEAR_SLOTS] = { 0 };
	struct gear_place worn[GEAR_SLOTS] = { 0 };
	struct gear_item it[4];

	/* two rings change places: one comes off first */
	it[0] = item(100, RINGS, 8, 1);
	it[1] = item(200, RINGS, 8, 2);
	worn[RING1] = (struct gear_place){ 8, 1 };
	worn[RING2] = (struct gear_place){ 8, 2 };
	want[RING1] = (struct gear_piece){ .kind = GEAR_ITEM, .id = 200 };
	want[RING2] = (struct gear_piece){ .kind = GEAR_ITEM, .id = 100 };
	plan(want, it, 2, worn, 0);
	CHECK(g_changes == 3 && !g_missing);
	CHECK(is_change(0, RING2, 8, 0));
	CHECK(is_change(1, RING1, 8, 2) && is_change(2, RING2, 8, 1));
	plan(want, it, 2, worn, 0);
	CHECK(g_changes == 0);

	/* one copy for two slots stays where it is */
	want[RING1].id = want[RING2].id = 100;
	plan(want, it, 1, worn, 0);
	CHECK(g_changes == 0 && g_missing == 1u << RING1);

	/* the slot that names an augment gets that copy */
	it[1] = item(100, RINGS, 9, 7);
	it[0].augs = 2;
	it[0].aug[0] = 512;
	it[0].aug[1] = 1025;
	want[RING2].augs = 0;
	want[RING1].augs = 1;
	want[RING1].aug[0] = 1025;
	plan(want, it, 2, worn, 0);
	CHECK(!g_missing && worn[RING1].index == 1 && worn[RING2].index == 7);

	/* a locked slot keeps its ring, and nobody takes it */
	want[RING1].augs = 0;
	want[RING1].id = 100;
	want[RING2] = (struct gear_piece){ .kind = GEAR_ITEM, .id = 100 };
	worn[RING2].index = 0;
	plan(want, it, 1, worn, 1u << RING1);
	CHECK(g_changes == 0 && g_missing == 1u << RING2);

	/* order first, then slots, and what comes off last */
	memset(want, 0, sizeof(want));
	memset(worn, 0, sizeof(worn));
	it[0] = item(1, 1u << MAIN, 0, 1);
	it[1] = item(2, 1u << HEAD, 0, 2);
	it[2] = item(3, 1u << WAIST, 0, 3);
	worn[EAR1] = (struct gear_place){ 10, 9 };
	want[MAIN] = (struct gear_piece){ .kind = GEAR_ITEM, .id = 1 };
	want[HEAD] = (struct gear_piece){ .kind = GEAR_ITEM, .id = 2 };
	want[WAIST] =
		(struct gear_piece){ .kind = GEAR_ITEM, .id = 3, .order = 5 };
	want[EAR1].kind = want[EAR2].kind = GEAR_EMPTY;
	plan(want, it, 3, worn, 0);
	CHECK(g_changes == 4);
	CHECK(g_change[0].slot == WAIST && g_change[1].slot == MAIN);
	CHECK(g_change[2].slot == HEAD && is_change(3, EAR1, 10, 0));

	/* an item only goes where it can */
	want[HEAD].id = 1;
	plan(want, it, 3, worn, 0);
	CHECK(g_changes == 0 && g_missing == 1u << HEAD);
}

static void augments(void)
{
	uint8_t x[GEAR_EXTRA] = { 0 };
	uint16_t a[GEAR_AUGS];
	struct gear_piece want = {
		.kind = GEAR_ITEM, .id = 5, .augs = 2, .aug = { 7, 7 }
	};
	struct gear_item has = { .id = 5, .augs = 2, .aug = { 7, 9 } };

	CHECK(gear_item_augs(x, a) == 0);
	x[0] = 2;
	x[2] = 0x01;
	x[3] = 0x10;
	x[6] = 0x22;
	x[10] = 0x33;
	CHECK(gear_item_augs(x, a) == 3);
	CHECK(a[0] == 0x1001 && a[1] == 0x22 && a[2] == 0x33);
	x[1] = 0x40; /* a trial number, not an augment */
	CHECK(gear_item_augs(x, a) == 2);
	x[1] = 0x23;
	x[2] = 0x3e; /* path C, some rank */
	CHECK(gear_item_augs(x, a) == 1 && a[0] == 3);
	x[1] = 0x83;
	x[4] = 0x01;
	CHECK(gear_item_augs(x, a) == 1 && a[0] == 2);
	x[1] = 0x08;
	CHECK(gear_item_augs(x, a) == 0);

	CHECK(!gear_item_is(&want, &has)); /* both, not one twice */
	has.aug[1] = 7;
	CHECK(gear_item_is(&want, &has));
	has.id = 6;
	CHECK(!gear_item_is(&want, &has));
}

static void packets(void)
{
	struct gear_change c[GEAR_CHANGES];
	uint8_t p[GEAR_PACKETS + 1];

	for (int i = 0; i < GEAR_CHANGES; ++i)
		c[i] = (struct gear_change){ (uint8_t)(i % GEAR_SLOTS),
					     { 8, (uint8_t)(i + 1) } };
	CHECK(gear_packets(c, 0, 1, p) == 0);
	CHECK(gear_packets(c, 8, 0, p) == 64);
	CHECK(p[8] == 0x50 && p[9] == 2 << 1);
	CHECK(p[12] == 2 && p[13] == 1 && p[14] == 8);
	CHECK(gear_packets(c, 9, 0, p) == 72);
	CHECK(p[0] == 0x51 && p[1] == 18 << 1 && p[4] == 9);
	CHECK(p[12] == 2 && p[13] == 1 && p[14] == 8 && p[15] == 0);
	CHECK(gear_packets(c, 1, 1, p) == 72);
	p[GEAR_PACKETS] = 0xaa;
	CHECK(gear_packets(c, 17, 1, p) == 144);
	CHECK(p[4] == 16 && p[76] == 1 && p[80] == 17);
	CHECK(gear_packets(c, GEAR_CHANGES, 1, p) == 144);
	CHECK(p[GEAR_PACKETS] == 0xaa);
}

/* A slot sends its piece every 2 s, if it may. Returns the packets. */
static int send_for(struct gear_tries *t, const struct gear_piece *p,
		    uint64_t *now, int seconds)
{
	int sent = 0;

	for (int i = 0; i < seconds; i += 2, *now += 2000) {
		if (gear_resting(t, p, *now))
			continue;
		gear_tried(t, p, *now);
		++sent;
	}
	return sent;
}

static void refused(void)
{
	struct gear_piece a = { .kind = GEAR_ITEM, .id = 1 }, b = a;
	struct gear_tries t = { 0 };
	uint64_t now = 1000000;

	/* three tries, then a rest from that piece alone */
	CHECK(send_for(&t, &a, &now, 30) == 3);
	b.id = 2;
	CHECK(!gear_resting(&t, &b, now));
	CHECK(send_for(&t, &a, &now, 30) == 3);

	/* taken off again at once, over and over */
	memset(&t, 0, sizeof(t));
	for (int i = 0; i < 3; ++i, now += 2000) {
		gear_tried(&t, &a, now);
		gear_worn(&t, &a, now + 500);
		gear_worn(&t, &a, now + 1500);
	}
	CHECK(gear_resting(&t, &a, now));

	/* sets that change all the time are not refusals */
	memset(&t, 0, sizeof(t));
	for (int i = 0; i < 20; ++i, now += 500) {
		CHECK(!gear_resting(&t, i & 1 ? &a : &b, now));
		gear_tried(&t, i & 1 ? &a : &b, now);
	}
	/* nor is a piece that stays on for a while each time */
	for (int i = 0; i < 20; ++i, now += 10000) {
		CHECK(!gear_resting(&t, &a, now));
		gear_tried(&t, &a, now);
		gear_worn(&t, &a, now + 1000);
		gear_worn(&t, &a, now + 6000);
	}
}

static int random_to(int n)
{
	static uint32_t seed = 1;

	seed = seed * 1103515245u + 12345u;
	return (int)(seed >> 16) % n;
}

/* Random gear, wants and locks: every plan gets what it can in one go. */
static void many_plans(void)
{
	for (int round = 0; round < 200000; ++round) {
		struct gear_piece want[GEAR_SLOTS] = { 0 };
		struct gear_place worn[GEAR_SLOTS] = { 0 };
		struct gear_item it[24];
		uint16_t skip, missing;

		for (int i = 0; i < 24; ++i) {
			it[i] = item(1 + random_to(6), 0xffff, 8 + random_to(2),
				     i + 1);
			it[i].augs = (uint8_t)(random_to(2));
			it[i].aug[0] = (uint16_t)(1 + random_to(2));
		}
		for (int s = 0; s < GEAR_SLOTS; ++s) {
			want[s].kind = (uint8_t)(random_to(3));
			want[s].id = (uint16_t)(1 + random_to(7));
			want[s].augs = (uint8_t)(random_to(2));
			want[s].aug[0] = (uint16_t)(1 + random_to(2));
			want[s].order = (int8_t)(random_to(3) - 1);
			if (random_to(2)) {
				worn[s].bag = it[s].bag;
				worn[s].index = it[s].index;
			}
		}
		skip = (uint16_t)(1u << random_to(16) | 1u << random_to(16));
		plan(want, it, 24, worn, skip);
		missing = g_missing;
		for (int s = 0; s < GEAR_SLOTS; ++s) {
			if (skip >> s & 1 || missing >> s & 1)
				continue;
			if (want[s].kind == GEAR_EMPTY)
				CHECK(!worn[s].index);
			if (want[s].kind == GEAR_ITEM)
				CHECK(worn[s].index &&
				      gear_item_is(&want[s],
						   &it[worn[s].index - 1]));
		}
		plan(want, it, 24, worn, skip);
		CHECK(g_changes == 0 && g_missing == missing);
		if (g_fail)
			return;
	}
}

/* --- names and words ------------------------------------------------------ */

static void steps(void)
{
	char longest[GEAR_NAME + 1];

	CHECK(!parse(RDM));
	CHECK(gear_set_rename(&g_p, 0, "Moving") == -1);
	CHECK(gear_set_rename(&g_p, 0, "") == -1);
	CHECK(gear_set_rename(&g_p, 0, "a\"b") == -1);
	CHECK(gear_set_rename(&g_p, 99, "New") == -1);
	CHECK(gear_set_rename(&g_p, 0, "Idle") == 0);
	CHECK(gear_set_rename(&g_p, 0, "Standing") == 0);
	CHECK(gear_set_find(&g_p, "Standing") == 0);
	CHECK(gear_set_find(&g_p, "Idle") == -1);
	memset(longest, 'x', sizeof(longest));
	longest[GEAR_NAME] = 0;
	CHECK(gear_set_rename(&g_p, 0, longest) == -1);
	longest[GEAR_NAME - 1] = 0;
	CHECK(gear_set_rename(&g_p, 0, longest) == 0);

	/* rules 1 and 2 are idle, 5, 6 and 7 casting */
	CHECK(gear_rule_step(&g_p, 1, GEAR_IDLE, -1) == 1);
	CHECK(gear_rule_step(&g_p, 1, GEAR_IDLE, 1) == 2);
	CHECK(gear_rule_step(&g_p, 2, GEAR_IDLE, 1) == 2);
	CHECK(gear_rule_step(&g_p, 7, GEAR_CASTING, -1) == 6);
	CHECK(gear_rule_step(&g_p, 0, GEAR_CASTING, 1) == 5);
	CHECK(gear_rule_step(&g_p, -1, GEAR_CASTING, 1) == -1);
}

static void modes(void)
{
	static const char TEXT[] =
		"gear 1\n"
		"on yes\n"
		"mode \"Melee\" \"Normal\" \"Mid\" \"High\"\n"
		"mode \"Cast\" \"A\" \"B\"\n"
		"set \"S\"\n"
		"\tmain 1\n"
		"rule \"S\" on\n"
		"\twhen idle\n"
		"\tif mode \"Melee\" is \"High\"\n";
	struct gear_state s = { .moment = GEAR_IDLE };
	struct gear_mode *m = &g_p.mode[0];

	CHECK(!parse(TEXT));
	CHECK(gear_mode_rename(&g_p, 0, "Cast") == -1);
	CHECK(gear_mode_rename(&g_p, 2, "New") == -1);
	CHECK(!gear_mode_rename(&g_p, 0, "Hits"));
	CHECK(gear_mode_find(&g_p, "Hits") == 0);
	CHECK(gear_mode_value_rename(&g_p, 0, 1, "High") == -1);
	CHECK(gear_mode_value_rename(&g_p, 0, 3, "New") == -1);
	CHECK(!gear_mode_value_rename(&g_p, 0, 1, "Middle"));
	CHECK(gear_mode_value_uses(&g_p, 0, 2) == 1);
	CHECK(gear_mode_value_uses(&g_p, 0, 1) == 0);
	CHECK(gear_mode_value_uses(&g_p, 1, 2) == 0);
	CHECK(gear_mode_value_delete(&g_p, 0, 2) == -1);

	/* the rule and the value on now follow a value that moves */
	m->now = 2;
	CHECK(resolve(&s).by[0] == 0);
	CHECK(!gear_mode_value_delete(&g_p, 0, 0));
	CHECK(m->count == 2 && m->now == 1);
	CHECK(!strcmp(m->value[1], "High"));
	CHECK(resolve(&s).by[0] == 0);
	g_p.locks = GEAR_WEAPONS;
	CHECK(resolve(&s).by[0] == -1);
	g_p.locks = 0;
	m->now = 0;
	CHECK(resolve(&s).by[0] == -1);
	CHECK(!gear_mode_value_delete(&g_p, 0, 0));
	CHECK(m->now == 0 && m->count == 1);
	CHECK(gear_mode_value_delete(&g_p, 1, 0) == 0);
	CHECK(gear_mode_value_delete(&g_p, 1, 0) == -1);
}

/* Runs a /gear line of words with no spaces in them. */
static char g_say[GEAR_SAY];
static int g_worn_set;
static enum gear_ask run(const char *line)
{
	char w[GEAR_WORDS][256], copy[256];
	int n = 0;

	snprintf(copy, sizeof(copy), "%s", line);
	for (char *t = strtok(copy, " "); t; t = strtok(NULL, " "))
		snprintf(w[n++], sizeof(w[0]), "%s", t);
	g_worn_set = -1;
	return gear_command(&g_p, w, n, &g_worn_set, g_say);
}

static void import(void)
{
	static struct gear_set from;
	static const char LONG[] = "\xe3\x82\xa2\xe3\x82\xa2\xe3\x82\xa2"
				   "\xe3\x82\xa2\xe3\x82\xa2\xe3\x82\xa2"
				   "\xe3\x82\xa2\xe3\x82\xa2\xe3\x82\xa2"
				   "\xe3\x82\xa2\xe3\x82\xa2\xe3\x82\xa2"
				   "\xe3\x82\xa2\xe3\x82\xa2\xe3\x82\xa2";
	int i;

	gear_init(&g_p);
	from.slot[HEAD].kind = GEAR_ITEM;
	from.slot[HEAD].id = 77;
	strcpy(from.name, "A \"b\"  ");
	i = gear_set_import(&g_p, &from);
	CHECK(i == 0 && !strcmp(g_p.set[0].name, "A 'b'"));
	CHECK(g_p.set[0].slot[HEAD].id == 77);
	i = gear_set_import(&g_p, &from);
	CHECK(i == 1 && !strcmp(g_p.set[1].name, "A 'b' 2"));
	strcpy(from.name, "  ");
	i = gear_set_import(&g_p, &from);
	CHECK(i == 2 && !strcmp(g_p.set[2].name, "Set"));
	/* fifteen letters of three bytes: cut to whole letters */
	strcpy(from.name, LONG);
	while (g_p.sets < GEAR_SETS) {
		i = gear_set_import(&g_p, &from);
		CHECK(i == g_p.sets - 1 && gear_name_ok(g_p.set[i].name));
	}
	CHECK(!strncmp(g_p.set[3].name, LONG, 42) && !g_p.set[3].name[42]);
	CHECK(gear_set_import(&g_p, &from) == -1);
}

static void failing(void)
{
	struct gear_state s = cast(35, GEAR_ICE);

	CHECK(!parse(RDM));
	CHECK(gear_rule_fails(&g_p, &g_p.rule[1], &s) == -1);
	CHECK(gear_rule_fails(&g_p, &g_p.rule[5], &s) == -1);
	CHECK(gear_rule_fails(&g_p, &g_p.rule[6], &s) == 1);
	s = cast(36, GEAR_ICE);
	CHECK(gear_rule_fails(&g_p, &g_p.rule[6], &s) == 0);
}

static void commands(void)
{
	gear_init(&g_p);
	gear_mode_add(&g_p, "Melee");
	gear_mode_value_add(&g_p, 0, "Normal");
	gear_mode_value_add(&g_p, 0, "Acc");
	gear_mode_value_add(&g_p, 0, "Next");
	gear_set_add(&g_p, "TP");

	CHECK(run("") == GEAR_ASK_OPEN && !g_say[0]);
	CHECK(run("reload") == GEAR_ASK_RELOAD);
	CHECK(run("ON") == GEAR_ASK_ON && run("off") == GEAR_ASK_OFF);
	CHECK(run("flip") == GEAR_ASK_OFF);
	g_p.on = 0;
	CHECK(run("flip") == GEAR_ASK_ON);

	run("mode melee");
	CHECK(g_p.mode[0].now == 1 && !strcmp(g_say, "Melee: Acc."));
	run("mode Melee NORMAL");
	CHECK(g_p.mode[0].now == 0);
	run("mode Melee back");
	CHECK(g_p.mode[0].now == 2);
	run("mode Melee");
	CHECK(g_p.mode[0].now == 0);
	/* a value named as a word is that value */
	run("mode Melee next");
	CHECK(g_p.mode[0].now == 2);
	run("mode Melee wrong");
	CHECK(g_p.mode[0].now == 2 && strstr(g_say, "no value"));
	run("mode Wrong");
	CHECK(strstr(g_say, "no mode"));
	run("mode");
	CHECK(g_say[0]);

	run("lock weapons");
	CHECK(g_p.locks == GEAR_WEAPONS);
	run("lock ammo back");
	CHECK(g_p.locks == (GEAR_WEAPONS | 1 << 3 | 1 << 15));
	run("unlock main");
	CHECK(!strcmp(g_say, "Main is free."));
	CHECK(g_p.locks == (6 | 1 << 3 | 1 << 15));
	run("flip weapons"); /* one was free: all get locked */
	CHECK((g_p.locks & GEAR_WEAPONS) == GEAR_WEAPONS);
	run("flip weapons");
	CHECK(!(g_p.locks & GEAR_WEAPONS));
	run("lock main elbow"); /* a wrong word changes nothing */
	CHECK(!(g_p.locks & 1) && strstr(g_say, "elbow"));
	run("lock all");
	CHECK(g_p.locks == 0xffff);
	run("unlock all");
	CHECK(!g_p.locks);
	run("lock");
	CHECK(!g_p.locks && g_say[0]);

	CHECK(run("wear tp") == GEAR_ASK_WEAR && g_worn_set == 0);
	CHECK(run("wear x") == GEAR_ASK_NOTHING && g_say[0]);
	CHECK(run("dance") == GEAR_ASK_NOTHING && strstr(g_say, "/gear on"));
}

static void test_name(int key, int32_t value, char *out, size_t n)
{
	if (key != GEAR_K_WORN && (value == 33 || value == 580))
		snprintf(out, n, "Haste");
	else
		snprintf(out, n, "<%d>", value & 0xffff);
}

static int reads(const char *cond, const char *want)
{
	char text[256], got[256];

	snprintf(text, sizeof(text),
		 "gear 1\non yes\nmode \"Melee\" \"Normal\" \"Accuracy\"\n"
		 "set \"A\"\nrule \"A\" on\n\twhen idle\n%s",
		 cond);
	if (parse(text)) {
		fprintf(stderr, "%s: %s\n", cond, g_err.what);
		return 0;
	}
	gear_rule_text(&g_p, &g_p.rule[0], test_name, got, sizeof(got));
	if (strcmp(got, want) != 0)
		fprintf(stderr, "%s: \"%s\", not \"%s\"\n", cond, got, want);
	return !strcmp(got, want);
}

static void words(void)
{
	struct gear_state s = { 0 };
	struct gear_cond c = { .key = GEAR_K_TP };
	char got[64];

	CHECK(reads("", "Always"));
	CHECK(reads("\tif mpp under 50\n", "MP % under 50"));
	CHECK(reads("\tif target_distance over 155\n",
		    "Target distance over 15.5"));
	CHECK(reads("\tif clock over 1085\n", "Clock over 18:05"));
	CHECK(reads("\tif moving is yes\n", "Moving"));
	CHECK(reads("\tif moving not yes\n", "Not moving"));
	CHECK(reads("\tif pet is no\n", "No pet is out"));
	CHECK(reads("\tif buff is 33 580 15\n", "Haste or <15> is on me"));
	CHECK(reads("\tif buff not 15\n", "<15> is not on me"));
	CHECK(reads("\tif buff_time 33 under 10\n",
		    "Haste has under 10 s left"));
	CHECK(reads("\tif target_buff is 15\n", "<15> is on my target"));
	CHECK(reads("\tif party_buff not 33 580\n",
		    "Haste is on no party member"));
	CHECK(reads("\tif indi is no\n", "No Indi spell is on me"));
	CHECK(reads("\tif indi_enemy not yes\n",
		    "The Indi spell on me helps allies"));
	CHECK(reads("\tif indi_element is wind\n",
		    "Indi spell's element is Wind"));
	CHECK(reads("\tif automaton_frame is 8226\n",
		    "Automaton frame is <8226>"));
	CHECK(reads("\tif automaton_attachment not 8450 8451\n",
		    "Automaton does not have <8450> or <8451>"));
	CHECK(reads("\tif target is party self\n",
		    "Target is Party or Myself"));
	CHECK(reads("\tif target not enemy\n", "Target is not Enemy"));
	CHECK(reads("\tif element_matches is day weather\n",
		    "Element matches Day or Weather"));
	CHECK(reads("\tif mode \"Melee\" is \"Accuracy\"\n",
		    "Melee mode is Accuracy"));
	CHECK(reads("\tif day is thunder\n\tif hpp under 25\n",
		    "Day is Lightningday, and HP % under 25"));

	gear_now_text(&g_p, &c, &s, test_name, got, sizeof(got));
	CHECK(!strcmp(got, "nothing now"));
	gear_know(&s, GEAR_K_TP, 640);
	gear_now_text(&g_p, &c, &s, test_name, got, sizeof(got));
	CHECK(!strcmp(got, "now 640"));
	c.key = GEAR_K_TARGET;
	gear_know(&s, GEAR_K_TARGET, 1 << GEAR_T_SELF | 1 << GEAR_T_PLAYER);
	gear_now_text(&g_p, &c, &s, test_name, got, sizeof(got));
	CHECK(!strcmp(got, "now Myself, Player"));
	c.key = GEAR_K_BUFF_TIME;
	c.arg = 33;
	s.buffs = 1;
	s.buff[0] = 33;
	s.buff_left[0] = GEAR_NO_END;
	gear_now_text(&g_p, &c, &s, test_name, got, sizeof(got));
	CHECK(!strcmp(got, "now without end"));
	c.key = GEAR_K_BUFF;
	s.buffs = 3;
	gear_now_text(&g_p, &c, &s, test_name, got, sizeof(got));
	CHECK(!strcmp(got, "now 3 on"));

	/* a text too long for its room stays whole words, and in bounds */
	CHECK(!parse(RDM));
	for (size_t n = 1; n < sizeof(got); ++n) {
		memset(got, '#', sizeof(got));
		gear_rule_text(&g_p, &g_p.rule[7], test_name, got, n);
		CHECK(strlen(got) < n);
	}
}

/* Every key can be picked, and what it was picked from is found again. */
static void every_pick(void)
{
	static struct gear_pick k[GEAR_PICKS];
	uint64_t seen = 0;

	CHECK(!parse(RDM));
	for (int g = GEAR_G_YOU; g < GEAR_GROUPS; ++g) {
		int n = gear_picks(&g_p, g, 5, 1, k);

		CHECK(n > 0 && n <= GEAR_PICKS);
		for (int i = 0; i < n; ++i) {
			struct gear_cond c = { .key = k[i].key,
					       .arg = k[i].arg };
			struct gear_pick again;
			int number = gear_key_info(c.key)->kind == GEAR_NUMBER;

			seen |= 1ull << c.key;
			gear_pick_of(&g_p, &c, &again);
			CHECK(!strcmp(again.label, k[i].label));
			CHECK(again.group == g && k[i].group == g);
			CHECK(!number ||
			      (k[i].step > 0 && k[i].lo < k[i].hi &&
			       k[i].start >= k[i].lo && k[i].start <= k[i].hi));
		}
	}
	CHECK(seen == (1ull << GEAR_KEYS) - 1);
	for (int job = 0; job <= 23; ++job)
		for (int when = 0; when < 2; ++when) {
			uint16_t w = when ? 1u << GEAR_CASTING : 1u;
			int n = gear_picks(&g_p, GEAR_G_JOB, job, w, k);

			CHECK(n >= 6 && n <= 9);
			for (int i = 0; i < n; ++i)
				for (int j = 0; j < i; ++j)
					CHECK(k[i].key != k[j].key);
			for (int i = 0; !when && i < n; ++i)
				CHECK(!gear_key_acts(k[i].key));
		}
}

int main(int argc, char **argv)
{
	layers();
	actions();
	conditions();
	errors();
	files(argc > 1 ? argv[1] : ".");
	editing();
	steps();
	modes();
	import();
	failing();
	commands();
	words();
	every_pick();
	damage();
	wear();
	augments();
	packets();
	refused();
	many_plans();
	printf("gear_test: %s\n", g_fail ? "FAILED" : "ok");
	return g_fail;
}
