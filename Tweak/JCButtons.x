// Jax Configurator — the Home, side and volume buttons.
//
// Home and side button: SpringBoard already tells single, double and triple presses and holds apart
// (SBHomeHardwareButtonActions / SBLockHardwareButtonActions). Each of those calls becomes an event; when the event
// has actions, iOS's own reaction (App Switcher, Siri, power-off slider...) is skipped.
//
// Volume buttons: SpringBoard turns each press into SBVolumeHardwareButtonActions calls, press down (iOS changes the
// volume, and keeps changing it while the button is held) and press up (it stops). That's where iOS's own volume
// handling starts, so that's where a press is held back while a volume event is assigned: iOS then changes nothing
// until Jax Configurator knows what the press was.
//   - A quick press: Press runs; with nothing assigned to Press, the press goes to iOS (down and up), which changes
//     the volume one step as usual. With Double Press assigned, that waits a moment for a second press first.
//   - A second quick press: Double Press runs.
//   - A hold: Hold runs; with nothing assigned to Hold, the press-down goes to iOS, which keeps changing the volume
//     until the button is let go, and gets the release too.
//   - Both buttons together: Up and Down Together runs.
// With nothing assigned to the volume buttons, presses go straight to iOS.

#import "JCConfigurator.h"

@interface SBHomeHardwareButtonActions : NSObject
@end

@interface SBLockHardwareButtonActions : NSObject
@end

@interface SBVolumeHardwareButtonActions : NSObject
- (void)volumeIncreasePressDownWithModifiers:(long long)modifiers;
- (void)volumeIncreasePressUp;
- (void)volumeDecreasePressDownWithModifiers:(long long)modifiers;
- (void)volumeDecreasePressUp;
@end

#define JCDoublePressWindow 0.3
#define JCStuckPressTimeout 8.0 // a press with no release after this long counts as released

#pragma mark - Home and side button

static BOOL JCButtonEvent(id actions, NSString *event) {
	JCRememberHomeButtonActions(actions);
	if (JCEventsSuppressed()) return NO;
	return JCHandleEvent(event);
}

%group HomeButton
%hook SBHomeHardwareButtonActions
- (void)performSinglePressUpActions {
	if (JCButtonEvent(self, @"home.single")) return;
	%orig;
}
- (void)performDoublePressDownActions {
	if (JCButtonEvent(self, @"home.double")) return;
	%orig;
}
- (void)performTriplePressUpActions {
	if (JCButtonEvent(self, @"home.triple")) return;
	%orig;
}
- (void)performLongPressActions {
	if (JCButtonEvent(self, @"home.hold")) return;
	%orig;
}
%end
%end

%group SideButton
%hook SBLockHardwareButtonActions
- (void)performLongPressActions {
	if (!JCEventsSuppressed() && JCHandleEvent(@"side.hold")) return;
	%orig;
}
%end
%end

#pragma mark - Volume buttons

typedef struct {
	BOOL down;             // the button is down right now
	BOOL captured;         // this press is held back: iOS hasn't seen it go down
	BOOL fired;            // Hold or Up and Down Together ran during this press
	BOOL handedOver;       // a hold with no Hold assigned: iOS has the press and is changing the volume
	long long modifiers;   // what iOS passed with the press-down, for handing the press over later
	NSUInteger taps;       // quick presses waiting to see whether a second one follows
	NSUInteger generation; // bumped on every change, so a timer can tell it's out of date
} JCVolumeState;

static JCVolumeState gVolume[2]; // [0] up, [1] down
static __weak id gVolumeActions; // SpringBoard's SBVolumeHardwareButtonActions, for handing presses to iOS
static BOOL gVolumeHandingOver;  // YES while Jax Configurator passes a press to iOS: the hooks let it through

static NSString *const kPressEvent[2] = { @"volup.press", @"voldown.press" };
static NSString *const kDoubleEvent[2] = { @"volup.double", @"voldown.double" };
static NSString *const kHoldEvent[2] = { @"volup.hold", @"voldown.hold" };
static NSString *const kBothEvent = @"volboth.press";

static void JCAfter(NSTimeInterval seconds, dispatch_block_t block) {
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

static void JCVolumeHandOverDown(int button, long long modifiers) {
	id actions = gVolumeActions;
	if (!actions) return;
	gVolumeHandingOver = YES;
	if (button == 0) {
		[actions volumeIncreasePressDownWithModifiers:modifiers];
	} else {
		[actions volumeDecreasePressDownWithModifiers:modifiers];
	}
	gVolumeHandingOver = NO;
}

static void JCVolumeHandOverUp(int button) {
	id actions = gVolumeActions;
	if (!actions) return;
	gVolumeHandingOver = YES;
	if (button == 0) {
		[actions volumeIncreasePressUp];
	} else {
		[actions volumeDecreasePressUp];
	}
	gVolumeHandingOver = NO;
}

// A quick press with nothing more to wait for: Press runs, or iOS gets the press and changes the volume one step.
static void JCVolumeSinglePress(int button) {
	if (JCIsEventAssigned(kPressEvent[button]) && JCHandleEvent(kPressEvent[button])) return;
	JCVolumeHandOverDown(button, gVolume[button].modifiers);
	JCVolumeHandOverUp(button);
}

static void JCVolumeHeld(int button) {
	JCVolumeState *state = &gVolume[button];
	// A quick press was waiting for a second one; this hold means it was a single press after all.
	if (state->taps) {
		state->taps = 0;
		JCVolumeSinglePress(button);
	}
	if (JCIsEventAssigned(kHoldEvent[button]) && JCHandleEvent(kHoldEvent[button])) {
		state->fired = YES;
		return;
	}
	// No Hold here: iOS gets the press now and changes the volume for as long as the button stays down.
	state->handedOver = YES;
	JCVolumeHandOverDown(button, state->modifiers);
}

// A release iOS never reported mustn't leave a button "held" for good: after JCStuckPressTimeout the press is over.
static void JCWatchForStuckPress(int button, NSUInteger generation) {
	JCAfter(JCStuckPressTimeout, ^{
		JCVolumeState *state = &gVolume[button];
		if (!state->down || state->generation != generation) return;
		BOOL handedOver = state->handedOver;
		state->down = state->captured = state->fired = state->handedOver = NO;
		state->taps = 0;
		state->generation++;
		if (handedOver) JCVolumeHandOverUp(button);
	});
}

// Apps like Camera ask SpringBoard for the volume buttons (a shutter); while one of them is in front, leave the
// buttons to it. SpringBoard keeps them in an instance variable whose contents aren't documented, so this checks
// the usual suspects (the app, its bundle id, its pid) and otherwise lets Jax Configurator handle the press.
static BOOL JCFrontAppWantsVolumeButtons(void) {
	id springBoard = JCSpringBoard();
	id registered = JCIvar(springBoard, "_appsRegisteredForVolumeEvents");
	if (![registered respondsToSelector:@selector(containsObject:)] && ![registered isKindOfClass:NSDictionary.class]) return NO;
	if (JCResponds(registered, @selector(count)) && JCMsg(NSUInteger, id, SEL)(registered, @selector(count)) == 0) return NO;
	NSString *bundleID = JCFrontmostBundleID();
	if (!bundleID) return NO;
	id application = JCGet(springBoard, @selector(_accessibilityFrontMostApplication));
	id processState = JCGet(application, @selector(processState));
	int pid = JCResponds(processState, @selector(pid)) ? JCMsg(int, id, SEL)(processState, @selector(pid)) : 0;
	NSMutableArray *candidates = [NSMutableArray arrayWithObject:bundleID];
	if (application) [candidates addObject:application];
	if (pid > 0) [candidates addObject:@(pid)];
	for (id candidate in candidates) {
		if ([registered isKindOfClass:NSDictionary.class] ? [registered objectForKey:candidate] != nil : [registered containsObject:candidate]) return YES;
	}
	return NO;
}

// SpringBoard: a volume button went down. YES holds the press back from iOS.
static BOOL JCVolumePressDown(int button, id actions, long long modifiers) {
	if (gVolumeHandingOver) return NO;
	if (actions) gVolumeActions = actions;
	JCVolumeState *state = &gVolume[button];
	JCVolumeState *other = &gVolume[1 - button];
	if (state->down) return state->captured; // the same press reported again
	state->down = YES;
	state->captured = NO;
	state->fired = NO;
	state->handedOver = NO;
	state->modifiers = modifiers;
	NSUInteger generation = ++state->generation;
	JCWatchForStuckPress(button, generation);
	if (JCEventsSuppressed() || JCFrontAppWantsVolumeButtons()) return NO;

	BOOL wantsBoth = JCIsEventAssigned(kBothEvent);
	if (wantsBoth && other->down) {
		// The second button of the pair: both are down together.
		state->captured = YES;
		state->fired = YES;
		other->fired = YES;
		state->taps = other->taps = 0;
		other->generation++; // the other button's hold timer and double-press wait are off
		JCWatchForStuckPress(1 - button, other->generation);
		JCHandleEvent(kBothEvent);
		return YES;
	}

	BOOL wanted = wantsBoth || state->taps || JCIsEventAssigned(kPressEvent[button]) || JCIsEventAssigned(kDoubleEvent[button]) || JCIsEventAssigned(kHoldEvent[button]);
	if (!wanted) return NO;

	state->captured = YES;
	JCAfter(JCHoldDuration(), ^{
		JCVolumeState *now = &gVolume[button];
		if (now->down && now->captured && now->generation == generation) JCVolumeHeld(button);
	});
	return YES;
}

// SpringBoard: a volume button came up. YES keeps the release from iOS, which never saw that press go down.
static BOOL JCVolumePressUp(int button) {
	if (gVolumeHandingOver) return NO;
	JCVolumeState *state = &gVolume[button];
	if (!state->down) return NO;
	state->down = NO;
	NSUInteger generation = ++state->generation; // stops the hold timer
	BOOL captured = state->captured, handedOver = state->handedOver, fired = state->fired;
	state->captured = state->handedOver = state->fired = NO;
	if (!captured) return NO;
	if (handedOver) return NO; // iOS has had this press since it became a hold: the release stops the volume changing
	if (fired) return YES;

	// A quick press.
	if (JCIsEventAssigned(kDoubleEvent[button])) {
		state->taps++;
		if (state->taps >= 2) {
			state->taps = 0;
			JCHandleEvent(kDoubleEvent[button]);
			return YES;
		}
		JCAfter(JCDoublePressWindow, ^{
			JCVolumeState *now = &gVolume[button];
			if (now->generation != generation || !now->taps) return;
			now->taps = 0;
			JCVolumeSinglePress(button);
		});
		return YES;
	}
	state->taps = 0;
	// After this release has been dealt with, not in the middle of it.
	dispatch_async(dispatch_get_main_queue(), ^{
		JCVolumeSinglePress(button);
	});
	return YES;
}

%group VolumeButtons
%hook SBVolumeHardwareButtonActions
- (void)volumeIncreasePressDownWithModifiers:(long long)modifiers {
	if (JCVolumePressDown(0, self, modifiers)) return;
	%orig;
}
- (void)volumeIncreasePressUp {
	if (JCVolumePressUp(0)) return;
	%orig;
}
- (void)volumeDecreasePressDownWithModifiers:(long long)modifiers {
	if (JCVolumePressDown(1, self, modifiers)) return;
	%orig;
}
- (void)volumeDecreasePressUp {
	if (JCVolumePressUp(1)) return;
	%orig;
}
%end
%end

#pragma mark -

void JCInstallButtonHooks(void) {
	// A group is only installed when its class exists on this iOS version.
	if (objc_getClass("SBHomeHardwareButtonActions")) %init(HomeButton);
	if (objc_getClass("SBLockHardwareButtonActions")) %init(SideButton);
	if (objc_getClass("SBVolumeHardwareButtonActions")) %init(VolumeButtons);
}

NSDictionary<NSString *, NSNumber *> *JCButtonEventsReport(void) {
	Class home = objc_getClass("SBHomeHardwareButtonActions");
	Class side = objc_getClass("SBLockHardwareButtonActions");
	Class volumeActions = objc_getClass("SBVolumeHardwareButtonActions");
	BOOL volume = [volumeActions instancesRespondToSelector:@selector(volumeIncreasePressDownWithModifiers:)] && [volumeActions instancesRespondToSelector:@selector(volumeIncreasePressUp)] && [volumeActions instancesRespondToSelector:@selector(volumeDecreasePressDownWithModifiers:)] && [volumeActions instancesRespondToSelector:@selector(volumeDecreasePressUp)];
	NSMutableDictionary *report = [NSMutableDictionary dictionary];
	report[@"home.single"] = @([home instancesRespondToSelector:@selector(performSinglePressUpActions)]);
	report[@"home.double"] = @([home instancesRespondToSelector:@selector(performDoublePressDownActions)]);
	report[@"home.triple"] = @([home instancesRespondToSelector:@selector(performTriplePressUpActions)]);
	report[@"home.hold"] = @([home instancesRespondToSelector:@selector(performLongPressActions)]);
	report[@"side.hold"] = @([side instancesRespondToSelector:@selector(performLongPressActions)]);
	for (NSString *event in @[@"volup.press", @"volup.double", @"volup.hold", @"voldown.press", @"voldown.double", @"voldown.hold", @"volboth.press"]) {
		report[event] = @(volume);
	}
	return report;
}
