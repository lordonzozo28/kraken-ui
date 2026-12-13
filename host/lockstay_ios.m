/* iPhone and iPad: what locking the device does to a game in progress (FFXI_LOCK_STAY).
 *
 * The app runs in the background through its audio (UIBackgroundModes audio, silence when the game
 * is quiet), so switching apps and locking both leave the game ticking, drawing nothing. With
 * FFXI_LOCK_STAY unset (the default) nothing changes on lock, and after an interruption
 * that stops the audio (a call, Siri, another app's audio) the audio session is made active again
 * and SDL's audio queue restarted, so iOS does not suspend the game. Off: when the device locks
 * (its protected data goes away), the audio output is paused, so
 * iOS suspends the app; the game's own servers then drop it. Unlocked, the audio comes back.
 * Built without ARC, as the app's other Objective-C. */
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

#include "../runtime/portable/winapi/dsound.h"
#include <stdlib.h>

/* 1 unless FFXI_LOCK_STAY=0: stay in the game while the device is locked */
static int lock_stay(void)
{
	const char *e = getenv("FFXI_LOCK_STAY");
	return !e || *e != '0';
}

@interface XILockStay : NSObject
@property (nonatomic, assign) BOOL paused;
@end

@implementation XILockStay

- (void)locking:(NSNotification *)n
{
	if (lock_stay())
		return;
	NSLog(@"[lock] the device locks: letting iOS suspend the app (FFXI_LOCK_STAY=0)");
	dsound_pause_output(1);
	self.paused = YES;
}

- (void)unlocked:(NSNotification *)n
{
	if (!self.paused)
		return;
	self.paused = NO;
	[[AVAudioSession sharedInstance] setActive:YES error:nil];
	dsound_pause_output(0);
}

- (void)interruption:(NSNotification *)n
{
	NSNumber *type = n.userInfo[AVAudioSessionInterruptionTypeKey];
	if (!type ||
	    type.unsignedIntegerValue != AVAudioSessionInterruptionTypeEnded ||
	    self.paused)
		return;
	if (n.userInfo[@"XIReposted"])
		return;
	/* the session active again, then SDL's queue restarted: SDL restarts it on this notification,
     * which it may have handled before the session was active */
	[[AVAudioSession sharedInstance] setActive:YES error:nil];
	NSLog(@"[lock] audio interruption over: the audio session is active again");
	dispatch_after(
		dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			NSMutableDictionary *info = [n.userInfo mutableCopy];
			info[@"XIReposted"] = @YES;
			[[NSNotificationCenter defaultCenter]
				postNotificationName:
					AVAudioSessionInterruptionNotification
					      object:n.object
					    userInfo:info];
			[info release];
		});
}

@end

static XILockStay *g_lockstay;

void lockstay_init(void)
{
	if (g_lockstay)
		return;
	g_lockstay = [[XILockStay alloc] init];
	NSNotificationCenter *c = [NSNotificationCenter defaultCenter];
	[c addObserver:g_lockstay
		selector:@selector(locking:)
		    name:UIApplicationProtectedDataWillBecomeUnavailable
		  object:nil];
	[c addObserver:g_lockstay
		selector:@selector(unlocked:)
		    name:UIApplicationProtectedDataDidBecomeAvailable
		  object:nil];
	[c addObserver:g_lockstay
		selector:@selector(interruption:)
		    name:AVAudioSessionInterruptionNotification
		  object:nil];
}
