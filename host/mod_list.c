/*
 * The rows of Config > Addons: the mods that are built (svc/mods.h), then the
 * addon host's addons (host/addons/manage.c), when there is an addon host.
 */
#include "mod_list.h"

#include "svc/mods.h"

static const struct ModernAddons *g_lua;
static int g_built[128], g_nbuilt;

static int scan(void)
{
	g_nbuilt = 0;
	for (int i = 0; i < xi_nmods && g_nbuilt < 128; ++i)
		if (xi_mods[i].setup)
			g_built[g_nbuilt++] = i;
	return g_nbuilt + (g_lua ? g_lua->scan() : 0);
}

static const char *name_of(int i)
{
	return i < g_nbuilt ? xi_mods[g_built[i]].name :
			      g_lua->name(i - g_nbuilt);
}

static const char *kind_of(int i)
{
	return i < g_nbuilt ? "Mod" : g_lua->kind(i - g_nbuilt);
}

static int is_new(int i)
{
	return i < g_nbuilt ? 0 : g_lua->is_new(i - g_nbuilt);
}

static int get(int i)
{
	int m;

	if (i >= g_nbuilt)
		return g_lua->get(i - g_nbuilt);
	m = g_built[i];
	return mods_wanted(m) && mods_state(m) != MOD_FAILED;
}

static void set(int i, int on)
{
	if (i < g_nbuilt)
		mods_want(g_built[i], on);
	else
		g_lua->set(i - g_nbuilt, on);
}

static void seen(void)
{
	if (g_lua)
		g_lua->seen();
}

static int settings(int i)
{
	return i < g_nbuilt && mods_has_settings(g_built[i]);
}

static void open_settings(int i)
{
	if (i < g_nbuilt)
		mods_show_settings(g_built[i], 1);
}

static const struct ModernAddons OPS = { .scan = scan,
					 .name = name_of,
					 .kind = kind_of,
					 .is_new = is_new,
					 .get = get,
					 .set = set,
					 .seen = seen,
					 .settings = settings,
					 .open_settings = open_settings };

const struct ModernAddons *mod_list_menu(const struct ModernAddons *addons)
{
	int any = 0;

	for (int i = 0; i < xi_nmods; ++i)
		any |= xi_mods[i].setup != 0;
	g_lua = addons;
	return any ? &OPS : addons;
}
