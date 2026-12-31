#include "contact.h"

#include <stddef.h>

#include "../../runtime/guest.h"
#include "../../runtime/runtime.h"
#include "sites.h"
#include "undo.h"

/* An actor's u16 of reasons to be hidden: the check skips it when set. */
#define ACTOR_HIDDEN 0xb2

static int (*g_pass)(uint32_t *actors, int max);

#if defined(FFXI_WRAP_CONTACT_ACTOR)
/* The nearest character in the way holds the player, unless it is hidden. */
static void wrap_contact(Guest *g)
{
	uint32_t actor[CONTACT_MAX];
	uint16_t was[CONTACT_MAX];
	int n = g_pass ? g_pass(actor, CONTACT_MAX) : 0;

	for (int i = 0; i < n; ++i) {
		was[i] = rd16(actor[i] + ACTOR_HIDDEN);
		wr16(actor[i] + ACTOR_HIDDEN, was[i] | 1);
	}
	RT_NEXT(contact_actor, wrap_contact, g);
	for (int i = n - 1; i >= 0; --i)
		wr16(actor[i] + ACTOR_HIDDEN, was[i]);
}
#endif

static void drop(void *a, void *b)
{
	(void)a;
	(void)b;
	g_pass = NULL;
}

int contact_pass(int (*fn)(uint32_t *actors, int max))
{
	if (g_pass && g_pass != fn)
		return -1;
	g_pass = fn;
	undo_add(drop, NULL, NULL);
#if defined(FFXI_WRAP_CONTACT_ACTOR)
	RT_WRAP(contact_actor, RT_ORDER_NORMAL, wrap_contact);
#endif
	return 0;
}
