/*
 * Android touch controls and wallpaper (docs/platforms/android-dev.md).
 *
 * A view over the game's surface (GameActivity.Overlay) draws them, not the
 * frame. So they keep the display's rate and use the system font. This file
 * implements gfx_set_touch_shapes and gfx_set_wallpaper (gfx.h) for
 * host/touch.c and android_mobile_init. The Vulkan back end only presents
 * into the rectangle display_fit.c picks (gfx_set_present_rect). The view is
 * told that rectangle too, to draw the bars beside it.
 *
 * Each call reaches the activity through JNI from any thread (SDL attaches
 * it). The view copies the data and redraws on its own thread. Repeated
 * shapes are sent once.
 */
#include <jni.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL3/SDL.h>

#include "gfx.h"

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

void android_overlay_present_rect(int x, int y, int w, int h);
void android_mobile_init(void);
void touch_init(void); /* touch.c */

void touch_dual_screen(int w, int h); /* touch.c */
void touch_pad_finger(int action, long long id, float x, float y);

static SDL_Mutex *g_lock;
static SDL_AtomicInt g_pad_screen; /* a second screen is up (nativePadScreen) */
/* what each screen was sent last: 0 the game's, 1 the pad's */
static GfxTouchShape g_last[2][GFX_TOUCH_MAX];
static int g_nlast[2] = { -1, -1 };

static SDL_Mutex *lock(void)
{
	static SDL_InitState init;
	if (SDL_ShouldInit(&init)) {
		g_lock = SDL_CreateMutex();
		SDL_SetInitialized(&init, true);
	}
	return g_lock;
}

/* The activity's method (name, signature) called with the arguments after it; 0 when it is not there */
static int call(const char *name, const char *sig, ...)
{
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	jobject activity = env ? (jobject)SDL_GetAndroidActivity() : NULL;
	if (!activity)
		return 0;
	jclass cls = (*env)->GetObjectClass(env, activity);
	jmethodID m = (*env)->GetMethodID(env, cls, name, sig);
	if (m) {
		va_list ap;
		va_start(ap, sig);
		(*env)->CallVoidMethodV(env, activity, m, ap);
		va_end(ap);
	}
	if ((*env)->ExceptionCheck(env)) {
		(*env)->ExceptionDescribe(env);
		(*env)->ExceptionClear(env);
		m = NULL;
	}
	(*env)->DeleteLocalRef(env, cls);
	(*env)->DeleteLocalRef(env, activity);
	return m != NULL;
}

/*
 * Eight numbers per shape (x, y, hw, hh in surface pixels, kind, sym,
 * pressed, alpha), and one label per line.
 */
static void send_shapes(int screen, const GfxTouchShape *shapes, int n)
{
	n = n < 0 ? 0 : n > GFX_TOUCH_MAX ? GFX_TOUCH_MAX : n;
	SDL_LockMutex(lock());
	if (n == g_nlast[screen] &&
	    !memcmp(shapes, g_last[screen], sizeof *shapes * (size_t)n)) {
		SDL_UnlockMutex(g_lock);
		return;
	}
	memcpy(g_last[screen], shapes, sizeof *shapes * (size_t)n);
	g_nlast[screen] = n;
	float v[GFX_TOUCH_MAX * 8];
	char labels[GFX_TOUCH_MAX * (sizeof(shapes->label) + 1) + 1] = "";
	for (int i = 0; i < n; ++i) {
		const GfxTouchShape *s = &shapes[i];
		float *o = &v[i * 8];
		o[0] = s->x, o[1] = s->y, o[2] = s->hw, o[3] = s->hh;
		o[4] = (float)s->kind, o[5] = (float)s->sym,
		o[6] = (float)s->pressed, o[7] = s->alpha;
		char label[sizeof s->label + 1];
		snprintf(label, sizeof label, "%.*s", (int)sizeof s->label,
			 s->label);
		strcat(labels, label);
		strcat(labels, "\n");
	}
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	if (env) {
		jfloatArray a = (*env)->NewFloatArray(env, n * 8);
		jstring l = (*env)->NewStringUTF(env, labels);
		if (a && l) {
			(*env)->SetFloatArrayRegion(env, a, 0, n * 8, v);
			call(screen ? "setPadShapes" : "setTouchShapes",
			     "([FLjava/lang/String;)V", a, l);
		}
		if (a)
			(*env)->DeleteLocalRef(env, a);
		if (l)
			(*env)->DeleteLocalRef(env, l);
	}
	SDL_UnlockMutex(g_lock);
}

void gfx_set_touch_shapes(const GfxTouchShape *shapes, int n)
{
	send_shapes(0, shapes, n);
}

void gfx_set_pad_shapes(const GfxTouchShape *shapes, int n)
{
	send_shapes(1, shapes, n);
}

/* GameActivity's PadScreen: the second screen's size, and its fingers */
JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativePadScreen(JNIEnv *env,
							       jclass cls,
							       jint w, jint h)
{
	(void)env, (void)cls;
	SDL_SetAtomicInt(&g_pad_screen, w > 0 && h > 0);
	touch_dual_screen(w, h);
}

JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativePadFinger(
	JNIEnv *env, jclass cls, jint action, jlong id, jfloat x, jfloat y)
{
	(void)env, (void)cls;
	touch_pad_finger(action, id, x, y);
}

/* signin.c: the sign-in's one-time code has the focus (on), or not: the number pad on the second screen */
int android_signin_keypad(int on)
{
	static int said = -1;
	on = on && SDL_GetAtomicInt(&g_pad_screen);
	if (on != said) {
		said = on;
		call("setSigninKeypad", "(Z)V", (jboolean)(on != 0));
	}
	return on;
}

/* GameActivity's number pad: 0-9 a digit, 10 Backspace, 11 Enter, as typed on a keyboard; 12 the
 * second screen's keyboard button (touch.c's Type: the chat line and the keyboard) */
JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeSigninKey(JNIEnv *env,
							       jclass cls,
							       jint k)
{
	static const char *const DIGITS[10] = { "0", "1", "2", "3", "4",
						"5", "6", "7", "8", "9" };
	(void)env, (void)cls;
	SDL_Event e;
	SDL_zero(e);
	if (k == 12) {
		extern void touch_dual_type(void); /* touch.c */
		touch_dual_type();
		return;
	}
	if (k >= 0 && k <= 9) {
		e.type = SDL_EVENT_TEXT_INPUT;
		e.text.timestamp = SDL_GetTicksNS();
		e.text.text = DIGITS[k];
		SDL_PushEvent(&e);
		return;
	}
	e.type = SDL_EVENT_KEY_DOWN;
	e.key.timestamp = SDL_GetTicksNS();
	e.key.down = true;
	e.key.key = k == 10 ? SDLK_BACKSPACE : SDLK_RETURN;
	e.key.scancode = k == 10 ? SDL_SCANCODE_BACKSPACE : SDL_SCANCODE_RETURN;
	SDL_PushEvent(&e);
	e.type = SDL_EVENT_KEY_UP, e.key.down = false;
	SDL_PushEvent(&e);
}

/* touch.c's touch_mode_menu: the Kraken UI menu (Touch, Touch Controller, Game), cur the mode now */
void android_mode_menu(int cur)
{
	call("showModeMenu", "(I)V", (jint)cur);
}

void modern_ui_mode_want(int m); /* modern.c: done at the game's next frame */
void touch_mode_menu(const char *who); /* touch.c */

/* GameActivity: a mode picked (fu_mode.h's numbers), or the Kraken button (-1: open the menu) */
JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeUiMode(JNIEnv *env,
							    jclass cls, jint m)
{
	(void)env, (void)cls;
	if (m < 0)
		touch_mode_menu("the Kraken button");
	else
		modern_ui_mode_want(m);
}

/* gui.cpp's panel_render: the addons' panel for the second screen, w x h A8R8G8B8 (an int per pixel, as
 * Android's ARGB); NULL for none. One Java array is kept and refilled. */
void android_pad_pixels(const void *argb, int w, int h)
{
	static jintArray arr;
	static int n, none;
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	if (!env)
		return;
	if (!argb || w <= 0 || h <= 0) {
		if (!none)
			call("setPadPixels", "([III)V", (jintArray)NULL, 0, 0);
		none = 1;
		return;
	}
	none = 0;
	if (!arr || n != w * h) {
		if (arr)
			(*env)->DeleteGlobalRef(env, arr);
		jintArray a = (*env)->NewIntArray(env, w * h);
		arr = a ? (jintArray)(*env)->NewGlobalRef(env, a) : NULL;
		if (a)
			(*env)->DeleteLocalRef(env, a);
		n = arr ? w * h : 0;
		if (!arr)
			return;
	}
	(*env)->SetIntArrayRegion(env, arr, 0, n, (const jint *)argb);
	call("setPadPixels", "([III)V", arr, (jint)w, (jint)h);
}

/* The picture behind the bars beside the game (RGBA8, copied), dimmed by the view; NULL for none */
void gfx_set_wallpaper(const uint8_t *rgba, int w, int h)
{
	JNIEnv *env = (JNIEnv *)SDL_GetAndroidJNIEnv();
	if (!env)
		return;
	if (!rgba || w <= 0 || h <= 0) {
		call("setWallpaper", "([III)V", (jintArray)NULL, 0, 0);
		return;
	}
	jintArray a = (*env)->NewIntArray(env, w * h);
	jint *px = a ? (*env)->GetIntArrayElements(env, a, NULL) : NULL;
	if (!px) {
		if (a)
			(*env)->DeleteLocalRef(env, a);
		return;
	}
	for (int i = 0; i < w * h; ++i) /* Android's ARGB */
	{
		const uint8_t *p = rgba + (size_t)i * 4;
		px[i] = (jint)((uint32_t)p[3] << 24 | (uint32_t)p[0] << 16 |
			       (uint32_t)p[1] << 8 | p[2]);
	}
	(*env)->ReleaseIntArrayElements(env, a, px, 0);
	call("setWallpaper", "([III)V", a, (jint)w, (jint)h);
	(*env)->DeleteLocalRef(env, a);
}

/* Where the game is presented (display_fit.c), in the surface's pixels */
void android_overlay_present_rect(int x, int y, int w, int h)
{
	call("setPresentRect", "(IIII)V", (jint)x, (jint)y, (jint)w, (jint)h);
}

/*
 * Runs before the host starts (android_main.c). Sets up the touch controls
 * and the player's wallpaper.png or .jpg from the app's files folder (beside
 * run.args), as on iOS. The APK has none.
 */
void android_mobile_init(void)
{
	static const char *const NAMES[] = { "wallpaper.png", "wallpaper.jpg",
					     "wallpaper.jpeg" };
	touch_init();
	const char *files = SDL_GetAndroidExternalStoragePath();
	for (size_t i = 0; files && i < sizeof NAMES / sizeof *NAMES; ++i) {
		char path[1100];
		int w, h, n;
		snprintf(path, sizeof path, "%s/%s", files, NAMES[i]);
		unsigned char *px = stbi_load(path, &w, &h, &n, 4);
		if (!px)
			continue;
		gfx_set_wallpaper(px, w, h);
		stbi_image_free(px);
		fprintf(stderr, "[android] wallpaper %s (%dx%d)\n", path, w, h);
		break;
	}
}

/* the second screen's Kraken sheet (GameActivity): what it shows and what a tap does (touch.c) */
void touch_dual_kraken(int what);
int touch_dual_util_label(int i, char *label, int n);
int touch_dual_trusts(void);

JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeKraken(JNIEnv *env,
							   jclass cls, jint what)
{
	(void)env, (void)cls;
	touch_dual_kraken(what);
}

JNIEXPORT jstring JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeUtilLabel(JNIEnv *env,
							      jclass cls,
							      jint i)
{
	char label[16] = "";
	(void)cls;
	if (!touch_dual_util_label(i, label, sizeof label) || !label[0])
		return NULL;
	return (*env)->NewStringUTF(env, label);
}

JNIEXPORT jboolean JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeTrustsOn(JNIEnv *env,
							     jclass cls)
{
	(void)env, (void)cls;
	return touch_dual_trusts() ? JNI_TRUE : JNI_FALSE;
}

/* The navigation bar's height in the surface's pixels, bar hidden or not (GameActivity); display_fit.c
 * ends the picture above it */
static SDL_AtomicInt g_foot_inset;

int android_foot_inset(void)
{
	return SDL_GetAtomicInt(&g_foot_inset);
}

JNIEXPORT void JNICALL
Java_com_rubymatrix_xionanything_GameActivity_nativeFootInset(JNIEnv *env,
							      jclass cls,
							      jint px)
{
	(void)env, (void)cls;
	SDL_SetAtomicInt(&g_foot_inset, px > 0 ? px : 0);
}
