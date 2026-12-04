// Jax Configurator
// Assign actions to buttons, gestures and events — Activator's idea, rebuilt for rootless iOS 15–16 (Dopamine).
//
// How it fits together (all inside SpringBoard):
//  - JCButtons.x       Home, side and volume buttons
//  - JCGestures.x      status bar and Home Screen gestures
//  - JCSystemEvents.m  lock, screen, charger, headphones, Ring/Silent switch, shake
//  - JCSpringBoard.x   which app is in front, which came before it, whether the phone is locked
//  - JCDispatcher.m    event → the actions assigned where the phone is now (Lock Screen, an app, the Home Screen)
//  - JCActions.m       the built-in actions
//  - JCToast.m         on-screen notes for Diagnostics
// Settings (Prefs/) and configuratorctl talk to SpringBoard through cfprefsd and Darwin notifications (Shared/).
//
// Every hook goes through Substrate (ElleKit on Dopamine); a hook whose method this iOS version doesn't have is
// simply not installed, and Settings › Jax Configurator › Compatibility Check shows which events and actions work.

#import "JCConfigurator.h"

%ctor {
	@autoreleasepool {
		if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
		JCDispatcherStart();
		JCInstallSpringBoardHooks();
		JCInstallButtonHooks();
		JCInstallGestureHooks();
		// Battery, audio and motion monitoring wait until SpringBoard has finished starting up.
		__block id observer = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
			[[NSNotificationCenter defaultCenter] removeObserver:observer];
			observer = nil;
			JCStartSystemMonitors();
		}];
	}
}
