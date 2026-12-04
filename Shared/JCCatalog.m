#import "JCCatalog.h"
#import "JCShared.h"

@implementation JCItem
@end

static NSArray<JCItem *> *gBuiltInEvents;
static NSArray<JCItem *> *gBuiltInActions;
static NSArray<JCItem *> *gExtensionEvents;
static NSArray<JCItem *> *gExtensionActions;
static NSDictionary<NSString *, JCItem *> *gEventIndex;
static NSDictionary<NSString *, JCItem *> *gActionIndex;

static JCItem *JCEvent(NSMutableArray *list, NSString *group, NSString *identifier, NSString *title, JCModeMask modes, NSString *note) {
	JCItem *item = [JCItem new];
	item.identifier = identifier;
	item.title = title;
	item.group = group;
	item.modes = modes;
	item.note = note;
	[list addObject:item];
	return item;
}

static JCItem *JCAction(NSMutableArray *list, NSString *group, NSString *identifier, NSString *title, NSString *note) {
	JCItem *item = [JCItem new];
	item.identifier = identifier;
	item.title = title;
	item.group = group;
	item.note = note;
	item.modes = JCModeMaskAll;
	[list addObject:item];
	return item;
}

static void JCBuildBuiltIns(void) {
	NSMutableArray *events = [NSMutableArray array];
	const JCModeMask all = JCModeMaskAll;
	const JCModeMask home = JCModeMaskAnywhere | JCModeMaskHomeScreen;
	const JCModeMask anywhere = JCModeMaskAnywhere;

	NSString *group = @"Home Button";
	JCEvent(events, group, @"home.single", @"Single Press", all, @"Takes over going Home (and pressing to unlock at the Lock Screen) wherever it's assigned.");
	JCEvent(events, group, @"home.double", @"Double Press", all, @"Takes over the App Switcher.");
	JCEvent(events, group, @"home.triple", @"Triple Press", all, @"iOS only listens for a triple press while an Accessibility Shortcut is set (Settings › Accessibility › Accessibility Shortcut).");
	JCEvent(events, group, @"home.hold", @"Hold", all, @"Takes over Siri.");

	group = @"Side Button";
	JCEvent(events, group, @"side.hold", @"Hold", all, @"Takes over the power-off slider. While it's assigned, turn the phone off from Settings › General › Shut Down.");

	group = @"Volume Buttons";
	JCEvent(events, group, @"volup.press", @"Volume Up: Press", all, @"Takes over turning the volume up.");
	JCEvent(events, group, @"volup.double", @"Volume Up: Double Press", all, nil);
	JCEvent(events, group, @"volup.hold", @"Volume Up: Hold", all, nil);
	JCEvent(events, group, @"voldown.press", @"Volume Down: Press", all, @"Takes over turning the volume down.");
	JCEvent(events, group, @"voldown.double", @"Volume Down: Double Press", all, nil);
	JCEvent(events, group, @"voldown.hold", @"Volume Down: Hold", all, nil);
	JCEvent(events, group, @"volboth.press", @"Up and Down Together", all, nil);

	group = @"Status Bar";
	JCEvent(events, group, @"statusbar.tap", @"Tap", all, @"Takes over scrolling to the top in apps.");
	JCEvent(events, group, @"statusbar.double", @"Double Tap", all, @"In apps, a single tap's scroll to the top then waits a moment, in case a second tap follows.");
	JCEvent(events, group, @"statusbar.hold", @"Hold", all, nil);
	JCEvent(events, group, @"statusbar.left", @"Swipe Left", all, nil);
	JCEvent(events, group, @"statusbar.right", @"Swipe Right", all, nil);

	group = @"Home Screen";
	JCEvent(events, group, @"homescreen.doubletap", @"Double Tap Empty Space", home, nil);
	JCEvent(events, group, @"homescreen.pinch", @"Pinch In", home, nil);
	JCEvent(events, group, @"homescreen.spread", @"Pinch Out", home, nil);

	group = @"Motion";
	JCEvent(events, group, @"motion.shake", @"Shake", all, @"The motion sensor is only watched while the screen is on and Shake is assigned.");

	group = @"Lock & Screen";
	JCEvent(events, group, @"device.locked", @"Device Locked", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"device.unlocked", @"Device Unlocked", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"screen.on", @"Screen Turned On", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"screen.off", @"Screen Turned Off", anywhere, nil).quiet = YES;

	group = @"Power & Audio";
	JCEvent(events, group, @"power.connected", @"Charger Connected", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"power.disconnected", @"Charger Disconnected", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"headphones.connected", @"Headphones Connected", anywhere, @"Wired headphones, AirPods or other Bluetooth audio.").quiet = YES;
	JCEvent(events, group, @"headphones.disconnected", @"Headphones Disconnected", anywhere, @"Wired headphones, AirPods or other Bluetooth audio.").quiet = YES;
	JCEvent(events, group, @"ringer.silent", @"Ring/Silent Switch: Silent", anywhere, nil).quiet = YES;
	JCEvent(events, group, @"ringer.ring", @"Ring/Silent Switch: Ring", anywhere, nil).quiet = YES;

	NSMutableArray *actions = [NSMutableArray array];
	group = @"System";
	JCAction(actions, group, @"home", @"Go Home", nil);
	JCAction(actions, group, @"lock", @"Lock Device", nil);
	JCAction(actions, group, @"switcher", @"App Switcher", nil);
	JCAction(actions, group, @"controlcenter", @"Control Center", nil);
	JCAction(actions, group, @"notificationcenter", @"Notification Center", nil);
	JCAction(actions, group, @"siri", @"Siri", nil);
	JCAction(actions, group, @"screenshot", @"Take Screenshot", nil);
	JCAction(actions, group, @"respring", @"Respring", nil);
	JCAction(actions, group, @"nothing", @"Do Nothing", @"Stops the button or gesture from doing its usual thing.");

	group = @"Toggles";
	JCAction(actions, group, @"flashlight", @"Flashlight", nil);
	JCAction(actions, group, @"wifi", @"Wi-Fi", nil);
	JCAction(actions, group, @"bluetooth", @"Bluetooth", nil);
	JCAction(actions, group, @"airplane", @"Airplane Mode", nil);
	JCAction(actions, group, @"rotationlock", @"Rotation Lock", nil);
	JCAction(actions, group, @"dnd", @"Do Not Disturb", nil);
	JCAction(actions, group, @"lowpower", @"Low Power Mode", nil);
	JCAction(actions, group, @"darkmode", @"Dark Mode", nil);

	group = @"Media";
	JCAction(actions, group, @"playpause", @"Play/Pause", nil);
	JCAction(actions, group, @"nexttrack", @"Next Track", nil);
	JCAction(actions, group, @"previoustrack", @"Previous Track", nil);
	JCAction(actions, group, @"volumeup", @"Volume Up", nil);
	JCAction(actions, group, @"volumedown", @"Volume Down", nil);

	group = @"Screen";
	JCAction(actions, group, @"brightnessup", @"Brightness Up", nil);
	JCAction(actions, group, @"brightnessdown", @"Brightness Down", nil);

	group = @"Scrolling";
	JCAction(actions, group, @"scrolltop", @"Scroll to Top", @"The app in front goes back to the top of the page, like tapping the status bar.");
	JCAction(actions, group, @"scrolldown", @"Scroll to Bottom", @"The app in front goes all the way to the bottom of the page.");

	group = @"Apps";
	JCAction(actions, group, @"app", @"Open App…", nil).parameter = JCParameterApp;
	JCAction(actions, group, @"lastapp", @"Previous App", @"Opens the app you used before this one.");
	JCAction(actions, group, @"closeapp", @"Close Current App", nil);
	JCAction(actions, group, @"quitall", @"Quit All Apps", @"Leaves the app that's playing audio running.");

	group = @"Custom";
	JCItem *item = JCAction(actions, group, @"url", @"Open URL…", nil);
	item.parameter = JCParameterText;
	item.prompt = @"Any URL an app or Settings can open.";
	item.placeholder = @"https://… or prefs:root=WIFI";
	item = JCAction(actions, group, @"shortcut", @"Run Shortcut…", nil);
	item.parameter = JCParameterText;
	item.prompt = @"The name of a shortcut in the Shortcuts app.";
	item.placeholder = @"Shortcut name";
	item = JCAction(actions, group, @"command", @"Run Command…", nil);
	item.parameter = JCParameterText;
	item.prompt = @"Runs with /bin/sh as the mobile user, without a terminal.";
	item.placeholder = @"e.g. uiopen https://example.com";
	item = JCAction(actions, group, @"notify", @"Post Darwin Notification…", nil);
	item.parameter = JCParameterText;
	item.prompt = @"Other tweaks can listen for it with notify_register_dispatch.";
	item.placeholder = @"com.example.notification";

	gBuiltInEvents = [events copy];
	gBuiltInActions = [actions copy];
}

static void JCIndex(void) {
	NSMutableDictionary *events = [NSMutableDictionary dictionary];
	for (JCItem *item in [gBuiltInEvents arrayByAddingObjectsFromArray:gExtensionEvents ?: @[]]) events[item.identifier] = item;
	NSMutableDictionary *actions = [NSMutableDictionary dictionary];
	for (JCItem *item in [gBuiltInActions arrayByAddingObjectsFromArray:gExtensionActions ?: @[]]) actions[item.identifier] = item;
	gEventIndex = [events copy];
	gActionIndex = [actions copy];
}

static void JCLoad(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		if (!gBuiltInEvents) JCBuildBuiltIns();
		if (!gEventIndex) [JCCatalog reloadExtensions];
	});
}

static JCModeMask JCMaskFromNames(id names) {
	if (![names isKindOfClass:NSArray.class] || [names count] == 0) return JCModeMaskAll;
	JCModeMask mask = 0;
	for (id name in names) {
		if ([name isKindOfClass:NSString.class]) mask |= [JCCatalog maskForMode:name];
	}
	return mask ?: JCModeMaskAll;
}

static NSString *JCString(id value) {
	return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

@implementation JCCatalog

+ (NSArray<NSString *> *)modes {
	return @[JCModeAnywhere, JCModeHomeScreen, JCModeApp, JCModeLockScreen];
}

+ (NSString *)titleForMode:(NSString *)mode {
	if ([mode isEqualToString:JCModeHomeScreen]) return @"At Home Screen";
	if ([mode isEqualToString:JCModeApp]) return @"In Apps";
	if ([mode isEqualToString:JCModeLockScreen]) return @"At Lock Screen";
	return @"Anywhere";
}

+ (JCModeMask)maskForMode:(NSString *)mode {
	if ([mode isEqualToString:JCModeHomeScreen]) return JCModeMaskHomeScreen;
	if ([mode isEqualToString:JCModeApp]) return JCModeMaskApp;
	if ([mode isEqualToString:JCModeLockScreen]) return JCModeMaskLockScreen;
	if ([mode isEqualToString:JCModeAnywhere]) return JCModeMaskAnywhere;
	return 0;
}

+ (NSArray<JCItem *> *)events {
	JCLoad();
	return [gBuiltInEvents arrayByAddingObjectsFromArray:gExtensionEvents ?: @[]];
}

+ (NSArray<JCItem *> *)actions {
	JCLoad();
	return [gBuiltInActions arrayByAddingObjectsFromArray:gExtensionActions ?: @[]];
}

+ (JCItem *)eventWithIdentifier:(NSString *)identifier {
	JCLoad();
	return identifier ? gEventIndex[identifier] : nil;
}

+ (JCItem *)actionItemWithIdentifier:(NSString *)identifier {
	JCLoad();
	return identifier ? gActionIndex[identifier] : nil;
}

+ (NSArray<NSString *> *)groupsOfItems:(NSArray<JCItem *> *)items {
	NSMutableArray *groups = [NSMutableArray array];
	for (JCItem *item in items) {
		if (item.group && ![groups containsObject:item.group]) [groups addObject:item.group];
	}
	return groups;
}

+ (NSArray<JCItem *> *)items:(NSArray<JCItem *> *)items inGroup:(NSString *)group {
	NSMutableArray *result = [NSMutableArray array];
	for (JCItem *item in items) {
		if ([item.group isEqualToString:group]) [result addObject:item];
	}
	return result;
}

+ (NSString *)noteForGroup:(NSString *)group {
	if ([group isEqualToString:@"Volume Buttons"]) {
		return @"While a volume event is assigned, a short press changes the volume when you let go of the button rather than when you press it. Holding still keeps changing the volume unless Hold is assigned.";
	}
	if ([group isEqualToString:@"Home Screen"]) return @"Only on the Home Screen pages, not inside folders.";
	if ([group isEqualToString:@"Status Bar"]) return @"Works on the Home Screen, in apps and on the Lock Screen.";
	return nil;
}

+ (NSString *)identifierOfAction:(NSString *)action {
	NSRange colon = [action rangeOfString:@":"];
	return colon.location == NSNotFound ? action : [action substringToIndex:colon.location];
}

+ (NSString *)parameterOfAction:(NSString *)action {
	NSRange colon = [action rangeOfString:@":"];
	return colon.location == NSNotFound ? nil : [action substringFromIndex:colon.location + 1];
}

+ (NSString *)actionWithIdentifier:(NSString *)identifier parameter:(NSString *)parameter {
	return parameter.length ? [NSString stringWithFormat:@"%@:%@", identifier, parameter] : identifier;
}

+ (NSString *)titleOfAction:(NSString *)action {
	NSString *identifier = [self identifierOfAction:action];
	NSString *parameter = [self parameterOfAction:action];
	if ([identifier isEqualToString:@"ext"]) {
		JCItem *item = [self actionItemWithIdentifier:action];
		return item.title ?: parameter;
	}
	if (!parameter.length) return [self actionItemWithIdentifier:identifier].title ?: identifier;
	if ([identifier isEqualToString:@"app"]) return [@"Open " stringByAppendingString:parameter];
	if ([identifier isEqualToString:@"url"]) return [@"Open " stringByAppendingString:parameter];
	if ([identifier isEqualToString:@"shortcut"]) return [NSString stringWithFormat:@"Run “%@”", parameter];
	if ([identifier isEqualToString:@"command"]) {
		NSString *shown = parameter.length > 40 ? [[parameter substringToIndex:39] stringByAppendingString:@"…"] : parameter;
		return [@"Run " stringByAppendingString:shown];
	}
	if ([identifier isEqualToString:@"notify"]) return [@"Post " stringByAppendingString:parameter];
	return action;
}

+ (NSString *)jailbreakPath:(NSString *)path {
	static NSString *root;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		root = [[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"] ? @"/var/jb" : @"";
	});
	return [root stringByAppendingString:path];
}

+ (NSString *)extensionsDirectory {
	return [self jailbreakPath:@"/Library/JaxConfigurator/Extensions"];
}

+ (void)reloadExtensions {
	if (!gBuiltInEvents) JCBuildBuiltIns();
	NSMutableArray *events = [NSMutableArray array];
	NSMutableArray *actions = [NSMutableArray array];
	NSString *directory = [self extensionsDirectory];
	NSArray *files = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:nil] sortedArrayUsingSelector:@selector(compare:)];
	for (NSString *file in files) {
		if (![file.pathExtension isEqualToString:@"plist"]) continue;
		NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:[directory stringByAppendingPathComponent:file]];
		if (![plist isKindOfClass:NSDictionary.class]) continue;
		NSString *group = JCString(plist[@"group"]) ?: file.stringByDeletingPathExtension;
		id list = plist[@"actions"];
		for (NSDictionary *entry in [list isKindOfClass:NSArray.class] ? list : @[]) {
			if (![entry isKindOfClass:NSDictionary.class]) continue;
			NSString *identifier = JCString(entry[@"id"]);
			NSString *notification = JCString(entry[@"notification"]);
			if (!identifier || !notification) continue;
			JCItem *item = JCAction(actions, group, [@"ext:" stringByAppendingString:identifier], JCString(entry[@"title"]) ?: identifier, JCString(entry[@"note"]));
			item.notification = notification;
		}
		list = plist[@"events"];
		for (NSDictionary *entry in [list isKindOfClass:NSArray.class] ? list : @[]) {
			if (![entry isKindOfClass:NSDictionary.class]) continue;
			NSString *identifier = JCString(entry[@"id"]);
			NSString *notification = JCString(entry[@"notification"]);
			if (!identifier || !notification) continue;
			JCItem *item = JCEvent(events, group, [@"ext:" stringByAppendingString:identifier], JCString(entry[@"title"]) ?: identifier, JCMaskFromNames(entry[@"modes"]), JCString(entry[@"note"]));
			item.notification = notification;
		}
	}
	gExtensionEvents = [events copy];
	gExtensionActions = [actions copy];
	JCIndex();
}

@end
