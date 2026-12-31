/* Settings files that several running games share (savefile.h). */
#include "savefile.h"

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <process.h>
#else
#include <unistd.h>
#endif

#include "runtime.h"

struct line {
	const char *p, *section, *key;
	int len, section_len, key_len; /* key_len 0: a note or blank */
};

struct lines {
	struct line *v;
	int n;
};

static void add_bytes(struct savetext *t, const char *p, size_t n)
{
	if (t->n + n + 1 > t->cap) {
		size_t cap = (t->n + n + 1) * 2;
		char *grown = realloc(t->p, cap);

		if (!grown)
			abort();
		t->p = grown;
		t->cap = cap;
	}
	memcpy(t->p + t->n, p, n);
	t->n += n;
	t->p[t->n] = 0;
}

void savetext_add(struct savetext *t, const char *fmt, ...)
{
	char small[512], *big;
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vsnprintf(small, sizeof(small), fmt, ap);
	va_end(ap);
	if (n < 0)
		return;
	if ((size_t)n < sizeof(small)) {
		add_bytes(t, small, (size_t)n);
		return;
	}
	big = malloc((size_t)n + 1);
	if (!big)
		abort();
	va_start(ap, fmt);
	vsnprintf(big, (size_t)n + 1, fmt, ap);
	va_end(ap);
	add_bytes(t, big, (size_t)n);
	free(big);
}

static char *take(struct savetext *t)
{
	char *p;

	add_bytes(t, "", 0);
	p = t->p;
	memset(t, 0, sizeof(*t));
	return p;
}

#if PLAT_MANY_GAMES
static int same(const char *a, int na, const char *b, int nb)
{
	if (na != nb)
		return 0;
	for (int i = 0; i < na; ++i) {
		int x = (unsigned char)a[i], y = (unsigned char)b[i];

		if (x >= 'A' && x <= 'Z')
			x += 32;
		if (y >= 'A' && y <= 'Z')
			y += 32;
		if (x != y)
			return 0;
	}
	return 1;
}

/* A registry value's name is in quotes and may hold a '='. */
static int key_length(const char *p, int len)
{
	int i = 0;

	if (!len || *p == '#' || *p == ';')
		return 0;
	if (*p == '"')
		for (i = 1; i < len && p[i] != '"';)
			++i;
	while (i < len && p[i] != '=')
		++i;
	if (i == len)
		return 0;
	while (i && (p[i - 1] == ' ' || p[i - 1] == '\t'))
		--i;
	return i;
}

static struct lines split(const char *text)
{
	struct lines l = { NULL, 0 };
	const char *section = "";
	int section_len = 0, cap = 0;

	while (*text) {
		int whole = (int)strcspn(text, "\n"), len = whole;
		struct line *v;

		while (len && (text[len - 1] == '\r' || text[len - 1] == ' ' ||
			       text[len - 1] == '\t'))
			--len;
		if (l.n == cap) {
			cap = cap ? cap * 2 : 64;
			v = realloc(l.v, (size_t)cap * sizeof(*v));
			if (!v)
				abort();
			l.v = v;
		}
		v = &l.v[l.n++];
		if (len && *text == '[') {
			section = text;
			section_len = len;
		}
		v->p = v->key = text;
		v->len = len;
		v->section = section;
		v->section_len = section_len;
		v->key_len = *text == '[' ? 0 : key_length(text, len);
		text += whole;
		text += *text == '\n';
	}
	return l;
}

static const struct line *find(const struct lines *l, const struct line *want)
{
	for (int i = 0; i < l->n; ++i) {
		const struct line *a = &l->v[i];

		if (a->key_len &&
		    same(a->key, a->key_len, want->key, want->key_len) &&
		    same(a->section, a->section_len, want->section,
			 want->section_len))
			return a;
	}
	return NULL;
}

static int changed(const struct lines *base, const struct line *mine)
{
	const struct line *was = find(base, mine);

	return !was || was->len != mine->len ||
	       memcmp(was->p, mine->p, (size_t)mine->len) != 0;
}

static void put(struct savetext *out, const char *p, int len)
{
	add_bytes(out, p, (size_t)len);
	add_bytes(out, "\n", 1);
}

/* This game's new lines of one section, those the file has no line for. */
static void put_new(struct savetext *out, const struct lines *file,
		    const struct lines *base, const struct lines *mine,
		    const char *section, int section_len, int header)
{
	for (int i = 0; i < mine->n; ++i) {
		const struct line *m = &mine->v[i];

		if (!m->key_len ||
		    !same(m->section, m->section_len, section, section_len) ||
		    find(file, m) || !changed(base, m))
			continue;
		if (header) {
			add_bytes(out, "\n", 1);
			put(out, section, section_len);
			header = 0;
		}
		put(out, m->p, m->len);
	}
}

static int has_section(const struct lines *l, int n, const char *s, int len)
{
	for (int i = 0; i < n; ++i)
		if (same(l->v[i].section, l->v[i].section_len, s, len))
			return 1;
	return 0;
}

static char *merge(const char *file_text, const char *base_text,
		   const char *mine_text)
{
	struct lines file = split(file_text), base = split(base_text);
	struct lines mine = split(mine_text);
	struct savetext out = { NULL, 0, 0 };

	for (int i = 0; i < file.n;) {
		const char *section = file.v[i].section;
		int len = file.v[i].section_len, end = i, body;

		while (end < file.n && file.v[end].section == section)
			++end;
		/* New lines go before the blank ones that end a section. */
		for (body = end; body > i && !file.v[body - 1].len;)
			--body;
		for (; i < body; ++i) {
			const struct line *f = &file.v[i], *m;

			m = f->key_len ? find(&mine, f) : NULL;
			if (m && changed(&base, m))
				put(&out, m->p, m->len);
			else if (m || !f->key_len || !find(&base, f))
				put(&out, f->p, f->len);
		}
		put_new(&out, &file, &base, &mine, section, len, 0);
		for (; i < end; ++i)
			put(&out, "", 0);
	}
	for (int i = 0; i < mine.n; ++i) {
		const char *section = mine.v[i].section;
		int len = mine.v[i].section_len;

		if (!has_section(&file, file.n, section, len) &&
		    !has_section(&mine, i, section, len))
			put_new(&out, &file, &base, &mine, section, len,
				len > 0);
	}
	free(file.v);
	free(base.v);
	free(mine.v);
	return take(&out);
}

static char *read_file(const char *path)
{
	size_t n = 0;
	unsigned char *raw = plat_read_file(path, &n);
	char *text;

	/* An empty file, or a registry export in UTF-16, is written anew. */
	if (!raw || !n || (n >= 2 && raw[0] == 0xFF && raw[1] == 0xFE)) {
		free(raw);
		return NULL;
	}
	text = malloc(n + 1);
	if (!text)
		abort();
	memcpy(text, raw, n);
	text[n] = 0;
	free(raw);
	return text;
}

PlatFile *savefile_lock(const char *path, uint32_t wait_ms)
{
	char name[1200];
	size_t n = strlen(path);
	uint64_t start;
	PlatFile *f;

	while (n && path[n - 1] != '/' && path[n - 1] != '\\')
		--n;
	snprintf(name, sizeof(name), "%.*sgames.lock", (int)n, path);
	f = plat_file_open(name, PLAT_READ | PLAT_WRITE | PLAT_CREATE);
	if (!f)
		return NULL;
	start = rt_monotonic_ns();
	while (!plat_file_lock(f)) {
		if (rt_monotonic_ns() - start >= wait_ms * 1000000ull) {
			fprintf(stderr, "[save] %s: held by another game\n",
				name);
			plat_file_close(f);
			return NULL;
		}
		plat_sleep_ms(5);
	}
	return f;
}
#else
PlatFile *savefile_lock(const char *path, uint32_t wait_ms)
{
	(void)path;
	(void)wait_ms;
	return NULL;
}
#endif

void savefile_unlock(PlatFile *lock)
{
	if (lock)
		plat_file_close(lock);
}

void savefile_temp(char *out, size_t n, const char *path)
{
#if PLAT_MANY_GAMES
	snprintf(out, n, "%s.%lu.tmp", path, (unsigned long)getpid());
#else
	snprintf(out, n, "%s.tmp", path);
#endif
}

void savefile_open(struct savefile *s, const char *path, struct savetext *t)
{
	snprintf(s->path, sizeof(s->path), "%s", path);
	free(s->base);
	s->base = take(t);
}

static int write_file(const char *path, const char *text)
{
	char tmp[1200];
	size_t n = strlen(text);
	FILE *f;
	int ok;

	savefile_temp(tmp, sizeof(tmp), path);
	f = fopen(tmp, "w");
	if (!f)
		return 0;
	ok = fwrite(text, 1, n, f) == n;
	ok = !fclose(f) && ok;
	if (!ok) {
		plat_unlink(tmp);
		return 0;
	}
	/*
	 * Windows refuses while a program has the old file open. The Wii's
	 * card never replaces a file.
	 */
	for (int i = 0; !plat_rename(tmp, path); ++i) {
		if (i == 10) {
			/* Without the old file, tmp is the only copy. */
			if (PLAT_MANY_GAMES)
				plat_unlink(tmp);
			return 0;
		}
		if (PLAT_MANY_GAMES)
			plat_sleep_ms(5);
		else
			plat_unlink(path);
	}
	return 1;
}

int savefile_save(struct savefile *s, struct savetext *t)
{
	char *mine = take(t), *merged = NULL;
	PlatFile *lock;
	int ok;

	if (!s->path[0]) {
		free(mine);
		return 0;
	}
	lock = savefile_lock(s->path, SAVEFILE_WAIT_MS);
#if PLAT_MANY_GAMES
	char *file = read_file(s->path);

	if (file)
		merged = merge(file, s->base ? s->base : "", mine);
	free(file);
#endif
	ok = write_file(s->path, merged ? merged : mine);
	savefile_unlock(lock);
	free(merged);
	if (!ok) {
		fprintf(stderr, "[save] cannot write %s\n", s->path);
		free(mine);
		return 0;
	}
	free(s->base);
	s->base = mine;
	return 1;
}
