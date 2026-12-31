/*
 * Multi-box: the characters in the player's other games. multibox.c has
 * the commands and settings, follow.c walks with one of them, party.c gets
 * them into one party, and view.c draws them all. What they know of each
 * other comes from peers.h.
 */
#ifndef MULTIBOX_H
#define MULTIBOX_H

#include "xi_mod.h"

/* follow.c */
#define FOLLOW_NAME 17
void follow_start(const char *name);
void follow_stop(void);
/* Who this character follows, or "". */
const char *follow_who(void);
void follow_distance(float yalms);
void follow_formation(float formation); /* enum formation */
/* The character of that game crossed a zone line. */
void follow_crossed(uint64_t from);
void follow_init(void);

/* multibox.c: whether the character of that game follows this one */
int multibox_follows_me(uint64_t from);
/*
 * This character's place among those who follow leader in this zone, 0
 * first. before is the one ahead of it in a line, or NULL.
 */
int multibox_slot(const char *leader, const struct peer **before);
void multibox_say(const char *text);
/* Asks that character's game whether it can join this one's party. */
void multibox_ask(const char *name);
/* Tells the other games that this character crossed a zone line. */
void multibox_crossed(void);

/* party.c */
void party_init(void);
/* Invites every other character. */
void party_form(void);
/* Whether whoever follows this character is invited without asking. */
void party_by_itself(float on);
/* That game's character follows this one from now on. */
void party_follower(uint64_t from);
/* host wants to invite this character: returns whether it is free. */
int party_asked(const char *host);
void party_answer(uint64_t from, int is_free);

/* view.c */
void view_show(float on);
void view_reset(void);
void view_init(void);

#endif
