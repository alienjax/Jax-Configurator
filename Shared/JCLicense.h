// Jax Configurator — registration: an email address and the code the JAX License Generator made for it, the same kind
// of code as Jax Cadence's. Without one, Jax Configurator runs one action; with one, every action that's assigned.

#import <Foundation/Foundation.h>

#define JCLicenseKeyLength 20 // "JAX-" and 16 letters and digits
#define JCFreeActionLimit 1   // actions the free version runs
#define JCPurchaseURL @"https://opentipjar.com/share/jax"

@interface JCLicense : NSObject

+ (NSString *)normalizedEmail:(NSString *)email; // without spaces around it, in lower case
+ (BOOL)isPlausibleEmail:(NSString *)email;       // looks like name@domain.tld
+ (NSString *)normalizedKey:(NSString *)key;      // upper case, no spaces; O, I and L after "JAX-" read as 0, 1 and 1
+ (BOOL)isKey:(NSString *)key validForEmail:(NSString *)email;

// The registration saved in the settings.
+ (BOOL)isRegistered;
+ (NSString *)registeredEmail; // nil unless registered
+ (BOOL)registerEmail:(NSString *)email key:(NSString *)key; // saves both, and tells SpringBoard, only if they belong together
+ (void)removeRegistration;

// The free version's limit.
+ (NSUInteger)numberOfActionsIn:(NSDictionary *)assignments;
// Every assignment when registered. Otherwise only the first JCFreeActionLimit actions: the places are looked through in
// the order Anywhere, Home Screen, In Apps, Lock Screen and, in each one, the events in the order Settings lists them.
+ (NSDictionary *)assignmentsThatRun:(NSDictionary *)assignments registered:(BOOL)registered;

@end
