/*
 * The native mods' settings windows (modwin.cpp): one per mod that is on and
 * has config rows (svc/mods.h), drawn like the game's own Config pages.
 */
#ifndef XI_MODWIN_H
#define XI_MODWIN_H

#include "imgui.h"

/* Draws the open ones, inside the overlay's ImGui frame. */
extern "C" void modwin_draw(void);

/* What dl draws next blends so, as D3DBLEND values (gui.cpp). */
extern "C" void xi_gui_blend(struct ImDrawList *dl, int src, int dst);

#endif
