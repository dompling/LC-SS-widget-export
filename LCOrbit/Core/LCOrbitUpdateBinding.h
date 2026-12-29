#import <Foundation/Foundation.h>

@interface LCOrbitUpdateBinding : NSObject
+ (NSDictionary<NSString *,NSString *> *)bindings;
+ (NSDictionary<NSString *,NSDictionary *> *)candidates;
+ (NSDictionary<NSString *,NSArray<NSDictionary *> *> *)sectionsForApps:(NSArray<NSDictionary *> *)apps;
+ (BOOL)bindRepo:(NSString *)repo bundleID:(NSString *)bundleID;
+ (void)unbindBundleID:(NSString *)bundleID;
+ (NSArray<NSDictionary *> *)ignoredEntries;
+ (NSString *)channelForBundleID:(NSString *)bundleID;
+ (void)setChannel:(NSString *)channel bundleID:(NSString *)bundleID;
+ (NSString *)ignoredVersionForBundleID:(NSString *)bundleID;
+ (void)setAppIgnored:(BOOL)ignored bundleID:(NSString *)bundleID;
+ (void)setIgnoredVersion:(NSString *)version bundleID:(NSString *)bundleID;
+ (BOOL)isIgnored:(NSString *)bundleID version:(NSString *)version;
@end
