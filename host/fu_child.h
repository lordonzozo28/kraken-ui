/* fu_child.h (fixes 12-11b, Onzozo in a trade: "I would expect to be able to press OK, and then the cursor would move to the
 * inventory dialog box"). The game's own window can open windows of its own: the trade window (handover) opens the
 * item list (inventor) on OK, then a quantity prompt. Before this, that item list was on the replace list (our Bags
 * page for the plain Items menu), so the host closed it with Escape a frame after the game opened it: OK "did nothing".
 * The rule, by construction: a window that comes to the front while a window the game is drawing for the player (the
 * one Lua asked for as the game's own, or the one handed to the game) is still open beneath is that window's child,
 * and the game's own too: never replaced, never lifted, drawn by the game. Pure, for tests/fullui_child_test.c. */
#ifndef FU_CHILD_H
#define FU_CHILD_H
#include <stdint.h>

/* front: the window in front (0 none); own / pass: the game's own window and the window handed to the game (0 none),
 * each with whether it is still open (in the game's window list) */
static inline int fu_child_of_game(uint32_t front, uint32_t own, int own_open,
				   uint32_t pass, int pass_open)
{
	if (!front)
		return 0;
	if (own && front != own && own_open)
		return 1;
	if (pass && front != pass && pass_open)
		return 1;
	return 0;
}
#endif
