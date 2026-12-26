/*
 * SDL entry point of the iPhone app (docs/platforms/ios-dev.md). SDL_main.h
 * turns main() into SDL_main and runs it inside UIApplicationMain. This adds
 * the arguments in Documents/run.args, finds the game folder the player
 * copied into Documents, and logs to Documents/host64.log. Then it starts
 * the portable host (host64.c, with main renamed to xi_host_main).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <SDL3/SDL.h>
#ifdef XI_IOS_EMBED
/* In the launcher's app the launcher owns the app (UIApplicationMain): no SDL_main here */
#define SDL_MAIN_HANDLED
#endif
#include <SDL3/SDL_main.h>

#include "../../host/appdefaults.h"
#include "../../host/pol_req.h"
#include "../../runtime/portable/gfx.h"
#ifdef XI_IOS_EMBED
#include "../../host/signin/lsb_login.h"
#include "gwin.h"
#include "plat.h"
#include "winapi/ws2.h"
#endif

#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#endif
#include "stb_image.h"
#if defined(__clang__)
#pragma clang diagnostic pop
#endif

int xi_host_main(int argc, char **argv);
void touch_init(void); /* touch.c */

#define MAX_ARGS 64

/* Documents/run.args: one literal argument per line (no shell expansion), as on Android. */
static int read_args(const char *path, char **out, int room)
{
	FILE *f = fopen(path, "r");
	if (!f)
		return 0;
	int n = 0;
	char line[2048];
	while (n < room && fgets(line, sizeof line, f)) {
		size_t len = strcspn(line, "\r\n");
		line[len] = 0;
		if (len)
			out[n++] = strdup(line);
	}
	fclose(f);
	return n;
}

/*
 * The picture behind the game's black bars (gfx_set_wallpaper):
 * Documents/wallpaper.png or .jpg (the player's own, through the Files app),
 * else the built-in one (build_ios.py --wallpaper). The source has none: the
 * player chooses it.
 */
static void wallpaper(const char *docs)
{
	static const char *const NAMES[] = { "wallpaper.png", "wallpaper.jpg",
					     "wallpaper.jpeg" };
	char path[1100];
	for (int pass = 0; pass < 2; ++pass)
		for (size_t i = 0; i < sizeof NAMES / sizeof *NAMES; ++i) {
			if (pass == 0)
				snprintf(path, sizeof path, "%s/%s", docs,
					 NAMES[i]);
			else if (!app_resource(NAMES[i], path, sizeof path))
				continue;
			int w, h, n;
			unsigned char *px = stbi_load(path, &w, &h, &n, 4);
			if (!px)
				continue;
			gfx_set_wallpaper(px, w, h);
			stbi_image_free(px);
			fprintf(stderr, "[ios] wallpaper %s (%dx%d)\n", path, w,
				h);
			return;
		}
}

/* The portrait pad's pictures (gfx_set_art, GFX_ART_*): the app's crystal/ (assets/crystal), or a job's
 * skin, crystal/<set>/ (xoa-art/jobskins, bundled by build_ios.py), each picture it lacks from crystal/.
 * set NULL or "crystal": crystal/ itself. Read off the calling thread when asked again (xi.panel.set_skin):
 * gfx_set_art only hands the pixels over (under its lock); the present's thread makes the textures and
 * lets the old ones go (gfx_metal.m art_upload), so the pad keeps drawing the old set until then. */
static volatile int
	g_pad_gen; /* a newer set asked for stops an older load part-way */

/* the job's colours for the touch controls drawn as shapes (gfx_set_touch_theme): theme.json's "native"
 * (xoa-art/jobskins/tools/fix_parts.py): "glass_top", "glass_bot", "rim", "press_rim", [r, g, b] 0-1 each.
 * Crystal, or a set without one: the shader's own look */
const char *xi_gui_skin_dir(
	void); /* gui.cpp: ashita/addons/libs/xi_skins/ (pictures without a new app), or NULL */

static void pad_theme_load(const char *base, const char *set)
{
	static const char *const KEYS[4] = { "\"glass_top\"", "\"glass_bot\"",
					     "\"rim\"", "\"press_rim\"" };
	float c[12];
	char path[1100], buf[4096];
	if (!base || !set) {
		gfx_set_touch_theme(NULL);
		return;
	}
	const char *over = xi_gui_skin_dir();
	FILE *f = NULL;
	if (over) /* the addons folder's copy first */
	{
		snprintf(path, sizeof path, "%s%s/theme.json", over, set);
		f = fopen(path, "rb");
	}
	snprintf(path, sizeof path, "%scrystal/%s/theme.json", base, set);
	if (!f)
		f = fopen(path, "rb");
	size_t n = f ? fread(buf, 1, sizeof buf - 1, f) : 0;
	if (f)
		fclose(f);
	buf[n] = 0;
	const char *nat = strstr(buf, "\"native\"");
	for (int k = 0; nat && k < 4; ++k) {
		const char *p = strstr(nat, KEYS[k]);
		p = p ? strchr(p, '[') : NULL;
		if (!p || sscanf(p, "[ %f , %f , %f", &c[k * 3], &c[k * 3 + 1],
				 &c[k * 3 + 2]) != 3)
			nat = NULL;
	}
	gfx_set_touch_theme(nat ? c : NULL);
}

/* (matte) the matte black pad's plate (host/fu_matte.h): its panel_bg is the whole painting, the screen's glass over the
 * pad's body. The band is rarely as tall as the painting's screen, so the picture handed to gfx is made for the band's
 * height: the glass's plain black rows repeated or left out, every other row as painted (touch.c asks each frame;
 * made again only when the height changes). No plate (crystal, a job's skin): nothing to do. */
#include "../../host/fu_matte.h"
static SDL_Mutex *g_plate_lock;
static unsigned char *g_plate; /* RGBA, g_plate_w by g_plate_h */
static int g_plate_w, g_plate_h, g_plate_rows = -1;
static void plate_keep(const unsigned char *px, int w, int h)
{
	if (!g_plate_lock)
		g_plate_lock = SDL_CreateMutex();
	SDL_LockMutex(g_plate_lock);
	free(g_plate);
	g_plate = NULL, g_plate_w = g_plate_h = 0, g_plate_rows = -1;
	if (px && w > 0 && h > 0 && (g_plate = (unsigned char *)malloc((size_t)w * h * 4)) != NULL)
		memcpy(g_plate, px, (size_t)w * h * 4), g_plate_w = w, g_plate_h = h;
	SDL_UnlockMutex(g_plate_lock);
}
void ios_pad_plate(float band_rows)
{
	if (!g_plate_lock || !g_plate)
		return;
	int rows = (int)(band_rows + 0.5f);
	if (rows == g_plate_rows)
		return;
	SDL_LockMutex(g_plate_lock);
	if (g_plate && rows != g_plate_rows) {
		FmRun r[3];
		float k = (float)g_plate_w / FM_W; /* the picture's pixels a plate unit */
		int nr = fm_plate_runs((float)rows, r);
		int oh = (int)(r[nr - 1].dst1 * k + 0.5f);
		if (oh < 1)
			oh = 1;
		if (oh > 8192)
			oh = 8192;
		size_t line = (size_t)g_plate_w * 4;
		unsigned char *out = (unsigned char *)malloc(line * (size_t)oh);
		if (out) {
			for (int y = 0; y < oh; ++y) {
				float row = ((float)y + 0.5f) / k, src = FM_H - 1.0f;
				for (int j = 0; j < nr; ++j)
					if (row < r[j].dst1 || j == nr - 1) {
						float f = r[j].dst1 > r[j].dst0 ? (row - r[j].dst0) / (r[j].dst1 - r[j].dst0) : 0.0f;
						src = r[j].src0 + f * (r[j].src1 - r[j].src0);
						break;
					}
				int sy = (int)(src * k);
				if (sy < 0)
					sy = 0;
				if (sy >= g_plate_h)
					sy = g_plate_h - 1;
				memcpy(out + line * (size_t)y, g_plate + line * (size_t)sy, line);
			}
			gfx_set_art(GFX_ART_BG, out, g_plate_w, oh);
			free(out);
			g_plate_rows = rows;
		}
	}
	SDL_UnlockMutex(g_plate_lock);
}

/* (matte) the turned strip's picture (fu_matte_strip.h), pw x ph pixels, made again only when its parts change. The band's
 * part of it goes to gui.cpp as well: the band's panel is opaque and draws it behind its tiles. */
#include "../../host/fu_matte_strip.h"
void xi_panel_set_backing(const unsigned char *rgba, int w, int h);
static unsigned char *strip_pic(const char *name, int *w, int *h)
{
	char path[1100];
	int n;
	unsigned char *px = NULL;
	const char *over = xi_gui_skin_dir(), *base = SDL_GetBasePath();
	if (over) {
		snprintf(path, sizeof path, "%smatte/%s.png", over, name);
		px = stbi_load(path, w, h, &n, 4);
	}
	if (!px && base) {
		snprintf(path, sizeof path, "%scrystal/matte/%s.png", base, name);
		px = stbi_load(path, w, h, &n, 4);
	}
	return px;
}
void ios_pad_strip_plate(int pw, int ph, const FmStripPart *p, int n)
{
	static FmPic bg, key;
	static int tried;
	static uint32_t was;
	if (pw < 1) /* forgotten: made again when next asked */
	{
		was = 0;
		return;
	}
	if (!g_plate_lock || !g_plate || ph < 1 || pw > 8192 || ph > 2048 || n > 12)
		return;
	uint32_t hsh = 2166136261u ^ (uint32_t)pw * 31u ^ (uint32_t)ph * 131071u;
	for (int i = 0; i < n; ++i) {
		const float v[5] = { (float)p[i].kind, p[i].x, p[i].y, p[i].w, p[i].h };
		for (int k = 0; k < 5; ++k)
			hsh = (hsh ^ (uint32_t)(int32_t)(v[k] * 4.0f)) * 16777619u;
	}
	if (hsh == was && g_plate_rows == -2)
		return;
	SDL_LockMutex(g_plate_lock);
	if (!tried)
		tried = 1, bg.px = strip_pic("strip_bg", &bg.w, &bg.h), key.px = strip_pic("skey", &key.w, &key.h);
	unsigned char *out = g_plate ? (unsigned char *)malloc((size_t)pw * ph * 4) : NULL;
	if (out) {
		FmPic plate = { g_plate, g_plate_w, g_plate_h };
		fm_strip_compose(out, pw, ph, p, n, plate, bg, key);
		gfx_set_art(GFX_ART_BG, out, pw, ph);
		for (int i = 0; i < n; ++i)
			if (p[i].kind == FM_SP_GLASS) /* the band's part, for its panel */
			{
				int x0 = (int)(p[i].x + 0.5f), y0 = (int)(p[i].y + 0.5f), w = (int)(p[i].w + 0.5f),
				    h = (int)(p[i].h + 0.5f);
				if (x0 < 0 || y0 < 0 || w < 1 || h < 1 || x0 + w > pw || y0 + h > ph)
					break;
				unsigned char *b = (unsigned char *)malloc((size_t)w * h * 4);
				if (!b)
					break;
				for (int y = 0; y < h; ++y)
					memcpy(b + (size_t)y * w * 4, out + ((size_t)(y0 + y) * pw + x0) * 4, (size_t)w * 4);
				xi_panel_set_backing(b, w, h);
				free(b);
				break;
			}
		free(out);
		was = hsh, g_plate_rows = -2; /* (-2: the strip's picture is the one loaded; the upright plate is made again) */
	}
	SDL_UnlockMutex(g_plate_lock);
}

static int pad_art_load_gen(const char *set, int gen)
{
	static const char *const NAMES[GFX_ART_PAD_COUNT] = {
		"panel_bg",	 "pill",	"pill_lit",    "dpad",
		"face_triangle", "face_square", "face_circle", "face_cross",
		"stick_left",	 "stick_right", "stick_shadow", "stick_neck",
		"stick_gloss"
	};
	const char *base =
		SDL_GetBasePath(); /* the bundle's resources, with its slash */
	int own = set && *set && strcmp(set, "crystal") != 0;
	int got = 0, mine = 0;
	for (int i = 0; base && i < GFX_ART_PAD_COUNT; ++i) {
		if (gen != g_pad_gen)
			return got;
		char path[1100];
		int w, h, n;
		unsigned char *px = NULL;
		const char *over = xi_gui_skin_dir();
		if (over) /* the addons folder's copy first (ashita/addons/libs/xi_skins/<set>/): art fixes without a new app */
		{
			snprintf(path, sizeof path, "%s%s/%s.png", over,
				 own ? set : "crystal", NAMES[i]);
			px = stbi_load(path, &w, &h, &n, 4);
			mine += own && px != NULL;
		}
		if (own && !px) {
			snprintf(path, sizeof path, "%scrystal/%s/%s.png", base,
				 set, NAMES[i]);
			px = stbi_load(path, &w, &h, &n, 4);
			mine += px != NULL;
		}
		if (!px) {
			snprintf(path, sizeof path, "%scrystal/%s.png", base,
				 NAMES[i]);
			px = stbi_load(path, &w, &h, &n, 4);
		}
		if (!px)
			continue;
		if (gen == g_pad_gen)
			gfx_set_art(i, px, w, h);
		if (gen == g_pad_gen && i == 0) /* (matte) panel_bg: the matte set's is the plate, kept to be fitted to the band */
			plate_keep(own && !strcmp(set, "matte") ? px : NULL, w, h);
		stbi_image_free(px);
		++got;
	}
	fprintf(stderr, "[ios] pad art %s: %d of %d pictures (%d its own)\n",
		own ? set : "crystal", got, (int)GFX_ART_PAD_COUNT,
		own ? mine : got);
	if (gen == g_pad_gen)
		pad_theme_load(base, own ? set : NULL);
	return got;
}

typedef struct {
	char set[16];
	int gen;
} PadLoad;

static int pad_load_thread(void *p)
{
	PadLoad *l = (PadLoad *)p;
	pad_art_load_gen(l->set, l->gen);
	free(l);
	return 0;
}

/* gui.cpp's xi.panel.set_skin: the pad's pictures for set (a job's "WAR", or "crystal"), read on a thread
 * of their own so the game does not wait on the files */
void pad_art_load(const char *set)
{
	PadLoad *l = (PadLoad *)calloc(1, sizeof *l);
	if (!l)
		return;
	snprintf(l->set, sizeof l->set, "%s", set && *set ? set : "crystal");
	l->gen = ++g_pad_gen;
	SDL_Thread *t = SDL_CreateThread(pad_load_thread, "pad_art", l);
	if (t)
		SDL_DetachThread(t);
	else
		pad_load_thread(l);
}

/* (hot-host) the Kraken button's emblem (touch.c, fu_kraken.h): ashita/addons/fullui/art/brand_kraken.png, read once the
 * addons' folders are known, handed to gfx as GFX_ART_KRAKEN; 1 done (or the file missing: the button stays a "Touch"
 * pill), 0 not yet (asked again) */
const char *xi_kind_root(int kind); /* addons/host.h: XI_KIND_ASHITA is 1 */
int ios_kraken_art(void)
{
	static int done;
	if (done)
		return 1;
	const char *root = xi_kind_root(1);
	if (!root || !*root)
		return 0;
	done = 1;
	char path[1100];
	int w, h, n;
	snprintf(path, sizeof path, "%saddons/fullui/art/brand_kraken.png",
		 root);
	unsigned char *px = stbi_load(path, &w, &h, &n, 4);
	if (px)
		gfx_set_art(GFX_ART_KRAKEN, px, w, h), stbi_image_free(px);
	fprintf(stderr, "[ios] Kraken button: %s\n",
		px ? "the emblem" :
		     "no emblem (brand_kraken.png): a Touch pill");
	return 1;
}

const char *xi_gui_skin_boot(void); /* (matte) gui.cpp: the look's set, before any addon asks */
void xi_gui_on_skin(void (*fn)(
	const char *
		set)); /* gui.cpp: told when xi.panel.set_skin changes the set */

static int has_arg(int argc, char **argv, const char *name)
{
	for (int i = 1; i < argc; ++i)
		if (!strcmp(argv[i], name))
			return 1;
	return 0;
}

void lockstay_init(void); /* lockstay_ios.m */
void host_log_start(const char *path); /* host64.c */

#ifdef XI_IOS_EMBED
static int g_clean; /* end_run gave everything back */

/*
 * The launcher runs the game again in this process by putting this
 * library's data back as it was loaded (ios_game.rs). Before that, all the
 * run holds outside that data goes: its threads and sockets, its Metal
 * objects, SDL and the guest's address space.
 */
static void end_run(void)
{
	ws2_end(0);
	lsb_end(0);
	uint32_t left = plat_threads_quit(5000);

	if (left) {
		fprintf(stderr,
			"[ios] %u game threads still running: the game runs again after the app restarts\n",
			left);
		return;
	}
	ws2_end(1);
	lsb_end(1);
	gfx_shutdown();
	SDL_Quit();
	gwin_end();
	g_clean = 1;
	fprintf(stderr, "[ios] the run is over and given back\n");
}

/* Whether the last run ended clean, so the game can run again. */
int xi_ios_clean(void)
{
	return g_clean;
}
#endif

/*
 * embedded: called by the launcher on the main thread, and returns when the
 * game ends. Otherwise this is SDL_main, and the app ends with the game.
 */
static int run_game(int argc, char **argv, int embedded)
{
	const char *home = getenv("HOME"); /* the app's container */
	char docs[1024], path[1100];
	snprintf(docs, sizeof docs, "%s/Documents", home ? home : ".");
	mkdir(docs, 0755);
	/* launched from the home screen there is no terminal; from simctl --console-pty there is */
	if (!isatty(2)) {
		snprintf(path, sizeof path, "%s/host64.log", docs);
		host_log_start(
			path); /* (r17m, host64.c) the last run's log kept as host64.log.1; rotated while running */
		if (freopen(path, "w", stderr))
			setvbuf(stderr, NULL, _IOLBF, 0);
		freopen(path, "a", stdout);
		setvbuf(stdout, NULL, _IOLBF, 0);
	}
	/* either way up: SDL locks a window that is not resizable to its first shape's orientation unless
     * told otherwise; display_fit.c and touch.c follow the window when it turns (docs/ios.md) */
	SDL_SetHint(SDL_HINT_ORIENTATIONS,
		    "LandscapeLeft LandscapeRight Portrait");
	static char *args[MAX_ARGS];
	int n = 0;
	for (int i = 0; i < argc && n < MAX_ARGS; ++i)
		args[n++] = argv[i];
	/*
	 * run.args holds the standalone app's arguments. The launcher gives its
	 * own, and a leftover file would override them, including the server
	 * address.
	 */
	if (!embedded) {
		snprintf(path, sizeof path, "%s/run.args", docs);
		n += read_args(path, args + n, MAX_ARGS - 2 - n);
	}
	static char game[1100];
	struct stat st;
	snprintf(game, sizeof game, "%s/FINAL FANTASY XI", docs);
	if (!has_arg(n, args, "--game") && stat(game, &st) == 0 &&
	    S_ISDIR(st.st_mode)) {
		args[n++] = "--game";
		args[n++] = game;
	}
	if (!has_arg(n, args, "--game"))
		fprintf(stderr,
			"[ios] no game folder: copy \"FINAL FANTASY XI\" into the app's Documents (Files app)\n");
	touch_init();
	lockstay_init(); /* lockstay_ios.m: what locking does to a game in progress */
	wallpaper(docs);
	pad_art_load_gen(
		xi_gui_skin_boot(),
		g_pad_gen); /* at launch: the look's set (matte, or crystal as before), on this thread */
	xi_gui_on_skin(pad_art_load);
	/* no Discord app to talk to on iOS */
	setenv("FFXI_DISCORD", "0", 0);
	/* the scene effects and the frame-rate gauge off by default: Config > Modern still turns them on */
	setenv("FFXI_FX", "0", 0);
	setenv("FFXI_FPS", "0", 0);
	args[n] = NULL;
	fprintf(stderr, "[ios] host64 with %d arguments\n", n - 1);
	int ret = xi_host_main(n, args);
	fprintf(stderr, "[ios] host exit %d\n", ret);
#ifdef XI_IOS_EMBED
	end_run();
#endif
	fflush(NULL);
	if (embedded)
		return ret;
	/*
	 * The game ended (Shutdown, or Exit at its main menu), so end the app
	 * too. Returning from SDL_main leaves an iOS app running with a black
	 * window.
	 */
	exit(ret);
}

#ifdef XI_IOS_EMBED
/*
 * The launcher's Play button, with the launcher's own UIKit loop running.
 * SDL is told main is ready and the game runs here on the main thread, with
 * SDL pumping the run loop. The launcher's view comes back when it returns.
 */
int xi_ios_play(int argc, char **argv)
{
	SDL_SetMainReady();
	return run_game(argc, argv, 1);
}

/* --pol-status app: the launcher's side of host/pol_req.h */

void xi_ios_pol(void (*line)(const char *line))
{
	host_pol_line = line;
}

void xi_ios_pol_answer(const char *line)
{
	host_pol_answer(line);
}
#else
int main(int argc, char **argv)
{
	return run_game(argc, argv, 0);
}
#endif
