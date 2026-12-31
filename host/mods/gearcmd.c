/* The /gear command's words. See gearcmd.h. */
#include <stdio.h>
#include <string.h>

#include "gearcmd.h"
#include "gearfile.h"
#include "geartext.h"

static const char USAGE[] =
	"/gear on, off, flip, mode, lock, unlock, wear or reload";

/* Macros are typed by hand, so capitals don't matter. */
static int same(const char *a, const char *b)
{
	for (; *a && *b; ++a, ++b) {
		int x = (unsigned char)*a, y = (unsigned char)*b;

		x += x >= 'A' && x <= 'Z' ? 'a' - 'A' : 0;
		y += y >= 'A' && y <= 'Z' ? 'a' - 'A' : 0;
		if (x != y)
			return 0;
	}
	return *a == *b;
}

static void run_mode(struct gear_profile *p, char w[][256], int n, char *say)
{
	struct gear_mode *m = NULL;
	int to = -1;

	if (n < 2) {
		snprintf(say, GEAR_SAY, "Which mode? /gear mode <name>");
		return;
	}
	for (int i = 0; i < p->modes && !m; ++i)
		if (same(p->mode[i].name, w[1]))
			m = &p->mode[i];
	if (!m || !m->count) {
		snprintf(say, GEAR_SAY, "This job has no mode named %.60s.",
			 w[1]);
		return;
	}
	/* a value's own name comes before the words next and back */
	for (int i = 0; n > 2 && i < m->count && to < 0; ++i)
		if (same(m->value[i], w[2]))
			to = i;
	if (to < 0 && (n < 3 || same(w[2], "next")))
		to = (m->now + 1) % m->count;
	else if (to < 0 && same(w[2], "back"))
		to = (m->now + m->count - 1) % m->count;
	if (to < 0) {
		snprintf(say, GEAR_SAY, "%s has no value named %.60s.", m->name,
			 w[2]);
		return;
	}
	m->now = (uint8_t)to;
	snprintf(say, GEAR_SAY, "%s: %s.", m->name, m->value[to]);
}

/* The slots that the words name, or 0 with say filled in. */
static uint16_t slots_of(char w[][256], int n, char *say)
{
	uint16_t slots = 0;

	if (!n)
		snprintf(say, GEAR_SAY,
			 "Which slot? Such as main, ammo, weapons or all.");
	for (int i = 0; i < n; ++i) {
		int s = gear_slot_find(w[i]);

		if (same(w[i], "weapons")) {
			slots |= GEAR_WEAPONS;
		} else if (same(w[i], "all")) {
			slots |= 0xffff;
		} else if (s >= 0) {
			slots |= (uint16_t)(1u << s);
		} else {
			snprintf(say, GEAR_SAY, "There is no slot named %.60s.",
				 w[i]);
			return 0;
		}
	}
	return slots;
}

static void run_lock(struct gear_profile *p, char w[][256], int n, char *say)
{
	uint16_t slots = slots_of(w + 1, n - 1, say);
	int lock = same(w[0], "lock");

	if (!slots)
		return;
	/* a flip locks them all unless all are locked already */
	if (same(w[0], "flip"))
		lock = (p->locks & slots) != slots;
	if (lock)
		p->locks |= slots;
	else
		p->locks &= (uint16_t)~slots;
	if (slots == GEAR_WEAPONS)
		snprintf(say, GEAR_SAY, "Weapons are %s.",
			 lock ? "locked" : "free");
	else if (slots == 0xffff)
		snprintf(say, GEAR_SAY, "Every slot is %s.",
			 lock ? "locked" : "free");
	else if (n == 2)
		snprintf(say, GEAR_SAY, "%s is %s.",
			 gear_slot_name(gear_slot_find(w[1])),
			 lock ? "locked" : "free");
	else
		snprintf(say, GEAR_SAY, "Those slots are %s.",
			 lock ? "locked" : "free");
}

static enum gear_ask run_wear(const struct gear_profile *p, char w[][256],
			      int n, int *set, char *say)
{
	if (n < 2) {
		snprintf(say, GEAR_SAY, "Which set? /gear wear <set>");
		return GEAR_ASK_NOTHING;
	}
	for (int i = 0; i < p->sets; ++i) {
		if (!same(p->set[i].name, w[1]))
			continue;
		*set = i;
		return GEAR_ASK_WEAR;
	}
	snprintf(say, GEAR_SAY, "This job has no set named %.60s.", w[1]);
	return GEAR_ASK_NOTHING;
}

enum gear_ask gear_command(struct gear_profile *p, char words[][256], int n,
			   int *set, char say[GEAR_SAY])
{
	const char *c = n ? words[0] : "";

	say[0] = 0;
	if (!n)
		return GEAR_ASK_OPEN;
	if (same(c, "reload"))
		return GEAR_ASK_RELOAD;
	if (same(c, "on") || (same(c, "flip") && n == 1 && !p->on))
		return GEAR_ASK_ON;
	if (same(c, "off") || (same(c, "flip") && n == 1))
		return GEAR_ASK_OFF;
	if (same(c, "mode"))
		run_mode(p, words, n, say);
	else if (same(c, "lock") || same(c, "unlock") || same(c, "flip"))
		run_lock(p, words, n, say);
	else if (!same(c, "wear"))
		snprintf(say, GEAR_SAY, "%s", USAGE);
	else
		return run_wear(p, words, n, set, say);
	return GEAR_ASK_NOTHING;
}
