#import "JCPApps.h"
#import "JCCatalog.h"
#import <objc/runtime.h>
#import <objc/message.h>

@protocol JCPApplicationProxy <NSObject> // LSApplicationProxy (CoreServices)
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSArray *)appTags;
- (BOOL)isLaunchProhibited;
@end

@interface UIImage (JCPPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleIdentifier format:(int)format scale:(CGFloat)scale;
@end

@implementation JCPApp
@end

static NSCache<NSString *, UIImage *> *gIcons;
static NSMutableDictionary<NSString *, NSString *> *gNames;

@implementation JCPApps

+ (id)workspace {
	Class workspaceClass = objc_getClass("LSApplicationWorkspace");
	SEL defaultWorkspace = @selector(defaultWorkspace);
	return [workspaceClass respondsToSelector:defaultWorkspace] ? ((id (*)(Class, SEL))objc_msgSend)(workspaceClass, defaultWorkspace) : nil;
}

+ (NSArray<JCPApp *> *)installedApps {
	static NSArray<JCPApp *> *apps;
	@synchronized (self) {
		if (apps) return apps;
		id workspace = [self workspace];
		NSArray *proxies = nil;
		for (NSString *name in @[@"allInstalledApplications", @"allApplications"]) {
			SEL selector = NSSelectorFromString(name);
			if ([workspace respondsToSelector:selector]) {
				proxies = ((id (*)(id, SEL))objc_msgSend)(workspace, selector);
				break;
			}
		}
		NSMutableArray<JCPApp *> *list = [NSMutableArray array];
		NSMutableSet *seen = [NSMutableSet set];
		for (id<JCPApplicationProxy> proxy in [proxies isKindOfClass:NSArray.class] ? proxies : @[]) {
			NSString *bundleID = [proxy respondsToSelector:@selector(applicationIdentifier)] ? [proxy applicationIdentifier] : nil;
			NSString *name = [proxy respondsToSelector:@selector(localizedName)] ? [proxy localizedName] : nil;
			if (![bundleID isKindOfClass:NSString.class] || !bundleID.length || [seen containsObject:bundleID]) continue;
			if (![name isKindOfClass:NSString.class] || !name.length) continue;
			NSArray *tags = [proxy respondsToSelector:@selector(appTags)] ? [proxy appTags] : nil;
			if ([tags isKindOfClass:NSArray.class] && [tags containsObject:@"hidden"]) continue;
			if ([proxy respondsToSelector:@selector(isLaunchProhibited)] && [proxy isLaunchProhibited]) continue;
			[seen addObject:bundleID];
			JCPApp *app = [JCPApp new];
			app.bundleID = bundleID;
			app.name = name;
			[list addObject:app];
		}
		[list sortUsingComparator:^NSComparisonResult(JCPApp *a, JCPApp *b) {
			return [a.name localizedCaseInsensitiveCompare:b.name];
		}];
		apps = [list copy];
		if (!gNames) gNames = [NSMutableDictionary dictionary];
		for (JCPApp *app in apps) gNames[app.bundleID] = app.name;
		return apps;
	}
}

+ (NSString *)nameForBundleID:(NSString *)bundleID {
	if (!bundleID.length) return nil;
	@synchronized (self) {
		if (!gNames) gNames = [NSMutableDictionary dictionary];
		NSString *name = gNames[bundleID];
		if (name) return name;
		Class proxyClass = objc_getClass("LSApplicationProxy");
		SEL forIdentifier = @selector(applicationProxyForIdentifier:);
		id<JCPApplicationProxy> proxy = [proxyClass respondsToSelector:forIdentifier] ? ((id (*)(Class, SEL, id))objc_msgSend)(proxyClass, forIdentifier, bundleID) : nil;
		name = [proxy respondsToSelector:@selector(localizedName)] ? [proxy localizedName] : nil;
		if ([name isKindOfClass:NSString.class] && name.length) {
			gNames[bundleID] = name;
			return name;
		}
		return nil;
	}
}

+ (UIImage *)iconForBundleID:(NSString *)bundleID {
	if (!bundleID.length) return nil;
	if (!gIcons) gIcons = [NSCache new];
	UIImage *icon = [gIcons objectForKey:bundleID];
	if (icon) return icon;
	if (![UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) return nil;
	UIImage *image = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:0 scale:UIScreen.mainScreen.scale];
	if (!image) return nil;
	CGSize size = CGSizeMake(29, 29);
	icon = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
		[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	}];
	[gIcons setObject:icon forKey:bundleID];
	return icon;
}

+ (NSString *)titleOfAction:(NSString *)action {
	if ([[JCCatalog identifierOfAction:action] isEqualToString:@"app"]) {
		NSString *bundleID = [JCCatalog parameterOfAction:action];
		NSString *name = [self nameForBundleID:bundleID];
		return [@"Open " stringByAppendingString:name ?: bundleID ?: @"App"];
	}
	return [JCCatalog titleOfAction:action];
}

+ (UIImage *)iconForAction:(NSString *)action {
	if (![[JCCatalog identifierOfAction:action] isEqualToString:@"app"]) return nil;
	return [self iconForBundleID:[JCCatalog parameterOfAction:action]];
}

@end
