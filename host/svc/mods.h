/*
 * Native mods (docs/mods.md): the folders under mods/, linked in at build
 * time. tools/mods.py writes the table from their manifests.
 *
 * A mod's entry point runs each time it is turned on. There it adds what it
 * needs through the services: frame steps, commands, overlay layers, chat and
 * packet handlers. Turning it off takes all of that back (undo.h).
 *
 * [mods] <name> = on or off in mods.cfg turns a mod on or off. Without it, the
 * mod's manifest decides. A change takes effect at the end of the frame.
 */
#ifndef XI_SVC_MODS_H
#define XI_SVC_MODS_H

#ifdef __cplusplus
extern "C" {
#endif

struct config_row;

struct xi_mod {
	const char *name; /* its folder under mods/ */
	const char *title;
	const char *version;
	int (*setup)(void); /* 0, or -1 if it cannot run. NULL: not built */
	const char *off; /* why it is not built, when setup is NULL */
	const char *about; /* one line for the launcher */
	int default_off; /* off until the player turns it on */
};

/* generated/mods/mods_table.c */
extern const struct xi_mod xi_mods[];
extern const int xi_nmods;

enum mod_state {
	MOD_ON,
	MOD_OFF, /* turned off in mods.cfg */
	MOD_FAILED, /* its setup returned -1 */
	MOD_NOT_BUILT, /* xi_mods[i].off says why */
};

/*
 * Runs the setup of each mod that is built and on, in name order, and logs
 * every mod's state. Call once, after config_load and before LIFE_SETUP.
 */
void mods_setup(void);

/* For Config pages and logs. i runs from 0 to xi_nmods - 1. */
enum mod_state mods_state(int i);
int mods_wanted(int i); /* on in mods.cfg */
void mods_want(int i, int on); /* saved now, applied after this frame */
int mods_find(const char *name); /* a built mod's i, or -1 */

/*
 * A mod's settings are the config rows in its own section. A mod that is on
 * and has some gets a window of them (host/addons/modwin.cpp).
 */
int mods_row(int i, const struct config_row *r); /* r is one of mod i's */
int mods_has_settings(int i);
void mods_show_settings(int i, int on);
int mods_settings_shown(int i);
int mods_any_settings_shown(void);

#ifdef __cplusplus
}
#endif

#endif
