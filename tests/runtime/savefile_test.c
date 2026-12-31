/*
 * Settings files that several games share (runtime/portable/savefile.c), and
 * the file lock under them (plat_file_lock). Runs itself again for the tests
 * that need several games. Usage: savefile_test <folder for its files>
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

#include "../../runtime/portable/plat.h"
#include "../../runtime/runtime.h"
#include "../../runtime/portable/savefile.h"

#define GAMES 4
#define SAVES 60

static int g_fail;
static char g_path[1000];

static void need(int ok, const char *what)
{
	if (!ok) {
		fprintf(stderr, "savefile_test: %s\n", what);
		g_fail = 1;
	}
}

static struct savetext text(const char *s)
{
	struct savetext t = { NULL, 0, 0 };

	savetext_add(&t, "%s", s);
	return t;
}

static void write_plain(const char *s)
{
	FILE *f = fopen(g_path, "w");

	if (!f || fputs(s, f) < 0 || fclose(f))
		exit(2);
}

static char *read_plain(void)
{
	static char buf[65536];
	FILE *f = fopen(g_path, "r");
	size_t n = f ? fread(buf, 1, sizeof(buf) - 1, f) : 0;

	if (f)
		fclose(f);
	buf[n] = 0;
	return buf;
}

/* A game that held base saves mine over a file that has become file. */
static void merges(const char *file, const char *base, const char *mine,
		   const char *want, const char *what)
{
	struct savefile s = { "", NULL };
	struct savetext t = text(base);

	remove(g_path);
	if (file)
		write_plain(file);
	savefile_open(&s, g_path, &t);
	t = text(mine);
	need(savefile_save(&s, &t), what);
	if (strcmp(read_plain(), want)) {
		fprintf(stderr, "savefile_test: %s: got\n%s", what,
			read_plain());
		g_fail = 1;
	}
	free(s.base);
}

static void merge_tests(void)
{
	struct savefile a = { "", NULL }, b = { "", NULL };
	struct savetext t;

	merges(NULL, "a=1\n", "a=1\nb=2\n", "a=1\nb=2\n", "no file yet");
	merges("a=9\nb=2\n", "a=1\nb=2\n", "a=1\nb=3\n", "a=9\nb=3\n",
	       "the other game's change stays");
	merges("a=9\n", "a=1\n", "a=2\n", "a=2\n", "both changed: the last");
	merges("# note\nB = on\nz = on\na = on\n", "b = on\na = on\n",
	       "b = off\na = on\nc = on\n",
	       "# note\nb = off\nz = on\na = on\nc = on\n",
	       "order, notes and case");
	merges("a=1\nb=2\n", "a=1\nb=2\n", "a=1\n", "a=1\n", "this one's drop");
	merges("a=1\n", "a=1\nb=2\n", "a=1\nb=2\n", "a=1\n",
	       "the other's drop");
	merges("[x]\nk=1\n\n[y]\nk=1\n", "[x]\nk=1\n\n[y]\nk=1\n",
	       "[x]\nk=1\nn=1\n\n[y]\nk=2\n\n[w]\nk=3\n",
	       "[x]\nk=1\nn=1\n\n[y]\nk=2\n\n[w]\nk=3\n", "sections");
	merges("REGEDIT4\n\n[R]\n\"a=b\"=dword:1\n@=\"x\"\n",
	       "REGEDIT4\n\n[R]\n\"a=b\"=dword:1\n@=\"x\"\n",
	       "REGEDIT4\n\n[R]\n\"a=b\"=dword:2\n@=\"y\"\n",
	       "REGEDIT4\n\n[R]\n\"a=b\"=dword:2\n@=\"y\"\n", "registry names");

	/* Two games, turn by turn. */
	write_plain("a=1\nb=1\n");
	t = text("a=1\nb=1\n");
	savefile_open(&a, g_path, &t);
	t = text("a=1\nb=1\n");
	savefile_open(&b, g_path, &t);
	t = text("a=2\nb=1\n");
	savefile_save(&a, &t);
	t = text("a=1\nb=2\n");
	savefile_save(&b, &t);
	t = text("a=3\nb=1\n");
	savefile_save(&a, &t);
	need(!strcmp(read_plain(), "a=3\nb=2\n"), "two games in turn");
	free(a.base);
	free(b.base);
}

/* One game: counts its own key up, with a save at each step. */
static int play(const char *id)
{
	struct savefile s = { "", NULL };
	struct savetext t = text("");

	savefile_open(&s, g_path, &t);
	for (int i = 1; i <= SAVES; ++i) {
		savetext_add(&t, "game%s=%d\n", id, i);
		if (!savefile_save(&s, &t))
			return 1;
	}
	return 0;
}

/* Exits 0 if it got the lock. */
static int try_lock(void)
{
	PlatFile *f = plat_file_open(g_path, PLAT_READ | PLAT_WRITE);
	int got = f && plat_file_lock(f);

	if (f)
		plat_file_close(f);
	return !got;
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

static void lock_tests(const char *self, const char *dir)
{
	char buf[8] = "";
	PlatFile *f;

	write_plain("0123456");
	f = plat_file_open(g_path, PLAT_READ | PLAT_WRITE);
	need(f && plat_file_lock(f), "a free file locks");
	need(wait_for(start(self, dir, "lock")) == 1, "a held file refuses");
	need(plat_file_read(f, buf, 7) == 7 && !strcmp(buf, "0123456"),
	     "the holder reads");
	need(!strcmp(read_plain(), "0123456"), "others can read it");
	plat_file_close(f);
	need(wait_for(start(self, dir, "lock")) == 0, "closing frees it");
}

/* Holds the folder's lock for ms, and shows it has it with a file. */
static int hold(int ms)
{
	char ready[1100];
	PlatFile *lock = savefile_lock(g_path, SAVEFILE_WAIT_MS);
	FILE *f;

	snprintf(ready, sizeof(ready), "%s.held", g_path);
	f = fopen(ready, "w");
	if (f)
		fclose(f);
	plat_sleep_ms((uint32_t)ms);
	savefile_unlock(lock);
	return !lock;
}

/* A save while another game stands still for ms in the middle of its own. */
static void slow_test(const char *self, const char *dir, int ms)
{
	struct savefile s = { "", NULL };
	struct savetext t = text("");
	char what[32], ready[1100];
	uint64_t t0;
	uint32_t waited;
	PlatStat st;
	proc_t p;

	write_plain("other=1\n");
	snprintf(ready, sizeof(ready), "%s.held", g_path);
	remove(ready);
	snprintf(what, sizeof(what), "hold%d", ms);
	p = start(self, dir, what);
	for (int i = 0; i < 1000 && !plat_stat(ready, &st); ++i)
		plat_sleep_ms(5);
	savefile_open(&s, g_path, &t);
	t = text("mine=1\n");
	t0 = rt_monotonic_ns();
	need(savefile_save(&s, &t), "a save beside a slow game");
	waited = (uint32_t)((rt_monotonic_ns() - t0) / 1000000);
	need(waited >= (uint32_t)(ms < SAVEFILE_WAIT_MS ? ms / 2 :
							  SAVEFILE_WAIT_MS),
	     "it waits for the slow game");
	need(!strcmp(read_plain(), "other=1\nmine=1\n"), "both games' lines");
	need(wait_for(p) == 0, "the slow game had the lock");
	remove(ready);
	free(s.base);
}

/* Two games that write at once, neither with the lock. */
static void temp_test(void)
{
	char mine[1100], plain[1100];

	savefile_temp(mine, sizeof(mine), g_path);
	snprintf(plain, sizeof(plain), "%s.tmp", g_path);
	need(strcmp(mine, plain) != 0, "a temporary file of its own");
}

static void games_test(const char *self, const char *dir)
{
	static const char *const ID[GAMES] = { "0", "1", "2", "3" };
	proc_t p[GAMES];
	char want[32];

	write_plain("# shared\n");
	for (int i = 0; i < GAMES; ++i)
		p[i] = start(self, dir, ID[i]);
	for (int i = 0; i < GAMES; ++i)
		need(wait_for(p[i]) == 0, "a game saved");
	for (int i = 0; i < GAMES; ++i) {
		snprintf(want, sizeof(want), "game%d=%d\n", i, SAVES);
		need(strstr(read_plain(), want) != NULL,
		     "every game's last save is there");
	}
}

int main(int argc, char **argv)
{
	if (argc < 2)
		return 2;
	snprintf(g_path, sizeof(g_path), "%s/savefile_test.cfg", argv[1]);
	if (argc > 2 && !strncmp(argv[2], "hold", 4))
		return hold(atoi(argv[2] + 4));
	if (argc > 2)
		return !strcmp(argv[2], "lock") ? try_lock() : play(argv[2]);
	merge_tests();
	lock_tests(argv[0], argv[1]);
	temp_test();
	slow_test(argv[0], argv[1], 600);
	slow_test(argv[0], argv[1], SAVEFILE_WAIT_MS + 1000);
	games_test(argv[0], argv[1]);
	if (!g_fail)
		printf("savefile_test: ok\n");
	return g_fail;
}
