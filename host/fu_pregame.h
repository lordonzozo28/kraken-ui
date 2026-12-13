/* fu_pregame.h (r17o) - Full UI before the game, pure (tests/fullui_pregame_test.c replays the stages).
 *
 * Onzozo's 10:55 recording (r17n2): Full UI drew over the title menu and the character list (Rest, the tray, the chat
 * buttons, the cluster), cropped the game's layer there, and wrapped the loading bar in a card with OK / Back.
 * The rule: before the game Full UI is put aside - the game's screens drawn and operated exactly as with Full UI off,
 * which is how they are at the first sign-in - and it comes back as it was once the character is in a zone.
 *
 *   fu_win_class(name)  what a window is by its 16-byte name in the menu DAT ("menu    loby2win")
 *   fu_pregame_step(&st, mode, login, lobby, now_ms)  one frame: the mode Full UI should have now (-1: leave it)
 *     login: the host's login status (2 a character in a zone, 1 zoning, 0 not logged in); lobby: a lobby window is
 *     in front. Away when a lobby window is up, or login is 0 before any zone was seen; back after 2 s in a zone with
 *     no lobby window (a fade's stale frame is not "in"). Zoning in the game neither puts it aside nor brings it back:
 *     (r17r, Onzozo: "the trust band keeps showing during zone transition") the phone reports login 0, not 1, for ~6 s
 *     at each zone change (its log 2026-12-09 14:08-14:40); with no lobby window after a zone that is zoning, not the
 *     title, and Full UI stays (its own chrome waits for login 2).
 */
#ifndef FU_PREGAME_H
#define FU_PREGAME_H
#include <stdint.h>
#include <string.h>

enum { FU_WC_PREGAME = 1, FU_WC_PROGRESS = 2 };
/*   FU_WC_PREGAME   the lobby's: the title menu (loby2win), its Config (lobycwin, lobbywin), the character list
 *                   (dbnamese), "Log in with ...?" (ptc6yesn), the user agreement (ptc8lice), the connecting bar
 *   FU_WC_PROGRESS  a progress bar: no interaction, never a card nor buttons, nothing of ours over it */
static inline int fu_win_class(const char *name)
{
	static const struct {
		const char *n;
		int c;
	} W[] = {
		{ "loby2win", FU_WC_PREGAME },
		{ "lobycwin", FU_WC_PREGAME },
		{ "lobbywin", FU_WC_PREGAME },
		{ "dbnamese", FU_WC_PREGAME },
		{ "ptc6yesn", FU_WC_PREGAME },
		{ "ptc8lice", FU_WC_PREGAME },
		{ "netbar  ", FU_WC_PREGAME | FU_WC_PROGRESS },
	};
	if (!name || strncmp(name, "menu    ", 8))
		return 0;
	for (size_t i = 0; i < sizeof W / sizeof W[0]; ++i)
		if (!strncmp(name + 8, W[i].n, 8))
			return W[i].c;
	return 0;
}

typedef struct {
	int away;
	uint64_t zone_since;
	int seen_zone;
	int in_game;
	uint64_t in_since;
} FuPregame; /* away: the mode put aside (0: not away); seen_zone: a zone (login 2) seen since the start */

static inline int fu_pregame_step(FuPregame *st, int mode, int login, int lobby,
				  uint64_t now)
{
	if (login == 2 && !lobby)
		st->seen_zone = 1;
	if (mode > 0 && (lobby || (login == 0 && !st->seen_zone))) {
		st->away = mode, st->zone_since = 0;
		return 0;
	}
	if (!st->away || login != 2 || lobby) {
		st->zone_since = 0;
		return -1;
	}
	if (!st->zone_since)
		st->zone_since = now ? now : 1;
	if (now - st->zone_since < 2000)
		return -1;
	int m = st->away;
	st->away = 0, st->zone_since = 0;
	return m;
}
/* (r17r, Onzozo at the character list: "We need to get rid of all the unnecessary stuff on the screen") before a
 * character is loaded nothing of ours has a meaning - the band, its bar, the weapon-skill ring, the readout, the pad -
 * in either mode. fu_pregame_hide(&st, login, lobby, now_ms): 1 while the classic layer is to be put away: a lobby
 * window in front, or before the first 2 s in a zone since the last lobby window (the start, a logout, a disconnect);
 * a zone change after that (login 0 or 1 with no lobby window) is in the game. Call it every frame, after
 * fu_pregame_step (or alone): its in_game is its own. */
static inline int fu_pregame_hide(FuPregame *st, int login, int lobby,
				  uint64_t now)
{
	if (lobby) {
		st->in_game = 0, st->in_since = 0;
		return 1;
	}
	if (st->in_game)
		return 0;
	if (login != 2) {
		st->in_since = 0;
		return 1;
	}
	if (!st->in_since)
		st->in_since = now ? now : 1;
	if (now - st->in_since < 2000)
		return 1;
	st->in_game = 1;
	return 0;
}
#endif
