// Jax Configurator Settings — the first page: on/off, registration, the four places to assign actions, options and tools.

#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <spawn.h>
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"
#import "JCLicense.h"
#import "JCPEventsController.h"
#import "JCPAppPickerController.h"
#import "JCPReportController.h"
#import "JCPRegistrationController.h"
#import "JCPAssignmentsController.h"

extern char **environ;

@interface JCPRootListController : PSListController
@end

@implementation JCPRootListController {
	NSString *_shownState; // registration and the free version's note as the page shows them, to notice changes
}

- (NSString *)freeVersionNote {
	NSString *note = @"The free version runs one action. A registration code unlocks as many as you like.";
	if ([JCLicense numberOfActionsIn:[JCSettings assignments]] > JCFreeActionLimit) {
		NSString *running = [JCPRegistrationController descriptionOfFreeAction];
		if (running) note = [note stringByAppendingFormat:@"\n\nOnly this one runs now: %@.", running];
	}
	return note;
}

- (NSString *)currentState {
	NSString *email = [JCLicense registeredEmail];
	return email ? [@"registered " stringByAppendingString:email] : [self freeVersionNote];
}

- (NSArray *)specifiers {
	if (!_specifiers) {
		NSMutableArray *specifiers = [NSMutableArray array];
		[JCSettings synchronize];
		NSString *registeredEmail = [JCLicense registeredEmail];
		_shownState = [self currentState];

		PSSpecifier *group = [PSSpecifier emptyGroupSpecifier];
		[group setProperty:@"Pick a button, gesture or event, then what it should do. Turned off, every button and gesture works as usual." forKey:@"footerText"];
		[specifiers addObject:group];
		[specifiers addObject:[self switchNamed:@"Enabled" key:JCKeyEnabled fallback:YES]];

		if (!registeredEmail) {
			group = [PSSpecifier groupSpecifierWithName:@"Free Version"];
			[group setProperty:[self freeVersionNote] forKey:@"footerText"];
			[specifiers addObject:group];
			[specifiers addObject:[PSSpecifier preferenceSpecifierNamed:@"Unlock Full Version" target:self set:nil get:nil detail:JCPRegistrationController.class cell:PSLinkCell edit:nil]];
		}

		group = [PSSpecifier groupSpecifierWithName:@"Assign Actions"];
		[group setProperty:@"What's assigned Anywhere also happens at the Home Screen, in apps and at the Lock Screen, wherever that place has nothing of its own for the same event." forKey:@"footerText"];
		[specifiers addObject:group];
		for (NSString *mode in [JCCatalog modes]) {
			PSSpecifier *link = [PSSpecifier preferenceSpecifierNamed:[JCCatalog titleForMode:mode] target:self set:nil get:nil detail:JCPEventsController.class cell:PSLinkCell edit:nil];
			[link setProperty:mode forKey:@"jrMode"];
			[link setProperty:[@"mode-" stringByAppendingString:mode] forKey:@"id"];
			[specifiers addObject:link];
		}
		[specifiers addObject:[PSSpecifier preferenceSpecifierNamed:@"All Assignments" target:self set:nil get:nil detail:JCPAssignmentsController.class cell:PSLinkCell edit:nil]];

		group = [PSSpecifier groupSpecifierWithName:@"Options"];
		[group setProperty:@"The slider is how long, in seconds, a volume button has to be held for Hold. Diagnostics shows a note at the top of the screen for every button press, gesture and event Jax Configurator sees, and what it ran." forKey:@"footerText"];
		[specifiers addObject:group];
		[specifiers addObject:[self switchNamed:@"Haptic Feedback" key:JCKeyHaptics fallback:YES]];
		PSSpecifier *hold = [PSSpecifier preferenceSpecifierNamed:@"Volume Hold Time" target:self set:@selector(setHoldDuration:specifier:) get:@selector(holdDuration:) detail:nil cell:PSSliderCell edit:nil];
		[hold setProperty:@(JCMinimumHoldDuration) forKey:@"min"];
		[hold setProperty:@(JCMaximumHoldDuration) forKey:@"max"];
		[hold setProperty:@YES forKey:@"showValue"];
		[specifiers addObject:hold];
		PSSpecifier *disabled = [PSSpecifier preferenceSpecifierNamed:@"Turned Off in Apps" target:self set:nil get:nil detail:JCPAppPickerController.class cell:PSLinkCell edit:nil];
		[specifiers addObject:disabled];
		[specifiers addObject:[self switchNamed:@"Diagnostics" key:JCKeyDiagnostics fallback:NO]];

		group = [PSSpecifier groupSpecifierWithName:@"Tools"];
		[group setProperty:@"Compatibility Check asks SpringBoard which events and actions work on this iOS version." forKey:@"footerText"];
		[specifiers addObject:group];
		PSSpecifier *report = [PSSpecifier preferenceSpecifierNamed:@"Compatibility Check" target:self set:nil get:nil detail:JCPReportController.class cell:PSLinkCell edit:nil];
		[specifiers addObject:report];
		PSSpecifier *respring = [PSSpecifier preferenceSpecifierNamed:@"Respring" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
		respring.buttonAction = @selector(respring:);
		[specifiers addObject:respring];
		PSSpecifier *reset = [PSSpecifier preferenceSpecifierNamed:@"Remove All Assignments" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
		reset.buttonAction = @selector(removeAllAssignments:);
		[reset setProperty:@YES forKey:@"isDestructive"];
		[specifiers addObject:reset];

		if (registeredEmail) {
			group = [PSSpecifier emptyGroupSpecifier];
			[group setProperty:[NSString stringWithFormat:@"Registered to %@.", registeredEmail] forKey:@"footerText"];
			[specifiers addObject:group];
			[specifiers addObject:[PSSpecifier preferenceSpecifierNamed:@"Registration" target:self set:nil get:nil detail:JCPRegistrationController.class cell:PSLinkCell edit:nil]];
		}

		group = [PSSpecifier emptyGroupSpecifier];
		[group setProperty:[NSString stringWithFormat:@"Jax Configurator %@ by alienjax.\nInspired by Activator by Ryan Petrich; none of its code is used.", JC_VERSION] forKey:@"footerText"];
		[group setProperty:@1 forKey:@"footerAlignment"]; // centered
		[specifiers addObject:group];

		_specifiers = specifiers;
	}
	return _specifiers;
}

// Coming back from Registration, or from assigning actions: show the registration as it is now.
- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self reloadIfRegistrationChanged];
}

- (void)reloadIfRegistrationChanged {
	if (!_specifiers) return;
	[JCSettings synchronize];
	if ([[self currentState] isEqualToString:_shownState]) return;
	_specifiers = nil;
	[self reloadSpecifiers];
}

- (PSSpecifier *)switchNamed:(NSString *)name key:(NSString *)key fallback:(BOOL)fallback {
	PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:name target:self set:@selector(setSwitchValue:specifier:) get:@selector(switchValue:) detail:nil cell:PSSwitchCell edit:nil];
	[specifier setProperty:key forKey:@"key"];
	[specifier setProperty:@(fallback) forKey:@"default"];
	return specifier;
}

- (id)switchValue:(PSSpecifier *)specifier {
	NSString *key = [specifier propertyForKey:@"key"];
	BOOL fallback = [[specifier propertyForKey:@"default"] boolValue];
	return @([JCSettings boolForKey:key fallback:fallback]);
}

- (void)setSwitchValue:(id)value specifier:(PSSpecifier *)specifier {
	[JCSettings setObject:@([value boolValue]) forKey:[specifier propertyForKey:@"key"]];
	[JCSettings postChanged];
}

- (id)holdDuration:(PSSpecifier *)specifier {
	return @([JCSettings doubleForKey:JCKeyHoldDuration fallback:JCDefaultHoldDuration]);
}

- (void)setHoldDuration:(id)value specifier:(PSSpecifier *)specifier {
	double seconds = round([value doubleValue] * 20) / 20; // steps of 0.05 s
	[JCSettings setObject:@(seconds) forKey:JCKeyHoldDuration];
	[JCSettings postChanged];
}

- (void)respring:(PSSpecifier *)specifier {
	[JCSettings sendCommand:@{@"type": @"action", @"id": @"respring"}];
	// If SpringBoard didn't pick the command up (the tweak isn't loaded, e.g. in Safe Mode), restart it directly.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[JCSettings synchronize];
		NSDictionary *pending = [JCSettings objectForKey:JCKeyCommand];
		if (![pending isKindOfClass:NSDictionary.class] || ![pending[@"id"] isEqual:@"respring"]) return;
		[JCSettings setObject:nil forKey:JCKeyCommand];
		NSString *killall = [JCCatalog jailbreakPath:@"/usr/bin/killall"];
		if (![[NSFileManager defaultManager] isExecutableFileAtPath:killall]) return;
		pid_t pid;
		char *argv[] = {(char *)"killall", (char *)"-9", (char *)"SpringBoard", NULL};
		posix_spawn(&pid, killall.fileSystemRepresentation, NULL, NULL, argv, environ);
	});
}

- (void)removeAllAssignments:(PSSpecifier *)specifier {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Remove All Assignments?" message:@"Every button, gesture and event goes back to what iOS does on its own." preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Remove All" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
		[JCSettings setObject:nil forKey:JCKeyAssignments];
		[JCSettings postChanged];
		[self reloadIfRegistrationChanged];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end
