/* The wall's window drawn with Metal, and the pictures games send it. */
#ifndef XI_WALL_VIEW_H
#define XI_WALL_VIEW_H

#include <stdint.h>
#include <sys/types.h>

#include "layout.h"
#include "link.h"

/* A picture of its own for each tile, kept when the game is gone. */
struct view_picture;

/* window is an SDL_Window with a Metal view, or NULL to draw no window. */
int view_init(void *window, const char *wall);

/* Takes in the pictures' memory that games have sent. Does not block. */
void view_surfaces(void);
void view_forget(pid_t pid);

/*
 * Copies a game's picture into *p, making it as needed. done(arg) comes from
 * another thread once the game may draw into its own again. Returns 0, and
 * never calls done, when the picture is not known.
 */
int view_take(struct view_picture **p, pid_t pid, uint32_t generation,
	      uint32_t index, void (*done)(void *arg), void *arg);
void view_drop(struct view_picture *p);
void view_size(const struct view_picture *p, float *w, float *h);

/* Between begin and end, in the window's pixels. Colours are 0xRRGGBBAA. */
int view_begin(int w, int h);
void view_draw(const struct view_picture *p, struct rect r, float light);
void view_fill(struct rect r, uint32_t rgba);
/* Text size px high at x, y. Returns its width. */
float view_text(const char *s, float x, float y, float px, uint32_t rgba);
float view_text_width(const char *s, float px);
/* save is a PNG to write the frame to, or NULL. */
void view_end(const char *save);

#endif
