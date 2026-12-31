/*
 * One switch for the touch interface (host/mods), with a setting for each of
 * its parts. The parts' settings are [touch] in mods.cfg, one key each.
 */
#include "../../../host/mods/mods.h"

#include "xi_mod.h"

#define NAME "touch"
#define PARTS_MAX 32

static struct config_row g_rows[PARTS_MAX];

static int parts_chosen(void)
{
	int n = 0;

	for (int i = 0; i < mods_count(); ++i)
		n += config_get_int(NAME, mods_at(i)->key, 0) != 0;
	return n;
}

/* Without a part there is nothing to show, so the last one off is all off. */
static void changed(float v)
{
	(void)v;
	mods_touch_apply(1);
	if (!parts_chosen())
		mods_want(mods_find(NAME), 0);
}

static void off(void)
{
	mods_touch_apply(0);
}

int mod_touch(void)
{
	int n = mods_count(), all = !parts_chosen();

	if (!n || n > PARTS_MAX)
		return -1;
	for (int i = 0; i < n; ++i) {
		const struct mod *m = mods_at(i);

		config_set_int(NAME, m->key,
			       all || config_get_int(NAME, m->key, 0));
		g_rows[i] = (struct config_row){ .label = m->name,
						 .section = NAME,
						 .key = m->key,
						 .nopt = 2,
						 .opt = { "Off", "On" },
						 .val = { 0, 1 },
						 .dflt = 1,
						 .help = m->help,
						 .changed = changed };
		if (config_row_add(&g_rows[i]) < 0)
			return -1;
	}
	undo_call(off);
	mods_touch_apply(1);
	return 0;
}
