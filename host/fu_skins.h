/* fu_skins.h - (hot-strip) the job pad skins switch (header only, no SDL: tests/fullui_strip_test.c).
 *
 * Onzozo, 11 Dec: "make the background standard again, just match the fullui schemes. lets hide the job specific ones in a
 * layout menu". A job's skin (xi.panel.set_skin("WAR"): crystal/WAR/, from xoa-art/jobskins_app) is now an option, off
 * by default: Layout > Customize > Job pad skins (xi_ui_parts.lua), xi.panel.pad_skins(on) (lua_xi.c), kept in
 * Documents/pad-skins.txt ("on" / "off"; no file: off, so a phone from before the switch comes up with skins off).
 *
 *   off: whatever set Lua asks for, the pad and the band load crystal (gui.cpp xi_gui_set_skin keeps the ask, so turning
 *        skins on later loads it); the strip's backdrop is Full UI's dark glass panel with its accent (gfx's
 *        GFX_TOUCH_PANEL); its controls crystal's art, stroked (hot-art: not Full UI's greys, fu_strip.h).
 *   on:  as before the switch (the set asked for; the strip's backdrop the set's panel_bg picture).
 */
#pragma once
#include <stddef.h>

enum {
	FU_BACKDROP_GLASS =
		0, /* Full UI's dark glass panel, its accent along the top */
	FU_BACKDROP_ART = 1, /* the skin's panel_bg picture (GFX_ART_BG) */
};

/* the saved setting's first line: "on" / "1" / "yes" on; anything else (no file, empty, "off") off */
static inline int fu_skins_parse(const char *s)
{
	while (s && (*s == ' ' || *s == '\t'))
		++s;
	if (!s || !*s)
		return 0;
	if (s[0] == '1' || s[0] == 'y' || s[0] == 'Y')
		return 1;
	return (s[0] == 'o' || s[0] == 'O') && (s[1] == 'n' || s[1] == 'N');
}

/* the set to load for the set asked (a job's "WAR", "crystal" or NULL) */
static inline const char *fu_skins_set(const char *asked, int on)
{
	return on && asked && *asked ? asked : "crystal";
}

/* (matte) the pad's look when no job skin is loaded: "matte" (the black controller, the default) or
 * "crystal" (the look before). Layout > Customize > Matte black pad (xi_ui_parts.lua), xi.panel.pad_look(on) (lua_xi.c),
 * kept in Documents/pad-look.txt ("matte" / "crystal"; no file: matte). The set is crystal/matte/ (assets/crystal/matte),
 * each picture it lacks from crystal/. */
static inline int fu_look_parse(const char *s)
{
	while (s && (*s == ' ' || *s == '\t'))
		++s;
	if (!s || !*s || *s == '\n' || *s == '\r')
		return 1;
	return !((s[0] == 'c' || s[0] == 'C') || s[0] == '0' ||
		 ((s[0] == 'o' || s[0] == 'O') && (s[1] == 'f' || s[1] == 'F')));
}

/* the set to load: a job's when job skins are on and one is asked, else the look's */
static inline const char *fu_look_set(const char *asked, int skins, int matte)
{
	const char *job = fu_skins_set(asked, skins);
	return job[0] == 'c' && matte ? "matte" : job;
}

/* the strip's backdrop with a look: matte's own body picture, as a job skin's */
static inline int fu_look_backdrop(int skins, int matte);

/* the strip's backdrop */
static inline int fu_skins_backdrop(int on)
{
	return on ? FU_BACKDROP_ART : FU_BACKDROP_GLASS;
}

static inline int fu_look_backdrop(int skins, int matte)
{
	return skins || matte ? FU_BACKDROP_ART : FU_BACKDROP_GLASS;
}

/* the strip's controls in Full UI's look (system greys, the accent pressed): never. (hot-art, Onzozo on 12-11h: "What
 * happened to the face button and other button art") only the background was to be standard: skins off or on, the
 * strip's buttons are drawn in the loaded set's art (crystal off, the job's on), stroked (fu_strip.h) */
static inline int fu_skins_ios_look(int strip, int on)
{
	(void)strip, (void)on;
	return 0;
}
