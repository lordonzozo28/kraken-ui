/*
 * HD interface: the art of each sheet the game's interface is drawn from
 * (art.c), and the colour of each quad (hdui.c).
 */
#ifndef HDUI_H
#define HDUI_H

#include <stdint.h>

/* What a sheet holds. An id the renderer gives back with each quad. */
enum sheet {
	SHEET_NONE,
	SHEET_SMOOTH, /* the game's own art, enlarged with clean edges */
	SHEET_PANEL, /* a window's ground, which tiles */
	SHEET_LINE_H, /* window lines: across, down and both */
	SHEET_LINE_V,
	SHEET_LINE_BOX,
	SHEET_BUTTON,
	SHEET_GAUGE, /* gauges, their brass ends, and the macro slot */
	SHEET_BALLS, /* the leader dots and other balls */
	SHEET_MARKS, /* the compass's dots */
	SHEET_ARROW, /* the selector's six frames */
	SHEET_NET, /* the network window's arrows */
	SHEET_SLOT, /* the bevelled slot items sit in */
	SHEET_RING, /* a quarter of the compass */
	SHEET_CHAT, /* the fonts: chat and help, menus, names, and titles */
	SHEET_LABEL,
	SHEET_NAME,
	SHEET_TITLE,
	SHEET_KEY, /* the plain font of the macro bar */
};

enum sheet art_sheet(uint64_t hash);
/*
 * A sheet's new art as B, G, R, A bytes, *size x *size, malloc'd. px is the
 * game's, w x w. square is the player's Button Shape.
 */
uint8_t *art_draw(enum sheet s, uint32_t w, uint32_t format, const uint8_t *px,
		  uint32_t pitch, int square, uint32_t *size);

#endif
