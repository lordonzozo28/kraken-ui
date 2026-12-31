/*
 * Record files that several games add to (runtime/portable/recfile.c). Runs
 * itself again to be several games. Usage: recfile_test <folder for its files>
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <process.h>
#else
#include <sys/wait.h>
#include <unistd.h>
#endif

#include "../../runtime/portable/recfile.h"

#define GAMES 4
#define RECORDS 150
#define MAGIC 0x31545354u /* "TST1" */

static int g_fail;
static char g_path[1000];
static uint32_t g_tokens[1200];

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "recfile_test: %s\n", what);
		g_fail = 1;
	}
}

/* Each record's length and tokens follow from its key. */
static struct pipe_rec make(const uint32_t key[2])
{
	struct pipe_rec r = { key, 8, g_tokens, g_tokens, 0, 0 };

	for (int i = 0; i < 1200; ++i)
		g_tokens[i] = key[0] * 1000 + key[1];
	r.nvs = key[1] * 7 % 1100;
	r.nps = key[1] * 13 % 900;
	return r;
}

static int add(uint32_t game, uint32_t i)
{
	uint32_t key[2] = { game, i };
	struct pipe_rec r = make(key);

	return pipe_rec_append(g_path, MAGIC, &r);
}

static int sound(const struct pipe_rec *r)
{
	struct pipe_rec want = make(r->key);

	return r->nvs == want.nvs && r->nps == want.nps &&
	       !memcmp(r->vs, want.vs, 4 * (size_t)r->nvs) &&
	       !memcmp(r->ps, want.ps, 4 * (size_t)r->nps);
}

/* The number of records, all of them sound, or -1. */
static int count(size_t *size)
{
	struct pipe_rec r;
	size_t n, at = 0;
	uint8_t *p = recfile_load(g_path, pipe_rec_size, &n);
	int found = 0;

	while (found >= 0 && pipe_rec_next(p, n, &at, MAGIC, 8, &r))
		found = sound(&r) ? found + 1 : -1;
	free(p);
	if (size)
		*size = n;
	return found;
}

static void damage(const void *p, size_t n)
{
	FILE *f = fopen(g_path, "ab");

	if (!f || fwrite(p, 1, n, f) != n || fclose(f))
		exit(2);
}

static void damage_tests(void)
{
	uint32_t part[5] = { MAGIC, 8, 1, 1, 5000 }, key[3] = { 1, 2, 3 };
	struct pipe_rec other = { key, 12, NULL, NULL, 0, 0 };
	size_t whole, size;

	remove(g_path);
	need(count(NULL) == 0, "no file is no records");
	need(add(0, 5) && add(0, 6) && count(&whole) == 2, "two records");
	damage(part, sizeof(part));
	need(count(&size) == 2 && size == whole, "half a record is left out");
	need(add(0, 7) && count(NULL) == 3, "records after it are kept");
	damage("not a record at all", 19);
	need(count(NULL) == 3, "noise is left out");
	need(add(0, 8) && count(NULL) == 4, "and cut off");
	need(pipe_rec_append(g_path, MAGIC, &other) && add(0, 9) &&
		     count(&size) == 5,
	     "another version's record is passed over");
	need(add(0, 10) && !recfile_replace(g_path, size, "", 0) &&
		     count(&size) == 6,
	     "no replacing what another game added to");
	need(recfile_replace(g_path, size, "", 0) && count(NULL) == 0,
	     "replaced");
}

#ifdef _WIN32
#define proc_t intptr_t

static proc_t start(const char *self, const char *dir, const char *what)
{
	return _spawnl(_P_NOWAIT, self, self, dir, what, (char *)NULL);
}

static int wait_for(proc_t p)
{
	int code = -1;

	_cwait(&code, p, 0);
	return code;
}
#else
#define proc_t pid_t

static proc_t start(const char *self, const char *dir, const char *what)
{
	pid_t pid = fork();

	if (!pid) {
		execl(self, self, dir, what, (char *)NULL);
		_exit(127);
	}
	return pid;
}

static int wait_for(proc_t p)
{
	int st;

	return waitpid(p, &st, 0) == p && WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}
#endif

/* One game: adds its records, and loads the list now and then. */
static int play(uint32_t game)
{
	for (uint32_t i = 0; i < RECORDS; ++i)
		if (!add(game, i) || (i % 50 == 0 && count(NULL) < 1))
			return 1;
	return 0;
}

static void games_test(const char *self, const char *dir)
{
	static const char *const ID[GAMES] = { "0", "1", "2", "3" };
	proc_t p[GAMES];

	remove(g_path);
	for (int i = 0; i < GAMES; ++i)
		p[i] = start(self, dir, ID[i]);
	for (int i = 0; i < GAMES; ++i)
		need(wait_for(p[i]) == 0, "a game added its records");
	need(count(NULL) == GAMES * RECORDS, "every record is there, whole");
}

int main(int argc, char **argv)
{
	if (argc < 2)
		return 2;
	snprintf(g_path, sizeof(g_path), "%s/recfile_test.v1", argv[1]);
	if (argc > 2)
		return play((uint32_t)atoi(argv[2]));
	damage_tests();
	games_test(argv[0], argv[1]);
	if (!g_fail)
		printf("recfile_test: ok\n");
	return g_fail;
}
