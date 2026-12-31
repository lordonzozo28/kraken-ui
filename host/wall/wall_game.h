/*
 * A game shown in a wall (link.h) instead of in a window of its own. The
 * environment's FFXI_WALL=<wall>:<key> asks for it. The key names the tile,
 * so a game started again with it takes its old place.
 */
#ifndef XI_WALL_GAME_H
#define XI_WALL_GAME_H

/* Before SDL starts. Does nothing without FFXI_WALL. */
void wall_game_init(void);

#endif
