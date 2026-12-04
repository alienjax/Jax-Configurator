// Jax Configurator — what SpringBoard is doing: locked or not, which app is in front, which app came before it.

#import "JCConfigurator.h"

@interface SBLockScreenManager : NSObject
@end

static __weak id gHomeButtonActions;
static NSString *gTrackedFrontApp;
static NSMutableArray<NSString *> *gRecentApps; // most recent first

id JCSpringBoard(void) {
	return UIApplication.sharedApplication;
}

id JCShared(const char *className) {
	Class cls = objc_getClass(className);
	SEL shared = @selector(sharedInstance);
	if (!cls || ![cls respondsToSelector:shared]) return nil;
	return JCMsg(id, Class, SEL)(cls, shared);
}

id JCIvar(id object, const char *name) {
	if (!object) return nil;
	Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
	const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
	if (!type || type[0] != '@') return nil;
	return object_getIvar(object, ivar);
}

BOOL JCIsUILocked(void) {
	return JCGetBool(JCShared("SBLockScreenManager"), @selector(isUILocked), NO);
}

NSString *JCFrontmostBundleID(void) {
	id springBoard = JCSpringBoard();
	SEL frontmost = @selector(_accessibilityFrontMostApplication);
	if (JCResponds(springBoard, frontmost)) {
		NSString *bundleID = JCGet(JCGet(springBoard, frontmost), @selector(bundleIdentifier));
		return [bundleID isKindOfClass:NSString.class] && bundleID.length ? bundleID : nil;
	}
	return gTrackedFrontApp;
}

static void JCNoteFrontApp(NSString *bundleID) {
	gTrackedFrontApp = bundleID;
	if (!bundleID.length) return;
	if (!gRecentApps) gRecentApps = [NSMutableArray array];
	[gRecentApps removeObject:bundleID];
	[gRecentApps insertObject:bundleID atIndex:0];
	while (gRecentApps.count > 12) [gRecentApps removeLastObject];
}

NSString *JCPreviousAppBundleID(void) {
	NSString *frontmost = JCFrontmostBundleID();
	for (NSString *bundleID in gRecentApps) {
		if (![bundleID isEqualToString:frontmost]) return bundleID;
	}
	return nil;
}

void JCRememberHomeButtonActions(id actions) {
	if (actions) gHomeButtonActions = actions;
}

id JCHomeButtonActions(void) {
	id actions = gHomeButtonActions;
	if (actions) return actions;
	// SpringBoard -> SBHomeHardwareButton -> SBHomeHardwareButtonActions (instance variables in iOS 16).
	id springBoard = JCSpringBoard();
	id button = JCGet(springBoard, @selector(homeHardwareButton)) ?: JCIvar(springBoard, "_homeHardwareButton");
	actions = JCGet(button, @selector(buttonActions)) ?: JCIvar(button, "_buttonActions");
	gHomeButtonActions = actions;
	return actions;
}

id JCVolumeControl(void) {
	id springBoard = JCSpringBoard();
	return JCGet(springBoard, @selector(volumeControl)) ?: JCIvar(springBoard, "_volumeControl") ?: JCShared("SBVolumeControl");
}

%group SpringBoardState

%hook SpringBoard
- (void)frontDisplayDidChange:(id)display {
	%orig;
	Class applicationClass = objc_getClass("SBApplication");
	NSString *bundleID = applicationClass && [display isKindOfClass:applicationClass] ? JCGet(display, @selector(bundleIdentifier)) : nil;
	JCNoteFrontApp([bundleID isKindOfClass:NSString.class] ? bundleID : nil);
	JCCheckLockTransition();
}
%end

%end

%group LockScreen

%hook SBLockScreenManager
- (void)lockUIFromSource:(long long)source withOptions:(id)options {
	%orig;
	dispatch_async(dispatch_get_main_queue(), ^{
		JCCheckLockTransition();
	});
}
- (BOOL)unlockUIFromSource:(long long)source withOptions:(id)options {
	BOOL result = %orig;
	dispatch_async(dispatch_get_main_queue(), ^{
		JCCheckLockTransition();
	});
	return result;
}
%end

%end

void JCInstallSpringBoardHooks(void) {
	%init(SpringBoardState);
	if (objc_getClass("SBLockScreenManager")) %init(LockScreen);
}
