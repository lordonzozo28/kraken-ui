/* A USB keyboard, plugged in at any time. See usb_kbd.c. */
#pragma once

#include <stdint.h>

#include "usb_keys.h"

/* Starts looking for one. FFXI_WII_KBD=0: does nothing. */
void xi_usb_kbd_start(void);

/* The next key event, for the game's thread alone. 0: none. */
int xi_usb_kbd_next(uint32_t now_ms, struct XiKeyEvent *e);

/* The modifiers held, with Caps Lock and Num Lock. */
SDL_Keymod xi_usb_kbd_mod(void);
