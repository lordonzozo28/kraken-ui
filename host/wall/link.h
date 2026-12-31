/*
 * The link between the wall, one window that shows several games, and each
 * game in it (docs/wall.md). macOS only so far.
 *
 * Messages are struct wall_msg on a Unix socket named after the wall, in a
 * folder only this user can open. The pictures' memory goes from the game to
 * the wall as Mach ports, which a socket cannot carry.
 */
#ifndef XI_WALL_LINK_H
#define XI_WALL_LINK_H

#include <stddef.h>
#include <stdint.h>

/* Raise it when the messages change. */
#define WALL_VERSION 2
#define WALL_KEY_MAX 35
/* Pictures of a game that are passed back and forth. */
#define WALL_PICTURES 3

enum wall_type {
	/* from the game */
	WALL_HELLO = 1, /* a version, b its last place or -1, c active; key */
	WALL_NAME, /* text: the character */
	WALL_PICTURE, /* a generation, b index: ready to show */
	WALL_CURSOR, /* a: whether the system pointer shows */
	WALL_WARP, /* x, y: move the pointer there */
	WALL_BYE, /* the game ends by itself */
	/* from the wall */
	WALL_PLACE, /* a: its place, b active, c x d: its picture on screen */
	WALL_FREE, /* a generation, b index: the game may draw into it */
	WALL_FOCUS, /* a on */
	WALL_KEY, /* a scancode, b keycode, c modifiers, d 1 down, 2 repeat */
	WALL_TEXT, /* text: UTF-8 */
	WALL_MOTION, /* x, y */
	WALL_BUTTON, /* a button, d down; x, y */
	WALL_WHEEL, /* dx, dy; x, y */
};

/* x and y go from 0 to 1 across and down the game's picture. */
struct wall_msg {
	uint32_t type;
	int32_t a, b, c, d;
	float x, y, dx, dy;
	char text[WALL_KEY_MAX + 1];
};

/* What comes with a picture's Mach port. */
struct wall_surface {
	uint32_t generation, index;
};

/* Each returns 0 on failure. A name is letters, digits, - and _. */
int wall_name_ok(const char *name);
int wall_service(const char *name, char *out, size_t n);

/* Sockets, or -1. None of them block, and none are inherited. */
int wall_listen(const char *name);
int wall_connect(const char *name);
int wall_accept(int listener);

/* 1 sent, 0 no room for it, -1 the other end is gone. */
int wall_send(int fd, const struct wall_msg *m);

struct wall_reader {
	size_t n;
	uint8_t buf[sizeof(struct wall_msg)];
};

/* 1 a message, 0 none yet, -1 the other end is gone. */
int wall_recv(int fd, struct wall_reader *r, struct wall_msg *m);

#endif
