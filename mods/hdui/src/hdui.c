/*
 * HD interface: the game's own windows with sharp art. The renderer asks for
 * each sheet's art once (skin.h), and shows every quad drawn with one. The
 * art is grey where the game tints it, so the player's window type and the
 * game's colours still work. Here the tints the design changes are swapped.
 */
#include "hdui.h"
#include "draw.h"
#include "xi_mod.h"

#define RGB 0xffffffu

/* The game's tints */
#define TINT_BUTTON 0x616180u
#define TINT_PICKED 0x613c20u
#define TINT_PLAIN 0x808080u
#define TINT_GROUND 0x414141u
#define ALPHA_GROUND 0x31u

/* Colours are doubled as they are drawn, so 0x80 is full. */
#define SHADOW 0x30010101u

static int g_square;

static void shade(struct d3d8_skin_quad *q, uint32_t top, uint32_t bottom)
{
	q->argb[0] = q->argb[1] = 0xff000000u | top;
	q->argb[2] = q->argb[3] = 0xff000000u | bottom;
}

/* A button's shadow is its own shape in black, set well below it. */
static void shadow(struct d3d8_skin_quad *q)
{
	float du = q->u[1] - q->u[0], dv = q->v[2] - q->v[0];
	float sx = du != 0 ? (q->x[1] - q->x[0]) / du : 0;
	float sy = dv != 0 ? (q->y[2] - q->y[0]) / dv : 0;

	for (int i = 0; i < 4; ++i) {
		q->x[i] -= 1.5f * sx;
		q->y[i] -= 1.2f * sy;
		q->argb[i] = SHADOW;
	}
}

static int button(struct d3d8_skin_quad *q)
{
	uint32_t tint = q->argb[0] & RGB;

	if (tint == 0x010101u)
		shadow(q);
	else if (tint == TINT_BUTTON)
		shade(q, 0x3b3c5e, 0x383969);
	else if (tint == TINT_PICKED)
		shade(q, 0x4d3118, 0x402610);
	return D3D8_SKIN_BLEND;
}

static int quad(int id, struct d3d8_skin_quad *q)
{
	int f;

	if (id != SHEET_BUTTON)
		button_end();
	if (id < SHEET_CHAT)
		text_end();
	switch (id) {
	case SHEET_CHAT:
	case SHEET_LABEL:
	case SHEET_TITLE:
	case SHEET_KEY:
		return text_quad(id, q);
	case SHEET_BUTTON:
		f = button_quad(q, g_square);
		return f ? f : button(q);
	case SHEET_GAUGE:
		return gauge_quad(q);
	case SHEET_SLOT:
		return slot_quad(q);
	case SHEET_LINE_H:
	case SHEET_LINE_V:
	case SHEET_LINE_BOX:
		return line_quad(id, q);
	case SHEET_BALLS:
	case SHEET_NET:
		return D3D8_SKIN_BLEND;
	case SHEET_RING:
		if ((q->argb[0] & RGB) == TINT_PLAIN)
			for (int i = 0; i < 4; ++i)
				q->argb[i] |= 0xc0c0c0;
		return 0;
	case SHEET_PANEL:
		if (q->argb[0] == (ALPHA_GROUND << 24 | TINT_GROUND))
			q->argb[0] = q->argb[1] = 0x3a000000u | TINT_GROUND;
		return 0;
	default:
		return 0;
	}
}

static uint8_t *texture(uint64_t hash, uint32_t w, uint32_t h, uint32_t format,
			const uint8_t *level0, uint32_t pitch, uint32_t *size,
			int *id)
{
	enum sheet s = art_sheet(hash);

	(void)h;
	if (s == SHEET_NONE)
		return NULL;
	*id = (int)s;
	return art_draw(s, w, format, level0, pitch, g_square, size);
}

static void flush(void)
{
	button_end();
	text_end();
	hold_send();
	text_forget();
}

static const struct d3d8_skin SKIN = { texture, quad, flush };

static void set_shape(float v)
{
	g_square = v != 0;
	skin_refresh();
}

static const struct config_row SHAPE = {
	.label = "Button shape",
	.section = "hdui",
	.key = "square",
	.nopt = 2,
	.opt = { "Round", "Square" },
	.val = { 0, 1 },
	.dflt = 0,
	.help = "The ends of the buttons.",
	.changed = set_shape,
};

int mod_hdui(void)
{
	g_square = config_get_int("hdui", "square", 0) != 0;
	config_row_add(&SHAPE);
	return skin_set(&SKIN);
}
