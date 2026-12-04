// Jax Configurator Settings — a searchable list of apps. Two uses: picking the app for "Open App…" (one app, then back),
// and, opened from the first page, the apps Jax Configurator stays out of (checkmarks, saved as you go).

#import <Preferences/PSViewController.h>

typedef void (^JCPAppPicked)(NSString *bundleID);

@interface JCPAppPickerController : PSViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
- (instancetype)initPickingAppWithHandler:(JCPAppPicked)handler;
@end
