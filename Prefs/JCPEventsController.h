// Jax Configurator Settings — every event that can be assigned in one place (Anywhere, Home Screen, apps, Lock Screen),
// with what's assigned to it.

#import <Preferences/PSViewController.h>

@interface JCPEventsController : PSViewController <UITableViewDataSource, UITableViewDelegate>
- (instancetype)initWithMode:(NSString *)mode;
@end
