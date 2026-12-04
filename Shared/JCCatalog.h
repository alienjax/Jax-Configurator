// Jax Configurator — every event (something you do) and action (something that happens) the tweak knows,
// plus the ones other tweaks add with a plist in /var/jb/Library/JaxConfigurator/Extensions (see README).

#import <Foundation/Foundation.h>

typedef NS_OPTIONS(NSUInteger, JCModeMask) {
	JCModeMaskAnywhere = 1 << 0,
	JCModeMaskHomeScreen = 1 << 1,
	JCModeMaskApp = 1 << 2,
	JCModeMaskLockScreen = 1 << 3,
	JCModeMaskAll = (1 << 4) - 1,
};

typedef NS_ENUM(NSInteger, JCParameter) {
	JCParameterNone = 0,
	JCParameterApp,  // a bundle identifier, picked from a list of apps
	JCParameterText, // typed in: a URL, a shortcut's name, a command...
};

@interface JCItem : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *group;
@property (nonatomic, copy) NSString *note;          // a sentence shown with the item in Settings
@property (nonatomic) JCModeMask modes;              // events: where they can be assigned
@property (nonatomic) BOOL quiet;                    // events: a state change, so no haptic tap
@property (nonatomic) JCParameter parameter;         // actions: what the action needs to know
@property (nonatomic, copy) NSString *prompt;        // actions with text: what to type
@property (nonatomic, copy) NSString *placeholder;   // actions with text: an example
@property (nonatomic, copy) NSString *notification;  // extension items: the Darwin notification behind them
@end

@interface JCCatalog : NSObject

+ (NSArray<NSString *> *)modes; // anywhere, homescreen, app, lockscreen
+ (NSString *)titleForMode:(NSString *)mode;
+ (JCModeMask)maskForMode:(NSString *)mode;

+ (NSArray<JCItem *> *)events;
+ (NSArray<JCItem *> *)actions;
+ (JCItem *)eventWithIdentifier:(NSString *)identifier;
+ (JCItem *)actionItemWithIdentifier:(NSString *)identifier;

// Groups in the order they first appear, and the items of one group.
+ (NSArray<NSString *> *)groupsOfItems:(NSArray<JCItem *> *)items;
+ (NSArray<JCItem *> *)items:(NSArray<JCItem *> *)items inGroup:(NSString *)group;
+ (NSString *)noteForGroup:(NSString *)group;

// An action, as stored, is "<id>" or "<id>:<parameter>": "flashlight", "app:com.apple.camera", "ext:com.x.toggle".
+ (NSString *)identifierOfAction:(NSString *)action;
+ (NSString *)parameterOfAction:(NSString *)action;
+ (NSString *)actionWithIdentifier:(NSString *)identifier parameter:(NSString *)parameter;
+ (NSString *)titleOfAction:(NSString *)action; // "Flashlight", "Open com.apple.camera", "Run “Morning”"

// Extensions: plists other tweaks install to add events and actions.
+ (NSString *)extensionsDirectory;
+ (void)reloadExtensions;

// The jailbreak's root: /var/jb on rootless jailbreaks such as Dopamine, / otherwise.
+ (NSString *)jailbreakPath:(NSString *)path;

@end
