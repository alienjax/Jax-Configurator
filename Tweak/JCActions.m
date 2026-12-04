// Jax Configurator — the built-in actions.
//
// Each action has a check (are the methods it needs there on this iOS version?) and the code that runs it. Most
// reach private SpringBoard or framework methods; every one is looked up before it's called, with a fallback where
// iOS has more than one way to do the same thing. The checks feed Settings › Jax Configurator › Compatibility Check.

#import "JCConfigurator.h"
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <notify.h>
#import <spawn.h>
#import <string.h>
#import <sys/wait.h>

#pragma mark - Private API shapes

@protocol JCFlashlight <NSObject> // AVFlashlight (AVFoundation)
- (float)flashlightLevel;
- (BOOL)setFlashlightLevel:(float)level withError:(NSError * __autoreleasing *)error;
@end

@protocol JCSystemVolume <NSObject> // AVSystemController (Celestial / MediaExperience)
- (BOOL)getActiveCategoryVolume:(float *)volume andName:(NSString * __autoreleasing *)name;
- (BOOL)setActiveCategoryVolumeTo:(float)volume;
@end

@protocol JCWorkspace <NSObject> // LSApplicationWorkspace (CoreServices)
- (BOOL)openSensitiveURL:(NSURL *)url withOptions:(NSDictionary *)options;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
@end

@protocol JCStyleMode <NSObject> // UISUserInterfaceStyleMode (UIKitServices)
- (instancetype)initWithDelegate:(id)delegate;
@property (nonatomic) long long modeValue; // 1 light, 2 dark
@end

@protocol JCLowPowerMode <NSObject> // _PMLowPowerMode (LowPowerMode, iOS 15+)
- (long long)getPowerMode;
- (void)setPowerMode:(long long)mode fromSource:(NSString *)source withCompletion:(void (^)(BOOL success, NSError *error))completion;
@end

@protocol JCDNDService <NSObject> // DNDModeAssertionService (DoNotDisturb)
- (id)activeModeAssertionWithError:(NSError * __autoreleasing *)error;
- (id)takeModeAssertionWithDetails:(id)details error:(NSError * __autoreleasing *)error;
- (BOOL)invalidateAllActiveModeAssertionsWithError:(NSError * __autoreleasing *)error;
@end

@protocol JCRadios <NSObject> // RadiosPreferences (AppSupport)
@property (nonatomic) BOOL airplaneMode;
- (void)synchronize;
@end

@protocol JCBluetooth <NSObject> // BluetoothManager (BluetoothManager)
- (BOOL)enabled;
- (BOOL)powered;
- (BOOL)setEnabled:(BOOL)enabled;
- (BOOL)setPowered:(BOOL)powered;
@end

#pragma mark - Helpers

typedef BOOL (^JCCheck)(void);
typedef void (^JCPerform)(NSString *parameter);

@interface JCActionImplementation : NSObject
@property (nonatomic, copy) JCCheck check;
@property (nonatomic, copy) JCPerform perform;
@end

@implementation JCActionImplementation
@end

static NSMutableDictionary<NSString *, JCActionImplementation *> *gActions;

static void JCDefine(NSString *identifier, JCCheck check, JCPerform perform) {
	JCActionImplementation *action = [JCActionImplementation new];
	action.check = check;
	action.perform = perform;
	gActions[identifier] = action;
}

static Class JCClass(const char *name, NSString *framework) {
	Class cls = objc_getClass(name);
	if (!cls && framework) {
		NSString *path = [NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", framework, framework];
		dlopen(path.fileSystemRepresentation, RTLD_LAZY);
		cls = objc_getClass(name);
	}
	return cls;
}

static void *JCSymbol(NSString *framework, const char *symbol) {
	NSString *path = [NSString stringWithFormat:@"/System/Library/PrivateFrameworks/%@.framework/%@", framework, framework];
	void *handle = dlopen(path.fileSystemRepresentation, RTLD_LAZY);
	return handle ? dlsym(handle, symbol) : NULL;
}

static id JCClassCall(Class cls, SEL selector) {
	return cls && [cls respondsToSelector:selector] ? JCMsg(id, Class, SEL)(cls, selector) : nil;
}

static void JCAfter(NSTimeInterval seconds, dispatch_block_t block) {
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

#pragma mark - Unlocking, apps and URLs

// At the Lock Screen: ask for Touch ID or the passcode first, the way opening a notification does.
static BOOL JCCanRequestUnlock(void) {
	return objc_getClass("SBLockScreenUnlockRequest") && JCResponds(JCShared("SBLockScreenManager"), @selector(unlockWithRequest:completion:));
}

static void JCUnlockThen(void (^then)(void)) {
	if (!JCIsUILocked()) {
		then();
		return;
	}
	id manager = JCShared("SBLockScreenManager");
	Class requestClass = objc_getClass("SBLockScreenUnlockRequest");
	if (!JCCanRequestUnlock()) {
		then();
		return;
	}
	id request = [requestClass new];
	if (JCResponds(request, @selector(setSource:))) JCMsg(void, id, SEL, long long)(request, @selector(setSource:), 17);
	if (JCResponds(request, @selector(setIntent:))) JCMsg(void, id, SEL, long long)(request, @selector(setIntent:), 3);
	if (JCResponds(request, @selector(setName:))) JCMsg(void, id, SEL, id)(request, @selector(setName:), @"JaxConfiguratorUnlock");
	JCCallWithBool(request, @selector(setWantsBiometricPresentation:), YES);
	JCCallWithBool(request, @selector(setForceAlertAuthenticationUI:), YES);
	void (^completion)(BOOL) = ^(BOOL unlocked) {
		if (unlocked) dispatch_async(dispatch_get_main_queue(), then);
	};
	JCMsg(void, id, SEL, id, id)(manager, @selector(unlockWithRequest:completion:), request, completion);
}

static id<JCWorkspace> JCWorkspace(void) {
	return JCClassCall(objc_getClass("LSApplicationWorkspace"), @selector(defaultWorkspace));
}

static void JCOpenApp(NSString *bundleID) {
	if (!bundleID.length) return;
	JCUnlockThen(^{
		UIApplication *application = UIApplication.sharedApplication;
		if ([application respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
			[application launchApplicationWithIdentifier:bundleID suspended:NO];
			return;
		}
		id<JCWorkspace> workspace = JCWorkspace();
		if ([workspace respondsToSelector:@selector(openApplicationWithBundleID:)]) [workspace openApplicationWithBundleID:bundleID];
	});
}

static void JCOpenURL(NSURL *url) {
	if (!url) return;
	JCUnlockThen(^{
		id<JCWorkspace> workspace = JCWorkspace();
		if ([workspace respondsToSelector:@selector(openSensitiveURL:withOptions:)] && [workspace openSensitiveURL:url withOptions:nil]) return;
		[UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
	});
}

typedef void (*JCTerminateFunction)(CFStringRef bundleID, int reason, bool report, CFStringRef description);

static JCTerminateFunction JCBackBoardTerminate(void) {
	static JCTerminateFunction function;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		function = (JCTerminateFunction)JCSymbol(@"BackBoardServices", "BKSTerminateApplicationForReasonAndReportWithDescription");
	});
	return function;
}

static BOOL JCTerminate(NSString *bundleID) {
	if (!bundleID.length) return NO;
	id service = JCClassCall(JCClass("FBSSystemService", @"FrontBoardServices"), @selector(sharedService));
	SEL terminate = @selector(terminateApplication:forReason:andReport:withDescription:);
	if (JCResponds(service, terminate)) {
		JCMsg(void, id, SEL, id, long long, BOOL, id)(service, terminate, bundleID, 1, NO, @"Jax Configurator");
		return YES;
	}
	JCTerminateFunction function = JCBackBoardTerminate();
	if (!function) return NO;
	function((__bridge CFStringRef)bundleID, 1, false, CFSTR("Jax Configurator"));
	return YES;
}

static BOOL JCCanTerminate(void) {
	id service = JCClassCall(JCClass("FBSSystemService", @"FrontBoardServices"), @selector(sharedService));
	return JCResponds(service, @selector(terminateApplication:forReason:andReport:withDescription:)) || JCBackBoardTerminate() != NULL;
}

static void JCGoHome(void) {
	JCWithoutEvents(^{
		if (JCCall(JCSpringBoard(), @selector(_simulateHomeButtonPress))) return;
		JCCall(JCHomeButtonActions(), @selector(performSinglePressUpActions));
	});
}

#pragma mark - Volume and brightness

BOOL JCChangeSystemVolume(BOOL up) {
	id control = JCVolumeControl();
	SEL step = up ? @selector(increaseVolume) : @selector(decreaseVolume);
	if (JCResponds(control, step)) {
		JCMsg(void, id, SEL)(control, step);
		return YES;
	}
	id<JCSystemVolume> system = JCClassCall(JCClass("AVSystemController", @"Celestial"), @selector(sharedAVSystemController));
	float volume = 0;
	NSString *category = nil;
	if ([system respondsToSelector:@selector(getActiveCategoryVolume:andName:)] && [system respondsToSelector:@selector(setActiveCategoryVolumeTo:)] && [system getActiveCategoryVolume:&volume andName:&category]) {
		volume = MIN(1.0f, MAX(0.0f, volume + (up ? 1.0f : -1.0f) / 16.0f));
		[system setActiveCategoryVolumeTo:volume];
		return YES;
	}
	return NO;
}

static BOOL JCCanChangeVolume(void) {
	if (JCResponds(JCVolumeControl(), @selector(increaseVolume))) return YES;
	return [JCClassCall(JCClass("AVSystemController", @"Celestial"), @selector(sharedAVSystemController)) respondsToSelector:@selector(setActiveCategoryVolumeTo:)];
}

static float (*gBrightnessGet)(void);
static void (*gBrightnessSet)(float, NSInteger);

static void JCLoadBrightness(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		gBrightnessGet = (float (*)(void))JCSymbol(@"BackBoardServices", "BKSDisplayBrightnessGetCurrent");
		gBrightnessSet = (void (*)(float, NSInteger))JCSymbol(@"BackBoardServices", "BKSDisplayBrightnessSet");
	});
}

static void JCChangeBrightness(float delta) {
	JCLoadBrightness();
	if (gBrightnessGet && gBrightnessSet) {
		gBrightnessSet(MIN(1.0f, MAX(0.0f, gBrightnessGet() + delta)), 1);
		return;
	}
	UIScreen *screen = UIScreen.mainScreen;
	screen.brightness = MIN(1.0, MAX(0.0, screen.brightness + delta));
}

#pragma mark - Media

static Boolean (*gMediaCommand)(uint32_t, NSDictionary *);

static BOOL JCHasMediaRemote(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		gMediaCommand = (Boolean (*)(uint32_t, NSDictionary *))JCSymbol(@"MediaRemote", "MRMediaRemoteSendCommand");
	});
	return gMediaCommand != NULL;
}

static BOOL JCMediaCommand(uint32_t command) {
	return JCHasMediaRemote() ? gMediaCommand(command, nil) : NO;
}

#pragma mark - Flashlight

static id<JCFlashlight> JCAVFlashlight(void) {
	static id<JCFlashlight> flashlight;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		Class cls = objc_getClass("AVFlashlight");
		if (cls && [cls instancesRespondToSelector:@selector(setFlashlightLevel:withError:)]) flashlight = [cls new];
	});
	return flashlight;
}

static double JCNumberResult(id object, SEL selector) {
	const char *type = [object methodSignatureForSelector:selector].methodReturnType;
	if (!type) return 0;
	if (type[0] == 'f') return JCMsg(float, id, SEL)(object, selector);
	if (type[0] == 'd') return JCMsg(double, id, SEL)(object, selector);
	return (double)JCMsg(long long, id, SEL)(object, selector);
}

static BOOL JCToggleFlashlight(BOOL justCheck) {
	// SpringBoard's own flashlight controller first (keeps Control Center's button in step).
	id controller = JCClassCall(JCClass("SBUIFlashlightController", @"SpringBoardUI"), @selector(sharedInstance));
	SEL on = @selector(turnFlashlightOnForReason:);
	SEL off = @selector(turnFlashlightOffForReason:);
	if (JCResponds(controller, on) && JCResponds(controller, off) && JCResponds(controller, @selector(level))) {
		if (justCheck) return YES;
		BOOL lit = JCNumberResult(controller, @selector(level)) > 0;
		JCMsg(void, id, SEL, id)(controller, lit ? off : on, @"JaxConfigurator");
		return YES;
	}
	id<JCFlashlight> flashlight = JCAVFlashlight();
	if ([flashlight respondsToSelector:@selector(flashlightLevel)]) {
		if (justCheck) return YES;
		float level = [flashlight flashlightLevel] > 0 ? 0.0f : 1.0f;
		[flashlight setFlashlightLevel:level withError:nil];
		return YES;
	}
	AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
	if (!device.hasTorch) return NO;
	if (justCheck) return YES;
	if ([device lockForConfiguration:nil]) {
		device.torchMode = device.torchActive ? AVCaptureTorchModeOff : AVCaptureTorchModeOn;
		[device unlockForConfiguration];
	}
	return YES;
}

#pragma mark - Toggles

static id JCWiFiManager(void) {
	return JCShared("SBWiFiManager");
}

static BOOL JCToggleWiFi(BOOL justCheck) {
	id wifi = JCWiFiManager();
	if (JCResponds(wifi, @selector(wiFiEnabled)) && JCResponds(wifi, @selector(setWiFiEnabled:))) {
		if (!justCheck) JCCallWithBool(wifi, @selector(setWiFiEnabled:), !JCGetBool(wifi, @selector(wiFiEnabled), NO));
		return YES;
	}
	if (JCResponds(wifi, @selector(isPowered)) && JCResponds(wifi, @selector(setPowered:))) {
		if (!justCheck) JCCallWithBool(wifi, @selector(setPowered:), !JCGetBool(wifi, @selector(isPowered), NO));
		return YES;
	}
	return NO;
}

static BOOL JCToggleBluetooth(BOOL justCheck) {
	id<JCBluetooth> bluetooth = JCClassCall(JCClass("BluetoothManager", @"BluetoothManager"), @selector(sharedInstance));
	if (![bluetooth respondsToSelector:@selector(setPowered:)] || ![bluetooth respondsToSelector:@selector(powered)]) return NO;
	if (justCheck) return YES;
	BOOL on = ![bluetooth powered];
	[bluetooth setPowered:on];
	if ([bluetooth respondsToSelector:@selector(setEnabled:)]) [bluetooth setEnabled:on];
	return YES;
}

static BOOL JCToggleAirplaneMode(BOOL justCheck) {
	id controller = JCShared("SBAirplaneModeController");
	if (JCResponds(controller, @selector(isInAirplaneMode)) && JCResponds(controller, @selector(setInAirplaneMode:))) {
		if (!justCheck) JCCallWithBool(controller, @selector(setInAirplaneMode:), !JCGetBool(controller, @selector(isInAirplaneMode), NO));
		return YES;
	}
	Class radiosClass = JCClass("RadiosPreferences", @"AppSupport");
	if (![radiosClass instancesRespondToSelector:@selector(setAirplaneMode:)]) return NO;
	if (justCheck) return YES;
	id<JCRadios> radios = [radiosClass new];
	radios.airplaneMode = !radios.airplaneMode;
	if ([radios respondsToSelector:@selector(synchronize)]) [radios synchronize];
	return YES;
}

static BOOL JCToggleRotationLock(BOOL justCheck) {
	id manager = JCShared("SBOrientationLockManager");
	if (!JCResponds(manager, @selector(isUserLocked)) || !JCResponds(manager, @selector(lock)) || !JCResponds(manager, @selector(unlock))) return NO;
	if (!justCheck) JCCall(manager, JCGetBool(manager, @selector(isUserLocked), NO) ? @selector(unlock) : @selector(lock));
	return YES;
}

static BOOL JCToggleDoNotDisturb(BOOL justCheck) {
	Class serviceClass = JCClass("DNDModeAssertionService", @"DoNotDisturb");
	Class detailsClass = objc_getClass("DNDModeAssertionDetails");
	SEL serviceFor = @selector(serviceForClientIdentifier:);
	SEL detailsFor = @selector(userRequestedAssertionDetailsWithIdentifier:modeIdentifier:lifetime:);
	if (![serviceClass respondsToSelector:serviceFor] || ![detailsClass respondsToSelector:detailsFor]) return NO;
	id<JCDNDService> service = JCMsg(id, Class, SEL, id)(serviceClass, serviceFor, @"com.apple.donotdisturb.control-center.module");
	if (![service respondsToSelector:@selector(activeModeAssertionWithError:)] || ![service respondsToSelector:@selector(takeModeAssertionWithDetails:error:)] || ![service respondsToSelector:@selector(invalidateAllActiveModeAssertionsWithError:)]) return NO;
	if (justCheck) return YES;
	if ([service activeModeAssertionWithError:nil]) {
		[service invalidateAllActiveModeAssertionsWithError:nil];
	} else {
		id details = JCMsg(id, Class, SEL, id, id, id)(detailsClass, detailsFor, @"com.apple.control-center.manual-toggle", @"com.apple.donotdisturb.mode.default", nil);
		if (details) [service takeModeAssertionWithDetails:details error:nil];
	}
	return YES;
}

static BOOL JCToggleLowPowerMode(BOOL justCheck) {
	id<JCLowPowerMode> lowPower = JCClassCall(JCClass("_PMLowPowerMode", @"LowPowerMode"), @selector(sharedInstance));
	if (![lowPower respondsToSelector:@selector(setPowerMode:fromSource:withCompletion:)]) return NO;
	if (justCheck) return YES;
	BOOL on = NSProcessInfo.processInfo.lowPowerModeEnabled;
	[lowPower setPowerMode:on ? 0 : 1 fromSource:@"SpringBoard" withCompletion:^(BOOL success, NSError *error) {
		if (!success) JCLog(@"Low Power Mode: %@", error);
	}];
	return YES;
}

static BOOL JCToggleDarkMode(BOOL justCheck) {
	Class modeClass = JCClass("UISUserInterfaceStyleMode", @"UIKitServices");
	if (![modeClass instancesRespondToSelector:@selector(initWithDelegate:)] || ![modeClass instancesRespondToSelector:@selector(setModeValue:)]) return NO;
	if (justCheck) return YES;
	id<JCStyleMode> mode = [(id<JCStyleMode>)[modeClass alloc] initWithDelegate:nil];
	mode.modeValue = mode.modeValue == 2 ? 1 : 2;
	return YES;
}

#pragma mark - System

static BOOL JCToggleSwitcher(BOOL justCheck) {
	id coordinator = JCShared("SBMainSwitcherControllerCoordinator") ?: JCShared("SBMainSwitcherViewController");
	SEL toggleAnimated = @selector(toggleMainSwitcherNoninteractivelyWithSource:animated:);
	SEL toggle = @selector(toggleSwitcherNoninteractivelyWithSource:);
	if (JCResponds(coordinator, toggleAnimated)) {
		if (!justCheck) JCMsg(void, id, SEL, long long, BOOL)(coordinator, toggleAnimated, 1, YES);
		return YES;
	}
	if (JCResponds(coordinator, toggle)) {
		if (!justCheck) JCMsg(void, id, SEL, long long)(coordinator, toggle, 1);
		return YES;
	}
	// A double press of the Home button opens it too.
	id actions = JCHomeButtonActions();
	if (!JCResponds(actions, @selector(performDoublePressDownActions))) return NO;
	if (!justCheck) {
		JCWithoutEvents(^{
			JCCall(actions, @selector(performDoublePressDownActions));
		});
	}
	return YES;
}

static BOOL JCToggleControlCenter(BOOL justCheck) {
	id controller = JCShared("SBControlCenterController");
	if (!JCResponds(controller, @selector(presentAnimated:))) return NO;
	if (justCheck) return YES;
	BOOL visible = JCGetBool(controller, @selector(isVisible), NO) || JCGetBool(controller, @selector(isPresented), NO);
	if (visible && JCCallWithBool(controller, @selector(dismissAnimated:), YES)) return YES;
	JCCallWithBool(controller, @selector(presentAnimated:), YES);
	return YES;
}

static BOOL JCToggleNotificationCenter(BOOL justCheck) {
	id manager = JCShared("SBCoverSheetPresentationManager");
	SEL present = @selector(setCoverSheetPresented:animated:withCompletion:);
	SEL presentWithOptions = @selector(setCoverSheetPresented:animated:options:withCompletion:);
	BOOL simple = JCResponds(manager, present);
	if (!simple && !JCResponds(manager, presentWithOptions)) return NO;
	if (justCheck) return YES;
	if (JCIsUILocked()) return YES; // the Lock Screen is the cover sheet already
	BOOL shown = JCGetBool(manager, @selector(isPresented), NO) || JCGetBool(manager, @selector(isVisible), NO);
	void (^done)(void) = ^{};
	if (simple) {
		JCMsg(void, id, SEL, BOOL, BOOL, id)(manager, present, !shown, YES, done);
	} else {
		JCMsg(void, id, SEL, BOOL, BOOL, unsigned long long, id)(manager, presentWithOptions, !shown, YES, 0, done);
	}
	return YES;
}

static BOOL JCSiri(BOOL justCheck) {
	id assistant = JCShared("SBAssistantController");
	SEL down = @selector(handleSiriButtonDownEventFromSource:activationEvent:);
	SEL up = @selector(handleSiriButtonUpEventFromSource:);
	if (JCResponds(assistant, down) && JCResponds(assistant, up)) {
		if (!justCheck) {
			JCMsg(void, id, SEL, long long, long long)(assistant, down, 1, 1);
			JCMsg(void, id, SEL, long long)(assistant, up, 1);
		}
		return YES;
	}
	// Holding the Home button starts Siri.
	id actions = JCHomeButtonActions();
	if (!JCResponds(actions, @selector(performLongPressActions))) return NO;
	if (!justCheck) {
		JCWithoutEvents(^{
			JCCall(actions, @selector(performLongPressActions));
		});
	}
	return YES;
}

static BOOL JCScreenshot(BOOL justCheck) {
	id springBoard = JCSpringBoard();
	if (JCResponds(springBoard, @selector(takeScreenshot))) {
		if (!justCheck) JCCall(springBoard, @selector(takeScreenshot));
		return YES;
	}
	id manager = JCGet(springBoard, @selector(screenshotManager)) ?: JCIvar(springBoard, "_screenshotManager");
	SEL save = @selector(saveScreenshotsWithCompletion:);
	if (JCResponds(manager, save)) {
		if (!justCheck) JCMsg(void, id, SEL, id)(manager, save, ^{});
		return YES;
	}
	if (!JCResponds(manager, @selector(saveScreenshots))) return NO;
	if (!justCheck) JCCall(manager, @selector(saveScreenshots));
	return YES;
}

static BOOL JCRespring(BOOL justCheck) {
	id systemService = JCClassCall(JCClass("FBSystemService", @"FrontBoard"), @selector(sharedInstance));
	if (JCResponds(systemService, @selector(exitAndRelaunch:))) {
		if (!justCheck) JCCallWithBool(systemService, @selector(exitAndRelaunch:), YES);
		return YES;
	}
	Class relaunch = JCClass("SBSRelaunchAction", @"SpringBoardServices");
	id service = JCClassCall(JCClass("FBSSystemService", @"FrontBoardServices"), @selector(sharedService));
	SEL make = @selector(actionWithReason:options:targetURL:);
	if (![relaunch respondsToSelector:make] || !JCResponds(service, @selector(sendActions:withResult:))) return NO;
	if (!justCheck) {
		id action = JCMsg(id, Class, SEL, id, unsigned long long, id)(relaunch, make, @"RestartRenderServer", 4, nil); // 4: fade to black
		if (action) JCMsg(void, id, SEL, id, id)(service, @selector(sendActions:withResult:), [NSSet setWithObject:action], nil);
	}
	return YES;
}

static BOOL JCLock(BOOL justCheck) {
	id springBoard = JCSpringBoard();
	if (JCResponds(springBoard, @selector(_simulateLockButtonPress))) {
		if (!justCheck) {
			JCWithoutEvents(^{
				JCCall(springBoard, @selector(_simulateLockButtonPress));
			});
		}
		return YES;
	}
	id manager = JCShared("SBLockScreenManager");
	SEL lock = @selector(lockUIFromSource:withOptions:);
	if (!JCResponds(manager, lock)) return NO;
	if (!justCheck) JCMsg(void, id, SEL, long long, id)(manager, lock, 1, nil);
	return YES;
}

#pragma mark - Apps

static NSString *JCNowPlayingBundleID(void) {
	id media = JCShared("SBMediaController");
	NSString *bundleID = JCGet(JCGet(media, @selector(nowPlayingApplication)), @selector(bundleIdentifier));
	return [bundleID isKindOfClass:NSString.class] ? bundleID : nil;
}

static void JCCloseCurrentApp(void) {
	NSString *bundleID = JCFrontmostBundleID();
	if (!bundleID) return;
	JCGoHome();
	JCAfter(0.4, ^{
		JCTerminate(bundleID);
	});
}

static void JCQuitAllApps(void) {
	NSArray *running = JCGet(JCShared("SBApplicationController"), @selector(runningApplications));
	if (![running isKindOfClass:NSArray.class]) return;
	NSString *keep = JCNowPlayingBundleID();
	if (JCFrontmostBundleID()) JCGoHome();
	JCAfter(0.4, ^{
		for (id application in running) {
			NSString *bundleID = JCGet(application, @selector(bundleIdentifier));
			if (![bundleID isKindOfClass:NSString.class] || [bundleID isEqualToString:keep]) continue;
			JCTerminate(bundleID);
		}
	});
}

#pragma mark - Custom

static void JCRunCommand(NSString *command) {
	if (!command.length) return;
	NSString *shell = nil;
	for (NSString *candidate in @[[JCCatalog jailbreakPath:@"/bin/sh"], [JCCatalog jailbreakPath:@"/usr/bin/sh"], [JCCatalog jailbreakPath:@"/bin/bash"], [JCCatalog jailbreakPath:@"/usr/bin/bash"], @"/bin/sh"]) {
		if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
			shell = candidate;
			break;
		}
	}
	if (!shell) {
		JCToast(@"Jax Configurator: there's no shell to run the command with.");
		return;
	}
	NSMutableArray *path = [NSMutableArray array];
	for (NSString *directory in @[@"/usr/local/bin", @"/usr/bin", @"/bin", @"/usr/sbin", @"/sbin"]) [path addObject:[JCCatalog jailbreakPath:directory]];
	[path addObjectsFromArray:@[@"/usr/bin", @"/bin", @"/usr/sbin", @"/sbin"]];
	NSString *pathVariable = [@"PATH=" stringByAppendingString:[path componentsJoinedByString:@":"]];

	char *argv[] = {(char *)"sh", (char *)"-c", (char *)command.UTF8String, NULL};
	char *envp[] = {(char *)pathVariable.UTF8String, (char *)"HOME=/var/mobile", (char *)"USER=mobile", (char *)"LOGNAME=mobile", NULL};
	posix_spawn_file_actions_t files;
	posix_spawn_file_actions_init(&files);
	posix_spawn_file_actions_addopen(&files, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
	posix_spawn_file_actions_addopen(&files, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
	posix_spawn_file_actions_addopen(&files, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
	pid_t pid = 0;
	int result = posix_spawn(&pid, shell.fileSystemRepresentation, &files, NULL, argv, envp);
	posix_spawn_file_actions_destroy(&files);
	if (result != 0) {
		JCToast([NSString stringWithFormat:@"Jax Configurator: couldn't run the command (%s).", strerror(result)]);
		return;
	}
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		int status = 0;
		waitpid(pid, &status, 0);
	});
}

// Scroll to Top and Scroll to Bottom. SpringBoard can't reach an app's views, so the app in front scrolls itself:
// JaxConfiguratorApps.dylib, loaded into apps, listens for a Darwin notification with its bundle id in the name.
static BOOL JCCanScroll(void) {
	return [NSFileManager.defaultManager fileExistsAtPath:[JCCatalog jailbreakPath:@"/Library/MobileSubstrate/DynamicLibraries/JaxConfiguratorApps.dylib"]];
}

static void JCScrollFrontApp(const char *prefix) {
	NSString *bundleID = JCFrontmostBundleID(); // nil at the Home Screen and the Lock Screen: nothing to scroll
	if (bundleID.length) notify_post([@(prefix) stringByAppendingString:bundleID].UTF8String);
}

static NSURL *JCShortcutURL(NSString *name) {
	NSMutableCharacterSet *allowed = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
	[allowed removeCharactersInString:@"&=+?#"];
	NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:allowed];
	return encoded ? [NSURL URLWithString:[@"shortcuts://run-shortcut?name=" stringByAppendingString:encoded]] : nil;
}

#pragma mark - The list

static void JCLoadActions(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		gActions = [NSMutableDictionary dictionary];
		JCCheck always = ^BOOL {
			return YES;
		};

		JCDefine(@"home", ^BOOL {
			return JCResponds(JCSpringBoard(), @selector(_simulateHomeButtonPress)) || JCResponds(JCHomeButtonActions(), @selector(performSinglePressUpActions));
		}, ^(NSString *parameter) {
			JCGoHome();
		});
		JCDefine(@"lock", ^BOOL { return JCLock(YES); }, ^(NSString *parameter) { JCLock(NO); });
		JCDefine(@"switcher", ^BOOL { return JCToggleSwitcher(YES); }, ^(NSString *parameter) { JCToggleSwitcher(NO); });
		JCDefine(@"controlcenter", ^BOOL { return JCToggleControlCenter(YES); }, ^(NSString *parameter) { JCToggleControlCenter(NO); });
		JCDefine(@"notificationcenter", ^BOOL { return JCToggleNotificationCenter(YES); }, ^(NSString *parameter) { JCToggleNotificationCenter(NO); });
		JCDefine(@"siri", ^BOOL { return JCSiri(YES); }, ^(NSString *parameter) { JCSiri(NO); });
		JCDefine(@"screenshot", ^BOOL { return JCScreenshot(YES); }, ^(NSString *parameter) { JCScreenshot(NO); });
		JCDefine(@"respring", ^BOOL { return JCRespring(YES); }, ^(NSString *parameter) { JCRespring(NO); });
		JCDefine(@"nothing", always, ^(NSString *parameter) {});

		JCDefine(@"flashlight", ^BOOL { return JCToggleFlashlight(YES); }, ^(NSString *parameter) { JCToggleFlashlight(NO); });
		JCDefine(@"wifi", ^BOOL { return JCToggleWiFi(YES); }, ^(NSString *parameter) { JCToggleWiFi(NO); });
		JCDefine(@"bluetooth", ^BOOL { return JCToggleBluetooth(YES); }, ^(NSString *parameter) { JCToggleBluetooth(NO); });
		JCDefine(@"airplane", ^BOOL { return JCToggleAirplaneMode(YES); }, ^(NSString *parameter) { JCToggleAirplaneMode(NO); });
		JCDefine(@"rotationlock", ^BOOL { return JCToggleRotationLock(YES); }, ^(NSString *parameter) { JCToggleRotationLock(NO); });
		JCDefine(@"dnd", ^BOOL { return JCToggleDoNotDisturb(YES); }, ^(NSString *parameter) { JCToggleDoNotDisturb(NO); });
		JCDefine(@"lowpower", ^BOOL { return JCToggleLowPowerMode(YES); }, ^(NSString *parameter) { JCToggleLowPowerMode(NO); });
		JCDefine(@"darkmode", ^BOOL { return JCToggleDarkMode(YES); }, ^(NSString *parameter) { JCToggleDarkMode(NO); });

		// MediaRemote commands: 2 toggle play/pause, 4 next track, 5 previous track.
		JCCheck media = ^BOOL { return JCHasMediaRemote(); };
		JCDefine(@"playpause", media, ^(NSString *parameter) { JCMediaCommand(2); });
		JCDefine(@"nexttrack", media, ^(NSString *parameter) { JCMediaCommand(4); });
		JCDefine(@"previoustrack", media, ^(NSString *parameter) { JCMediaCommand(5); });
		JCCheck volume = ^BOOL { return JCCanChangeVolume(); };
		JCDefine(@"volumeup", volume, ^(NSString *parameter) { JCChangeSystemVolume(YES); });
		JCDefine(@"volumedown", volume, ^(NSString *parameter) { JCChangeSystemVolume(NO); });

		JCDefine(@"brightnessup", always, ^(NSString *parameter) { JCChangeBrightness(0.1f); });
		JCDefine(@"brightnessdown", always, ^(NSString *parameter) { JCChangeBrightness(-0.1f); });

		JCCheck scroll = ^BOOL { return JCCanScroll(); };
		JCDefine(@"scrolltop", scroll, ^(NSString *parameter) { JCScrollFrontApp(JCNotifyScrollTopPrefix); });
		JCDefine(@"scrolldown", scroll, ^(NSString *parameter) { JCScrollFrontApp(JCNotifyScrollDownPrefix); });

		JCCheck launch = ^BOOL {
			return [UIApplication.sharedApplication respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)] || [JCWorkspace() respondsToSelector:@selector(openApplicationWithBundleID:)];
		};
		JCDefine(@"app", launch, ^(NSString *parameter) { JCOpenApp(parameter); });
		JCDefine(@"lastapp", launch, ^(NSString *parameter) {
			NSString *previous = JCPreviousAppBundleID();
			if (previous) JCOpenApp(previous);
		});
		JCDefine(@"closeapp", ^BOOL { return JCCanTerminate(); }, ^(NSString *parameter) { JCCloseCurrentApp(); });
		JCDefine(@"quitall", ^BOOL {
			return JCCanTerminate() && JCResponds(JCShared("SBApplicationController"), @selector(runningApplications));
		}, ^(NSString *parameter) {
			JCQuitAllApps();
		});

		JCDefine(@"url", always, ^(NSString *parameter) { JCOpenURL([NSURL URLWithString:parameter]); });
		JCDefine(@"shortcut", always, ^(NSString *parameter) { JCOpenURL(JCShortcutURL(parameter)); });
		JCDefine(@"command", always, ^(NSString *parameter) { JCRunCommand(parameter); });
		JCDefine(@"notify", always, ^(NSString *parameter) {
			if (parameter.length) notify_post(parameter.UTF8String);
		});
	});
}

void JCRunAction(NSString *action, NSString *event) {
	if (![action isKindOfClass:NSString.class] || !action.length) return;
	JCLoadActions();
	NSString *identifier = [JCCatalog identifierOfAction:action];
	if ([identifier isEqualToString:@"ext"]) {
		JCItem *item = [JCCatalog actionItemWithIdentifier:action];
		if (item.notification.length) notify_post(item.notification.UTF8String);
		return;
	}
	JCActionImplementation *implementation = gActions[identifier];
	if (!implementation) {
		JCLog(@"unknown action %@", action);
		return;
	}
	// A private method that changed shape can throw; that shouldn't take SpringBoard down with it.
	@try {
		implementation.perform([JCCatalog parameterOfAction:action]);
	} @catch (NSException *exception) {
		JCLog(@"%@ failed: %@", action, exception);
		JCToast([NSString stringWithFormat:@"Jax Configurator: “%@” didn't work on this iOS version.", [JCCatalog titleOfAction:action]]);
	}
}

BOOL JCActionIsAvailable(NSString *identifier) {
	JCLoadActions();
	if ([identifier hasPrefix:@"ext:"]) return YES;
	JCActionImplementation *implementation = gActions[identifier];
	if (!implementation) return NO;
	@try {
		return implementation.check ? implementation.check() : YES;
	} @catch (NSException *exception) {
		JCLog(@"%@ check failed: %@", identifier, exception);
		return NO;
	}
}
