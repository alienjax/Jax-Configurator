// Jax Configurator — events that come from the system rather than from a button or a gesture: locking, the screen going
// on and off, the charger, headphones, the Ring/Silent switch, and shaking the phone.

#import "JCConfigurator.h"
#import <notify.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMotion/CoreMotion.h>

static BOOL gHaveLock, gLocked;
static BOOL gHaveScreen, gScreenOff;
static BOOL gHavePower, gCharging;
static BOOL gHeadphones;
static BOOL gHaveRinger, gRingerMuted;
static CMMotionManager *gMotion;
static NSOperationQueue *gMotionQueue;

static uint64_t JCNotifyState(int token) {
	uint64_t state = 0;
	notify_get_state(token, &state);
	return state;
}

#pragma mark - Lock

void JCCheckLockTransition(void) {
	BOOL locked = JCIsUILocked();
	if (!gHaveLock) {
		gHaveLock = YES;
		gLocked = locked;
		return;
	}
	if (locked == gLocked) return;
	gLocked = locked;
	JCHandleEvent(locked ? @"device.locked" : @"device.unlocked");
}

// Calls handler on every change, and once right away (starting = YES) to read the current state.
static void JCWatch(const char *name, void (^handler)(int token, BOOL starting)) {
	int token = 0;
	if (notify_register_dispatch(name, &token, dispatch_get_main_queue(), ^(int t) {
		handler(t, NO);
	}) == NOTIFY_STATUS_OK) {
		handler(token, YES);
	}
}

#pragma mark - Shake

static NSTimeInterval gPeaks[6];
static NSUInteger gNextPeak;
static NSTimeInterval gLastShake;

// Runs on gMotionQueue. A shake is four sharp jolts (well above gravity) within 0.8 s.
static void JCShakeSample(CMAcceleration a, NSTimeInterval time) {
	double jolt = fabs(sqrt(a.x * a.x + a.y * a.y + a.z * a.z) - 1.0);
	if (jolt < 1.2) return;
	NSTimeInterval previous = gPeaks[(gNextPeak + 5) % 6];
	if (time - previous < 0.08) return; // the same jolt
	gPeaks[gNextPeak] = time;
	gNextPeak = (gNextPeak + 1) % 6;
	NSUInteger recent = 0;
	for (int i = 0; i < 6; i++) {
		if (gPeaks[i] > 0 && time - gPeaks[i] <= 0.8) recent++;
	}
	if (recent >= 4 && time - gLastShake > 1.5) {
		gLastShake = time;
		dispatch_async(dispatch_get_main_queue(), ^{
			JCHandleEvent(@"motion.shake");
		});
	}
}

static void JCUpdateShakeMonitor(void) {
	BOOL wanted = JCIsEventAssignedAnywhere(@"motion.shake") && !gScreenOff;
	if (!gMotion) {
		if (!wanted) return;
		gMotion = [CMMotionManager new];
		gMotionQueue = [NSOperationQueue new];
		gMotionQueue.maxConcurrentOperationCount = 1;
		gMotionQueue.name = @"com.alienjax.configurator.motion";
	}
	if (!gMotion.accelerometerAvailable || wanted == gMotion.accelerometerActive) return;
	if (wanted) {
		gMotion.accelerometerUpdateInterval = 1.0 / 30.0;
		[gMotion startAccelerometerUpdatesToQueue:gMotionQueue withHandler:^(CMAccelerometerData *data, NSError *error) {
			if (data) JCShakeSample(data.acceleration, data.timestamp);
		}];
	} else {
		[gMotion stopAccelerometerUpdates];
	}
}

#pragma mark - Headphones and the Ring/Silent switch

static BOOL JCRouteHasHeadphones(AVAudioSessionRouteDescription *route) {
	NSArray *headphones = @[AVAudioSessionPortHeadphones, AVAudioSessionPortBluetoothA2DP, AVAudioSessionPortBluetoothLE, AVAudioSessionPortBluetoothHFP];
	for (AVAudioSessionPortDescription *port in route.outputs) {
		if ([headphones containsObject:port.portType]) return YES;
	}
	return NO;
}

static BOOL JCReadRingerMuted(uint64_t notifyState) {
	id springBoard = JCSpringBoard();
	id ringer = JCGet(springBoard, @selector(ringerControl)) ?: JCIvar(springBoard, "_ringerControl");
	if (JCResponds(ringer, @selector(isRingerMuted))) return JCMsg(BOOL, id, SEL)(ringer, @selector(isRingerMuted));
	return notifyState == 0; // the switch's notification: 1 = ring, 0 = silent
}

#pragma mark - Start

void JCStartSystemMonitors(void) {
	JCCheckLockTransition();
	JCWatch("com.apple.springboard.lockstate", ^(int token, BOOL starting) {
		dispatch_async(dispatch_get_main_queue(), ^{
			JCCheckLockTransition();
		});
	});
	JCWatch("com.apple.springboard.lockcomplete", ^(int token, BOOL starting) {
		dispatch_async(dispatch_get_main_queue(), ^{
			JCCheckLockTransition();
		});
	});

	JCWatch("com.apple.springboard.hasBlankedScreen", ^(int token, BOOL starting) {
		BOOL off = JCNotifyState(token) != 0;
		if (!starting) JCCheckLockTransition();
		if (gHaveScreen && off == gScreenOff) return;
		BOOL changed = gHaveScreen;
		gHaveScreen = YES;
		gScreenOff = off;
		JCUpdateShakeMonitor();
		if (changed && !starting) JCHandleEvent(off ? @"screen.off" : @"screen.on");
	});

	JCWatch("com.apple.springboard.ringerstate", ^(int token, BOOL starting) {
		uint64_t state = JCNotifyState(token);
		// SpringBoard updates its ringer control right after posting; read it a moment later.
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			BOOL muted = JCReadRingerMuted(state);
			if (gHaveRinger && muted == gRingerMuted) return;
			BOOL changed = gHaveRinger;
			gHaveRinger = YES;
			gRingerMuted = muted;
			if (changed && !starting) JCHandleEvent(muted ? @"ringer.silent" : @"ringer.ring");
		});
	});

	UIDevice *device = UIDevice.currentDevice;
	device.batteryMonitoringEnabled = YES;
	if (device.batteryState != UIDeviceBatteryStateUnknown) {
		gHavePower = YES;
		gCharging = device.batteryState != UIDeviceBatteryStateUnplugged;
	}
	[[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceBatteryStateDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
		UIDeviceBatteryState batteryState = UIDevice.currentDevice.batteryState;
		if (batteryState == UIDeviceBatteryStateUnknown) return;
		BOOL charging = batteryState != UIDeviceBatteryStateUnplugged;
		if (gHavePower && charging == gCharging) return;
		BOOL changed = gHavePower;
		gHavePower = YES;
		gCharging = charging;
		if (changed) JCHandleEvent(charging ? @"power.connected" : @"power.disconnected");
	}];

	gHeadphones = JCRouteHasHeadphones([AVAudioSession sharedInstance].currentRoute);
	[[NSNotificationCenter defaultCenter] addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
		BOOL connected = JCRouteHasHeadphones([AVAudioSession sharedInstance].currentRoute);
		if (connected == gHeadphones) return;
		gHeadphones = connected;
		JCHandleEvent(connected ? @"headphones.connected" : @"headphones.disconnected");
	}];

	JCUpdateShakeMonitor();
}

void JCSystemMonitorsSettingsChanged(void) {
	JCUpdateShakeMonitor();
}

NSDictionary<NSString *, NSNumber *> *JCSystemEventsReport(void) {
	BOOL lock = [objc_getClass("SBLockScreenManager") instancesRespondToSelector:@selector(isUILocked)];
	BOOL motion = [CMMotionManager new].accelerometerAvailable;
	return @{
		@"motion.shake": @(motion),
		@"device.locked": @(lock),
		@"device.unlocked": @(lock),
		@"screen.on": @YES,
		@"screen.off": @YES,
		@"power.connected": @YES,
		@"power.disconnected": @YES,
		@"headphones.connected": @YES,
		@"headphones.disconnected": @YES,
		@"ringer.silent": @YES,
		@"ringer.ring": @YES,
	};
}
