/* ios_native.m - (round 17, step 2) Full UI's native pieces: iOS's own search fields (UISearchTextField), menus
 * (UIMenu from a button, iOS 17.4's performPrimaryAction; an action sheet before it), alerts (UIAlertController),
 * collection views (grids paging like the emoji keyboard, lists; native drag to reorder; context menus) and the
 * chrome of side panels and the Equipment drawer (iOS's material, SF Symbols, a pan to close, a clear hole where
 * the drawn page shows and the game view takes the touches). Onzozo, 7 Dec: "don't reinvent anything if it already
 * exists in iOS". The spec format is in ios_native.h. MRC, as the rest of the iOS host.
 *
 * Threads: ios_native_send (the game's thread) copies the spec and hands it to the main queue, where the views
 * live; events go the other way through a mutex-guarded buffer the game's thread empties (ios_native_poll). A
 * kept piece (search, list, panel) not sent for 3 frames is hidden: Lua stays immediate-mode, as ImGui is. */
#import <UIKit/UIKit.h>
#include <pthread.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include "ios_native.h"
#import <objc/runtime.h>

void ios_haptic_tick(void); /* ios_hinge.m */

/* ---- events (UIKit's thread -> the game's) ---- */
static pthread_mutex_t g_mx = PTHREAD_MUTEX_INITIALIZER;
static char g_ev[16384];
static size_t g_evn;
static int g_up;

static int g_mode_pick =
	-1; /* (modes) the host's own sheet: its answer, for the game's thread (ios_native_mode_pick) */
static void emit(NSString *line)
{
	const char *s = line.UTF8String;
	if (!s)
		return;
	/* (modes) the mode sheet and the controller offer are the host's, not Lua's: answered here even with Lua down */
	if (!strncmp(s, "fumode\tpick\t", 12) ||
	    !strncmp(s, "fumodec\tpick\t", 13)) {
		int v = atoi(strchr(s + 7, '\t') ? strrchr(s, '\t') + 1 : "-1");
		if (s[6] == 'c')
			v = v == 0 ? 10 :
				     -1; /* the offer: Game mode, or Not now */
		__atomic_store_n(&g_mode_pick, v, __ATOMIC_RELAXED);
		return;
	}
	if (!strncmp(s, "fumode", 6) || !strncmp(s, "funote", 6))
		return; /* (dismissed: nothing to do) */
	size_t n = strlen(s);
	pthread_mutex_lock(&g_mx);
	if (g_evn + n + 2 < sizeof g_ev) {
		memcpy(g_ev + g_evn, s, n);
		g_evn += n;
		g_ev[g_evn++] = '\n';
		g_ev[g_evn] = 0;
	}
	pthread_mutex_unlock(&g_mx);
}

int ios_native_poll(char *out, size_t n)
{
	pthread_mutex_lock(&g_mx);
	size_t k = g_evn < n - 1 ? g_evn : n - 1;
	memcpy(out, g_ev, k);
	out[k] = 0;
	g_evn = 0;
	g_ev[0] = 0;
	pthread_mutex_unlock(&g_mx);
	return (int)k;
}

int ios_native_up(void)
{
	return __atomic_load_n(&g_up, __ATOMIC_RELAXED);
}

/* (modes) the host's answers: 0 touch, 1 pad, 2 game (the sheet), 10 Game mode (the controller offer); -1 none */
int ios_native_mode_pick(void)
{
	return __atomic_exchange_n(&g_mode_pick, -1, __ATOMIC_RELAXED);
}

void ios_native_env(int *rm, int *rt, int *bold, float *scale)
{
	/* readable from any thread (UIKit's accessibility getters are) */
	*rm = UIAccessibilityIsReduceMotionEnabled();
	*rt = UIAccessibilityIsReduceTransparencyEnabled();
	*bold = UIAccessibilityIsBoldTextEnabled();
	static float s = 1.f;
	static int asked;
	if (!asked) {
		asked = 1;
		dispatch_async(dispatch_get_main_queue(), ^{
			UIFontMetrics *m = [UIFontMetrics
				metricsForTextStyle:UIFontTextStyleBody];
			s = (float)([m scaledValueForValue:17.0] / 17.0);
		});
		[[NSNotificationCenter defaultCenter]
			addObserverForName:UIContentSizeCategoryDidChangeNotification
				    object:nil
				     queue:[NSOperationQueue mainQueue]
				usingBlock:^(NSNotification *note) {
					(void)note;
					UIFontMetrics *m = [UIFontMetrics
						metricsForTextStyle:
							UIFontTextStyleBody];
					s = (float)(
						[m scaledValueForValue:17.0] /
						17.0);
				}];
	}
	*scale = s;
}

/* ---- the views' home: the game's root view, scaled from the layer's points ---- */
static CGSize g_layer = { 0, 0 };
static unsigned g_frame;

static UIView *root_view(void)
{
	for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
		if (![sc isKindOfClass:[UIWindowScene class]])
			continue;
		for (UIWindow *w in ((UIWindowScene *)sc).windows)
			if (w.isKeyWindow && w.rootViewController.view)
				return w.rootViewController.view;
	}
	return nil;
}

static CGRect to_view(UIView *root, CGFloat x, CGFloat y, CGFloat w, CGFloat h)
{
	CGSize b = root.bounds.size;
	CGFloat sx = g_layer.width > 0 ? b.width / g_layer.width : 1,
		sy = g_layer.height > 0 ? b.height / g_layer.height : 1;
	return CGRectMake(x * sx, y * sy, w * sx, h * sy);
}

static NSString *field(NSArray *f, NSUInteger i)
{
	return i < f.count ? f[i] : @"";
}
static CGFloat num(NSArray *f, NSUInteger i)
{
	return (CGFloat)[field(f, i) doubleValue];
}

/* images: a file under ashita/, bytes Lua sent (a BMP icon), or an SF Symbol */
static NSMutableDictionary *g_img;
/* (r17f) a picture with opaque black made clear (the game loads its item bitmaps with D3DX's colour key 0xFF000000) */
static UIImage *keyed(UIImage *src)
{
	CGImageRef cg = src.CGImage;
	if (!cg)
		return src;
	size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
	if (!w || !h || w > 256 || h > 256)
		return src;
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef cx = CGBitmapContextCreate(
		NULL, w, h, 8, w * 4, cs,
		kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(cs);
	if (!cx)
		return src;
	CGContextDrawImage(cx, CGRectMake(0, 0, w, h), cg);
	unsigned char *px = CGBitmapContextGetData(cx);
	for (size_t i = 0; i < w * h; i++) {
		unsigned char *p = px + i * 4;
		if (p[3] == 255 && p[0] == 0 && p[1] == 0 && p[2] == 0)
			p[3] = 0;
	}
	CGImageRef out = CGBitmapContextCreateImage(cx);
	CGContextRelease(cx);
	UIImage *im = out ? [UIImage imageWithCGImage:out
						scale:1
					  orientation:UIImageOrientationUp] :
			    src;
	if (out)
		CGImageRelease(out);
	return im;
}

void ios_native_image(const char *key, const void *bytes, size_t n)
{
	if (!key || !bytes || !n)
		return;
	NSString *k = [NSString stringWithUTF8String:key];
	NSData *d = [NSData dataWithBytes:bytes length:n];
	if (!k)
		return;
	[k retain];
	[d retain];
	dispatch_async(dispatch_get_main_queue(), ^{
		if (!g_img)
			g_img = [[NSMutableDictionary alloc] init];
		UIImage *im = [UIImage imageWithData:d];
		if (im && [k hasPrefix:@"item:"])
			im = keyed(
				im); /* (r17f) the game's item pictures: opaque black is see-through, as its D3DX load keys it */
		if (im)
			g_img[k] = im;
		[k release];
		[d release];
	});
}

static UIImage *image_of(NSString *spec, CGFloat pt)
{
	if (spec.length == 0)
		return nil;
	if (!g_img)
		g_img = [[NSMutableDictionary alloc] init];
	if ([spec hasPrefix:@"sf:"])
		return [UIImage
			 systemImageNamed:[spec substringFromIndex:3]
			withConfiguration:
				[UIImageSymbolConfiguration
					configurationWithPointSize:pt * 0.5
							    weight:UIImageSymbolWeightSemibold]];
	if ([spec hasPrefix:@"img:"])
		return g_img[[spec substringFromIndex:4]];
	if ([spec hasPrefix:@"item:"]) /* (r17f) sent by Lua as bytes (N.item_image) */
		return g_img[spec];
	if ([spec hasPrefix:@"file:"]) /* an absolute path (Lua's xi.info.root and the addon's file) */
	{
		UIImage *im = g_img[spec];
		if (!im) {
			NSString *p = [spec substringFromIndex:5];
			im = [p hasPrefix:@"/"] ?
				     [UIImage imageWithContentsOfFile:p] :
				     nil;
			if (im)
				g_img[spec] = im;
		}
		return im;
	}
	return nil;
}

/* ---- kept pieces ---- */
@interface XINative : NSObject
@property (nonatomic, retain) NSString *ident;
@property (nonatomic, retain) UIView *view;
@property (nonatomic, assign) unsigned seen;
@end
@implementation XINative
- (void)dealloc
{
	[_ident release];
	[_view removeFromSuperview];
	[_view release];
	[super dealloc];
}
@end
static NSMutableDictionary *g_kept; /* id -> XINative (or a subclass) */

static void count_up(void)
{
	int n = 0;
	for (XINative *k in g_kept.allValues)
		n += !k.view.hidden;
	__atomic_store_n(&g_up, n, __ATOMIC_RELAXED);
}

/* ---- search (UISearchTextField) ---- */
@interface XISearch : XINative <UISearchTextFieldDelegate>
@property (nonatomic, assign) UISearchTextField *field;
@property (nonatomic, assign) BOOL silent;
@end
@implementation XISearch
- (void)edited:(UITextField *)f
{
	if (!self.silent)
		emit([NSString stringWithFormat:@"%@\ttext\t%@", self.ident,
						f.text ?: @""]);
}
- (BOOL)textFieldShouldReturn:(UITextField *)f
{
	emit([NSString
		stringWithFormat:@"%@\tsubmit\t%@", self.ident, f.text ?: @""]);
	[f resignFirstResponder];
	return NO;
}
- (void)textFieldDidBeginEditing:(UITextField *)f
{
	(void)f;
	emit([NSString stringWithFormat:@"%@\tfocus\t1", self.ident]);
}
- (void)textFieldDidEndEditing:(UITextField *)f
{
	(void)f;
	emit([NSString stringWithFormat:@"%@\tfocus\t0", self.ident]);
}
- (BOOL)textFieldShouldClear:(UITextField *)f
{
	(void)f;
	emit([NSString stringWithFormat:@"%@\ttext\t", self.ident]);
	return YES;
}
@end

static void do_search(UIView *root, NSArray *f)
{
	NSString *ident = field(f, 1);
	XISearch *s = g_kept[ident];
	if (![s isKindOfClass:[XISearch class]]) {
		s = [[[XISearch alloc] init] autorelease];
		s.ident = ident;
		UISearchTextField *t =
			[[[UISearchTextField alloc] init] autorelease];
		t.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
		t.keyboardAppearance = UIKeyboardAppearanceDark;
		t.returnKeyType = UIReturnKeySearch;
		t.autocorrectionType = UITextAutocorrectionTypeNo;
		t.autocapitalizationType = UITextAutocapitalizationTypeNone;
		t.font = [UIFont
			preferredFontForTextStyle:UIFontTextStyleSubheadline];
		t.adjustsFontForContentSizeCategory = YES;
		t.delegate = s;
		[t addTarget:s
				  action:@selector(edited:)
			forControlEvents:UIControlEventEditingChanged];
		s.field = t;
		s.view = t;
		[root addSubview:t];
		g_kept[ident] = s;
	}
	s.seen = g_frame;
	s.view.hidden = NO;
	s.view.frame =
		to_view(root, num(f, 2), num(f, 3), num(f, 4), num(f, 5));
	s.field.placeholder = field(f, 6);
	NSString *text = field(f, 7);
	if (!s.field.isFirstResponder && ![s.field.text isEqualToString:text]) {
		s.silent = YES;
		s.field.text = text;
		s.silent = NO;
	}
	if ([field(f, 8) isEqualToString:@"1"] && !s.field.isFirstResponder)
		[s.field becomeFirstResponder];
	[root bringSubviewToFront:s.view];
}

/* ---- menus (UIMenu) and alerts ---- */
static UIMenu *menu_of(NSString *ident, NSString *title, NSArray *items,
		       NSString *prefix)
{
	NSMutableArray *groups = [NSMutableArray array];
	NSMutableArray *cur = [NSMutableArray array];
	for (NSArray *it in items) {
		NSString *flags = field(it, 4);
		if ([flags containsString:@"-"] && cur.count) {
			[groups addObject:[UIMenu menuWithTitle:@""
							  image:nil
						     identifier:nil
							options:UIMenuOptionsDisplayInline
						       children:cur]];
			cur = [NSMutableArray array];
		}
		NSString *idx = field(it, 1);
		NSString *sym = field(it, 3);
		UIAction *a = [UIAction
			actionWithTitle:field(it, 2)
				  image:sym.length ?
						[UIImage systemImageNamed:sym] :
						nil
			     identifier:nil
				handler:^(UIAction *act) {
					(void)act;
					ios_haptic_tick();
					emit(prefix.length ?
						     [NSString
							     stringWithFormat:
								     @"%@\t%@\t%@",
								     ident,
								     prefix,
								     idx] :
						     [NSString
							     stringWithFormat:
								     @"%@\t%@",
								     ident,
								     idx]);
				}];
		if ([flags containsString:@"d"])
			a.attributes |= UIMenuElementAttributesDestructive;
		if ([flags containsString:@"x"])
			a.attributes |= UIMenuElementAttributesDisabled;
		if ([flags containsString:@"c"])
			a.state = UIMenuElementStateOn;
		if (field(it, 5)
			    .length) /* (r17f) why it is disabled, under its title */
			a.subtitle = field(it, 5);
		[cur addObject:a];
	}
	if (cur.count)
		[groups addObject:[UIMenu menuWithTitle:@""
						  image:nil
					     identifier:nil
						options:UIMenuOptionsDisplayInline
					       children:cur]];
	return [UIMenu menuWithTitle:title
			    children:groups.count == 1 ?
					     ((UIMenu *)groups[0]).children :
					     groups];
}

@interface XIMenuButton : UIButton
@property (nonatomic, retain) NSString *ident;
@end
@implementation XIMenuButton
- (void)dealloc
{
	[_ident release];
	[super dealloc];
}
- (void)contextMenuInteraction:(UIContextMenuInteraction *)i
	willEndForConfiguration:(UIContextMenuConfiguration *)c
		       animator:(id<UIContextMenuInteractionAnimating>)a
{
	[super contextMenuInteraction:i willEndForConfiguration:c animator:a];
	emit([NSString stringWithFormat:@"%@\tdismiss\t", self.ident]);
	XIMenuButton *me = [self retain];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
				     (int64_t)(0.5 * NSEC_PER_SEC)),
		       dispatch_get_main_queue(), ^{
			       [me removeFromSuperview];
			       [me release];
		       });
}
@end

static UIViewController *top_vc(UIView *root)
{
	UIViewController *vc = root.window.rootViewController;
	while (vc.presentedViewController)
		vc = vc.presentedViewController;
	return vc;
}

static void do_menu(UIView *root, NSArray *f, NSArray *items)
{
	NSString *ident = field(f, 1);
	CGRect r = to_view(root, num(f, 2), num(f, 3), num(f, 4), num(f, 5));
	NSString *title = field(f, 6);
	if (@available(iOS 17.4, *)) {
		/* a button over the element held, its menu shown as if it were tapped: iOS places and animates it */
		XIMenuButton *b =
			[XIMenuButton buttonWithType:UIButtonTypeSystem];
		b.ident = ident;
		b.frame = r;
		b.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
		b.menu = menu_of(ident, title, items, @"pick");
		b.showsMenuAsPrimaryAction = YES;
		[root addSubview:b];
		[b performPrimaryAction];
		return;
	}
	/* before 17.4: an action sheet (a popover from the element on the larger screen) */
	UIAlertController *ac = [UIAlertController
		alertControllerWithTitle:title.length ? title : nil
				 message:nil
			  preferredStyle:UIAlertControllerStyleActionSheet];
	ac.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	for (NSArray *it in items) {
		NSString *idx = field(it, 1), *flags = field(it, 4);
		UIAlertAction *a = [UIAlertAction
			actionWithTitle:field(it, 2)
				  style:[flags containsString:@"d"] ?
						UIAlertActionStyleDestructive :
						UIAlertActionStyleDefault
				handler:^(UIAlertAction *x) {
					(void)x;
					emit([NSString
						stringWithFormat:@"%@\tpick\t%@",
								 ident, idx]);
				}];
		a.enabled = ![flags containsString:@"x"];
		[ac addAction:a];
	}
	[ac addAction:[UIAlertAction
			      actionWithTitle:@"Cancel"
					style:UIAlertActionStyleCancel
				      handler:^(UIAlertAction *x) {
					      (void)x;
					      emit([NSString
						      stringWithFormat:
							      @"%@\tdismiss\t",
							      ident]);
				      }]];
	ac.popoverPresentationController.sourceView = root;
	ac.popoverPresentationController.sourceRect = r;
	[top_vc(root)
		presentViewController:ac
			     animated:!UIAccessibilityIsReduceMotionEnabled()
			   completion:nil];
}

static void do_alert(UIView *root, NSArray *f, NSArray *acts)
{
	NSString *ident = field(f, 1);
	BOOL sheet = [field(f, 2) isEqualToString:@"sheet"];
	UIAlertController *ac = [UIAlertController
		alertControllerWithTitle:field(f, 3)
				 message:field(f, 4).length ? field(f, 4) : nil
			  preferredStyle:
				  sheet ? UIAlertControllerStyleActionSheet :
					  UIAlertControllerStyleAlert];
	ac.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	for (NSArray *a in acts) {
		NSString *idx = field(a, 1), *kind = field(a, 3);
		UIAlertActionStyle st = [kind isEqualToString:@"cancel"] ?
						UIAlertActionStyleCancel :
					[kind isEqualToString:@"destructive"] ?
						UIAlertActionStyleDestructive :
						UIAlertActionStyleDefault;
		[ac addAction:[UIAlertAction
				      actionWithTitle:field(a, 2)
						style:st
					      handler:^(UIAlertAction *x) {
						      (void)x;
						      emit([NSString
							      stringWithFormat:
								      @"%@\tpick\t%@",
								      ident,
								      idx]);
					      }]];
	}
	if (sheet) {
		ac.popoverPresentationController.sourceView = root;
		ac.popoverPresentationController.sourceRect =
			CGRectMake(CGRectGetMidX(root.bounds),
				   CGRectGetMaxY(root.bounds) - 40, 1, 1);
	}
	[top_vc(root)
		presentViewController:ac
			     animated:!UIAccessibilityIsReduceMotionEnabled()
			   completion:nil];
}

/* (r17f, economy hand-off 5) number\tid\ttitle\tmessage\tvalue: an alert with a number-pad field (the bid / asking
 * price). OK answers "id\tnumber\t<digits>" (only digits pass), Cancel "id\tcancel". Nothing reaches the game from here:
 * Lua takes the answer and the game's own windows do the rest. */
static void do_number(UIView *root, NSArray *f)
{
	NSString *ident = field(f, 1);
	NSString *value = field(f, 4);
	UIAlertController *ac = [UIAlertController
		alertControllerWithTitle:field(f, 2).length ? field(f, 2) : nil
				 message:field(f, 3).length ? field(f, 3) : nil
			  preferredStyle:UIAlertControllerStyleAlert];
	ac.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	[ac addTextFieldWithConfigurationHandler:^(UITextField *t) {
		t.keyboardType = UIKeyboardTypeNumberPad;
		t.text = value;
		t.clearButtonMode = UITextFieldViewModeWhileEditing;
	}];
	__block UIAlertController *weak =
		ac; /* (MRC: __block does not retain, so no cycle) */
	[ac addAction:[UIAlertAction
			      actionWithTitle:@"Cancel"
					style:UIAlertActionStyleCancel
				      handler:^(UIAlertAction *x) {
					      (void)x;
					      emit([NSString
						      stringWithFormat:
							      @"%@\tcancel",
							      ident]);
				      }]];
	[ac addAction:[UIAlertAction
			      actionWithTitle:@"OK"
					style:UIAlertActionStyleDefault
				      handler:^(UIAlertAction *x) {
					      (void)x;
					      NSString* txt = weak.textFields.firstObject.text ?: @"";
					      NSString *digits = [[txt
						      componentsSeparatedByCharactersInSet:
							      NSCharacterSet
								      .decimalDigitCharacterSet
								      .invertedSet]
						      componentsJoinedByString:
							      @""];
					      if (digits.length > 12)
						      digits = [digits
							      substringToIndex:
								      12];
					      emit([NSString
						      stringWithFormat:
							      @"%@\tnumber\t%@",
							      ident, digits]);
				      }]];
	[top_vc(root)
		presentViewController:ac
			     animated:!UIAccessibilityIsReduceMotionEnabled()
			   completion:nil];
}

/* ---- collection views: grids (paging sections, as the emoji keyboard) and lists ---- */
@interface XIRow : NSObject
@property (nonatomic, retain) NSString *key, *title, *subtitle, *trailing,
	*image, *flags;
@property (nonatomic, retain) NSMutableArray *menu; /* of field arrays */
@end
@implementation XIRow
- (void)dealloc
{
	[_key release], [_title release], [_subtitle release],
		[_trailing release], [_image release], [_flags release],
		[_menu release];
	[super dealloc];
}
@end

@interface XIList : XINative <UICollectionViewDelegate>
@property (nonatomic, assign) UICollectionView *cv;
@property (nonatomic, retain) UICollectionViewDiffableDataSource *ds;
@property (nonatomic, retain) NSMutableDictionary *rows; /* key -> XIRow */
@property (nonatomic, retain)
	NSMutableArray *sections; /* of { key, title, keys } */
@property (nonatomic, retain) NSString *ver;
@property (nonatomic, retain) NSString *layoutKind;
@property (nonatomic, assign) CGFloat cell;
@property (nonatomic, assign) BOOL reorder;
@end
@implementation XIList
- (void)dealloc
{
	[_ds release], [_rows release], [_sections release], [_ver release],
		[_layoutKind release];
	[super dealloc];
}
- (void)collectionView:(UICollectionView *)cv
	didSelectItemAtIndexPath:(NSIndexPath *)ip
{
	NSString *key = [self.ds itemIdentifierForIndexPath:ip];
	[cv deselectItemAtIndexPath:ip animated:YES];
	if (key)
		emit([NSString
			stringWithFormat:@"%@\tselect\t%@", self.ident, key]);
}
- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv
	contextMenuConfigurationForItemsAtIndexPaths:
		(NSArray<NSIndexPath *> *)ips
					       point:(CGPoint)p
{
	(void)cv, (void)p;
	if (ips.count != 1)
		return nil;
	NSString *key = [self.ds itemIdentifierForIndexPath:ips[0]];
	XIRow *row = self.rows[key];
	emit([NSString
		stringWithFormat:@"%@\thold\t%@", self.ident, key ?: @""]);
	if (!row.menu.count)
		return nil;
	NSString *ident =
		[NSString stringWithFormat:@"%@\tmenu\t%@", self.ident, key];
	return [UIContextMenuConfiguration
		configurationWithIdentifier:nil
			    previewProvider:nil
			     actionProvider:^UIMenu *(
				     NSArray<UIMenuElement *> *s) {
				     (void)s;
				     return menu_of(ident, row.title ?: @"",
						    row.menu, @"");
			     }];
}
@end

/* (r17f) a compact row: [tick] picture name .. badges count; a hairline under all but a group's last */
@interface XIRowCell : UICollectionViewCell
@property (nonatomic, assign) UIImageView *tick, *pic;
@property (nonatomic, assign) UILabel *name, *count;
@property (nonatomic, assign) UIStackView *badges;
@property (nonatomic, assign) UIView *line;
@end
@implementation XIRowCell
- (instancetype)initWithFrame:(CGRect)f
{
	self = [super initWithFrame:f];
	if (!self)
		return nil;
	UIView *sel = [[[UIView alloc] init] autorelease];
	sel.backgroundColor = UIColor.systemFillColor;
	self.selectedBackgroundView = sel;
	self.tick = [[[UIImageView alloc] init] autorelease];
	self.tick.contentMode = UIViewContentModeScaleAspectFit;
	self.pic = [[[UIImageView alloc] init] autorelease];
	self.pic.contentMode = UIViewContentModeScaleAspectFit;
	self.pic.layer.cornerRadius = 5;
	self.pic.layer.magnificationFilter =
		kCAFilterNearest; /* the game's 32 px pictures: crisp, not smeared */
	self.pic.clipsToBounds = YES;
	self.name = [[[UILabel alloc] init] autorelease];
	self.name.lineBreakMode = NSLineBreakByTruncatingTail;
	self.name.textColor = UIColor.labelColor;
	self.count = [[[UILabel alloc] init] autorelease];
	self.count.font = [UIFont
		monospacedDigitSystemFontOfSize:14
					 weight:UIFontWeightRegular];
	self.count.textColor = UIColor.secondaryLabelColor;
	self.count.textAlignment = NSTextAlignmentRight;
	self.badges = [[[UIStackView alloc] init] autorelease];
	self.badges.axis = UILayoutConstraintAxisHorizontal;
	self.badges.spacing = 4;
	self.line = [[[UIView alloc] init] autorelease];
	self.line.backgroundColor = UIColor.separatorColor;
	for (UIView *v in @[
		     self.tick, self.pic, self.name, self.count, self.badges,
		     self.line
	     ])
		[self.contentView addSubview:v];
	return self;
}
- (void)layoutSubviews
{
	[super layoutSubviews];
	CGSize b = self.contentView.bounds.size;
	CGFloat h = b.height, x = 10;
	if (!self.tick.hidden) {
		self.tick.frame = CGRectMake(x, (h - 22) * 0.5, 22, 22);
		x += 28;
	}
	CGFloat isz = h >= 38 ? 26 : 24;
	self.pic.frame = CGRectMake(x, (h - isz) * 0.5, isz, isz);
	x += self.pic.hidden ?
		     6 :
		     isz + 10; /* (a row with no picture: its name at the inset, no empty column) */
	CGFloat rx = b.width - 12;
	CGSize cs = [self.count sizeThatFits:CGSizeMake(80, h)];
	self.count.frame = CGRectMake(rx - cs.width, 0, cs.width, h);
	if (cs.width > 0)
		rx -= cs.width + 8;
	CGSize bs = [self.badges
		systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
	self.badges.frame =
		CGRectMake(rx - bs.width, (h - 16) * 0.5, bs.width, 16);
	if (bs.width > 0)
		rx -= bs.width + 6;
	self.name.frame = CGRectMake(x, 0, MAX(0, rx - x), h);
	self.line.frame = CGRectMake(x, h - 1.0 / UIScreen.mainScreen.scale,
				     b.width - x,
				     1.0 / UIScreen.mainScreen.scale);
}
@end

static UIColor *badge_colour(NSString *b)
{
	if ([b isEqualToString:@"E"])
		return UIColor.systemBlueColor;
	if ([b isEqualToString:@"Rare"])
		return UIColor.systemYellowColor;
	if ([b isEqualToString:@"Ex"])
		return UIColor.systemRedColor;
	if ([b isEqualToString:@"Aug"])
		return UIColor.systemCyanColor;
	return UIColor.systemGrayColor;
}

static UIView *badge_view(NSString *b)
{
	UILabel *l = [[[UILabel alloc] init] autorelease];
	l.text = b;
	l.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
	UIColor *c = badge_colour(b);
	l.textColor = c;
	l.textAlignment = NSTextAlignmentCenter;
	l.backgroundColor = [c colorWithAlphaComponent:0.2];
	l.layer.cornerRadius = 4;
	l.layer.masksToBounds = YES;
	CGSize s = [l sizeThatFits:CGSizeMake(80, 16)];
	[l.widthAnchor constraintEqualToConstant:ceil(s.width) + 8].active =
		YES;
	[l.heightAnchor constraintEqualToConstant:16].active = YES;
	l.isAccessibilityElement = YES;
	l.accessibilityLabel = [b isEqualToString:@"E"]	  ? @"Equipped" :
			       [b isEqualToString:@"Ex"]  ? @"Exclusive" :
			       [b isEqualToString:@"Aug"] ? @"Augmented" :
							    b;
	return l;
}

/* (r17f) a group's rounded background behind its rows (the inset grouped look, sized as N.layout's) */
@interface XIGroupBG : UICollectionReusableView
@end
@implementation XIGroupBG
- (instancetype)initWithFrame:(CGRect)f
{
	self = [super initWithFrame:f];
	if (self) {
		self.backgroundColor =
			UIColor.secondarySystemGroupedBackgroundColor;
		self.layer.cornerRadius = 10;
		self.layer.cornerCurve = kCACornerCurveContinuous;
	}
	return self;
}
@end

static void fill_row(XIList *L, XIRowCell *cell, XIRow *row, BOOL last)
{
	(void)L;
	BOOL compact = cell.bounds.size.height < 38;
	cell.name.font = [UIFont systemFontOfSize:compact ? 14 : 15];
	cell.name.text = row.title;
	BOOL dim = [row.flags containsString:@"d"];
	cell.name.textColor = dim ? UIColor.secondaryLabelColor :
				    UIColor.labelColor;
	cell.count.text = row.trailing;
	cell.pic.image = image_of(row.image, 26);
	cell.pic.hidden = cell.pic.image == nil;
	BOOL selecting = [row.flags containsString:@"s"],
	     on = [row.flags containsString:@"c"];
	cell.tick.hidden = !selecting;
	if (selecting) {
		cell.tick.image = [UIImage
			systemImageNamed:on ? @"checkmark.circle.fill" :
					      @"circle"];
		cell.tick.tintColor = on ? UIColor.systemBlueColor :
					   UIColor.tertiaryLabelColor;
	}
	for (UIView *v in cell.badges.arrangedSubviews)
		[v removeFromSuperview];
	for (NSString *b in [row.subtitle componentsSeparatedByString:@","])
		if (b.length)
			[cell.badges addArrangedSubview:badge_view(b)];
	cell.line.hidden = last;
	NSMutableArray *parts =
		[NSMutableArray arrayWithObject:row.title ?: @""];
	if (row.trailing.length)
		[parts addObject:row.trailing];
	if (row.subtitle.length)
		[parts addObject:row.subtitle];
	cell.accessibilityLabel = [parts componentsJoinedByString:@", "];
	cell.isAccessibilityElement = YES;
	cell.accessibilityTraits = UIAccessibilityTraitButton |
				   (on ? UIAccessibilityTraitSelected : 0);
	[cell setNeedsLayout];
}

static void fill_cell(XIList *L, UICollectionViewCell *cell, XIRow *row)
{
	BOOL grid = [L.layoutKind isEqualToString:@"grid"] ||
		    [L.layoutKind isEqualToString:@"page"];
	BOOL dim = [row.flags containsString:@"d"];
	if (grid) {
		/* an icon, round; the recast or the cost over it (trailing), the name for VoiceOver */
		UIImageView *iv =
			(UIImageView *)[cell.contentView viewWithTag:1];
		UILabel *lab = (UILabel *)[cell.contentView viewWithTag:2];
		if (!iv) {
			iv = [[[UIImageView alloc] init] autorelease];
			iv.tag = 1;
			iv.contentMode = UIViewContentModeScaleAspectFill;
			iv.clipsToBounds = YES;
			iv.tintColor = UIColor.labelColor;
			[cell.contentView addSubview:iv];
			lab = [[[UILabel alloc] init] autorelease];
			lab.tag = 2;
			lab.textAlignment = NSTextAlignmentCenter;
			lab.font = [UIFont
				monospacedDigitSystemFontOfSize:12
							 weight:UIFontWeightBold];
			lab.textColor = UIColor.whiteColor;
			[cell.contentView addSubview:lab];
		}
		CGFloat s =
			MIN(cell.bounds.size.width, cell.bounds.size.height) *
			0.78;
		iv.frame = CGRectMake((cell.bounds.size.width - s) * 0.5,
				      (cell.bounds.size.height - s) * 0.5, s,
				      s);
		iv.layer.cornerRadius = s * 0.5;
		iv.image = image_of(row.image, s);
		iv.backgroundColor = iv.image ? UIColor.clearColor :
						[UIColor colorWithWhite:0.25
								  alpha:1];
		iv.alpha = dim ? 0.45 : 1;
		lab.frame = iv.frame;
		lab.text = row.trailing;
		cell.accessibilityLabel = row.title;
		cell.isAccessibilityElement = YES;
		return;
	}
	UIListContentConfiguration *c =
		[UIListContentConfiguration subtitleCellConfiguration];
	c.text = row.title;
	c.secondaryText = row.subtitle.length ? row.subtitle : nil;
	c.textProperties.color = dim ? UIColor.secondaryLabelColor :
				       UIColor.labelColor;
	c.secondaryTextProperties.color = UIColor.secondaryLabelColor;
	UIImage *im = image_of(row.image, 28);
	if (im) {
		c.image = im;
		c.imageProperties.maximumSize = CGSizeMake(28, 28);
		c.imageProperties.reservedLayoutSize = CGSizeMake(28, 28);
		c.imageProperties.cornerRadius =
			[row.flags containsString:@"o"] ? 14 : 6;
	}
	((UICollectionViewListCell *)cell).contentConfiguration = c;
	NSMutableArray *acc = [NSMutableArray array];
	if (row.trailing.length)
		[acc addObject:[[[UICellAccessoryLabel alloc]
				       initWithText:row.trailing] autorelease]];
	if ([row.flags containsString:@"c"])
		[acc addObject:[[[UICellAccessoryCheckmark alloc] init]
				       autorelease]];
	if (L.reorder)
		[acc addObject:[[[UICellAccessoryReorder alloc] init]
				       autorelease]];
	((UICollectionViewListCell *)cell).accessories = acc;
}

static UICollectionViewLayout *layout_for(XIList *L)
{
	if ([L.layoutKind isEqualToString:@"list"] ||
	    [L.layoutKind isEqualToString:@"inset"]) {
		UICollectionLayoutListConfiguration *lc = [[[UICollectionLayoutListConfiguration
			alloc]
			initWithAppearance:
				[L.layoutKind isEqualToString:@"inset"] ?
					UICollectionLayoutListAppearanceInsetGrouped :
					UICollectionLayoutListAppearancePlain]
			autorelease];
		lc.backgroundColor = UIColor.clearColor;
		lc.headerMode = UICollectionLayoutListHeaderModeSupplementary;
		return [UICollectionViewCompositionalLayout
			layoutWithListConfiguration:lc];
	}
	if ([L.layoutKind isEqualToString:@"rows"]) {
		/* (r17f) N.layout's 'rows': inset 8, rows of the given height, a 22 pt header when a section has a title, 8 between */
		CGFloat rh = L.cell > 0 ? L.cell : 38;
		__block XIList *LL =
			L; /* (MRC: a __block pointer is not retained by the block: no cycle list -> layout -> list) */
		UICollectionViewCompositionalLayout *lay = [[[UICollectionViewCompositionalLayout
			alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger
											    si,
										    id<NSCollectionLayoutEnvironment>
											    env) {
			(void)env;
			NSCollectionLayoutItem *item = [NSCollectionLayoutItem
				itemWithLayoutSize:
					[NSCollectionLayoutSize
						sizeWithWidthDimension:
							[NSCollectionLayoutDimension
								fractionalWidthDimension:
									1]
						       heightDimension:
							       [NSCollectionLayoutDimension
								       absoluteDimension:
									       rh]]];
			NSCollectionLayoutGroup *g = [NSCollectionLayoutGroup
				horizontalGroupWithLayoutSize:
					[NSCollectionLayoutSize
						sizeWithWidthDimension:
							[NSCollectionLayoutDimension
								fractionalWidthDimension:
									1]
						       heightDimension:
							       [NSCollectionLayoutDimension
								       absoluteDimension:
									       rh]]
						     subitems:@[item]];
			NSCollectionLayoutSection *sec =
				[NSCollectionLayoutSection sectionWithGroup:g];
			BOOL titled = si < (NSInteger)LL.sections.count &&
				      [LL.sections[si][@"title"] length] > 0;
			sec.contentInsets =
				NSDirectionalEdgeInsetsMake(0, 8, 8, 8);
			NSCollectionLayoutDecorationItem *bg =
				[NSCollectionLayoutDecorationItem
					backgroundDecorationItemWithElementKind:
						@"xi.group"];
			bg.contentInsets = NSDirectionalEdgeInsetsMake(
				titled ? 22 : 0, 8, 8, 8);
			sec.decorationItems = @[bg];
			if (titled) {
				NSCollectionLayoutBoundarySupplementaryItem *head = [NSCollectionLayoutBoundarySupplementaryItem
					boundarySupplementaryItemWithLayoutSize:
						[NSCollectionLayoutSize
							sizeWithWidthDimension:
								[NSCollectionLayoutDimension
									fractionalWidthDimension:
										1]
							       heightDimension:
								       [NSCollectionLayoutDimension
									       absoluteDimension:
										       22]]
								    elementKind:UICollectionElementKindSectionHeader
								      alignment:
									      NSRectAlignmentTop];
				sec.boundarySupplementaryItems = @[head];
			}
			return sec;
		}] autorelease];
		[lay registerClass:[XIGroupBG class]
			forDecorationViewOfKind:@"xi.group"];
		return lay;
	}
	CGFloat p = L.cell > 0 ? L.cell : 46;
	BOOL page = [L.layoutKind isEqualToString:@"page"];
	UICollectionViewCompositionalLayoutConfiguration *cfg =
		[[[UICollectionViewCompositionalLayoutConfiguration alloc] init]
			autorelease];
	if (page)
		cfg.scrollDirection =
			UICollectionViewScrollDirectionHorizontal; /* the emoji keyboard: sections side by side */
	return [[[UICollectionViewCompositionalLayout alloc]
		initWithSectionProvider:^NSCollectionLayoutSection *(
			NSInteger si, id<NSCollectionLayoutEnvironment> env) {
			(void)si;
			CGSize box = env.container.effectiveContentSize;
			NSCollectionLayoutItem *item = [NSCollectionLayoutItem
				itemWithLayoutSize:
					[NSCollectionLayoutSize
						sizeWithWidthDimension:
							[NSCollectionLayoutDimension
								absoluteDimension:
									p]
						       heightDimension:
							       [NSCollectionLayoutDimension
								       absoluteDimension:
									       p]]];
			NSCollectionLayoutSection *sec;
			if (page) {
				/* a column of rows that fits the height, the columns running across */
				NSInteger rows = MAX(
					1, (NSInteger)((box.height - 22) / p));
				NSCollectionLayoutGroup *col = [NSCollectionLayoutGroup
					verticalGroupWithLayoutSize:
						[NSCollectionLayoutSize
							sizeWithWidthDimension:
								[NSCollectionLayoutDimension
									absoluteDimension:
										p]
							       heightDimension:
								       [NSCollectionLayoutDimension
									       absoluteDimension:
										       p *
										       rows]]
						   repeatingSubitem:item
							      count:rows];
				sec = [NSCollectionLayoutSection
					sectionWithGroup:col];
			} else {
				/* (r17f) N.layout's 'grid': whole columns centred, each section under the one before, its header a line of
             * its own across them (paging sections side by side printed long headers over the next section's) */
				NSInteger cols =
					MAX(1, (NSInteger)(box.width / p));
				CGFloat lead =
					floor((box.width - cols * p) * 0.5);
				NSCollectionLayoutGroup *row = [NSCollectionLayoutGroup
					horizontalGroupWithLayoutSize:
						[NSCollectionLayoutSize
							sizeWithWidthDimension:
								[NSCollectionLayoutDimension
									absoluteDimension:
										cols *
										p]
							       heightDimension:
								       [NSCollectionLayoutDimension
									       absoluteDimension:
										       p]]
						     repeatingSubitem:item
								count:cols];
				sec = [NSCollectionLayoutSection
					sectionWithGroup:row];
				sec.contentInsets = NSDirectionalEdgeInsetsMake(
					0, lead, 8,
					MAX(0, box.width - lead - cols * p));
				sec.supplementaryContentInsetsReference =
					UIContentInsetsReferenceNone;
			}
			NSCollectionLayoutBoundarySupplementaryItem *head = [NSCollectionLayoutBoundarySupplementaryItem
				boundarySupplementaryItemWithLayoutSize:
					[NSCollectionLayoutSize
						sizeWithWidthDimension:
							[NSCollectionLayoutDimension
								fractionalWidthDimension:
									page ? 0.0001 :
									       1]
						       heightDimension:
							       [NSCollectionLayoutDimension
								       absoluteDimension:
									       22]]
							    elementKind:UICollectionElementKindSectionHeader
							      alignment:
								      page ? NSRectAlignmentTopLeading :
									     NSRectAlignmentTop];
			if (page) {
				head.extendsBoundary = NO;
				head.pinToVisibleBounds = YES;
				sec.contentInsets = NSDirectionalEdgeInsetsMake(
					22, 0, 0, 12);
			}
			sec.boundarySupplementaryItems = @[head];
			return sec;
		}
			  configuration:cfg] autorelease];
}

static void build_list(UIView *root, XIList *L)
{
	UICollectionView *cv = [[[UICollectionView alloc]
		       initWithFrame:CGRectZero
		collectionViewLayout:layout_for(L)] autorelease];
	cv.backgroundColor = UIColor.clearColor;
	cv.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	cv.delegate = L;
	cv.alwaysBounceVertical = ![L.layoutKind isEqualToString:@"page"];
	cv.showsHorizontalScrollIndicator = NO;
	BOOL grid = [L.layoutKind isEqualToString:@"grid"] ||
		    [L.layoutKind isEqualToString:@"page"];
	BOOL rows = [L.layoutKind isEqualToString:@"rows"];
	UICollectionViewCellRegistration *reg = [UICollectionViewCellRegistration
		registrationWithCellClass:rows ? [XIRowCell class] :
					  grid ? [UICollectionViewCell class] :
						 [UICollectionViewListCell
							 class]
		     configurationHandler:^(UICollectionViewCell *cell,
					    NSIndexPath *ip, NSString *key) {
			     if (rows) {
				     NSInteger n = [L.cv
					     numberOfItemsInSection:ip.section];
				     fill_row(L, (XIRowCell *)cell, L.rows[key],
					      ip.item == n - 1);
			     } else
				     fill_cell(L, cell, L.rows[key]);
		     }];
	if (rows)
		cv.contentInset = UIEdgeInsetsMake(0, 0, 6, 0);
	UICollectionViewSupplementaryRegistration *hreg = [UICollectionViewSupplementaryRegistration
		registrationWithSupplementaryClass:[UICollectionViewListCell
							   class]
				       elementKind:UICollectionElementKindSectionHeader
			      configurationHandler:^(
				      UICollectionReusableView *v,
				      NSString *kind, NSIndexPath *ip) {
				      (void)kind;
				      UIListContentConfiguration *c =
					      [UIListContentConfiguration
						      groupedHeaderConfiguration];
				      c.text =
					      ip.section < (NSInteger)L.sections
								      .count ?
						      L.sections[ip.section]
								[@"title"] :
						      @"";
				      c.textProperties.font = [UIFont
					      preferredFontForTextStyle:
						      UIFontTextStyleCaption1];
				      if ([L.layoutKind
						  isEqualToString:@"grid"] ||
					  [L.layoutKind
						  isEqualToString:@"rows"]) {
					      /* (r17f) the header's text where N.layout puts it: in line with the first column / the group's text */
					      CGFloat w = L.cv.bounds.size.width,
						      p = L.cell > 0 ? L.cell :
								       46;
					      NSInteger cols = MAX(
						      1, (NSInteger)(w / p));
					      CGFloat lead =
						      [L.layoutKind
							      isEqualToString:
								      @"grid"] ?
							      floor((w -
								     cols * p) *
								    0.5) +
								      4 :
							      16;
					      c.directionalLayoutMargins =
						      NSDirectionalEdgeInsetsMake(
							      4, lead, 2, 8);
					      c.textProperties.numberOfLines =
						      1;
				      }
				      ((UICollectionViewListCell *)v)
					      .contentConfiguration = c;
			      }];
	UICollectionViewDiffableDataSource *ds = [[[UICollectionViewDiffableDataSource
		alloc]
		initWithCollectionView:cv
			  cellProvider:^UICollectionViewCell *(
				  UICollectionView *c, NSIndexPath *ip,
				  id key) {
				  return [c
					  dequeueConfiguredReusableCellWithRegistration:
						  reg
									   forIndexPath:ip
										   item:key];
			  }] autorelease];
	ds.supplementaryViewProvider = ^UICollectionReusableView *(
		UICollectionView *c, NSString *kind, NSIndexPath *ip) {
		return [c
			dequeueConfiguredReusableSupplementaryViewWithRegistration:
				hreg
								      forIndexPath:
									      ip];
	};
	/* native reorder: a drag (grids) or the reorder grip (lists) inside a section; the new order told to Lua */
	ds.reorderingHandlers.canReorderItemHandler = ^BOOL(id key) {
		(void)key;
		return L.reorder;
	};
	ds.reorderingHandlers.didReorderHandler = ^(
		NSDiffableDataSourceTransaction *t) {
		for (NSString *sk in t.finalSnapshot.sectionIdentifiers)
			emit([NSString
				stringWithFormat:
					@"%@\torder\t%@\t%@", L.ident, sk,
					[[t.finalSnapshot
						itemIdentifiersInSectionWithIdentifier:
							sk]
						componentsJoinedByString:@","]]);
	};
	L.ds = ds;
	L.cv = cv;
	L.view = cv;
	[root addSubview:cv];
}

static void do_list(UIView *root, NSArray *f, NSArray *lines)
{
	NSString *ident = field(f, 1);
	XIList *L = g_kept[ident];
	NSString *kind = field(f, 6);
	if (![L isKindOfClass:[XIList class]] ||
	    ![L.layoutKind isEqualToString:kind]) {
		L = [[[XIList alloc] init] autorelease];
		L.ident = ident;
		L.layoutKind = kind;
		L.cell = num(f, 7);
		L.rows = [NSMutableDictionary dictionary];
		L.sections = [NSMutableArray array];
		build_list(root, L);
		g_kept[ident] = L;
	}
	L.seen = g_frame;
	L.view.hidden = NO;
	L.view.frame =
		to_view(root, num(f, 2), num(f, 3), num(f, 4), num(f, 5));
	BOOL reorder = [field(f, 8) isEqualToString:@"1"];
	if (reorder != L.reorder) {
		L.reorder = reorder;
		[L.cv reconfigureItemsAtIndexPaths:
				L.cv.indexPathsForVisibleItems];
	}
	NSString *ver = field(f, 9);
	if (lines.count && ![ver isEqualToString:L.ver]) {
		L.ver = ver;
		[L.rows removeAllObjects];
		[L.sections removeAllObjects];
		NSMutableArray *keys = nil;
		for (NSArray *l in lines) {
			NSString *t = field(l, 0);
			if ([t isEqualToString:@"s"]) {
				keys = [NSMutableArray array];
				[L.sections addObject:@{
					@"key": field(l, 1),
					@"title": field(l, 2),
					@"keys": keys
				}];
			} else if ([t isEqualToString:@"r"] && keys) {
				XIRow *r = [[[XIRow alloc] init] autorelease];
				r.key = field(l, 1), r.title = field(l, 2),
				r.subtitle = field(l, 3),
				r.trailing = field(l, 4);
				r.image = field(l, 5), r.flags = field(l, 6);
				r.menu = [NSMutableArray array];
				if (!L.rows[r.key])
					[keys addObject:r.key];
				L.rows[r.key] = r;
			} else if ([t isEqualToString:@"m"])
				[((XIRow *)L.rows[field(l, 1)]).menu
					addObject:
						[l subarrayWithRange:
								NSMakeRange(
									1,
									l.count -
										1)]];
		}
		NSDiffableDataSourceSnapshot *snap =
			[[[NSDiffableDataSourceSnapshot alloc] init]
				autorelease];
		for (NSDictionary *s in L.sections) {
			[snap appendSectionsWithIdentifiers:@[s[@"key"]]];
			[snap appendItemsWithIdentifiers:s[@"keys"]
				intoSectionWithIdentifier:s[@"key"]];
		}
		[snap reconfigureItemsWithIdentifiers:snap.itemIdentifiers];
		[L.ds applySnapshot:snap
			animatingDifferences:
				!UIAccessibilityIsReduceMotionEnabled()];
	}
}

static void do_live(NSArray *f)
{
	XIList *L = g_kept[field(f, 1)];
	if (![L isKindOfClass:[XIList class]])
		return;
	XIRow *r = L.rows[field(f, 2)];
	if (!r || ([r.trailing isEqualToString:field(f, 3)] &&
		   [r.flags isEqualToString:field(f, 4)]))
		return;
	r.trailing = field(f, 3), r.flags = field(f, 4);
	NSIndexPath *ip = [L.ds indexPathForItemIdentifier:r.key];
	if (ip && [L.cv.indexPathsForVisibleItems containsObject:ip]) {
		UICollectionViewCell *cell = [L.cv cellForItemAtIndexPath:ip];
		if ([cell isKindOfClass:[XIRowCell class]])
			fill_row(
				L, (XIRowCell *)cell, r,
				ip.item ==
					[L.cv numberOfItemsInSection:ip.section] -
						1);
		else if (cell)
			fill_cell(L, cell, r);
	}
}

/* ---- panel chrome: iOS's material around a clear hole the drawn page shows through ---- */
@interface XIChrome : UIView
@property (nonatomic, assign) CGRect
	hole; /* in its own coordinates: touches there go to the game view */
@end
@implementation XIChrome
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e
{
	if (CGRectContainsPoint(self.hole, p))
		return nil;
	return [super hitTest:p withEvent:e];
}
@end

@interface XIPanel : XINative
@property (nonatomic, assign) XIChrome *chrome;
@property (nonatomic, assign) UIVisualEffectView *glass;
@property (nonatomic, assign) UILabel *title;
@property (nonatomic, assign) UIStackView *buttons;
@property (nonatomic, retain) NSString *buttonSpec;
@property (nonatomic, assign) CAShapeLayer *mask;
@end
@implementation XIPanel
- (void)dealloc
{
	[_buttonSpec release];
	[super dealloc];
}
- (void)pan:(UIPanGestureRecognizer *)g
{
	CGPoint t = [g translationInView:g.view];
	if (g.state == UIGestureRecognizerStateEnded ||
	    g.state == UIGestureRecognizerStateCancelled) {
		CGPoint v = [g velocityInView:g.view];
		emit([NSString
			stringWithFormat:@"%@\tdrop\t%.1f\t%.1f\t%.1f\t%.1f",
					 self.ident, t.x, t.y, v.x, v.y]);
	} else
		emit([NSString stringWithFormat:@"%@\tdrag\t%.1f\t%.1f",
						self.ident, t.x, t.y]);
}
- (void)tapped:(UIButton *)b
{
	ios_haptic_tick();
	emit([NSString stringWithFormat:@"%@\tbutton\t%@", self.ident,
					b.accessibilityIdentifier ?: @""]);
}
@end

static void do_panel(UIView *root, NSArray *f)
{
	NSString *ident = field(f, 1);
	XIPanel *P = g_kept[ident];
	if (![P isKindOfClass:[XIPanel class]]) {
		P = [[[XIPanel alloc] init] autorelease];
		P.ident = ident;
		XIChrome *c = [[[XIChrome alloc] init] autorelease];
		c.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
		c.layer.cornerRadius = 22;
		c.layer.cornerCurve = kCACornerCurveContinuous;
		c.layer.shadowColor = UIColor.blackColor.CGColor;
		c.layer.shadowOpacity = 0.35f;
		c.layer.shadowRadius = 18;
		UIVisualEffectView *g = [[[UIVisualEffectView alloc]
			initWithEffect:
				[UIBlurEffect
					effectWithStyle:
						UIAccessibilityIsReduceTransparencyEnabled() ?
							UIBlurEffectStyleSystemThickMaterialDark :
							UIBlurEffectStyleSystemMaterialDark]]
			autorelease];
		g.layer.cornerRadius = 22;
		g.layer.cornerCurve = kCACornerCurveContinuous;
		g.clipsToBounds = YES;
		CAShapeLayer *m = [CAShapeLayer layer];
		m.fillRule = kCAFillRuleEvenOdd;
		g.layer.mask = m;
		[c addSubview:g];
		UILabel *t = [[[UILabel alloc] init] autorelease];
		t.font = [UIFont
			preferredFontForTextStyle:UIFontTextStyleHeadline];
		t.adjustsFontForContentSizeCategory = YES;
		t.textColor = UIColor.labelColor;
		[c addSubview:t];
		UIStackView *bs = [[[UIStackView alloc] init] autorelease];
		bs.axis = UILayoutConstraintAxisHorizontal;
		bs.spacing = 4;
		[c addSubview:bs];
		UIPanGestureRecognizer *pg = [[[UIPanGestureRecognizer alloc]
			initWithTarget:P
				action:@selector(pan:)] autorelease];
		[c addGestureRecognizer:pg];
		P.chrome = c, P.glass = g, P.title = t, P.buttons = bs,
		P.mask = m;
		P.view = c;
		[root addSubview:c];
		g_kept[ident] = P;
	}
	P.seen = g_frame;
	P.view.hidden = NO;
	CGRect r = to_view(root, num(f, 2), num(f, 3), num(f, 4), num(f, 5));
	CGRect h = to_view(root, num(f, 7), num(f, 8), num(f, 9), num(f, 10));
	h = CGRectOffset(h, -r.origin.x, -r.origin.y);
	P.chrome.frame = r;
	P.chrome.hole = h;
	P.glass.frame = P.chrome.bounds;
	UIBezierPath *path = [UIBezierPath bezierPathWithRect:P.chrome.bounds];
	if (h.size.width > 0 && h.size.height > 0)
		[path appendPath:[UIBezierPath bezierPathWithRoundedRect:h
							    cornerRadius:12]];
	P.mask.path = path.CGPath;
	P.title.text = field(f, 6);
	CGFloat headH = h.size.height > 0 ? MAX(30, h.origin.y) : 44;
	P.title.frame = CGRectMake(16, 0, r.size.width - 120, headH);
	NSString *spec = field(
		f, 11); /* buttons: symbol:name,... (pin:pin, xmark:close) */
	if (![spec isEqualToString:P.buttonSpec]) {
		P.buttonSpec = spec;
		for (UIView *v in P.buttons.arrangedSubviews)
			[v removeFromSuperview];
		for (NSString *b in [spec componentsSeparatedByString:@","]) {
			NSArray *sn = [b componentsSeparatedByString:@":"];
			if (sn.count < 2)
				continue;
			UIButtonConfiguration *bc =
				[UIButtonConfiguration grayButtonConfiguration];
			bc.cornerStyle =
				UIButtonConfigurationCornerStyleCapsule;
			bc.image = [UIImage
				 systemImageNamed:sn[0]
				withConfiguration:
					[UIImageSymbolConfiguration
						configurationWithPointSize:13
								    weight:UIImageSymbolWeightSemibold]];
			UIButton *btn = [UIButton buttonWithConfiguration:bc
							    primaryAction:nil];
			btn.accessibilityIdentifier = sn[1];
			btn.accessibilityLabel = sn[1];
			[btn addTarget:P
					  action:@selector(tapped:)
				forControlEvents:UIControlEventTouchUpInside];
			[btn.widthAnchor constraintEqualToConstant:30].active =
				YES;
			[btn.heightAnchor constraintEqualToConstant:30].active =
				YES;
			[P.buttons addArrangedSubview:btn];
		}
	}
	CGSize bs = [P.buttons
		systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
	P.buttons.frame = CGRectMake(r.size.width - 12 - bs.width,
				     (headH - 30) * 0.5, bs.width, 30);
}

/* ---- (r17f) an item's own record: a sheet (medium / large detents) with its picture, name, badges, where, its words,
 * and its actions as an inset list; a disabled action stays, greyed, its reason under it; one marked 'k' asks first
 * (a destructive alert) ---- */
@interface XIRecordVC
	: UIViewController <UITableViewDataSource, UITableViewDelegate,
			    UIAdaptivePresentationControllerDelegate>
@property (nonatomic, retain) NSString *ident;
@property (nonatomic, retain) NSArray *fields; /* the record line's */
@property (nonatomic, retain) NSArray *acts; /* its 'a' lines */
@property (nonatomic, assign) BOOL answered;
@end
@implementation XIRecordVC
- (void)dealloc
{
	[_ident release], [_fields release], [_acts release];
	[super dealloc];
}
- (void)answer:(NSString *)kind index:(NSString *)idx
{
	if (self.answered)
		return;
	self.answered = YES;
	emit(idx ? [NSString stringWithFormat:@"%@\t%@\t%@", self.ident, kind,
					      idx] :
		   [NSString stringWithFormat:@"%@\t%@\t", self.ident, kind]);
}
- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
	UITableView *t = [[[UITableView alloc]
		initWithFrame:self.view.bounds
			style:UITableViewStyleInsetGrouped] autorelease];
	t.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			     UIViewAutoresizingFlexibleHeight;
	t.dataSource = self;
	t.delegate = self;
	t.backgroundColor = UIColor.clearColor;
	t.sectionHeaderTopPadding = 0;
	/* the head: picture, name, badges, where; its words under */
	UIView *head = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 10)]
		autorelease];
	UIImageView *pic = [[[UIImageView alloc]
		initWithImage:image_of(field(self.fields, 4), 40)] autorelease];
	pic.layer.magnificationFilter = kCAFilterNearest;
	pic.contentMode = UIViewContentModeScaleAspectFit;
	UILabel *name = [[[UILabel alloc] init] autorelease];
	name.text = field(self.fields, 2);
	name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
	name.adjustsFontForContentSizeCategory = YES;
	UILabel *sub = [[[UILabel alloc] init] autorelease];
	sub.text = field(self.fields, 3);
	sub.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
	sub.textColor = UIColor.secondaryLabelColor;
	UIStackView *badges = [[[UIStackView alloc] init] autorelease];
	badges.spacing = 4;
	for (NSString *b in
	     [field(self.fields, 6) componentsSeparatedByString:@","])
		if (b.length)
			[badges addArrangedSubview:badge_view(b)];
	UILabel *body = [[[UILabel alloc] init] autorelease];
	body.text = field(self.fields, 5);
	body.numberOfLines = 0;
	body.font =
		[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
	body.textColor = UIColor.secondaryLabelColor;
	UIStackView *titleRow = [[[UIStackView alloc]
		initWithArrangedSubviews:@[name, badges]] autorelease];
	titleRow.spacing = 8;
	titleRow.alignment = UIStackViewAlignmentCenter;
	UIStackView *words = [[[UIStackView alloc]
		initWithArrangedSubviews:@[titleRow, sub]] autorelease];
	words.axis = UILayoutConstraintAxisVertical;
	words.spacing = 2;
	UIStackView *top = [[[UIStackView alloc]
		initWithArrangedSubviews:@[pic, words]] autorelease];
	top.spacing = 12;
	top.alignment = UIStackViewAlignmentCenter;
	[pic.widthAnchor constraintEqualToConstant:40].active = YES;
	[pic.heightAnchor constraintEqualToConstant:40].active = YES;
	UIStackView *all = [[[UIStackView alloc]
		initWithArrangedSubviews:body.text.length ? @[top, body] :
							    @[top]]
		autorelease];
	all.axis = UILayoutConstraintAxisVertical;
	all.spacing = 10;
	all.translatesAutoresizingMaskIntoConstraints = NO;
	[head addSubview:all];
	[NSLayoutConstraint activateConstraints:@[
		[all.leadingAnchor constraintEqualToAnchor:head.leadingAnchor
						  constant:20],
		[all.trailingAnchor constraintEqualToAnchor:head.trailingAnchor
						   constant:-20],
		[all.topAnchor constraintEqualToAnchor:head.topAnchor
					      constant:20],
		[all.bottomAnchor constraintEqualToAnchor:head.bottomAnchor
						 constant:-8]
	]];
	t.tableHeaderView = head;
	[self.view addSubview:t];
	UIButton *close = [UIButton
		systemButtonWithImage:
			[UIImage systemImageNamed:@"xmark.circle.fill"]
			       target:self
			       action:@selector(closeTapped)];
	close.tintColor = UIColor.tertiaryLabelColor;
	close.accessibilityLabel = @"Close";
	close.translatesAutoresizingMaskIntoConstraints = NO;
	[self.view addSubview:close];
	[NSLayoutConstraint activateConstraints:@[
		[close.topAnchor constraintEqualToAnchor:self.view.topAnchor
						constant:14],
		[close.trailingAnchor
			constraintEqualToAnchor:self.view.trailingAnchor
				       constant:-14],
		[close.widthAnchor constraintEqualToConstant:30],
		[close.heightAnchor constraintEqualToConstant:30]
	]];
}
- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	UITableView *t = (UITableView *)self.view.subviews.firstObject;
	UIView *h = t.tableHeaderView;
	CGSize fit = [h
		  systemLayoutSizeFittingSize:
			  CGSizeMake(t.bounds.size.width,
				     UILayoutFittingCompressedSize.height)
		withHorizontalFittingPriority:UILayoutPriorityRequired
		      verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
	if (fabs(h.frame.size.height - fit.height) > 0.5) {
		h.frame = CGRectMake(0, 0, t.bounds.size.width, fit.height);
		t.tableHeaderView = h;
	}
}
- (void)closeTapped
{
	[self answer:@"dismiss" index:nil];
	[self dismissViewControllerAnimated:
			!UIAccessibilityIsReduceMotionEnabled()
				 completion:nil];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)pc
{
	(void)pc;
	[self answer:@"dismiss" index:nil];
}
/* the actions in groups: a '-' starts a new one */
- (NSArray *)groups
{
	NSMutableArray *gs = [NSMutableArray array];
	NSMutableArray *cur = [NSMutableArray array];
	for (NSArray *a in self.acts) {
		if ([field(a, 4) containsString:@"-"] && cur.count) {
			[gs addObject:cur];
			cur = [NSMutableArray array];
		}
		[cur addObject:a];
	}
	if (cur.count)
		[gs addObject:cur];
	return gs;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t
{
	(void)t;
	return (NSInteger)[self groups].count;
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s
{
	(void)t;
	return (NSInteger)((NSArray *)[self groups][s]).count;
}
- (UITableViewCell *)tableView:(UITableView *)t
	 cellForRowAtIndexPath:(NSIndexPath *)ip
{
	(void)t;
	NSArray *a = [self groups][ip.section][ip.row];
	UITableViewCell *c = [[[UITableViewCell alloc]
		  initWithStyle:UITableViewCellStyleDefault
		reuseIdentifier:nil] autorelease];
	UIListContentConfiguration *cc =
		[UIListContentConfiguration subtitleCellConfiguration];
	NSString *flags = field(a, 4);
	BOOL off = [flags containsString:@"x"],
	     bad = [flags containsString:@"d"];
	cc.text = field(a, 2);
	cc.secondaryText = off && field(a, 5).length ? field(a, 5) : nil;
	cc.image = field(a, 3).length ? [UIImage systemImageNamed:field(a, 3)] :
					nil;
	UIColor *col = off ? UIColor.tertiaryLabelColor :
		       bad ? UIColor.systemRedColor :
			     UIColor.labelColor;
	cc.textProperties.color = col;
	cc.imageProperties.tintColor = off ? UIColor.tertiaryLabelColor :
				       bad ? UIColor.systemRedColor :
					     UIColor.systemBlueColor;
	cc.secondaryTextProperties.color = UIColor.secondaryLabelColor;
	cc.secondaryTextProperties.font =
		[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
	c.contentConfiguration = cc;
	c.selectionStyle = off ? UITableViewCellSelectionStyleNone :
				 UITableViewCellSelectionStyleDefault;
	c.accessibilityTraits = UIAccessibilityTraitButton |
				(off ? UIAccessibilityTraitNotEnabled : 0);
	return c;
}
- (NSIndexPath *)tableView:(UITableView *)t
	willSelectRowAtIndexPath:(NSIndexPath *)ip
{
	(void)t;
	return [field([self groups][ip.section][ip.row], 4)
		       containsString:@"x"] ?
		       nil :
		       ip;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip
{
	[t deselectRowAtIndexPath:ip animated:YES];
	NSArray *a = [self groups][ip.section][ip.row];
	NSString *idx = field(a, 1);
	ios_haptic_tick();
	if ([field(a, 4) containsString:@"k"]) {
		/* asked first: the question, Cancel, the action in red */
		UIAlertController *ac = [UIAlertController
			alertControllerWithTitle:field(a, 6).length ?
							 field(a, 6) :
							 field(a, 2)
					 message:nil
				  preferredStyle:UIAlertControllerStyleAlert];
		ac.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
		[ac addAction:[UIAlertAction
				      actionWithTitle:@"Cancel"
						style:UIAlertActionStyleCancel
					      handler:nil]];
		[ac addAction:[UIAlertAction
				      actionWithTitle:field(a, 2)
						style:UIAlertActionStyleDestructive
					      handler:^(UIAlertAction *x) {
						      (void)x;
						      [self answer:@"pick"
							      index:idx];
						      [self dismissViewControllerAnimated:
								      !UIAccessibilityIsReduceMotionEnabled()
									       completion:
										       nil];
					      }]];
		[self presentViewController:ac
				   animated:!UIAccessibilityIsReduceMotionEnabled()
				 completion:nil];
		return;
	}
	[self answer:@"pick" index:idx];
	[self dismissViewControllerAnimated:
			!UIAccessibilityIsReduceMotionEnabled()
				 completion:nil];
}
@end

static void do_record(UIView *root, NSArray *f, NSArray *acts)
{
	XIRecordVC *vc = [[[XIRecordVC alloc] init] autorelease];
	vc.ident = field(f, 1);
	vc.fields = f;
	vc.acts = acts;
	vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
	vc.modalPresentationStyle = UIModalPresentationPageSheet;
	UISheetPresentationController *sp = vc.sheetPresentationController;
	sp.detents = @[
		[UISheetPresentationControllerDetent mediumDetent],
		[UISheetPresentationControllerDetent largeDetent]
	];
	sp.prefersGrabberVisible = YES;
	sp.prefersEdgeAttachedInCompactHeight = YES;
	sp.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
	vc.preferredContentSize = CGSizeMake(520, 0);
	vc.presentationController.delegate = vc;
	[top_vc(root)
		presentViewController:vc
			     animated:!UIAccessibilityIsReduceMotionEnabled()
			   completion:nil];
}

/* ---- (r17f) a bottom action bar: iOS's toolbar (the count as a plain label, the buttons, a disabled one greyed) ---- */
@interface XIBar : XINative
@property (nonatomic, assign) UIToolbar *bar;
@property (nonatomic, retain) NSString *spec;
@end
@implementation XIBar
- (void)dealloc
{
	[_spec release];
	[super dealloc];
}
- (void)tapped:(UIBarButtonItem *)b
{
	ios_haptic_tick();
	emit([NSString
		stringWithFormat:@"%@\tbutton\t%ld", self.ident, (long)b.tag]);
}
@end

static void do_bar(UIView *root, NSArray *f, NSArray *buttons)
{
	NSString *ident = field(f, 1);
	XIBar *B = g_kept[ident];
	if (![B isKindOfClass:[XIBar class]]) {
		B = [[[XIBar alloc] init] autorelease];
		B.ident = ident;
		UIToolbar *tb = [[[UIToolbar alloc] init] autorelease];
		tb.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
		tb.layer.cornerRadius = 12;
		tb.layer.cornerCurve = kCACornerCurveContinuous;
		tb.clipsToBounds = YES;
		B.bar = tb;
		B.view = tb;
		[root addSubview:tb];
		g_kept[ident] = B;
	}
	B.seen = g_frame;
	B.view.hidden = NO;
	B.view.frame =
		to_view(root, num(f, 2), num(f, 3), num(f, 4), num(f, 5));
	NSMutableArray *parts = [NSMutableArray arrayWithObject:field(f, 6)];
	for (NSArray *b in buttons)
		[parts addObject:[b componentsJoinedByString:@"\t"]];
	NSString *spec = [parts componentsJoinedByString:@"\n"];
	if (![spec isEqualToString:B.spec]) {
		B.spec = spec;
		UILabel *l = [[[UILabel alloc] init] autorelease];
		l.text = field(f, 6);
		l.font = [UIFont systemFontOfSize:13
					   weight:UIFontWeightSemibold];
		[l sizeToFit];
		NSMutableArray *items = [NSMutableArray
			arrayWithObjects:[[[UIBarButtonItem alloc]
						 initWithCustomView:l]
						 autorelease],
					 [UIBarButtonItem flexibleSpaceItem],
					 nil];
		for (NSArray *b in buttons) {
			UIBarButtonItem *it = [[[UIBarButtonItem alloc]
				initWithTitle:field(b, 2)
					style:UIBarButtonItemStylePlain
				       target:B
				       action:@selector(tapped:)] autorelease];
			it.tag = [field(b, 1) integerValue];
			NSString *fl = field(b, 4);
			it.enabled = ![fl containsString:@"x"];
			if ([fl containsString:@"d"])
				it.tintColor = UIColor.systemRedColor;
			[items addObject:it];
		}
		B.bar.items = items;
	}
	[root bringSubviewToFront:B.view];
}

/* ---- the spec's dispatch (UIKit's thread) ---- */
static void run(NSString *spec)
{
	UIView *root = root_view();
	if (!root)
		return;
	if (!g_kept)
		g_kept = [[NSMutableDictionary alloc] init];
	NSArray *lines = [spec componentsSeparatedByString:@"\n"];
	NSUInteger i = 0;
	while (i < lines.count) {
		NSArray *f = [lines[i] componentsSeparatedByString:@"\t"];
		NSString *k = field(f, 0);
		i++;
		/* a piece's own lines follow it (short keys) */
		NSMutableArray *sub = [NSMutableArray array];
		while (i < lines.count) {
			NSArray *g =
				[lines[i] componentsSeparatedByString:@"\t"];
			NSString *gk = field(g, 0);
			if (!([gk isEqualToString:@"i"] ||
			      [gk isEqualToString:@"a"] ||
			      [gk isEqualToString:@"s"] ||
			      [gk isEqualToString:@"r"] ||
			      [gk isEqualToString:@"m"] ||
			      [gk isEqualToString:@"b"]))
				break;
			[sub addObject:g];
			i++;
		}
		if ([k isEqualToString:@"frame"]) {
			g_layer = CGSizeMake(num(f, 1), num(f, 2));
			g_frame++;
			/* the kept pieces not sent for 3 frames: away (a search field keeps the keyboard down with it) */
			for (XINative *n in g_kept.allValues)
				if (!n.view.hidden && g_frame - n.seen > 3) {
					if ([n.view isFirstResponder])
						[n.view resignFirstResponder];
					n.view.hidden = YES;
				}
		} else if ([k isEqualToString:@"search"])
			do_search(root, f);
		else if ([k isEqualToString:@"menu"])
			do_menu(root, f, sub);
		else if ([k isEqualToString:@"alert"])
			do_alert(root, f, sub);
		else if ([k isEqualToString:@"number"])
			do_number(root, f);
		else if ([k isEqualToString:@"list"])
			do_list(root, f, sub);
		else if ([k isEqualToString:@"live"])
			do_live(f);
		else if ([k isEqualToString:@"panel"])
			do_panel(root, f);
		else if ([k isEqualToString:@"record"])
			do_record(root, f, sub);
		else if ([k isEqualToString:@"bar"])
			do_bar(root, f, sub);
		else if ([k isEqualToString:@"hide"]) {
			XINative *n = g_kept[field(f, 1)];
			if ([n.view isFirstResponder])
				[n.view resignFirstResponder];
			n.view.hidden = YES;
		}
	}
	count_up();
}

/* nothing sent for 0.3 s (Full UI off, the addon gone, the game busy): every kept piece hidden */
static double g_last_send;
static void watchdog(void)
{
	static dispatch_source_t t;
	if (t)
		return;
	t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
				   dispatch_get_main_queue());
	dispatch_source_set_timer(t, dispatch_time(DISPATCH_TIME_NOW, 0),
				  (uint64_t)(0.15 * NSEC_PER_SEC),
				  (uint64_t)(0.05 * NSEC_PER_SEC));
	dispatch_source_set_event_handler(t, ^{
		if (CACurrentMediaTime() - g_last_send < 0.3)
			return;
		for (XINative *n in g_kept.allValues)
			if (!n.view.hidden) {
				if ([n.view isFirstResponder])
					[n.view resignFirstResponder];
				n.view.hidden = YES;
			}
		count_up();
	});
	dispatch_resume(t);
}

void ios_native_send(const char *spec)
{
	if (!spec || !*spec)
		return;
	NSString *s = [[NSString alloc] initWithUTF8String:spec];
	if (!s)
		return;
	dispatch_async(dispatch_get_main_queue(), ^{
		g_last_send = CACurrentMediaTime();
		watchdog();
		run(s);
		[s release];
	});
}

/* ---- (modes) the host's own sheet: the three ways to play (three fingers held, any time in the game) ---- */
static void send_fmt(NSString *spec)
{
	ios_native_send(spec.UTF8String);
}
void ios_native_mode_sheet(int cur)
{
	const char *mark[3] = { "", "", "" };
	if (cur >= 0 && cur < 3)
		mark[cur] = "\u2713 ";
	send_fmt([NSString
		stringWithFormat:
			@"alert\tfumode\tsheet\tKraken UI\tTouch: pages, chips and a pad in a drawer. Touch Controller: the original pad and bands. Game: only the game and its menus, for a Bluetooth controller. A controller works in every mode: press a button and the on-screen pad steps aside. Hold three fingers on the screen to open this menu from anywhere.\n"
			 "a\t0\t%@Touch\tdefault\na\t1\t%@Touch Controller\tdefault\na\t2\t%@Game (for a controller)\tdefault\na\t-1\tCancel\tcancel",
			@(mark[0]), @(mark[1]), @(mark[2])]);
}
void ios_native_mode_offer(const char *pad)
{
	send_fmt([NSString
		stringWithFormat:
			@"alert\tfumodec\talert\tController connected\t%@ is connected. Switch to Game mode (only the game and its menus)? Hold three fingers on the screen any time to choose again.\n"
			 "a\t0\tGame mode\tdefault\na\t1\tNot now\tcancel",
			pad && *pad ? @(pad) : @"A controller"]);
}
void ios_native_note(const char *title, const char *message)
{
	send_fmt([NSString
		stringWithFormat:@"alert\tfunote\talert\t%@\t%@\na\t0\tOK\tcancel",
				 @(title), @(message)]);
}

/* (modes) iOS's status bar in the layer's points (Lua's: the root view's scaled by g_layer), 0 0 0 0 when hidden or
 * not known yet: read on UIKit's thread at each call, so a turn shows by the next */
static float g_sb[4];
void ios_native_status_bar(float out[4])
{
	dispatch_async(dispatch_get_main_queue(), ^{
		UIView *root = root_view();
		UIWindowScene *sc = root.window.windowScene;
		CGRect r = CGRectZero;
		if (root && sc.statusBarManager &&
		    !sc.statusBarManager.statusBarHidden)
			r = [root convertRect:sc.statusBarManager.statusBarFrame
				fromCoordinateSpace:sc.coordinateSpace];
		CGSize b = root ? root.bounds.size : CGSizeZero;
		CGFloat k = (g_layer.width > 0 && b.width > 0) ?
				    g_layer.width / b.width :
				    1.0;
		g_sb[0] = (float)(r.origin.x * k),
		g_sb[1] = (float)(r.origin.y * k),
		g_sb[2] = (float)(r.size.width * k),
		g_sb[3] = (float)(r.size.height * k);
	});
	for (int i = 0; i < 4; ++i)
		out[i] = g_sb[i];
}


/* (pill) iOS's status bar (the time and Wi-Fi: a pill over the game's top right on the Duo's inner screen) hidden or
 * shown. SDL's view controller shows it unless its window is full screen or has no border, and the game's is neither;
 * its answer is taken over once (the first call), ours or SDL's own. An app
 * cannot move it, only hide it. */
static int g_sb_hide;
static BOOL (*g_sb_orig)(id, SEL);
static BOOL sb_prefers_hidden(id self, SEL _cmd)
{
	return g_sb_hide || (g_sb_orig && g_sb_orig(self, _cmd));
}
void ios_native_status_bar_hide(int hide)
{
	dispatch_async(dispatch_get_main_queue(), ^{
		UIView *root = root_view();
		UIViewController *vc = root.window.rootViewController;
		if (!vc)
			return;
		if (!g_sb_orig) {
			Method m = class_getInstanceMethod([vc class], @selector(prefersStatusBarHidden));
			if (m)
				g_sb_orig = (BOOL (*)(id, SEL))method_setImplementation(m, (IMP)sb_prefers_hidden);
		}
		g_sb_hide = hide != 0;
		[vc setNeedsStatusBarAppearanceUpdate];
	});
}
