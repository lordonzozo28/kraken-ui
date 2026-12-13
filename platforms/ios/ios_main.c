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
#include "../../runtime/portable/gfx.h"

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

static int pad_art_load_gen(const char *set, int gen)
{
	static const char *const NAMES[GFX_ART_PAD_COUNT] = {
		"panel_bg",	 "pill",	"pill_lit",    "dpad",
		"face_triangle", "face_square", "face_circle", "face_cross",
		"stick_left",	 "stick_right"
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
		"crystal",
		g_pad_gen); /* at launch: crystal, as before, on this thread */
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
#else
int main(int argc, char **argv)
{
	return run_game(argc, argv, 0);
}
#endif
