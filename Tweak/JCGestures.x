// Jax Configurator — status bar and Home Screen gestures.
//
// Since iOS 13 SpringBoard draws the status bar over apps too (SBMainDisplaySceneLayoutStatusBarView), so one set of
// gesture recognizers on each of SpringBoard's status bars covers the Home Screen, the Lock Screen and every app.
// Recognizers for events nobody assigned stay disabled, and the rest only begin where their event is assigned, so
// unassigned gestures never get in the way.
//
// A tap on an app's status bar also reaches SpringBoard's -_statusBarTapped:type:, which tells the app to scroll to the
// top. With Tap assigned, Tap's actions replace that. With Double Tap assigned, the scroll waits to see whether a
// second tap follows: if one does, only Double Tap's actions run; if not, the app scrolls to the top a moment later.
//
// On the Home Screen the recognizers sit on the root folder's scroll view (the pages), not in folders. The double
// tap only counts on empty space, never on an icon or widget.

#import "JCConfigurator.h"

@interface _UIStatusBar : UIView
@end

@interface SBIconScrollView : UIScrollView
@end

@interface SBMainDisplaySceneLayoutStatusBarView : UIView
- (void)_statusBarTapped:(id)recognizer type:(long long)type;
@end

typedef NS_ENUM(NSInteger, JCGestureKind) {
	JCGestureKindStatusBar = 1,
	JCGestureKindHomeScreen = 2,
};

@interface JCGestureHandler : NSObject <UIGestureRecognizerDelegate>
@end

static JCGestureHandler *gHandler;
static NSHashTable<UIGestureRecognizer *> *gRecognizers;
static NSHashTable<UIGestureRecognizer *> *gScrollToTopRecognizers;
static const void *kAttachedKey = &kAttachedKey;
static const void *kEventKey = &kEventKey;
static const void *kKindKey = &kKindKey;

static NSString *JCEventOf(UIGestureRecognizer *recognizer) {
	return objc_getAssociatedObject(recognizer, kEventKey);
}

static JCGestureKind JCKindOf(UIGestureRecognizer *recognizer) {
	return [objc_getAssociatedObject(recognizer, kKindKey) integerValue];
}

#define JCDoubleTapStartWait 0.3 // after a tap on the status bar, how long a second tap has to start
#define JCDoubleTapEndWait 0.5   // once a second touch has started, how long it has to end as a tap

static NSTimeInterval gStatusBarTouchTime;     // when a finger last came down on a status bar (system uptime)
static NSTimeInterval gStatusBarDoubleTapTime; // when Double Tap last ran
static NSUInteger gScrollToTopTicket;          // bumped to drop a scroll-to-top that's waiting
static BOOL gScrollToTopWaiting;
static BOOL gScrollToTopReplaying;              // YES while a scroll-to-top that waited is let through

static NSTimeInterval JCUptime(void) {
	return NSProcessInfo.processInfo.systemUptime;
}

static BOOL JCIsPinch(UIGestureRecognizer *recognizer) {
	return [recognizer isKindOfClass:UIPinchGestureRecognizer.class];
}

static BOOL JCShouldEnable(UIGestureRecognizer *recognizer) {
	if (JCIsPinch(recognizer)) return JCIsEventAssignedAnywhere(@"homescreen.pinch") || JCIsEventAssignedAnywhere(@"homescreen.spread");
	return JCIsEventAssignedAnywhere(JCEventOf(recognizer));
}

static BOOL JCHomeScreenIsEditing(void) {
	id controller = JCShared("SBIconController");
	if (JCGetBool(controller, @selector(isEditing), NO)) return YES;
	return JCGetBool(JCGet(controller, @selector(iconManager)), @selector(isEditing), NO);
}

static void JCAddRecognizer(UIView *view, UIGestureRecognizer *recognizer, NSString *event, JCGestureKind kind) {
	objc_setAssociatedObject(recognizer, kEventKey, event, OBJC_ASSOCIATION_COPY_NONATOMIC);
	objc_setAssociatedObject(recognizer, kKindKey, @(kind), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	recognizer.delegate = gHandler;
	recognizer.enabled = JCShouldEnable(recognizer);
	[view addGestureRecognizer:recognizer];
	[gRecognizers addObject:recognizer];
}

@implementation JCGestureHandler

- (void)statusBarGesture:(UIGestureRecognizer *)recognizer {
	BOOL done = [recognizer isKindOfClass:UILongPressGestureRecognizer.class] ? recognizer.state == UIGestureRecognizerStateBegan : recognizer.state == UIGestureRecognizerStateRecognized;
	if (!done) return;
	if ([JCEventOf(recognizer) isEqualToString:@"statusbar.double"]) {
		// Its first tap was a double tap's, not a scroll to the top.
		gStatusBarDoubleTapTime = JCUptime();
		gScrollToTopTicket++;
		gScrollToTopWaiting = NO;
	}
	JCHandleEvent(JCEventOf(recognizer));
}

- (void)homeScreenTap:(UITapGestureRecognizer *)recognizer {
	if (recognizer.state == UIGestureRecognizerStateRecognized) JCHandleEvent(JCEventOf(recognizer));
}

- (void)homeScreenPinch:(UIPinchGestureRecognizer *)recognizer {
	if (recognizer.state != UIGestureRecognizerStateEnded) return;
	if (recognizer.scale < 0.75) {
		JCHandleEvent(@"homescreen.pinch");
	} else if (recognizer.scale > 1.35) {
		JCHandleEvent(@"homescreen.spread");
	}
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
	NSString *event = JCEventOf(recognizer);
	if (!event) return YES;
	if (JCEventsSuppressed()) return NO;
	if (JCKindOf(recognizer) == JCGestureKindHomeScreen) {
		if (JCHomeScreenIsEditing()) return NO;
		if (JCIsPinch(recognizer)) return JCIsEventAssigned(@"homescreen.pinch") || JCIsEventAssigned(@"homescreen.spread");
	}
	return JCIsEventAssigned(event);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
	if (JCKindOf(recognizer) == JCGestureKindStatusBar) gStatusBarTouchTime = JCUptime();
	if (JCKindOf(recognizer) == JCGestureKindHomeScreen && !JCIsPinch(recognizer)) {
		// Empty space only: not an icon, a widget or a folder.
		Class iconView = objc_getClass("SBIconView");
		for (UIView *view = touch.view; view && view != recognizer.view; view = view.superview) {
			if (iconView && [view isKindOfClass:iconView]) return NO;
		}
	}
	return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
	// Ours take turns; anyone else's (scrolling, SpringBoard's own) can carry on alongside.
	return JCEventOf(other) == nil;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)other {
	// A single tap on the status bar waits to see whether it's a double tap or a hold, when those are assigned here.
	if (![recognizer isKindOfClass:UITapGestureRecognizer.class] || ((UITapGestureRecognizer *)recognizer).numberOfTapsRequired != 1) return NO;
	if (other.view != recognizer.view || !JCEventOf(other)) return NO;
	BOOL doubleTap = [other isKindOfClass:UITapGestureRecognizer.class] && ((UITapGestureRecognizer *)other).numberOfTapsRequired == 2;
	BOOL hold = [other isKindOfClass:UILongPressGestureRecognizer.class];
	return (doubleTap || hold) && JCIsEventAssigned(JCEventOf(other));
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
	// SpringBoard's scroll-to-top waits for our status bar gestures that are assigned here.
	return [gScrollToTopRecognizers containsObject:other] && JCIsEventAssigned(JCEventOf(recognizer));
}

@end

#pragma mark - Status bar

static void JCFindScrollToTop(UIView *view) {
	Class layoutView = objc_getClass("SBMainDisplaySceneLayoutStatusBarView");
	if (!layoutView) return;
	for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
		if (![ancestor isKindOfClass:layoutView]) continue;
		id recognizer = JCIvar(ancestor, "_scrollToTopGestureRecognizer");
		if ([recognizer isKindOfClass:UIGestureRecognizer.class]) [gScrollToTopRecognizers addObject:recognizer];
		return;
	}
}

static void JCAttachStatusBar(UIView *statusBar) {
	if (!statusBar.window || !gHandler) return;
	// Recognizers go on the outermost status bar view: over apps that's SpringBoard's scene layout status bar view,
	// which owns the scroll-to-top recognizer, so they get every touch scroll-to-top gets; elsewhere it's the outer
	// UIStatusBar_Modern when there is one. Touches on any part of the status bar reach them either way.
	UIView *host = statusBar;
	Class modern = objc_getClass("UIStatusBar_Modern");
	if (modern && [statusBar.superview isKindOfClass:modern]) host = statusBar.superview;
	Class layoutView = objc_getClass("SBMainDisplaySceneLayoutStatusBarView");
	for (UIView *ancestor = host.superview; layoutView && ancestor; ancestor = ancestor.superview) {
		if ([ancestor isKindOfClass:layoutView]) {
			host = ancestor;
			break;
		}
	}
	JCFindScrollToTop(host);
	if (objc_getAssociatedObject(host, kAttachedKey)) return;
	objc_setAssociatedObject(host, kAttachedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	SEL action = @selector(statusBarGesture:);
	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:gHandler action:action];
	JCAddRecognizer(host, tap, @"statusbar.tap", JCGestureKindStatusBar);

	UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:gHandler action:action];
	doubleTap.numberOfTapsRequired = 2;
	JCAddRecognizer(host, doubleTap, @"statusbar.double", JCGestureKindStatusBar);

	UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:gHandler action:action];
	hold.minimumPressDuration = 0.5;
	JCAddRecognizer(host, hold, @"statusbar.hold", JCGestureKindStatusBar);

	UISwipeGestureRecognizer *left = [[UISwipeGestureRecognizer alloc] initWithTarget:gHandler action:action];
	left.direction = UISwipeGestureRecognizerDirectionLeft;
	JCAddRecognizer(host, left, @"statusbar.left", JCGestureKindStatusBar);

	UISwipeGestureRecognizer *right = [[UISwipeGestureRecognizer alloc] initWithTarget:gHandler action:action];
	right.direction = UISwipeGestureRecognizerDirectionRight;
	JCAddRecognizer(host, right, @"statusbar.right", JCGestureKindStatusBar);
}

#pragma mark - Home Screen

static void JCAttachHomeScreen(UIScrollView *scrollView) {
	if (!scrollView.window || !gHandler || objc_getAssociatedObject(scrollView, kAttachedKey)) return;
	// Only the pages of the Home Screen: the nearest folder view above must be the root folder's.
	Class folderView = objc_getClass("SBFolderView");
	Class rootFolderView = objc_getClass("SBRootFolderView");
	if (!folderView || !rootFolderView) return;
	UIView *folder = scrollView.superview;
	while (folder && ![folder isKindOfClass:folderView]) folder = folder.superview;
	if (![folder isKindOfClass:rootFolderView]) return;
	objc_setAssociatedObject(scrollView, kAttachedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:gHandler action:@selector(homeScreenTap:)];
	doubleTap.numberOfTapsRequired = 2;
	JCAddRecognizer(scrollView, doubleTap, @"homescreen.doubletap", JCGestureKindHomeScreen);

	UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:gHandler action:@selector(homeScreenPinch:)];
	JCAddRecognizer(scrollView, pinch, @"homescreen.pinch", JCGestureKindHomeScreen);
}

%group StatusBar
%hook _UIStatusBar
- (void)didMoveToWindow {
	%orig;
	JCAttachStatusBar(self);
}
%end
%end

#pragma mark - SpringBoard's scroll to the top

static void JCLetScrollToTopThrough(SBMainDisplaySceneLayoutStatusBarView *view, id recognizer, long long type) {
	gScrollToTopWaiting = NO;
	gScrollToTopReplaying = YES;
	[view _statusBarTapped:recognizer type:type];
	gScrollToTopReplaying = NO;
}

static void JCAfterDelay(NSTimeInterval seconds, dispatch_block_t block) {
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(seconds, 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

%group ScrollToTop
%hook SBMainDisplaySceneLayoutStatusBarView
- (void)_statusBarTapped:(id)recognizer type:(long long)type {
	// Type 0 is a plain tap, which scrolls to the top; other types are left alone.
	if (type != 0 || gScrollToTopReplaying || JCEventsSuppressed()) {
		%orig;
		return;
	}
	if (JCIsEventAssigned(@"statusbar.tap")) return; // Tap's actions run instead
	if (!JCIsEventAssigned(@"statusbar.double")) {
		%orig;
		return;
	}
	NSTimeInterval now = JCUptime();
	// The second tap of a double tap: Double Tap runs (or just ran), and neither tap scrolls.
	if (gScrollToTopWaiting || now - gStatusBarDoubleTapTime < JCDoubleTapStartWait) {
		gScrollToTopTicket++;
		gScrollToTopWaiting = NO;
		return;
	}
	// SpringBoard already waited for a double tap that didn't come (the tap started a while ago): scroll now.
	if (now - gStatusBarTouchTime > JCDoubleTapStartWait) {
		%orig;
		return;
	}
	// Wait for a second tap. If none starts, scroll to the top; if one starts, give it time to end as a double tap.
	NSUInteger ticket = ++gScrollToTopTicket;
	NSTimeInterval tapTouch = gStatusBarTouchTime;
	gScrollToTopWaiting = YES;
	__weak SBMainDisplaySceneLayoutStatusBarView *weakSelf = self;
	JCAfterDelay(JCDoubleTapStartWait, ^{
		if (ticket != gScrollToTopTicket) return;
		NSTimeInterval secondTouch = gStatusBarTouchTime;
		if (secondTouch == tapTouch) {
			JCLetScrollToTopThrough(weakSelf, recognizer, type);
			return;
		}
		JCAfterDelay(secondTouch + JCDoubleTapEndWait - JCUptime(), ^{
			if (ticket == gScrollToTopTicket) JCLetScrollToTopThrough(weakSelf, recognizer, type);
		});
	});
}
%end
%end

%group HomeScreen
%hook SBIconScrollView
- (void)didMoveToWindow {
	%orig;
	JCAttachHomeScreen(self);
}
%end
%end

#pragma mark -

void JCInstallGestureHooks(void) {
	gHandler = [JCGestureHandler new];
	gRecognizers = [NSHashTable weakObjectsHashTable];
	gScrollToTopRecognizers = [NSHashTable weakObjectsHashTable];
	if (objc_getClass("_UIStatusBar")) %init(StatusBar);
	if (objc_getClass("SBMainDisplaySceneLayoutStatusBarView")) %init(ScrollToTop);
	if (objc_getClass("SBIconScrollView")) %init(HomeScreen);
}

void JCGesturesSettingsChanged(void) {
	for (UIGestureRecognizer *recognizer in gRecognizers.allObjects) recognizer.enabled = JCShouldEnable(recognizer);
}

NSDictionary<NSString *, NSNumber *> *JCGestureEventsReport(void) {
	BOOL statusBar = objc_getClass("_UIStatusBar") != Nil;
	BOOL homeScreen = objc_getClass("SBIconScrollView") != Nil && objc_getClass("SBRootFolderView") != Nil && objc_getClass("SBFolderView") != Nil;
	NSMutableDictionary *report = [NSMutableDictionary dictionary];
	for (NSString *event in @[@"statusbar.tap", @"statusbar.double", @"statusbar.hold", @"statusbar.left", @"statusbar.right"]) report[event] = @(statusBar);
	for (NSString *event in @[@"homescreen.doubletap", @"homescreen.pinch", @"homescreen.spread"]) report[event] = @(homeScreen);
	return report;
}
