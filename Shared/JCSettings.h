// Jax Configurator — reading and writing the settings, the same way from SpringBoard, Settings and configuratorctl.

#import <Foundation/Foundation.h>

@interface JCSettings : NSObject

+ (void)synchronize; // pick up changes another process made
+ (id)objectForKey:(NSString *)key;
+ (void)setObject:(id)object forKey:(NSString *)key; // nil removes the key
+ (BOOL)boolForKey:(NSString *)key fallback:(BOOL)fallback;
+ (double)doubleForKey:(NSString *)key fallback:(double)fallback;

// { event id: { mode: [action, ...] } }
+ (NSDictionary<NSString *, NSDictionary<NSString *, NSArray<NSString *> *> *> *)assignments;
+ (NSArray<NSString *> *)actionsForEvent:(NSString *)event mode:(NSString *)mode;
+ (void)setActions:(NSArray<NSString *> *)actions forEvent:(NSString *)event mode:(NSString *)mode;
+ (NSUInteger)numberOfAssignmentsInMode:(NSString *)mode;

+ (void)postChanged; // tell SpringBoard to reload
+ (void)sendCommand:(NSDictionary *)command; // { type: event|action|report, id, mode }

@end
