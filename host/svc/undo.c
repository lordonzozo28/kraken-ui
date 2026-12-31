/* Takes back what a mod added (undo.h). */
#include "undo.h"

#include <string.h>

#include "../../runtime/runtime.h"

#define UNDO_MAX 512

static struct undo_entry {
	int owner;
	undo_fn fn;
	void *a, *b;
} g_undo[UNDO_MAX];

static int g_nundo;
static int g_owner = -1;

void undo_add(undo_fn fn, void *a, void *b)
{
	if (g_owner < 0)
		return;
	if (g_nundo == UNDO_MAX) {
		rt_log("[mods] more than %d things to undo\n", UNDO_MAX);
		return;
	}
	g_undo[g_nundo++] = (struct undo_entry){ g_owner, fn, a, b };
}

static void call(void *fn, void *unused)
{
	(void)unused;
	((void (*)(void))fn)();
}

void undo_call(void (*fn)(void))
{
	undo_add(call, (void *)fn, NULL);
}

void undo_record(int owner)
{
	g_owner = owner;
}

void undo_stop(void)
{
	g_owner = -1;
}

void undo_run(int owner)
{
	for (int i = g_nundo - 1; i >= 0; --i) {
		struct undo_entry e = g_undo[i];

		if (e.owner != owner)
			continue;
		g_nundo--;
		memmove(&g_undo[i], &g_undo[i + 1],
			(size_t)(g_nundo - i) * sizeof(e));
		e.fn(e.a, e.b);
	}
}
