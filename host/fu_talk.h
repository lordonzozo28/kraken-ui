/* fu_talk.h (fixes 12-11, Onzozo: "the ui flicks back and forth from the speech bubble in between paragraphs from the same
 * npc"): one NPC conversation, one look. Pure decisions (tests/fullui_talk_test.c); modern.c's frame holds the state.
 *   fu_talk_conv: a page that could not be read hands the rest of the conversation to the game's own talk window (never
 *     back to the bubble mid-way); the conversation ends once no talk window has been up for FU_TALK_CONV_MS.
 *     Returns 1 when this frame's talk window is the game's (unread forced), and says what changed in *said
 *     (0 nothing, 1 handed to the game, 2 the conversation over).
 *   fu_talk_hold: between two pages the game closes its talk window and opens the next a few frames later: the bubble
 *     held (its last page, taps doing nothing) while nothing else is in front, for FU_TALK_HOLD_MS at most. */
#ifndef FU_TALK_H
#define FU_TALK_H
#include <stdint.h>

enum { FU_TALK_HOLD_MS = 800, FU_TALK_CONV_MS = 3000 };

typedef struct {
	uint64_t seen; /* ms: the last frame with a talk window in front (0 never) */
	int conv_game; /* this conversation is the game's talk window's */
} FuTalkConv;

static inline int fu_talk_conv(FuTalkConv *c, int talk_front, int unread,
			       int bubble_on, uint64_t now, int *said)
{
	*said = 0;
	if (talk_front)
		c->seen = now;
	if (c->conv_game && now - c->seen > FU_TALK_CONV_MS)
		c->conv_game = 0, *said = 2;
	if (unread && talk_front && !c->conv_game && bubble_on)
		c->conv_game = 1, *said = 1;
	return talk_front && (unread || c->conv_game);
}

/* front: a window in front now; kind: this frame's kind before the hold (0 nothing); was_talk: last frame shown as talk
 * (the bubble); have_text: a page kept to show */
static inline int fu_talk_hold(const FuTalkConv *c, int front, int kind,
			       int shown, int was_talk, int have_text,
			       uint64_t now)
{
	return !front && kind == 0 && shown && !c->conv_game && c->seen &&
	       have_text && was_talk && now - c->seen < FU_TALK_HOLD_MS;
}
#endif
