// Jax Configurator Settings — the actions one event runs in one place, and every action there is to add.

#import <Preferences/PSViewController.h>

@class JCItem;

@interface JCPActionsController : PSViewController <UITableViewDataSource, UITableViewDelegate>
- (instancetype)initWithEvent:(JCItem *)event mode:(NSString *)mode;
@end
