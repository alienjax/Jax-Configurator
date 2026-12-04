// Jax Configurator — the small part that runs inside apps (JaxConfiguratorApps.dylib): Scroll to Top and Scroll to
// Bottom.
//
// SpringBoard can't reach an app's views, so when one of these actions runs it posts a Darwin notification with the
// bundle id of the app in front in its name, and that app scrolls its own page: the biggest scroll view on screen that
// scrolls up and down, inside whatever is presented on top (a sheet, say) when that has one.
//
// The dylib is loaded into everything that uses UIKit (a filter can't be narrower than that), and only sets itself up
// in apps: not in SpringBoard, where the rest of Jax Configurator runs, nor in extensions or daemons.

#import <UIKit/UIKit.h>
#import <notify.h>
#import "JCShared.h"

@interface UIScrollView (JCPrivate)
- (BOOL)_scrollToTopIfPossible:(BOOL)animated; // what a tap on the status bar does
@end

#define JCBottomChecks 4       // times Scroll to Bottom looks again after scrolling, in case the page grew
#define JCBottomCheckDelay 0.35 // between those looks: about as long as the scrolling takes

#pragma mark - Finding the page

// The key window of the app's scenes in front.
static UIWindow *JCFrontWindow(void) {
	UIWindow *fallback = nil;
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if (![scene isKindOfClass:UIWindowScene.class]) continue;
		if (scene.activationState != UISceneActivationStateForegroundActive && scene.activationState != UISceneActivationStateForegroundInactive) continue;
		for (UIWindow *window in ((UIWindowScene *)scene).windows) {
			if (window.isKeyWindow) return window;
			if (!fallback && !window.hidden && window.windowLevel == UIWindowLevelNormal) fallback = window;
		}
	}
	return fallback;
}

// The view of the view controller presented last, or the whole window when nothing is presented.
static UIView *JCFrontContent(UIWindow *window) {
	UIViewController *controller = window.rootViewController;
	while (controller.presentedViewController && !controller.presentedViewController.isBeingDismissed) controller = controller.presentedViewController;
	UIView *view = controller.viewIfLoaded;
	return view.window ? view : window;
}

static BOOL JCScrollsUpAndDown(UIScrollView *scrollView) {
	if (!scrollView.window || !scrollView.scrollEnabled || !scrollView.userInteractionEnabled) return NO;
	UIEdgeInsets inset = scrollView.adjustedContentInset;
	return scrollView.contentSize.height + inset.top + inset.bottom > scrollView.bounds.size.height + 1;
}

// How much of the view is on screen.
static CGFloat JCVisibleArea(UIView *view) {
	UIWindow *window = view.window;
	if (!window) return 0;
	CGRect frame = CGRectIntersection([view convertRect:view.bounds toView:nil], window.bounds);
	return CGRectIsNull(frame) ? 0 : frame.size.width * frame.size.height;
}

// The biggest visible scroll view under root that scrolls up and down. Front views are looked at before the ones
// behind them, and a scroll view before the ones inside it, so those win a tie.
static UIScrollView *JCPageScrollView(UIView *root) {
	UIScrollView *best = nil;
	CGFloat bestArea = 0;
	NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:root];
	while (views.count) {
		UIView *view = views.lastObject;
		[views removeLastObject];
		if (view.hidden || view.alpha < 0.01) continue;
		if ([view isKindOfClass:UIScrollView.class] && JCScrollsUpAndDown((UIScrollView *)view)) {
			CGFloat area = JCVisibleArea(view);
			if (area > bestArea) {
				best = (UIScrollView *)view;
				bestArea = area;
			}
		}
		[views addObjectsFromArray:view.subviews];
	}
	return best;
}

#pragma mark - Scrolling

static void JCScrollToTop(UIScrollView *scrollView) {
	// The status bar's own way first: it knows about large titles and the like. It declines when the app turned
	// scroll-to-top off for this view; the action was asked for, so then the offset is set directly.
	if ([scrollView respondsToSelector:@selector(_scrollToTopIfPossible:)] && [scrollView _scrollToTopIfPossible:YES]) return;
	[scrollView setContentOffset:CGPointMake(scrollView.contentOffset.x, -scrollView.adjustedContentInset.top) animated:YES];
}

static CGFloat JCBottomOffset(UIScrollView *scrollView) {
	UIEdgeInsets inset = scrollView.adjustedContentInset;
	return MAX(scrollView.contentSize.height + inset.bottom - scrollView.bounds.size.height, -inset.top);
}

// A table or collection view goes to its last row, which makes it measure the rows on the way; anything else goes to
// the end of its content. NO if a list couldn't be scrolled that way.
static BOOL JCScrollListToLastRow(UIScrollView *scrollView) {
	@try {
		if ([scrollView isKindOfClass:UITableView.class]) {
			UITableView *table = (UITableView *)scrollView;
			for (NSInteger section = table.numberOfSections - 1; section >= 0; section--) {
				NSInteger rows = [table numberOfRowsInSection:section];
				if (!rows) continue;
				[table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:rows - 1 inSection:section] atScrollPosition:UITableViewScrollPositionBottom animated:YES];
				return YES;
			}
		} else if ([scrollView isKindOfClass:UICollectionView.class]) {
			UICollectionView *collection = (UICollectionView *)scrollView;
			for (NSInteger section = collection.numberOfSections - 1; section >= 0; section--) {
				NSInteger items = [collection numberOfItemsInSection:section];
				if (!items) continue;
				[collection scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:items - 1 inSection:section] atScrollPosition:UICollectionViewScrollPositionBottom animated:YES];
				return YES;
			}
		}
	} @catch (NSException *exception) {
		// An app whose list doesn't add up: fall back to the end of the content.
	}
	return NO;
}

// Lists measure their rows only as those come on screen, so the first scroll can stop short of the real end; pages
// that load more as you reach the end grow too. Each later look scrolls the rest of the way, until the bottom stays
// put or someone takes over the scrolling.
static void JCScrollToBottom(UIScrollView *scrollView, NSUInteger checksLeft) {
	if (!scrollView.window || scrollView.isTracking) return;
	BOOL first = checksLeft == JCBottomChecks;
	if (!first && scrollView.isDecelerating) return;
	CGFloat bottom = JCBottomOffset(scrollView);
	if (scrollView.contentOffset.y >= bottom - 1) return; // there
	if (!first || !JCScrollListToLastRow(scrollView)) {
		[scrollView setContentOffset:CGPointMake(scrollView.contentOffset.x, bottom) animated:YES];
	}
	if (!checksLeft) return;
	__weak UIScrollView *weakScrollView = scrollView;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(JCBottomCheckDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		UIScrollView *strongScrollView = weakScrollView;
		if (strongScrollView) JCScrollToBottom(strongScrollView, checksLeft - 1);
	});
}

static void JCScrollFrontPage(BOOL down) {
	if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
	UIWindow *window = JCFrontWindow();
	if (!window) return;
	UIView *content = JCFrontContent(window);
	UIScrollView *scrollView = JCPageScrollView(content);
	if (!scrollView && content != window) scrollView = JCPageScrollView(window);
	if (!scrollView) return;
	if (down) {
		JCScrollToBottom(scrollView, JCBottomChecks);
	} else {
		JCScrollToTop(scrollView);
	}
}

#pragma mark - Setting up

static void JCListen(NSString *name, BOOL down) {
	int token;
	notify_register_dispatch(name.UTF8String, &token, dispatch_get_main_queue(), ^(int t) {
		JCScrollFrontPage(down);
	});
}

__attribute__((constructor)) static void JCAppsStart(void) {
	@autoreleasepool {
		NSBundle *bundle = NSBundle.mainBundle;
		NSString *bundleID = bundle.bundleIdentifier;
		if (!bundleID.length || ![bundle.bundlePath.pathExtension isEqualToString:@"app"] || [bundleID isEqualToString:@"com.apple.springboard"]) return;
		JCListen([@JCNotifyScrollTopPrefix stringByAppendingString:bundleID], NO);
		JCListen([@JCNotifyScrollDownPrefix stringByAppendingString:bundleID], YES);
	}
}
