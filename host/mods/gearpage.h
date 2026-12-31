/*
 * The gear rules' screens: the rules by moment, one rule, the condition
 * picker, the sets, the modes and locks, and trying it all. One sheet, drawn
 * for MOD_GEAR (gear.c), over the profile that gear.h hands out. Every edit
 * is saved at once.
 *
 *  gearpage.cpp  the sheet, the rules and one rule
 *  gearcond.cpp  picking a condition
 *  gearsets.cpp  the sets
 *  gearmodes.cpp the modes and locks
 *  geartry.cpp   what the rules would wear, and why
 *  gearimport.cpp the game's equipment sets
 *  gearkeys.cpp  the keys shown while no sheet is open
 */
#ifndef MOD_GEARPAGE_H
#define MOD_GEARPAGE_H

#ifdef __cplusplus
extern "C" {
#endif

/* Opens the sheet. Back goes to the Equipment sheet if it came from there. */
int gear_page_open(int from_equipment); /* 0 while the mod is off */
int gear_page_ready(void); /* the mod is on */

/* MOD_GEAR's calls */
void gear_page_on(int on);
void gear_page_frame(void);
void gear_page_draw(float w, float h);
void gear_page_pointer(int id, int phase, float x, float y);

#ifdef __cplusplus
}
#endif
#endif
