#import "JCSettings.h"
#import "JCShared.h"
#import <notify.h>
#import <unistd.h>

// configuratorctl may run as root over SSH; the settings always belong to the mobile user.
static CFStringRef JCUser(void) {
	return geteuid() == 0 ? CFSTR("mobile") : kCFPreferencesCurrentUser;
}

@implementation JCSettings

+ (void)synchronize {
	CFPreferencesSynchronize((__bridge CFStringRef)JCDomain, JCUser(), kCFPreferencesAnyHost);
}

+ (id)objectForKey:(NSString *)key {
	return CFBridgingRelease(CFPreferencesCopyValue((__bridge CFStringRef)key, (__bridge CFStringRef)JCDomain, JCUser(), kCFPreferencesAnyHost));
}

+ (void)setObject:(id)object forKey:(NSString *)key {
	CFPreferencesSetValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)object, (__bridge CFStringRef)JCDomain, JCUser(), kCFPreferencesAnyHost);
	[self synchronize];
}

+ (BOOL)boolForKey:(NSString *)key fallback:(BOOL)fallback {
	id value = [self objectForKey:key];
	return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}

+ (double)doubleForKey:(NSString *)key fallback:(double)fallback {
	id value = [self objectForKey:key];
	return [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : fallback;
}

+ (NSDictionary *)assignments {
	NSDictionary *assignments = [self objectForKey:JCKeyAssignments];
	return [assignments isKindOfClass:NSDictionary.class] ? assignments : @{};
}

+ (NSArray<NSString *> *)actionsForEvent:(NSString *)event mode:(NSString *)mode {
	NSDictionary *byMode = [self assignments][event];
	NSArray *actions = [byMode isKindOfClass:NSDictionary.class] ? byMode[mode] : nil;
	return [actions isKindOfClass:NSArray.class] ? actions : @[];
}

+ (void)setActions:(NSArray<NSString *> *)actions forEvent:(NSString *)event mode:(NSString *)mode {
	NSMutableDictionary *assignments = [[self assignments] mutableCopy];
	NSMutableDictionary *byMode = [assignments[event] isKindOfClass:NSDictionary.class] ? [assignments[event] mutableCopy] : [NSMutableDictionary dictionary];
	if (actions.count) {
		byMode[mode] = [actions copy];
	} else {
		[byMode removeObjectForKey:mode];
	}
	if (byMode.count) {
		assignments[event] = byMode;
	} else {
		[assignments removeObjectForKey:event];
	}
	[self setObject:assignments forKey:JCKeyAssignments];
}

+ (NSUInteger)numberOfAssignmentsInMode:(NSString *)mode {
	NSUInteger count = 0;
	NSDictionary *assignments = [self assignments];
	for (NSString *event in assignments) {
		NSDictionary *byMode = assignments[event];
		if ([byMode isKindOfClass:NSDictionary.class] && [byMode[mode] isKindOfClass:NSArray.class] && [byMode[mode] count]) count++;
	}
	return count;
}

+ (void)postChanged {
	notify_post(JCNotifySettingsChanged);
}

+ (void)sendCommand:(NSDictionary *)command {
	NSMutableDictionary *withNonce = [command mutableCopy];
	withNonce[@"nonce"] = [NSUUID UUID].UUIDString;
	[self setObject:withNonce forKey:JCKeyCommand];
	notify_post(JCNotifyCommand);
}

@end
