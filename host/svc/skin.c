/* The interface skin a mod sets (skin.h). */
#include "skin.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../runtime/runtime.h"
#include "../ui/vicons.h"
#include "undo.h"

#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))

/* A font with a table stb_truetype does not know must not stop the game. */
#define STBTT_assert(x) ((void)sizeof(x))
#define STBTT_STATIC
#define STB_TRUETYPE_IMPLEMENTATION
#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#endif
#include "stb_truetype.h"
#if defined(__clang__)
#pragma clang diagnostic pop
#endif

static const struct d3d8_skin *g_skin;

static void undo(void *s, void *unused)
{
	(void)unused;
	if (g_skin != s)
		return;
	g_skin = NULL;
	d3d8_set_skin(NULL);
}

int skin_set(const struct d3d8_skin *s)
{
	if (g_skin && g_skin != s)
		return -1;
	g_skin = s;
	d3d8_set_skin(s);
	undo_add(undo, (void *)s, NULL);
	return 0;
}

void skin_refresh(void)
{
	if (g_skin)
		d3d8_set_skin(g_skin);
}

uint8_t *skin_svg(const char *svg, int size)
{
	return vicons_rasterize(svg, size);
}

/* The launcher starts the game by a \\?\ path, which allows no '/'. */
#ifdef _WIN32
#define SLASH "\\"
#else
#define SLASH "/"
#endif

static char g_fonts_dir[1024];
static struct font {
	char file[64];
	uint8_t *data;
	stbtt_fontinfo info;
	float cap;
} g_fonts[8];
static int g_nfonts;

void skin_fonts_dir(const char *dir)
{
	snprintf(g_fonts_dir, sizeof(g_fonts_dir), "%s", dir);
}

static uint8_t *read_file(const char *path)
{
	FILE *f = fopen(path, "rb");
	uint8_t *data = NULL;
	long n;

	if (!f)
		return NULL;
	fseek(f, 0, SEEK_END);
	n = ftell(f);
	fseek(f, 0, SEEK_SET);
	if (n > 0)
		data = malloc((size_t)n);
	if (data && fread(data, 1, (size_t)n, f) != (size_t)n) {
		free(data);
		data = NULL;
	}
	fclose(f);
	return data;
}

int skin_font(const char *file)
{
	struct font *f = &g_fonts[g_nfonts];
	char path[1100];
	int y1 = 0;

	for (int i = 0; i < g_nfonts; ++i)
		if (!strcmp(g_fonts[i].file, file))
			return i;
	if (g_nfonts == (int)ARRAY_SIZE(g_fonts))
		return -1;
	snprintf(path, sizeof(path), "%s" SLASH "%s", g_fonts_dir, file);
	f->data = read_file(path);
	if (!f->data) {
		rt_log("[mods] no font %s\n", path);
		return -1;
	}
	if (!stbtt_InitFont(&f->info, f->data, 0) ||
	    !stbtt_GetCodepointBox(&f->info, 'H', NULL, NULL, NULL, &y1)) {
		free(f->data);
		f->data = NULL;
		return -1;
	}
	f->cap = (float)y1 * stbtt_ScaleForMappingEmToPixels(&f->info, 1);
	snprintf(f->file, sizeof(f->file), "%s", file);
	return g_nfonts++;
}

float skin_font_cap(int font)
{
	return g_fonts[font].cap;
}

int skin_glyph(int font, float em, int ch, float shift, struct skin_glyph *g)
{
	const stbtt_fontinfo *f = &g_fonts[font].info;
	const float k = stbtt_ScaleForMappingEmToPixels(f, em);
	const int id = stbtt_FindGlyphIndex(f, ch);
	int advance, x0, y0, x1, y1;

	memset(g, 0, sizeof(*g));
	if (!id)
		return 0;
	stbtt_GetGlyphHMetrics(f, id, &advance, NULL);
	g->advance = (float)advance * k;
	stbtt_GetGlyphBitmapBoxSubpixel(f, id, k, k, shift, 0, &x0, &y0, &x1,
					&y1);
	if (x1 <= x0 || y1 <= y0)
		return 1;
	g->w = x1 - x0;
	g->h = y1 - y0;
	g->left = x0;
	g->top = y0;
	g->cover = calloc((size_t)g->w, (size_t)g->h);
	if (!g->cover)
		return 0;
	stbtt_MakeGlyphBitmapSubpixel(f, g->cover, g->w, g->h, g->w, k, k,
				      shift, 0, id);
	return 1;
}
