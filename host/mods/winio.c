/*
 * The game's windows as rows and words. See winio.h.
 *
 * A window (2026-12-03 draw 0x10118d50) has its layout at +4, its handler
 * at +0xc, a list of parts at +0x14, its rectangle at words +0x3a to +0x40,
 * its cursor at word +0x4c, how many rows at word +0x58, its scroll bar at
 * +0x88 and how far its parts are moved down at word +0xb8. Its state at
 * +0x10 is 0xe while it closes. The menu manager keeps the window with the
 * keys at +0x54.
 *
 * A part is word 0: 1 for a row. A row has its kind at +0x10 (5 is greyed),
 * the part of the window's edge it is at +0x18, its place at words +0x2a
 * and +0x2c, its size at +0x2e and +0x30, its number at word +0x3a, a byte
 * at +0x3c that is 0 while it is not drawn, its help line at +0x40 and the
 * one in place of that at +0x4c.
 *
 * The handler's input is at vtable +0x18 and takes (event, row): 5
 * confirms.
 *
 * The words are sprites of the sheet "font    fontshp ", in glyph order:
 * ASCII less 0x20, then Shift-JIS as FFXI_MODS_GLYPH_CHAR gives it. A sheet
 * as the finder returns it has its sprites at +0 and how many at word
 * +0x1c. Other sheets hold pictures of words, which winlabels.inc types out.
 *
 * The scroll bar has the rows shown at +0xc, all of them at +0x10 and the
 * first shown at +0x14.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <SDL3/SDL.h>

#include "build.h"
#include "gthread.h"
#include "gwin.h"
#include "mods.h"
#include "winio.h"
#include "../svc/game.h"
#include "../svc/gameui.h"
#include "../svc/res.h"
#include "../svc/xi.h"

#if defined(FFXI_MODS_MENU_MGR) && defined(FFXI_WRAP_SPRITE_DRAW) && \
	defined(FFXI_WRAP_SPRITE_DRAW_SIZED) && FFXI_MODERN
#define WINDOWS 1
#endif

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

#if defined(WINDOWS)
enum {
	MGR_FOCUS = 0x54,
	WIN_LAYOUT = 0x4,
	WIN_HANDLER = 0xc,
	WIN_STATE = 0x10,
	WIN_PARTS = 0x14,
	WIN_X = 0x3a,
	WIN_Y = 0x3c,
	WIN_RIGHT = 0x3e,
	WIN_BOTTOM = 0x40,
	WIN_CURSOR = 0x4c,
	WIN_NROWS = 0x58,
	WIN_SCROLL = 0x88,
	WIN_DOWN = 0xb8,
	STATE_CLOSING = 0xe,
	LAYOUT_NAME = 0x46 + 8,
	LINK_ITEM = 0x10,
	PART_KIND = 0x10,
	PART_X = 0x2a,
	PART_Y = 0x2c,
	PART_W = 0x2e,
	PART_H = 0x30,
	PART_ROW = 0x3a,
	PART_ON = 0x3c,
	PART_HELP = 0x40,
	PART_HELP2 = 0x4c,
	TYPE_ROW = 1,
	KIND_GREY = 5,
	KIND_EDGE = 0xb,
	BAR_SHOWN = 0xc,
	BAR_TOTAL = 0x10,
	EV_CONFIRM = 5,
	EV_CANCEL = 6,
	EV_HOVER = 9, /* the mouse came to a row */
	VT_INPUT = 0x18,
	/* in the help line's handler: 0 for none, which text, the texts */
	HELP_SHOWN = 0x20 + 0x48,
	HELP_SLOT = 0x20 + 0x70,
	HELP_TEXTS = 0x20 + 0x74,
	HELP_CAP = 0xcb,
	HELP_SLOTS = 4,
	/*
	 * The Help Desk's pages (faqmain, input 0x1021b950) are links in a
	 * text, not window rows. The handler has the picked link, -1 for
	 * Return, whether it is hidden, the links on screen, and their boxes.
	 */
	LINK_AT = 0x14, /* s16 */
	LINK_HIDDEN = 0x4a, /* u8 */
	LINK_BOX = 0x6e, /* s16 x, y, then w and h at +8 */
	LINK_BOX_0 = 0x22e,
	LINK_BOX_RETURN = 0x24a,
	LINK_BOX_SIZE = 14,
	LINK_COUNT = 0x258, /* u16 */
	LINK_IDS = 0x25a, /* s16 each */
	LINKS_MAX = 31,
	LINK_ROW = 2, /* link -1 is row 1 */
	SHEET_SPRITES = 0,
	SHEET_COUNT = 0x1c,
	NAME_LEN = 8,
	MAX_PARTS = 256,
	MAX_GLYPHS = 0x2200,
	/* how far apart two glyphs of one line may be */
	LINE_GAP = 14,
	/* frames a window must be up before the card shows it */
	SETTLE = 3,
	/* the same for a window that has drawn no words yet */
	SETTLE_BARE = 45,
	IN_WORLD = 2, /* xi_game_login_status */
	GONE = 3,
};

struct glyph {
	uint32_t sprite;
	uint16_t code; /* the glyph, or the picture's index in its sheet */
	int8_t sheet; /* -1 for a glyph */
};

/* The sheets with pictures of words. */
enum { S_WINDOWPS, S_KEYTOPS, S_FRAMES, S_NSHEETS };
static const char *const SHEET[S_NSHEETS] = {
	[S_WINDOWPS] = "menu    windowps",
	[S_KEYTOPS] = "menu    keytops3",
	[S_FRAMES] = "menu    framesus",
};

static const struct label {
	int sheet, index;
	const char *text;
} LABELS[] = {
#include "winlabels.inc"
};

/* One window as it is being drawn, and as it was drawn last. */
struct slot {
	struct winio_win now, last;
	int age, gone;
	int nsprites; /* glyphs and pictures seen in this draw */
	uint32_t logged;
};

static struct slot g_slot[WINIO_WINS];
static struct winio_win g_out[WINIO_WINS];
static struct glyph g_glyph[MAX_GLYPHS];
static int g_nglyph;
static int g_up, g_log = -1;
static struct slot *g_draw; /* the slot the muted window writes */

/*
 * Drawn over the world all the time, or by a card that has its own rule
 * for them. They are the game's when that card is off.
 */
static const char *const KEEP[] = {
	"logwindo", "logwin2",	"spoolmsg", "splmsg2",	"partywin", "raid1",
	"raid2",    "targetwi", "gaugewin", "buff",	"netstat",  "netmeter",
	"compass",  "compassd", "compassf", "eventtim", "casttime", "holdtime",
	"cnttime",  "inline",	"mapframe", "map0",	"dmgnum",   "msgline",
	"netwait",  "cnqframe", "mapv2",    "mapv3",
};

static int kept(const char *name)
{
	for (unsigned int i = 0; i < ARRAY_SIZE(KEEP); ++i)
		if (!strcmp(name, KEEP[i]))
			return 1;
	return 0;
}

static int s16(uint32_t a)
{
	return (int16_t)rd16(a);
}

static int by_sprite(const void *a, const void *b)
{
	uint32_t x = ((const struct glyph *)a)->sprite;
	uint32_t y = ((const struct glyph *)b)->sprite;

	return x < y ? -1 : x > y;
}

static uint32_t sheet_sprites(const char *name, uint32_t *held, int *n)
{
	uint32_t sheet, sprites;

	if (!*held)
		*held = gheap_strdup(name);
	sheet = guest_thiscall(FFXI_MODERN_SHEET_FIND, FFXI_MODERN_SHEETS, 1,
			       held);
	sprites = sheet ? rd32(sheet + SHEET_SPRITES) : 0;
	*n = sprites ? rd16(sheet + SHEET_COUNT) : 0;
	return sprites;
}

static void add_sheet(uint32_t sprites, int n, int sheet)
{
	for (int i = 0; i < n && g_nglyph < MAX_GLYPHS; ++i) {
		uint32_t s = rd32(sprites + 4u * (uint32_t)i);

		if (s)
			g_glyph[g_nglyph++] =
				(struct glyph){ s, (uint16_t)i, (int8_t)sheet };
	}
}

/* The sheets stay until the game loads its interface again. */
static void read_font(void)
{
	static uint32_t held[S_NSHEETS + 1], seen[S_NSHEETS + 1];
	uint32_t sprites[S_NSHEETS + 1];
	int n[S_NSHEETS + 1], same = 1;

	for (int i = 0; i <= S_NSHEETS; ++i) {
		sprites[i] = sheet_sprites(i < S_NSHEETS ? SHEET[i] :
							   "font    fontshp ",
					   &held[i], &n[i]);
		same &= sprites[i] == seen[i];
		seen[i] = sprites[i];
	}
	if (same)
		return;
	g_nglyph = 0;
	for (int i = 0; i <= S_NSHEETS; ++i)
		add_sheet(sprites[i], n[i], i < S_NSHEETS ? i : -1);
	qsort(g_glyph, (size_t)g_nglyph, sizeof(g_glyph[0]), by_sprite);
	if (g_log > 0)
		fprintf(stderr, "[windows] %d glyphs and pictures\n", g_nglyph);
}

static const struct glyph *glyph_of(uint32_t sprite)
{
	struct glyph key = { sprite, 0, 0 };

	return bsearch(&key, g_glyph, (size_t)g_nglyph, sizeof(key), by_sprite);
}

/* What a picture says. With the log on, an unknown one gives its place. */
static const char *label_of(const struct glyph *g)
{
	static char where[32];

	for (unsigned int i = 0; i < ARRAY_SIZE(LABELS); ++i)
		if (LABELS[i].sheet == g->sheet && LABELS[i].index == g->code)
			return LABELS[i].text;
	if (g_log < 2)
		return "";
	snprintf(where, sizeof(where), "<%d:%d>", g->sheet, g->code);
	return where;
}

static void glyph_utf8(int code, char *out, size_t cap)
{
	char raw[3] = "";

	out[0] = 0;
	if (code < 0x60) {
		raw[0] = (char)(code + 0x20);
	} else {
#if defined(FFXI_MODS_GLYPH_CHAR)
		static uint32_t pair;
		uint32_t args[2];

		if (!pair)
			pair = gheap_alloc(4, 0);
		if (!pair)
			return;
		args[0] = (uint32_t)code;
		args[1] = pair;
		guest_call(FFXI_MODS_GLYPH_CHAR, 2, args);
		raw[0] = (char)rd8(pair);
		raw[1] = (char)rd8(pair + 1);
#endif
	}
	res_utf8(raw, (size_t)-1, out, cap, 0);
}

static struct slot *slot_of(uint32_t win, int make)
{
	struct slot *spare = NULL;

	for (int i = 0; i < WINIO_WINS; ++i) {
		if (g_slot[i].now.win == win)
			return &g_slot[i];
		if (!g_slot[i].now.win && !spare)
			spare = &g_slot[i];
	}
	if (!make || !spare)
		return NULL;
	memset(spare, 0, sizeof(*spare));
	spare->now.win = win;
	return spare;
}

/* What the window drew last time is whole once it draws again. */
static void begin(uint32_t win)
{
	struct slot *s = slot_of(win, 0);

	g_draw = s;
	if (!s)
		return;
	s->last = s->now;
	s->now.ntexts = 0;
	s->now.title[0] = 0;
	s->nsprites = 0;
	s->gone = 0;
	if (s->age < SETTLE_BARE)
		++s->age;
}

static struct winio_text *new_text(struct winio_win *w, int x, int y,
				   uint32_t colour)
{
	struct winio_text *t;

	if (w->ntexts == WINIO_TEXTS)
		return NULL;
	t = &w->text[w->ntexts++];
	memset(t, 0, sizeof(*t));
	t->x = x;
	t->y = y;
	t->colour = colour;
	return t;
}

static void sprite_seen(uint32_t win, uint32_t sprite, int x, int y,
			uint32_t colour)
{
	const struct glyph *g;
	struct winio_text *t;
	struct winio_win *w;
	char c[8];
	size_t n, k;

	if (!sprite) {
		begin(win);
		return;
	}
	if (!g_draw || g_draw->now.win != win)
		return;
	if (!(colour >> 24))
		return;
	w = &g_draw->now;
	++g_draw->nsprites;
	g = glyph_of(sprite);
	if (!g)
		return;
	if (g->sheet >= 0) {
		const char *l = label_of(g);

		/* a frame's caption is part of its picture */
		if (g->sheet == S_FRAMES && l[0] && x == w->x && y == w->y) {
			snprintf(w->title, sizeof(w->title), "%s", l);
			return;
		}

		t = l[0] ? new_text(w, x, y, colour) : NULL;
		if (t) {
			snprintf(t->s, sizeof(t->s), "%s", l);
			t->picture = 1;
		}
		return;
	}
	glyph_utf8(g->code, c, sizeof(c));
	if (!c[0])
		return;
	t = w->ntexts ? &w->text[w->ntexts - 1] : NULL;
	n = t ? strlen(t->s) : 0;
	k = strlen(c);
	/* numbers are drawn from the right */
	if (t && !t->picture && t->y == y && t->colour == colour && x < t->x &&
	    x + LINE_GAP >= t->x && n + k + 1 < sizeof(t->s)) {
		memmove(t->s + k, t->s, n + 1);
		memcpy(t->s, c, k);
		t->w += t->x - x;
		t->x = x;
		return;
	}
	if (!t || t->picture || t->y != y || t->colour != colour ||
	    x < t->x + t->w || x > t->x + t->w + LINE_GAP) {
		if (c[0] == ' ')
			return;
		t = new_text(w, x, y, colour);
		if (!t)
			return;
	} else if (g_log > 1) {
		fprintf(stderr, "[windows] glyph %s %d after\n", c,
			x - t->x - t->w);
	}
	n = strlen(t->s);
	if (n + k + 1 < sizeof(t->s))
		memcpy(t->s + n, c, k + 1);
	t->w = x - t->x;
}

/* A line in the chat's font. */
static void line_seen(uint32_t win, int x, int y, uint32_t text, int n,
		      uint32_t colour)
{
	char raw[WINIO_TEXT] = "", s[WINIO_TEXT];
	struct winio_text *p, *t;
	size_t len;

	if (!g_draw || g_draw->now.win != win || !(colour >> 24))
		return;
	for (int i = 0; i + 1 < WINIO_TEXT && (!n || i < n); ++i) {
		if (!xi_mapped(text + (uint32_t)i, 1))
			break;
		raw[i] = (char)rd8(text + (uint32_t)i);
		raw[i + 1] = 0;
		if (!raw[i])
			break;
	}
	res_utf8(raw, (size_t)-1, s, sizeof(s), 0);
	if (!s[strspn(s, " ")])
		return;
	++g_draw->nsprites;
	/* its shadow comes first, one pixel off */
	p = g_draw->now.ntexts ? &g_draw->now.text[g_draw->now.ntexts - 1] :
				 NULL;
	if (p && !strcmp(p->s, s) && abs(p->x - x) < 3 && abs(p->y - y) < 3)
		--g_draw->now.ntexts;
	/* a sentence can come word by word, each with its space */
	len = p ? strlen(p->s) : 0;
	if (len && p->picture && p->y == y && p->x < x && p->colour == colour &&
	    p->s[len - 1] == ' ') {
		snprintf(p->s + len, sizeof(p->s) - len, "%s", s);
		return;
	}
	t = new_text(&g_draw->now, x, y, colour);
	if (!t)
		return;
	snprintf(t->s, sizeof(t->s), "%s", s);
	t->picture = 1;
}

static void help_line(uint32_t part, char *out, size_t cap)
{
	uint32_t p = rd32(part + PART_HELP2);
	char raw[WINIO_HELP];
	unsigned int i = 0;

	if (!p || !xi_mapped(p, 1) || !rd8(p))
		p = rd32(part + PART_HELP);
	out[0] = 0;
	if (!p)
		return;
	while (i + 1 < sizeof(raw) && xi_mapped(p + i, 1) && rd8(p + i))
		raw[i] = (char)rd8(p + i), ++i;
	raw[i] = 0;
	res_utf8(raw, (size_t)-1, out, cap, 0);
}

static int is_links(const struct winio_win *w)
{
	return !strcmp(w->name, "faqmain");
}

static void read_links(struct winio_win *w)
{
	uint32_t h = rd32(w->win + WIN_HANDLER);
	int n = h ? rd16(h + LINK_COUNT) : 0;

	w->nrows = 0;
	w->shown = 0;
	w->total = 0;
	for (int i = 0; i < n && i < LINKS_MAX; ++i) {
		int id = s16(h + LINK_IDS + (uint32_t)i * 2);
		struct winio_row *r = &w->row[w->nrows];
		uint32_t box = h + LINK_BOX + (uint32_t)id * LINK_BOX_SIZE;

		if (id < -1 || id > LINKS_MAX || w->nrows == WINIO_ROWS)
			continue;
		if (id < 1)
			box = h + (id ? LINK_BOX_RETURN : LINK_BOX_0);
		memset(r, 0, sizeof(*r));
		r->id = id + LINK_ROW;
		r->x = s16(box);
		r->y = s16(box + 2);
		r->w = s16(box + 8);
		r->h = s16(box + 10);
		if (r->w > 0 && r->h > 0)
			++w->nrows;
	}
	w->cursor = h && !rd8(h + LINK_HIDDEN) ? s16(h + LINK_AT) + LINK_ROW :
						 0;
}

/* A link's wrapped lines become one, as the card has one line per row. */
static void join_links(struct winio_win *w)
{
	int n = 0;

	for (int i = 0; i < w->ntexts; ++i) {
		struct winio_text *t = &w->text[i], *to = NULL;

		for (int r = 0; r < w->nrows && n; ++r) {
			const struct winio_row *b = &w->row[r];
			struct winio_text *up = &w->text[n - 1];

			if (up->y >= b->y && t->y > up->y && t->y < b->y + b->h)
				to = up;
		}
		if (to) {
			size_t at = strlen(to->s);

			snprintf(to->s + at, sizeof(to->s) - at, "%s", t->s);
		} else {
			w->text[n++] = *t;
		}
	}
	w->ntexts = n;
}

static void read_rows(struct winio_win *w)
{
	const uint32_t win = w->win;
	const int down = s16(win + WIN_DOWN);
	uint32_t link = rd32(win + WIN_PARTS), bar = rd32(win + WIN_SCROLL);

	w->x = s16(win + WIN_X);
	w->y = s16(win + WIN_Y);
	w->w = s16(win + WIN_RIGHT) - w->x;
	w->h = s16(win + WIN_BOTTOM) - w->y;
	w->cursor = s16(win + WIN_CURSOR);
	w->focus = rd32(FFXI_MODS_MENU_MGR + MGR_FOCUS) == win;
	w->nrows = 0;
	w->shown = bar ? (int)rd32(bar + BAR_SHOWN) : 0;
	w->total = bar ? (int)rd32(bar + BAR_TOTAL) : 0;
	for (int i = 0; link && i < MAX_PARTS; ++i, link = rd32(link)) {
		uint32_t p = rd32(link + LINK_ITEM);
		struct winio_row *r = &w->row[w->nrows];

		if (!p || rd16(p) != TYPE_ROW || w->nrows == WINIO_ROWS)
			continue;
		r->id = s16(p + PART_ROW);
		r->x = s16(p + PART_X);
		r->y = s16(p + PART_Y) + down;
		r->w = s16(p + PART_W);
		r->h = s16(p + PART_H);
		if (r->id < 1 || r->w <= 0 || r->h <= 0)
			continue;
		r->dim = rd32(p + PART_KIND) == KIND_GREY || !rd8(p + PART_ON);
		r->tab = rd32(p + PART_KIND) > KIND_EDGE;
		help_line(p, r->help, sizeof(r->help));
		++w->nrows;
	}
	if (is_links(w))
		read_links(w);
}

/* gameui asks this for each window no card has claimed. */
static int rest(const char *name, uint32_t win)
{
	uint32_t focus = rd32(FFXI_MODS_MENU_MGR + MGR_FOCUS);
	struct slot *s;

	if (!g_up || kept(name) || xi_game_login_status() != IN_WORLD ||
	    rd32(win + WIN_STATE) == STATE_CLOSING)
		return GAMEUI_PASS;
	s = slot_of(win, 0);
	if (!s && !focus)
		return GAMEUI_PASS;
	if (!s)
		s = slot_of(win, 1);
	if (!s)
		return GAMEUI_PASS;
	snprintf(s->now.name, sizeof(s->now.name), "%s", name);
	read_font();
	read_rows(&s->now);
	return GAMEUI_MUTE;
}

static uint32_t sum(const struct winio_win *w)
{
	uint32_t h = 2166136261u;

	for (int i = 0; i < w->ntexts; ++i)
		for (const char *c = w->text[i].s; *c; ++c)
			h = (h ^ (uint8_t)*c) * 16777619u;
	return h + (uint32_t)w->nrows;
}

static void log_win(struct slot *s)
{
	const struct winio_win *w = &s->last;
	uint32_t h = sum(w);

	if (g_log <= 0 || h == s->logged)
		return;
	s->logged = h;
	fprintf(stderr,
		"[windows] %s %d,%d %dx%d focus %d cursor %d of %d/%d, %d sprites\n",
		w->name, w->x, w->y, w->w, w->h, w->focus, w->cursor, w->shown,
		w->total, s->nsprites);
	for (int i = 0; i < w->nrows; ++i)
		fprintf(stderr, "[windows]  row %d %d,%d %dx%d%s%s \"%s\"\n",
			w->row[i].id, w->row[i].x, w->row[i].y, w->row[i].w,
			w->row[i].h, w->row[i].dim ? " dim" : "",
			w->row[i].tab ? " tab" : "", w->row[i].help);
	for (int i = 0; i < w->ntexts; ++i)
		fprintf(stderr, "[windows]  text %d,%d+%d %08x \"%s\"\n",
			w->text[i].x, w->text[i].y, w->text[i].w,
			w->text[i].colour, w->text[i].s);
}
#endif

void winio_on(int up)
{
#if defined(WINDOWS)
	const char *v = getenv("XI_MODS_WINLOG");

	if (g_log < 0)
		g_log = v ? atoi(v) : 0;
	g_up = up;
	memset(g_slot, 0, sizeof(g_slot));
	gameui_sprite_sink(up ? sprite_seen : NULL);
	gameui_line_sink(up ? line_seen : NULL);
	gameui_set_rest(up ? rest : NULL);
#else
	(void)up;
#endif
}

void winio_help(char *out, size_t cap)
{
	size_t n;

	out[0] = 0;
#if defined(WINDOWS) && defined(FFXI_MODERN_HELP_INST)
	uint32_t inst = rd32(FFXI_MODERN_HELP_INST);
	uint32_t slot = inst ? rd32(inst + HELP_SLOT) : HELP_SLOTS, text;
	char raw[HELP_CAP + 1];
	int i = 0;

	if (slot >= HELP_SLOTS || !rd32(inst + HELP_SHOWN))
		return;
	text = inst + HELP_TEXTS + slot * HELP_CAP;
	for (; i < HELP_CAP && rd8(text + (uint32_t)i); ++i)
		raw[i] = (char)rd8(text + (uint32_t)i);
	raw[i] = 0;
	res_utf8(raw, (size_t)-1, out, cap, 0);
#endif
	/* a long line ends in the gap it scrolls round with */
	for (n = strlen(out); n && out[n - 1] == ' '; --n)
		out[n - 1] = 0;
}

#if defined(WINDOWS)
/* The name of the window with the keys. */
static void focus_name(char name[NAME_LEN + 1])
{
	uint32_t win = rd32(FFXI_MODS_MENU_MGR + MGR_FOCUS);
	uint32_t layout = win ? rd32(win + WIN_LAYOUT) : 0;

	memset(name, 0, NAME_LEN + 1);
	for (int i = 0; layout && i < NAME_LEN; ++i) {
		char c = (char)rd8(layout + LAYOUT_NAME + (uint32_t)i);

		name[i] = c == ' ' ? 0 : c;
	}
}
#endif

int winio_alone(void)
{
#if defined(WINDOWS)
	char name[NAME_LEN + 1];

	if (!rd32(FFXI_MODS_MENU_MGR + MGR_FOCUS))
		return 1;
	focus_name(name);
	return kept(name);
#else
	return 0;
#endif
}

int winio_comment(void)
{
#if defined(WINDOWS)
	char name[NAME_LEN + 1];

	focus_name(name);
	return g_up && !strcmp(name, "comment");
#else
	return 0;
#endif
}

int winio_read(const struct winio_win **out)
{
	int n = 0;

	*out = NULL;
#if defined(WINDOWS)
	for (int i = 0; i < WINIO_WINS; ++i)
		if (g_slot[i].now.win && ++g_slot[i].gone > GONE)
			memset(&g_slot[i], 0, sizeof(g_slot[i]));
	for (int pass = 0; pass < 2; ++pass)
		for (int i = 0; i < WINIO_WINS; ++i) {
			struct slot *s = &g_slot[i];

			if (!s->now.win || s->now.focus == pass ||
			    s->age < (s->last.ntexts ? SETTLE : SETTLE_BARE))
				continue;
			log_win(s);
			g_out[n] = s->last;
			if (is_links(&g_out[n]))
				join_links(&g_out[n]);
			++n;
		}
	*out = g_out;
#endif
	return n;
}

#if defined(WINDOWS)
static void input(const struct winio_win *w, int event, int row)
{
	uint32_t args[2] = { (uint32_t)event, (uint32_t)row }, h;

	if (!slot_of(w->win, 0) || rd32(w->win + WIN_STATE) == STATE_CLOSING)
		return;
	h = rd32(w->win + WIN_HANDLER);
	if (h)
		guest_thiscall(rd32(rd32(h) + VT_INPUT), h, 2, args);
}
#endif

void winio_pick(const struct winio_win *w, int row)
{
#if defined(WINDOWS)
	uint32_t args[2] = { (uint32_t)row, 0 };

	if (!slot_of(w->win, 0))
		return;
	if (is_links(w)) {
		uint32_t h = rd32(w->win + WIN_HANDLER);

		if (!h)
			return;
		wr16(h + LINK_AT, (uint16_t)(row - LINK_ROW));
		wr8(h + LINK_HIDDEN, 0);
		input(w, EV_CONFIRM, 0);
		return;
	}
	/*
	 * Some windows read the row from the cursor, and lists from the last
	 * row the mouse was on, so both come first, as the mouse sends them.
	 */
	if (s16(w->win + WIN_CURSOR) != row) {
		guest_thiscall(FFXI_MODERN_WINDOW_CURSOR, w->win, 2, args);
		input(w, EV_HOVER, row);
	}
	input(w, EV_CONFIRM, row);
#else
	(void)w;
	(void)row;
#endif
}

/*
 * The key and not the handler's cancel, as some windows leave that to the
 * menu manager. The Set Bazaar window is one.
 */
void winio_cancel(const struct winio_win *w)
{
	if (!w->focus)
		return;
#if defined(WINDOWS)
	/* cancel only goes to its Return link, which confirm then takes */
	if (is_links(w) && slot_of(w->win, 0)) {
		uint32_t h = rd32(w->win + WIN_HANDLER);

		input(w, EV_CANCEL, 0);
		if (h && s16(h + LINK_AT) == -1 && !rd8(h + LINK_HIDDEN))
			input(w, EV_CONFIRM, 0);
		return;
	}
#endif
	mods_press_key(SDL_SCANCODE_ESCAPE);
}
