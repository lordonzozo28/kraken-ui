/*
 * A faster collision ray against model actors (the "coll_ray" wrap). On by
 * default on builds that map it; FFXI_COLLISION=0 turns it off.
 */
#pragma once
#include "guest.h"

/* The translation's slots (recomp.py --wraps). */
extern GuestFn rt_wrap_coll_ray;
extern const GuestFn rt_orig_coll_ray;
/* coll_place: the actor's position and rotation as a matrix into its space */
extern const GuestFn rt_orig_coll_place;

/* At start-up (host64.c). */
void collfast_setup(void);
