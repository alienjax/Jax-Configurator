// Jax Configurator — what the SpringBoard side of the tweak shares between its files.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"

#define JCLog(fmt, ...) NSLog(@"[JaxConfigurator] " fmt, ##__VA_ARGS__)

// SpringBoard's own classes are private: only what the hooks need to compile is declared here. Everything else is
// reached with objc_msgSend after checking that the method exists, so a method iOS renamed or removed makes an
// action unavailable (Settings › Jax Configurator › Compatibility Check lists them) instead of crashing SpringBoard.
@interface SpringBoard : UIApplication
@end

@interface UIWindow (JCPrivate)
- (void)_setSecure:(BOOL)secure;
@end

@interface UIApplication (JCPrivate)
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

#define JCMsg(returnType, ...) ((returnType (*)(__VA_ARGS__))objc_msgSend)

static inline BOOL JCResponds(id object, SEL selector) {
	return object && [object respondsToSelector:selector];
}

static inline id JCGet(id object, SEL selector) {
	return JCResponds(object, selector) ? JCMsg(id, id, SEL)(object, selector) : nil;
}

static inline BOOL JCGetBool(id object, SEL selector, BOOL fallback) {
	return JCResponds(object, selector) ? JCMsg(BOOL, id, SEL)(object, selector) : fallback;
}

static inline BOOL JCCall(id object, SEL selector) {
	if (!JCResponds(object, selector)) return NO;
	JCMsg(void, id, SEL)(object, selector);
	return YES;
}

static inline BOOL JCCallWithBool(id object, SEL selector, BOOL argument) {
	if (!JCResponds(object, selector)) return NO;
	JCMsg(void, id, SEL, BOOL)(object, selector, argument);
	return YES;
}

// JCDispatcher.m: events in, actions out.
void JCDispatcherStart(void);
BOOL JCHandleEvent(NSString *event); // runs the actions assigned for where the phone is now; YES if there were any
BOOL JCHandleEventInMode(NSString *event, NSString *mode); // mode nil: where the phone is now
BOOL JCIsEventAssigned(NSString *event); // assigned for where the phone is now
BOOL JCIsEventAssignedAnywhere(NSString *event); // assigned in any mode
NSString *JCCurrentMode(NSString **frontmostBundleID);
NSTimeInterval JCHoldDuration(void);
BOOL JCEventsSuppressed(void);
void JCWithoutEvents(void (^block)(void)); // for actions that press a button themselves

// JCActions.m
void JCRunAction(NSString *action, NSString *event);
BOOL JCActionIsAvailable(NSString *identifier);
BOOL JCChangeSystemVolume(BOOL up);

// JCSpringBoard.x: SpringBoard's state.
void JCInstallSpringBoardHooks(void);
id JCSpringBoard(void);
id JCShared(const char *className); // +[className sharedInstance], nil if there's no such class or method
id JCIvar(id object, const char *name); // an object instance variable, nil if there's no such variable
BOOL JCIsUILocked(void);
NSString *JCFrontmostBundleID(void); // nil at the Home Screen and the Lock Screen
NSString *JCPreviousAppBundleID(void);
id JCHomeButtonActions(void);
void JCRememberHomeButtonActions(id actions);
id JCVolumeControl(void);

// JCButtons.x
void JCInstallButtonHooks(void);
NSDictionary<NSString *, NSNumber *> *JCButtonEventsReport(void);

// JCGestures.x
void JCInstallGestureHooks(void);
void JCGesturesSettingsChanged(void);
NSDictionary<NSString *, NSNumber *> *JCGestureEventsReport(void);

// JCSystemEvents.m
void JCStartSystemMonitors(void);
void JCSystemMonitorsSettingsChanged(void);
void JCCheckLockTransition(void);
NSDictionary<NSString *, NSNumber *> *JCSystemEventsReport(void);

// JCToast.m: a short note on screen, above everything (diagnostics and errors).
void JCToast(NSString *text);
