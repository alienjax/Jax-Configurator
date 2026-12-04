// Jax Configurator — events in, actions out.
//
// Every event source (buttons, gestures, system changes, extensions, configuratorctl) ends up in JCHandleEventInMode. It
// works out where the phone is (Lock Screen, an app, the Home Screen), looks up the actions assigned there — or under
// Anywhere when that place has none — and runs them on the next turn of the main run loop, after the hook that saw
// the event has returned. It answers YES when it ran something, which is the hook's cue to skip what iOS would
// normally do (open the App Switcher, start Siri, change the volume...).
//
// Unregistered, only the free version's one action is loaded (JCLicense decides which), so every other button and
// gesture keeps doing what iOS does.

#import "JCConfigurator.h"
#import <notify.h>

static BOOL gEnabled = YES;
static BOOL gHaptics = YES;
static BOOL gDiagnostics = NO;
static NSTimeInterval gHoldDuration = JCDefaultHoldDuration;
static NSDictionary *gAssignments;    // what runs: everything assigned, or the free version's one action
static NSDictionary *gAllAssignments; // everything assigned
static BOOL gRegistered;
static NSSet<NSString *> *gDisabledApps;
static CFAbsoluteTime gSuppressedUntil;
static NSMutableDictionary<NSString *, NSNumber *> *gExtensionTokens;

#pragma mark - Settings

static void JCLoadSettings(void) {
	[JCSettings synchronize];
	gEnabled = [JCSettings boolForKey:JCKeyEnabled fallback:YES];
	gHaptics = [JCSettings boolForKey:JCKeyHaptics fallback:YES];
	gDiagnostics = [JCSettings boolForKey:JCKeyDiagnostics fallback:NO];
	double hold = [JCSettings doubleForKey:JCKeyHoldDuration fallback:JCDefaultHoldDuration];
	gHoldDuration = MIN(MAX(hold, JCMinimumHoldDuration), JCMaximumHoldDuration);
	gAllAssignments = [JCSettings assignments];
	gRegistered = [JCLicense isRegistered];
	gAssignments = [JCLicense assignmentsThatRun:gAllAssignments registered:gRegistered];
	NSArray *disabled = [JCSettings objectForKey:JCKeyDisabledApps];
	gDisabledApps = [NSSet setWithArray:[disabled isKindOfClass:NSArray.class] ? disabled : @[]];
}

NSTimeInterval JCHoldDuration(void) {
	return gHoldDuration;
}

#pragma mark - Where the phone is

NSString *JCCurrentMode(NSString **frontmostBundleID) {
	if (frontmostBundleID) *frontmostBundleID = nil;
	if (JCIsUILocked()) return JCModeLockScreen;
	NSString *bundleID = JCFrontmostBundleID();
	if (frontmostBundleID) *frontmostBundleID = bundleID;
	return bundleID.length ? JCModeApp : JCModeHomeScreen;
}

static NSArray<NSString *> *JCActionsIn(NSDictionary *assignments, NSString *event, NSString *mode) {
	NSDictionary *byMode = event ? assignments[event] : nil;
	if (![byMode isKindOfClass:NSDictionary.class]) return nil;
	NSArray *actions = byMode[mode];
	if ([actions isKindOfClass:NSArray.class] && actions.count) return actions;
	actions = byMode[JCModeAnywhere];
	if ([actions isKindOfClass:NSArray.class] && actions.count) return actions;
	return nil;
}

static NSArray<NSString *> *JCActionsFor(NSString *event, NSString *mode) {
	return JCActionsIn(gAssignments, event, mode);
}

// Why an event that has actions assigned ran none of them, for Diagnostics and Run Now.
static NSString *JCWhyNothingRan(NSString *event, NSString *mode) {
	if (!gEnabled) return @"Jax Configurator is turned off";
	if (!gRegistered && JCActionsIn(gAllAssignments, event, mode).count) return @"not run: the free version runs one action";
	return nil;
}

BOOL JCIsEventAssigned(NSString *event) {
	if (!gEnabled) return NO;
	NSString *frontmost = nil;
	NSString *mode = JCCurrentMode(&frontmost);
	if (frontmost && [gDisabledApps containsObject:frontmost]) return NO;
	return JCActionsFor(event, mode).count > 0;
}

BOOL JCIsEventAssignedAnywhere(NSString *event) {
	if (!gEnabled || !event) return NO;
	NSDictionary *byMode = gAssignments[event];
	if (![byMode isKindOfClass:NSDictionary.class]) return NO;
	for (NSString *mode in byMode) {
		id actions = byMode[mode];
		if ([actions isKindOfClass:NSArray.class] && [actions count]) return YES;
	}
	return NO;
}

#pragma mark - Running events

static void JCTap(void) {
	static UIImpactFeedbackGenerator *generator;
	if (!generator) generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	[generator impactOccurred];
}

static NSString *JCDescribe(NSString *event, NSString *mode, NSArray<NSString *> *actions, NSString *note) {
	JCItem *item = [JCCatalog eventWithIdentifier:event];
	NSString *name = item ? [NSString stringWithFormat:@"%@: %@", item.group, item.title] : event;
	NSMutableArray *titles = [NSMutableArray array];
	for (NSString *action in actions) [titles addObject:[JCCatalog titleOfAction:action]];
	NSString *outcome = note ?: (titles.count ? [@"→ " stringByAppendingString:[titles componentsJoinedByString:@", "]] : @"nothing assigned here");
	return [NSString stringWithFormat:@"%@ (%@)\n%@", name, [JCCatalog titleForMode:mode], outcome];
}

BOOL JCHandleEventInMode(NSString *event, NSString *forcedMode) {
	if (!gEnabled || !event) return NO;
	NSString *frontmost = nil;
	NSString *mode = forcedMode ?: JCCurrentMode(&frontmost);
	if (!forcedMode && frontmost && [gDisabledApps containsObject:frontmost]) {
		if (gDiagnostics) JCToast(JCDescribe(event, mode, nil, [NSString stringWithFormat:@"ignored: turned off in %@", frontmost]));
		return NO;
	}
	NSArray<NSString *> *actions = [JCActionsFor(event, mode) copy];
	if (gDiagnostics) JCToast(JCDescribe(event, mode, actions, actions.count ? nil : JCWhyNothingRan(event, mode)));
	if (!actions.count) return NO;

	JCItem *item = [JCCatalog eventWithIdentifier:event];
	if (gHaptics && !item.quiet) JCTap();
	dispatch_async(dispatch_get_main_queue(), ^{
		for (NSString *action in actions) JCRunAction(action, event);
	});
	return YES;
}

BOOL JCHandleEvent(NSString *event) {
	return JCHandleEventInMode(event, nil);
}

#pragma mark - Pressing buttons ourselves

void JCWithoutEvents(void (^block)(void)) {
	// "Go Home" pressing the Home button shouldn't come back to us as a Home button press.
	gSuppressedUntil = MAX(gSuppressedUntil, CFAbsoluteTimeGetCurrent() + 0.8);
	block();
}

BOOL JCEventsSuppressed(void) {
	return CFAbsoluteTimeGetCurrent() < gSuppressedUntil;
}

#pragma mark - Extensions

static void JCRegisterExtensionEvents(void) {
	if (!gExtensionTokens) gExtensionTokens = [NSMutableDictionary dictionary];
	for (NSNumber *token in gExtensionTokens.allValues) notify_cancel(token.intValue);
	[gExtensionTokens removeAllObjects];
	for (JCItem *item in [JCCatalog events]) {
		if (!item.notification.length) continue;
		NSString *event = item.identifier;
		int token = 0;
		uint32_t status = notify_register_dispatch(item.notification.UTF8String, &token, dispatch_get_main_queue(), ^(int t) {
			JCHandleEvent(event);
		});
		if (status == NOTIFY_STATUS_OK) gExtensionTokens[event] = @(token);
	}
}

#pragma mark - Commands from Settings and configuratorctl

static NSDictionary *JCBuildReport(void) {
	NSMutableDictionary *events = [NSMutableDictionary dictionary];
	[events addEntriesFromDictionary:JCButtonEventsReport()];
	[events addEntriesFromDictionary:JCGestureEventsReport()];
	[events addEntriesFromDictionary:JCSystemEventsReport()];
	NSMutableDictionary *actions = [NSMutableDictionary dictionary];
	for (JCItem *item in [JCCatalog events]) {
		if (item.notification) events[item.identifier] = @YES;
	}
	for (JCItem *item in [JCCatalog actions]) actions[item.identifier] = @(JCActionIsAvailable(item.identifier));
	return @{
		@"events": events,
		@"actions": actions,
		@"system": UIDevice.currentDevice.systemVersion ?: @"",
		@"version": JC_VERSION,
		@"date": [NSDate date],
	};
}

static void JCHandleCommand(void) {
	[JCSettings synchronize];
	NSDictionary *command = [JCSettings objectForKey:JCKeyCommand];
	if (![command isKindOfClass:NSDictionary.class]) return;
	[JCSettings setObject:nil forKey:JCKeyCommand];

	NSString *type = command[@"type"];
	NSString *identifier = command[@"id"];
	NSString *mode = command[@"mode"];
	if (![type isKindOfClass:NSString.class]) return;
	if (![identifier isKindOfClass:NSString.class]) identifier = nil;
	if (![mode isKindOfClass:NSString.class] || !mode.length) mode = nil;

	if ([type isEqualToString:@"event"] && identifier) {
		if (!JCHandleEventInMode(identifier, mode) && !gDiagnostics) {
			NSString *where = mode ?: JCCurrentMode(NULL);
			JCToast(JCDescribe(identifier, where, nil, JCWhyNothingRan(identifier, where)));
		}
	} else if ([type isEqualToString:@"action"] && identifier) {
		JCRunAction(identifier, nil);
	} else if ([type isEqualToString:@"report"]) {
		[JCSettings setObject:JCBuildReport() forKey:JCKeyReport];
		notify_post(JCNotifyReportReady);
	}
}

#pragma mark - Start

static void JCSettingsChanged(void) {
	JCLoadSettings();
	[JCCatalog reloadExtensions];
	JCRegisterExtensionEvents();
	JCGesturesSettingsChanged();
	JCSystemMonitorsSettingsChanged();
}

void JCDispatcherStart(void) {
	JCLoadSettings();
	[JCCatalog reloadExtensions];
	JCRegisterExtensionEvents();

	int token = 0;
	notify_register_dispatch(JCNotifySettingsChanged, &token, dispatch_get_main_queue(), ^(int t) {
		JCSettingsChanged();
	});
	notify_register_dispatch(JCNotifyCommand, &token, dispatch_get_main_queue(), ^(int t) {
		JCHandleCommand();
	});
	JCLog(@"%@ loaded (%@): %lu events assigned", JC_VERSION, gRegistered ? @"registered" : @"free version", (unsigned long)gAssignments.count);
}
