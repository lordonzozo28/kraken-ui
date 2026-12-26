/* fu_config.h - (fullui-config) the game's own Config, as Full UI's Config page reads and sets it: pure, no game state,
 * unit tested (tests/fullui_config_test.c).
 *
 * The game keeps every Config setting in one table of 208 entries (its config manager, the global CONFIG_GET reads
 * through): an entry is 44 bytes, +4 its id, +8 its value, +0xc how it is kept (1 and 2: the registry and cnf.dat,
 * its change marks the character's files to be written), +0x18 / +0x1c its least and most (most -1: any value),
 * +0x20 the value a wrong one becomes, +0x24 the callback its change runs. CONFIG_SET(id, v) is the game's own setter
 * (what each Config window's items call): out of range it becomes the default, the callback applies it (the volume,
 * the gamma, the log windows' layout), and the game writes cnf.dat at logout (and when the app goes to the background:
 * host64.c save_user_data). The ids below are the ones the game's own Config windows write (FFXiMain 2026-11-02, from
 * each window's item handler; docs/fullui-config.md has the map). Full UI writes no other id.
 *
 * Windower's Config plugin and Ashita's config addon do the same thing for their few settings (frame rate, draw distance):
 * they write the game's values directly instead of driving its windows. Here it is the whole Config menu, through the
 * game's own setter, so the game's own checks and callbacks run as they do for its windows. */
#ifndef FU_CONFIG_H
#define FU_CONFIG_H

#include <stdint.h>

#define FU_CFG_N 208 /* entries in the game's table */
#define FU_CFG_ENTRY 44 /* bytes an entry */
#define FU_CFG_STR_N \
	256 /* the Config strings (the game's string table 0xb) Full UI keeps, by id */
#define FU_CFG_STR_LEN 48
#define FU_CFG_ROWS 64 /* Chat Filters' and Effects' rows at most */

/* The window-handler writes (Chat Filters and Effects cycles, Character Information, which sends 0x0DC as the
 * window does, and Style Lock's lockstyle). r17k shipped them read-only; Onzozo (2026-12-08): "don't hold back", so they
 * are on (each is the game's own window code, under the guard). 1 turns them back to read-only. */
#ifndef FU_CFG_RO_HANDLERS
#define FU_CFG_RO_HANDLERS 0
#endif

/* the ids Full UI may set with CONFIG_SET, by the window that sets them in the game */
static const uint8_t FU_CFG_WRITABLE[] = {
	/* Gameplay (conf2win): auto-target, sound effects and music volume, gamma R G B, inventory sort and its type */
	7,
	9,
	10,
	55,
	56,
	57,
	154,
	202,
	/* Misc. (conf3win): damage display, shadows, weather, character models, PC armor; 153 (bit 2: icon type) */
	19,
	58,
	59,
	60,
	165,
	153,
	/* Misc. 2 (conf6win): clipping plane, footsteps, animation frame rate, keyboard size, background aspect ratio,
     * macro palette size and position */
	62,
	63,
	64,
	66,
	67,
	157,
	158,
	/* Misc. 3 (conf12wi): weapon effect, area display, party icons, timers; 153 (bits 6, 7: camera collision, target
     * expressions); 191 Style Lock goes through the game's own lockstyle (FU_CFG_STYLELOCK) */
	190,
	192,
	194,
	195,
	/* Misc. 4 (conf13wi): software keyboard, term filter */
	201,
	206,
	/* Global (conf4): chat language filter, auto disconnect */
	24, /* 65 auto disconnect: read-only (r17l review: the game's setter 0x1019dae0 also arms the idle timer, which
         * CONFIG_SET alone does not; its steps are 10 minutes) */
	/* Windows (conf5win, conf5w1, conf5w2): multi-window, timestamp, window type, window effect; window 1's and 2's
     * reactive sizing, most and least lines, width, resize time */
	180,
	181,
	18,
	164,
	14,
	15,
	16,
	156,
	17,
	182,
	183,
	184,
	197,
	198, /* (197 198: -1 is copied from 156 / 17 by their
                                                                       * callback, 0x101ac12a / 1bc) */
	/* Log (conf11s): what each log window shows, 64 bits each (185 186 window 1, 187 188 window 2) */
	185,
	186,
	187,
	188,
	/* Mouse / Camera (conf7): mouse control, screen edge panning, camera view, the axes */
	139,
	140,
	141,
	142,
	143,
	144,
	145,
	/* Font Colors (conftxtc / textcol3): each kind of message's colour */
	27,
	28,
	29,
	30,
	31,
	32,
	33,
	34,
	35,
	36,
	37,
	38,
	39,
	40,
	41,
	42,
	43,
	44,
	45,
	46,
	47,
	48,
	49,
	155,
	176,
	179,
	203,
	204,
};

static inline int fu_cfg_writable(int id)
{
	for (unsigned i = 0; i < sizeof FU_CFG_WRITABLE; ++i)
		if (FU_CFG_WRITABLE[i] == id)
			return 1;
	return 0;
}

/* a value Full UI may hand CONFIG_SET for an entry of least lo and most hi (hi -1: any value, as the game's own check) */
static inline int fu_cfg_in_range(int32_t v, int32_t lo, int32_t hi)
{
	if (hi == -1)
		return 1;
	return v >= lo && v <= hi;
}

/* a request from Lua: NULL to queue it, else why not */
static inline const char *fu_cfg_check(int id, int32_t v, int have, int32_t lo,
				       int32_t hi)
{
	if (id < 0 || id >= FU_CFG_N)
		return "no such setting";
	if (!fu_cfg_writable(id))
		return "not a setting the Config menu sets";
	if (!have)
		return "the game's settings are not there yet";
	if (!fu_cfg_in_range(v, lo, hi))
		return "out of the setting's range";
	return 0;
}

/* a Config string of the game's (Shift-JIS on a Japanese client): printable ASCII kept, the rest dropped, spaces
 * squeezed; 0 when nothing is left */
static inline int fu_cfg_clean(const uint8_t *s, int n, char *out, int cap)
{
	int k = 0, sp = 1;
	for (int i = 0; i < n && s[i] && k < cap - 1; ++i) {
		uint8_t c = s[i];
		if (((c >= 0x81 && c <= 0x9f) || (c >= 0xe0 && c <= 0xfc)) &&
		    i + 1 < n) /* (a Shift-JIS pair) */
		{
			++i;
			continue;
		}
		if (c < 0x20 || c > 0x7e)
			continue;
		if (c == ' ') {
			if (sp)
				continue;
			sp = 1;
		} else
			sp = 0;
		out[k++] = (char)c;
	}
	while (k > 0 && out[k - 1] == ' ')
		--k;
	out[k] = 0;
	return k;
}

/* what the page reads (xi.ui.config_get): made at the safe point, copied out under the lock */
typedef struct FuCfgSnap {
	int ok; /* the config manager is there */
	uint32_t seq; /* bumped each refresh */
	uint8_t have[FU_CFG_N];
	int32_t v[FU_CFG_N], lo[FU_CFG_N], hi[FU_CFG_N], def[FU_CFG_N];
	int cf_n,
		fx_n; /* Chat Filters' and Effects' rows (0: not found on this build) */
	uint8_t cf_state[FU_CFG_ROWS], fx_on[FU_CFG_ROWS];
	uint16_t cf_str[FU_CFG_ROWS], fx_str[FU_CFG_ROWS];
	int charinfo; /* Misc. > Character Information: 0 show, 1 hide, -1 not known */
	int stylelock_ok, charinfo_ok;
	char str[FU_CFG_STR_N][FU_CFG_STR_LEN];
	uint8_t str_have[FU_CFG_STR_N];
} FuCfgSnap;

/* what a request asks */
enum {
	FU_CFG_SET = 1, /* CONFIG_SET(id, v) */
	FU_CFG_CYCLE_CHAT, /* Chat Filters' row id: the game's own cycle (the window's item), then its save */
	FU_CFG_CYCLE_FX, /* Effects' row id: the same */
	FU_CFG_CHARINFO, /* Misc. > Character Information: v 0 show, 1 hide (the game's own setter: it tells the server) */
	FU_CFG_STYLELOCK, /* Misc. 3 > Style Lock: v 0 Normal, 1 Static (the game's own, as its window) */
};

#endif
