// Jax Configurator — names shared by the tweak (SpringBoard), the Settings pane and configuratorctl.

#import <Foundation/Foundation.h>

#define JC_VERSION @"0.2.2"

// Settings live in /var/mobile/Library/Preferences/com.alienjax.configurator.plist, read and written through cfprefsd.
#define JCDomain @"com.alienjax.configurator"

// Darwin notifications.
#define JCNotifySettingsChanged "com.alienjax.configurator/settings-changed" // Settings or configuratorctl changed something
#define JCNotifyCommand "com.alienjax.configurator/command"                  // a command is waiting under JCKeyCommand
#define JCNotifyReportReady "com.alienjax.configurator/report-ready"         // SpringBoard wrote JCKeyReport
// Scroll to Top and Scroll to Bottom: SpringBoard posts one of these with the bundle id of the app in front added to
// the end, and that app scrolls itself (JaxConfiguratorApps.dylib, Apps/JCApps.m).
#define JCNotifyScrollTopPrefix "com.alienjax.configurator/scroll-top/"
#define JCNotifyScrollDownPrefix "com.alienjax.configurator/scroll-down/"

// Setting keys.
#define JCKeyEnabled @"Enabled"           // BOOL, default YES
#define JCKeyAssignments @"Assignments"   // { event id: { mode: [action, ...] } }
#define JCKeyDisabledApps @"DisabledApps" // [bundle id]: events are ignored while one of these apps is open
#define JCKeyHaptics @"Haptics"           // BOOL, default YES: a light tap when a gesture or button runs actions
#define JCKeyHoldDuration @"HoldDuration" // seconds a volume button is held before "Hold" happens
#define JCKeyDiagnostics @"Diagnostics"   // BOOL, default NO: show a note on screen for every event
#define JCKeyCommand @"Command"           // { type: event|action|report, id, mode, nonce }
#define JCKeyReport @"Report"             // what SpringBoard found it can do on this iOS version
#define JCKeyLicenseEmail @"LicenseEmail" // the email address the registration code was made for
#define JCKeyLicenseKey @"LicenseKey"     // the registration code: "JAX-" and 16 letters and digits

// Modes: where the phone is when an event happens. "Anywhere" is used wherever the more specific mode has nothing.
#define JCModeAnywhere @"anywhere"
#define JCModeHomeScreen @"homescreen"
#define JCModeApp @"app"
#define JCModeLockScreen @"lockscreen"

#define JCDefaultHoldDuration 0.5
#define JCMinimumHoldDuration 0.3
#define JCMaximumHoldDuration 1.2
