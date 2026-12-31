/*
 * The list of the player's other characters: name, jobs, HP, MP, TP, target
 * and status icons, and the zone of one that is elsewhere. An arrow marks
 * those that follow this one. Nothing shows with no other game.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "multibox.h"

#define SECTION "multibox"
#define JOBS "jobs.names_abbr"
#define LEFT 0.01f
#define TOP 0.45f

/* Sizes in units: pixels at 1080 lines, points on a phone. */
#define WIDTH 230
#define PAD 6
#define GAP 4
#define TEXT 14
#define SMALL 12
#define LINE 17
#define BAR 5
#define ICON 14
#define ICONS_ROW 15

#define TP_READY 1000
#define ICON_IDS 1024

#define WHITE 0xffffffffu
#define GREY 0xffb0b4bcu
#define GREEN 0xff7fe07fu
#define RED 0xfff06050u
#define GROUND 0xa0101010u
#define TROUGH 0xc0303030u
#define HP_BAR 0xffd86a6au
#define MP_BAR 0xff7fb0e8u

/* Window messages, as the mouse event has them. */
#define MSG_MOVE 0x200
#define MSG_LEFT_DOWN 0x201
#define MSG_LEFT_UP 0x202
#define DIK_LSHIFT 0x2a
#define DIK_RSHIFT 0x36

static struct {
	int shown;
	float x, y; /* 0 at the left (top) edge, 1 at the right (bottom) */
	float w, h; /* the screen, and the list as last drawn */
	float left, top, wide, tall;
	int dragging;
	float grab_x, grab_y;
	uint32_t icon[ICON_IDS];
	uint8_t tried[ICON_IDS];
} g_v;

/* The game hides its lists under some menus. So does this. */
static int up(void)
{
	return xi_game_login_status() == 2 &&
	       (!gameui_ready() || gameui_window_up("partywin"));
}

static uint32_t icon(uint32_t id)
{
	ResIcon ic;
	uint8_t *px;

	if (id >= ICON_IDS)
		return 0;
	if (g_v.tried[id])
		return g_v.icon[id];
	g_v.tried[id] = 1;
	if (!res_status_icon(id, &ic))
		return 0;
	px = res_icon_rgba(&ic);
	if (px)
		g_v.icon[id] = draw_image_new(px, ic.width, ic.height);
	free(px);
	res_icon_free(&ic);
	return g_v.icon[id];
}

static void text(float x, float y, float size, uint32_t argb, const char *s)
{
	draw_text(x + 1, y + 1, size, 0xc0000000u, s);
	draw_text(x, y, size, argb, s);
}

static void text_right(float x, float y, float size, uint32_t argb,
		       const char *s)
{
	text(x - draw_text_width(size, s), y, size, argb, s);
}

static const char *table(const char *name, uint32_t i, char *out, size_t cap)
{
	const char *s = res_string(name, i, RES_LANG_DEFAULT);

	out[0] = 0;
	if (s)
		res_utf8(s, (size_t)-1, out, cap, RES_UTF8_NO_ICONS);
	return out;
}

static void jobs(const struct peer *p, char *out, size_t cap)
{
	char main[16], sub[16];

	table(JOBS, p->job, main, sizeof(main));
	table(JOBS, p->sub, sub, sizeof(sub));
	if (p->sub)
		snprintf(out, cap, "%s%d/%s%d", main, p->job_level, sub,
			 p->sub_level);
	else
		snprintf(out, cap, "%s%d", main, p->job_level);
}

static void bar(float x, float y, float w, float h, uint32_t argb, int percent)
{
	float part = (float)(percent > 100 ? 100 : percent) / 100;

	draw_rect(x, y, x + w, y + h, TROUGH);
	draw_rect(x, y, x + w * part, y + h, argb);
}

static int elsewhere(const struct peer *p)
{
	return p->where != PEER_IN || p->zone != peers_self()->zone;
}

static int has_note(const struct peer *p)
{
	return elsewhere(p) || p->target_name[0];
}

/* What the last line says: the zone of one elsewhere, else the target. */
static void draw_note(const struct peer *p, float x, float y, float unit)
{
	char name[64], line[96];

	if (p->where != PEER_IN) {
		text(x, y, SMALL * unit, GREY, "Zoning");
	} else if (elsewhere(p)) {
		text(x, y, SMALL * unit, GREY,
		     table("zones.names", p->zone, name, sizeof(name)));
	} else if (p->target_name[0]) {
		res_utf8(p->target_name, (size_t)-1, name, sizeof(name),
			 RES_UTF8_NO_ICONS);
		snprintf(line, sizeof(line), "> %s %d%%", name, p->target_hpp);
		text(x, y, SMALL * unit, GREY, line);
	}
}

static void draw_icons(const struct peer *p, float x, float y, float unit)
{
	int fit = (WIDTH - 2 * PAD) / ICONS_ROW, n = 0;

	for (int i = 0; i < p->nbuffs && n < fit; ++i) {
		uint32_t img = icon(p->buffs[i]);
		float ix = x + (float)(n * ICONS_ROW) * unit;

		if (!img)
			continue;
		draw_image(img, ix, y, ix + ICON * unit, y + ICON * unit,
			   WHITE);
		n++;
	}
}

static float card_height(const struct peer *p)
{
	float h = 2 * PAD + 2 * LINE + BAR + 1;

	if (p->nbuffs)
		h += ICONS_ROW + 2;
	if (has_note(p))
		h += LINE - 2;
	return h;
}

static void draw_card(const struct peer *p, float x, float y, float unit)
{
	float in = x + PAD * unit, right = x + (WIDTH - PAD) * unit;
	float half = (WIDTH - 2 * PAD - GAP) * unit / 2;
	float mp = in + half + GAP * unit;
	int dead = p->status == 2 || p->status == 3;
	char s[64];

	draw_rect(x, y, x + WIDTH * unit, y + card_height(p) * unit, GROUND);
	y += PAD * unit;
	snprintf(s, sizeof(s), "%s%s",
		 multibox_follows_me(p->from) ? "\xe2\x86\x92 " : "", p->name);
	text(in, y, TEXT * unit, dead ? RED : WHITE, s);
	jobs(p, s, sizeof(s));
	text_right(right, y + unit, SMALL * unit, GREY, s);
	y += LINE * unit;
	snprintf(s, sizeof(s), "%u", p->hp);
	text(in, y, SMALL * unit, p->hpp <= 25 ? RED : WHITE, s);
	snprintf(s, sizeof(s), "%u", p->mp);
	text(mp, y, SMALL * unit, WHITE, s);
	snprintf(s, sizeof(s), "TP %u", p->tp);
	text_right(right, y, SMALL * unit, p->tp >= TP_READY ? GREEN : GREY, s);
	y += (LINE - 2) * unit;
	bar(in, y, half, BAR * unit, HP_BAR, p->hpp);
	bar(mp, y, half, BAR * unit, MP_BAR, p->mp_max ? p->mpp : 0);
	y += (BAR + 3) * unit;
	if (p->nbuffs) {
		draw_icons(p, in, y, unit);
		y += (ICONS_ROW + 2) * unit;
	}
	draw_note(p, in, y, unit);
}

static int listed(const struct peer *p)
{
	return p->where != PEER_OUT && p->name[0];
}

static void draw(uint32_t w, uint32_t h)
{
	float unit = fmaxf((float)h / 1080, draw_points(w)), tall = 0, y;
	int n = peers_count();

	g_v.tall = 0;
	if (!g_v.shown || !n || !up())
		return;
	for (int i = 0; i < n; ++i)
		if (listed(peers_at(i)))
			tall += (card_height(peers_at(i)) + GAP) * unit;
	g_v.w = (float)w;
	g_v.h = (float)h;
	g_v.wide = WIDTH * unit;
	g_v.tall = tall;
	g_v.left = fmaxf(g_v.w - g_v.wide, 0) * g_v.x;
	g_v.top = fminf(g_v.h * g_v.y, fmaxf(g_v.h - tall, 0));
	y = g_v.top;
	for (int i = 0; i < n; ++i) {
		const struct peer *p = peers_at(i);

		if (!listed(p))
			continue;
		draw_card(p, g_v.left, y, unit);
		y += (card_height(p) + GAP) * unit;
	}
}

static float part(float v, float whole)
{
	return whole > 0 ? fminf(fmaxf(v / whole, 0), 1) : 0;
}

static void save(void)
{
	config_set_float(SECTION, "x", g_v.x);
	config_set_float(SECTION, "y", g_v.y);
}

/* Returns 1 to keep the event from the game. */
static int mouse(int msg, float x, float y, int blocked)
{
	int shift = xi_key_down(DIK_LSHIFT) || xi_key_down(DIK_RSHIFT);

	if (g_v.dragging) {
		if (msg == MSG_MOVE) {
			g_v.x = part(x - g_v.grab_x, g_v.w - g_v.wide);
			g_v.y = part(y - g_v.grab_y, g_v.h);
		} else if (msg == MSG_LEFT_UP) {
			g_v.dragging = 0;
			save();
		}
		return 1;
	}
	if (blocked || msg != MSG_LEFT_DOWN || !shift || x < g_v.left ||
	    x >= g_v.left + g_v.wide || y < g_v.top || y >= g_v.top + g_v.tall)
		return 0;
	g_v.dragging = 1;
	g_v.grab_x = x - g_v.left;
	g_v.grab_y = y - g_v.top;
	return 1;
}

static void raise_event(struct xi_event *e, int kind)
{
	(void)kind;
	if (!strcmp(e->name, "mouse") &&
	    mouse(e->msg, (float)e->x, (float)e->y, e->blocked))
		e->blocked = 1;
}

static int listens(const char *name)
{
	return !strcmp(name, "mouse");
}

static int active(void)
{
	return g_v.tall > 0 || g_v.dragging;
}

static const struct xi_events_client EVENTS = { raise_event, listens, active };

void view_show(float on)
{
	g_v.shown = on != 0;
}

void view_reset(void)
{
	g_v.x = LEFT;
	g_v.y = TOP;
	save();
}

void view_init(void)
{
	g_v.x = part(config_get_float(SECTION, "x", LEFT), 1);
	g_v.y = part(config_get_float(SECTION, "y", TOP), 1);
	gameui_watch("partywin");
	draw_add("multibox", DRAW_UNDER, draw);
	xi_events_add(&EVENTS);
}
