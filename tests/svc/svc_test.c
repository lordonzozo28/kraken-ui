/*
 * The host services (host/svc): life's order, the overlay's layers,
 * config's sections and the mods' states.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../host/svc/config.h"
#include "../../host/svc/life.h"
#include "../../host/svc/mods.h"
#include "../../host/svc/overlay.h"
#include "../../host/svc/undo.h"
#include "../../runtime/runtime.h"

static char g_ran[16];

static void mark(char c)
{
	size_t n = strlen(g_ran);

	if (n + 1 < sizeof(g_ran))
		g_ran[n] = c, g_ran[n + 1] = 0;
}

static void a(void)
{
	mark('a');
}

static void b(void)
{
	mark('b');
}

static void c(void)
{
	mark('c');
}

static void drop_c(void)
{
	mark('d');
	life_remove(LIFE_FRAME, c);
}

static int g_fail;

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "svc_test: %s\n", what);
		g_fail = 1;
	}
}

static void run(const char *want, const char *what)
{
	g_ran[0] = 0;
	life_run(LIFE_FRAME);
	if (strcmp(g_ran, want)) {
		fprintf(stderr, "svc_test: %s: ran %s, want %s\n", what, g_ran,
			want);
		g_fail = 1;
	}
}

static void life_tests(void)
{
	run("", "empty phase");
	life_add(LIFE_FRAME, LIFE_ORDER_LATE, "c", c);
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "a", a);
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "b", b);
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "a again", a);
	run("abc", "order, then the order added");
	need(life_count(LIFE_FRAME) == 3 &&
		     !strcmp(life_name(LIFE_FRAME, 2), "c") &&
		     !life_name(LIFE_FRAME, 3),
	     "names in run order");
	need(life_count(LIFE_SETUP) == 0, "phases kept apart");
	life_remove(LIFE_FRAME, b);
	run("ac", "removal");
	life_add(LIFE_FRAME, LIFE_ORDER_FIRST, "drop c", drop_c);
	run("dac", "removal while running takes effect next run");
	run("da", "removed by a handler");
}

/* d3d8's overlay slot, as overlay.c sets it. */
static void (*g_slot)(struct GfxTex *bb, uint32_t w, uint32_t h);

void d3d8_set_overlay(void (*fn)(struct GfxTex *bb, uint32_t w, uint32_t h))
{
	g_slot = fn;
}

static void la(struct GfxTex *bb, uint32_t w, uint32_t h)
{
	(void)bb;
	(void)w;
	(void)h;
	mark('a');
}

static void lb(struct GfxTex *bb, uint32_t w, uint32_t h)
{
	(void)bb;
	(void)w;
	(void)h;
	mark('b');
}

static void draw(const char *want, const char *what)
{
	g_ran[0] = 0;
	if (g_slot)
		g_slot(NULL, 640, 480);
	if (strcmp(g_ran, want)) {
		fprintf(stderr, "svc_test: %s: drew %s, want %s\n", what, g_ran,
			want);
		g_fail = 1;
	}
}

static void overlay_tests(void)
{
	need(!g_slot, "no layers, no hook");
	overlay_add(OVERLAY_ORDER_OVER, "b", lb);
	overlay_add(OVERLAY_ORDER_ADDONS, "a", la);
	overlay_add(OVERLAY_ORDER_ADDONS, "a again", la);
	draw("ab", "layers in order");
	need(overlay_count() == 2 && !strcmp(overlay_name(1), "b"),
	     "layer names in order");
	overlay_remove(la);
	draw("b", "layer removed");
	overlay_remove(lb);
	need(!g_slot, "last layer gone, hook gone");
}

static void config_tests(const char *dir)
{
	char path[1100], line[256];
	FILE *f;

	snprintf(path, sizeof(path), "%s/mods.cfg", dir);
	f = fopen(path, "w");
	if (!f) {
		need(0, "cannot write the test file");
		return;
	}
	fputs("[map]\nscale=1.5\n# a comment\n\n[sqwt]\non=1\n", f);
	fclose(f);
	config_load(dir);
	need(config_get_float("map", "scale", 0) == 1.5f, "float read");
	need(config_get_int("sqwt", "on", 0) == 1, "int read");
	need(config_get_int("sqwt", "scale", 7) == 7, "sections kept apart");
	need(!strcmp(config_get("none", "x", "d"), "d"), "missing default");
	need(!config_set_int("map", "zoom", 3), "set");
	need(!config_set("rows", "style", "compact"), "new section");
	config_load(dir);
	need(config_get_int("map", "zoom", 0) == 3 &&
		     config_get_float("map", "scale", 0) == 1.5f &&
		     config_get_int("sqwt", "on", 0) == 1 &&
		     !strcmp(config_get("rows", "style", ""), "compact"),
	     "written and read back");
	f = fopen(path, "r");
	need(f && fgets(line, sizeof(line), f) && !strcmp(line, "[map]\n"),
	     "first section first");
	if (f)
		fclose(f);
	remove(path);

	struct config_row row = {
		.label = "Rows",
		.section = "rows",
		.key = "n",
		.nopt = 2,
		.opt = { "10", "20" },
		.val = { 10, 20 },
		.dflt = 10,
	};
	struct config_row bad = row;

	need(!config_row_add(&row) && !config_row_add(&row) &&
		     config_rows() == 1 &&
		     !strcmp(config_row(0)->label, "Rows"),
	     "row added once");
	bad.nopt = 6;
	need(config_row_add(&bad) == -1, "row with too many options refused");
	bad.nopt = 0;
	need(config_row_add(&bad) == -1, "slider with no range refused");
	need(config_rows() == 1, "refused rows are not listed");
	need(!config_row(1), "no row past the end");
}

void rt_log(const char *fmt, ...)
{
	(void)fmt;
}

static int g_setups;

static int mod_ok(void)
{
	g_setups++;
	return 0;
}

static int g_steps, g_offs;
static GuestFn g_wrap;

static void mod_step(void)
{
	g_steps++;
}

static void mod_wrap(Guest *g)
{
	(void)g;
}

static void mod_off(void)
{
	g_offs++;
}

static const struct config_row MOD_ROW = { .label = "Size",
					   .section = "adds",
					   .key = "size",
					   .hi = 1 };

static int mod_adds(void)
{
	g_setups++;
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "adds", mod_step);
	rt_wrap_add(&g_wrap, RT_ORDER_NORMAL, mod_wrap);
	config_row_add(&MOD_ROW);
	undo_call(mod_off);
	return 0;
}

static int mod_bad(void)
{
	g_setups++;
	life_add(LIFE_FRAME, LIFE_ORDER_NORMAL, "bad", mod_step);
	return -1;
}

const struct xi_mod xi_mods[] = {
	{ "ok", "Ok", "1", mod_ok, 0 },
	{ "bad", "Bad", "1", mod_bad, 0 },
	{ "off", "Off", "1", mod_ok, 0 },
	{ "absent", "Absent", "1", 0, "this game build has no wraps.x" },
	{ "optin", "Opt in", "1", mod_ok, 0, "", 1 },
	{ "adds", "Adds", "1", mod_adds, 0, "", 1 },
};
const int xi_nmods = 6;

/* Turned on and off while the game runs. */
static void live_tests(void)
{
	mods_want(5, 1);
	need(mods_state(5) == MOD_OFF, "a switch waits for the frame's end");
	life_run(LIFE_FRAME);
	need(mods_state(5) == MOD_ON && g_wrap == mod_wrap, "turned on live");
	life_run(LIFE_FRAME);
	need(g_steps == 1, "its frame step runs");
	need(mods_has_settings(5) && !mods_has_settings(0), "its settings");
	mods_show_settings(5, 1);
	need(mods_settings_shown(5), "its window");
	mods_want(5, 0);
	life_run(LIFE_FRAME);
	life_run(LIFE_FRAME);
	need(mods_state(5) == MOD_OFF && g_steps == 2 && !g_wrap,
	     "turned off, its step and wrap are gone");
	need(g_offs == 1 && !mods_settings_shown(5),
	     "its own cleanup ran, and its window closed");
	mods_want(5, 1);
	life_run(LIFE_FRAME);
	need(mods_state(5) == MOD_ON && g_wrap == mod_wrap, "on once more");
}

static void mods_tests(const char *dir)
{
	char path[1100];

	snprintf(path, sizeof(path), "%s/mods.cfg", dir);
	remove(path);
	config_load(dir);
	mods_want(2, 0);
	config_set("off", "on", "1");
	config_set("optin", "on", "0");
	mods_setup();
	need(g_setups == 2, "only built mods that are on set up");
	need(mods_state(0) == MOD_ON && mods_state(1) == MOD_FAILED &&
		     mods_state(2) == MOD_OFF && mods_state(3) == MOD_NOT_BUILT,
	     "mod states");
	need(mods_wanted(0) && !mods_wanted(2), "wanted by default, or not");
	need(!mods_wanted(4) && mods_state(4) == MOD_OFF,
	     "off by default, until it is turned on");
	mods_want(4, 1);
	mods_want(0, 0);
	config_load(dir);
	need(mods_wanted(4), "turned on");
	need(!mods_wanted(0) && mods_state(0) == MOD_ON,
	     "a switch is saved, and applies after the frame");
	live_tests();
	remove(path);
}

int main(int argc, char **argv)
{
	life_tests();
	overlay_tests();
	config_tests(argc > 1 ? argv[1] : ".");
	mods_tests(argc > 1 ? argv[1] : ".");
	puts(g_fail ? "svc_test: FAIL" : "svc_test: ok");
	return g_fail;
}
