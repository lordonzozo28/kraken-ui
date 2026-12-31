/*
 * Chinese, Japanese and Korean glyphs for the addons' text.
 *
 * The addons' fonts hold Latin letters only. This file finds the system's CJK
 * fonts and adds them to every ImGui font as a last resort, so ImGui windows
 * and text objects show CJK text whatever font they use. gdifont_ffi.c takes
 * the same fonts for its own text.
 *
 * stb_truetype cannot read every system's fonts: iOS's Chinese one and the
 * variable Noto Sans CJK of Fedora and some Android phones have outlines it
 * does not know. The font the host carries (tools/make_cjk_font.py) comes last
 * and covers those.
 *
 * The fonts are looked for when the first CJK character is drawn. A player
 * with no CJK text never opens one.
 */
#include <stdio.h>
#include <string.h>

#include <string>
#include <utility>
#include <vector>

#include "imgui.h"
#include "imgui_internal.h"

extern "C" {
#include "host.h"
#include "plat.h"
}
#include "cjk.h"

#include <SDL3/SDL.h>

#if defined(_WIN32)
#include <windows.h>
#else
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#endif

/* --- the fonts ------------------------------------------------------------ */

enum Lang { JAPANESE, SIMPLIFIED, TRADITIONAL, KOREAN, ANY };

struct CjkFile {
	std::string path;
	const uint8_t *data; /* NULL when it can't be read */
	size_t size;
};

struct CjkFont {
	const uint8_t *data;
	size_t size;
	int index;
	float em_factor; /* ascent to descent, over the em */
};

/*
 * Each system's own fonts. A character has a different shape in each
 * language, so the player's language goes first.
 */
static const struct {
	Lang lang;
	const char *path;
	int index;
	const char *face; /* its PostScript name, where index varies */
} SYSTEM_FONTS[] = {
#if defined(__APPLE__)
	{ JAPANESE, "/System/Library/Fonts/ヒラギノ角ゴシック W3.ttc", 0 },
	/* iOS: every weight in one file, the thinnest first */
	{ JAPANESE, "/System/Library/Fonts/Core/HiraginoKakuGothic.ttc", 0,
	  "HiraginoSans-W4" },
	{ SIMPLIFIED, "/System/Library/Fonts/Hiragino Sans GB.ttc", 0 },
	{ SIMPLIFIED, "/System/Library/Fonts/LanguageSupport/PingFang.ttc", 0 },
	{ TRADITIONAL, "/System/Library/Fonts/STHeiti Light.ttc", 0 },
	{ KOREAN, "/System/Library/Fonts/AppleSDGothicNeo.ttc", 0 },
	{ KOREAN, "/System/Library/Fonts/Core/AppleSDGothicNeo.ttc", 0 },
	{ ANY, "/System/Library/Fonts/Supplemental/Arial Unicode.ttf", 0 },
#elif defined(_WIN32)
	{ JAPANESE, "C:\\Windows\\Fonts\\YuGothM.ttc", 0 },
	{ JAPANESE, "C:\\Windows\\Fonts\\meiryo.ttc", 0 },
	{ JAPANESE, "C:\\Windows\\Fonts\\msgothic.ttc", 0 },
	{ SIMPLIFIED, "C:\\Windows\\Fonts\\msyh.ttc", 0 },
	{ SIMPLIFIED, "C:\\Windows\\Fonts\\simsun.ttc", 0 },
	{ TRADITIONAL, "C:\\Windows\\Fonts\\msjh.ttc", 0 },
	{ KOREAN, "C:\\Windows\\Fonts\\malgun.ttf", 0 },
#else
	/* Android. Linux asks fontconfig. */
	{ JAPANESE, "/system/fonts/NotoSansCJK-Regular.ttc", 0 },
	{ KOREAN, "/system/fonts/NotoSansCJK-Regular.ttc", 1 },
	{ SIMPLIFIED, "/system/fonts/NotoSansCJK-Regular.ttc", 2 },
	{ TRADITIONAL, "/system/fonts/NotoSansCJK-Regular.ttc", 3 },
#endif
	{ ANY, NULL, 0 },
};

static std::vector<CjkFont> g_cjk;

/*
 * Maps the file into memory. These files are up to 60 MB, and only the parts
 * the drawn characters use are read from disk.
 */
static const uint8_t *map_file(const char *path, size_t *size)
{
	PlatStat st;
	if (!plat_stat(path, &st) || st.is_dir || !st.size)
		return NULL;
	*size = (size_t)st.size;
	void *p = NULL;
#if defined(_WIN32)
	HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL,
			       OPEN_EXISTING, 0, NULL);
	if (f == INVALID_HANDLE_VALUE)
		return NULL;
	HANDLE m = CreateFileMappingA(f, NULL, PAGE_READONLY, 0, 0, NULL);
	if (m) {
		p = MapViewOfFile(m, FILE_MAP_READ, 0, 0, 0);
		CloseHandle(m);
	}
	CloseHandle(f);
#else
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	if (fd < 0)
		return NULL;
	p = mmap(NULL, *size, PROT_READ, MAP_PRIVATE, fd, 0);
	close(fd);
	if (p == MAP_FAILED)
		p = NULL;
#endif
	return (const uint8_t *)p;
}

/* Adds the font if stb_truetype can read it and it has CJK characters. */
static int add_data(const uint8_t *data, size_t size, int index)
{
	const uint32_t ideograph = 0x4E00, hangul = 0xAC00;
	float em;
	if (!xi_font_has(data, index, ideograph, &em) &&
	    !xi_font_has(data, index, hangul, &em))
		return 0;
	g_cjk.push_back({ data, size, index, em });
	return 1;
}

static void add_font(const std::string &path, int index, const char *face)
{
	static std::vector<CjkFile> files;
	const CjkFile *file = NULL;
	for (auto &f : files)
		if (f.path == path)
			file = &f;
	if (!file) {
		size_t size = 0;
		const uint8_t *data = map_file(path.c_str(), &size);
		files.push_back({ path, data, size });
		file = &files.back();
	}
	if (!file->data)
		return;
	if (face) {
		int named = xi_font_face(file->data, face);
		if (named >= 0)
			index = named;
	}
	for (auto &f : g_cjk)
		if (f.data == file->data && f.index == index)
			return;
	int ok = add_data(file->data, file->size, index);
	xi_log_once(path.c_str(), "CJK text: %s%s", path.c_str(),
		    ok ? "" : " can't be used");
}

#if !defined(__APPLE__) && !defined(_WIN32)
/* fontconfig's best font for a language, as gui.cpp's fontconfig_file. */
static void add_fontconfig(const char *pattern)
{
	typedef struct FcPattern FcPattern;
	static void *lib = dlopen("libfontconfig.so.1", RTLD_NOW | RTLD_LOCAL);
	if (!lib)
		return;
	auto parse = (FcPattern * (*)(const unsigned char *))
		dlsym(lib, "FcNameParse");
	auto substitute = (int (*)(void *, FcPattern *,
				   int))dlsym(lib, "FcConfigSubstitute");
	auto defaults =
		(void (*)(FcPattern *))dlsym(lib, "FcDefaultSubstitute");
	auto match = (FcPattern * (*)(void *, FcPattern *, int *))
		dlsym(lib, "FcFontMatch");
	auto get_string =
		(int (*)(const FcPattern *, const char *, int,
			 unsigned char **))dlsym(lib, "FcPatternGetString");
	auto get_int = (int (*)(const FcPattern *, const char *, int,
				int *))dlsym(lib, "FcPatternGetInteger");
	auto destroy = (void (*)(FcPattern *))dlsym(lib, "FcPatternDestroy");
	if (!parse || !substitute || !defaults || !match || !get_string ||
	    !get_int || !destroy)
		return;
	FcPattern *pat = parse((const unsigned char *)pattern);
	if (!pat)
		return;
	substitute(NULL, pat, 0 /* FcMatchPattern */);
	defaults(pat);
	int result = 0;
	FcPattern *found = match(NULL, pat, &result);
	destroy(pat);
	if (!found)
		return;
	unsigned char *file = NULL;
	int index = 0;
	get_int(found, "index", 0, &index);
	/* The upper half of index names a variable font's instance. */
	if (get_string(found, "file", 0, &file) == 0 && file)
		add_font((const char *)file, index & 0xFFFF, NULL);
	destroy(found);
}
#endif

/* The languages in the order the player prefers them. */
static std::vector<Lang> languages(void)
{
	std::vector<Lang> out;
	int n = 0;
	SDL_Locale **locales = SDL_GetPreferredLocales(&n);
	for (int i = 0; locales && i < n; ++i) {
		std::string lang = locales[i]->language;
		std::string country =
			locales[i]->country ? locales[i]->country : "";
		if (lang == "ja")
			out.push_back(JAPANESE);
		else if (lang == "ko")
			out.push_back(KOREAN);
		else if (lang.compare(0, 2, "zh"))
			continue;
		else if ((lang + country).find("Hant") != std::string::npos ||
			 country == "TW" || country == "HK" || country == "MO")
			out.push_back(TRADITIONAL);
		else
			out.push_back(SIMPLIFIED);
	}
	SDL_free(locales);
	for (Lang l : { JAPANESE, SIMPLIFIED, TRADITIONAL, KOREAN, ANY })
		out.push_back(l);
	return out;
}

static void find_fonts(void)
{
	static int done;
	if (done)
		return;
	done = 1;
	/* The player's own choice. */
	for (const char *ext : { ".ttf", ".otf", ".ttc" })
		add_font(std::string(xi_data_dir()) + "fonts/cjk" + ext, 0,
			 NULL);
	for (Lang lang : languages()) {
#if !defined(__APPLE__) && !defined(_WIN32)
		/*
		 * Noto by name first: where fontconfig has no rules for it
		 * (Arch), any language gets the Korean face.
		 */
		static const char *const PATTERNS[] = {
			"Noto Sans CJK JP,sans:lang=ja",
			"Noto Sans CJK SC,sans:lang=zh-cn",
			"Noto Sans CJK TC,sans:lang=zh-tw",
			"Noto Sans CJK KR,sans:lang=ko"
		};
		if (lang != ANY)
			add_fontconfig(PATTERNS[lang]);
#endif
		for (auto &f : SYSTEM_FONTS)
			if (f.path && f.lang == lang)
				add_font(f.path, f.index, f.face);
	}
	size_t size;
	const char *own = xi_embedded("font/NotoSansCJKsc-Subset", &size);
	if (own)
		add_data((const uint8_t *)own, size, 0);
}

extern "C" int xi_cjk_char(uint32_t c)
{
	static const uint32_t RANGES[][2] = {
		{ 0x1100, 0x11FF }, /* Hangul Jamo */
		{ 0x203B, 0x203B }, /* reference mark */
		{ 0x2150, 0x27BF }, /* Roman numerals, arrows, shapes */
		{ 0x2E80, 0x9FFF }, /* radicals, kana, ideographs */
		{ 0xA960, 0xA97F }, /* Hangul Jamo */
		{ 0xAC00, 0xD7FF }, /* Hangul */
		{ 0xF900, 0xFAFF }, /* compatibility ideographs */
		{ 0xFE30, 0xFE4F }, /* vertical forms */
		{ 0xFF00, 0xFFEF }, /* full and half width forms */
	};
	for (auto &r : RANGES)
		if (c >= r[0] && c <= r[1])
			return 1;
	return 0;
}

extern "C" int xi_cjk_font(int i, const uint8_t **data, int *index)
{
	find_fonts();
	if (i < 0 || i >= (int)g_cjk.size())
		return 0;
	const CjkFont &f = g_cjk[i];
	*data = f.data;
	*index = f.index;
	return 1;
}

/* --- ImGui's font source -------------------------------------------------- */

/*
 * CJK glyphs fill their em, and Latin fonts leave room above and below. This
 * is the em's share of the line that makes the two look the same size.
 */
static const float EM_OF_LINE = 0.87f;

/* One ImGui font's view of the CJK fonts: a stb_truetype source for each. */
struct CjkSource {
	struct Face {
		ImFontConfig cfg;
		int ok;
	};
	std::vector<Face> faces;
};

static const ImFontLoader *stb(void)
{
	return ImFontAtlasGetFontLoaderForStbTruetype();
}

static bool source_init(ImFontAtlas *, ImFontConfig *src)
{
	src->SizePixels = src->DstFont->Sources[0]->SizePixels;
	src->FontLoaderData = IM_NEW(CjkSource)();
	return true;
}

static void source_destroy(ImFontAtlas *atlas, ImFontConfig *src)
{
	CjkSource *s = (CjkSource *)src->FontLoaderData;
	if (s)
		for (auto &f : s->faces)
			if (f.ok)
				stb()->FontSrcDestroy(atlas, &f.cfg);
	IM_DELETE(s);
	src->FontLoaderData = NULL;
}

/* The first CJK font with the character, as a source of src's font. */
static ImFontConfig *source_for(ImFontAtlas *atlas, ImFontConfig *src,
				ImWchar c)
{
	if (!xi_cjk_char(c))
		return NULL;
	CjkSource *s = (CjkSource *)src->FontLoaderData;
	const uint8_t *data;
	int index;
	for (int i = 0; xi_cjk_font(i, &data, &index); ++i) {
		if (i == (int)s->faces.size()) {
			CjkSource::Face f = { *src, 0 };
			f.cfg.FontLoader = stb();
			f.cfg.FontLoaderData = NULL;
			f.cfg.FontData = (void *)data;
			f.cfg.FontDataSize = (int)g_cjk[i].size;
			f.cfg.FontDataOwnedByAtlas = false;
			f.cfg.FontNo = (ImU32)index;
			/* A negative size is the em's already. */
			if (f.cfg.SizePixels > 0)
				f.cfg.SizePixels *=
					EM_OF_LINE * g_cjk[i].em_factor;
			f.ok = stb()->FontSrcInit(atlas, &f.cfg);
			s->faces.push_back(f);
		}
		CjkSource::Face &f = s->faces[i];
		if (f.ok && stb()->FontSrcContainsGlyph(atlas, &f.cfg, c))
			return &f.cfg;
	}
	return NULL;
}

static bool source_contains(ImFontAtlas *atlas, ImFontConfig *src, ImWchar c)
{
	return source_for(atlas, src, c) != NULL;
}

static bool source_glyph(ImFontAtlas *atlas, ImFontConfig *src,
			 ImFontBaked *baked, void *data, ImWchar c,
			 ImFontGlyph *glyph, float *advance)
{
	ImFontConfig *face = source_for(atlas, src, c);
	return face && stb()->FontBakedLoadGlyph(atlas, face, baked, data, c,
						 glyph, advance);
}

static const ImFontLoader *cjk_loader(void)
{
	static ImFontLoader loader;
	loader.Name = "xi_cjk";
	loader.FontSrcInit = source_init;
	loader.FontSrcDestroy = source_destroy;
	loader.FontSrcContainsGlyph = source_contains;
	loader.FontBakedLoadGlyph = source_glyph;
	return &loader;
}

static int has_cjk(const ImFont *font)
{
	for (const ImFontConfig *src : font->Sources)
		if (src->FontLoader == cjk_loader())
			return 1;
	return 0;
}

void xi_cjk_attach(ImFontAtlas *atlas)
{
	/* ImFontGlyph::SourceIdx has four bits. */
	const int max_sources = 16;

	for (int i = 0; i < atlas->Fonts.Size; ++i) {
		ImFont *font = atlas->Fonts[i];
		if (!font->Sources.Size || font->Sources.Size >= max_sources ||
		    has_cjk(font))
			continue;
		ImFontConfig cfg;
		cfg.MergeMode = true;
		cfg.FontLoader = cjk_loader();
		snprintf(cfg.Name, sizeof cfg.Name, "CJK");
		/* ImGui merges into the last font only. */
		std::swap(atlas->Fonts[i], atlas->Fonts.back());
		atlas->AddFont(&cfg);
		std::swap(atlas->Fonts[i], atlas->Fonts.back());
		/* Forget the characters already looked up and not found. */
		ImFontAtlasFontDiscardBakes(atlas, font, 0);
	}
}
