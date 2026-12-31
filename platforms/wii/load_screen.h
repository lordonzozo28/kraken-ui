/*
 * The loading screen, from the program's start to the game's first picture:
 * what it does now, a bar, and why when the game cannot start. load_draw.h
 * draws it. FFXI_WII_BOOT_TEXT=1 as an argument shows the log's lines
 * instead.
 */
#pragma once

/* In the order they come. */
enum XiLoadStep {
	XI_LOAD_PADS,
	XI_LOAD_CARD,
	XI_LOAD_USB,
	XI_LOAD_NET,
	XI_LOAD_SIGN_IN,
	XI_LOAD_MEMORY,
	XI_LOAD_GAME,
	XI_LOAD_VIDEO,
	XI_LOAD_FILES,
	XI_LOAD_STEPS
};

/* The framebuffer is on the TV. Returns 0 when there is no memory for it. */
int xi_load_start(void);
/* The game has not shown a picture yet, and the screen is up. */
int xi_load_up(void);
/* what: put after the step's own words, or NULL. */
void xi_load_step(enum XiLoadStep step, const char *what);
/* A file the game opens, in small print. */
void xi_load_file(const char *path);
/* A line for stderr. The last one says why the game could not start. */
void xi_load_said(const char *line);
/* Shows that line. */
void xi_load_failed(void);
