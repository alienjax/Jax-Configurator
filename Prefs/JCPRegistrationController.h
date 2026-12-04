// Jax Configurator Settings — Registration: the email address and registration code that unlock the full version, like
// Jax Cadence's registration window. Left blank, it's the free version, which runs one action.

#import <Preferences/PSViewController.h>

@interface JCPRegistrationController : PSViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>

// What the free version runs, e.g. "Home Button: Double Press (Anywhere) → Flashlight"; nil when nothing is assigned.
+ (NSString *)descriptionOfFreeAction;

// Shown when the free version's one action is taken: use the new action instead (when useInstead is given), enter a
// registration code, or buy one.
+ (void)offerFullVersionFrom:(UIViewController *)controller useInstead:(void (^)(void))useInstead;

@end
