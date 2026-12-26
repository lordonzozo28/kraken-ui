/* ios_compose.m - (round 17) Full UI's compose bar as iOS's own: a real UITextField on a bar that rides on the
 * system keyboard (Onzozo, 7 Dec: "the iOS translucent keyboard that pops up ... it doesn't smush the page, it just
 * covers the page"; "can't you use the built-in iOS features?").
 *
 * While Full UI floats and the game's chat line is open, this bar is the typing surface instead of SDL's hidden
 * text field: the system keyboard in its dark translucent look, iOS's cursor, selection, paste, dictation and
 * autocorrect (off for a line starting with '/'), a channel menu (UIMenu), Send and Cancel. The keyboard covers the
 * picture as in any app; the picture is not resized (touch.c, display_fit.c). The bar's foot is pinned to
 * view.keyboardLayoutGuide, so iOS places it on every screen and orientation.
 *
 * The game's chat line stays the source of truth: every edit is copied into it (xi_chat_set_input, the game's
 * thread), Tab / Shift+Tab / Up / Down go to the game as keys and the line is read back into the field, Send copies
 * the text and presses Return, Cancel presses Escape. Left / Right move the field's own cursor. UIKit's thread
 * posts to a small mailbox; host64.c's chat_keyboard (the game's thread) empties it once a frame. MRC. */
#import <UIKit/UIKit.h>
#include <SDL3/SDL.h>
#include <pthread.h>
#include <string.h>
#include "ios_compose.h"

void ios_haptic_tick(void); /* ios_hinge.m */

/* ---- the mailbox (UIKit's thread -> the game's) ---- */
static pthread_mutex_t g_mx = PTHREAD_MUTEX_INITIALIZER;
/*
 * The bar's actions, in order, for the game's thread. A queue, so a Send
 * or Cancel is never lost to a key pressed before the game took it. Edits
 * in a row become one: only the last text matters.
 */
enum { ACT_MAX = 16 };
static struct {
	int act, key, shift;
	char text[512];
} g_q[ACT_MAX];
static int g_qhead, g_qn;
static SDL_AtomicInt
	g_shown; /* the bar asked up (set at once, before UIKit's thread shows it) */

static void post(int act, const char *text, int key, int shift)
{
	pthread_mutex_lock(&g_mx);
	int last = (g_qhead + g_qn - 1) % ACT_MAX;
	if (!(g_qn && act == IOS_COMPOSE_EDIT &&
	      g_q[last].act == IOS_COMPOSE_EDIT)) {
		if (g_qn == ACT_MAX) { /* full: the oldest goes */
			g_qhead = (g_qhead + 1) % ACT_MAX, --g_qn;
			fprintf(stderr, "[compose] queue full: an action dropped\n");
		}
		last = (g_qhead + g_qn++) % ACT_MAX;
	}
	g_q[last].act = act, g_q[last].key = key, g_q[last].shift = shift;
	snprintf(g_q[last].text, sizeof g_q[last].text, "%s",
		 text ? text : "");
	pthread_mutex_unlock(&g_mx);
}

int ios_compose_take(char *text, size_t n, int *key, int *shift)
{
	int a = 0;
	pthread_mutex_lock(&g_mx);
	if (g_qn) {
		a = g_q[g_qhead].act;
		snprintf(text, n, "%s", g_q[g_qhead].text);
		*key = g_q[g_qhead].key, *shift = g_q[g_qhead].shift;
		g_qhead = (g_qhead + 1) % ACT_MAX, --g_qn;
	}
	pthread_mutex_unlock(&g_mx);
	return a;
}

int ios_compose_active(void)
{
	return SDL_GetAtomicInt(&g_shown);
}
static SDL_AtomicInt
	g_bar_top; /* (r17j) the bar's top, points x 16 (UIKit's thread sets it) */

/* (r17f1) the bar shown at once on Full UI's Type, before the game's chat line reports open: held up this long for
 * the line (host64.c chat_keyboard keeps it), then put away if the line never opened */
static SDL_AtomicInt g_early_ms;
void ios_compose_early(void)
{
	SDL_SetAtomicInt(&g_early_ms, (int)(SDL_GetTicks() & 0x7fffffff));
}
int ios_compose_early_pending(void)
{
	int at = SDL_GetAtomicInt(&g_early_ms);
	if (!at)
		return 0;
	if ((int)(SDL_GetTicks() & 0x7fffffff) - at <
	    2500) /* (r17f1b) the two Spaces of touch.c (700 ms apart) and the line's answer */
		return 1;
	SDL_SetAtomicInt(&g_early_ms, 0);
	return 0;
}
void ios_compose_early_done(void)
{
	SDL_SetAtomicInt(&g_early_ms, 0);
}

/* Layout > Controls > iOS keyboard bar (xi.ui.native_compose(on)): off, Full UI's drawn bar and SDL's field as round 16 */
static SDL_AtomicInt g_off;
void ios_compose_enable(int on)
{
	SDL_SetAtomicInt(&g_off, on ? 0 : 1);
}
int ios_compose_enabled(void)
{
	return !SDL_GetAtomicInt(&g_off);
}

/* ---- the bar ---- */
static const struct {
	const char *name;
	const char *prefix;
} CHANNELS[] = {
	{ "Say", "/s " },	   { "Party", "/p " },	{ "Linkshell", "/l " },
	{ "Linkshell 2", "/l2 " }, { "Shout", "/sh " }, { "Yell", "/yell " },
	{ "Tell", "/t " },	   { "Emote", "/em " },
};

@interface XICompose : NSObject <UITextFieldDelegate>
@property (nonatomic, assign) UIView *bar;
@property (nonatomic, assign) UITextField *field;
@property (nonatomic, assign) UIButton *channel;
@property (nonatomic, assign)
	BOOL silent; /* setting the text ourselves: no edit posted */
@end

static XICompose *g_c;
static NSString *
	g_last_set; /* what the game's line read back last (the field shows it) */
/* (typing lane) what the bar is open for (ios_compose_mode; UIKit's thread): 0 chat, 1 a search of Full UI's, 2 a game
 * window's line */
static int g_mode;
static NSString *g_mode_label;
static NSString *g_mode_hint;

static NSString *channel_of(NSString *t)
{
	for (size_t i = 0; i < sizeof CHANNELS / sizeof CHANNELS[0]; ++i)
		if ([t hasPrefix:@(CHANNELS[i].prefix)])
			return @(CHANNELS[i].name);
	return [t hasPrefix:@"/"] ? @"Command" : @"Say";
}

static UIMenu *channel_menu(void);

@implementation XICompose
- (void)refreshChannel
{
	NSString *t = self.field.text ?: @"";
	UITextAutocorrectionType want;
	UITextAutocapitalizationType cap;
	UIReturnKeyType ret;
	if (g_mode) /* (typing lane) a field: its label in the chip, no channel menu, nothing "fixed" in a name or a search */
	{
		NSString *label = g_mode_label.length ?
					  g_mode_label :
					  (g_mode == 1 ? @"Search" : @"Text");
		[self.channel setTitle:label forState:UIControlStateNormal];
		self.channel.showsMenuAsPrimaryAction = NO;
		self.channel.menu = nil;
		self.channel.userInteractionEnabled = NO;
		self.field.placeholder =
			g_mode_hint.length ?
				g_mode_hint :
				(g_mode == 1 ? @"Search" : @"Type, then Done");
		want = UITextAutocorrectionTypeNo;
		cap = g_mode == 2 ? UITextAutocapitalizationTypeWords :
				    UITextAutocapitalizationTypeNone;
		ret = g_mode == 1 ? UIReturnKeySearch : UIReturnKeyDone;
	} else {
		[self.channel setTitle:channel_of(t)
			      forState:UIControlStateNormal];
		if (!self.channel.menu)
			self.channel.menu = channel_menu();
		self.channel.showsMenuAsPrimaryAction = YES;
		self.channel.userInteractionEnabled = YES;
		self.field.placeholder = @"Message";
		/* commands and names: no autocorrect (iOS would "fix" /sh to /she); prose: iOS's own */
		want = [t hasPrefix:@"/"] ? UITextAutocorrectionTypeNo :
					    UITextAutocorrectionTypeDefault;
		/* (r17f1) and no capital letter forced on a command */
		cap = [t hasPrefix:@"/"] ?
			      UITextAutocapitalizationTypeNone :
			      UITextAutocapitalizationTypeSentences;
		ret = UIReturnKeySend;
	}
	if (self.field.autocorrectionType != want ||
	    self.field.autocapitalizationType != cap ||
	    self.field.returnKeyType != ret) {
		self.field.autocorrectionType = want;
		self.field.autocapitalizationType = cap;
		self.field.returnKeyType = ret;
		if (self.field.isFirstResponder)
			[self.field reloadInputViews];
	}
}
- (void)edited:(UITextField *)f
{
	/* (r17f1) the keyboard is iOS's default one now (dictation, emoji, QuickType): what the game's line cannot hold is
     * made plain here (curly quotes, dashes, the ellipsis) or left out (emoji, other scripts) */
	NSString *t0 = f.text ?: @"";
	NSMutableString *m = [NSMutableString stringWithCapacity:t0.length];
	BOOL changed = NO;
	for (NSUInteger i = 0; i < t0.length; ++i) {
		unichar c = [t0 characterAtIndex:i];
		if (c >= 0x20 && c < 0x7f) {
			[m appendFormat:@"%C", c];
			continue;
		}
		changed = YES;
		if (c == 0x2018 || c == 0x2019)
			[m appendString:@"'"];
		else if (c == 0x201C || c == 0x201D)
			[m appendString:@"\""];
		else if (c == 0x2013 || c == 0x2014)
			[m appendString:@"-"];
		else if (c == 0x2026)
			[m appendString:@"..."];
		else if (c == 0xA0)
			[m appendString:@" "];
	}
	if (changed) {
		self.silent = YES;
		f.text = m;
		self.silent = NO;
	}
	[self refreshChannel];
	if (!self.silent)
		post(IOS_COMPOSE_EDIT, f.text.UTF8String ?: "", 0, 0);
}
- (void)send
{
	ios_haptic_tick();
	fprintf(stderr, "[compose] %llu ms: Send (%d characters)\n",
		(unsigned long long)SDL_GetTicks(),
		(int)self.field.text.length);
	post(IOS_COMPOSE_SEND, self.field.text.UTF8String ?: "", 0, 0);
}
- (void)cancel
{
	ios_haptic_tick();
	post(IOS_COMPOSE_CANCEL, NULL, 0, 0);
}
- (BOOL)textFieldShouldReturn:(UITextField *)f
{
	(void)f;
	[self send];
	return NO;
}
- (BOOL)textField:(UITextField *)f
	shouldChangeCharactersInRange:(NSRange)r
		    replacementString:(NSString *)s
{
	/* the game's line holds about 120 characters of plain text */
	NSString *next = [f.text stringByReplacingCharactersInRange:r
							 withString:s];
	return [next lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 120;
}
/* (r17f2, Onzozo: "a more graceful way to get rid of the keyboard") a drag down on the bar: the bar follows the finger;
 * let go past a third of its height plus 40 points (or flicked down), the bar and the keyboard go away (iOS's own
 * animation); short of it, the bar springs back. The keyboard itself does not track the finger (it is iOS's, in its own
 * window: only a scroll view's interactive dismissal moves it, and this bar has none). */
- (void)drag:(UIPanGestureRecognizer *)g
{
	CGFloat dy = [g translationInView:self.bar].y,
		vy = [g velocityInView:self.bar].y;
	if (g.state == UIGestureRecognizerStateChanged)
		self.bar.transform = CGAffineTransformMakeTranslation(
			0, dy > 0 ? dy : dy * 0.15);
	else if (g.state == UIGestureRecognizerStateEnded ||
		 g.state == UIGestureRecognizerStateCancelled) {
		BOOL away = g.state == UIGestureRecognizerStateEnded &&
			    (dy > IOS_COMPOSE_BAR_H / 3.0 + 40.0 ||
			     (vy > 700.0 && dy > 8.0));
		if (away) {
			ios_haptic_tick();
			post(IOS_COMPOSE_AWAY, NULL, 0,
			     0); /* host64.c: "dismissed by a swipe down" */
		}
		[UIView animateWithDuration:0.35
					 delay:0
			usingSpringWithDamping:0.85
			 initialSpringVelocity:0
				       options:UIViewAnimationOptionBeginFromCurrentState
				    animations:^{
					    self.bar.transform =
						    CGAffineTransformIdentity;
				    }
				    completion:nil];
	}
}
- (void)pick:(NSString *)prefix
{
	if (g_mode) /* (typing lane) a field has no channel */
		return;
	NSString *t = self.field.text ?: @"";
	/* the old channel's prefix off, the new one on */
	for (size_t i = 0; i < sizeof CHANNELS / sizeof CHANNELS[0]; ++i)
		if ([t hasPrefix:@(CHANNELS[i].prefix)]) {
			t = [t substringFromIndex:strlen(CHANNELS[i].prefix)];
			break;
		}
	self.field.text = [prefix stringByAppendingString:t];
	[self edited:self.field];
}
@end

static UIMenu *channel_menu(void)
{
	NSMutableArray *items = [NSMutableArray array];
	for (size_t i = 0; i < sizeof CHANNELS / sizeof CHANNELS[0]; ++i) {
		NSString *pre = @(CHANNELS[i].prefix);
		[items addObject:[UIAction actionWithTitle:@(CHANNELS[i].name)
						     image:nil
						identifier:nil
						   handler:^(UIAction *a) {
							   (void)a;
							   [g_c pick:pre];
						   }]];
	}
	return [UIMenu menuWithTitle:@"Channel" children:items];
}

static UIView *make_bar(UIView *host)
{
	XICompose *c = g_c;
	UIView *bar = [[[UIView alloc] init] autorelease];
	bar.translatesAutoresizingMaskIntoConstraints = NO;
	bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	UIVisualEffectView *glass = [[[UIVisualEffectView alloc]
		initWithEffect:
			[UIBlurEffect
				effectWithStyle:
					UIBlurEffectStyleSystemChromeMaterialDark]]
		autorelease];
	glass.translatesAutoresizingMaskIntoConstraints = NO;
	[bar addSubview:glass];

	UIButtonConfiguration *cc =
		[UIButtonConfiguration grayButtonConfiguration];
	cc.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
	cc.image = [UIImage
		 systemImageNamed:@"chevron.down"
		withConfiguration:
			[UIImageSymbolConfiguration
				configurationWithPointSize:11
						    weight:UIImageSymbolWeightSemibold]];
	cc.imagePlacement = NSDirectionalRectEdgeTrailing;
	cc.imagePadding = 4;
	UIButton *channel = [UIButton buttonWithConfiguration:cc
						primaryAction:nil];
	[channel setTitle:@"Say" forState:UIControlStateNormal];
	channel.menu = channel_menu();
	channel.showsMenuAsPrimaryAction = YES;

	UITextField *f = [[[UITextField alloc] init] autorelease];
	f.borderStyle = UITextBorderStyleNone;
	f.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
	f.layer.cornerRadius = 18;
	f.leftView = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)]
		autorelease];
	f.leftViewMode = UITextFieldViewModeAlways;
	f.textColor = UIColor.labelColor;
	f.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
	f.adjustsFontForContentSizeCategory = YES;
	f.placeholder = @"Message";
	f.keyboardAppearance = UIKeyboardAppearanceDark;
	f.keyboardType =
		UIKeyboardTypeDefault; /* (r17f1) iOS's own keyboard: dictation, emoji, QuickType (edited: makes it plain) */
	f.spellCheckingType = UITextSpellCheckingTypeDefault;
	f.secureTextEntry = NO;
	f.returnKeyType = UIReturnKeySend;
	f.enablesReturnKeyAutomatically = NO;
	f.smartQuotesType =
		UITextSmartQuotesTypeNo; /* no curly quotes or long dashes the game cannot show */
	f.smartDashesType = UITextSmartDashesTypeNo;
	f.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
	f.autocapitalizationType = UITextAutocapitalizationTypeSentences;
	f.clearButtonMode = UITextFieldViewModeWhileEditing;
	f.delegate = c;
	[f addTarget:c
			  action:@selector(edited:)
		forControlEvents:UIControlEventEditingChanged];
	/* (r17f1c) no Tab / arrows row over the keyboard (the game's line is not used: those keys had nothing to act on) */

	UIButton *send = [UIButton
		systemButtonWithImage:
			[UIImage systemImageNamed:@"arrow.up.circle.fill"
				withConfiguration:
					[UIImageSymbolConfiguration
						configurationWithPointSize:30]]
			       target:c
			       action:@selector(send)];
	send.accessibilityLabel = @"Send";
	/* (r17f2) one close control: the keyboard-down chevron (the bar and the keyboard away), 44 points to
     * touch */
	UIButton *cancel = [UIButton
		systemButtonWithImage:
			[UIImage systemImageNamed:@"keyboard.chevron.compact.down"
				withConfiguration:
					[UIImageSymbolConfiguration
						configurationWithPointSize:19
								    weight:UIImageSymbolWeightRegular]]
			       target:c
			       action:@selector(cancel)];
	cancel.tintColor = UIColor.secondaryLabelColor;
	cancel.accessibilityLabel = @"Hide keyboard";
	[cancel.widthAnchor constraintGreaterThanOrEqualToConstant:44].active =
		YES;
	[cancel.heightAnchor constraintGreaterThanOrEqualToConstant:44].active =
		YES;

	UIStackView *row = [[[UIStackView alloc]
		initWithArrangedSubviews:@[cancel, channel, f, send]]
		autorelease];
	row.axis = UILayoutConstraintAxisHorizontal;
	row.spacing = 8;
	row.alignment = UIStackViewAlignmentCenter;
	row.translatesAutoresizingMaskIntoConstraints = NO;
	[bar addSubview:row];
	[channel setContentHuggingPriority:UILayoutPriorityRequired
				   forAxis:UILayoutConstraintAxisHorizontal];
	[cancel setContentHuggingPriority:UILayoutPriorityRequired
				  forAxis:UILayoutConstraintAxisHorizontal];
	[send setContentHuggingPriority:UILayoutPriorityRequired
				forAxis:UILayoutConstraintAxisHorizontal];

	UIPanGestureRecognizer *pan = [[[UIPanGestureRecognizer alloc]
		initWithTarget:c
			action:@selector(drag:)] autorelease];
	pan.cancelsTouchesInView = YES;
	[bar addGestureRecognizer:pan];

	[host addSubview:bar];
	UILayoutGuide *safe = host.safeAreaLayoutGuide;
	[NSLayoutConstraint activateConstraints:@[
		[glass.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
		[glass.trailingAnchor
			constraintEqualToAnchor:bar.trailingAnchor],
		[glass.topAnchor constraintEqualToAnchor:bar.topAnchor],
		[glass.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor],
		[bar.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],
		[bar.trailingAnchor
			constraintEqualToAnchor:host.trailingAnchor],
		[bar.bottomAnchor
			constraintEqualToAnchor:host.keyboardLayoutGuide
							.topAnchor],
		[bar.heightAnchor constraintEqualToConstant:IOS_COMPOSE_BAR_H],
		[row.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor
						  constant:10],
		[row.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor
						   constant:-10],
		[row.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
		[f.heightAnchor constraintEqualToConstant:36],
		[channel.heightAnchor constraintEqualToConstant:32],
	]];
	host.keyboardLayoutGuide.followsUndockedKeyboard = YES;
	/* (r17f1c) the app to the background: the bar away (host64.c logs it) */
	[[NSNotificationCenter defaultCenter]
		addObserverForName:UIApplicationDidEnterBackgroundNotification
			    object:nil
			     queue:NSOperationQueue.mainQueue
			usingBlock:^(NSNotification *n) {
				(void)n;
				if (SDL_GetAtomicInt(&g_shown))
					post(IOS_COMPOSE_BACKGROUND, NULL, 0,
					     0);
			}];
	/* (r17j, Onzozo: the search's results "covered by the keyboard and the search bar" turned) the bar's top for Full UI
     * (ios_compose_bar_top): the layer is not cut at the keyboard while this bar is up (ios_hinge.m tells touch.c no
     * keyboard), so the addon is told where the bar is. From the keyboard's end frame as it starts to move (the bar
     * rides on its top), then from the bar's own frame once laid out. */
	void (^kb_moved)(NSNotification *) = ^(NSNotification *n) {
		CGRect r = [host
			convertRect:[n.userInfo[UIKeyboardFrameEndUserInfoKey]
					    CGRectValue]
			   fromView:nil];
		CGRect on = CGRectIntersection(r, host.bounds);
		int across = !CGRectIsNull(on) &&
			     on.size.width >= host.bounds.size.width * 0.6 &&
			     on.size.height > 40.0;
		float top = across ? (float)(on.origin.y - IOS_COMPOSE_BAR_H) :
				     0.0f;
		if ([n.name isEqualToString:UIKeyboardDidChangeFrameNotification] &&
		    across && g_c.bar && !g_c.bar.hidden)
			top = (float)[g_c.bar convertRect:g_c.bar.bounds
						   toView:host]
				      .origin.y;
		if (top < 0.0f)
			top = 0.0f;
		int was = SDL_SetAtomicInt(&g_bar_top, (int)(top * 16.0f));
		if (SDL_abs(was - (int)(top * 16.0f)) >= 16)
			fprintf(stderr,
				"[compose] %llu ms: the bar's top at %.0f points (%s)\n",
				(unsigned long long)SDL_GetTicks(), top,
				across ? "the keyboard's top less the bar" :
					 "no keyboard");
	};
	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserverForName:UIKeyboardWillChangeFrameNotification
			object:nil
			 queue:NSOperationQueue.mainQueue
		    usingBlock:kb_moved];
	[nc addObserverForName:UIKeyboardDidChangeFrameNotification
			object:nil
			 queue:NSOperationQueue.mainQueue
		    usingBlock:kb_moved];
	[nc addObserverForName:UIKeyboardWillHideNotification
			object:nil
			 queue:NSOperationQueue.mainQueue
		    usingBlock:^(NSNotification *n) {
			    (void)n;
			    SDL_SetAtomicInt(&g_bar_top, 0);
		    }];
	c.bar = bar, c.field = f, c.channel = channel;
	return bar;
}

/* (r17j) the bar's top in the game view's points while it is up over iOS's keyboard; 0 unknown (no keyboard yet) */
float ios_compose_bar_top(void)
{
	return SDL_GetAtomicInt(&g_shown) ?
		       (float)SDL_GetAtomicInt(&g_bar_top) / 16.0f :
		       0.0f;
}

void ios_compose_show(SDL_Window *win, int on, const char *text)
{
	SDL_SetAtomicInt(&g_shown, on ? 1 : 0);
	UIWindow *w = win ? (__bridge UIWindow *)SDL_GetPointerProperty(
				    SDL_GetWindowProperties(win),
				    SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER,
				    NULL) :
			    nil;
	if (!w)
		return;
	NSString *t = on ? [NSString stringWithUTF8String:text ? text : ""] :
			   nil;
	[w retain];
	[t retain];
	dispatch_async(dispatch_get_main_queue(), ^{
		UIView *host = w.rootViewController.view;
		if (!g_c)
			g_c = [[XICompose alloc] init];
		if (on && host && !g_c.bar)
			make_bar(host);
		if (on && g_c.bar) {
			g_c.silent = YES;
			g_c.field.text = t ?: @"";
			g_c.silent = NO;
			[g_c refreshChannel];
			[g_last_set release], g_last_set = [t copy];
			g_c.bar.transform = CGAffineTransformIdentity;
			g_c.bar.hidden = NO;
			[host bringSubviewToFront:g_c.bar];
			BOOL fr = [g_c.field becomeFirstResponder];
			fprintf(stderr,
				"[compose] %llu ms: the native bar up (%d characters), first responder %s\n",
				(unsigned long long)SDL_GetTicks(),
				(int)t.length, fr ? "yes" : "NO");
		} else if (!on && g_c.bar) {
			[g_c.field resignFirstResponder];
			g_c.bar.hidden = YES;
			fprintf(stderr,
				"[compose] %llu ms: the native bar away\n",
				(unsigned long long)SDL_GetTicks());
		}
		[t release];
		[w release];
	});
}

/* the game's line read back after a key (Tab, history): shown in the field if it changed */
void ios_compose_set_text(const char *text)
{
	NSString *t = [[NSString alloc] initWithUTF8String:text ? text : ""];
	if (!t)
		return; /* (not UTF-8: left as typed) */
	dispatch_async(dispatch_get_main_queue(), ^{
		if (g_c.field && ![g_c.field.text isEqualToString:t]) {
			g_c.silent = YES;
			g_c.field.text = t;
			g_c.silent = NO;
			[g_c refreshChannel];
		}
		[t release];
	});
}

/* the key bar's keys while the native bar is up (ios_hinge.m XIKeyBar): Left / Right the field's own cursor,
 * the rest to the game (with the text copied first). 1 if taken. UIKit's thread. */
int ios_compose_key(int scancode, int shift)
{
	if (!SDL_GetAtomicInt(&g_shown) || !g_c.field.isFirstResponder)
		return 0;
	if (scancode == SDL_SCANCODE_LEFT || scancode == SDL_SCANCODE_RIGHT) {
		UITextField *f = g_c.field;
		UITextRange *r = f.selectedTextRange;
		UITextPosition *p =
			scancode == SDL_SCANCODE_LEFT ?
				[f positionFromPosition:r.start offset:-1] :
				[f positionFromPosition:r.end offset:1];
		if (p)
			f.selectedTextRange = [f textRangeFromPosition:p
							    toPosition:p];
		return 1;
	}
	post(IOS_COMPOSE_KEY, g_c.field.text.UTF8String ?: "", scancode, shift);
	return 1;
}

/* (typing lane) the bar dressed for chat or a field (ios_compose.h) */
void ios_compose_mode(int purpose, const char *label, const char *placeholder)
{
	NSString *l = [[NSString alloc] initWithUTF8String:label ? label : ""];
	NSString *h = [[NSString alloc]
		initWithUTF8String:placeholder ? placeholder : ""];
	int m = purpose == 1 ? 1 : purpose == 2 ? 2 : 0;
	dispatch_async(dispatch_get_main_queue(), ^{
		g_mode = m;
		[g_mode_label release], g_mode_label = [l copy];
		[g_mode_hint release], g_mode_hint = [h copy];
		if (g_c.field)
			[g_c refreshChannel];
		[l release];
		[h release];
	});
}
