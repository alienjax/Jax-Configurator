// Jax Configurator Settings — installed apps: names and icons for the app picker and for "Open App" actions.

#import <UIKit/UIKit.h>

@interface JCPApp : NSObject
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *name;
@end

@interface JCPApps : NSObject
+ (NSArray<JCPApp *> *)installedApps; // visible apps, sorted by name; slow the first time, so not on the main thread
+ (NSString *)nameForBundleID:(NSString *)bundleID;
+ (UIImage *)iconForBundleID:(NSString *)bundleID; // 29 pt
+ (NSString *)titleOfAction:(NSString *)action; // like +[JCCatalog titleOfAction:], with app names
+ (UIImage *)iconForAction:(NSString *)action; // the app's icon for "Open App" actions, nil otherwise
@end
