#import "JCLicense.h"
#import "JCLicenseCore.h"
#import "JCShared.h"
#import "JCCatalog.h"
#import "JCSettings.h"

// The 32-byte secret is kept out of git, so it can't end up in a public repository. See Registration in README.md.
#if __has_include("JCLicenseSecret.h")
#import "JCLicenseSecret.h"
#else
#error "Shared/JCLicenseSecret.h is missing. It holds the secret registration codes are made with: see Registration in README.md."
#endif

@implementation JCLicense

#pragma mark - Codes

+ (NSString *)normalizedEmail:(NSString *)email {
	if (![email isKindOfClass:NSString.class]) return @"";
	return [email stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
}

+ (BOOL)isPlausibleEmail:(NSString *)email {
	NSString *mail = [self normalizedEmail:email];
	if ([mail rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) return NO;
	NSRange at = [mail rangeOfString:@"@"];
	if (at.location == NSNotFound || at.location == 0) return NO;
	NSString *domain = [mail substringFromIndex:NSMaxRange(at)];
	if ([domain rangeOfString:@"@"].location != NSNotFound) return NO;
	NSRange dot = [domain rangeOfString:@"." options:NSBackwardsSearch];
	return dot.location != NSNotFound && dot.location > 0 && NSMaxRange(dot) < domain.length;
}

+ (NSString *)normalizedKey:(NSString *)key {
	if (![key isKindOfClass:NSString.class]) return @"";
	NSString *compact = [[key.uppercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
	NSString *prefix = @JCLicenseKeyPrefix;
	if (![compact hasPrefix:prefix]) return compact;
	NSString *body = [compact substringFromIndex:prefix.length];
	body = [body stringByReplacingOccurrencesOfString:@"O" withString:@"0"];
	body = [body stringByReplacingOccurrencesOfString:@"I" withString:@"1"];
	body = [body stringByReplacingOccurrencesOfString:@"L" withString:@"1"];
	return [prefix stringByAppendingString:body];
}

// The code for an email address, or nil when it doesn't look like one.
static NSString *JCLicenseKeyForEmail(NSString *email) {
	if (![JCLicense isPlausibleEmail:email]) return nil;
	char body[JCLicenseBodyLength + 1];
	if (!JCLicenseMakeBody(JCLicenseSecret, sizeof(JCLicenseSecret), [JCLicense normalizedEmail:email].UTF8String, body)) return nil;
	return [@JCLicenseKeyPrefix stringByAppendingString:@(body)];
}

+ (BOOL)isKey:(NSString *)key validForEmail:(NSString *)email {
	NSString *entered = [self normalizedKey:key];
	if (entered.length != JCLicenseKeyLength || ![entered hasPrefix:@JCLicenseKeyPrefix]) return NO;
	NSString *expected = JCLicenseKeyForEmail(email);
	return expected && JCLicenseSameKey(expected.UTF8String, entered.UTF8String);
}

#pragma mark - The saved registration

+ (NSString *)registeredEmail {
	NSString *email = [JCSettings objectForKey:JCKeyLicenseEmail];
	NSString *key = [JCSettings objectForKey:JCKeyLicenseKey];
	if (![email isKindOfClass:NSString.class] || ![key isKindOfClass:NSString.class]) return nil;
	return [self isKey:key validForEmail:email] ? [self normalizedEmail:email] : nil;
}

+ (BOOL)isRegistered {
	return [self registeredEmail] != nil;
}

+ (BOOL)registerEmail:(NSString *)email key:(NSString *)key {
	if (![self isKey:key validForEmail:email]) return NO;
	[JCSettings setObject:[self normalizedEmail:email] forKey:JCKeyLicenseEmail];
	[JCSettings setObject:[self normalizedKey:key] forKey:JCKeyLicenseKey];
	[JCSettings postChanged];
	return YES;
}

+ (void)removeRegistration {
	[JCSettings setObject:nil forKey:JCKeyLicenseEmail];
	[JCSettings setObject:nil forKey:JCKeyLicenseKey];
	[JCSettings postChanged];
}

#pragma mark - The free version's limit

// Built-in events in the order Settings lists them, then any others (extensions' events, or ones from an older version)
// alphabetically, so SpringBoard, Settings and configuratorctl always agree on which action comes first.
static NSArray<NSString *> *JCEventsInOrder(NSDictionary *assignments) {
	NSMutableArray<NSString *> *ordered = [NSMutableArray array];
	for (JCItem *item in [JCCatalog events]) {
		if (![item.identifier hasPrefix:@"ext:"] && assignments[item.identifier]) [ordered addObject:item.identifier];
	}
	NSMutableArray<NSString *> *others = [NSMutableArray array];
	for (id event in assignments) {
		if ([event isKindOfClass:NSString.class] && ![ordered containsObject:event]) [others addObject:event];
	}
	[ordered addObjectsFromArray:[others sortedArrayUsingSelector:@selector(compare:)]];
	return ordered;
}

static NSArray *JCActionsIn(NSDictionary *assignments, NSString *event, NSString *mode) {
	NSDictionary *byMode = assignments[event];
	NSArray *actions = [byMode isKindOfClass:NSDictionary.class] ? byMode[mode] : nil;
	return [actions isKindOfClass:NSArray.class] ? actions : @[];
}

+ (NSUInteger)numberOfActionsIn:(NSDictionary *)assignments {
	if (![assignments isKindOfClass:NSDictionary.class]) return 0;
	NSUInteger count = 0;
	for (id event in assignments) {
		if (![event isKindOfClass:NSString.class]) continue;
		for (NSString *mode in [JCCatalog modes]) count += JCActionsIn(assignments, event, mode).count;
	}
	return count;
}

+ (NSDictionary *)assignmentsThatRun:(NSDictionary *)assignments registered:(BOOL)registered {
	if (![assignments isKindOfClass:NSDictionary.class]) return @{};
	if (registered) return assignments;
	NSMutableDictionary *kept = [NSMutableDictionary dictionary];
	NSUInteger left = JCFreeActionLimit;
	NSArray<NSString *> *events = JCEventsInOrder(assignments);
	for (NSString *mode in [JCCatalog modes]) {
		for (NSString *event in events) {
			if (!left) return kept;
			NSArray *actions = JCActionsIn(assignments, event, mode);
			if (!actions.count) continue;
			NSArray *taken = [actions subarrayWithRange:NSMakeRange(0, MIN(left, actions.count))];
			left -= taken.count;
			NSMutableDictionary *byMode = [kept[event] mutableCopy] ?: [NSMutableDictionary dictionary];
			byMode[mode] = taken;
			kept[event] = byMode;
		}
	}
	return kept;
}

@end
