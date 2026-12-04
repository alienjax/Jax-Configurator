// Jax Configurator — a short note near the top of the screen, above apps and the Lock Screen. Used when Diagnostics is on
// (every event, and what it ran) and when something can't be done.

#import "JCConfigurator.h"

static UIWindow *gWindow;
static UILabel *gLabel;
static NSUInteger gGeneration;

static UIWindowScene *JCMainScene(void) {
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if ([scene isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)scene).screen == UIScreen.mainScreen) return (UIWindowScene *)scene;
	}
	return nil;
}

static void JCMakeWindow(void) {
	UIWindowScene *scene = JCMainScene();
	gWindow = scene ? [[UIWindow alloc] initWithWindowScene:scene] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
	gWindow.windowLevel = 10000; // above the Lock Screen, banners and alerts
	gWindow.userInteractionEnabled = NO;
	gWindow.backgroundColor = UIColor.clearColor;
	if ([gWindow respondsToSelector:@selector(_setSecure:)]) [gWindow _setSecure:YES]; // shown while locked too
	UIViewController *controller = [UIViewController new];
	controller.view.userInteractionEnabled = NO;
	controller.view.backgroundColor = UIColor.clearColor;
	gWindow.rootViewController = controller;

	gLabel = [UILabel new];
	gLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
	gLabel.textColor = UIColor.whiteColor;
	gLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.82];
	gLabel.textAlignment = NSTextAlignmentCenter;
	gLabel.numberOfLines = 0;
	gLabel.layer.cornerRadius = 14;
	gLabel.layer.masksToBounds = YES;
	[controller.view addSubview:gLabel];
}

void JCToast(NSString *text) {
	if (!text.length) return;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (!gWindow) JCMakeWindow();
		gLabel.text = text;
		CGFloat width = gWindow.bounds.size.width;
		CGSize size = [gLabel sizeThatFits:CGSizeMake(width - 64, CGFLOAT_MAX)];
		CGFloat top = MAX(gWindow.safeAreaInsets.top, 20) + 8;
		gLabel.frame = CGRectMake(floor((width - size.width - 28) / 2), top, size.width + 28, size.height + 16);
		gWindow.hidden = NO;
		gLabel.alpha = 1;
		NSUInteger generation = ++gGeneration;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			if (generation != gGeneration) return;
			[UIView animateWithDuration:0.3 animations:^{
				gLabel.alpha = 0;
			} completion:^(BOOL finished) {
				if (generation == gGeneration) gWindow.hidden = YES;
			}];
		});
	});
}
