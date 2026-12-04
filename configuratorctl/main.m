// configuratorctl — Jax Configurator from a terminal (NewTerm, or SSH as mobile or root).
//
//   configuratorctl events | actions | list
//   configuratorctl send <event> [mode]
//   configuratorctl run <action>
//   configuratorctl assign <event> <mode> <action> [<action> ...]
//   configuratorctl clear <event> [mode]
//   configuratorctl check
//   configuratorctl register <email> <code> | unregister

#import <Foundation/Foundation.h>
#import <notify.h>
#import <stdio.h>
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"

static void JCPrint(FILE *stream, NSString *format, ...) NS_FORMAT_FUNCTION(2, 3);
static void JCPrint(FILE *stream, NSString *format, ...) {
	va_list arguments;
	va_start(arguments, format);
	NSString *text = [[NSString alloc] initWithFormat:format arguments:arguments];
	va_end(arguments);
	fprintf(stream, "%s\n", text.UTF8String);
}

static int JCUsage(void) {
	JCPrint(stderr, @"configuratorctl %@ — Jax Configurator from the command line\n"
		"\n"
		"  configuratorctl events                        list the events\n"
		"  configuratorctl actions                       list the actions\n"
		"  configuratorctl list                          show what's assigned\n"
		"  configuratorctl send <event> [mode]           do what the event would (mode: %@)\n"
		"  configuratorctl run <action>                  run an action now: flashlight, app:com.apple.camera, url:https://...\n"
		"  configuratorctl assign <event> <mode> <action> [<action> ...]\n"
		"                                         set the actions an event runs in a mode\n"
		"  configuratorctl clear <event> [mode]          remove an event's actions (in one mode, or all)\n"
		"  configuratorctl check                         ask SpringBoard which events and actions work on this iOS version\n"
		"  configuratorctl register <email> <code>       unlock the full version with a registration code\n"
		"  configuratorctl unregister                    go back to the free version, which runs one action",
		JC_VERSION, [[JCCatalog modes] componentsJoinedByString:@", "]);
	return 1;
}

static BOOL JCIsMode(NSString *mode) {
	return [[JCCatalog modes] containsObject:mode];
}

static BOOL JCCheckEvent(NSString *event) {
	if ([JCCatalog eventWithIdentifier:event]) return YES;
	JCPrint(stderr, @"configuratorctl: no event called \"%@\" (see configuratorctl events)", event);
	return NO;
}

static void JCWarnAboutAction(NSString *action) {
	NSString *identifier = [JCCatalog identifierOfAction:action];
	JCItem *item = [JCCatalog actionItemWithIdentifier:[identifier isEqualToString:@"ext"] ? action : identifier];
	if (!item) {
		JCPrint(stderr, @"configuratorctl: warning: no action called \"%@\" (see configuratorctl actions)", identifier);
	} else if (item.parameter != JCParameterNone && ![JCCatalog parameterOfAction:action].length) {
		JCPrint(stderr, @"configuratorctl: warning: \"%@\" needs something after a colon, e.g. %@:%@", identifier, identifier, item.parameter == JCParameterApp ? @"com.apple.camera" : item.placeholder);
	}
}

static int JCListItems(NSArray<JCItem *> *items, BOOL actions) {
	for (NSString *group in [JCCatalog groupsOfItems:items]) {
		JCPrint(stdout, @"%@", group);
		for (JCItem *item in [JCCatalog items:items inGroup:group]) {
			NSString *identifier = item.identifier;
			if (actions && item.parameter == JCParameterApp) identifier = [identifier stringByAppendingString:@":<bundle id>"];
			if (actions && item.parameter == JCParameterText) identifier = [identifier stringByAppendingString:@":<text>"];
			JCPrint(stdout, @"  %-30s %@", identifier.UTF8String, item.title);
		}
	}
	return 0;
}

// "home.double in anywhere: flashlight", for the free version's one action; nil when nothing is assigned.
static NSString *JCFreeAction(void) {
	NSDictionary *running = [JCLicense assignmentsThatRun:[JCSettings assignments] registered:NO];
	for (NSString *event in running) {
		for (NSString *mode in [JCCatalog modes]) {
			NSArray *actions = running[event][mode];
			if ([actions isKindOfClass:NSArray.class] && actions.count) return [NSString stringWithFormat:@"%@ in %@: %@", event, mode, actions.firstObject];
		}
	}
	return nil;
}

static int JCList(void) {
	NSDictionary *assignments = [JCSettings assignments];
	NSString *email = [JCLicense registeredEmail];
	if (email) {
		JCPrint(stdout, @"Registered to %@.", email);
	} else {
		JCPrint(stdout, @"Free version: one action runs (configuratorctl register <email> <code> unlocks the rest).");
	}
	if (!assignments.count) {
		JCPrint(stdout, @"Nothing is assigned.");
		return 0;
	}
	if (![JCSettings boolForKey:JCKeyEnabled fallback:YES]) JCPrint(stdout, @"(Jax Configurator is turned off in Settings.)");
	NSDictionary *running = [JCLicense assignmentsThatRun:assignments registered:email != nil];
	for (NSString *event in [assignments.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
		JCItem *item = [JCCatalog eventWithIdentifier:event];
		JCPrint(stdout, @"%@%@", event, item ? [NSString stringWithFormat:@" (%@: %@)", item.group, item.title] : @"");
		NSDictionary *byMode = assignments[event];
		if (![byMode isKindOfClass:NSDictionary.class]) continue;
		for (NSString *mode in [JCCatalog modes]) {
			NSArray *actions = byMode[mode];
			if (![actions isKindOfClass:NSArray.class] || !actions.count) continue;
			NSArray *runs = running[event][mode];
			NSUInteger runCount = [runs isKindOfClass:NSArray.class] ? runs.count : 0;
			NSString *note = runCount == actions.count ? @"" : runCount ? @"  (only the first runs: free version)" : @"  (doesn't run: free version)";
			JCPrint(stdout, @"  %-11s %@%@", mode.UTF8String, [actions componentsJoinedByString:@"  "], note);
		}
	}
	return 0;
}

static int JCCheckCompatibility(void) {
	dispatch_semaphore_t answered = dispatch_semaphore_create(0);
	int token = 0;
	notify_register_dispatch(JCNotifyReportReady, &token, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(int t) {
		dispatch_semaphore_signal(answered);
	});
	[JCSettings setObject:nil forKey:JCKeyReport];
	[JCSettings sendCommand:@{@"type": @"report"}];
	long timedOut = dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)));
	notify_cancel(token);
	if (timedOut) {
		JCPrint(stderr, @"configuratorctl: SpringBoard didn't answer. Is Jax Configurator loaded (not in Safe Mode, resprung since installing)?");
		return 1;
	}
	[JCSettings synchronize];
	NSDictionary *report = [JCSettings objectForKey:JCKeyReport];
	if (![report isKindOfClass:NSDictionary.class]) return 1;
	JCPrint(stdout, @"Jax Configurator %@ on iOS %@", report[@"version"], report[@"system"]);
	NSArray *parts = @[@[@"Events", [JCCatalog events], @"events"], @[@"Actions", [JCCatalog actions], @"actions"]];
	for (NSArray *part in parts) {
		NSDictionary *availability = report[part[2]];
		NSMutableArray *missing = [NSMutableArray array];
		NSArray<JCItem *> *items = part[1];
		for (JCItem *item in items) {
			if (![availability[item.identifier] boolValue]) [missing addObject:item.identifier];
		}
		JCPrint(stdout, @"%@: %lu of %lu available%@%@", part[0], (unsigned long)(items.count - missing.count), (unsigned long)items.count, missing.count ? @"; unavailable: " : @"", [missing componentsJoinedByString:@", "]);
	}
	return 0;
}

int main(int argc, char *argv[]) {
	@autoreleasepool {
		if (argc < 2) return JCUsage();
		NSMutableArray<NSString *> *arguments = [NSMutableArray array];
		for (int i = 1; i < argc; i++) [arguments addObject:@(argv[i])];
		NSString *command = arguments.firstObject;
		[arguments removeObjectAtIndex:0];

		if ([command isEqualToString:@"events"]) return JCListItems([JCCatalog events], NO);
		if ([command isEqualToString:@"actions"]) return JCListItems([JCCatalog actions], YES);
		if ([command isEqualToString:@"list"]) return JCList();
		if ([command isEqualToString:@"check"]) return JCCheckCompatibility();

		if ([command isEqualToString:@"send"]) {
			if (arguments.count < 1 || arguments.count > 2) return JCUsage();
			NSString *event = arguments[0];
			NSString *mode = arguments.count > 1 ? arguments[1] : nil;
			if (!JCCheckEvent(event)) return 1;
			if (mode && !JCIsMode(mode)) return JCUsage();
			NSMutableDictionary *message = [@{@"type": @"event", @"id": event} mutableCopy];
			if (mode) message[@"mode"] = mode;
			[JCSettings sendCommand:message];
			return 0;
		}

		if ([command isEqualToString:@"run"]) {
			if (arguments.count != 1) return JCUsage();
			JCWarnAboutAction(arguments[0]);
			[JCSettings sendCommand:@{@"type": @"action", @"id": arguments[0]}];
			return 0;
		}

		if ([command isEqualToString:@"assign"]) {
			if (arguments.count < 3) return JCUsage();
			NSString *event = arguments[0];
			NSString *mode = arguments[1];
			if (!JCCheckEvent(event)) return 1;
			if (!JCIsMode(mode)) return JCUsage();
			JCItem *item = [JCCatalog eventWithIdentifier:event];
			if (!(item.modes & [JCCatalog maskForMode:mode])) {
				JCPrint(stderr, @"configuratorctl: %@ can't be assigned in %@", event, mode);
				return 1;
			}
			NSArray *actions = [arguments subarrayWithRange:NSMakeRange(2, arguments.count - 2)];
			for (NSString *action in actions) JCWarnAboutAction(action);
			if (![JCLicense isRegistered]) {
				// The free version runs one action: refuse to assign more than that.
				NSMutableDictionary *after = [[JCSettings assignments] mutableCopy];
				NSMutableDictionary *byMode = [after[event] isKindOfClass:NSDictionary.class] ? [after[event] mutableCopy] : [NSMutableDictionary dictionary];
				byMode[mode] = actions;
				after[event] = byMode;
				if ([JCLicense numberOfActionsIn:after] > JCFreeActionLimit) {
					NSString *assigned = JCFreeAction();
					BOOL replacing = [assigned hasPrefix:[NSString stringWithFormat:@"%@ in %@:", event, mode]];
					if (assigned && !replacing) {
						JCPrint(stderr, @"configuratorctl: the free version runs one action, and %@ is assigned already. Clear it first (configuratorctl clear <event>), or unlock the full version: configuratorctl register <email> <code>", assigned);
					} else {
						JCPrint(stderr, @"configuratorctl: the free version runs one action. Unlock the full version to assign more: configuratorctl register <email> <code>");
					}
					return 1;
				}
			}
			[JCSettings setActions:actions forEvent:event mode:mode];
			[JCSettings postChanged];
			return 0;
		}

		if ([command isEqualToString:@"clear"]) {
			if (arguments.count < 1 || arguments.count > 2) return JCUsage();
			NSString *event = arguments[0];
			if (arguments.count == 2) {
				if (!JCIsMode(arguments[1])) return JCUsage();
				[JCSettings setActions:@[] forEvent:event mode:arguments[1]];
			} else {
				for (NSString *mode in [JCCatalog modes]) [JCSettings setActions:@[] forEvent:event mode:mode];
			}
			[JCSettings postChanged];
			return 0;
		}

		if ([command isEqualToString:@"register"]) {
			if (arguments.count != 2) return JCUsage();
			if (![JCLicense isPlausibleEmail:arguments[0]]) {
				JCPrint(stderr, @"configuratorctl: enter the email address the registration code was issued for.");
				return 1;
			}
			if (![JCLicense registerEmail:arguments[0] key:arguments[1]]) {
				JCPrint(stderr, @"configuratorctl: invalid registration code for this email address.");
				return 1;
			}
			JCPrint(stdout, @"Registration successful! You can now assign as many actions as you like.");
			return 0;
		}

		if ([command isEqualToString:@"unregister"]) {
			if (arguments.count) return JCUsage();
			[JCLicense removeRegistration];
			JCPrint(stdout, @"Back to the free version: one action runs.");
			return 0;
		}

		return JCUsage();
	}
}
