/*
 * The addon host's overlay. It draws, over the game's frame:
 *
 *   - Dear ImGui, the exact build Ashita v4 wraps (1.92.3 WIP docking,
 *     a28cb615)
 *   - text objects (Ashita's font objects, Windower's texts)
 *   - primitives (Ashita's primitives, Windower's images) and textures
 *
 * Drawing goes through the graphics back end (gfx.h), so Metal and D3D12 both
 * get it with no back-end code.
 *
 * There is one ImGui context for every addon. Coordinates are the back buffer's
 * (the game's) pixels.
 *
 * Each frame, addons_frame (the Present hook) runs xi_gui_begin, the addons'
 * drawing events, then xi_gui_end. Then the overlay's "addons" layer
 * (svc/overlay.h), just before the frame goes out, draws text objects and
 * primitives in creation order, then ImGui's draw data.
 *
 * Texture ids, both ImTextureID and the ids Lua sees, are small 32-bit numbers.
 * Ashita addons pass a texture as `tonumber(ffi.cast('uint32_t', tex))`, so an
 * id must survive being cut to 32 bits.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>
#include <string>
#include <unordered_map>
#include <vector>

#include "imgui.h"
#include "imgui_internal.h"

extern "C" {
#include "../../runtime/portable/winapi/d3d8.h"
/* gfx.h, through the render queue on builds that have one (OpenGL). */
#include "../../runtime/portable/gfx/gfx_queue.h"
#include "host.h"
#include "d3d_ffi.h"
#include "../modern.h"
#include "../mods/mods.h"
#include "../svc/mods.h"
#include "../svc/overlay.h"
#include "modwin.h"
#include "plat.h"
#include "../fu_skins.h" /* (hot-strip) job pad skins: an option, off by default */
}
#include "cjk.h"

#include <SDL3/SDL.h>

#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"

/* --- assertions ----------------------------------------------------------- */

extern "C" void xi_imgui_assert(const char *expr, const char *file, int line)
{
	char key[512];
	snprintf(key, sizeof key, "imgui %s:%d", file, line);
	Addon *a = xi_current();
	xi_log_once(key, "ImGui assertion failed%s%s: %s (%s:%d)",
		    a ? " in " : "", a ? a->name : "", expr, file, line);
}

/* --- textures ------------------------------------------------------------- */

struct XiTex {
	uint32_t id;
	GfxTex *gpu;
	int w, h;
	Addon *owner; /* NULL: the host's (ImGui's atlas) */
};

static std::unordered_map<uint32_t, XiTex *> g_tex;
static uint32_t g_next_tex = 0x100;
static GfxTex *g_white;

static XiTex *tex_new(int w, int h, Addon *owner)
{
	XiTex *t = new XiTex();
	t->id = g_next_tex++;
	t->w = w, t->h = h;
	t->owner = owner;
	t->gpu = xi_headless ? NULL :
			       gfx_tex_create(GFX_TEX_2D, 21 /* A8R8G8B8 */,
					      (uint32_t)w, (uint32_t)h, 1,
					      GFX_USE_SAMPLE);
	g_tex[t->id] = t;
	return t;
}

static void tex_free(XiTex *t)
{
	g_tex.erase(t->id);
	if (t->gpu)
		gfx_tex_destroy(t->gpu);
	delete t;
}

static XiTex *tex_of(uint64_t id)
{
	auto it = g_tex.find((uint32_t)id);
	return it == g_tex.end() ? NULL : it->second;
}

/* RGBA bytes to the back end's A8R8G8B8 (B, G, R, A in memory). */
static void upload_rgba(XiTex *t, const uint8_t *rgba, int x, int y, int w,
			int h, int pitch)
{
	if (!t->gpu)
		return;
	std::vector<uint8_t> bgra((size_t)w * h * 4);
	for (int j = 0; j < h; ++j) {
		const uint8_t *s = rgba + (size_t)j * pitch;
		uint8_t *d = &bgra[(size_t)j * w * 4];
		for (int i = 0; i < w; ++i, s += 4, d += 4)
			d[0] = s[2], d[1] = s[1], d[2] = s[0], d[3] = s[3];
	}
	if (x == 0 && y == 0 && w == t->w && h == t->h)
		gfx_tex_upload(t->gpu, 0, 0, bgra.data(), (uint32_t)w * 4);
	else
		gfx_tex_upload_rect(t->gpu, 0, 0, (uint32_t)x, (uint32_t)y,
				    (uint32_t)w, (uint32_t)h, bgra.data(),
				    (uint32_t)w * 4);
}

/*
 * Load an image file (PNG, BMP, TGA, JPEG...) as a texture. Returns its id, or
 * 0.
 */
extern "C" uint32_t xi_gui_texture_file(const char *path, int *w, int *h)
{
	char host[1200];
	xi_host_path(path, host, sizeof host);
	int iw, ih, n;
	uint8_t *px = stbi_load(host, &iw, &ih, &n, 4);
	if (!px)
		return 0;
	XiTex *t = tex_new(iw, ih, xi_current());
	upload_rgba(t, px, 0, 0, iw, ih, iw * 4);
	stbi_image_free(px);
	if (w)
		*w = iw;
	if (h)
		*h = ih;
	return t->id;
}

/*
 * Load an image in memory (a file's bytes). When w and h are given, the bytes
 * are raw RGBA pixels (BGRA when bgra is set).
 */
extern "C" uint32_t xi_gui_texture_memory(const uint8_t *data, size_t n, int w,
					  int h, int bgra, int *ow, int *oh)
{
	if (w > 0 && h > 0) {
		if (n < (size_t)w * h * 4)
			return 0;
		std::vector<uint8_t> rgba(data, data + (size_t)w * h * 4);
		if (bgra)
			for (size_t i = 0; i < rgba.size(); i += 4)
				std::swap(rgba[i], rgba[i + 2]);
		XiTex *t = tex_new(w, h, xi_current());
		upload_rgba(t, rgba.data(), 0, 0, w, h, w * 4);
		if (ow)
			*ow = w;
		if (oh)
			*oh = h;
		return t->id;
	}
	int iw, ih, c;
	uint8_t *px = stbi_load_from_memory(data, (int)n, &iw, &ih, &c, 4);
	if (!px)
		return 0;
	XiTex *t = tex_new(iw, ih, xi_current());
	upload_rgba(t, px, 0, 0, iw, ih, iw * 4);
	stbi_image_free(px);
	if (ow)
		*ow = iw;
	if (oh)
		*oh = ih;
	return t->id;
}

/* The pictures bundled with the iOS app (assets/crystal: the band's tiles, its page dots, the panel's
 * backdrop) by name ("tile_ready"): the host's texture, made the first time, its id and size; 0 where
 * the app has none (every other build). Addons reach them as xi.panel.art(name), require('xi.crystal').
 * A job's skin (xi.panel.set_skin("WAR")): crystal/WAR/<name>.png first, else crystal/<name>.png. */
static std::unordered_map<std::string, XiTex *> g_art;
static std::vector<XiTex *>
	g_art_old; /* the last set's, let go at the next frame's start (xi_gui_begin) */
static char g_skin[16] = "crystal";
static int g_skin_gen = 0;
static void (*g_on_skin)(
	const char *set); /* ios_main.c: the pad's own pictures (pad_art_load) */
/* every picture id ever handed out, by its name: an addon that kept an id from before a set_skin (its
 * own cache) draws the current set's picture of that name, never a freed texture (ImGui's white) */
static std::unordered_map<uint32_t, std::string> g_art_name;

/* where a skin's pictures can be overridden without a new app: the phone's
 * ashita/addons/libs/xi_skins/<set>/<name>.png (a set: "crystal" or a job's three letters); NULL before
 * the addons' folders are known */
extern "C" const char *xi_gui_skin_dir(void)
{
	static char
		dir[1024]; /* made once (the pad's loader asks from its own thread too) */
	if (!dir[0]) {
		const char *root = xi_kind_root(XI_KIND_ASHITA);
		if (!root || !*root)
			return NULL;
		snprintf(dir, sizeof dir, "%saddons/libs/xi_skins/", root);
	}
	return dir;
}

extern "C" uint32_t xi_gui_art(const char *name, int *w, int *h)
{
	if (!name || !*name || strlen(name) > 40 ||
	    strspn(name, "abcdefghijklmnopqrstuvwxyz0123456789_") !=
		    strlen(name))
		return 0;
	auto it = g_art.find(name);
	XiTex *t = NULL;
	if (it != g_art.end())
		t = it->second;
	else {
		const char *base = SDL_GetBasePath();
		int iw, ih, n;
		uint8_t *px = NULL;
		const char *over = xi_gui_skin_dir();
		if (over) /* the addons folder's own copy first (xi_gui_skin_dir) */
			px = stbi_load((std::string(over) + g_skin + "/" +
					name + ".png")
					       .c_str(),
				       &iw, &ih, &n, 4);
		if (base && !px && strcmp(g_skin, "crystal") != 0)
			px = stbi_load((std::string(base) + "crystal/" +
					g_skin + "/" + name + ".png")
					       .c_str(),
				       &iw, &ih, &n, 4);
		if (base && !px)
			px = stbi_load(
				(std::string(base) + "crystal/" + name + ".png")
					.c_str(),
				&iw, &ih, &n, 4);
		if (px) {
			t = tex_new(iw, ih, NULL);
			upload_rgba(t, px, 0, 0, iw, ih, iw * 4);
			stbi_image_free(px);
			g_art_name[t->id] = name;
		}
		g_art[name] = t;
	}
	if (!t)
		return 0;
	if (w)
		*w = t->w;
	if (h)
		*h = t->h;
	return t->id;
}

/* The skin the band's and the pad's pictures come from: "crystal" (the app's own), or a job's three
 * letters ("WAR": crystal/WAR/, bundled from xoa-art/jobskins), each picture it lacks from crystal/.
 * Returns 0 for a name that is neither. The textures already made stay until the next frame starts
 * (this frame's draw lists may hold them); the next xi_gui_art makes the new set's. */
/* (hot-strip) the job pad skins switch (fu_skins.h): Documents/pad-skins.txt, "on" / "off"; no file off (the default,
 * so a phone from before comes up with skins off). Off: a job's set asked for is kept (g_skin_asked) and crystal loaded */
static char g_skin_asked[16] = "crystal";
static int g_pad_skins = -1; /* -1 not read yet */

static void pad_skins_path(char *out, size_t n)
{
#ifdef __ANDROID__
	const char *files = SDL_GetAndroidExternalStoragePath();
	snprintf(out, n, "%s/pad-skins.txt", files ? files : ".");
#else
	const char *home = getenv("HOME");
	snprintf(out, n, "%s/Documents/pad-skins.txt", home ? home : ".");
#endif
}

static int pad_skins_on(void)
{
	if (g_pad_skins >= 0)
		return g_pad_skins;
	char path[1100], line[32] = "";
	pad_skins_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (f) {
		if (!fgets(line, sizeof line, f))
			line[0] = 0;
		fclose(f);
	}
	g_pad_skins = fu_skins_parse(line);
	return g_pad_skins;
}

/* (matte) the pad's look (fu_skins.h): Documents/pad-look.txt, "matte" / "crystal"; no file matte */
static int g_pad_look = -1; /* -1 not read yet */
static void pad_look_path(char *out, size_t n)
{
	pad_skins_path(out, n);
	char *p = strstr(out, "pad-skins.txt");
	if (p)
		snprintf(p, n - (size_t)(p - out), "pad-look.txt");
}
static int pad_look_matte(void)
{
	if (g_pad_look >= 0)
		return g_pad_look;
	char path[1100], line[32] = "";
	pad_look_path(path, sizeof path);
	FILE *f = fopen(path, "r");
	if (f) {
		if (!fgets(line, sizeof line, f))
			line[0] = 0;
		fclose(f);
	}
	g_pad_look = fu_look_parse(line);
	return g_pad_look;
}

static int skin_apply(const char *set)
{
	if (strcmp(set, g_skin) == 0)
		return 1;
	snprintf(g_skin, sizeof g_skin, "%s", set);
	for (auto &kv : g_art)
		if (kv.second)
			g_art_old.push_back(kv.second);
	g_art.clear();
	++g_skin_gen;
	if (g_on_skin)
		g_on_skin(g_skin);
	return 1;
}

extern "C" int xi_gui_set_skin(const char *set)
{
	if (!set)
		return 0;
	size_t n = strlen(set);
	int job = n == 3 && strspn(set, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") == 3;
	if (!job && strcmp(set, "crystal") != 0)
		return 0;
	snprintf(g_skin_asked, sizeof g_skin_asked, "%s", set);
	return skin_apply(fu_look_set(g_skin_asked, pad_skins_on(), pad_look_matte()));
}

/* (hot-strip) xi.panel.pad_skins(on): 1 a job's skin when one is asked for, 0 crystal and Full UI's glass (kept), -1 only
 * asks; the setting now. touch.c asks it for the strip's backdrop each frame (a cached int) */
extern "C" int xi_gui_pad_skins(int set)
{
	int on = pad_skins_on();
	if (set >= 0 && (set != 0) != on) {
		char path[1100];
		pad_skins_path(path, sizeof path);
		FILE *f = fopen(path, "w");
		if (f)
			fputs(set ? "on\n" : "off\n", f), fclose(f);
		g_pad_skins = set != 0;
		fprintf(stderr, "[gui] job pad skins %s\n",
			g_pad_skins ? "on" : "off (crystal, Full UI's glass)");
		skin_apply(fu_look_set(g_skin_asked, g_pad_skins, pad_look_matte()));
	}
	return pad_skins_on();
}

/* (pill) xi.panel.status_bar_hide(on): iOS's status bar (the time and Wi-Fi pill) hidden, kept in status-bar.txt beside
 * pad-look.txt ("show": shown; no file: hidden); -1 only asks; the setting now. touch.c applies it. */
static int g_sb_hidden = -1;
extern "C" int xi_gui_status_bar_hide(int set)
{
	char path[1100];
	pad_skins_path(path, sizeof path);
	char *p = strstr(path, "pad-skins.txt");
	if (p)
		snprintf(p, sizeof path - (size_t)(p - path), "status-bar.txt");
	if (g_sb_hidden < 0) {
		char line[16] = "";
		FILE *f = p ? fopen(path, "r") : NULL;
		if (f) {
			if (!fgets(line, sizeof line, f))
				line[0] = 0;
			fclose(f);
		}
		g_sb_hidden = !(line[0] == 's' || line[0] == 'S' || line[0] == '0');
	}
	if (set >= 0 && (set != 0) != g_sb_hidden) {
		FILE *f = p ? fopen(path, "w") : NULL;
		if (f)
			fputs(set ? "hide\n" : "show\n", f), fclose(f);
		g_sb_hidden = set != 0;
	}
	return g_sb_hidden;
}

/* (matte) xi.panel.pad_look(on): 1 matte black, 0 crystal (kept), -1 only asks; the setting now */
extern "C" int xi_gui_pad_look(int set)
{
	int on = pad_look_matte();
	if (set >= 0 && (set != 0) != on) {
		char path[1100];
		pad_look_path(path, sizeof path);
		FILE *f = fopen(path, "w");
		if (f)
			fputs(set ? "matte\n" : "crystal\n", f), fclose(f);
		g_pad_look = set != 0;
		fprintf(stderr, "[gui] pad look %s\n", g_pad_look ? "matte" : "crystal");
		skin_apply(fu_look_set(g_skin_asked, pad_skins_on(), g_pad_look));
	}
	return pad_look_matte();
}

/* (matte) the set to draw at launch, before any addon asks: the look's (ios_main.c loads the pad's pictures from it) */
extern "C" const char *xi_gui_skin_boot(void)
{
	snprintf(g_skin, sizeof g_skin, "%s", fu_look_set(g_skin_asked, pad_skins_on(), pad_look_matte()));
	return g_skin;
}

extern "C" const char *xi_gui_skin(int *gen)
{
	if (gen)
		*gen = g_skin_gen;
	return g_skin;
}

extern "C" void xi_gui_on_skin(void (*fn)(const char *set))
{
	g_on_skin = fn;
}

/* the last set's textures, once no draw list can hold them */
static void art_old_free(void)
{
	for (XiTex *t : g_art_old)
		if (g_tex.count(t->id))
			tex_free(t);
	g_art_old.clear();
}

extern "C" void xi_gui_texture_free(uint32_t id)
{
	XiTex *t = tex_of(id);
	if (t && t->owner)
		tex_free(t);
}

extern "C" int xi_gui_texture_size(uint32_t id, int *w, int *h)
{
	XiTex *t = tex_of(id);
	if (!t)
		return 0;
	*w = t->w, *h = t->h;
	return 1;
}

/* --- text objects and primitives ------------------------------------------ */

/*
 * Split text into runs of one colour: Windower's \cs(r,g,b) ... \cr and
 * Ashita's |cAARRGGBB| ... |r. Offsets index XiText::text.
 */
struct TextRun {
	uint32_t off, len;
	uint32_t color; /* ARGB */
};

/* Pre-split line segment with cached offset relative to (x + pad, y + pad). */
struct TextSeg {
	uint32_t off, len;
	ImU32 col;
	float dx, dy;
};

struct XiText {
	uint32_t id;
	Addon *owner;
	std::string text;
	std::string family = "Arial";
	float size = 12.0f; /* pixels */
	int bold = 0, italic = 0, visible = 1;
	float x = 0, y = 0;
	uint32_t color = 0xFFFFFFFF; /* ARGB */
	uint32_t stroke_color = 0xFF000000; /* ARGB */
	float stroke = 0; /* outline width, pixels */
	int bg_visible = 0;
	uint32_t bg_color = 0x80000000;
	float pad = 0;
	int right = 0, bottom = 0; /* x is the right edge / y the bottom edge */
	float w_fixed = 0, h_fixed = 0; /* > 0: the box is this size */
	uint32_t parent = 0;
	int anchor = 0; /* Ashita's FrameAnchor: 0 TL, 1 TR, 2 BL, 3 BR */
	int locked = 0, can_focus = 1;
	int em = 0; /* size is the em (Windows fonts), not ImGui's line */
	int above = 0; /* drawn over every primitive, as Windower does */
	float ext_w = 0, ext_h = 0; /* as drawn last */
	uint32_t order;
	/* Cached font, parsed runs, and measured bounds. */
	ImFont *cached_font = NULL;
	float cached_px = 0, cached_scale = 0;
	float cached_w = 0, cached_h = 0;
	int font_dirty = 1, runs_dirty = 1, metrics_dirty = 1, segs_dirty = 1;
	std::vector<TextRun> cached_runs;
	std::vector<TextSeg> cached_segs;
};

struct XiPrim {
	uint32_t id;
	Addon *owner;
	float x = 0, y = 0, w = 0, h = 0;
	uint32_t color = 0xFFFFFFFF; /* ARGB */
	uint32_t tex = 0;
	int visible = 1;
	int fit = 1, repeat = 0;
	float tex_x = 0, tex_y = 0, scale_x = 1, scale_y = 1;
	int locked = 0, can_focus = 1;
	uint32_t order;
};

static std::vector<XiText *> g_texts;
static std::vector<XiPrim *> g_prims;
static uint32_t g_next_obj = 1, g_order;

extern "C" uint32_t xi_text_new(void)
{
	XiText *t = new XiText();
	t->id = g_next_obj++;
	t->owner = xi_current();
	t->order = g_order++;
	g_texts.push_back(t);
	return t->id;
}

static XiText *text_of(uint32_t id)
{
	for (XiText *t : g_texts)
		if (t->id == id)
			return t;
	return NULL;
}

extern "C" void xi_text_delete(uint32_t id)
{
	for (size_t i = 0; i < g_texts.size(); ++i)
		if (g_texts[i]->id == id) {
			delete g_texts[i];
			g_texts.erase(g_texts.begin() + (long)i);
			return;
		}
}

extern "C" uint32_t xi_prim_new(void)
{
	XiPrim *p = new XiPrim();
	p->id = g_next_obj++;
	p->owner = xi_current();
	p->order = g_order++;
	g_prims.push_back(p);
	return p->id;
}

static XiPrim *prim_of(uint32_t id)
{
	for (XiPrim *p : g_prims)
		if (p->id == id)
			return p;
	return NULL;
}

extern "C" void xi_prim_delete(uint32_t id)
{
	for (size_t i = 0; i < g_prims.size(); ++i)
		if (g_prims[i]->id == id) {
			delete g_prims[i];
			g_prims.erase(g_prims.begin() + (long)i);
			return;
		}
}

/*
 * Fields by name, as numbers or strings. The Lua layers read and write objects
 * through these.
 */
extern "C" int xi_text_set(uint32_t id, const char *f, double n, const char *s)
{
	XiText *t = text_of(id);
	if (!t)
		return 0;
#define NUM(name, field) \
	else if (!strcmp(f, name)) t->field = (decltype(t->field))n
	if (!strcmp(f, "text")) {
		const char *ns = s ? s : "";
		if (t->text != ns) {
			t->text = ns;
			t->runs_dirty = 1;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "font")) {
		const char *ns = s ? s : "Arial";
		if (t->family != ns) {
			t->family = ns;
			t->font_dirty = 1;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "size")) {
		float v = (float)n;
		if (t->size != v) {
			t->size = v;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "bold")) {
		int v = (int)n;
		if (t->bold != v) {
			t->bold = v;
			t->font_dirty = 1;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "italic")) {
		int v = (int)n;
		if (t->italic != v) {
			t->italic = v;
			t->font_dirty = 1;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "color")) {
		uint32_t v = (uint32_t)n;
		if (t->color != v) {
			t->color = v;
			t->runs_dirty = 1;
			t->segs_dirty = 1;
		}
	} else if (!strcmp(f, "em")) {
		int v = (int)n;
		if (t->em != v) {
			t->em = v;
			t->metrics_dirty = 1;
			t->segs_dirty = 1;
		}
	}
	NUM("visible", visible);
	NUM("x", x);
	NUM("y", y);
	NUM("above", above);
	NUM("stroke_color", stroke_color);
	NUM("stroke", stroke);
	NUM("bg_visible", bg_visible);
	NUM("bg_color", bg_color);
	NUM("pad", pad);
	NUM("right", right);
	NUM("bottom", bottom);
	NUM("width", w_fixed);
	NUM("height", h_fixed);
	NUM("parent", parent);
	NUM("anchor", anchor);
	NUM("locked", locked);
	NUM("can_focus", can_focus);
	else return 0;
#undef NUM
	return 1;
}

static void text_extents(XiText *t, float *w, float *h);

extern "C" int xi_text_get(uint32_t id, const char *f, double *n,
			   const char **s)
{
	XiText *t = text_of(id);
	if (!t)
		return 0;
	*s = NULL;
#define NUM(name, field) else if (!strcmp(f, name)) *n = (double)t->field
	if (!strcmp(f, "text"))
		*s = t->text.c_str();
	else if (!strcmp(f, "font"))
		*s = t->family.c_str();
	else if (!strcmp(f, "extent_w") || !strcmp(f, "extent_h")) {
		float w, h;
		text_extents(t, &w, &h);
		*n = f[7] == 'w' ? w : h;
	}
	NUM("size", size);
	NUM("bold", bold);
	NUM("italic", italic);
	NUM("visible", visible);
	NUM("x", x);
	NUM("y", y);
	NUM("color", color);
	NUM("above", above);
	NUM("stroke_color", stroke_color);
	NUM("stroke", stroke);
	NUM("bg_visible", bg_visible);
	NUM("bg_color", bg_color);
	NUM("pad", pad);
	NUM("right", right);
	NUM("bottom", bottom);
	NUM("width", w_fixed);
	NUM("height", h_fixed);
	NUM("parent", parent);
	NUM("anchor", anchor);
	NUM("locked", locked);
	NUM("can_focus", can_focus);
	else return 0;
#undef NUM
	return 1;
}

extern "C" int xi_prim_set(uint32_t id, const char *f, double n)
{
	XiPrim *p = prim_of(id);
	if (!p)
		return 0;
#define NUM(name, field) \
	else if (!strcmp(f, name)) p->field = (decltype(p->field))n
	if (0)
		;
	NUM("x", x);
	NUM("y", y);
	NUM("width", w);
	NUM("height", h);
	NUM("color", color);
	NUM("texture", tex);
	NUM("visible", visible);
	NUM("fit", fit);
	NUM("repeat", repeat);
	NUM("tex_x", tex_x);
	NUM("tex_y", tex_y);
	NUM("scale_x", scale_x);
	NUM("scale_y", scale_y);
	NUM("locked", locked);
	NUM("can_focus", can_focus);
	else return 0;
#undef NUM
	return 1;
}

extern "C" int xi_prim_get(uint32_t id, const char *f, double *n)
{
	XiPrim *p = prim_of(id);
	if (!p)
		return 0;
#define NUM(name, field) else if (!strcmp(f, name)) *n = (double)p->field
	if (0)
		;
	NUM("x", x);
	NUM("y", y);
	NUM("width", w);
	NUM("height", h);
	NUM("color", color);
	NUM("texture", tex);
	NUM("visible", visible);
	NUM("fit", fit);
	NUM("repeat", repeat);
	NUM("tex_x", tex_x);
	NUM("tex_y", tex_y);
	NUM("scale_x", scale_x);
	NUM("scale_y", scale_y);
	NUM("locked", locked);
	NUM("can_focus", can_focus);
	else return 0;
#undef NUM
	return 1;
}

/* --- fonts ---------------------------------------------------------------- */

/*
 * Find the font file for a family and style. Looks in <data dir>/fonts/, then
 * the system's font folders, then fontconfig on Linux (fontconfig_file).
 */
static std::unordered_map<std::string, ImFont *> g_fonts;
static ImFont *g_default_font;
/*
 * ImGui sizes a font from ascent to descent (hhea). Windows' CreateFont with a
 * negative height sizes the em, and that is what Windower's and Ashita's point
 * sizes become. This is the ratio of the first to the second (1.12 for Arial).
 * A text with em set is drawn at its size times this.
 */
static std::unordered_map<ImFont *, float> g_font_em;

static float em_factor(const std::string &path)
{
	FILE *fp = fopen(path.c_str(), "rb");
	if (!fp)
		return 1.0f;
	unsigned char b[4096];
	size_t n = fread(b, 1, sizeof b, fp);
	auto u16 = [&](size_t o) {
		return o + 2 <= n ? (unsigned)(b[o] << 8 | b[o + 1]) : 0u;
	};
	auto u32 = [&](size_t o) {
		return o + 4 <= n ? (uint32_t)u16(o) << 16 | u16(o + 2) : 0u;
	};
	size_t base = 0;
	if (n >= 16 && !memcmp(b, "ttcf", 4))
		base = u32(12); /* a collection: its first font */
	unsigned em = 0;
	int asc = 0, desc = 0;
	for (unsigned i = 0, tables = u16(base + 4); i < tables; ++i) {
		size_t rec = base + 12 + i * 16;
		if (rec + 16 > n)
			break;
		uint32_t off = u32(rec + 8);
		unsigned char tag[4];
		memcpy(tag, b + rec, 4);
		unsigned char t[54] = { 0 };
		if (!memcmp(tag, "head", 4) || !memcmp(tag, "hhea", 4)) {
			fseek(fp, (long)off, SEEK_SET);
			if (fread(t, 1, sizeof t, fp) < 8)
				continue;
			if (tag[1] == 'e')
				em = (unsigned)(t[18] << 8 | t[19]);
			else
				asc = (int16_t)(t[4] << 8 | t[5]),
				desc = (int16_t)(t[6] << 8 | t[7]);
		}
	}
	fclose(fp);
	if (!em || asc - desc <= 0)
		return 1.0f;
	return (float)(asc - desc) / (float)em;
}

/* The ImGui size a text is drawn at. */
static float text_px(ImFont *f, float size, int em)
{
	if (!em)
		return size;
	auto it = g_font_em.find(f);
	return it != g_font_em.end() ? size * it->second : size;
}

static int file_exists(const char *p)
{
	PlatStat st;
	return plat_stat(p, &st);
}

/*
 * Windows' own font files and the families they hold. Addons open these from
 * C:\Windows\Fonts\ and ask for these families by name, expecting them to exist
 * (xi_gui_windows_font, fontconfig_file).
 */
static const struct WindowsFont {
	const char *file;
	const char *family;
	int bold, italic;
} WINDOWS_FONTS[] = {
	{ "arial.ttf", "Arial", 0, 0 },
	{ "arialbd.ttf", "Arial", 1, 0 },
	{ "ariali.ttf", "Arial", 0, 1 },
	{ "arialbi.ttf", "Arial", 1, 1 },
	{ "calibri.ttf", "Calibri", 0, 0 },
	{ "calibrib.ttf", "Calibri", 1, 0 },
	{ "consola.ttf", "Consolas", 0, 0 },
	{ "consolab.ttf", "Consolas", 1, 0 },
	{ "consolai.ttf", "Consolas", 0, 1 },
	{ "consolaz.ttf", "Consolas", 1, 1 },
	{ "cour.ttf", "Courier New", 0, 0 },
	{ "courbd.ttf", "Courier New", 1, 0 },
	{ "georgia.ttf", "Georgia", 0, 0 },
	{ "georgiab.ttf", "Georgia", 1, 0 },
	{ "lucon.ttf", "Lucida Console", 0, 0 },
	{ "micross.ttf", "Microsoft Sans Serif", 0, 0 },
	{ "segoeui.ttf", "Segoe UI", 0, 0 },
	{ "segoeuib.ttf", "Segoe UI", 1, 0 },
	{ "tahoma.ttf", "Tahoma", 0, 0 },
	{ "tahomabd.ttf", "Tahoma", 1, 0 },
	{ "times.ttf", "Times New Roman", 0, 0 },
	{ "timesbd.ttf", "Times New Roman", 1, 0 },
	{ "trebuc.ttf", "Trebuchet MS", 0, 0 },
	{ "trebucbd.ttf", "Trebuchet MS", 1, 0 },
	{ "verdana.ttf", "Verdana", 0, 0 },
	{ "verdanab.ttf", "Verdana", 1, 0 },
	{ "msgothic.ttc", "MS Gothic", 0, 0 },
	{ "meiryo.ttc", "Meiryo", 0, 0 },
	{ "impact.ttf", "Impact", 0, 0 },
	{ "comic.ttf", "Comic Sans MS", 0, 0 },
};

#if !defined(__APPLE__) && !defined(_WIN32)
#include <dlfcn.h>
#include <strings.h>

/*
 * Linux: fontconfig, the system's own resolver. It covers every font folder and
 * has stand-ins (Arial is Liberation Sans). It is dlopen'd, so a system without
 * it (Android) still runs.
 *
 * Its nearest face counts only for a Windows family (WINDOWS_FONTS, or
 * Helvetica, gdifont's last resort). Any other family must match exactly, so
 * GetFontAvailable stays honest.
 */
static std::string fontconfig_file(const std::string &family, int bold,
				   int italic)
{
	typedef struct FcPattern FcPattern;
	static void *lib = dlopen("libfontconfig.so.1", RTLD_NOW | RTLD_LOCAL);
	if (!lib)
		return std::string();
	static auto parse = (FcPattern * (*)(const unsigned char *))
		dlsym(lib, "FcNameParse");
	static auto substitute = (int (*)(void *, FcPattern *,
					  int))dlsym(lib, "FcConfigSubstitute");
	static auto defaults =
		(void (*)(FcPattern *))dlsym(lib, "FcDefaultSubstitute");
	static auto match = (FcPattern * (*)(void *, FcPattern *, int *))
		dlsym(lib, "FcFontMatch");
	static auto get =
		(int (*)(const FcPattern *, const char *, int,
			 unsigned char **))dlsym(lib, "FcPatternGetString");
	static auto destroy =
		(void (*)(FcPattern *))dlsym(lib, "FcPatternDestroy");
	if (!parse || !substitute || !defaults || !match || !get || !destroy)
		return std::string();
	/* The name in fontconfig's syntax: - : , \ escaped, then the style. */
	std::string name;
	for (char c : family) {
		if (strchr("-:,\\", c))
			name += '\\';
		name += c;
	}
	name += bold ? ":bold" : "", name += italic ? ":italic" : "";
	FcPattern *pat = parse((const unsigned char *)name.c_str());
	if (!pat)
		return std::string();
	substitute(NULL, pat, 0 /* FcMatchPattern */);
	defaults(pat);
	int result = 0;
	FcPattern *found = match(NULL, pat, &result);
	destroy(pat);
	if (!found)
		return std::string();
	std::string path;
	unsigned char *file = NULL;
	if (get(found, "file", 0, &file) == 0 /* FcResultMatch */ && file) {
		int ok = !strcasecmp(family.c_str(), "helvetica");
		for (auto &w : WINDOWS_FONTS)
			ok |= !strcasecmp(family.c_str(), w.family);
		unsigned char *fam = NULL;
		for (int i = 0;
		     !ok && get(found, "family", i, &fam) == 0 && fam; ++i)
			ok = !strcasecmp((const char *)fam, family.c_str());
		if (ok)
			path = (const char *)file;
	}
	destroy(found);
	return path;
}
#endif

static std::string font_file(const std::string &family, int bold, int italic)
{
	static const char *const DIRS[] = {
#if defined(__APPLE__)
		"/System/Library/Fonts/Supplemental/",
		"/System/Library/Fonts/",
		"/Library/Fonts/",
#elif defined(_WIN32)
		"C:\\Windows\\Fonts\\",
#else
		"/usr/share/fonts/truetype/",
		"/usr/share/fonts/",
#endif
	};
	/*
	 * Windows families the addons ask for, and their stand-ins elsewhere.
	 */
	static const struct {
		const char *family;
		const char *alt;
	} ALT[] = {
		{ "consolas", "Menlo" },	  { "segoe ui", "Helvetica" },
		{ "tahoma", "Verdana" },	  { "ms gothic", "Osaka" },
		{ "meiryo", "Hiragino Sans GB" }, { "lucida console", "Menlo" },
		{ "calibri", "Helvetica" }
	};
	std::vector<std::string> names;
	std::string style = bold && italic ? " Bold Italic" :
			    bold	   ? " Bold" :
			    italic	   ? " Italic" :
					     "";
	names.push_back(family + style);
	names.push_back(family);
	std::string low = family;
	for (char &c : low)
		c = (char)tolower((unsigned char)c);
	for (auto &a : ALT)
		if (low == a.family)
			names.push_back(std::string(a.alt) + style),
				names.push_back(a.alt);
	std::string data = std::string(xi_data_dir()) + "fonts/";
	for (const std::string &n : names) {
		for (const char *ext : { ".ttf", ".otf", ".ttc", ".TTF" }) {
			std::string p = data + n + ext;
			if (file_exists(p.c_str()))
				return p;
			for (const char *d : DIRS) {
				p = std::string(d) + n + ext;
				if (file_exists(p.c_str()))
					return p;
			}
		}
	}
#if !defined(__APPLE__) && !defined(_WIN32)
	/*
	 * Fonts in folders of their own, found by family rather than file name.
	 * The folders above hold few of them.
	 */
	if (!family.empty())
		return fontconfig_file(family, bold, italic);
#endif
	return std::string();
}

/*
 * Find a Windows font file by name, such as consola.ttf or tahomabd.ttf, which
 * addons open from C:\Windows\Fonts\. Uses the real file if the player put it
 * in <data dir>/fonts/. Else the family's own file on this system. Else a
 * stand-in from font_file (Consolas -> Menlo, Segoe UI -> Helvetica, ...).
 */
extern "C" int xi_gui_windows_font(const char *file, char *out, size_t n)
{
	std::string low = file;
	for (char &c : low)
		c = (char)tolower((unsigned char)c);
	/* The real file, if the player has it. */
	std::string mine = std::string(xi_data_dir()) + "fonts/" + low;
	if (file_exists(mine.c_str()))
		return snprintf(out, n, "%s", mine.c_str()), 1;
	std::string family = low.substr(0, low.find_last_of('.'));
	int bold = 0, italic = 0;
	for (auto &f : WINDOWS_FONTS)
		if (low == f.file)
			family = f.family, bold = f.bold, italic = f.italic;
	std::string path = font_file(family, bold, italic);
	if (path.empty())
		path = font_file("Arial", bold, italic);
	if (path.empty())
		return 0;
	char key[200];
	snprintf(key, sizeof key, "winfont %s", low.c_str());
	xi_log_once(key, "Windows font %s: %s", file, path.c_str());
	snprintf(out, n, "%s", path.c_str());
	return 1;
}

static ImFont *font_for(const std::string &family, int bold, int italic)
{
	std::string key = family + (bold ? "|b" : "|") + (italic ? "i" : "");
	auto it = g_fonts.find(key);
	if (it != g_fonts.end())
		return it->second;
	ImFont *f = NULL;
	std::string path = font_file(family, bold, italic);
	/*
	 * Windows' font mapper gives Arial for a family it does not have (such
	 * as xivbar's "sans-serif"). Use Arial's metrics: the default font
	 * standing in is smaller and sits higher.
	 */
	if (path.empty() && !family.empty())
		path = font_file("Arial", bold, italic);
	if (!path.empty()) {
		ImFontConfig cfg;
		cfg.OversampleH = 2;
		f = ImGui::GetIO().Fonts->AddFontFromFileTTF(path.c_str(),
							     16.0f, &cfg);
		if (f)
			g_font_em[f] = em_factor(path);
	}
	if (!f) {
		xi_log_once(
			key.c_str(),
			"font %s%s%s: not found, the default font stands in",
			family.c_str(), bold ? " bold" : "",
			italic ? " italic" : "");
		f = g_default_font;
	}
	g_fonts[key] = f;
	xi_cjk_attach(ImGui::GetIO().Fonts);
	return f;
}

/* --- colour codes in text ------------------------------------------------- */

static void runs_of(const std::string &text, uint32_t base,
		    std::vector<TextRun> &out)
{
	out.clear();
	const char *begin = text.c_str();
	const char *end = begin + text.size();
	const char *p = begin;
	const char *start = begin;
	uint32_t cur = base;
	while (p < end) {
		if (p[0] == '\\' && p + 3 < end && p[1] == 'c' && p[2] == 's' &&
		    p[3] == '(') {
			int r, g, b, n = 0;
			if (sscanf(p + 4, "%d ,%d ,%d )%n", &r, &g, &b, &n) ==
				    3 &&
			    n) {
				if (p > start)
					out.push_back(
						{ (uint32_t)(start - begin),
						  (uint32_t)(p - start), cur });
				cur = (base & 0xFF000000u) |
				      (uint32_t)(r & 255) << 16 |
				      (uint32_t)(g & 255) << 8 |
				      (uint32_t)(b & 255);
				p += 4 + n;
				start = p;
				continue;
			}
		}
		if (p[0] == '\\' && p + 2 < end && p[1] == 'c' && p[2] == 'r') {
			if (p > start)
				out.push_back({ (uint32_t)(start - begin),
						(uint32_t)(p - start), cur });
			cur = base;
			p += 3;
			start = p;
			continue;
		}
		if (p[0] == '|' && (size_t)(end - p) >= 11 && p[1] == 'c' &&
		    p[10] == '|') {
			if (p > start)
				out.push_back({ (uint32_t)(start - begin),
						(uint32_t)(p - start), cur });
			char hex[9];
			memcpy(hex, p + 2, 8);
			hex[8] = 0;
			cur = (uint32_t)strtoul(hex, NULL, 16);
			p += 11;
			start = p;
			continue;
		}
		if (p[0] == '|' && p + 1 < end && p[1] == 'r') {
			if (p > start)
				out.push_back({ (uint32_t)(start - begin),
						(uint32_t)(p - start), cur });
			cur = base;
			p += 2;
			start = p;
			continue;
		}
		++p;
	}
	if (p > start)
		out.push_back({ (uint32_t)(start - begin),
				(uint32_t)(p - start), cur });
}

static ImU32 im_color(uint32_t argb)
{
	return IM_COL32((argb >> 16) & 255, (argb >> 8) & 255, argb & 255,
			argb >> 24);
}

static int text_update_cache(XiText *t, int need_segs)
{
	if (!ImGui::GetCurrentContext())
		return 0;
	float scale = xi_ui_scale();
	if (t->font_dirty || !t->cached_font) {
		t->cached_font = font_for(t->family, t->bold, t->italic);
		t->font_dirty = 0;
		t->metrics_dirty = 1;
		t->segs_dirty = 1;
	}
	if (t->cached_scale != scale) {
		t->cached_scale = scale;
		t->metrics_dirty = 1;
		t->segs_dirty = 1;
	}
	if (t->runs_dirty) {
		runs_of(t->text, t->color, t->cached_runs);
		t->runs_dirty = 0;
		t->segs_dirty = 1;
	}
	if (t->metrics_dirty) {
		ImFont *f = t->cached_font;
		t->cached_px = text_px(f, t->size, t->em);
		static std::string plain;
		plain.clear();
		const char *base = t->text.c_str();
		for (const TextRun &r : t->cached_runs)
			plain.append(base + r.off, r.len);
		ImVec2 sz = f->CalcTextSizeA(t->cached_px, FLT_MAX, 0.0f,
					     plain.c_str(),
					     plain.c_str() + plain.size());
		t->cached_w = sz.x;
		t->cached_h = sz.y;
		t->metrics_dirty = 0;
		t->segs_dirty = 1;
	}
	if (need_segs && t->segs_dirty) {
		t->cached_segs.clear();
		ImFont *f = t->cached_font;
		float px = t->cached_px;
		float line_h = f->CalcTextSizeA(px, FLT_MAX, 0, "A").y;
		float dx = 0.0f, dy = 0.0f;
		const char *base = t->text.c_str();
		for (const TextRun &r : t->cached_runs) {
			const char *s = base + r.off;
			const char *re = s + r.len;
			ImU32 col = im_color(r.color);
			while (s < re) {
				const char *nl = (const char *)memchr(
					s, '\n', (size_t)(re - s));
				const char *e = nl ? nl : re;
				if (e > s) {
					t->cached_segs.push_back(
						{ (uint32_t)(s - base),
						  (uint32_t)(e - s), col, dx,
						  dy });
					dx += f->CalcTextSizeA(px, FLT_MAX, 0,
							       s, e)
						      .x;
				}
				if (nl) {
					dx = 0.0f;
					dy += line_h;
					s = nl + 1;
				} else {
					s = e;
				}
			}
		}
		t->segs_dirty = 0;
	}
	return 1;
}

static void text_extents(XiText *t, float *w, float *h)
{
	if (!text_update_cache(t, 0)) {
		*w = *h = 0;
		return;
	}
	*w = t->w_fixed > 0 ? t->w_fixed : t->cached_w + t->pad * 2;
	*h = t->h_fixed > 0 ? t->h_fixed : t->cached_h + t->pad * 2;
}

/* The top left of a text object's box, following its parent and anchor. */
static void text_origin(XiText *t, float w, float h, float *ox, float *oy,
			int depth)
{
	float x = t->x, y = t->y;
	if (t->parent && depth < 8) {
		XiText *p = text_of(t->parent);
		if (p) {
			float pw, ph, px, py;
			text_extents(p, &pw, &ph);
			text_origin(p, pw, ph, &px, &py, depth + 1);
			x += (t->anchor & 1) ? px + pw : px;
			y += (t->anchor & 2) ? py + ph : py;
		}
	}
	if (t->right)
		x -= w;
	if (t->bottom)
		y -= h;
	*ox = x, *oy = y;
}

static void draw_text(ImDrawList *dl, XiText *t)
{
	if (!text_update_cache(t, 1))
		return;
	ImFont *f = t->cached_font;
	float w = t->w_fixed > 0 ? t->w_fixed : t->cached_w + t->pad * 2;
	float h = t->h_fixed > 0 ? t->h_fixed : t->cached_h + t->pad * 2;
	float x, y;
	text_origin(t, w, h, &x, &y, 0);
	t->ext_w = w, t->ext_h = h;
	if (t->bg_visible)
		dl->AddRectFilled(ImVec2(x, y), ImVec2(x + w, y + h),
				  im_color(t->bg_color));
	const float px = t->cached_px;
	const float ox = x + t->pad, oy = y + t->pad;
	const char *base = t->text.c_str();
	const int fake_bold = t->bold && f == g_default_font;
	const ImU32 sc = t->stroke > 0 ? im_color(t->stroke_color) : 0;
	for (const TextSeg &seg : t->cached_segs) {
		const char *s = base + seg.off;
		const char *e = s + seg.len;
		float cx = ox + seg.dx, cy = oy + seg.dy;
		if (t->stroke > 0) {
			float k = t->stroke;
			for (int dy = -1; dy <= 1; ++dy)
				for (int dx = -1; dx <= 1; ++dx)
					if (dx || dy)
						dl->AddText(f, px,
							    ImVec2(cx + dx * k,
								   cy + dy * k),
							    sc, s, e);
		}
		dl->AddText(f, px, ImVec2(cx, cy), seg.col, s, e);
		if (fake_bold)
			dl->AddText(f, px, ImVec2(cx + 1, cy), seg.col, s, e);
	}
}

static void draw_prim(ImDrawList *dl, XiPrim *p)
{
	ImVec2 a(p->x, p->y),
		b(p->x + p->w * p->scale_x, p->y + p->h * p->scale_y);
	ImU32 c = im_color(p->color);
	XiTex *t = p->tex ? tex_of(p->tex) : NULL;
	if (!t) {
		dl->AddRectFilled(a, b, c);
		return;
	}
	ImVec2 uv0(p->tex_x / t->w, p->tex_y / t->h), uv1(1, 1);
	if (p->repeat)
		uv1 = ImVec2(uv0.x + (b.x - a.x) / t->w,
			     uv0.y + (b.y - a.y) / t->h);
	else if (!p->fit)
		uv1 = ImVec2(uv0.x + p->w / t->w, uv0.y + p->h / t->h);
	dl->AddImage(ImTextureRef((ImTextureID)t->id), a, b, uv0, uv1, c);
}

/* --- ImGui's textures (1.92: the renderer creates and updates them) ------- */

static void update_texture(ImTextureData *td)
{
	if (td->Status == ImTextureStatus_WantCreate) {
		XiTex *t = tex_new(td->Width, td->Height, NULL);
		const uint8_t *px = (const uint8_t *)td->GetPixels();
		if (td->Format == ImTextureFormat_RGBA32)
			upload_rgba(t, px, 0, 0, td->Width, td->Height,
				    td->GetPitch());
		else {
			std::vector<uint8_t> rgba((size_t)td->Width *
						  td->Height * 4);
			for (int j = 0; j < td->Height; ++j)
				for (int i = 0; i < td->Width; ++i) {
					uint8_t a =
						px[(size_t)j * td->GetPitch() +
						   i];
					uint8_t *d =
						&rgba[((size_t)j * td->Width +
						       i) *
						      4];
					d[0] = d[1] = d[2] = 255, d[3] = a;
				}
			upload_rgba(t, rgba.data(), 0, 0, td->Width, td->Height,
				    td->Width * 4);
		}
		td->SetTexID((ImTextureID)t->id);
		td->SetStatus(ImTextureStatus_OK);
	} else if (td->Status == ImTextureStatus_WantUpdates) {
		XiTex *t = tex_of((uint64_t)td->GetTexID());
		if (t) {
			ImTextureRect r = td->UpdateRect;
			const uint8_t *base =
				(const uint8_t *)td->GetPixelsAt(r.x, r.y);
			if (td->Format == ImTextureFormat_RGBA32)
				upload_rgba(t, base, r.x, r.y, r.w, r.h,
					    td->GetPitch());
			else {
				std::vector<uint8_t> rgba((size_t)r.w * r.h *
							  4);
				for (int j = 0; j < r.h; ++j)
					for (int i = 0; i < r.w; ++i) {
						uint8_t a = base
							[(size_t)j *
								 td->GetPitch() +
							 i];
						uint8_t *d =
							&rgba[((size_t)j * r.w +
							       i) *
							      4];
						d[0] = d[1] = d[2] = 255,
						d[3] = a;
					}
				upload_rgba(t, rgba.data(), r.x, r.y, r.w, r.h,
					    r.w * 4);
			}
		}
		td->SetStatus(ImTextureStatus_OK);
	} else if (td->Status == ImTextureStatus_WantDestroy &&
		   td->UnusedFrames > 0) {
		XiTex *t = tex_of((uint64_t)td->GetTexID());
		if (t)
			tex_free(t);
		td->SetTexID(ImTextureID_Invalid);
		td->SetStatus(ImTextureStatus_Destroyed);
	}
}

/* --- drawing through gfx.h ------------------------------------------------ */

struct Vtx {
	float x, y, z, rhw;
	uint32_t color; /* D3DCOLOR: ARGB */
	float u, v;
};

static GfxDraw g_gd;
static std::vector<Vtx> g_vtx;

static void draw_setup(uint32_t w, uint32_t h)
{
	GfxDraw *d = &g_gd;
	memset(d, 0, sizeof *d);
	d->vs.rhw = 1;
	d->vs.el[GFX_R_POSITION] = GfxElem{ 1, 0, GFX_FLOAT4, 0 };
	d->vs.el[GFX_R_DIFFUSE] = GfxElem{ 1, 0, GFX_D3DCOLOR, 0 };
	d->vs.el[GFX_R_TEXCOORD0] = GfxElem{ 1, 0, GFX_FLOAT2, 0 };
	d->u.offset[GFX_R_POSITION] = 0;
	d->u.offset[GFX_R_DIFFUSE] = 16;
	d->u.offset[GFX_R_TEXCOORD0] = 20;
	d->u.stride[0] = sizeof(Vtx);
	d->vs.ntex = 1;
	d->fs.nstages = 1;
	GfxStage *st = &d->fs.st[0];
	st->cop = 4, st->ca1 = 2, st->ca2 = 0,
	st->ca0 = 1; /* MODULATE texture, diffuse */
	st->aop = 4, st->aa1 = 2, st->aa2 = 0, st->aa0 = 1;
	st->result = 1;
	st->tex = 1;
	st->ncoord = 2;
	d->samp[0] = GfxSampler{
		3, 3, 3, 2, 2, 0, 1, 0, 0, { 0 }, 0
	}; /* clamp, linear */
	d->pipe.blend = 1, d->pipe.src = 5, d->pipe.dst = 6,
	d->pipe.op = 1; /* SRCALPHA, INVSRCALPHA */
	d->pipe.write_mask = 0xF;
	d->cull = 1, d->fill = 3;
	d->u.vp[0] = 0, d->u.vp[1] = 0, d->u.vp[2] = (float)w,
	d->u.vp[3] = (float)h;
	float zmin = 0, zmax = 1;
	d->vp[0] = 0, d->vp[1] = 0, d->vp[2] = w, d->vp[3] = h;
	memcpy(&d->vp[4], &zmin, 4);
	memcpy(&d->vp[5], &zmax, 4);
	d->prim = GFX_TRIANGLELIST;
	d->index_size = 2;
}

static void render_draw_data(ImDrawData *dd, uint32_t w, uint32_t h)
{
	if (!dd || !dd->CmdListsCount)
		return;
	GfxDraw *d = &g_gd;
	ImVec2 off = dd->DisplayPos, scale = dd->FramebufferScale;
	for (int n = 0; n < dd->CmdListsCount; ++n) {
		const ImDrawList *cl = dd->CmdLists[n];
		if (!cl->VtxBuffer.Size || !cl->CmdBuffer.Size)
			continue;
		g_vtx.resize((size_t)cl->VtxBuffer.Size);
		for (int i = 0; i < cl->VtxBuffer.Size; ++i) {
			const ImDrawVert &v = cl->VtxBuffer[i];
			uint32_t c = v.col; /* ABGR */
			g_vtx[(size_t)i] =
				Vtx{ (v.pos.x - off.x) * scale.x,
				     (v.pos.y - off.y) * scale.y,
				     0.0f,
				     1.0f,
				     (c & 0xFF00FF00u) | ((c & 0xFFu) << 16) |
					     ((c >> 16) & 0xFFu),
				     v.uv.x,
				     v.uv.y };
		}
		for (int c = 0; c < cl->CmdBuffer.Size; ++c) {
			const ImDrawCmd &cmd = cl->CmdBuffer[c];
			if (cmd.UserCallback) {
				if (cmd.UserCallback !=
				    ImDrawCallback_ResetRenderState)
					cmd.UserCallback(cl, &cmd);
				continue;
			}
			float x0 = (cmd.ClipRect.x - off.x) * scale.x,
			      y0 = (cmd.ClipRect.y - off.y) * scale.y;
			float x1 = (cmd.ClipRect.z - off.x) * scale.x,
			      y1 = (cmd.ClipRect.w - off.y) * scale.y;
			if (x1 <= x0 || y1 <= y0 || !cmd.ElemCount)
				continue;
			XiTex *t = tex_of((uint64_t)cmd.GetTexID());
			if (!t) /* an id from before a set_skin: the current set's picture of the same name */
			{
				auto an = g_art_name.find(
					(uint32_t)(uint64_t)cmd.GetTexID());
				uint32_t now =
					an != g_art_name.end() ?
						xi_gui_art(an->second.c_str(),
							   NULL, NULL) :
						0;
				t = now ? tex_of(now) : NULL;
			}
			d->tex[0] = t && t->gpu ? t->gpu : g_white;
			d->scissor[0] = (int32_t)floorf(x0 < 0 ? 0 : x0),
			d->scissor[1] = (int32_t)floorf(y0 < 0 ? 0 : y0);
			d->scissor[2] = (int32_t)ceilf(x1) - d->scissor[0],
			d->scissor[3] = (int32_t)ceilf(y1) - d->scissor[1];
			/*
			 * Pass only the [lo..hi] vertex slice this command's
			 * indices reach, shifting them via u.vofs = -lo so each
			 * vertex is uploaded once instead of O(cmds * verts).
			 */
			uint32_t first = cmd.VtxOffset;
			uint32_t lo = UINT32_MAX, hi = 0;
			const ImDrawIdx *idx =
				cl->IdxBuffer.Data + cmd.IdxOffset;
			for (unsigned k = 0; k < cmd.ElemCount; ++k) {
				uint32_t v = idx[k];
				if (v < lo)
					lo = v;
				if (v > hi)
					hi = v;
			}
			if (lo > hi || first + hi >= g_vtx.size())
				continue;
			d->data[0] = &g_vtx[first + lo];
			d->size[0] = (hi - lo + 1) * (uint32_t)sizeof(Vtx);
			d->indices = idx;
			d->index_size = sizeof(ImDrawIdx);
			d->count = cmd.ElemCount / 3;
			d->u.vofs = -(int32_t)lo;
			d->vertex_start = 0;
			gfx_draw(d);
		}
	}
	(void)w, (void)h;
}

/* --- the frame ------------------------------------------------------------ */

static int g_in_frame, g_in_present, g_up, g_stopped;
static int g_imgui_dirty =
	1; /* last ImGui frame had geometry or held capture */
static int g_imgui_active; /* ImGui is live and draining input events */
static int g_has_objects, g_has_d3d, g_has_imgui;
/* Per draw layer (xi_gui_d3d_layer): set up for this frame yet. */
static int g_d3d_reset[3];
static uint32_t g_frame_w, g_frame_h;
static float g_last_mouse_x, g_last_mouse_y;
static int g_have_mouse;
static ImGuiErrorRecoveryState g_recover;
static ImGuiErrorRecoveryState g_addon_state;
static ImDrawList *g_objects; /* text objects and primitives, drawn under ImGui */

static void begin_imgui_frame(uint32_t w, uint32_t h);

extern "C" int xi_gui_in_frame(void)
{
	if (!g_stopped && g_in_present && !g_in_frame && g_frame_w &&
	    g_frame_h) {
		begin_imgui_frame(g_frame_w, g_frame_h);
		ImGui::ErrorRecoveryStoreState(&g_addon_state);
	}
	return g_in_frame;
}

static int has_visible_objects(void)
{
	for (const XiText *t : g_texts)
		if (t->visible && !t->text.empty())
			return 1;
	for (const XiPrim *p : g_prims)
		if (p->visible)
			return 1;
	return 0;
}

/*
 * The addons' Direct3D draws this frame (sprites, DrawPrimitiveUP, ID3DXFont)
 * and the mods' (host/svc/draw.h), by layer: under everything the addons
 * draw, among the addons' Direct3D draws, and over the addons' windows.
 * g_d3d is the layer being drawn to.
 */
static ImDrawList *g_layer[3], *g_d3d;
static int g_cur;
static uint32_t g_d3d_frame;

/* One draw list on its own, framed as ImDrawData frames it. */
static void render_list(ImDrawList *dl, uint32_t w, uint32_t h)
{
	ImDrawData dd;
	ImDrawList *lists[1] = { dl };
	dd.Valid = true;
	dd.CmdListsCount = 1;
	dd.CmdLists.Data = lists;
	dd.CmdLists.Size = dd.CmdLists.Capacity = 1;
	dd.DisplayPos = ImVec2(0, 0);
	dd.DisplaySize = ImVec2((float)w, (float)h);
	dd.FramebufferScale = ImGui::GetIO().DisplayFramebufferScale;
	render_draw_data(&dd, w, h);
	dd.CmdLists.Data = NULL;
	dd.CmdLists.Size = dd.CmdLists.Capacity = 0;
}

static void flush_atlas_textures(void)
{
	ImFontAtlas *atlas = ImGui::GetIO().Fonts;

	if (!atlas)
		return;
	for (ImTextureData *td : atlas->TexList)
		if (td->Status != ImTextureStatus_OK)
			update_texture(td);
}
static void panel_render(GfxTex *bb);

static void overlay(GfxTex *bb, uint32_t w, uint32_t h)
{
	if (!g_up)
		return;
	int has_obj = g_has_objects && g_objects && g_objects->CmdBuffer.Size;
	int has[3];

	for (int i = 0; i < 3; ++i)
		has[i] = g_has_d3d && g_layer[i] && g_d3d_reset[i] &&
			 (g_layer[i]->CmdBuffer.Size > 1 ||
			  g_layer[i]->CmdBuffer[0].ElemCount);
	ImDrawData *dd = g_has_imgui ? ImGui::GetDrawData() : NULL;
	int has_im = dd && dd->CmdListsCount > 0 && dd->TotalVtxCount > 0;
	if (!has_obj && !has[0] && !has[1] && !has[2] && !has_im) {
		panel_render(bb); /* the touch panel's band draws into its own target */
		return;
	}
	flush_atlas_textures();
	gfx_set_targets(bb, 0, 0, NULL);
	draw_setup(w, h);
	/*
	 * Before a character is loaded (modern_pregame) the addons' drawing over
	 * the game is left out in either mode; they still run. The Gamepad
	 * window (F12) still shows when opened.
	 */
	if (modern_pregame() && !modern_pad_window()) {
		panel_render(bb);
		return;
	}
	/* The bottom layer, then text objects and primitives in order. */
	if (has[0]) {
		render_list(g_layer[0], w, h);
		draw_setup(w, h); /* its blend states undone */
	}
	if (has_obj)
		render_list(g_objects, w, h);
	/* Then the addons' Direct3D draws (d3d_ffi.c), in call order. */
	if (has[1]) {
		render_list(g_layer[1], w, h);
		draw_setup(w, h);
	}
	if (has_im)
		render_draw_data(dd, w, h);
	if (has[2]) {
		draw_setup(w, h);
		render_list(g_layer[2], w, h);
	}
	panel_render(bb); /* the touch panel's band (iOS), into its own target */
}

/*
 * Ashita's fonts: built-in Agave at 18 (the default), 24 and 32 pixels. Each
 * has Font Awesome 6's regular, brands and solid icons merged in, for the
 * addons' ICON_FA_* strings.
 */
static ImFont *add_ashita_fonts(ImFontAtlas *atlas)
{
	size_t n;
	const char *agave = xi_embedded("font/Agave-Regular", &n);
	if (!agave)
		return atlas->AddFontDefault();
	ImFont *first = NULL;
	static const float SIZES[] = { 18.0f, 24.0f, 32.0f };
	for (float size : SIZES) {
		ImFontConfig cfg;
		cfg.FontDataOwnedByAtlas = false;
		ImFont *f = atlas->AddFontFromMemoryTTF((void *)agave, (int)n,
							size, &cfg);
		if (!first)
			first = f;
		static const struct {
			const char *name;
			ImWchar lo, hi;
		} ICONS[] = { { "font/fa-regular-400", 0xe005, 0xf8ff },
			      { "font/fa-brands-400", 0xe007, 0xf8e8 },
			      { "font/fa-solid-900", 0xe005, 0xf8ff } };
		for (auto &ic : ICONS) {
			size_t in;
			const char *data = xi_embedded(ic.name, &in);
			if (!data)
				continue;
			static ImWchar ranges[3][3];
			ImWchar *r = ranges[&ic - ICONS];
			r[0] = ic.lo, r[1] = ic.hi, r[2] = 0;
			ImFontConfig mc;
			mc.MergeMode = true;
			mc.FontDataOwnedByAtlas = false;
			mc.GlyphMinAdvanceX = size;
			mc.GlyphRanges = r;
			atlas->AddFontFromMemoryTTF((void *)data, (int)in, size,
						    &mc);
		}
	}
	return first;
}

/*
 * ImGui's recoverable errors, where it repaired an addon's misuse. Each is
 * logged once, against the addon.
 */
static void imgui_error(ImGuiContext *, void *, const char *msg)
{
	Addon *a = xi_current();
	char key[300];
	snprintf(key, sizeof key, "imgui-error %s %s", a ? a->name : "?", msg);
	xi_log_once(key, "ImGui%s%s: %s", a ? " in " : "", a ? a->name : "",
		    msg);
}

extern "C" void xi_gui_init(void)
{
	IMGUI_CHECKVERSION();
	ImGui::CreateContext();
	GImGui->ErrorCallback = imgui_error;
	ImGuiIO &io = ImGui::GetIO();
	io.BackendRendererName = "xi-on-anything-gfx";
	io.BackendPlatformName = "xi-on-anything-sdl3";
	io.BackendFlags |= ImGuiBackendFlags_RendererHasTextures |
			   ImGuiBackendFlags_RendererHasVtxOffset;
	/*
	 * No keyboard navigation. With it, any focused window (one clicked, or
	 * just shown) wants the whole keyboard, and the arrows, Enter and Space
	 * the game also gets would work its widgets. ImGui has the keyboard
	 * only while a widget is active (a text field) or a modal is open.
	 */
	io.ConfigFlags |= ImGuiConfigFlags_DockingEnable;
	static std::string ini;
	ini = std::string(xi_data_dir()) + "imgui.ini";
	io.IniFilename = ini.c_str();
	io.ConfigErrorRecovery = true;
	io.ConfigErrorRecoveryEnableAssert =
		false; /* an addon's misuse is logged, never fatal */
	io.ConfigErrorRecoveryEnableDebugLog =
		false; /* logged once per addon instead (xi_gui_addon_end) */
	io.ConfigErrorRecoveryEnableTooltip = false;
	ImGui::StyleColorsDark();
	g_default_font = add_ashita_fonts(io.Fonts);
	overlay_add(OVERLAY_ORDER_ADDONS, "addons", overlay);
	xi_paths_font_map(xi_gui_windows_font);
}

static void ensure_up(void)
{
	if (g_up)
		return;
	if (!xi_headless) {
		g_white =
			gfx_tex_create(GFX_TEX_2D, 21, 1, 1, 1, GFX_USE_SAMPLE);
		uint32_t px = 0xFFFFFFFFu;
		gfx_tex_upload(g_white, 0, 0, &px, 4);
	}
	g_objects = IM_NEW(ImDrawList)(ImGui::GetDrawListSharedData());
	for (ImDrawList *&l : g_layer)
		l = IM_NEW(ImDrawList)(ImGui::GetDrawListSharedData());
	g_d3d = g_layer[g_cur];
	g_up = 1;
}

static int g_close_popups;

static void begin_imgui_frame(uint32_t w, uint32_t h)
{
	ensure_up();
	ImGuiIO &io = ImGui::GetIO();
	if (!g_imgui_active) {
		io.ClearEventsQueue();
		io.ClearInputKeys();
		io.ClearInputMouse();
		io.AddMousePosEvent(g_have_mouse ? g_last_mouse_x : -FLT_MAX,
				    g_have_mouse ? g_last_mouse_y : -FLT_MAX);
	}
	/*
	 * w x h are the addons' pixels. Each is xi_ui_scale() back buffer
	 * pixels, so ImGui's text is made at that density (crisp, not
	 * stretched) and everything drawn is scaled up by it.
	 */
	float s = xi_ui_scale();
	io.DisplaySize = ImVec2((float)w, (float)h);
	io.DisplayFramebufferScale = ImVec2(s, s);
	static uint64_t last;
	uint64_t now = rt_monotonic_ns();
	io.DeltaTime = (g_imgui_active && last) ? (float)((now - last) / 1e9) :
						  1.0f / 60.0f;
	if (io.DeltaTime <= 0)
		io.DeltaTime = 1.0f / 60.0f;
	last = now;
	io.ConfigFlags &=
		~ImGuiConfigFlags_NavEnableKeyboard; /* even an addon's */
	art_old_free(); /* the last frame is drawn: the old skin's pictures can go (xi_gui_set_skin) */
	xi_cjk_attach(io.Fonts); /* the fonts addons loaded */
	ImGui::NewFrame();
	if (g_close_popups) /* Escape (xi_gui_key) */
		ImGui::ClosePopupsExceptModals(), g_close_popups = 0;
	ImGui::ErrorRecoveryStoreState(&g_recover);
	g_in_frame = 1;
}

extern "C" void xi_gui_begin(uint32_t w, uint32_t h)
{
	if (!w || !h)
		return;
	g_frame_w = w;
	g_frame_h = h;
	g_in_present = 1;
	++g_d3d_frame;
	memset(g_d3d_reset, 0, sizeof(g_d3d_reset));
	g_has_d3d = 0;
	if (!modern_pad_window() && !mods_any_settings_shown() &&
	    !xi_any_imgui_listener() && !has_visible_objects() &&
	    !g_imgui_dirty && !mods_wants_draw()) {
		g_has_imgui = 0;
		g_has_objects = 0;
		g_imgui_active = 0;
		return;
	}
	begin_imgui_frame(w, h);
}

/*
 * Wraps each addon's drawing event. Anything it leaves open (a Begin without
 * its End, a style pushed and never popped) is closed before the next addon
 * draws, and logged once against it.
 */
extern "C" void xi_gui_addon_begin(void)
{
	if (g_in_frame)
		ImGui::ErrorRecoveryStoreState(&g_addon_state);
}

extern "C" void xi_gui_addon_end(Addon *a)
{
	if (!g_in_frame)
		return;
	ImGuiContext &g = *GImGui;
	int windows =
		g.CurrentWindowStack.Size - g_addon_state.SizeOfWindowStack;
	int ids = g.CurrentWindow ? g.CurrentWindow->IDStack.Size -
					    g_addon_state.SizeOfIDStack :
				    0;
	int styles = g.StyleVarStack.Size - g_addon_state.SizeOfStyleVarStack;
	int colors = g.ColorStack.Size - g_addon_state.SizeOfColorStack;
	if (windows || ids || styles || colors) {
		char key[128];
		snprintf(key, sizeof key, "imgui-unbalanced %s",
			 a ? a->name : "?");
		xi_log_once(
			key,
			"%s left ImGui unbalanced (windows %d, ids %d, style vars %d, colours %d): closed",
			a ? a->name : "?", windows, ids, styles, colors);
		ImGui::ErrorRecoveryTryToRecoverState(&g_addon_state);
	}
}

/*
 * This frame's text objects and primitives, in creation order. Built before
 * ImGui renders, so a new glyph size they ask for is baked into the atlas this
 * frame.
 */
static int build_objects(void)
{
	g_objects->_ResetForNewFrame();
	struct Item {
		uint64_t order;
		XiText *t;
		XiPrim *p;
	};
	static std::vector<Item> items;
	items.clear();
	for (XiText *t : g_texts)
		if (t->visible && !t->text.empty())
			items.push_back({ (uint64_t)!!t->above << 32 | t->order,
					  t, NULL });
	for (XiPrim *p : g_prims)
		if (p->visible)
			items.push_back({ p->order, NULL, p });
	if (items.empty())
		return 0;
	g_objects->PushClipRect(ImVec2(0, 0), ImGui::GetIO().DisplaySize);
	g_objects->PushTexture(ImGui::GetIO().Fonts->TexRef);
	if (items.size() > 1)
		std::sort(items.begin(), items.end(),
			  [](const Item &a, const Item &b) {
				  return a.order < b.order;
			  });
	for (const Item &it : items)
		if (it.t)
			draw_text(g_objects, it.t);
		else
			draw_prim(g_objects, it.p);
	return g_objects->VtxBuffer.Size > 0;
}

/*
 * The Gamepad window (F12 on a client without Config > Advanced,
 * host/modern.c). Each row is a game function or a stick axis. Its button or
 * axis is picked from a list, or by Record, which takes the next button pressed
 * on the controller. Every change is saved and applied at once.
 */
/* The mods' drawing (host/mods), over the addons'. */
extern "C" void xi_gui_mods(void)
{
	if (!mods_wants_draw())
		return;
	if (!g_in_frame) {
		if (!g_frame_w || !g_frame_h)
			return;
		begin_imgui_frame(g_frame_w, g_frame_h);
	}
	ImGuiIO &io = ImGui::GetIO();
	mods_draw(io.DisplaySize.x, io.DisplaySize.y);
}

/* The native mods' settings windows (modwin.cpp). */
extern "C" void xi_gui_mod_settings(void)
{
	if (!mods_any_settings_shown()) {
		mods_keep_out(NULL, 0);
		return;
	}
	if (!g_in_frame) {
		if (!g_frame_w || !g_frame_h)
			return;
		begin_imgui_frame(g_frame_w, g_frame_h);
	}
	modwin_draw();
}

extern "C" void xi_gui_gamepad(void)
{
	if (!modern_pad_window())
		return;
	if (!g_in_frame) {
		if (!g_frame_w || !g_frame_h)
			return;
		begin_imgui_frame(g_frame_w, g_frame_h);
	}
	modern_pad_window_frame();
	ImGuiIO &io = ImGui::GetIO();
	ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x * 0.5f,
				       io.DisplaySize.y * 0.5f),
				ImGuiCond_Appearing, ImVec2(0.5f, 0.5f));
	bool open = true;
	if (ImGui::Begin("Gamepad##xi_gamepad", &open,
			 ImGuiWindowFlags_NoCollapse |
				 ImGuiWindowFlags_AlwaysAutoResize)) {
		const char *dev = modern_pad_device();
		int rec = modern_pad_recording();
		if (!dev)
			ImGui::TextColored(ImVec4(1.0f, 0.6f, 0.4f, 1.0f),
					   "No controller connected.");
		else
			ImGui::TextDisabled("%s", dev);
		int kind;
		const char *help;
		if (rec >= 0)
			ImGui::TextColored(
				ImVec4(1.0f, 0.85f, 0.3f, 1.0f),
				"%s: press it on the controller. Escape cancels.",
				modern_pad_row(rec, &kind, &help));
		else
			ImGui::TextDisabled(
				"Record, then press the button. F12 or Escape closes.");
		if (ImGui::BeginTable("rows", 3,
				      ImGuiTableFlags_SizingFixedFit)) {
			ImGui::TableSetupColumn(
				"function", ImGuiTableColumnFlags_WidthFixed,
				190.0f);
			ImGui::TableSetupColumn(
				"button", ImGuiTableColumnFlags_WidthFixed,
				150.0f);
			ImGui::TableSetupColumn(
				"actions", ImGuiTableColumnFlags_WidthFixed);
			for (int i = 0;; ++i) {
				const char *label =
					modern_pad_row(i, &kind, &help);
				if (!label)
					break;
				ImGui::TableNextRow();
				ImGui::TableSetColumnIndex(0);
				if (!kind) {
					ImGui::Dummy(ImVec2(0, 4));
					ImGui::TextColored(ImVec4(0.6f, 0.75f,
								  1.0f, 1.0f),
							   "%s", label);
					continue;
				}
				ImGui::PushID(i);
				ImGui::AlignTextToFramePadding();
				ImGui::TextUnformatted(label);
				if (help && *help && ImGui::IsItemHovered())
					ImGui::SetTooltip("%s", help);
				ImGui::TableSetColumnIndex(1);
				if (kind == 3) {
					if (ImGui::Button("Reset"))
						modern_pad_set(i, 0);
					ImGui::PopID();
					continue;
				}
				ImGui::SetNextItemWidth(-FLT_MIN);
				int cur = modern_pad_get(i);
				if (ImGui::BeginCombo(
					    "##v", rec == i ?
							   "..." :
							   modern_pad_choice(
								   i, cur))) {
					for (int c = 0,
						 n = modern_pad_choices(i);
					     c < n; ++c)
						if (ImGui::Selectable(
							    modern_pad_choice(
								    i, c),
							    c == cur))
							modern_pad_set(i, c);
					ImGui::EndCombo();
				}
				ImGui::TableSetColumnIndex(2);
				if (ImGui::Button(rec == i ? "Cancel" :
							     "Record"))
					modern_pad_record(rec == i ? -1 : i);
				ImGui::SameLine();
				if (ImGui::Button("Clear"))
					modern_pad_set(i, 0);
				ImGui::PopID();
			}
			ImGui::EndTable();
		}
	}
	ImGui::End();
	if (!open)
		modern_pad_window_set(0);
}

extern "C" void xi_gui_end(void)
{
	g_in_present = 0;
	if (!g_in_frame && has_visible_objects() && g_frame_w && g_frame_h)
		begin_imgui_frame(g_frame_w, g_frame_h);
	if (!g_in_frame) {
		g_has_imgui = 0;
		g_has_objects = 0;
		return;
	}
	/*
	 * Close whatever an addon left open (a Begin without its End, a push
	 * never popped) and log the error, so the frame ends cleanly.
	 */
	ImGui::ErrorRecoveryTryToRecoverState(&g_recover);
	g_has_objects = build_objects();
	ImGui::Render();
	g_in_frame = 0;
	ImDrawData *dd = ImGui::GetDrawData();
	if (dd && dd->Textures)
		for (ImTextureData *td : *dd->Textures)
			if (td->Status != ImTextureStatus_OK)
				update_texture(td);
	g_has_imgui = dd && dd->CmdListsCount > 0 && dd->TotalVtxCount > 0;
	ImGuiIO &io = ImGui::GetIO();
	g_imgui_dirty = g_has_imgui || g_has_objects || io.WantCaptureMouse ||
			io.WantCaptureKeyboard || io.WantTextInput ||
			(GImGui && GImGui->OpenPopupStack.Size > 0);
	g_imgui_active = g_imgui_dirty || xi_any_imgui_listener() ||
			 modern_pad_window() || mods_any_settings_shown() ||
			 mods_wants_draw();
}

/* --- input ---------------------------------------------------------------- */

static ImGuiKey imgui_key(SDL_Scancode sc)
{
	if (sc >= SDL_SCANCODE_A && sc <= SDL_SCANCODE_Z)
		return (ImGuiKey)(ImGuiKey_A + (sc - SDL_SCANCODE_A));
	if (sc >= SDL_SCANCODE_1 && sc <= SDL_SCANCODE_9)
		return (ImGuiKey)(ImGuiKey_1 + (sc - SDL_SCANCODE_1));
	if (sc >= SDL_SCANCODE_F1 && sc <= SDL_SCANCODE_F12)
		return (ImGuiKey)(ImGuiKey_F1 + (sc - SDL_SCANCODE_F1));
	switch (sc) {
	case SDL_SCANCODE_0:
		return ImGuiKey_0;
	case SDL_SCANCODE_RETURN:
		return ImGuiKey_Enter;
	case SDL_SCANCODE_ESCAPE:
		return ImGuiKey_Escape;
	case SDL_SCANCODE_BACKSPACE:
		return ImGuiKey_Backspace;
	case SDL_SCANCODE_TAB:
		return ImGuiKey_Tab;
	case SDL_SCANCODE_SPACE:
		return ImGuiKey_Space;
	case SDL_SCANCODE_MINUS:
		return ImGuiKey_Minus;
	case SDL_SCANCODE_EQUALS:
		return ImGuiKey_Equal;
	case SDL_SCANCODE_LEFTBRACKET:
		return ImGuiKey_LeftBracket;
	case SDL_SCANCODE_RIGHTBRACKET:
		return ImGuiKey_RightBracket;
	case SDL_SCANCODE_BACKSLASH:
		return ImGuiKey_Backslash;
	case SDL_SCANCODE_SEMICOLON:
		return ImGuiKey_Semicolon;
	case SDL_SCANCODE_APOSTROPHE:
		return ImGuiKey_Apostrophe;
	case SDL_SCANCODE_GRAVE:
		return ImGuiKey_GraveAccent;
	case SDL_SCANCODE_COMMA:
		return ImGuiKey_Comma;
	case SDL_SCANCODE_PERIOD:
		return ImGuiKey_Period;
	case SDL_SCANCODE_SLASH:
		return ImGuiKey_Slash;
	case SDL_SCANCODE_CAPSLOCK:
		return ImGuiKey_CapsLock;
	case SDL_SCANCODE_INSERT:
		return ImGuiKey_Insert;
	case SDL_SCANCODE_HOME:
		return ImGuiKey_Home;
	case SDL_SCANCODE_PAGEUP:
		return ImGuiKey_PageUp;
	case SDL_SCANCODE_DELETE:
		return ImGuiKey_Delete;
	case SDL_SCANCODE_END:
		return ImGuiKey_End;
	case SDL_SCANCODE_PAGEDOWN:
		return ImGuiKey_PageDown;
	case SDL_SCANCODE_RIGHT:
		return ImGuiKey_RightArrow;
	case SDL_SCANCODE_LEFT:
		return ImGuiKey_LeftArrow;
	case SDL_SCANCODE_DOWN:
		return ImGuiKey_DownArrow;
	case SDL_SCANCODE_UP:
		return ImGuiKey_UpArrow;
	case SDL_SCANCODE_KP_ENTER:
		return ImGuiKey_KeypadEnter;
	case SDL_SCANCODE_LCTRL:
		return ImGuiKey_LeftCtrl;
	case SDL_SCANCODE_LSHIFT:
		return ImGuiKey_LeftShift;
	case SDL_SCANCODE_LALT:
		return ImGuiKey_LeftAlt;
	case SDL_SCANCODE_LGUI:
		return ImGuiKey_LeftSuper;
	case SDL_SCANCODE_RCTRL:
		return ImGuiKey_RightCtrl;
	case SDL_SCANCODE_RSHIFT:
		return ImGuiKey_RightShift;
	case SDL_SCANCODE_RALT:
		return ImGuiKey_RightAlt;
	case SDL_SCANCODE_RGUI:
		return ImGuiKey_RightSuper;
	default:
		return ImGuiKey_None;
	}
}

/*
 * Shift + left drag moves a text object or primitive that can take focus and is
 * not locked, as Ashita's font objects move.
 */
static XiText *g_drag_text;
static XiPrim *g_drag_prim;
static float g_drag_dx, g_drag_dy;

static int drag(int msg, int x, int y)
{
	if (msg == 0x201 && (SDL_GetModState() & SDL_KMOD_SHIFT)) {
		for (size_t i = g_texts.size(); i-- > 0;) {
			XiText *t = g_texts[i];
			if (!t->visible || t->locked || !t->can_focus ||
			    t->parent)
				continue;
			float w = t->ext_w, h = t->ext_h, ox, oy;
			text_origin(t, w, h, &ox, &oy, 0);
			if (x >= ox && y >= oy && x < ox + w && y < oy + h) {
				g_drag_text = t, g_drag_dx = x - t->x,
				g_drag_dy = y - t->y;
				return 1;
			}
		}
		for (size_t i = g_prims.size(); i-- > 0;) {
			XiPrim *p = g_prims[i];
			if (!p->visible || p->locked || !p->can_focus)
				continue;
			if (x >= p->x && y >= p->y &&
			    x < p->x + p->w * p->scale_x &&
			    y < p->y + p->h * p->scale_y) {
				g_drag_prim = p, g_drag_dx = x - p->x,
				g_drag_dy = y - p->y;
				return 1;
			}
		}
	}
	if (msg == 0x200 && (g_drag_text || g_drag_prim)) {
		if (g_drag_text)
			g_drag_text->x = x - g_drag_dx,
			g_drag_text->y = y - g_drag_dy;
		if (g_drag_prim)
			g_drag_prim->x = x - g_drag_dx,
			g_drag_prim->y = y - g_drag_dy;
		return 1;
	}
	if (msg == 0x202 && (g_drag_text || g_drag_prim)) {
		g_drag_text = NULL, g_drag_prim = NULL;
		return 1;
	}
	return 0;
}

extern "C" int xi_gui_mouse(int msg, int x, int y, int delta)
{
	g_last_mouse_x = (float)x;
	g_last_mouse_y = (float)y;
	g_have_mouse = 1;
	if (!ImGui::GetCurrentContext())
		return 0;
	if (!g_imgui_active && !g_in_frame)
		return drag(msg, x, y);
	ImGuiIO &io = ImGui::GetIO();
	io.AddMousePosEvent((float)x, (float)y);
	/*
	 * WantCaptureMouse comes from the last frame's mouse position. A press
	 * or wheel turn right after moving onto a window would go to the game,
	 * so also test the point against the windows.
	 */
	ImGuiWindow *over = NULL, *under_moving = NULL;
	if (msg != 0x200)
		ImGui::FindHoveredWindowEx(ImVec2((float)x, (float)y), true,
					   &over, &under_moving);
	int want = io.WantCaptureMouse || over != NULL;
	int taken = 0;
	switch (msg) {
	case 0x201:
	case 0x202:
		io.AddMouseButtonEvent(0, msg == 0x201);
		taken = want;
		break;
	case 0x204:
	case 0x205:
		io.AddMouseButtonEvent(1, msg == 0x204);
		taken = want;
		break;
	case 0x207:
	case 0x208:
		io.AddMouseButtonEvent(2, msg == 0x207);
		taken = want;
		break;
	case 0x20A:
		io.AddMouseWheelEvent(0, delta / 120.0f);
		taken = want;
		break;
	default:
		break;
	}
	if (drag(msg, x, y))
		taken = 1;
	return taken;
}

extern "C" int xi_gui_key(uint32_t scancode, int down, uint32_t dik)
{
	(void)dik;
	if (!ImGui::GetCurrentContext() || (!g_imgui_active && !g_in_frame))
		return 0;
	ImGuiIO &io = ImGui::GetIO();
	SDL_Keymod m = SDL_GetModState();
	io.AddKeyEvent(ImGuiMod_Ctrl, (m & SDL_KMOD_CTRL) != 0);
	io.AddKeyEvent(ImGuiMod_Shift, (m & SDL_KMOD_SHIFT) != 0);
	io.AddKeyEvent(ImGuiMod_Alt, (m & SDL_KMOD_ALT) != 0);
	io.AddKeyEvent(ImGuiMod_Super, (m & SDL_KMOD_GUI) != 0);
	int want = io.WantCaptureKeyboard || io.WantTextInput;
	ImGuiKey k = imgui_key((SDL_Scancode)scancode);
	/*
	 * Tab belongs to the game (targeting) unless ImGui has the keyboard. If
	 * ImGui also got it, Tab would move into the focused window's first
	 * text field and take the keyboard from there.
	 */
	if (k != ImGuiKey_None && (want || k != ImGuiKey_Tab || !down))
		io.AddKeyEvent(k, down != 0);
	/*
	 * Escape closes an open popup (a combo's list, a context menu), as
	 * keyboard navigation would.
	 */
	if (!want && down && k == ImGuiKey_Escape &&
	    GImGui->OpenPopupStack.Size > 0)
		return g_close_popups = 1;
	return want;
}

/*
 * The game's window gained or lost focus. On losing it, ImGui releases the keys
 * and buttons it holds, since the releases may never come, and a Shift drag
 * ends.
 */
extern "C" void xi_gui_focus(int on)
{
	if (!on)
		g_drag_text = NULL, g_drag_prim = NULL;
	if (!ImGui::GetCurrentContext() || (!g_imgui_active && !g_in_frame))
		return;
	ImGui::GetIO().AddFocusEvent(on != 0);
}

/*
 * The mouse left the game's window. No window of ours is under it, so the press
 * that brings focus back belongs to the game. Otherwise WantCaptureMouse would
 * keep the answer for the last position. Skipped while a button is held, so a
 * drag continues outside (a slider would jump to its end).
 */
extern "C" void xi_gui_mouse_leave(void)
{
	g_have_mouse = 0;
	if (ImGui::GetCurrentContext() && (g_imgui_active || g_in_frame) &&
	    !ImGui::IsAnyMouseDown())
		ImGui::GetIO().AddMousePosEvent(-FLT_MAX, -FLT_MAX);
}

extern "C" int xi_gui_text(const char *utf8)
{
	if (!ImGui::GetCurrentContext() || (!g_imgui_active && !g_in_frame))
		return 0;
	ImGuiIO &io = ImGui::GetIO();
	if (!io.WantTextInput)
		return 0;
	io.AddInputCharactersUTF8(utf8);
	return 1;
}

extern "C" int xi_gui_wants_keyboard(void)
{
	return (g_imgui_active || g_in_frame) && ImGui::GetCurrentContext() &&
	       ImGui::GetIO().WantCaptureKeyboard;
}
extern "C" int xi_gui_wants_mouse(void)
{
	return (g_imgui_active || g_in_frame) && ImGui::GetCurrentContext() &&
	       ImGui::GetIO().WantCaptureMouse;
}

extern "C" void xi_gui_stop(void)
{
	g_stopped = 1;
	g_up = 0;
	g_in_frame = 0;
	g_in_present = 0;
	g_imgui_dirty = 0;
	g_imgui_active = 0;
	g_has_objects = 0;
	g_has_d3d = 0;
	g_has_imgui = 0;
	memset(g_d3d_reset, 0, sizeof(g_d3d_reset));
}

static void panel_free_owned(Addon *a);

extern "C" void xi_gui_free_owned(Addon *a)
{
	panel_free_owned(a);
	for (size_t i = 0; i < g_texts.size();)
		if (g_texts[i]->owner == a) {
			delete g_texts[i];
			g_texts.erase(g_texts.begin() + (long)i);
		} else
			++i;
	for (size_t i = 0; i < g_prims.size();)
		if (g_prims[i]->owner == a) {
			delete g_prims[i];
			g_prims.erase(g_prims.begin() + (long)i);
		} else
			++i;
	std::vector<XiTex *> owned;
	for (auto &kv : g_tex)
		if (kv.second->owner == a)
			owned.push_back(kv.second);
	for (XiTex *t : owned)
		tex_free(t);
	if (g_drag_text && !text_of(g_drag_text->id))
		g_drag_text = NULL;
}

/* --- Direct3D from addons (d3d_ffi.c) ------------------------------------- */

/*
 * Addons' IDirect3DTexture8 objects are gui textures. The id is the low 32
 * bits of the object's address, which is what
 * `tonumber(ffi.cast('uint32_t', tex))` hands ImGui. d3d_ffi.c picks
 * addresses that cannot be a small id.
 *
 * Their draws go into one list, in call order: ID3DXSprite,
 * DrawPrimitiveUP, ID3DXFont, and font objects or primitives an addon
 * renders by hand. The list is drawn after the text objects and primitives
 * and before ImGui.
 */

extern "C" int xi_gui_d3d_texture_new(uint32_t id, int w, int h)
{
	if (!id || g_tex.count(id) || w <= 0 || h <= 0)
		return 0;
	XiTex *t = new XiTex();
	t->id = id;
	t->w = w, t->h = h;
	t->owner = xi_current();
	t->gpu = xi_headless ? NULL :
			       gfx_tex_create(GFX_TEX_2D, 21 /* A8R8G8B8 */,
					      (uint32_t)w, (uint32_t)h, 1,
					      GFX_USE_SAMPLE);
	g_tex[id] = t;
	return 1;
}

extern "C" void xi_gui_d3d_texture_upload(uint32_t id, const uint8_t *bgra,
					  int x, int y, int w, int h, int pitch)
{
	XiTex *t = tex_of(id);
	if (!t || !t->gpu || w <= 0 || h <= 0)
		return;
	if (x == 0 && y == 0 && w == t->w && h == t->h)
		gfx_tex_upload(t->gpu, 0, 0, bgra, (uint32_t)pitch);
	else
		gfx_tex_upload_rect(t->gpu, 0, 0, (uint32_t)x, (uint32_t)y,
				    (uint32_t)w, (uint32_t)h, bgra,
				    (uint32_t)pitch);
}

/* Free a texture d3d_ffi.c made. Its ids are never ImGui's own. */
extern "C" void xi_gui_d3d_texture_free(uint32_t id)
{
	XiTex *t = tex_of(id);
	if (t && (t->owner || id >= 0x01000000u))
		tex_free(t);
}

extern "C" int xi_gui_d3d_texture_exists(uint32_t id)
{
	return tex_of(id) != NULL;
}

extern "C" uint32_t xi_gui_d3d_frame(void)
{
	return g_d3d_frame;
}

/*
 * The blend state a run of draws asks for: (enable << 16) | (src << 8) | dst,
 * as D3DBLEND values.
 */
#define D3D_BLEND_DEFAULT ((1u << 16) | (5u << 8) | 6u)
static uintptr_t g_d3d_blend = D3D_BLEND_DEFAULT, g_layer_blend[3];

static void set_blend(const ImDrawList *, const ImDrawCmd *cmd)
{
	uintptr_t b = (uintptr_t)cmd->UserCallbackData;
	g_gd.pipe.blend = (uint8_t)((b >> 16) & 1);
	g_gd.pipe.src = (uint8_t)((b >> 8) & 0xFF);
	g_gd.pipe.dst = (uint8_t)(b & 0xFF);
	g_gd.pipe.op = 1;
}

extern "C" void xi_gui_blend(ImDrawList *dl, int src, int dst)
{
	dl->AddCallback(set_blend,
			(void *)(uintptr_t)(1u << 16 | (uint32_t)src << 8 |
					    (uint32_t)dst));
}

static int d3d_ready(void)
{
	if (g_stopped || !ImGui::GetCurrentContext())
		return 0;
	ensure_up();
	if (!g_d3d)
		return 0;
	if (!g_d3d_reset[g_cur]) {
		ImGuiIO &io = ImGui::GetIO();
		if (g_frame_w && g_frame_h) {
			float s = xi_ui_scale();
			io.DisplaySize =
				ImVec2((float)g_frame_w, (float)g_frame_h);
			io.DisplayFramebufferScale = ImVec2(s, s);
		}
		g_d3d->_ResetForNewFrame();
		g_d3d->PushClipRect(ImVec2(0, 0), io.DisplaySize);
		g_d3d->PushTexture(io.Fonts->TexRef);
		g_d3d_blend = D3D_BLEND_DEFAULT;
		g_d3d_reset[g_cur] = 1;
	}
	g_has_d3d = 1;
	return 1;
}

static void d3d_blend(uintptr_t b)
{
	/*
	 * Each frame's list starts with the default state (render_list runs
	 * after draw_setup).
	 */
	if (g_d3d->CmdBuffer.Size <= 1 && g_d3d->CmdBuffer[0].ElemCount == 0)
		g_d3d_blend = D3D_BLEND_DEFAULT;
	if (b != g_d3d_blend) {
		g_d3d->AddCallback(set_blend, (void *)b);
		g_d3d_blend = b;
	}
}

extern "C" void xi_gui_d3d_layer(int layer)
{
	if (layer < 0 || layer > 2 || layer == g_cur)
		return;
	g_layer_blend[g_cur] = g_d3d_blend;
	g_cur = layer;
	g_d3d = g_layer[layer];
	g_d3d_blend = g_layer_blend[layer];
}

extern "C" void xi_gui_d3d_triangles(uint32_t tex, const XiD3DVert *v,
				     uint32_t n, int blend, int src, int dst)
{
	if (!d3d_ready() || n < 3)
		return;
	d3d_blend(((uintptr_t)(blend ? 1 : 0) << 16) |
		  ((uintptr_t)(src & 0xFF) << 8) | (uintptr_t)(dst & 0xFF));
	XiTex *t = tex ? tex_of(tex) : NULL;
	/* Untextured: use the atlas's white pixel. */
	ImTextureRef ref = t ? ImTextureRef((ImTextureID)t->id) :
			       ImGui::GetIO().Fonts->TexRef;
	ImVec2 white = ImGui::GetIO().Fonts->TexUvWhitePixel;
	g_d3d->PushTexture(ref);
	n -= n % 3;
	for (uint32_t done = 0; done < n;) {
		uint32_t k = n - done > 30000 ? 30000 : n - done;
		g_d3d->PrimReserve((int)k, (int)k);
		for (uint32_t i = 0; i < k; ++i) {
			const XiD3DVert &s = v[done + i];
			ImU32 c = (s.argb & 0xFF00FF00u) |
				  ((s.argb & 0xFFu) << 16) |
				  ((s.argb >> 16) & 0xFFu);
			g_d3d->PrimWriteIdx((ImDrawIdx)g_d3d->_VtxCurrentIdx);
			g_d3d->PrimWriteVtx(ImVec2(s.x, s.y),
					    t ? ImVec2(s.u, s.v) : white, c);
		}
		done += k;
	}
	g_d3d->PopTexture();
}

extern "C" int xi_gui_d3d_text(const char *family, float size, int bold,
			       int italic, const char *utf8, size_t len,
			       float x, float y, uint32_t argb, float *w,
			       float *h, int draw)
{
	if (!ImGui::GetCurrentContext())
		return 0;
	ImFont *f =
		font_for(family && *family ? family : "Arial", bold, italic);
	if (!f)
		return 0;
	std::string s(utf8, len);
	ImVec2 sz = f->CalcTextSizeA(size, FLT_MAX, 0.0f, s.c_str());
	if (w)
		*w = sz.x;
	if (h)
		*h = sz.y;
	if (draw && d3d_ready()) {
		d3d_blend(D3D_BLEND_DEFAULT);
		g_d3d->AddText(f, size, ImVec2(x, y), im_color(argb),
			       s.c_str());
	}
	return 1;
}

extern "C" void xi_gui_d3d_text_object(uint32_t id)
{
	XiText *t = text_of(id);
	if (t && d3d_ready() && !t->text.empty()) {
		d3d_blend(D3D_BLEND_DEFAULT);
		draw_text(g_d3d, t);
	}
}

extern "C" void xi_gui_d3d_prim_object(uint32_t id)
{
	XiPrim *p = prim_of(id);
	if (p && d3d_ready()) {
		d3d_blend(D3D_BLEND_DEFAULT);
		draw_prim(g_d3d, p);
	}
}

/* This frame's draw list, for tests: the number of commands and vertices. */
extern "C" void xi_gui_d3d_stats(uint32_t *cmds, uint32_t *verts)
{
	*cmds = (g_layer[1] && g_d3d_reset[1]) ?
			(uint32_t)g_layer[1]->CmdBuffer.Size :
			0;
	*verts = (g_layer[1] && g_d3d_reset[1]) ?
			 (uint32_t)g_layer[1]->VtxBuffer.Size :
			 0;
}

/*
 * A font family's file, found as the text objects find it (gdifont_ffi.c).
 * Returns 1 and the path, or 0.
 */
extern "C" int xi_gui_font_file(const char *family, int bold, int italic,
				char *out, size_t n)
{
	std::string p = font_file(family ? family : "", bold, italic);
	if (p.empty() || !n)
		return 0;
	snprintf(out, n, "%s", p.c_str());
	return 1;
}

/* --- the touch panel (iOS portrait: host/touch.c) ----------------------------------------------
 *
 * A band of the screen below the game and above the touch pad, for addons: a row of tabs (a page
 * each that addons add with xi.panel.page) and under it the page chosen. It has its own ImGui
 * context (the main one's fonts shared), so an addon draws into it with the same imgui calls it
 * uses over the game, inside its xi.panel page handler. It is drawn into its own render target at
 * the band's size in the drawable's pixels, opaque, and the Metal back end puts it in the band
 * (gfx_set_panel) before the touch controls. touch.c says where the band is (xi_panel_set_rect)
 * and hands it the fingers that land in it (xi_panel_touch). The pad is never covered. */

#include <atomic>
#include <mutex>
#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif
/* macOS: the panel is a window of its own beside the game's (host/bandwin.c), clicked with the mouse */
#if defined(__APPLE__) && TARGET_OS_OSX
#define PANEL_WINDOW 1
#else
#define PANEL_WINDOW 0
#endif

struct PanelPage {
	Addon *a;
	std::string name;
	int order;
};
struct PanelTouch {
	int kind; /* 0 move, 1 down, 2 up */
	float x, y;
};
static std::mutex
	g_panel_lock; /* the rectangle and the fingers: from touch.c's thread */
static struct {
	int x, y, w, h;
	float scale; /* the drawable's pixels a panel unit */
} g_panel_rect;
static std::vector<PanelTouch> g_panel_in;
static ImGuiContext *g_panel_ctx;
static std::vector<PanelPage> g_pages;
static std::atomic<int> g_npages; /* g_pages' size, for touch.c's thread */
static std::string g_panel_cur; /* the page shown (its name) */
static int g_panel_ready; /* this frame's panel is built: overlay() draws it */
static GfxTex *g_panel_tex;
static uint32_t g_panel_tw, g_panel_th;
static int g_panel_shown_x, g_panel_shown_y, g_panel_shown_w, g_panel_shown_h;
/* (visuals) Full UI's glass this frame (xi.panel.glass): rounded rects in the panel's points, clipped to the draw list's
 * clip rect when added; handed to the back end (gfx_set_glass) in drawable pixels by panel_render. The look (the theme's
 * blur in points, saturation, brightness) from xi.panel.glass_style; off (cfg) = none added */
struct PanelGlass {
	float x, y, w, h, r, a;
};
static std::vector<PanelGlass> g_glass;
static float g_glass_sigma = 22.0f, g_glass_sat = 1.9f, g_glass_bright = 0.92f;
static int g_glass_on = 1;
static float g_panel_scale_now = 1.0f;
static const uint32_t PANEL_BG = 0xFF121218u; /* ARGB: the pad's backdrop */

extern "C" void xi_panel_set_rect(int x, int y, int w, int h, float scale)
{
	std::lock_guard<std::mutex> g(g_panel_lock);
	g_panel_rect.x = x, g_panel_rect.y = y, g_panel_rect.w = w > 0 ? w : 0,
	g_panel_rect.h = h > 0 ? h : 0;
	g_panel_rect.scale = scale > 0 ? scale : 1.0f;
}

static struct {
	int x, y, w, h;
} g_panel_area; /* xi_panel_set_area: the band and the pad, the backdrop's picture laid over it */
/* (matte) the matte black pad's plate (host/fu_matte.h): the band's rows of it, so the band draws its part as gfx draws
 * the rest (ios_pad_plate); 0: the picture laid over the area whole, as crystal's */
#include "../fu_matte.h"
/* (matte) the turned strip's picture behind the band (ios_main.c's part of it): kept here, drawn across the panel */
static std::mutex g_backing_lock;
static std::vector<uint8_t> g_backing_px;
static int g_backing_w, g_backing_h, g_backing_gen;
extern "C" void xi_panel_set_backing(const unsigned char *rgba, int w, int h)
{
	std::lock_guard<std::mutex> g(g_backing_lock);
	if (rgba && w > 0 && h > 0)
		g_backing_px.assign(rgba, rgba + (size_t)w * h * 4), g_backing_w = w, g_backing_h = h;
	else
		g_backing_px.clear(), g_backing_w = g_backing_h = 0;
	++g_backing_gen;
}
extern "C" int xi_panel_strip(void);
/* xi.panel.strip_glass(): the turned strip's glass is drawn behind the band (the band draws no fill of its own) */
extern "C" int xi_panel_strip_glass(void)
{
	std::lock_guard<std::mutex> g(g_backing_lock);
	return g_backing_w > 0 && xi_panel_strip();
}
static float g_panel_plate_rows;
extern "C" void xi_panel_set_plate(float band_rows)
{
	std::lock_guard<std::mutex> g(g_panel_lock);
	g_panel_plate_rows = band_rows > 0 ? band_rows : 0.0f;
}
/* (matte) the quick keys' icons: a round picture at the left of a key whose slot's label has one (crystal/matte/
 * key_<label>.png, the label in lower case), drawn here with the plate; touch.c moves the key's name aside for it */
static struct {
	float cx[3], cy, r;
} g_panel_keys;
static std::atomic<int> g_panel_key_has[3];
static std::mutex g_key_icon_lock;
static std::string g_key_icon[4]; /* xi.panel.utility's slots' icon paths (lua_xi.c) */
extern "C" void xi_panel_util_icon(int i, const char *path)
{
	if (i < 0 || i >= 4)
		return;
	std::lock_guard<std::mutex> g(g_key_icon_lock);
	if (g_key_icon[i] != (path ? path : ""))
		g_key_icon[i] = path ? path : "";
}
/* a picture under the addons folder (path without ".png"; letters, digits, _ - / only, no ".."), kept; 0: none */
static uint32_t key_icon_tex(const std::string &path)
{
	static std::unordered_map<std::string, XiTex *> cache;
	if (path.empty() || path.size() > 120 || path[0] == '/' || path.find("..") != std::string::npos ||
	    path.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-/") != std::string::npos)
		return 0;
	auto it = cache.find(path);
	if (it != cache.end())
		return it->second ? it->second->id : 0;
	XiTex *t = NULL;
	const char *root = xi_kind_root(XI_KIND_ASHITA);
	if (root && *root) {
		int iw, ih, n;
		uint8_t *px = stbi_load((std::string(root) + "addons/" + path + ".png").c_str(), &iw, &ih, &n, 4);
		if (px) {
			t = tex_new(iw, ih, NULL);
			upload_rgba(t, px, 0, 0, iw, ih, iw * 4);
			stbi_image_free(px);
		}
	}
	cache[path] = t;
	return t ? t->id : 0;
}
extern "C" void xi_panel_set_keys(const float *cx, float cy, float r)
{
	std::lock_guard<std::mutex> g(g_panel_lock);
	for (int i = 0; i < 3; ++i)
		g_panel_keys.cx[i] = cx ? cx[i] : 0.0f;
	g_panel_keys.cy = cy, g_panel_keys.r = cx ? r : 0.0f;
}
extern "C" int xi_panel_key_icon(int slot)
{
	return slot >= 0 && slot < 3 ? (int)g_panel_key_has[slot] : 0;
}
extern "C" void xi_panel_set_area(int x, int y, int w, int h)
{
	std::lock_guard<std::mutex> g(g_panel_lock);
	g_panel_area.x = x, g_panel_area.y = y, g_panel_area.w = w > 0 ? w : 0,
	g_panel_area.h = h > 0 ? h : 0;
}

/* Full UI's floating layout: its elements' rects (xi.panel.hits) and the floating page (below) */
static std::mutex g_hit_lock;
static std::vector<ImVec4> g_hits; /* points, the panel's: x, y, w, h */
static ImVec4
	g_float_page; /* points; w 0: no page shown (the rect as seen: drawn scaled to it) */
static float g_float_page_s =
	1.0f; /* the page's scale: the job band lays out at w / s x h / s, shown at w x h */
/* a finger at x, y (the surface's pixels) on one of the floating layout's elements (any thread) */
extern "C" int xi_panel_hit(float x, float y)
{
	float px, py, sc;
	{
		std::lock_guard<std::mutex> g(g_panel_lock);
		px = (float)g_panel_rect.x, py = (float)g_panel_rect.y,
		sc = g_panel_rect.scale > 0.0f ? g_panel_rect.scale : 1.0f;
	}
	float u = (x - px) / sc, v = (y - py) / sc;
	std::lock_guard<std::mutex> g(g_hit_lock);
	auto in = [&](const ImVec4 &r) {
		return r.z > 0 && u >= r.x && v >= r.y && u < r.x + r.z &&
		       v < r.y + r.w;
	};
	if (in(g_float_page))
		return 1;
	for (const ImVec4 &r : g_hits)
		if (in(r))
			return 1;
	return 0;
}

extern "C" void xi_panel_touch(int kind, float x, float y)
{
	std::lock_guard<std::mutex> g(g_panel_lock);
	if (g_panel_in.size() < 256)
		g_panel_in.push_back(PanelTouch{ kind, x, y });
}

extern "C" int xi_panel_page(Addon *a, const char *name, int order, int on)
{
	if (!a || !name || !*name)
		return 0;
	for (size_t i = 0; i < g_pages.size(); ++i)
		if (g_pages[i].name == name) {
			if (g_pages[i].a != a)
				return 0; /* another addon's */
			if (!on)
				g_pages.erase(g_pages.begin() + (long)i);
			else
				g_pages[i].order = order;
			break;
		}
	if (on &&
	    std::none_of(g_pages.begin(), g_pages.end(),
			 [&](const PanelPage &p) { return p.name == name; }))
		g_pages.push_back(PanelPage{ a, name, order });
	std::stable_sort(g_pages.begin(), g_pages.end(),
			 [](const PanelPage &l, const PanelPage &r) {
				 return l.order < r.order;
			 });
	g_npages = (int)g_pages.size();
	return 1;
}

extern "C" const char *xi_panel_current(void)
{
	return g_panel_cur.c_str();
}
extern "C" int xi_panel_select(const char *name)
{
	for (const PanelPage &p : g_pages)
		if (p.name == name) {
			g_panel_cur = name;
			return 1;
		}
	return 0;
}
/* The band is up (touch.c makes room for it only while some addon has a page). */
extern "C" int xi_panel_pages(void)
{
	return g_npages;
}
/* An addon asked for the whole screen above the pad (a full view, its own Done closes it): touch.c makes
 * the band reach up over the game while a page is up. */
static std::atomic<int> g_panel_expand;
extern "C" void xi_panel_expand(int on)
{
	g_panel_expand = on ? 1 : 0;
}
/* The Trusts view (touch.c's Trusts button, R1's place): on, the band is the page named "Trusts" alone
 * (the trustsets addon's), whatever job's page is up; off, every other page, the job's. The Trusts page
 * is never a tab; with no other page it is the band's anyway. Its addon keeps running either way (a
 * summon queue goes on). Job addons need do nothing: the band is taken from them while it is on. */
static const char *const TRUSTS_PAGE = "Trusts";
/* (matte) the matte pad has no tab row: the band shows the job's page, the add-ons switch pages as ever. */
static std::atomic<int> g_panel_notabs;
extern "C" void xi_panel_set_tabs(int show)
{
	g_panel_notabs = show ? 0 : 1;
}
static std::atomic<int> g_panel_trusts;
extern "C" void xi_panel_trusts_toggle(void)
{
	g_panel_trusts = !g_panel_trusts;
}
extern "C" int xi_panel_trusts(void)
{
	return g_panel_trusts;
}
extern "C" void xi_panel_set_trusts(int on)
{
	g_panel_trusts = on ? 1 : 0;
}
extern "C" int xi_panel_expanded(void)
{
	return g_panel_expand && g_npages > 0;
}

/* The pad's utility row (touch.c, portrait): four slots an addon fills (xi.panel.utility), drawn by
 * touch.c, and the taps on them queued for the addon (xi.panel.utility_events, polled each frame: no
 * Lua is called from the touch thread). Slot 0 is the row itself (the pop-up's Mount). */
struct UtilSlot {
	char label[16];
	float cd;
	int lit, warn, used;
};
static std::mutex g_util_lock;
static UtilSlot g_util[4];
static std::vector<std::pair<int, int>> g_util_events;
extern "C" void xi_panel_util_set(int i, const char *label, float cd, int lit,
				  int warn, int used)
{
	if (i < 0 || i >= 4)
		return;
	std::lock_guard<std::mutex> g(g_util_lock);
	UtilSlot &u = g_util[i];
	snprintf(u.label, sizeof u.label, "%s", label ? label : "");
	u.cd = cd, u.lit = lit, u.warn = warn, u.used = used;
}
extern "C" int xi_panel_util_get(int i, char *label, int n, float *cd, int *lit,
				 int *warn)
{
	if (i < 0 || i >= 4)
		return 0;
	std::lock_guard<std::mutex> g(g_util_lock);
	const UtilSlot &u = g_util[i];
	if (label && n > 0)
		snprintf(label, (size_t)n, "%s", u.label);
	if (cd)
		*cd = u.cd;
	if (lit)
		*lit = u.lit;
	if (warn)
		*warn = u.warn;
	return u.used;
}
/* Run (the row's first place): an addon that takes it (the table's run = { lit }) gets a held Run
 * as an event (slot 0, "run") instead of the game's Autorun press, and lights it while it runs */
static int g_util_run_owned, g_util_run_lit;
/* landscape (touch.c's layout_landscape): the band a small panel over the game's foot; xi.panel.landscape */
static std::atomic<int> g_panel_land;
extern "C" void xi_panel_set_land(int on)
{
	g_panel_land = on;
}
extern "C" int xi_panel_land(void)
{
	return g_panel_land;
}
/* landscape layout B (touch.c): the panel the screen's foot, see-through, the bands' fans (xi.panel.fan) */
/* Full UI's floating layout (touch.c layout_float): the panel a see-through layer over the picture, the
 * strip's addon drawing floating elements over all of it; their rects (xi.panel.hits) are where its
 * fingers are the panel's, the rest the game's; the current page only where Lua puts it (xi.panel.float_page) */
static std::atomic<int> g_panel_float;
extern "C" void xi_panel_set_float(int on)
{
	g_panel_float = on;
}
extern "C" int xi_panel_float(void)
{
	return g_panel_float;
}
extern "C" void xi_panel_set_hits(const float *r, int n)
{
	std::lock_guard<std::mutex> g(g_hit_lock);
	g_hits.clear();
	for (int i = 0; i < n; ++i)
		g_hits.push_back(ImVec4(r[i * 4], r[i * 4 + 1], r[i * 4 + 2],
					r[i * 4 + 3]));
}
extern "C" void xi_panel_set_float_page(float x, float y, float w, float h,
					float s)
{
	std::lock_guard<std::mutex> g(g_hit_lock);
	g_float_page = ImVec4(x, y, w, h);
	g_float_page_s = s > 0.25f && s <= 1.0f ? s : 1.0f;
}
static std::atomic<int> g_panel_fan;
extern "C" void xi_panel_set_fan(int on)
{
	g_panel_fan = on;
}
extern "C" int xi_panel_fan(void)
{
	return g_panel_fan;
}
/* (strip) Touch Controller turned (touch.c layout_strip): the band the middle of a strip along the foot, its tiles one
 * row (xi.panel.land_strip, xi_strip.lua); no tabs, as the fans have none (the band's page as it is) */
static std::atomic<int> g_panel_strip;
extern "C" void xi_panel_set_strip(int on)
{
	g_panel_strip = on;
}
extern "C" int xi_panel_strip(void)
{
	return g_panel_strip;
}
/* portrait (touch.c): the band's height in the panel (the panel goes on down to the foot, under the
 * pad, for the readout box), and the readout box (xi.panel.readout), both in the panel's pixels */
static std::atomic<int> g_panel_band_h;
static float
	g_fu_top; /* the strip's foot, points: Full UI's tiles start under it (modern_fullui_top) */
static struct {
	std::atomic<int> x, y, w, h;
} g_readout_box;
static Addon *
	g_readout_owner; /* the addon that draws the readout (xi.panel.readout), game thread */
extern "C" void xi_panel_set_band_h(int h)
{
	g_panel_band_h = h > 0 ? h : 0;
}
/* (round 8) the window's safe area's top, points (touch.c, layout_float: the status bar and the island above it);
 * 0 none known. Full UI's floating layer starts its stacks under it (xi.panel.safe_top) */
static std::atomic<int> g_safe_top_c; /* hundredths of a point */
extern "C" void xi_panel_set_safe_top(float pt)
{
	g_safe_top_c = pt > 0.0f ? (int)(pt * 100.0f + 0.5f) : 0;
}
extern "C" float xi_panel_safe_top(void)
{
	return (float)g_safe_top_c / 100.0f;
}
/* (round 10) Full UI's floating layer in landscape: the pad's parts over the picture (points; up to 6), which the
 * floating elements keep clear of (xi.panel.avoid); none in portrait (the pad is under the picture there) */
static std::atomic<int> g_avoid[6][4];
extern "C" void xi_panel_set_avoid(int i, float x, float y, float w, float h)
{
	if (i < 0 || i >= 6)
		return;
	g_avoid[i][0] = (int)x, g_avoid[i][1] = (int)y,
	g_avoid[i][2] = w > 0.0f ? (int)w : 0,
	g_avoid[i][3] = h > 0.0f ? (int)h : 0;
}
extern "C" int xi_panel_avoid(int i, float *r)
{
	if (i < 0 || i >= 6 || g_avoid[i][2] <= 0 || g_avoid[i][3] <= 0)
		return 0;
	for (int k = 0; k < 4; ++k)
		r[k] = (float)g_avoid[i][k];
	return 1;
}
/* (round 14) Full UI's drawer model (touch.c layout_drawer): the picture whole in both orientations, an invisible
 * move stick on the left half and the camera on the right, the D-pad and face buttons in a drawer that slides up
 * from the foot. The addon asks (xi.panel.drawer: the model on or off, the drawer open or shut); touch.c lays out
 * again when the generation moves, and says where the drawer is while the model is up */
static std::atomic<int> g_drawer_on{ 1 }, g_drawer_open{ 0 }, g_drawer_gen{ 0 },
	g_drawer_up{ 0 }, g_drawer_beat{ 0 };
/* the addon asks each frame it draws (xi.panel.drawer): touch.c opens the drawer itself when it stops (its handle
 * is the addon's: never controls with no way to them) */
extern "C" void xi_panel_drawer_beat(void)
{
	g_drawer_beat++;
}
extern "C" int xi_panel_drawer_beats(void)
{
	return g_drawer_beat;
}
static std::atomic<int> g_drawer_r[4];
extern "C" void xi_panel_drawer_set(int on, int open)
{
	int changed = 0;
	if (on >= 0 && (on ? 1 : 0) != g_drawer_on)
		g_drawer_on = on ? 1 : 0, changed = 1;
	if (open >= 0 && (open ? 1 : 0) != g_drawer_open)
		g_drawer_open = open ? 1 : 0, changed = 1;
	if (changed)
		g_drawer_gen++;
}
extern "C" int xi_panel_drawer_get(int *on, int *open)
{
	if (on)
		*on = g_drawer_on;
	if (open)
		*open = g_drawer_open;
	return g_drawer_gen;
}
extern "C" void xi_panel_set_drawer_up(int up, float x, float y, float w,
				       float h)
{
	g_drawer_up = up ? 1 : 0;
	g_drawer_r[0] = (int)x, g_drawer_r[1] = (int)y,
	g_drawer_r[2] = up && w > 0.0f ? (int)w : 0,
	g_drawer_r[3] = up && h > 0.0f ? (int)h : 0;
}
extern "C" int xi_panel_drawer_up(float *r)
{
	if (r)
		for (int k = 0; k < 4; ++k)
			r[k] = (float)g_drawer_r[k];
	return g_drawer_up;
}
static Addon *g_slot_owner
	[2]; /* Full UI's strip (top) and toast (foot) (xi.panel.strip / toast), game thread */
static int g_slot_h[2];
extern "C" int xi_panel_slot(Addon *a, int kind, int h)
{
	kind = kind ? 1 : 0;
	if (h > 0)
		g_slot_owner[kind] = a, g_slot_h[kind] = h;
	else if (g_slot_owner[kind] == a)
		g_slot_owner[kind] = NULL, g_slot_h[kind] = 0;
	return h > 0 && !PANEL_WINDOW;
}
/* a slot drawn by its addon in a child h points tall at the cursor (the strip) */
static void panel_slot_raise(int kind, float w, float h)
{
	struct xi_event e;
	memset(&e, 0, sizeof e);
	e.name = "slot";
	static const char *const names[2] = { "strip", "toast" };
	e.data = (const uint8_t *)names[kind];
	e.size = strlen(names[kind]);
	e.x = (int)w, e.y = (int)h;
	e.msg = 1;
	ImGuiErrorRecoveryState st;
	ImGui::ErrorRecoveryStoreState(&st);
	xi_raise_to(g_slot_owner[kind], &e);
	ImGui::ErrorRecoveryTryToRecoverState(&st);
}
/* (round 8) the readout draws its own card in Full UI's iOS look, as tall as its content (xi.panel.readout_card):
 * none here then, and its well not cleared */
static std::atomic<int> g_readout_own_card;
extern "C" void xi_panel_set_readout_card(int on)
{
	g_readout_own_card = on ? 1 : 0;
}
extern "C" void xi_panel_set_readout(int x, int y, int w, int h)
{
	g_readout_box.x = x, g_readout_box.y = y,
	g_readout_box.w = w > 0 ? w : 0, g_readout_box.h = h > 0 ? h : 0;
}
extern "C" int xi_panel_readout(
	Addon *a,
	int on) /* the readout box drawn by this addon (on), or no longer */
{
	if (on)
		g_readout_owner = a;
	else if (g_readout_owner == a)
		g_readout_owner = NULL;
	return on && !PANEL_WINDOW;
}
extern "C" void xi_panel_util_run_set(int owned, int lit)
{
	std::lock_guard<std::mutex> g(g_util_lock);
	g_util_run_owned = owned, g_util_run_lit = lit;
}
extern "C" int xi_panel_util_run_get(int *lit)
{
	std::lock_guard<std::mutex> g(g_util_lock);
	if (lit)
		*lit = g_util_run_lit;
	return g_util_run_owned;
}
extern "C" void xi_panel_util_event(int slot, int kind)
{
	std::lock_guard<std::mutex> g(g_util_lock);
	if (g_util_events.size() < 32)
		g_util_events.emplace_back(slot, kind);
}
extern "C" int xi_panel_util_pop(int *slot, int *kind)
{
	std::lock_guard<std::mutex> g(g_util_lock);
	if (g_util_events.empty())
		return 0;
	*slot = g_util_events.front().first,
	*kind = g_util_events.front().second;
	g_util_events.erase(g_util_events.begin());
	return 1;
}

static void panel_free_owned(Addon *a)
{
	if (g_readout_owner == a)
		g_readout_owner = NULL;
	for (int k = 0; k < 2; ++k)
		if (g_slot_owner[k] == a)
			g_slot_owner[k] = NULL, g_slot_h[k] = 0;
	g_pages.erase(
		std::remove_if(g_pages.begin(), g_pages.end(),
			       [&](const PanelPage &p) { return p.a == a; }),
		g_pages.end());
	g_npages = (int)g_pages.size();
}

/* Full UI's iOS pad (round 6): the readout's own well made see-through over its card. Its draw since v0,
 * cut into runs of one colour (alpha aside) within one draw command (a picture's or the font's); a run
 * that covers the box whole (90% of it each way) is its background - the well's fill or rim, the job
 * skin's frame - and goes clear. Text, the HP bar and the rule never cover it whole */
static void readout_clear_well(ImDrawList *dl, int v0, int c0, ImVec2 b0,
			       ImVec2 b1)
{
	int v1 = dl->VtxBuffer.Size;
	if (v1 <= v0)
		return;
	std::vector<int> cmd_of((size_t)(v1 - v0), -1);
	for (int ci = c0; ci < dl->CmdBuffer.Size; ++ci) {
		const ImDrawCmd &cm = dl->CmdBuffer[ci];
		for (unsigned int k = 0; k < cm.ElemCount; ++k) {
			int v = (int)(dl->IdxBuffer[(int)(cm.IdxOffset + k)] +
				      cm.VtxOffset);
			if (v >= v0 && v < v1)
				cmd_of[(size_t)(v - v0)] = ci;
		}
	}
	const float bw = b1.x - b0.x, bh = b1.y - b0.y;
	int start = v0;
	for (int v = v0 + 1; v <= v1; ++v) {
		bool cut = v == v1 ||
			   ((dl->VtxBuffer[v].col ^ dl->VtxBuffer[v - 1].col) &
			    0x00FFFFFF) != 0 ||
			   cmd_of[(size_t)(v - v0)] !=
				   cmd_of[(size_t)(v - 1 - v0)];
		if (!cut)
			continue;
		float x0 = 1e9f, y0 = 1e9f, x1 = -1e9f, y1 = -1e9f;
		for (int k = start; k < v; ++k) {
			const ImVec2 p = dl->VtxBuffer[k].pos;
			x0 = std::min(x0, p.x), y0 = std::min(y0, p.y),
			x1 = std::max(x1, p.x), y1 = std::max(y1, p.y);
		}
		if (x1 - x0 >= bw * 0.9f && y1 - y0 >= bh * 0.9f)
			for (int k = start; k < v; ++k)
				dl->VtxBuffer[k].col &= 0x00FFFFFF;
		start = v;
	}
}

static void panel_style(void)
{
	ImGuiStyle &s = ImGui::GetStyle();
	ImGui::StyleColorsDark(&s);
	s.WindowPadding = ImVec2(6, 4);
	s.FramePadding = ImVec2(8, 6);
	s.ItemSpacing = ImVec2(6, 6);
	s.FrameRounding = 12.0f;
	s.ChildRounding = 10.0f;
	s.GrabRounding = 10.0f;
	s.WindowBorderSize = 0;
	s.ScrollbarSize = 6.0f;
	s.TouchExtraPadding = ImVec2(4, 4);
	ImVec4 *c = s.Colors;
	c[ImGuiCol_WindowBg] = ImVec4(0.071f, 0.071f, 0.094f, 1.0f);
	c[ImGuiCol_ChildBg] = ImVec4(
		0, 0, 0,
		0); /* the page on the band's own (the backdrop's picture) */
	c[ImGuiCol_Button] = ImVec4(0.204f, 0.204f, 0.251f, 1.0f);
	c[ImGuiCol_ButtonHovered] = c[ImGuiCol_Button];
	c[ImGuiCol_ButtonActive] = ImVec4(0.353f, 0.275f, 0.549f, 1.0f);
	c[ImGuiCol_PlotHistogram] = ImVec4(0.31f, 0.78f, 0.43f, 1.0f);
	c[ImGuiCol_FrameBg] = ImVec4(0.157f, 0.157f, 0.196f, 1.0f);
}

/* the pad's bold sans (iOS: the system's bold UI face, xi_ios_bold_font_path), loaded once; NULL
 * keeps Ashita's font */
#if defined(__APPLE__) && !PANEL_WINDOW
extern "C" int xi_ios_bold_font_path(char *out, size_t n, int *face);
#endif
static ImFont *panel_sans(void)
{
	static int tried;
	static ImFont *f;
	if (tried)
		return f;
	tried = 1;
#if defined(__APPLE__) && !PANEL_WINDOW
	char path[1024];
	int face = 0;
	if (xi_ios_bold_font_path(path, sizeof path, &face) &&
	    file_exists(path)) {
		ImFontConfig cfg;
		cfg.OversampleH = 2;
		cfg.FontNo = face;
		f = ImGui::GetIO().Fonts->AddFontFromFileTTF(path, 18.0f, &cfg);
	}
	if (!f) {
		std::string p = font_file("Helvetica", 1, 0);
		if (!p.empty())
			f = ImGui::GetIO().Fonts->AddFontFromFileTTF(p.c_str(),
								     18.0f);
	}
	xi_log_once("panel font", "panel font: %s",
		    f ? "the pad's bold sans" :
			"Ashita's (no bold sans found)");
#endif
	return f;
}

/* Full UI's weights (xi.panel.font): 0 regular, 1 semibold, 2 bold, of one family (iOS: the system UI
 * font's, else Helvetica Neue's; ios_hinge.m xi_ios_ui_font_path), loaded on first ask at the band's
 * 18; NULL when there is none (then the Lua keeps the band's font). Nothing loads them unless Full
 * UI asks, so the band without it is as it was. */
#if defined(__APPLE__) && !PANEL_WINDOW
extern "C" int xi_ios_ui_font_path(int weight, char *out, size_t n, int *face);
extern "C" int xi_ios_cjk_font_path(int weight, char *out, size_t n, int *face);
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
/* (r17m) Japanese for Full UI's text: the system's Japanese face (Hiragino Sans, xi_ios_cjk_font_path) merged after
 * the font just added, as its fallback for the characters it lacks (kana, kanji, full-width forms). ImGui 1.92 bakes
 * glyphs on first use (RendererHasTextures), so nothing is rasterised up front and the atlas grows only by what is
 * shown. The file is mapped once per weight, read-only (pages load as glyphs are read), shared by the fonts and never
 * freed (FontDataOwnedByAtlas false). 1 when merged. */
static int panel_merge_cjk(int weight)
{
	static void *map[2];
	static size_t size[2];
	static int face[2], tried[2];
	int k = weight > 0 ? 1 : 0;
	if (!tried[k]) {
		tried[k] = 1;
		char path[1024];
		if (xi_ios_cjk_font_path(k, path, sizeof path, &face[k])) {
			int fd = open(path, O_RDONLY);
			struct stat st;
			if (fd >= 0 && fstat(fd, &st) == 0 && st.st_size > 0) {
				void *m = mmap(nullptr, (size_t)st.st_size,
					       PROT_READ, MAP_PRIVATE, fd, 0);
				if (m != MAP_FAILED)
					map[k] = m,
					size[k] = (size_t)st.st_size;
			}
			if (fd >= 0)
				close(fd);
		}
		xi_log_once(k ? "fu cjk 1" : "fu cjk 0",
			    "Full UI Japanese %d: %s (%.1f MB mapped)", k,
			    map[k] ? "merged" : "none ('?' for Japanese)",
			    size[k] / 1048576.0);
	}
	if (!map[k])
		return 0;
	ImFontConfig mc;
	mc.MergeMode = true;
	mc.FontDataOwnedByAtlas = false;
	mc.FontNo = face[k];
	return ImGui::GetIO().Fonts->AddFontFromMemoryTTF(
		       map[k], (int)size[k], 18.0f, &mc) != nullptr;
}
#endif
extern "C" void *xi_panel_font(int weight)
{
	static int tried[3];
	static ImFont *f[3];
	if (weight < 0 || weight > 2)
		weight = 0;
	if (tried[weight])
		return f[weight];
	tried[weight] = 1;
#if defined(__APPLE__) && !PANEL_WINDOW
	char path[1024];
	int face = 0;
	if (xi_ios_ui_font_path(weight, path, sizeof path, &face) &&
	    file_exists(path)) {
		ImFontConfig cfg;
		cfg.OversampleH = 2;
		cfg.FontNo = face;
		f[weight] = ImGui::GetIO().Fonts->AddFontFromFileTTF(
			path, 18.0f, &cfg);
		if (f[weight])
			panel_merge_cjk(
				weight); /* (r17m) right after its font: MergeMode joins the font added last */
	}
	xi_log_once(weight == 0 ? "fu font 0" :
		    weight == 1 ? "fu font 1" :
				  "fu font 2",
		    "Full UI font %d: %s", weight,
		    f[weight] ? "loaded" : "none (the band's)");
#endif
	return f[weight];
}

/* Built on the game's thread each frame after the addons' own (core.c addons_frame): the tabs, and
 * the chosen page's addon called with a "panel" event inside the page's window. */
extern "C" void xi_panel_frame(void)
{
	g_panel_ready = 0;
	g_glass.clear();
	int x, y, w, h;
	float scale;
	std::vector<PanelTouch> in;
	int ax, ay, aw, ah;
	float plate_rows = 0.0f, keys_cx[3] = { 0, 0, 0 }, keys_cy = 0.0f, keys_r = 0.0f;
	{
		std::lock_guard<std::mutex> g(g_panel_lock);
		x = g_panel_rect.x, y = g_panel_rect.y, w = g_panel_rect.w,
		h = g_panel_rect.h, scale = g_panel_rect.scale;
		ax = g_panel_area.x, ay = g_panel_area.y, aw = g_panel_area.w,
		ah = g_panel_area.h;
		plate_rows = g_panel_plate_rows;
		keys_cx[0] = g_panel_keys.cx[0], keys_cx[1] = g_panel_keys.cx[1], keys_cx[2] = g_panel_keys.cx[2];
		keys_cy = g_panel_keys.cy, keys_r = g_panel_keys.r;
		in.swap(g_panel_in);
	}
	const int flt =
		g_panel_float &&
		g_slot_owner[0]; /* Full UI's floating layout (its strip's addon draws it all) */
	if (w <= 0 || h <= 0 || !g_up || (g_pages.empty() && !flt))
		return;
	ImGuiContext *main = ImGui::GetCurrentContext();
	if (!main)
		return;
	if (!g_panel_ctx) {
		g_panel_ctx = ImGui::CreateContext(ImGui::GetIO().Fonts);
		ImGui::SetCurrentContext(g_panel_ctx);
		g_panel_ctx->ErrorCallback = imgui_error;
		ImGuiIO &io = ImGui::GetIO();
		io.IniFilename = NULL;
		io.BackendRendererName = "ffxirecompile-panel";
		io.BackendFlags |= ImGuiBackendFlags_RendererHasTextures |
				   ImGuiBackendFlags_RendererHasVtxOffset;
		io.ConfigErrorRecovery = true;
		io.ConfigErrorRecoveryEnableAssert = false;
		io.ConfigErrorRecoveryEnableDebugLog = false;
		io.ConfigErrorRecoveryEnableTooltip = false;
		panel_style();
	}
	ImGui::SetCurrentContext(g_panel_ctx);
	ImGuiIO &io = ImGui::GetIO();
	io.DisplaySize = ImVec2((float)w / scale, (float)h / scale);
	g_panel_scale_now = scale;
	io.DisplayFramebufferScale = ImVec2(scale, scale);
	static uint64_t last;
	uint64_t now = rt_monotonic_ns();
	io.DeltaTime = last && now > last ? (float)((now - last) / 1e9) :
					    1.0f / 60.0f;
	last = now;
	/* a finger is the mouse: down where it lands, up where it leaves; then it goes away, so nothing
     * stays hovered */
	static int lifted;
	if (lifted)
		io.AddMousePosEvent(-FLT_MAX, -FLT_MAX), lifted = 0;
	for (const PanelTouch &t : in) {
		if (t.kind ==
		    3) /* (the bands' window: the wheel, x and y its turn) */
		{
			io.AddMouseWheelEvent(t.x, t.y);
			continue;
		}
		io.AddMouseSourceEvent(PANEL_WINDOW ?
					       ImGuiMouseSource_Mouse :
					       ImGuiMouseSource_TouchScreen);
		io.AddMousePosEvent((t.x - (float)x) / scale,
				    (t.y - (float)y) / scale);
		if (t.kind == 1)
			io.AddMouseButtonEvent(0, true);
		else if (t.kind == 2)
			io.AddMouseButtonEvent(0, false),
				lifted =
					!PANEL_WINDOW; /* a mouse stays where it is */
	}
	/* the pages the band shows: the Trusts page alone while the Trusts view is on, else the rest */
	std::vector<PanelPage> shown;
	int has_trusts = std::any_of(g_pages.begin(), g_pages.end(),
				     [](const PanelPage &p) {
					     return p.name == TRUSTS_PAGE;
				     });
	for (const PanelPage &p : g_pages)
		if (PANEL_WINDOW ||
		    (p.name == TRUSTS_PAGE) ==
			    (g_panel_trusts &&
			     has_trusts)) /* a window: tabs for all */
			shown.push_back(p);
	if (shown.empty()) /* no job's page: the Trusts page is the band's */
		shown = g_pages;
	static std::string
		job_cur; /* the job page that was up, back when the Trusts view goes */
	if (g_panel_cur != TRUSTS_PAGE && !g_panel_cur.empty())
		job_cur = g_panel_cur;
	if (shown.empty()) /* (floating: no page at all) */
		g_panel_cur.clear();
	else if (std::none_of(shown.begin(), shown.end(),
			      [](const PanelPage &p) {
				      return p.name == g_panel_cur;
			      })) {
		g_panel_cur = shown.front().name;
		for (const PanelPage &p : shown)
			if (p.name == job_cur)
				g_panel_cur = job_cur;
	}
	ImGui::NewFrame();
	ImGuiErrorRecoveryState rec;
	ImGui::ErrorRecoveryStoreState(&rec);
	/* one font with the pad (Onzozo): its bold sans for the band and the readout, at the size the bands
     * assume (Ashita's default, 18) */
	ImFont *panel_font = panel_sans();
	if (panel_font)
		ImGui::PushFont(panel_font, 18.0f);
	int was_in_frame = g_in_frame;
	g_in_frame = 1; /* gui_lua's calls are allowed (guarded()) */
	/* behind it all, the band's part of the picture behind the band and the pad (gfx_metal.m's
     * draw_backdrop lays it over the same area, as it covers it, centred): the two meet */
	int bw = 0, bh = 0;
	int fan = g_panel_fan;
	const int fu_look =
		modern_fullui() > 0 && !fan &&
		!flt; /* Full UI: iOS's black behind the band, no picture (Onzozo: "a native iOS app") */
	uint32_t bg = aw > 0 && ah > 0 && !fan && !fu_look && !flt ?
			      xi_gui_art("panel_bg", &bw, &bh) :
			      0; /* fans: see-through, no picture */
	if (fu_look)
		ImGui::GetBackgroundDrawList()->AddRectFilled(
			ImVec2(0, 0), io.DisplaySize, IM_COL32(0, 0, 0, 255));
	/* Full UI's iOS pad (round 6, floating): true black under the picture where the pad is, a soft darkening
     * over the picture's last 22 points (iOS's material edge; no live blur here) and a hairline where they meet */
	const int fu_ios_pad = flt && modern_fullui_pad_ios() &&
			       g_panel_band_h > 0;
	if (fu_ios_pad) {
		ImDrawList *bl = ImGui::GetBackgroundDrawList();
		float pt = (float)g_panel_band_h / scale, W = io.DisplaySize.x,
		      hair = 1.0f / scale;
		bl->AddRectFilled(ImVec2(0, pt), ImVec2(W, io.DisplaySize.y),
				  IM_COL32(0, 0, 0, 255));
		bl->AddRectFilledMultiColor(ImVec2(0, pt - 22.0f),
					    ImVec2(W, pt), IM_COL32(0, 0, 0, 0),
					    IM_COL32(0, 0, 0, 0),
					    IM_COL32(0, 0, 0, 110),
					    IM_COL32(0, 0, 0, 110));
		bl->AddRectFilled(ImVec2(0, pt - hair), ImVec2(W, pt),
				  IM_COL32(255, 255, 255, 46));
	}
	{ /* (matte) the turned strip: its picture across the band */
		static XiTex *bt;
		static int bt_gen = -1;
		std::lock_guard<std::mutex> g(g_backing_lock);
		if (bt_gen != g_backing_gen) {
			if (bt)
				tex_free(bt), bt = NULL;
			if (g_backing_w > 0) {
				bt = tex_new(g_backing_w, g_backing_h, NULL);
				upload_rgba(bt, g_backing_px.data(), 0, 0, g_backing_w, g_backing_h, g_backing_w * 4);
			}
			bt_gen = g_backing_gen;
		}
		if (bt && g_panel_strip)
			ImGui::GetBackgroundDrawList()->AddImage(ImTextureRef((ImTextureID)bt->id), ImVec2(0, 0), io.DisplaySize);
	}
	if (bg && bw > 0 && bh > 0 && plate_rows > 0.0f) /* (matte) the plate's runs that cross the band's rect */
	{
		FmRun r[3];
		int nr = fm_plate_runs(plate_rows, r);
		float pu = (float)aw / FM_W; /* the drawable's pixels a plate unit */
		float u0 = ((float)x - (float)ax) / (float)aw, u1 = ((float)(x + w) - (float)ax) / (float)aw;
		for (int j = 0; j < nr; ++j) {
			float d0 = (float)ay + r[j].dst0 * pu, d1 = (float)ay + r[j].dst1 * pu; /* the run on the drawable */
			float c0 = std::max(d0, (float)y), c1 = std::min(d1, (float)(y + h));
			if (c1 <= c0 || d1 <= d0)
				continue;
			auto row = [&](float py) {
				return r[j].src0 + (py - d0) / (d1 - d0) * (r[j].src1 - r[j].src0);
			};
			float sx = io.DisplaySize.x / (float)w, sy = io.DisplaySize.y / (float)h;
			ImGui::GetBackgroundDrawList()->AddImage(
				ImTextureRef((ImTextureID)bg), ImVec2(0, (c0 - (float)y) * sy),
				ImVec2((float)w * sx, (c1 - (float)y) * sy), ImVec2(u0, row(c0) / FM_H),
				ImVec2(u1, row(c1) / FM_H));
		}
		for (int i = 0; i < 3; ++i) /* the quick keys' icons */
		{
			char lab[16] = "", name[24] = "key_";
			int used = xi_panel_util_get(i, lab, sizeof lab, NULL, NULL, NULL), n = 4, tw = 0, th = 0;
			for (const char *p = lab; used && *p && n < 22; ++p) {
				char ch = *p >= 'A' && *p <= 'Z' ? (char)(*p + 32) : *p;
				if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9'))
					name[n++] = ch;
			}
			name[n] = 0;
			std::string ipath;
			{
				std::lock_guard<std::mutex> g(g_key_icon_lock);
				ipath = g_key_icon[i];
			}
			uint32_t tex = keys_r > 0.0f && used ? key_icon_tex(ipath) : 0; /* the addon's own first */
			if (!tex)
				tex = keys_r > 0.0f && n > 4 ? xi_gui_art(name, &tw, &th) : 0;
			g_panel_key_has[i] = tex != 0;
			if (!tex)
				continue;
			float sx = io.DisplaySize.x / (float)w, sy = io.DisplaySize.y / (float)h;
			ImVec2 a((keys_cx[i] - keys_r - (float)x) * sx, (keys_cy - keys_r - (float)y) * sy),
				b((keys_cx[i] + keys_r - (float)x) * sx, (keys_cy + keys_r - (float)y) * sy);
			ImDrawList *bl = ImGui::GetBackgroundDrawList();
			bl->AddImageRounded(ImTextureRef((ImTextureID)tex), a, b, ImVec2(0, 0), ImVec2(1, 1),
					    IM_COL32(255, 255, 255, 255), (b.x - a.x) * 0.5f); /* (a square one: its circle) */
			bl->AddCircle(ImVec2((a.x + b.x) * 0.5f, (a.y + b.y) * 0.5f), (b.x - a.x) * 0.5f,
				      IM_COL32(150, 152, 158, 230), 0, std::max(1.0f, (b.x - a.x) * 0.045f)); /* the steel rim */
		}
	} else if (bg && bw > 0 && bh > 0) {
		for (int i = 0; i < 3; ++i)
			g_panel_key_has[i] = 0;
		float aa = (float)aw / (float)ah, ia = (float)bw / (float)bh,
		      u0 = 0, v0 = 0, us = 1, vs = 1;
		if (ia > aa)
			us = aa / ia, u0 = (1 - us) * 0.5f;
		else
			vs = ia / aa, v0 = (1 - vs) * 0.5f;
		auto U = [&](float px) {
			return u0 + (px - (float)ax) / (float)aw * us;
		};
		auto V = [&](float py) {
			return std::min(
				1.0f,
				std::max(0.0f, v0 + (py - (float)ay) /
							       (float)ah * vs));
		};
		ImGui::GetBackgroundDrawList()->AddImage(
			ImTextureRef((ImTextureID)bg), ImVec2(0, 0),
			io.DisplaySize, ImVec2(U((float)x), V((float)y)),
			ImVec2(U((float)(x + w)), V((float)(y + h))));
	}
	ImGui::SetNextWindowPos(ImVec2(0, 0));
	ImGui::SetNextWindowSize(io.DisplaySize);
	ImGuiWindowFlags root = ImGuiWindowFlags_NoDecoration |
				ImGuiWindowFlags_NoMove |
				ImGuiWindowFlags_NoSavedSettings |
				ImGuiWindowFlags_NoBringToFrontOnFocus |
				ImGuiWindowFlags_NoScrollbar |
				ImGuiWindowFlags_NoScrollWithMouse;
	if (bg || fan || fu_look || flt)
		ImGui::SetNextWindowBgAlpha(0.0f);
	if (flt && ImGui::Begin("##xi_panel", NULL,
				root | ImGuiWindowFlags_NoBackground)) {
		/* Full UI's floating layout: its addon draws over the whole picture (band_h points high) */
		float ph = g_panel_band_h > 0 ? (float)g_panel_band_h / scale :
						io.DisplaySize.y;
		modern_fullui_top(0.0f);
		ImGui::SetCursorScreenPos(ImVec2(0, 0));
		ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0, 0));
		if (ImGui::BeginChild(
			    "##xi_panel_strip", ImVec2(io.DisplaySize.x, ph),
			    ImGuiChildFlags_None,
			    ImGuiWindowFlags_NoSavedSettings |
				    ImGuiWindowFlags_NoScrollbar |
				    ImGuiWindowFlags_NoScrollWithMouse |
				    ImGuiWindowFlags_NoBackground))
			panel_slot_raise(0, io.DisplaySize.x, ph);
		ImGui::EndChild();
		ImGui::PopStyleVar();
		/* the job's page, floating where the addon says (engaged, or asked for): translucent, rounded */
		ImVec4 fp;
		float fs = 1.0f;
		{
			std::lock_guard<std::mutex> g(g_hit_lock);
			fp = g_float_page, fs = g_float_page_s;
		}
		Addon *owner = NULL;
		for (const PanelPage &p : shown)
			if (p.name == g_panel_cur)
				owner = p.a;
		if (fp.z > 8 && fp.w > 8 && owner) {
			ImGui::SetCursorScreenPos(ImVec2(fp.x, fp.y));
			/* a compact panel (round 5): the band's page laid out at its own size (fp / fs: it keeps its
             * rows and columns, xi_band unchanged) and drawn scaled by fs into the rect as seen, its
             * fingers scaled back to the page's points while it draws */
			ImGui::PushStyleColor(ImGuiCol_ChildBg,
					      ImVec4(0.11f, 0.11f, 0.118f,
						     0.72f));
			ImGui::PushStyleVar(ImGuiStyleVar_ChildRounding, 14.0f);
			ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding,
					    ImVec2(6.0f * fs, 6.0f * fs));
			if (ImGui::BeginChild(
				    "##xi_panel_page", ImVec2(fp.z, fp.w),
				    ImGuiChildFlags_AlwaysUseWindowPadding,
				    ImGuiWindowFlags_NoSavedSettings |
					    ImGuiWindowFlags_NoScrollbar |
					    ImGuiWindowFlags_NoScrollWithMouse)) {
				ImVec2 o = ImGui::GetCursorScreenPos();
				ImVec2 sz = ImGui::GetContentRegionAvail();
				sz.x /= fs, sz.y /= fs;
				ImDrawList *pdl = ImGui::GetWindowDrawList();
				const int v0 = pdl->VtxBuffer.Size;
				ImGui::PushClipRect(
					o, ImVec2(o.x + sz.x, o.y + sz.y),
					false);
				const int c0 =
					pdl->CmdBuffer.Size > 0 ?
						pdl->CmdBuffer.Size - 1 :
						0; /* (the page's clip on: its commands from here) */
				ImGuiIO &pio = ImGui::GetIO();
				const ImVec2 m0 = pio.MousePos,
					     mp0 = pio.MousePosPrev,
					     mc0 = pio.MouseClickedPos[0];
				auto in = [&](ImVec2 p) {
					return ImVec2(o.x + (p.x - o.x) / fs,
						      o.y + (p.y - o.y) / fs);
				};
				if (fs < 1.0f && pio.MousePos.x > -1e30f)
					pio.MousePos = in(m0),
					pio.MousePosPrev = in(mp0),
					pio.MouseClickedPos[0] = in(mc0);
				struct xi_event e;
				memset(&e, 0, sizeof e);
				e.name = "panel";
				e.data = (const uint8_t *)g_panel_cur.c_str();
				e.size = g_panel_cur.size();
				e.x = (int)sz.x, e.y = (int)sz.y;
				e.msg = 1;
				ImGuiErrorRecoveryState st;
				ImGui::ErrorRecoveryStoreState(&st);
				xi_raise_to(owner, &e);
				ImGui::ErrorRecoveryTryToRecoverState(&st);
				pio.MousePos = m0, pio.MousePosPrev = mp0,
				pio.MouseClickedPos[0] = mc0;
				if (fs <
				    1.0f) /* what the page drew, scaled about its corner; its clip rects too */
				{
					for (int i = v0;
					     i < pdl->VtxBuffer.Size; ++i) {
						ImVec2 &p =
							pdl->VtxBuffer[i].pos;
						p = ImVec2(
							o.x + (p.x - o.x) * fs,
							o.y + (p.y - o.y) * fs);
					}
					const ImVec4 lim = ImVec4(fp.x, fp.y,
								  fp.x + fp.z,
								  fp.y + fp.w);
					for (int i = c0;
					     i < pdl->CmdBuffer.Size; ++i) {
						ImVec4 &r = pdl->CmdBuffer[i]
								    .ClipRect;
						r = ImVec4(
							o.x + (r.x - o.x) * fs,
							o.y + (r.y - o.y) * fs,
							o.x + (r.z - o.x) * fs,
							o.y + (r.w - o.y) * fs);
						r.x = r.x < lim.x ? lim.x : r.x,
						r.y = r.y < lim.y ? lim.y : r.y;
						r.z = r.z > lim.z ? lim.z : r.z,
						r.w = r.w > lim.w ? lim.w : r.w;
					}
				}
				ImGui::PopClipRect();
			}
			ImGui::EndChild();
			ImGui::PopStyleVar(2);
			ImGui::PopStyleColor();
		}
	} else if (!flt && ImGui::Begin("##xi_panel", NULL, root)) {
		/* Full UI's strip (xi.panel.strip): across the top, above the tabs and the page */
		if (g_slot_owner[0] && g_slot_h[0] > 0 && !fan) {
			float sh = (float)g_slot_h[0];
			if (ImGui::BeginChild(
				    "##xi_panel_strip", ImVec2(0, sh),
				    ImGuiChildFlags_None,
				    ImGuiWindowFlags_NoSavedSettings |
					    ImGuiWindowFlags_NoScrollbar |
					    ImGuiWindowFlags_NoScrollWithMouse))
				panel_slot_raise(
					0, ImGui::GetContentRegionAvail().x,
					sh);
			ImGui::EndChild();
			g_fu_top = ImGui::GetCursorPosY();
		} else
			g_fu_top = 0.0f;
		modern_fullui_top(g_fu_top);
		/* the tabs: one row, equal widths */
		float avail = ImGui::GetContentRegionAvail().x,
		      sp = ImGui::GetStyle().ItemSpacing.x;
		int n = (int)shown.size();
		float tw = (avail - sp * (float)(n - 1)) / (float)n,
		      th = ImGui::GetFrameHeight();
		Addon *owner = NULL;
		std::string pick;
		/* Full UI: iOS's segmented control instead of buttons (drawn after the loop) */
		const int seg = modern_fullui() > 0 && n > 1 && !fan;
		int seg_on = -1;
		for (int i = 0; i < n; ++i) {
			const PanelPage &p = shown[(size_t)i];
			int on = p.name == g_panel_cur;
			if (on)
				owner = p.a, seg_on = i;
			if (g_panel_strip || g_panel_notabs) /* (strip, matte) no tabs: the current page found, whichever it is */
				continue;
			if (n == 1 ||
			    fan) /* one page (or the fans): no tabs, the whole band its own */
				break;
			if (seg)
				continue;
			if (i)
				ImGui::SameLine();
			ImGui::PushID(i);
			ImGui::PushStyleColor(
				ImGuiCol_Button,
				on ? ImVec4(0.353f, 0.275f, 0.549f, 1.0f) :
				     ImVec4(0.141f, 0.141f, 0.180f, 1.0f));
			if (ImGui::Button(p.name.c_str(), ImVec2(tw, th)))
				pick = p.name;
			ImGui::PopStyleColor();
			ImGui::PopID();
		}
		if (seg && !g_panel_notabs) {
			/* a grey track, the chosen segment a lighter grey with its label semibold, thin dividers
             * between the others; 28 pt on the cover screen, 32 on the inner one; every page's tab here,
             * the job bands' first (their order) */
			const float segh = avail < 520.0f ? 28.0f : 32.0f,
				    fs = 13.0f,
				    r = std::min(9.0f, segh * 0.32f);
			const ImU32 track = IM_COL32(118, 118, 128, 61),
				    knob = IM_COL32(99, 99, 102, 255),
				    text = IM_COL32(255, 255, 255, 255),
				    divider = IM_COL32(142, 142, 147, 90);
			ImFont *fr = (ImFont *)xi_panel_font(0);
			ImFont *fsb = (ImFont *)xi_panel_font(1);
			ImFont *cur = ImGui::GetFont();
			ImDrawList *dl = ImGui::GetWindowDrawList();
			ImVec2 p0 = ImGui::GetCursorScreenPos();
			float sw = avail / (float)n;
			dl->AddRectFilled(p0, ImVec2(p0.x + avail, p0.y + segh),
					  track, r);
			for (int i = 0; i < n; ++i) {
				const PanelPage &p = shown[(size_t)i];
				int on = i == seg_on;
				ImVec2 a(p0.x + sw * (float)i, p0.y),
					b(a.x + sw, p0.y + segh);
				ImGui::SetCursorScreenPos(a);
				ImGui::PushID(i);
				if (ImGui::InvisibleButton("##seg",
							   ImVec2(sw, segh)))
					pick = p.name;
				ImGui::PopID();
				if (on)
					dl->AddRectFilled(
						ImVec2(a.x + 2, a.y + 2),
						ImVec2(b.x - 2, b.y - 2), knob,
						std::max(1.0f, r - 2));
				else if (i > 0 && i - 1 != seg_on)
					dl->AddLine(
						ImVec2(a.x, a.y + segh * 0.25f),
						ImVec2(a.x, b.y - segh * 0.25f),
						divider, 1.0f);
				ImFont *f = on ? (fsb ? fsb : cur) :
						 (fr ? fr : cur);
				std::string label = p.name;
				float room = sw - 10.0f;
				ImVec2 ts = f->CalcTextSizeA(fs, FLT_MAX, 0.0f,
							     label.c_str());
				while (ts.x > room && label.size() > 1) {
					label.pop_back();
					ts = f->CalcTextSizeA(
						fs, FLT_MAX, 0.0f,
						(label + ".").c_str());
					if (ts.x <= room)
						label += ".";
				}
				dl->AddText(f, fs,
					    ImVec2(a.x + (sw - ts.x) * 0.5f,
						   a.y + (segh - ts.y) * 0.5f),
					    text, label.c_str());
			}
			ImGui::SetCursorScreenPos(p0);
			ImGui::PushStyleVar(
				ImGuiStyleVar_ItemSpacing,
				ImVec2(ImGui::GetStyle().ItemSpacing.x, 4.0f));
			ImGui::Dummy(ImVec2(avail, segh));
			ImGui::PopStyleVar();
		}
		if (!pick.empty())
			g_panel_cur = pick;
		/* the page: its addon draws inside it */
		ImGuiWindowFlags pf = ImGuiWindowFlags_NoSavedSettings;
		/* portrait: the page only as tall as the band (the panel goes on under the pad, the readout's) */
		float band_h = g_panel_band_h > 0 ?
				       (float)g_panel_band_h / scale :
				       0.0f;
		float page_h =
			band_h > 0.0f ?
				std::max(20.0f,
					 band_h - ImGui::GetCursorPosY() -
						 ImGui::GetStyle()
							 .WindowPadding.y) :
				0.0f;
		if (ImGui::BeginChild("##xi_panel_page", ImVec2(0, page_h),
				      ImGuiChildFlags_None, pf) &&
		    owner) {
			ImVec2 sz = ImGui::GetContentRegionAvail();
			struct xi_event e;
			memset(&e, 0, sizeof e);
			e.name = "panel";
			e.data = (const uint8_t *)g_panel_cur.c_str();
			e.size = g_panel_cur.size();
			e.x = (int)sz.x, e.y = (int)sz.y;
			e.msg = 1; /* (the message field: 1 = a page, so the event has its x and y) */
			ImGuiErrorRecoveryState st;
			ImGui::ErrorRecoveryStoreState(&st);
			xi_raise_to(owner, &e);
			ImGui::ErrorRecoveryTryToRecoverState(&st);
		}
		ImGui::EndChild();
	}
	ImGui::End();
	/* Full UI's toast (xi.panel.toast): over the band's foot, above the page */
	if (g_slot_owner[1] && g_slot_h[1] > 0 && !fan) {
		float bh = g_panel_band_h > 0 ? (float)g_panel_band_h / scale :
						io.DisplaySize.y,
		      th = (float)g_slot_h[1];
		ImGui::SetNextWindowPos(ImVec2(0, bh - th));
		ImGui::SetNextWindowSize(ImVec2(io.DisplaySize.x, th));
		ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(4, 4));
		if (ImGui::Begin("##xi_panel_toast", NULL,
				 ImGuiWindowFlags_NoDecoration |
					 ImGuiWindowFlags_NoMove |
					 ImGuiWindowFlags_NoSavedSettings |
					 ImGuiWindowFlags_NoBackground |
					 ImGuiWindowFlags_NoFocusOnAppearing |
					 ImGuiWindowFlags_NoNav |
					 ImGuiWindowFlags_NoScrollbar))
			panel_slot_raise(1, ImGui::GetContentRegionAvail().x,
					 ImGui::GetContentRegionAvail().y);
		ImGui::End();
		ImGui::PopStyleVar();
	}
	/* Full UI (modern.c): over the band while the game shows a window - its items as tiles (their
     * lettering is drawn over them after, cut from the game's menus), an NPC's lines, or the window as it
     * is with - + OK Back under it. Its touches are Full UI's (modern_fullui_touch), none reach here. */
	static ModernFuView fv;
	if (modern_fullui_view(&fv)) {
		/* (the foreground's list: over every window of the band's, whichever had the focus last) */
		{
			ImDrawList *dl = ImGui::GetForegroundDrawList();
			ImVec2 o(
				fv.ox,
				fv.oy + fv.top); /* (the strip above it stays; floating: the popover's place) */
			dl->PushClipRect(o, ImVec2(fv.ox + fv.w, fv.oy + fv.h),
					 false);
			/* iOS's dark look (Onzozo: "as if it was a native iOS app"): black, grouped cells, tint blue */
			const ImU32 bg = IM_COL32(0, 0, 0, 255),
				    cell = IM_COL32(44, 44, 46, 255),
				    cell_on = IM_COL32(58, 58, 60, 255),
				    tint = IM_COL32(10, 132, 255, 255),
				    tint_bg = IM_COL32(10, 132, 255, 46),
				    label = IM_COL32(255, 255, 255, 255),
				    second = IM_COL32(235, 235, 245, 153),
				    group = IM_COL32(28, 28, 30, 255);
			const float round = 12.0f;
			ImFont *f = panel_sans() ? panel_sans() :
						   ImGui::GetFont();
			if (fv.floating && fv.kind == MODERN_FU_TALK &&
			    modern_fullui_bubble_on())
				; /* (r17n) the talk bubble draws its own shape (below): no popover under it */
			else if (fv.floating) /* a popover: iOS's thick dark material, rounded, a soft shadow */
			{
				dl->PopClipRect();
				for (int k = 3; k >= 1; --k)
					dl->AddRectFilled(
						ImVec2(o.x - 2.0f * k,
						       o.y - 1.0f * k + 4.0f),
						ImVec2(o.x + fv.w + 2.0f * k,
						       fv.oy + fv.h + 3.0f * k),
						IM_COL32(0, 0, 0, 22),
						14.0f + 2.0f * k);
				dl->AddRectFilled(
					o, ImVec2(o.x + fv.w, fv.oy + fv.h),
					IM_COL32(30, 30, 32, 236), 14.0f);
				dl->PushClipRect(
					o, ImVec2(fv.ox + fv.w, fv.oy + fv.h),
					false);
			} else
				dl->AddRectFilled(o, ImVec2(o.x + fv.w, fv.h),
						  bg);
			for (int i = 0; i < fv.n; ++i) {
				const float *r = fv.tile[i];
				ImVec2 a(o.x + r[0], fv.oy + r[1]),
					b(a.x + r[2], a.y + r[3]);
				int on = i == fv.cursor;
				dl->AddRectFilled(a, b, on ? cell_on : cell,
						  round);
				if (on)
					dl->AddRect(a, b, tint, round, 0, 2.0f);
				/* a chevron at the right, secondary (an alert's choices: none, their names centred in tint) */
				float cx = b.x - 16.0f, cy = (a.y + b.y) * 0.5f,
				      k = 5.0f;
				if (!fv.alert) {
					dl->AddLine(ImVec2(cx - k * 0.6f,
							   cy - k),
						    ImVec2(cx + k * 0.4f, cy),
						    second, 2.0f);
					dl->AddLine(ImVec2(cx + k * 0.4f, cy),
						    ImVec2(cx - k * 0.6f,
							   cy + k),
						    second, 2.0f);
				}
				/* its caption in the system font (modern.c: the window's fixed ones; else its lettering is cut in) */
				if (fv.label[i][0]) {
					ImFont *lf = (ImFont *)xi_panel_font(1);
					lf = lf ? lf : f;
					const float ls = std::min(17.0f,
								  r[3] * 0.4f),
						    room = r[2] -
							   (fv.alert ? 24.0f :
								       46.0f);
					std::string text = fv.label[i];
					ImVec2 ts = lf->CalcTextSizeA(
						ls, FLT_MAX, 0.0f,
						text.c_str());
					while (ts.x > room && text.size() > 1) {
						text.pop_back();
						ts = lf->CalcTextSizeA(
							ls, FLT_MAX, 0.0f,
							(text + "...").c_str());
					}
					if (text != fv.label[i])
						text += "...";
					if (fv.alert)
						dl->AddText(
							lf, ls,
							ImVec2(a.x + (r[2] -
								      ts.x) * 0.5f,
							       a.y + (r[3] -
								      ts.y) * 0.5f),
							tint, text.c_str());
					else
						dl->AddText(
							lf, ls,
							ImVec2(a.x + 16.0f,
							       a.y + (r[3] -
								      ts.y) * 0.5f),
							label, text.c_str());
				}
			}
			/* an alert's title: the game's question (modern.c: the NPC's line that asked it, or the window's
             * own), semibold, wrapped across the card over its choices */
			if (fv.alert && fv.title[0]) {
				ImFont *tf = (ImFont *)xi_panel_font(1);
				tf = tf ? tf : f;
				const float pad = fv.w > 600.0f ? 16.0f : 12.0f;
				dl->AddText(tf, 16.0f,
					    ImVec2(o.x + pad,
						   fv.oy + fv.top + pad),
					    label, fv.title, NULL,
					    fv.w - 2 * pad -
						    (fv.nbtn ? 30.0f : 0.0f));
			}
			for (int i = 0; i < fv.nbtn; ++i) {
				const float *r = fv.btn[i];
				ImVec2 a(o.x + r[0], fv.oy + r[1]),
					b(a.x + r[2], a.y + r[3]);
				if (!strcmp(fv.btn_label[i],
					    "close")) /* a small close: a grey disc with an x, its touch the 44 around it */
				{
					ImVec2 c((a.x + b.x) * 0.5f,
						 (a.y + b.y) * 0.5f);
					dl->AddCircleFilled(c, 14.0f,
							    IM_COL32(118, 118,
								     128, 60));
					dl->AddLine(ImVec2(c.x - 5, c.y - 5),
						    ImVec2(c.x + 5, c.y + 5),
						    second, 2.0f);
					dl->AddLine(ImVec2(c.x + 5, c.y - 5),
						    ImVec2(c.x - 5, c.y + 5),
						    second, 2.0f);
					continue;
				}
				float cap =
					r[3] * 0.5f < 14.0f ?
						r[3] * 0.5f :
						14.0f; /* a tinted capsule */
				dl->AddRectFilled(a, b, tint_bg, cap);
				if (!strcmp(fv.btn_label[i], "prev") ||
				    !strcmp(fv.btn_label[i],
					    "next")) /* (round 9) the pager's chevrons */
				{
					ImVec2 c((a.x + b.x) * 0.5f,
						 (a.y + b.y) * 0.5f);
					float d = fv.btn_label[i][0] == 'p' ?
							  1.0f :
							  -1.0f;
					dl->AddLine(ImVec2(c.x + 4 * d,
							   c.y - 8),
						    ImVec2(c.x - 4 * d, c.y),
						    tint, 2.5f);
					dl->AddLine(ImVec2(c.x - 4 * d, c.y),
						    ImVec2(c.x + 4 * d,
							   c.y + 8),
						    tint, 2.5f);
					continue;
				}
				float fs = 17.0f;
				ImVec2 ts = f->CalcTextSizeA(fs, FLT_MAX, 0.0f,
							     fv.btn_label[i]);
				dl->AddText(f, fs,
					    ImVec2(a.x + (r[2] - ts.x) * 0.5f,
						   a.y + (r[3] - ts.y) * 0.5f),
					    tint, fv.btn_label[i]);
			}
			if (fv.kind == MODERN_FU_TALK &&
			    modern_fullui_bubble_on()) /* (showcase) /fullui bubble on: the r17n speech bubble */
			{
				/* (r17n, Onzozo: "make the NPC dialog box look like FF14's chat window ... kind of looks like a speech
                 * bubble") the talk bubble, our own design: a flat rounded bubble low in the middle (touch.c docks the
                 * band above the tray, between the pad's parts), a name tab on its top-left edge when the line names
                 * its speaker (modern.c, never guessed), a small tail at its foot, the game's words with the game's
                 * own line breaks, typed out (about 60 letters a second; lines broken as the whole text breaks, so no
                 * word jumps), a soft breathing chevron once all are out (the game waits for the tap). No sheen, no
                 * rim light. A tap anywhere is the game's Enter, one a tap (modern_fullui_touch). modern.c hands a line
                 * that was not read (none, or U+FFFD in it) back to the game's own window, so no bubble is empty; the
                 * same test here draws nothing. As tall as its text (modern_fullui_talk_h: the band raised to it) */
				const char *t = fv.talk;
				int readable = 0;
				for (const char *p = t; *p; ++p) {
					if ((unsigned char)p[0] == 0xEF &&
					    (unsigned char)p[1] == 0xBF &&
					    (unsigned char)p[2] == 0xBD) {
						readable = 0;
						break;
					}
					readable |= *p != ' ' && *p != '\n';
				}
				if (readable) {
					ImFont *fr = (ImFont *)xi_panel_font(0);
					ImFont *fsb =
						(ImFont *)xi_panel_font(1);
					fr = fr ? fr : f, fsb = fsb ? fsb : f;
					/* the theme, as the host knows it: Lua sends the theme's backdrop on each change (xi.panel.glass_style,
                     * xi_ui_theme tok.blur: Dark glass 22 / 1.9 / .92, FFXI blue 18 / 1.5 / .85, Light glass 24 / 1.8 / 1.35);
                     * the colours are the theme table's (surface, stroke, text, text2, accent, on_accent) */
					const int th =
						g_glass_bright > 1.1f ?
							2 :
						g_glass_sat < 1.7f ?
							1 :
							0; /* 0 dark, 1 FFXI blue, 2 light */
					const ImU32 b_fill =
						th == 2 ? IM_COL32(250, 250,
								   252, 255) :
						th == 1 ? IM_COL32(24, 42, 120,
								   255) :
							  IM_COL32(28, 28, 30,
								   255);
					const ImU32 b_stroke =
						th == 2 ? IM_COL32(60, 60, 67,
								   46) :
						th == 1 ? IM_COL32(196, 214,
								   255, 158) :
							  IM_COL32(255, 255,
								   255, 56);
					const ImU32 b_text =
						th == 2 ?
							IM_COL32(0, 0, 0, 230) :
						th == 1 ? IM_COL32(244, 246,
								   255, 255) :
							  IM_COL32(255, 255,
								   255, 245);
					const ImU32 b_tab =
						th == 2 ? IM_COL32(0, 122, 255,
								   255) :
						th == 1 ? IM_COL32(243, 207,
								   106, 255) :
							  IM_COL32(10, 132, 255,
								   255);
					const ImU32 b_tab_text =
						th == 1 ? IM_COL32(14, 26, 51,
								   255) :
							  IM_COL32(255, 255,
								   255, 255);
					const int mk_a = th == 2 ? 168 :
							 th == 1 ? 255 :
								   158;
					const ImU32 b_shadow =
						th == 2 ?
							IM_COL32(0, 0, 0, 28) :
							IM_COL32(0, 0, 0, 56);
					/* the bubble's measures (points): corner, name tab, tail, the text's margins */
					const float m = fv.floating ? 0.0f :
								      8.0f,
						    R = 18.0f, padx = 18.0f,
						    tab_h = 24.0f,
						    tab_fs = 14.0f,
						    tail_h = 10.0f;
					const int has_who = fv.talk_who[0] != 0;
					const float top_in =
						has_who ?
							tab_h * 0.5f :
							0.0f; /* the tab's lower half over the body */
					const float text_top =
						has_who ?
							tab_h * 0.5f + 8.0f :
							14.0f; /* the body's top to the first line */
					const float text_bot =
						18.0f; /* the last line to the body's foot (the chevron there) */
					ImVec2 a(o.x + m, o.y + m);
					float bx1 = o.x + fv.w - m;
					float wrap = bx1 - a.x - 2 * padx;
					size_t len = strlen(t);
					const char *end = t + len;
					/* the lines as drawn: each '\n' the game's own break, else broken at a word (or a character, Japanese) */
					auto lines_of = [&](float size) {
						int nl_count = 0;
						const char *s0 = t;
						while (s0 < end) {
							const char *nl =
								(const char *)memchr(
									s0,
									'\n',
									end - s0);
							const char *le =
								fr->CalcWordWrapPosition(
									size,
									s0,
									nl ? nl :
									     end,
									wrap);
							if (le <= s0)
								le = nl ? nl :
									  end;
							++nl_count;
							const char *p = le;
							while (p < end &&
							       *p == ' ')
								++p;
							if (p < end &&
							    *p == '\n')
								++p;
							s0 = p;
						}
						return nl_count;
					};
					float body = 18.0f;
					int nlines = lines_of(body);
					modern_fullui_talk_h(
						2 * m + top_in + text_top +
						(float)nlines * body * 1.25f +
						text_bot +
						tail_h); /* (under the strip) */
					float by1 = fv.oy + fv.h - m - tail_h,
					      by0 = a.y + top_in;
					float room = by1 - text_bot -
						     (by0 + text_top);
					while ((float)nlines * body * 1.25f >
						       room &&
					       body > 15.0f) /* longer than the band can be: smaller, to 15 (never cut at its start) */
						body -= 1.0f,
							nlines = lines_of(body);
					const float lh = body * 1.25f;
					/* the tail: a small notch at the foot, near the left, leaning out */
					const float tx0 = a.x + 26.0f,
						    tx1 = a.x + 44.0f;
					const ImVec2 tip(a.x + 20.0f,
							 by1 + tail_h);
					/* a soft shadow (flat: one layer, no light) */
					dl->PushClipRectFullScreen();
					dl->AddRectFilled(
						ImVec2(a.x, by0 + 2.0f),
						ImVec2(bx1, by1 + 2.0f),
						b_shadow, R);
					dl->PopClipRect();
					/* the bubble: body, tail, a hairline round both (the body's line opened where the tail joins it) */
					dl->AddRectFilled(ImVec2(a.x, by0),
							  ImVec2(bx1, by1),
							  b_fill, R);
					dl->AddTriangleFilled(
						ImVec2(tx0, by1 - 1.0f),
						ImVec2(tx1, by1 - 1.0f), tip,
						b_fill);
					dl->AddRect(ImVec2(a.x, by0),
						    ImVec2(bx1, by1), b_stroke,
						    R, 0, 1.0f);
					dl->AddRectFilled(
						ImVec2(tx0 + 0.5f, by1 - 1.0f),
						ImVec2(tx1 - 0.5f, by1 + 1.0f),
						b_fill);
					dl->AddLine(ImVec2(tx0, by1), tip,
						    b_stroke, 1.0f);
					dl->AddLine(ImVec2(tx1, by1), tip,
						    b_stroke, 1.0f);
					/* the typewriter: restarts when the line changes */
					static std::string tw_text;
					static double tw_t0 = 0.0;
					double now = ImGui::GetTime();
					if (tw_text != t)
						tw_text = t, tw_t0 = now;
					size_t shown =
						(size_t)((now - tw_t0) * 60.0);
					if (shown > len)
						shown = len;
					while (shown < len && shown > 0 &&
					       ((unsigned char)t[shown] &
						0xC0) ==
						       0x80) /* (never inside a letter) */
						++shown;
					const int done = shown >= len;
					/* who speaks: a tab on the top-left edge, the name semibold (cut with "..." past the bubble's room) */
					if (has_who) {
						std::string nm = fv.talk_who;
						const float maxw =
							std::max(60.0f,
								 wrap - 40.0f) -
							24.0f;
						ImVec2 ws = fsb->CalcTextSizeA(
							tab_fs, FLT_MAX, 0.0f,
							nm.c_str());
						if (ws.x > maxw) {
							while (!nm.empty() &&
							       fsb->CalcTextSizeA(
									  tab_fs,
									  FLT_MAX,
									  0.0f,
									  (nm +
									   "...")
										  .c_str())
									       .x >
								       maxw) {
								nm.pop_back();
								while (!nm.empty() &&
								       ((unsigned char)nm
										.back() &
									0xC0) ==
									       0x80) /* (never half a letter) */
									nm.pop_back();
								if (!nm.empty() &&
								    (unsigned char)nm
										    .back() >=
									    0xC0)
									nm.pop_back();
							}
							while (!nm.empty() &&
							       nm.back() == ' ')
								nm.pop_back();
							nm += "...";
							ws = fsb->CalcTextSizeA(
								tab_fs, FLT_MAX,
								0.0f,
								nm.c_str());
						}
						ImVec2 p0(a.x + 14.0f, a.y),
							p1(p0.x + ws.x + 24.0f,
							   a.y + tab_h);
						dl->AddRectFilled(p0, p1, b_tab,
								  tab_h * 0.5f);
						dl->AddText(
							fsb, tab_fs,
							ImVec2(p0.x + 12.0f,
							       p0.y + (tab_h -
								       ws.y) * 0.5f),
							b_tab_text, nm.c_str());
					}
					/* the lines as the whole text breaks them, each drawn up to what is out */
					float y = by0 + text_top;
					dl->PushClipRect(
						ImVec2(a.x + padx - 2.0f,
						       y - 2.0f),
						ImVec2(bx1 - padx + 2.0f,
						       by1 - 4.0f),
						true);
					const char *s0 = t;
					const char *lim = t + shown;
					float ly = y;
					while (s0 < end && s0 < lim) {
						const char *nl =
							(const char *)memchr(
								s0, '\n',
								end - s0);
						const char *le =
							fr->CalcWordWrapPosition(
								body, s0,
								nl ? nl : end,
								wrap);
						if (le <= s0)
							le = nl ? nl : end;
						const char *de = le < lim ? le :
									    lim;
						if (de > s0)
							dl->AddText(
								fr, body,
								ImVec2(a.x + padx,
								       ly),
								b_text, s0, de);
						ly += lh;
						const char *p = le;
						while (p < end && *p == ' ')
							++p;
						if (p < end && *p == '\n')
							++p;
						s0 = p;
					}
					dl->PopClipRect();
					/* all out: the game waits for the tap - a small chevron in the foot's right corner, breathing */
					if (done) {
						float pulse =
							0.55f +
							0.45f * sinf((float)now *
								     3.0f);
						ImU32 gc =
							(b_text & 0x00FFFFFFu) |
							((ImU32)(mk_a * pulse)
							 << IM_COL32_A_SHIFT);
						if (th == 1)
							gc = (b_tab &
							      0x00FFFFFFu) |
							     ((ImU32)(mk_a *
								      pulse)
							      << IM_COL32_A_SHIFT); /* (FFXI blue: its gold) */
						ImVec2 cv(bx1 - padx,
							  by1 - 10.0f +
								  1.5f * pulse);
						dl->AddTriangleFilled(
							ImVec2(cv.x - 5.0f,
							       cv.y - 3.0f),
							ImVec2(cv.x + 5.0f,
							       cv.y - 3.0f),
							ImVec2(cv.x,
							       cv.y + 3.0f),
							gc);
					}
				}
			} else if (fv.kind ==
				   MODERN_FU_TALK) /* (showcase) /fullui bubble off: the round-11 story card, as before */
			{
				/* (round 11, the remaster) a story card: who speaks on a name plate, what they say typed out
                 * (about 60 letters a second, the lines broken as the whole line will be, so no word jumps),
                 * a soft pulsing marker at its foot once it is all out. A tap anywhere is the game's Enter, as
                 * before (the game's own window, under ours, finishes its line first). As tall as its text
                 * (modern_fullui_talk_h: the band raised to it) */
				ImFont *fr = (ImFont *)xi_panel_font(0);
				ImFont *fsb = (ImFont *)xi_panel_font(1);
				fr = fr ? fr : f, fsb = fsb ? fsb : f;
				const float m = fv.floating ? 0.0f : 8.0f,
					    pad = 16.0f, hs = 15.0f,
					    hrow = 28.0f;
				float body = 19.0f;
				ImVec2 a(o.x + m, o.y + m),
					b(o.x + fv.w - m, 0.0f);
				const char *t = fv.talk[0] ? fv.talk : "...";
				float wrap = fv.w - 2 * m - 2 * pad;
				ImVec2 ts = fr->CalcTextSizeA(body, FLT_MAX,
							      wrap, t);
				modern_fullui_talk_h(
					2 * m + 2 * pad + hrow + 8.0f + ts.y +
					10.0f); /* (under the strip) */
				b.y = fv.oy + fv.h - m;
				float y = a.y + pad - 2.0f;
				float room =
					b.y - pad - 10.0f - (y + hrow + 8.0f);
				while (ts.y > room &&
				       body > 15.0f) /* longer than the band can be: smaller, to 15 (never cut at its start) */
					body -= 1.0f,
						ts = fr->CalcTextSizeA(
							body, FLT_MAX, wrap, t);
				if (!fv.floating) /* (floating: the popover is the card) */
					dl->AddRectFilled(a, b, group, 18.0f);
				/* the card's light: a faint sheen from the top, a hairline rim */
				dl->AddRectFilledMultiColor(
					ImVec2(a.x + 1, a.y + 1),
					ImVec2(b.x - 1, a.y + 40.0f),
					IM_COL32(255, 255, 255, 14),
					IM_COL32(255, 255, 255, 14),
					IM_COL32(255, 255, 255, 0),
					IM_COL32(255, 255, 255, 0));
				dl->AddRect(a, b, IM_COL32(255, 255, 255, 26),
					    fv.floating ? 14.0f : 18.0f, 0,
					    1.0f);
				/* the typewriter: restarts when the line changes */
				static std::string tw_text;
				static double tw_t0 = 0.0;
				double now = ImGui::GetTime();
				if (tw_text != t)
					tw_text = t, tw_t0 = now;
				size_t len = strlen(t);
				size_t shown = (size_t)((now - tw_t0) * 60.0);
				if (shown > len)
					shown = len;
				while (shown < len && shown > 0 &&
				       ((unsigned char)t[shown] & 0xC0) ==
					       0x80) /* (never inside a letter) */
					++shown;
				const int done = shown >= len;
				/* who speaks: a name plate (indigo capsule, the name semibold) */
				if (fv.talk_who[0]) {
					ImVec2 ws = fsb->CalcTextSizeA(
						hs, FLT_MAX, 0.0f, fv.talk_who);
					float pw = ws.x + 28.0f;
					if (pw > wrap)
						pw = wrap;
					ImVec2 p0(a.x + pad - 4.0f, y),
						p1(p0.x + pw, y + hrow);
					dl->AddRectFilled(p0, p1,
							  IM_COL32(94, 92, 230,
								   255),
							  hrow * 0.5f);
					dl->AddRectFilled(
						ImVec2(p0.x + 1, p0.y + 1),
						ImVec2(p1.x - 1,
						       p0.y + hrow * 0.5f),
						IM_COL32(255, 255, 255, 34),
						hrow * 0.5f,
						ImDrawFlags_RoundCornersTop);
					dl->PushClipRect(p0, p1, true);
					dl->AddText(fsb, hs,
						    ImVec2(p0.x + 14.0f,
							   y + (hrow -
								ws.y) * 0.5f),
						    label, fv.talk_who);
					dl->PopClipRect();
				}
				y += hrow + 8.0f;
				/* the lines as the whole text breaks them, each drawn up to what is out */
				dl->PushClipRect(ImVec2(a.x + pad, y),
						 ImVec2(b.x - pad, b.y - 4.0f),
						 true);
				const char *s0 = t;
				const char *end = t + len;
				const char *lim = t + shown;
				float ly = y, lh = body * 1.22f;
				while (s0 < end && s0 < lim) {
					const char *nl = (const char *)memchr(
						s0, '\n', end - s0);
					const char *le =
						fr->CalcWordWrapPosition(
							body, s0, nl ? nl : end,
							wrap);
					if (le <= s0)
						le = nl ? nl : end;
					const char *de = le < lim ? le : lim;
					if (de > s0)
						dl->AddText(fr, body,
							    ImVec2(a.x + pad,
								   ly),
							    label, s0, de);
					ly += lh;
					s0 = le;
					while (s0 < end &&
					       (*s0 == ' ' || *s0 == '\n' ||
						*s0 == '\r'))
						++s0;
				}
				dl->PopClipRect();
				/* all out: the marker (a small down chevron, breathing) */
				if (done) {
					float pulse =
						0.55f +
						0.45f * sinf((float)now * 3.0f);
					ImU32 gc = IM_COL32(235, 235, 245,
							    (int)(200 * pulse));
					ImVec2 cv(b.x - pad - 4.0f,
						  b.y - pad + 2.0f +
							  2.0f * pulse);
					dl->AddTriangleFilled(
						ImVec2(cv.x - 6.0f,
						       cv.y - 4.0f),
						ImVec2(cv.x + 6.0f,
						       cv.y - 4.0f),
						ImVec2(cv.x, cv.y + 3.0f), gc);
				}
			}
			dl->PopClipRect();
		}
	}
	/* the readout box (portrait, xi.panel.readout): display only, its addon draws inside it */
	int rbw = g_readout_box.w, rbh = g_readout_box.h;
	if (g_readout_owner && rbw > 0 && rbh > 0 && !fan) {
		ImGui::SetNextWindowPos(ImVec2((float)g_readout_box.x / scale,
					       (float)g_readout_box.y / scale));
		ImGui::SetNextWindowSize(
			ImVec2((float)rbw / scale, (float)rbh / scale));
		ImGuiWindowFlags rf = ImGuiWindowFlags_NoDecoration |
				      ImGuiWindowFlags_NoInputs |
				      ImGuiWindowFlags_NoBackground |
				      ImGuiWindowFlags_NoSavedSettings |
				      ImGuiWindowFlags_NoFocusOnAppearing |
				      ImGuiWindowFlags_NoNav |
				      ImGuiWindowFlags_NoScrollbar |
				      ImGuiWindowFlags_NoMove;
		ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0, 0));
		if (ImGui::Begin("##xi_readout", NULL, rf)) {
			/* Full UI's iOS pad (round 6): the readout an iOS grouped card - secondarySystemBackground, 13 pt
             * corners. Its addon (readout.lua) is not ours to change: it draws its own well (or the job skin's
             * frame) and its text; the well is made see-through here (any shape of its own that covers the box
             * whole), its text left as it draws it */
			ImDrawList *rl = ImGui::GetWindowDrawList();
			const int card = modern_fullui_pad_ios() &&
					 !g_readout_own_card;
			ImVec2 b0 = ImGui::GetWindowPos(),
			       b1(b0.x + (float)rbw / scale,
				  b0.y + (float)rbh / scale);
			if (card)
				rl->AddRectFilled(b0, b1,
						  IM_COL32(28, 28, 30, 255),
						  13.0f);
			int v0 = rl->VtxBuffer.Size,
			    c0 = rl->CmdBuffer.Size > 0 ?
					 rl->CmdBuffer.Size - 1 :
					 0;
			struct xi_event e;
			memset(&e, 0, sizeof e);
			e.name = "readout";
			e.x = (int)((float)rbw / scale),
			e.y = (int)((float)rbh / scale);
			e.msg = 1;
			ImGuiErrorRecoveryState st;
			ImGui::ErrorRecoveryStoreState(&st);
			xi_raise_to(g_readout_owner, &e);
			ImGui::ErrorRecoveryTryToRecoverState(&st);
			if (card)
				readout_clear_well(rl, v0, c0, b0, b1);
		}
		ImGui::End();
		ImGui::PopStyleVar();
	}
	if (panel_font)
		ImGui::PopFont();
	ImGui::ErrorRecoveryTryToRecoverState(&rec);
	g_in_frame = was_in_frame;
	ImGui::Render();
	ImDrawData *dd = ImGui::GetDrawData();
	if (dd && dd->Textures)
		for (ImTextureData *td : *dd->Textures)
			if (td->Status != ImTextureStatus_OK)
				update_texture(td);
	ImGui::SetCurrentContext(main);
	g_panel_shown_x = x, g_panel_shown_y = y, g_panel_shown_w = w,
	g_panel_shown_h = h;
	g_panel_ready = 1;
}

/* From overlay(), on the present's path: the panel's frame into its target, then handed to the back
 * end; the back buffer is the target again after. */
#if defined(__ANDROID__)
extern "C" void android_pad_pixels(const void *argb, int w, int h); /* android_overlay.c */
#endif
static void panel_render(GfxTex *bb)
{
#if defined(__APPLE__) /* iOS: the band; macOS: the bands' window (host/bandwin.c) */
	if (!g_panel_ready || !g_panel_ctx || xi_headless) {
		gfx_set_panel(NULL, 0, 0, 0, 0);
		gfx_set_glass(NULL, 0, 0.0f, 1.0f, 1.0f);
		return;
	}
	uint32_t w = (uint32_t)g_panel_shown_w, h = (uint32_t)g_panel_shown_h;
	if (!g_panel_tex || g_panel_tw != w || g_panel_th != h) {
		gfx_set_panel(NULL, 0, 0, 0, 0);
		if (g_panel_tex)
			gfx_tex_destroy(g_panel_tex);
		g_panel_tex = gfx_tex_create(GFX_TEX_2D, 21 /* A8R8G8B8 */, w,
					     h, 1, GFX_USE_RT);
		g_panel_tw = w, g_panel_th = h;
	}
	if (!g_panel_tex)
		return;
	gfx_set_targets(g_panel_tex, 0, 0, NULL);
	uint32_t vp[6] = { 0, 0, w, h, 0, 0 };
	float one = 1.0f;
	memcpy(&vp[5], &one, 4);
	int fan =
		g_panel_fan ||
		g_panel_float; /* (Full UI's floating layout: see-through as the fans are) */
	gfx_clear(0, NULL, 1 /* D3DCLEAR_TARGET */,
		  fan ? 0x00000000u : PANEL_BG, 1.0f, 0,
		  vp); /* fans: clear, see-through */
	draw_setup(w, h);
	ImGuiContext *main = ImGui::GetCurrentContext();
	ImGui::SetCurrentContext(g_panel_ctx);
	render_draw_data(ImGui::GetDrawData(), w, h);
	ImGui::SetCurrentContext(main);
	gfx_set_targets(bb, 0, 0, NULL);
	/* (hot-flap) a game menu session's transition (modern_fullui_look / modern_strip_look; 1, 1 at rest): Full UI's layer,
     * or the strip's band, scaled about its own centre and faded - nothing travels across the screen. Cosmetic only: the
     * state is fu_session.h's. (The strip's opaque band goes the see-through way only while it fades: the same picture) */
	float zs = 1.0f, za = 1.0f;
	if (fan)
		modern_fullui_look(&zs, &za);
	else if (g_panel_strip)
		modern_strip_look(&zs, &za);
	gfx_set_panel_see_through(fan || za < 1.0f);
	const int zw = (int)((float)w * zs + 0.5f),
		  zh = (int)((float)h * zs + 0.5f);
	gfx_set_panel_alpha(za);
	gfx_set_panel(g_panel_tex, g_panel_shown_x + ((int)w - zw) / 2,
		      g_panel_shown_y + ((int)h - zh) / 2, zw, zh);
	/* (visuals) the glass under the floating layout's panels (only see-through: an opaque band has no picture under it) */
	{
		GfxGlass gl[48];
		int n = 0;
		const float k = g_panel_scale_now > 0.0f ? g_panel_scale_now :
							   1.0f;
		if (fan && g_glass_on)
			for (const PanelGlass &q : g_glass) {
				if (n == 48)
					break;
				/* (hot-flap) the glass with the layer: scaled about its centre, faded */
				const float cx = (float)g_panel_shown_x +
						 (float)w * 0.5f,
					    cy = (float)g_panel_shown_y +
						 (float)h * 0.5f;
				gl[n].x =
					cx + ((float)g_panel_shown_x + q.x * k -
					      cx) * zs,
				gl[n].y =
					cy + ((float)g_panel_shown_y + q.y * k -
					      cy) * zs;
				gl[n].w = q.w * k * zs, gl[n].h = q.h * k * zs,
				gl[n].r = q.r * k * zs, gl[n].a = q.a * za;
				++n;
			}
		gfx_set_glass(gl, n, g_glass_sigma * k, g_glass_sat,
			      g_glass_bright);
	}
#elif defined(__ANDROID__)
	/* the handheld's second screen (GameActivity's PadScreen): the panel's target read back (a frame or
	 * two late, never waiting) and its pixels handed to the view there; nothing over the game */
	if (!g_panel_ready || !g_panel_ctx || xi_headless) {
		android_pad_pixels(NULL, 0, 0);
		return;
	}
	uint32_t w = (uint32_t)g_panel_shown_w, h = (uint32_t)g_panel_shown_h;
	if (!g_panel_tex || g_panel_tw != w || g_panel_th != h) {
		if (g_panel_tex)
			gfx_tex_destroy(g_panel_tex);
		g_panel_tex = gfx_tex_create(GFX_TEX_2D, 21 /* A8R8G8B8 */, w,
					     h, 1, GFX_USE_RT);
		g_panel_tw = w, g_panel_th = h;
	}
	if (!g_panel_tex)
		return;
	gfx_set_targets(g_panel_tex, 0, 0, NULL);
	uint32_t vp[6] = { 0, 0, w, h, 0, 0 };
	float one = 1.0f;
	memcpy(&vp[5], &one, 4);
	gfx_clear(0, NULL, 1 /* D3DCLEAR_TARGET */, PANEL_BG, 1.0f, 0, vp);
	draw_setup(w, h);
	ImGuiContext *main = ImGui::GetCurrentContext();
	ImGui::SetCurrentContext(g_panel_ctx);
	render_draw_data(ImGui::GetDrawData(), w, h);
	ImGui::SetCurrentContext(main);
	gfx_set_targets(bb, 0, 0, NULL);
	static std::vector<uint32_t> px;
	px.resize((size_t)w * h);
	gfx_tex_read_async(g_panel_tex, 0, 0, px.data(), w * 4);
	android_pad_pixels(px.data(), (int)w, (int)h);
#else
	(void)bb;
#endif
}

/* (visuals) xi.panel.glass(x, y, w, h, r [, a]): the picture under this rect shows blurred this frame (Full UI's floating
 * layout, while the panel's frame is being drawn); clipped to the current window's clip rect. Returns false when not
 * taken (no panel frame, off, or full) */
extern "C" int xi_panel_glass(float x, float y, float w, float h, float r,
			      float a)
{
	if (!g_glass_on || !g_panel_ctx ||
	    ImGui::GetCurrentContext() != g_panel_ctx || g_glass.size() >= 48 ||
	    w <= 0.0f || h <= 0.0f || a <= 0.0f)
		return 0;
	ImGuiWindow *win = GImGui->CurrentWindow;
	if (win) {
		ImVec2 c0 = win->DrawList->GetClipRectMin(),
		       c1 = win->DrawList->GetClipRectMax();
		float x0 = std::max(x, c0.x), y0 = std::max(y, c0.y),
		      x1 = std::min(x + w, c1.x), y1 = std::min(y + h, c1.y);
		if (x1 <= x0 || y1 <= y0)
			return 0;
		x = x0, y = y0, w = x1 - x0, h = y1 - y0;
	}
	g_glass.push_back({ x, y, w, h, std::max(0.0f, r), std::min(1.0f, a) });
	return 1;
}
/* xi.panel.glass_style(blur_pt, saturation, brightness [, on]): the theme's backdrop (THEME_SPEC --blur); on false: none */
extern "C" void xi_panel_glass_style(float blur_pt, float sat, float bright,
				     int on)
{
	g_glass_sigma = std::max(0.0f, std::min(64.0f, blur_pt));
	g_glass_sat = std::max(0.0f, std::min(3.0f, sat));
	g_glass_bright = std::max(0.2f, std::min(2.0f, bright));
	g_glass_on = on;
}
extern "C" int xi_panel_glass_live(void)
{
#if defined(FFXI_IOS)
	return g_glass_on;
#else
	return 0;
#endif
}
