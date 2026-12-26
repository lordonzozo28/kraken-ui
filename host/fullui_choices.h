/* fullui_choices.h (fullui-choices): an NPC's event menu named from the zone's own dialog file.
 *
 * An event's choice window ("menu    query") is painted by the game from one dialog entry: its question, then 0x0B,
 * then its options, each after 0x07 ("Brave the wilds?\x07\x0bYes.\x07No.\x7f1\x00\x07", Southern San d'Oria 11125).
 * The window itself carries no caption (its handler's message pointer is not that entry: fu_choices found nothing in
 * 75 windows of Onzozo's logs), but the NPC's line just before it is an entry of the same file, and the menu entry follows
 * it within a few entries (11124 "Or would you rather stay within the city walls?" -> 11125). So:
 *
 *   fuc_talk_match  the talk line the text hook kept (codes gone, names and numbers in) against an entry: its literal
 *                   runs in order, a code's place any text
 *   fuc_parse       a menu entry -> its question and options; an option holding a code (a name, a number, a choice of
 *                   words the event fills: home points' zones, "[Op Credit/Op Credits]") is not known
 *   fuc_align       which options the window's rows show: the letters the game drew in each row (host/fullui_text.h's
 *                   reading, U+FFFD a letter it could not read) against the options, with or without the question as
 *                   the first row, at each scroll. Only one placement may fit, every row with letters must agree and
 *                   at least one must have three letters read; else nothing is named (never a guess: an event can hide
 *                   options, so the file's order alone is never trusted).
 *
 * Pure: no guest memory, no state. host/modern.c gives it the dialog file (res_dialog_entry), the talk line and the
 * rows; tests/fullui_choices_test.c gives it the real DAT and log lines. */
#ifndef FULLUI_CHOICES_H
#define FULLUI_CHOICES_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

enum { FUC_NOPT = 40, FUC_LEN = 120, FUC_WILD = 0x01 };

typedef struct FucMenu {
	int entry; /* its index in the dialog file */
	char title[240]; /* the question ("" none); unknown parts left out */
	int title_known; /* the question held no code */
	int nopt;
	char opt[FUC_NOPT][FUC_LEN];
	unsigned char known[FUC_NOPT];
} FucMenu;

/* the byte after the one at i, a code's argument bytes stepped over (they may be 0x00 or 0x07) */
static inline size_t fuc_step(const uint8_t *e, size_t n, size_t i)
{
	uint8_t c = e[i];
	if (c == 0x0a || c == 0x0c || c == 0x1e || c == 0x1f)
		return i + 2;
	if (c == 0x7f)
		return i + (i + 1 < n && e[i + 1] == 0x92 ? 3 : 2);
	return i + 1;
}

/* an entry's bytes as plain text: printable ASCII kept, 0x07 a space, a code (and its argument bytes) one FUC_WILD,
 * "[a/b]" (a word the event picks) one FUC_WILD, Shift-JIS one FUC_WILD; spaces collapsed. Stops at 0x00, or at
 * 0x0B when stop_choices. Returns how many codes it met. */
static inline int fuc_plain(const uint8_t *s, size_t n, char *out, size_t cap,
			    int stop_choices)
{
	size_t k = 0;
	int codes = 0;
#define FUC_PUT(ch)                                                    \
	do {                                                           \
		char c_ = (char)(ch);                                  \
		if (c_ == ' ' && (k == 0 || out[k - 1] == ' '))        \
			break;                                         \
		if (c_ == FUC_WILD && k > 0 && out[k - 1] == FUC_WILD) \
			break;                                         \
		if (k + 1 < cap)                                       \
			out[k++] = c_;                                 \
	} while (0)
	for (size_t i = 0; i < n; ++i) {
		uint8_t c = s[i];
		if (c == 0x00)
			break;
		if (c == 0x0b) {
			if (stop_choices)
				break;
			FUC_PUT(' ');
			continue;
		}
		if (c == 0x07) /* a new line */
		{
			FUC_PUT(' ');
			continue;
		}
		if (c == 0x1e ||
		    c == 0x1f) /* a colour: the code and its byte, nothing shown */
		{
			++i;
			continue;
		}
		if (c ==
		    0x7f) /* a prompt mark (0x7f 0x31: wait for a key), or 0x7f 0x92 0x00 before a "[a/b]" */
		{
			if (i + 1 < n && s[i + 1] == 0x92)
				i += 2;
			else
				++i;
			continue;
		}
		if (c == 0x08 ||
		    c == 0x09) /* the player's name, another name */
		{
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		if (c == 0x0a || c == 0x0c || c == 0x0d || c == 0x0e ||
		    c == 0x10 || c == 0x11 || c == 0x12 || c == 0x13 ||
		    c == 0x19 || c == 0x1a ||
		    c == 0x1c) { /* a number, a choice of words, ...: one argument byte */
			++i;
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		if (c == 0x01 || c == 0x02 || c == 0x03 || c == 0x04 ||
		    c == 0x05 ||
		    c == 0x06) { /* a name the event gives (an item, a key item, a zone ...): its bytes run to the next 0x80-padded end */
			size_t j = i + 1;
			/* (its form: kind byte(s), then a packed value ending in 0x80 0x80; at most 8 bytes) */
			while (j < n && j < i + 9 &&
			       !(s[j] == 0x80 && j + 1 < n && s[j + 1] == 0x80))
				++j;
			i = (j + 1 < n && j < i + 9) ? j + 1 : i + 1;
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		if (c == '[') { /* "[a/b/c]": a word the event picks */
			size_t j = i + 1;
			while (j < n && s[j] && s[j] != ']')
				++j;
			i = j;
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		if (c >=
		    0x80) { /* Shift-JIS: a full-width mark, its two bytes */
			if (c >= 0x81 && c <= 0x9f && i + 1 < n)
				++i;
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		if (c < 0x20) { /* another code: unknown */
			FUC_PUT(FUC_WILD);
			++codes;
			continue;
		}
		FUC_PUT(c);
	}
#undef FUC_PUT
	while (k > 0 && out[k - 1] == ' ')
		--k;
	size_t a = 0;
	while (a < k && out[a] == ' ')
		++a;
	memmove(out, out + a, k - a);
	out[k - a] = 0;
	return codes;
}

/* the talk line (as modern_fullui_text keeps it: "Name : words", codes gone, spaces single) against an entry's plain
 * text: each literal run in order, the first at the start and the last at the end unless a wildcard stands there.
 * Returns the letters matched (0: no match). */
static inline int fuc_talk_match(const char *plain, const char *talk)
{
	const char *sep = strstr(talk, " : ");
	if (sep && sep - talk < 40)
		talk = sep + 3;
	size_t tl = strlen(talk);
	const char *t = talk;
	const char *p = plain;
	int matched = 0, first = 1;
	while (*p) {
		int wild_before = 0;
		while (*p == FUC_WILD)
			wild_before = 1, ++p;
		if (!*p)
			return matched >= 8 ?
				       matched :
				       0; /* (a trailing wildcard: anything after) */
		const char *q = p;
		while (*q && *q != FUC_WILD)
			++q;
		size_t len = (size_t)(q - p);
		char run[256];
		if (len >= sizeof run)
			len = sizeof run - 1;
		memcpy(run, p, len), run[len] = 0;
		/* (a run's own edge spaces may meet a wildcard's text: trimmed for the search) */
		char *r = run;
		size_t rl = len;
		if (!first || wild_before)
			while (*r == ' ')
				++r, --rl;
		int last = !*q;
		if (!last)
			while (rl > 0 && r[rl - 1] == ' ')
				r[--rl] = 0;
		if (rl == 0) {
			p = q;
			first = 0;
			continue;
		}
		const char *at;
		if (first && !wild_before)
			at = strncmp(t, r, rl) ? NULL : t;
		else
			at = strstr(t, r);
		if (!at)
			return 0;
		if (last) {
			/* the last run ends the line: its last place */
			const char *again = at;
			while ((again = strstr(again + 1, r)) != NULL)
				at = again;
			if (at + rl != talk + tl)
				return 0;
		}
		matched += (int)rl;
		t = at + rl;
		p = q;
		first = 0;
	}
	return (t == talk + tl && matched >= 8) ? matched : 0;
}

/* a menu entry (it holds 0x0B) -> its question and options; 0 not a menu */
static inline int fuc_parse(const uint8_t *e, size_t n, int entry, FucMenu *m)
{
	memset(m, 0, sizeof *m);
	m->entry = entry;
	size_t b = 0;
	while (b < n && e[b] && e[b] != 0x0b)
		b = fuc_step(e, n, b);
	if (b >= n || e[b] != 0x0b)
		return 0;
	char tmp[512];
	m->title_known = fuc_plain(e, b, tmp, sizeof tmp, 1) == 0;
	/* (the question's unknown parts left out: "Teleport where? (\1)" -> "Teleport where?") */
	size_t k = 0;
	for (const char *s = tmp; *s && k + 1 < sizeof m->title; ++s)
		if (*s != FUC_WILD)
			m->title[k++] = *s;
	while (k > 0 && (m->title[k - 1] == ' ' || m->title[k - 1] == '(' ||
			 m->title[k - 1] == ')'))
		--k;
	m->title[k] = 0;
	size_t i = b + 1;
	while (i < n && e[i] && m->nopt < FUC_NOPT) {
		size_t j = i;
		while (j < n && e[j] && e[j] != 0x07 &&
		       !(e[j] == 0x7f && j + 1 < n && e[j + 1] == 0x31))
			j = fuc_step(e, n, j);
		if (j > n)
			j = n;
		int codes = fuc_plain(e + i, j - i, tmp, sizeof tmp, 0);
		snprintf(m->opt[m->nopt], FUC_LEN, "%s", tmp);
		m->known[m->nopt] = codes == 0 && tmp[0] != 0;
		++m->nopt;
		if (j >= n || !e[j] || e[j] == 0x7f)
			break;
		i = j + 1;
	}
	return m->nopt > 0;
}

/* a row's letters (U+FFFD a letter not read) against an expected text: 1 agree, 0 disagree; *read the letters read.
 * Case and spaces aside; the row may be cut short at its right edge (the window's width), never anything else. */
static inline int fuc_row_agrees(const char *drawn, const char *want,
				 int want_known, int *read)
{
	*read = 0;
	const char *d = drawn;
	const char *w = want;
	while (*d) {
		if (*d == ' ') {
			++d;
			continue;
		}
		while (*w == ' ')
			++w;
		if (!strncmp(d, "\xef\xbf\xbd",
			     3)) /* (strncmp: never past the row's end) */
		{
			d += 3;
			if (*w)
				++w;
			continue;
		}
		if (!*w)
			return 0;
		if (*w ==
		    FUC_WILD) /* (an unknown part of the option: letters drawn there agree with anything up to the next run) */
		{
			const char *nx = w + 1;
			while (*nx == ' ')
				++nx;
			if (!*nx)
				return want_known ? 0 : 1;
			while (*d && (*d | 0x20) != (*nx | 0x20))
				++d, ++*read;
			w = nx;
			continue;
		}
		char a = *d, c = *w;
		if (a >= 'A' && a <= 'Z')
			a = (char)(a + 32);
		if (c >= 'A' && c <= 'Z')
			c = (char)(c + 32);
		if (a != c)
			return 0;
		++*read, ++d, ++w;
	}
	return 1;
}

/* (r17n, home point warp: Onzozo's recording 2026-12-09) a row read through other text: the game draws the chat log
 * under a menu that overlaps it, and the letters read in that row interleave both ("JusOtitehne[rM sheatutriag" is
 * "Other settings" through "Justien[Mhaura] ..."). The card then dropped every other frame and the tap went to the
 * game's window. Loose agreement: the expected letters, in order, inside the letters read (4 of every 5, case and
 * punctuation aside: a glyph or two of the option itself is lost under the other text), and no more than 3 times as
 * many letters read as wanted. Used only when no placement fits strictly, and only with
 * another row agreeing strictly (fuc_align's strong count is from strict rows only). */
static inline int fuc_row_loose(const char *drawn, const char *want)
{
	char d[160], w[160];
	int nd = 0, nw = 0;
	for (const char *p = want; *p && nw < 159; ++p) {
		if (*p == FUC_WILD)
			return 0; /* (only fully known options) */
		char c = *p;
		if (c >= 'A' && c <= 'Z')
			c = (char)(c + 32);
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))
			w[nw++] = c;
	}
	for (const char *p = drawn; *p && nd < 159; ++p) {
		char c = *p;
		if (c >= 'A' && c <= 'Z')
			c = (char)(c + 32);
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9'))
			d[nd++] = c;
	}
	if (nw < 6 || nd > nw * 3)
		return 0;
	/* the longest run of the wanted letters, in order, inside the letters read (one DP row) */
	unsigned char row[160] = { 0 };
	for (int i = 0; i < nd; ++i) {
		unsigned char diag = 0;
		for (int j = 0; j < nw; ++j) {
			unsigned char up = row[j + 1];
			unsigned char left = row[j];
			row[j + 1] = (d[i] == w[j]) ?
					     (unsigned char)(diag + 1) :
					     (up > left ? up : left);
			diag = up;
		}
	}
	return row[nw] * 5 >=
	       nw * 4; /* (4 of every 5 wanted letters found, in order) */
}

static inline int fuc_align_pass(const FucMenu *m, const char (*rows)[160],
				 int n, int *first, int *title_row, int loose);
/* which options the rows show. rows[r]: the letters read in row r ("" none); n rows, top first. Tries the list as
 * options alone and as the question then options, at each scroll. *first: the option in row 0 (-1 the question),
 * *title_row: 1 when the question is row 0. 1 one placement fits; 0 none or more than one (ambiguous) */
/* (r17m review) strict only: the caller tries every candidate menu strictly first, and the loose pass (fuc_align) only
 * when no candidate fits strictly, so a loose read never picks another NPC's menu over one that agrees */
static inline int fuc_align_strict(const FucMenu *m, const char (*rows)[160],
				   int n, int *first, int *title_row)
{
	int f = 0, t = 0;
	if (fuc_align_pass(m, rows, n, &f, &t, 0) != 1)
		return 0;
	*first = f, *title_row = t;
	return 1;
}
static inline int fuc_align(const FucMenu *m, const char (*rows)[160], int n,
			    int *first, int *title_row)
{
	int f = 0, t = 0;
	int r = fuc_align_pass(m, rows, n, &f, &t, 0);
	if (r == 0 && f == 0 && t == 0)
		r = fuc_align_pass(m, rows, n, &f, &t, 1) == 1;
	else
		r = r == 1;
	if (r)
		*first = f, *title_row = t;
	return r;
}
/* one pass: 1 one placement fits (*first, *title_row set); 0 none; 2 more than one (*title_row set to -1) */
static inline int fuc_align_pass(const FucMenu *m, const char (*rows)[160],
				 int n, int *first, int *title_row, int loose)
{
	int fits = 0, best_first = 0, best_title = 0;
	for (int tr = 0; tr < 2; ++tr) {
		int len = m->nopt + tr;
		for (int s = 0; s < (tr ? 1 : len);
		     ++s) /* (the question scrolled off is the options alone: counted once) */
		{
			int ok = 1, strong = 0, nloose = 0;
			for (int r = 0; r < n && ok; ++r) {
				int li =
					s +
					r; /* (in the list: 0 the question when tr) */
				int has = rows[r][0] != 0;
				if (li >= len) {
					ok = !has; /* (past the list: an empty row) */
					continue;
				}
				if (!has)
					continue; /* (a row with nothing read: neither for nor against) */
				const char *want = tr && li == 0 ?
							   m->title :
							   m->opt[li - tr];
				int known = tr && li == 0 ? m->title_known :
							    m->known[li - tr];
				int read = 0;
				if (!fuc_row_agrees(rows[r], want, known,
						    &read)) {
					if (loose && known &&
					    fuc_row_loose(rows[r], want))
						++nloose;
					else
						ok = 0;
				} else if (read >= 3)
					++strong;
			}
			/* (r17m review) a loosely read row is named only beside two rows that agree strictly, and only one of
             * them per placement: the strict rule (3+ letters agreeing, never invented text) still anchors every name */
			if (ok && strong &&
			    (nloose == 0 || (nloose == 1 && strong >= 2))) {
				++fits;
				best_first = s - tr, best_title = tr;
			}
		}
	}
	if (fits > 1) {
		*first = 0, *title_row = -1;
		return 2;
	}
	if (fits != 1)
		return 0;
	*first = best_first, *title_row = best_title;
	return 1;
}

/* the dialog file's entry i (its bytes, decoded) and its length; NULL past the end */
typedef const uint8_t *(*FucEntryFn)(void *ctx, int i, size_t *len);

/* the menus a talk line leads to: every entry the line matches, then each menu entry within the next 4 (an event's
 * menu follows its question). Their indexes in out, each once, nearest first; how many. */
static inline int fuc_find(FucEntryFn get, void *ctx, int count,
			   const char *talk, int *out, int max)
{
	const char *sep = strstr(talk, " : ");
	const char *words = sep && sep - talk < 40 ? sep + 3 : talk;
	/* (a quick test before the whole match: the line's longest run of letters, 5 at least, must be in the entry) */
	char key[64] = "";
	for (const char *a = words; *a;) {
		const char *b = a;
		while ((*b >= 'a' && *b <= 'z') || (*b >= 'A' && *b <= 'Z') ||
		       *b == '\'')
			++b;
		if (b - a > (long)strlen(key) && b - a < (long)sizeof key)
			memcpy(key, a, (size_t)(b - a)), key[b - a] = 0;
		a = b == a ? a + 1 : b;
	}
	size_t kl = strlen(key);
	if (kl < 5)
		return 0;
	int k = 0;
	char plain[640];
	for (int i = 0; i < count && k < max; ++i) {
		size_t n = 0;
		const uint8_t *e = get(ctx, i, &n);
		if (!e || n < kl)
			continue;
		int has = 0;
		for (size_t o = 0; o + kl <= n && !has; ++o)
			has = e[o] == (uint8_t)key[0] &&
			      !memcmp(e + o, key, kl);
		if (!has)
			continue;
		fuc_plain(e, n, plain, sizeof plain, 1);
		if (!fuc_talk_match(plain, talk))
			continue;
		for (int j = i + 1; j <= i + 4 && j < count && k < max; ++j) {
			size_t m = 0;
			const uint8_t *f = get(ctx, j, &m);
			int menu = 0;
			for (size_t o = 0; f && o < m && f[o];
			     o = fuc_step(f, m, o))
				if (f[o] == 0x0b) {
					menu = 1;
					break;
				}
			if (!menu)
				continue;
			int seen = 0;
			for (int q = 0; q < k; ++q)
				seen |= out[q] == j;
			if (!seen)
				out[k++] = j;
		}
	}
	return k;
}

#endif
