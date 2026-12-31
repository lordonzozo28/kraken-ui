/*
 * Gear rules as text (gearfile.h). For example:
 *
 *	gear 1
 *	on yes
 *	mode "Casting" "Normal" "Resistant"
 *	set "Enfeebling"
 *		head 23456 order 5 augs 512 1025
 *		sub empty
 *	rule "Enfeebling" on
 *		when casting
 *		if skill is 35
 *		if buff_count 5 over 1
 *		if mode "Casting" is "Resistant"
 *		if action is spell 57 ability 82
 *
 * Slots a set does not list are left alone. A file with any error is
 * refused whole: a rule missing one condition would fit too often.
 */
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gearfile.h"
#include "plat.h"

enum { VERSION = 1, TOKENS = 24, LINE = 1024 };

static const char *const SLOTS[] = { "main", "sub",   "range", "ammo",
				     "head", "body",  "hands", "legs",
				     "feet", "neck",  "waist", "ear1",
				     "ear2", "ring1", "ring2", "back",
				     NULL };
static const char *const MOMENTS[] = {
	"idle",	       "fighting",    "resting",  "before_cast",
	"casting",     "before_shot", "shooting", "weapon_skill",
	"job_ability", "using_item",  "pet_acts", "any_time",
	NULL
};
static const char *const OPS[] = { "is", "not", "under", "over", NULL };

static int word_index(const char *const *words, const char *w)
{
	for (int i = 0; words[i]; ++i)
		if (!strcmp(words[i], w))
			return i;
	return -1;
}

int gear_slot_find(const char *word)
{
	return word_index(SLOTS, word);
}

/* --- writing ------------------------------------------------------------- */

struct text {
	char *s;
	size_t n, cap;
	int failed;
};

static void add(struct text *t, const char *fmt, ...)
{
	va_list ap;
	int n;

	if (t->failed)
		return;
	if (t->cap - t->n < LINE) {
		size_t cap = t->cap * 2 + 4 * LINE;
		char *s = (char *)realloc(t->s, cap);

		if (!s) {
			t->failed = 1;
			return;
		}
		t->s = s, t->cap = cap;
	}
	va_start(ap, fmt);
	n = vsnprintf(t->s + t->n, t->cap - t->n, fmt, ap);
	va_end(ap);
	if (n < 0 || (size_t)n >= t->cap - t->n)
		t->failed = 1;
	else
		t->n += (size_t)n;
}

static void add_set(struct text *t, const struct gear_set *s)
{
	add(t, "\nset \"%s\"\n", s->name);
	for (int k = 0; k < GEAR_SLOTS; ++k) {
		const struct gear_piece *g = &s->slot[k];

		if (g->kind == GEAR_LEAVE)
			continue;
		if (g->kind == GEAR_EMPTY)
			add(t, "\t%s empty", SLOTS[k]);
		else
			add(t, "\t%s %u", SLOTS[k], g->id);
		if (g->order)
			add(t, " order %d", g->order);
		if (g->kind == GEAR_ITEM && g->augs) {
			add(t, " augs");
			for (int i = 0; i < g->augs && i < GEAR_AUGS; ++i)
				add(t, " %u", g->aug[i]);
		}
		add(t, "\n");
	}
}

static void add_value(struct text *t, const struct gear_profile *p,
		      const struct gear_cond *c, const struct gear_value *v)
{
	const struct gear_key_info *k = gear_key_info(c->key);
	const struct gear_key_info *kinds = gear_key_info(GEAR_K_ACTION_KIND);

	switch (k->kind) {
	case GEAR_WORD:
		add(t, " %s", k->words[v->n - k->first]);
		break;
	case GEAR_TEXT:
		add(t, " \"%s\"", v->text);
		break;
	case GEAR_MODE:
		add(t, " \"%s\"", p->mode[c->arg].value[v->n]);
		break;
	case GEAR_ACTION:
		add(t, " %s %d", kinds->words[v->n >> 16], v->n & 0xffff);
		break;
	default:
		add(t, " %d", v->n);
	}
}

static void add_rule(struct text *t, const struct gear_profile *p,
		     const struct gear_rule *r)
{
	add(t, "\nrule \"%s\" %s\n\twhen", p->set[r->set].name,
	    r->on ? "on" : "off");
	for (int m = 0; m < GEAR_MOMENTS; ++m)
		if (r->when >> m & 1)
			add(t, " %s", MOMENTS[m]);
	add(t, "\n");
	for (int i = 0; i < r->count; ++i) {
		const struct gear_cond *c = &r->cond[i];

		add(t, "\tif %s", gear_key_info(c->key)->name);
		if (c->key == GEAR_K_WORN)
			add(t, " %s", SLOTS[c->arg]);
		else if (gear_key_of_buff(c->key))
			add(t, " %u", c->arg);
		else if (c->key == GEAR_K_MODE)
			add(t, " \"%s\"", p->mode[c->arg].name);
		add(t, " %s", OPS[c->op]);
		for (int k = 0; k < c->count; ++k)
			add_value(t, p, c, &c->value[k]);
		add(t, "\n");
	}
}

/* 1 if gear_parse() would take the rule back. */
static int rule_ok(const struct gear_profile *p, const struct gear_rule *r)
{
	if (!r->when || r->when >> GEAR_MOMENTS || r->set >= p->sets ||
	    r->count > GEAR_CONDS)
		return 0;
	for (int i = 0; i < r->count; ++i)
		if (!gear_cond_ok(p, &r->cond[i]))
			return 0;
	return 1;
}

char *gear_format(const struct gear_profile *p)
{
	struct text t = { 0 };

	for (int i = 0; i < p->rules; ++i)
		if (!rule_ok(p, &p->rule[i]))
			return NULL;
	add(&t, "gear %d\non %s\n", VERSION, p->on ? "yes" : "no");
	for (int i = 0; i < p->modes; ++i) {
		const struct gear_mode *m = &p->mode[i];

		add(&t, "mode \"%s\"", m->name);
		for (int k = 0; k < m->count; ++k)
			add(&t, " \"%s\"", m->value[k]);
		add(&t, "\n");
	}
	for (int i = 0; i < p->sets; ++i)
		add_set(&t, &p->set[i]);
	for (int i = 0; i < p->rules; ++i)
		add_rule(&t, p, &p->rule[i]);
	if (t.failed) {
		free(t.s);
		return NULL;
	}
	return t.s;
}

/* --- reading ------------------------------------------------------------- */

struct reader {
	struct gear_profile *p;
	struct gear_error *err;
	int line;
	int seen; /* the "gear" line */
	int set, rule; /* the one open, or -1 */
	int n; /* tokens on this line */
	struct {
		char *s;
		int quoted;
	} tok[TOKENS];
};

static int fail(struct reader *r, const char *fmt, ...)
{
	va_list ap;

	r->err->line = r->line;
	va_start(ap, fmt);
	vsnprintf(r->err->what, sizeof(r->err->what), fmt, ap);
	va_end(ap);
	return -1;
}

/* Splits a line in place into words and "quoted names". */
static int split(struct reader *r, char *s)
{
	r->n = 0;
	for (;;) {
		char *end;

		s += strspn(s, " \t");
		if (!*s)
			return 0;
		if (r->n == TOKENS)
			return fail(r, "too many words");
		r->tok[r->n].quoted = *s == '"';
		if (*s == '"') {
			end = strchr(++s, '"');
			if (!end)
				return fail(r, "a quote is not closed");
			if (end[1] && !strchr(" \t", end[1]))
				return fail(r, "no space after a quote");
		} else {
			end = s + strcspn(s, " \t");
		}
		r->tok[r->n++].s = s;
		if (!*end)
			return 0;
		*end = 0;
		s = end + 1;
	}
}

/* Word i, or "" past the end or for a quoted name. */
static const char *word(const struct reader *r, int i)
{
	return i < r->n && !r->tok[i].quoted ? r->tok[i].s : "";
}

/* Quoted name i, or "" past the end or for a bare word. */
static const char *name(const struct reader *r, int i)
{
	return i < r->n && r->tok[i].quoted ? r->tok[i].s : "";
}

static int read_number(struct reader *r, int i, long lo, long hi, long *v)
{
	const char *s = word(r, i);
	char *end;

	errno = 0;
	*v = strtol(s, &end, 10);
	if (!*s || *end || errno || *v < lo || *v > hi)
		return fail(r, "expected a number from %ld to %ld", lo, hi);
	return 0;
}

static int read_mode(struct reader *r)
{
	int m = gear_mode_add(r->p, name(r, 1));

	if (m < 0)
		return fail(r, "bad or repeated mode name, or too many modes");
	if (r->n < 3)
		return fail(r, "a mode needs values");
	for (int i = 2; i < r->n; ++i)
		if (gear_mode_value_add(r->p, m, name(r, i)) < 0)
			return fail(r, "bad, repeated or too many mode values");
	return 0;
}

static int read_piece(struct reader *r, int slot)
{
	struct gear_piece *g = &r->p->set[r->set].slot[slot];
	int i = 2;
	long v;

	if (g->kind != GEAR_LEAVE)
		return fail(r, "%s is in this set twice", SLOTS[slot]);
	if (!strcmp(word(r, 1), "empty")) {
		g->kind = GEAR_EMPTY;
	} else {
		if (read_number(r, 1, 1, 0xffff, &v))
			return -1;
		g->kind = GEAR_ITEM;
		g->id = (uint16_t)v;
	}
	if (!strcmp(word(r, i), "order")) {
		if (read_number(r, i + 1, -128, 127, &v))
			return -1;
		g->order = (int8_t)v;
		i += 2;
	}
	if (g->kind == GEAR_ITEM && !strcmp(word(r, i), "augs")) {
		if (r->n - ++i < 1 || r->n - i > GEAR_AUGS)
			return fail(r, "augs takes 1 to %d numbers", GEAR_AUGS);
		for (; i < r->n; ++i) {
			if (read_number(r, i, 0, 0xffff, &v))
				return -1;
			g->aug[g->augs++] = (uint16_t)v;
		}
	}
	return i < r->n ? fail(r, "unknown word after the piece") : 0;
}

static int read_rule(struct reader *r)
{
	int set = gear_set_find(r->p, name(r, 1));
	int on = !strcmp(word(r, 2), "on");

	if (set < 0)
		return fail(r, "no set above has this rule's name");
	if (r->n != 3 || (!on && strcmp(word(r, 2), "off")))
		return fail(r, "a rule is on or off");
	/* its own "when" line replaces this */
	r->rule = gear_rule_add(r->p, 1 << GEAR_ANY_TIME, set);
	if (r->rule < 0)
		return fail(r, "too many rules");
	r->p->rule[r->rule].when = 0;
	r->p->rule[r->rule].on = (uint8_t)on;
	return 0;
}

static int read_when(struct reader *r)
{
	struct gear_rule *u = &r->p->rule[r->rule];

	if (u->when || r->n < 2)
		return fail(r, "a rule has one \"when\" line, with moments");
	for (int i = 1; i < r->n; ++i) {
		int m = word_index(MOMENTS, word(r, i));

		if (m < 0)
			return fail(r, "unknown moment");
		u->when |= (uint16_t)(1 << m);
	}
	return 0;
}

/* Reads the value at token *i, and moves *i past it. */
static int read_value(struct reader *r, const struct gear_cond *c,
		      struct gear_value *v, int *i)
{
	const struct gear_key_info *k = gear_key_info(c->key);
	const struct gear_key_info *kinds = gear_key_info(GEAR_K_ACTION_KIND);
	int at = (*i)++;
	long n = 0;
	int w;

	switch (k->kind) {
	case GEAR_WORD:
		w = word_index(k->words, word(r, at));
		if (w < 0)
			return fail(r, "unknown value for %s", k->name);
		n = k->first + w;
		break;
	case GEAR_TEXT:
		if (!gear_name_ok(name(r, at)) ||
		    strlen(name(r, at)) >= sizeof(v->text))
			return fail(r, "expected a short quoted name");
		strcpy(v->text, name(r, at));
		break;
	case GEAR_MODE:
		n = gear_mode_value_find(r->p, c->arg, name(r, at));
		if (n < 0)
			return fail(r, "the mode has no such value");
		break;
	case GEAR_ACTION:
		w = word_index(kinds->words, word(r, at));
		if (w < 0)
			return fail(r, "unknown kind of action");
		if (read_number(r, (*i)++, 0, 0xffff, &n))
			return -1;
		n = gear_action((enum gear_action_kind)w, (uint16_t)n);
		break;
	default:
		if (read_number(r, at, 0, 0x7fffffff, &n))
			return -1;
	}
	v->n = (int32_t)n;
	return 0;
}

static int read_cond(struct reader *r)
{
	struct gear_cond c = { 0 };
	const struct gear_key_info *k = NULL;
	int i = 2, op;
	long v;

	for (int key = 0; key < GEAR_KEYS; ++key)
		if (!strcmp(gear_key_info(key)->name, word(r, 1)))
			c.key = (uint8_t)key, k = gear_key_info(key);
	if (!k)
		return fail(r, "unknown condition");
	if (c.key == GEAR_K_WORN || c.key == GEAR_K_MODE) {
		int arg = c.key == GEAR_K_MODE ?
				  gear_mode_find(r->p, name(r, i)) :
				  word_index(SLOTS, word(r, i));

		if (arg < 0)
			return fail(r, "%s: unknown name", k->name);
		c.arg = (uint16_t)arg;
		++i;
	} else if (gear_key_of_buff(c.key)) {
		if (read_number(r, i++, 0, 0xffff, &v))
			return -1;
		c.arg = (uint16_t)v;
	}
	op = word_index(OPS, word(r, i++));
	if (op < 0)
		return fail(r, "expected is, not, under or over");
	c.op = (uint8_t)op;
	while (i < r->n) {
		if (c.count == GEAR_VALUES)
			return fail(r, "too many values");
		if (read_value(r, &c, &c.value[c.count], &i))
			return -1;
		++c.count;
	}
	if (gear_rule_cond_add(r->p, r->rule, &c) < 0)
		return fail(r, "%s does not work like this, or too many ifs",
			    k->name);
	return 0;
}

/* The rule being read is over: it must have had its "when". */
static int close_rule(struct reader *r)
{
	if (r->rule >= 0 && !r->p->rule[r->rule].when)
		return fail(r, "the rule above has no \"when\"");
	r->rule = -1;
	r->set = -1;
	return 0;
}

static int read_line(struct reader *r)
{
	const char *w = word(r, 0);
	int slot = word_index(SLOTS, w);
	long v;

	if (!r->seen) {
		if (strcmp(w, "gear"))
			return fail(r, "not a gear rules file");
		if (read_number(r, 1, 1, 0x7fffffff, &v))
			return -1;
		if (v > VERSION)
			return fail(r, "made by a newer version");
		r->seen = 1;
		return 0;
	}
	if (r->set >= 0 && slot >= 0)
		return read_piece(r, slot);
	if (r->rule >= 0 && !strcmp(w, "when"))
		return read_when(r);
	if (r->rule >= 0 && !strcmp(w, "if"))
		return read_cond(r);
	if (close_rule(r))
		return -1;
	if (!strcmp(w, "on")) {
		r->p->on = !strcmp(word(r, 1), "yes");
		if (r->n != 2 || (!r->p->on && strcmp(word(r, 1), "no")))
			return fail(r, "on is yes or no");
		return 0;
	}
	if (!strcmp(w, "mode"))
		return read_mode(r);
	if (!strcmp(w, "set")) {
		r->set = r->n == 2 ? gear_set_add(r->p, name(r, 1)) : -1;
		if (r->set < 0)
			return fail(r,
				    "bad or repeated name, or too many sets");
		return 0;
	}
	if (!strcmp(w, "rule"))
		return read_rule(r);
	return fail(r, "unknown or misplaced word");
}

static int read_all(struct reader *r, const char *text, size_t n)
{
	const char *end = text + n;

	/* some Windows editors put this first */
	if (n >= 3 && !memcmp(text, "\xef\xbb\xbf", 3))
		text += 3;
	while (text < end) {
		const char *nl = memchr(text, '\n', (size_t)(end - text));
		size_t len = (size_t)((nl ? nl : end) - text);
		char line[LINE];

		++r->line;
		if (len >= sizeof(line) || memchr(text, 0, len))
			return fail(r, "the line is too long, or not text");
		memcpy(line, text, len);
		line[len] = 0;
		line[strcspn(line, "\r")] = 0;
		if (split(r, line) || (r->n && read_line(r)))
			return -1;
		text = nl ? nl + 1 : end;
	}
	if (!r->seen)
		return fail(r, "not a gear rules file");
	return close_rule(r);
}

int gear_parse(struct gear_profile *p, const char *text, size_t n,
	       struct gear_error *err)
{
	struct reader r = { .p = p, .err = err, .set = -1, .rule = -1 };

	memset(err, 0, sizeof(*err));
	gear_init(p);
	if (!read_all(&r, text, n))
		return 0;
	gear_init(p);
	p->on = 0;
	p->broken = 1;
	return -1;
}

/* --- files --------------------------------------------------------------- */

int gear_path(char *out, size_t n, const char *data_dir, const char *name,
	      uint32_t id, int job)
{
	const struct gear_key_info *jobs = gear_key_info(GEAR_K_SUB_JOB);
	size_t len = strlen(data_dir);
	const char *slash = "/";
	int got;

	if (job < 1 || job > 22)
		return -1;
	if (len && strchr("/\\", data_dir[len - 1]))
		slash = "";
	got = snprintf(out, n, "%s%sgear/%s_%u/%s.txt", data_dir, slash, name,
		       id, jobs->words[job - jobs->first]);
	return got > 0 && (size_t)got < n ? 0 : -1;
}

enum gear_load gear_load(struct gear_profile *p, const char *path,
			 struct gear_error *err)
{
	unsigned char *text;
	PlatStat st;
	size_t n = 0;
	int bad;

	memset(err, 0, sizeof(*err));
	gear_init(p);
	if (!plat_stat(path, &st) && (plat_error() == PLAT_NOT_FOUND ||
				      plat_error() == PLAT_PATH_NOT_FOUND))
		return GEAR_NO_FILE;
	text = plat_read_file(path, &n);
	if (!text) {
		p->on = 0;
		p->broken = 1;
		snprintf(err->what, sizeof(err->what), "cannot read the file");
		return GEAR_BAD_FILE;
	}
	bad = gear_parse(p, (const char *)text, n, err);
	free(text);
	return bad ? GEAR_BAD_FILE : GEAR_LOADED;
}

/* The file's folder and the one above it. One that exists is fine. */
static void make_folders(const char *path)
{
	char dir[1200];
	char *file, *folder;

	snprintf(dir, sizeof(dir), "%s", path);
	file = strrchr(dir, '/');
	if (!file)
		return;
	*file = 0;
	folder = strrchr(dir, '/');
	if (folder) {
		*folder = 0;
		plat_mkdir(dir);
		*folder = '/';
	}
	plat_mkdir(dir);
}

int gear_save(const struct gear_profile *p, const char *path)
{
	char tmp[1210];
	char *text;
	PlatFile *f;
	int64_t n;
	int ok;

	if (p->broken ||
	    snprintf(tmp, sizeof(tmp), "%s.tmp", path) >= (int)sizeof(tmp))
		return -1;
	text = gear_format(p);
	if (!text)
		return -1;
	n = (int64_t)strlen(text);
	make_folders(path);
	f = plat_file_open(tmp, PLAT_WRITE | PLAT_CREATE | PLAT_TRUNCATE);
	ok = f && plat_file_write(f, text, (uint32_t)n) == n &&
	     plat_file_flush(f);
	if (f)
		plat_file_close(f);
	free(text);
	if (ok)
		ok = plat_rename(tmp, path);
	if (!ok)
		plat_unlink(tmp);
	return ok ? 0 : -1;
}
