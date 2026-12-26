/* A foldable iPhone's hinge (iOS 27.1, UIHingeInteraction) for display_fit.c: half open with the window
 * landscape is "laptop", the game above the fold and the touch controls below it (touch.c). References
 * counted by hand (build_ios.py compiles ours without ARC). */
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreText/CoreText.h>
#include <SDL3/SDL.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "display_fit.h"
#include "ios_compose.h"
#include "../runtime/portable/winapi/dsound.h"

void ios_hinge_watch(SDL_Window *win);
void ios_view_check(SDL_Window *win);
void ios_haptic_tick(void);
void ios_audio_reset(const char *why);

/* A light tap felt under the thumb for a touch control's press (touch.c), on UIKit's thread */
void ios_haptic_tick(void)
{
	dispatch_async(dispatch_get_main_queue(), ^{
		static UIImpactFeedbackGenerator *gen;
		if (!gen)
			gen = [[UIImpactFeedbackGenerator alloc]
				initWithStyle:UIImpactFeedbackStyleLight];
		[gen impactOccurred];
	});
}

/* (round 10) Full UI's feel: 0 a light tap (a control), 1 a firmer one (a confirm, a weapon skill), 2 iOS's success,
 * 3 its warning (a tell, a KO); on UIKit's thread */
void ios_haptic(int kind)
{
	dispatch_async(dispatch_get_main_queue(), ^{
		static UIImpactFeedbackGenerator *light, *medium;
		static UINotificationFeedbackGenerator *note;
		if (kind == 1) {
			if (!medium)
				medium = [[UIImpactFeedbackGenerator alloc]
					initWithStyle:
						UIImpactFeedbackStyleMedium];
			[medium impactOccurred];
		} else if (kind == 2 || kind == 3) {
			if (!note)
				note = [[UINotificationFeedbackGenerator alloc]
					init];
			[note notificationOccurred:
					kind == 2 ?
						UINotificationFeedbackTypeSuccess :
						UINotificationFeedbackTypeWarning];
		} else {
			if (!light)
				light = [[UIImpactFeedbackGenerator alloc]
					initWithStyle:UIImpactFeedbackStyleLight];
			[light impactOccurred];
		}
	});
}

/* The game's sound and the app switcher (Onzozo: "mute when I leave the game").
 *
 * The app keeps running in the background through its audio (UIBackgroundModes audio; SDL's session is
 * Playback, mixing with others and ducking them), so its output is never paused when it goes away: it
 * is muted instead (silence keeps the game ticking), and the other apps no longer ducked. Back in the
 * game it is heard again, and the session made active and SDL's audio queue restarted every time: an
 * interruption (another app's audio, a call, Siri) does not always end with an "ended" notification,
 * and SDL then restarts its queue on becoming active while the session is still inactive, the start
 * fails and the queue stays stopped (no sound in the game, and nothing keeping it running away).
 * After iOS resets its media services the output is opened again.
 * FFXI_AUDIO_BACKGROUND=1: heard in the background too, as before. On UIKit's thread. */
static void audio_heard(BOOL heard)
{
	AVAudioSession *s = [AVAudioSession sharedInstance];
	AVAudioSessionCategoryOptions o =
		AVAudioSessionCategoryOptionMixWithOthers |
		(heard ? AVAudioSessionCategoryOptionDuckOthers : 0);
	if ([s.category isEqualToString:AVAudioSessionCategoryPlayback] &&
	    s.categoryOptions != o)
		[s setCategory:AVAudioSessionCategoryPlayback
			   mode:AVAudioSessionModeDefault
			options:o
			  error:nil];
	dsound_set_gain(heard ? 1.0f : 0.0f);
}

/* the session active, and SDL's queue restarted if an interruption stopped it (its listener restarts a
 * stopped queue on an "ended" interruption; lockstay_ios.m skips the ones marked XIReposted) */
static void audio_restart(void)
{
	[[AVAudioSession sharedInstance] setActive:YES error:nil];
	[[NSNotificationCenter defaultCenter]
		postNotificationName:AVAudioSessionInterruptionNotification
			      object:[AVAudioSession sharedInstance]
			    userInfo:@{
				    AVAudioSessionInterruptionTypeKey: @(
					    AVAudioSessionInterruptionTypeEnded),
				    @"XIReposted": @YES
			    }];
}

/* Sound reset (the Utility menu's, xi.panel.sound_reset, and the checks below): the session let go and
 * made active again, then the game's output closed and opened again from scratch. Any thread. */
static void audio_reset_now(const char *why)
{
	AVAudioSession *s = [AVAudioSession sharedInstance];
	NSError *e1 = nil;
	NSError *e2 = nil;
	[s setActive:NO
		withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
		      error:&e1];
	int was =
		dsound_output_open(); /* (not yet: the game has no sound yet, nothing to open) */
	int ok =
		was ? dsound_reset_output() :
		      0; /* (SDL sets the session's category and makes it active as it opens) */
	BOOL active = [s setActive:YES error:&e2];
	BOOL front = [UIApplication sharedApplication].applicationState ==
		     UIApplicationStateActive;
	audio_heard(front || getenv("FFXI_AUDIO_BACKGROUND") != NULL);
	AVAudioSessionRouteDescription *r = s.currentRoute;
	NSLog(@"[audio] reset (%s): output %s, session %s%s, route %@, %s", why,
	      ok  ? "open" :
	      was ? "FAILED" :
		    "not open yet",
	      active ? "active" : "not active: ",
	      active ? "" : e2.localizedDescription.UTF8String,
	      r.outputs.count ? r.outputs[0].portType : @"none",
	      dsound_muted() ? "muted (Mute on)" : "heard");
}

void ios_audio_reset(const char *why)
{
	char *w = strdup(why ? why : "asked");
	dispatch_async(dispatch_get_main_queue(), ^{
		audio_reset_now(w);
		free(w);
	}); /* (never inside a touch's lock) */
}

/* The output checked a moment after something that can stop it (a route change, an interruption over,
 * media services reset, back in the game): its callbacks have not moved in that time, it is reset. At
 * most once in 20 s; only in the game's foreground (away, the output may be paused on purpose). */
static void audio_check(const char *why, double after)
{
	unsigned t0 = dsound_output_ticks();
	dispatch_after(
		dispatch_time(DISPATCH_TIME_NOW,
			      (int64_t)(after * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			static double last;
			double now = CFAbsoluteTimeGetCurrent();
			if ([UIApplication sharedApplication].applicationState !=
			    UIApplicationStateActive)
				return;
			if (dsound_output_ticks() != t0 ||
			    !dsound_output_open())
				return;
			if (now - last < 20.0) {
				NSLog(@"[audio] the output is stopped (%s), reset again too soon: left",
				      why);
				return;
			}
			last = now;
			NSLog(@"[audio] the output is stopped (%s): resetting it",
			      why);
			audio_reset_now(why);
		});
}

static const char *route_reason(NSUInteger r)
{
	switch (r) {
	case AVAudioSessionRouteChangeReasonNewDeviceAvailable:
		return "a new device (headphones, Bluetooth)";
	case AVAudioSessionRouteChangeReasonOldDeviceUnavailable:
		return "a device gone";
	case AVAudioSessionRouteChangeReasonCategoryChange:
		return "the category changed";
	case AVAudioSessionRouteChangeReasonOverride:
		return "an override";
	case AVAudioSessionRouteChangeReasonWakeFromSleep:
		return "awake from sleep";
	case AVAudioSessionRouteChangeReasonNoSuitableRouteForCategory:
		return "no route for the category";
	case AVAudioSessionRouteChangeReasonRouteConfigurationChange:
		return "the route's configuration";
	default:
		return "unknown";
	}
}

static void watch_audio(void)
{
	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	NSOperationQueue *q = [NSOperationQueue mainQueue];
	if (!getenv("FFXI_AUDIO_BACKGROUND")) {
		[nc addObserverForName:UIApplicationWillResignActiveNotification
				object:nil
				 queue:q
			    usingBlock:^(NSNotification *n) {
				    (void)n;
				    audio_heard(NO);
				    NSLog(@"[audio] away: muted");
			    }];
		[nc addObserverForName:UIApplicationDidBecomeActiveNotification
				object:nil
				 queue:q
			    usingBlock:^(NSNotification *n) {
				    (void)n;
				    audio_heard(YES);
				    audio_restart();
				    /* again a moment later: a call or another app may still be letting go of the audio */
				    for (int i = 1; i <= 2; ++i)
					    dispatch_after(
						    dispatch_time(
							    DISPATCH_TIME_NOW,
							    (int64_t)(i * 1.0 *
								      NSEC_PER_SEC)),
						    dispatch_get_main_queue(),
						    ^{
							    if ([UIApplication
									sharedApplication]
									.applicationState ==
								UIApplicationStateActive)
								    audio_restart();
						    });
				    audio_check("back in the game", 3.5);
				    NSLog(@"[audio] back: heard, session active, queue restarted%s",
					  dsound_muted() ? " (Mute on)" : "");
			    }];
	}
	[nc addObserverForName:AVAudioSessionMediaServicesWereResetNotification
			object:nil
			 queue:q
		    usingBlock:^(NSNotification *n) {
			    (void)n;
			    [[AVAudioSession sharedInstance]
				    setCategory:AVAudioSessionCategoryPlayback
					   mode:AVAudioSessionModeDefault
					options:AVAudioSessionCategoryOptionMixWithOthers |
						AVAudioSessionCategoryOptionDuckOthers
					  error:nil];
			    [[AVAudioSession sharedInstance] setActive:YES
								 error:nil];
			    dsound_reopen_output();
			    audio_heard([UIApplication sharedApplication]
						.applicationState ==
					UIApplicationStateActive);
			    NSLog(@"[audio] media services reset: the output opened again");
			    audio_check("after media services reset", 2.0);
		    }];
	[nc addObserverForName:AVAudioSessionRouteChangeNotification
			object:nil
			 queue:q
		    usingBlock:^(NSNotification *n) {
			    NSUInteger r =
				    [n.userInfo[AVAudioSessionRouteChangeReasonKey]
					    unsignedIntegerValue];
			    AVAudioSessionRouteDescription *now =
				    [AVAudioSession sharedInstance].currentRoute;
			    NSLog(@"[audio] route changed: %s, now %@",
				  route_reason(r),
				  now.outputs.count ? now.outputs[0].portType :
						      @"no output");
			    if (r !=
				AVAudioSessionRouteChangeReasonCategoryChange) /* (ours: muted away / heard back) */
				    audio_check("after a route change", 1.5);
		    }];
	[nc addObserverForName:AVAudioSessionInterruptionNotification
			object:nil
			 queue:q
		    usingBlock:^(NSNotification *n) {
			    NSNumber *type =
				    n.userInfo[AVAudioSessionInterruptionTypeKey];
			    if (n.userInfo[@"XIReposted"])
				    return;
			    NSLog(@"[audio] interruption %s",
				  type && type.unsignedIntegerValue ==
							  AVAudioSessionInterruptionTypeBegan ?
					  "began" :
					  "over");
			    if (type &&
				type.unsignedIntegerValue ==
					AVAudioSessionInterruptionTypeEnded)
				    audio_check("after an interruption", 2.5);
		    }];
	/* and every 10 s in the game: stopped through two checks running, reset (logged) */
	[NSTimer
		scheduledTimerWithTimeInterval:10.0
				       repeats:YES
					 block:^(NSTimer *t) {
						 (void)t;
						 static unsigned was;
						 static int still;
						 unsigned now =
							 dsound_output_ticks();
						 if ([UIApplication
							     sharedApplication]
								     .applicationState !=
							     UIApplicationStateActive ||
						     now != was ||
						     !dsound_output_open())
							 still = 0;
						 else if (++still == 2) {
							 NSLog(@"[audio] the output has been stopped 20 s in the game: resetting it");
							 audio_reset_now(
								 "stopped in the game");
							 still = 0;
						 }
						 was = now;
					 }];
}

/* The pad's bold sans as a font file for the band's ImGui (gui.cpp panel_sans): the file holding
 * the system's bold UI face, and the face's index in it; else Helvetica Neue Bold's. 1 when found. */
static int font_file_of(CTFontRef f, char *out, size_t n, int *face)
{
	if (!f)
		return 0;
	int found = 0;
	CFURLRef url = (CFURLRef)CTFontCopyAttribute(f, kCTFontURLAttribute);
	CFStringRef ps = CTFontCopyPostScriptName(f);
	if (url && ps &&
	    CFURLGetFileSystemRepresentation(url, true, (UInt8 *)out,
					     (CFIndex)n)) {
		CFArrayRef ds = CTFontManagerCreateFontDescriptorsFromURL(url);
		for (CFIndex i = 0; ds && i < CFArrayGetCount(ds); ++i) {
			CFStringRef name =
				(CFStringRef)CTFontDescriptorCopyAttribute(
					(CTFontDescriptorRef)
						CFArrayGetValueAtIndex(ds, i),
					kCTFontNameAttribute);
			if (name &&
			    CFStringCompare(name, ps, 0) == kCFCompareEqualTo)
				*face = (int)i, found = 1;
			if (name)
				CFRelease(name);
		}
		if (ds)
			CFRelease(ds);
	}
	if (url)
		CFRelease(url);
	if (ps)
		CFRelease(ps);
	return found;
}
int xi_ios_bold_font_path(char *out, size_t n, int *face)
{
	CTFontRef f = CTFontCreateUIFontForLanguage(
		kCTFontUIFontEmphasizedSystem, 18.0, NULL);
	int ok = font_file_of(f, out, n, face);
	if (f)
		CFRelease(f);
	if (!ok) {
		f = CTFontCreateWithName(CFSTR("HelveticaNeue-Bold"), 18.0,
					 NULL);
		ok = font_file_of(f, out, n, face);
		if (f)
			CFRelease(f);
	}
	NSLog(@"[panel] bold sans: %s (face %d)", ok ? out : "none",
	      ok ? *face : -1);
	return ok;
}

/* Full UI's three weights (gui.cpp xi_panel_font, xi.panel.font): the system UI font's regular,
 * semibold and bold, each as a file and a face in it. stb_truetype draws a font file's default
 * instance only, so when the system font is one variable file (two weights the same file and face,
 * or a face the file lacks) all three come from Helvetica Neue (Regular / Medium / Bold) instead, one
 * family either way. weight: 0 regular, 1 semibold, 2 bold. 1 when found. */
static int faces_in(const char *path)
{
	unsigned char h[12];
	FILE *fp = fopen(path, "rb");
	if (!fp)
		return 0;
	size_t got = fread(h, 1, sizeof h, fp);
	fclose(fp);
	if (got < 12)
		return 0;
	if (!memcmp(h, "ttcf", 4))
		return (int)(((unsigned)h[8] << 24) | ((unsigned)h[9] << 16) |
			     ((unsigned)h[10] << 8) | h[11]);
	return 1;
}
static CTFontRef system_weight(CGFloat w)
{
	CTFontRef base =
		CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 18.0, NULL);
	if (!base)
		return NULL;
	CFNumberRef wn = CFNumberCreate(NULL, kCFNumberCGFloatType, &w);
	const void *tk[] = { kCTFontWeightTrait };
	const void *tv[] = { wn };
	CFDictionaryRef traits = CFDictionaryCreate(
		NULL, tk, tv, 1, &kCFTypeDictionaryKeyCallBacks,
		&kCFTypeDictionaryValueCallBacks);
	const void *ak[] = { kCTFontTraitsAttribute };
	const void *av[] = { traits };
	CFDictionaryRef attrs = CFDictionaryCreate(
		NULL, ak, av, 1, &kCFTypeDictionaryKeyCallBacks,
		&kCFTypeDictionaryValueCallBacks);
	CTFontDescriptorRef d = CTFontDescriptorCreateWithAttributes(attrs);
	CTFontRef f = CTFontCreateCopyWithAttributes(base, 18.0, NULL, d);
	CFRelease(d);
	CFRelease(attrs);
	CFRelease(traits);
	CFRelease(wn);
	CFRelease(base);
	return f;
}
/* (r17m) the system's Japanese face for Full UI's text (Onzozo: iOS-native, no bundled font): Hiragino Sans W3 for the
 * regular weight, W6 for semibold / bold, found through CoreText (its PostScript name must match: a missing font comes
 * back as some other face), else the first font of the system's Japanese cascade list that has a hiragana. The file is
 * merged into Full UI's ImGui fonts as their fallback (gui.cpp xi_panel_font); 0 when there is none (then '?' as before). */
static int cjk_named(CFStringRef name, char *out, size_t n, int *face)
{
	CTFontRef f = CTFontCreateWithName(name, 18.0, NULL);
	if (!f)
		return 0;
	CFStringRef ps = CTFontCopyPostScriptName(f);
	int ok = ps && CFStringCompare(ps, name, 0) == kCFCompareEqualTo &&
		 font_file_of(f, out, n, face) && *face < faces_in(out);
	if (ps)
		CFRelease(ps);
	CFRelease(f);
	return ok;
}
static int cjk_cascade(char *out, size_t n, int *face)
{
	CTFontRef base =
		CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 18.0, NULL);
	if (!base)
		return 0;
	CFStringRef lang = CFSTR("ja");
	CFArrayRef langs = CFArrayCreate(NULL, (const void **)&lang, 1,
					 &kCFTypeArrayCallBacks);
	CFArrayRef list = CTFontCopyDefaultCascadeListForLanguages(base, langs);
	int ok = 0;
	for (CFIndex i = 0; list && !ok && i < CFArrayGetCount(list); ++i) {
		CTFontRef f = CTFontCreateWithFontDescriptor(
			(CTFontDescriptorRef)CFArrayGetValueAtIndex(list, i),
			18.0, NULL);
		if (!f)
			continue;
		UniChar a = 0x3042; /* あ */
		CGGlyph g = 0;
		if (CTFontGetGlyphsForCharacters(f, &a, &g, 1) && g &&
		    font_file_of(f, out, n, face) && *face < faces_in(out))
			ok = 1;
		CFRelease(f);
	}
	if (list)
		CFRelease(list);
	CFRelease(langs);
	CFRelease(base);
	return ok;
}
int xi_ios_cjk_font_path(int weight, char *out, size_t n, int *face)
{
	static int done[2], ok[2], faces[2];
	static char paths[2][1024];
	int k = weight > 0 ? 1 : 0;
	if (!done[k]) {
		done[k] = 1;
		ok[k] = cjk_named(k ? CFSTR("HiraginoSans-W6") :
				      CFSTR("HiraginoSans-W3"),
				  paths[k], sizeof paths[k], &faces[k]) ||
			cjk_named(k ? CFSTR("HiraKakuProN-W6") :
				      CFSTR("HiraKakuProN-W3"),
				  paths[k], sizeof paths[k], &faces[k]) ||
			cjk_cascade(paths[k], sizeof paths[k], &faces[k]);
		NSLog(@"[panel] Full UI Japanese font %d: %s (face %d)", k,
		      ok[k] ? paths[k] : "none", ok[k] ? faces[k] : -1);
	}
	if (!ok[k])
		return 0;
	snprintf(out, n, "%s", paths[k]);
	*face = faces[k];
	return 1;
}
int xi_ios_ui_font_path(int weight, char *out, size_t n, int *face)
{
	static int done, ok[3], faces[3];
	static char paths[3][1024];
	if (weight < 0 || weight > 2)
		weight = 0;
	if (!done) {
		done = 1;
		const CGFloat W[3] = { 0.0, 0.3, 0.4 };
		int good = 1;
		for (int i = 0; i < 3; ++i) {
			CTFontRef f = system_weight(W[i]);
			ok[i] = font_file_of(f, paths[i], sizeof paths[i],
					     &faces[i]);
			if (f)
				CFRelease(f);
			if (!ok[i] || faces[i] >= faces_in(paths[i]))
				good = 0;
		}
		for (int i = 0; good && i < 3; ++i)
			for (int j = i + 1; j < 3; ++j)
				if (faces[i] == faces[j] &&
				    !strcmp(paths[i], paths[j]))
					good = 0;
		if (!good) {
			const CFStringRef HN[3] = {
				CFSTR("HelveticaNeue"),
				CFSTR("HelveticaNeue-Medium"),
				CFSTR("HelveticaNeue-Bold")
			};
			for (int i = 0; i < 3; ++i) {
				CTFontRef f =
					CTFontCreateWithName(HN[i], 18.0, NULL);
				ok[i] = font_file_of(f, paths[i],
						     sizeof paths[i],
						     &faces[i]) &&
					faces[i] < faces_in(paths[i]);
				if (f)
					CFRelease(f);
			}
		}
		for (int i = 0; i < 3; ++i)
			NSLog(@"[panel] Full UI font %d (%s): %s (face %d)", i,
			      good ? "system" : "Helvetica Neue",
			      ok[i] ? paths[i] : "none", ok[i] ? faces[i] : -1);
	}
	if (!ok[weight])
		return 0;
	snprintf(out, n, "%s", paths[weight]);
	*face = faces[weight];
	return 1;
}

/* iOS's keyboard over the window: its height for display_fit.c (the pad kept above it) */
static void watch_keyboard(UIWindow *w)
{
	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserverForName:UIKeyboardWillChangeFrameNotification
			object:nil
			 queue:[NSOperationQueue mainQueue]
		    usingBlock:^(NSNotification *n) {
			    CGRect r =
				    [n.userInfo[UIKeyboardFrameEndUserInfoKey]
					    CGRectValue];
			    r = [w convertRect:r fromWindow:nil];
			    /* only the part of it over the window, and only a keyboard across it: while the screen turns, a
         * hidden keyboard's frame (just below the screen, in the new orientation) against the old bounds
         * read as a keyboard up, and the band stayed away in portrait after landscape */
			    CGRect on = CGRectIntersection(r, w.bounds);
			    CGFloat over = CGRectIsNull(on) ? 0.0 :
							      on.size.height;
			    int across = !CGRectIsNull(on) &&
					 on.size.width >=
						 w.bounds.size.width * 0.6;
			    /* (r17f1c, the coordinator's order) Full UI's own compose bar up: the keyboard over the picture and the tray as
         * in any app, nothing laid out again under it (touch.c / display_fit.c see no keyboard) */
			    display_fit_set_keyboard(
				    across && over > 40.0 &&
						    !ios_compose_active() ?
					    (float)over :
					    0.0f);
		    }];
	[nc addObserverForName:UIKeyboardWillHideNotification
			object:nil
			 queue:[NSOperationQueue mainQueue]
		    usingBlock:^(NSNotification *n) {
			    (void)n;
			    display_fit_set_keyboard(0.0f);
		    }];
}

/* Once, for the game's window: the interaction on its root view, on UIKit's thread */
/* The game's view over the whole window, every so often (touch.c). SDL moves its view up while iOS's
 * keyboard would cover the chat line (its keyboardHeight, from the keyboard's notifications); a stale
 * height after a turn left the view shifted up, the game and the band ending above a black strip at
 * the foot. With no keyboard up (display_fit_keyboard, which checks the keyboard is really over the
 * window), the height is cleared and the view put back; logged when it was off. On UIKit's thread. */
int modern_fullui_floating(void); /* modern.c */
void ios_view_check(SDL_Window *win)
{
	if (!win)
		return;
	UIWindow *w = (__bridge UIWindow *)SDL_GetPointerProperty(
		SDL_GetWindowProperties(win),
		SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, NULL);
	if (!w)
		return;
	[w retain];
	dispatch_async(dispatch_get_main_queue(), ^{
		UIViewController *vc = w.rootViewController;
		UIView *v = vc.view;
		/* (round 14) and while Full UI floats with the keyboard up: its compose bar is laid out over the
         * keyboard (touch.c), so a view SDL slid up (a text input area set before Full UI) is put back too */
		if (v && (display_fit_keyboard() <= 0.0f ||
			  modern_fullui_floating())) {
			int kh = 0;
			@try {
				kh = [[vc valueForKey:@"keyboardHeight"]
					intValue];
			} @catch (NSException *e) {
				(void)e;
			}
			CGRect f = v.frame, b = w.bounds;
			int off = fabs(f.origin.y) > 0.5 ||
				  fabs(f.size.height - b.size.height) > 0.5 ||
				  fabs(f.size.width - b.size.width) > 0.5;
			if (off ||
			    (kh &&
			     display_fit_keyboard() <=
				     0.0f)) /* (round 14: with the keyboard up, only a slid view) */
			{
				NSLog(@"[display] view %.0fx%.0f at %.0f,%.0f in a window %.0fx%.0f, SDL keyboard %d: put back",
				      f.size.width, f.size.height, f.origin.x,
				      f.origin.y, b.size.width, b.size.height,
				      kh);
				if (kh &&
				    [vc respondsToSelector:
						    @selector(
							    setKeyboardHeight:)])
					[vc setValue:@0
						forKey:@"keyboardHeight"],
						[vc performSelector:
								@selector(
									updateKeyboard)];
				if (fabs(v.frame.origin.y) > 0.5 ||
				    fabs(v.frame.size.height - b.size.height) >
					    0.5)
					v.frame = b;
			}
		}
		[w release];
	});
}

/* The bar over iOS's keyboard while the chat line is typed in (Onzozo: "I can't hit tab while typing for auto
 * complete"): iOS's keyboard has no Tab, so the bar gives Tab (the game's auto-translate completion),
 * Shift+Tab (back through it) and the four arrows (Up / Down: the game's history of what was typed;
 * Left / Right: the cursor). Each sends the key as a hardware keyboard would (touch_key_tap). It rides on
 * SDL's hidden text field (SDL_uikitviewcontroller's textField), so it comes and goes with the keyboard. */
void touch_key_tap(int scancode, int shift); /* touch.c */
void touch_keyboard_hide(void); /* touch.c */

@interface XIKeyBar : NSObject
@end
@implementation XIKeyBar
- (void)tap:(UIButton *)b
{
	ios_haptic_tick();
	long t = (long)b.tag;
	if (ios_compose_key(
		    (int)(t & 0xffff),
		    (int)(t >>
			  16))) /* (round 17) the native bar's: its cursor, or the game's key after its text */
		return;
	touch_key_tap((int)(t & 0xffff), (int)(t >> 16));
}
/* The hide key and a swipe down on the bar. The first responder resigns
 * here, on UIKit's thread, so the keyboard goes whatever the game is doing. */
- (void)hide:(id)sender
{
	(void)sender;
	ios_haptic_tick();
	touch_keyboard_hide();
	[UIApplication.sharedApplication
		sendAction:@selector(resignFirstResponder)
			to:nil
		      from:nil
		  forEvent:nil];
}
@end

static XIKeyBar *g_keybar;

static UIButton *keybar_button(NSString *title, long tag, UIColor *face)
{
	UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
	[b setTitle:title forState:UIControlStateNormal];
	b.titleLabel.font = [UIFont systemFontOfSize:17
					      weight:UIFontWeightSemibold];
	[b setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
	b.backgroundColor = face;
	b.layer.cornerRadius = 6;
	b.layer.shadowColor = UIColor.blackColor.CGColor;
	b.layer.shadowOpacity = 0.3f;
	b.layer.shadowOffset = CGSizeMake(0, 1);
	b.layer.shadowRadius = 0;
	b.tag = tag;
	b.accessibilityLabel = title;
	[b addTarget:g_keybar
			  action:@selector(tap:)
		forControlEvents:UIControlEventTouchDown];
	return b;
}

/* iOS's own hide-keyboard symbol, as on an iPad's keyboard */
static UIButton *keybar_hide(UIColor *face)
{
	UIImage *img = [UIImage
		 systemImageNamed:@"keyboard.chevron.compact.down"
		withConfiguration:
			[UIImageSymbolConfiguration
				configurationWithPointSize:17
						    weight:UIImageSymbolWeightSemibold]];
	UIButton *b = keybar_button(@"", 0, face);
	[b removeTarget:g_keybar
			 action:NULL
	       forControlEvents:UIControlEventAllEvents];
	[b setImage:img forState:UIControlStateNormal];
	b.tintColor = UIColor.labelColor;
	b.accessibilityLabel = @"Hide keyboard";
	[b addTarget:g_keybar
			  action:@selector(hide:)
		forControlEvents:UIControlEventTouchUpInside];
	return b;
}

/* the bar's view: Tab and Shift+Tab at the left, the arrows at the right, in the keyboard's own look */
UIView *xi_keyboard_bar_view(CGFloat width)
{
	if (!g_keybar)
		g_keybar = [[XIKeyBar alloc] init];
	UIInputView *bar = [[[UIInputView alloc]
		 initWithFrame:CGRectMake(0, 0, width, 46)
		inputViewStyle:UIInputViewStyleKeyboard] autorelease];
	bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	UIColor *face = [UIColor colorWithDynamicProvider:^UIColor *(
					 UITraitCollection *tc) {
		return tc.userInterfaceStyle == UIUserInterfaceStyleDark ?
			       [UIColor colorWithWhite:0.42 alpha:1] :
			       UIColor.whiteColor;
	}];
	UIStackView *left = [[[UIStackView alloc] initWithArrangedSubviews:@[
		keybar_button(@"Tab ⇥", SDL_SCANCODE_TAB, face),
		keybar_button(@"⇧Tab", SDL_SCANCODE_TAB | 0x10000, face),
	]] autorelease];
	UIStackView *right = [[[UIStackView alloc] initWithArrangedSubviews:@[
		keybar_button(@"←", SDL_SCANCODE_LEFT, face),
		keybar_button(@"↑", SDL_SCANCODE_UP, face),
		keybar_button(@"↓", SDL_SCANCODE_DOWN, face),
		keybar_button(@"→", SDL_SCANCODE_RIGHT, face),
		keybar_hide(face),
	]] autorelease];
	UISwipeGestureRecognizer *down = [[[UISwipeGestureRecognizer alloc]
		initWithTarget:g_keybar
			action:@selector(hide:)] autorelease];
	down.direction = UISwipeGestureRecognizerDirectionDown;
	[bar addGestureRecognizer:down];
	for (UIStackView *st in @[left, right]) {
		st.axis = UILayoutConstraintAxisHorizontal;
		st.spacing = 6;
		st.distribution = UIStackViewDistributionFillEqually;
		st.translatesAutoresizingMaskIntoConstraints = NO;
		[bar addSubview:st];
	}
	[NSLayoutConstraint activateConstraints:@[
		[left.leadingAnchor
			constraintEqualToAnchor:bar.safeAreaLayoutGuide
							.leadingAnchor
				       constant:6],
		[left.topAnchor constraintEqualToAnchor:bar.topAnchor
					       constant:5],
		[left.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor
						  constant:-5],
		[left.widthAnchor constraintEqualToConstant:150],
		[right.trailingAnchor
			constraintEqualToAnchor:bar.safeAreaLayoutGuide
							.trailingAnchor
				       constant:-6],
		[right.topAnchor constraintEqualToAnchor:bar.topAnchor
						constant:5],
		[right.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor
						   constant:-5],
		[right.widthAnchor constraintEqualToConstant:250],
	]];
	return bar;
}

static void keyboard_bar(UIWindow *w)
{
	UIViewController *vc = w.rootViewController;
	UITextField *tf = nil;
	@try {
		tf = [vc valueForKey:@"textField"];
	} @catch (NSException *e) {
		(void)e;
	}
	if (![tf isKindOfClass:[UITextField class]]) {
		fprintf(stderr,
			"[display] no SDL text field: no keyboard bar\n");
		return;
	}
	tf.inputAccessoryView = xi_keyboard_bar_view(w.bounds.size.width);
	if (tf.isFirstResponder)
		[tf reloadInputViews];
	fprintf(stderr,
		"[display] keyboard bar: Tab, Shift+Tab, arrows, hide\n");
}

void ios_hinge_watch(SDL_Window *win)
{
	static int watching;
	if (watching || !win)
		return;
	UIWindow *w = (__bridge UIWindow *)SDL_GetPointerProperty(
		SDL_GetWindowProperties(win),
		SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, NULL);
	if (!w)
		return;
	watching = 1;
	[w retain];
	dispatch_async(dispatch_get_main_queue(), ^{
		watch_keyboard(w);
	});
	[w retain];
	dispatch_async(dispatch_get_main_queue(), ^{
		keyboard_bar(w);
		[w release];
	});
	dispatch_async(dispatch_get_main_queue(), ^{
		watch_audio();
	}); /* muted away, heard again back in the game */
	if (@available(iOS 27.1, *)) {
		[w retain];
		dispatch_async(dispatch_get_main_queue(), ^{
			UIView *v = w.rootViewController.view ?
					    w.rootViewController.view :
					    w;
			UIHingeInteraction *hi = [[UIHingeInteraction alloc]
				initWithUpdateHandler:^(
					UIHingeInteraction *i,
					UIHingeInteractionUpdate *u) {
					(void)i;
					UIHinge *h = u.hinge;
					display_fit_hinge(h ? (int)h.status : 0,
							  h ? (float)h.angle :
							      0.0f);
				}];
			[v addInteraction:hi]; /* the view keeps it */
			[hi release];
			[w release];
			fprintf(stderr, "[display] watching the hinge\n");
		});
	} else
		fprintf(stderr,
			"[display] no hinge interface before iOS 27.1\n");
}
