/* Native mods (mods.h). */
#include "mods.h"

#include <string.h>

#include "../../runtime/runtime.h"
#include "config.h"
#include "life.h"
#include "undo.h"

#define MODS_MAX 128

static enum mod_state g_state[MODS_MAX];
static int g_settings[MODS_MAX]; /* its settings window is open */
static int g_asked;

int mods_wanted(int i)
{
	const char *dflt = xi_mods[i].default_off ? "off" : "on";

	return strcmp(config_get("mods", xi_mods[i].name, dflt), "off") != 0;
}

/* Older versions kept some mods' switch in [name] on. */
static void old_switch(int i)
{
	const char *name = xi_mods[i].name;

	if (!config_get("mods", name, NULL) && config_get(name, "on", NULL))
		mods_want(i, config_get_int(name, "on", 1));
}

void mods_want(int i, int on)
{
	if (i < 0 || i >= xi_nmods)
		return;
	config_set("mods", xi_mods[i].name, on ? "on" : "off");
	if (on && g_state[i] == MOD_FAILED)
		g_state[i] = MOD_OFF;
	g_asked = 1;
}

enum mod_state mods_state(int i)
{
	return i >= 0 && i < xi_nmods && i < MODS_MAX ? g_state[i] :
							MOD_NOT_BUILT;
}

int mods_find(const char *name)
{
	for (int i = 0; i < xi_nmods && i < MODS_MAX; ++i)
		if (xi_mods[i].setup && !strcmp(xi_mods[i].name, name))
			return i;
	return -1;
}

int mods_row(int i, const struct config_row *r)
{
	return mods_state(i) == MOD_ON && !strcmp(r->section, xi_mods[i].name);
}

int mods_has_settings(int i)
{
	for (int k = 0; k < config_rows(); ++k)
		if (mods_row(i, config_row(k)))
			return 1;
	return 0;
}

void mods_show_settings(int i, int on)
{
	if (i >= 0 && i < MODS_MAX)
		g_settings[i] = on;
}

int mods_settings_shown(int i)
{
	return i >= 0 && i < MODS_MAX && g_settings[i] && mods_has_settings(i);
}

int mods_any_settings_shown(void)
{
	for (int i = 0; i < xi_nmods && i < MODS_MAX; ++i)
		if (mods_settings_shown(i))
			return 1;
	return 0;
}

static void unwrap(void *slot, void *fn)
{
	rt_wrap_remove(slot, (GuestFn)fn);
}

static void unhook(void *slot, void *fn)
{
	rt_hook_remove(slot, (GuestFn)fn);
}

static void wrapped(GuestFn *slot, GuestFn fn, int hook)
{
	undo_add(hook ? unhook : unwrap, slot, (void *)fn);
}

static void turn_on(int i)
{
	const struct xi_mod *m = &xi_mods[i];
	int r;

	rt_site_added = wrapped;
	undo_record(i);
	r = m->setup();
	undo_stop();
	if (r < 0) {
		undo_run(i);
		g_state[i] = MOD_FAILED;
		rt_log("[mods] %s %s: setup failed\n", m->name, m->version);
		return;
	}
	g_state[i] = MOD_ON;
	rt_log("[mods] %s %s: on\n", m->name, m->version);
}

static void turn_off(int i)
{
	undo_run(i);
	g_state[i] = MOD_OFF;
	g_settings[i] = 0;
	rt_log("[mods] %s: off\n", xi_mods[i].name);
}

/* Between frames, so no handler that is running loses its place. */
static void apply(void)
{
	if (!g_asked)
		return;
	g_asked = 0;
	for (int i = 0; i < xi_nmods && i < MODS_MAX; ++i) {
		int want = mods_wanted(i);

		if (want && g_state[i] == MOD_OFF)
			turn_on(i);
		else if (!want && g_state[i] == MOD_ON)
			turn_off(i);
	}
}

void mods_setup(void)
{
	life_add(LIFE_FRAME, LIFE_ORDER_LATE, "mods", apply);
	for (int i = 0; i < xi_nmods && i < MODS_MAX; ++i) {
		const struct xi_mod *m = &xi_mods[i];

		old_switch(i);
		if (!m->setup) {
			g_state[i] = MOD_NOT_BUILT;
			rt_log("[mods] %s: not built: %s\n", m->name, m->off);
		} else if (!mods_wanted(i)) {
			g_state[i] = MOD_OFF;
			rt_log("[mods] %s: off\n", m->name);
		} else {
			turn_on(i);
		}
	}
}
