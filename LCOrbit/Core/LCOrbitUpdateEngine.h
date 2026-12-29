#import <Foundation/Foundation.h>
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitUpdateQueue.h"

FOUNDATION_EXPORT NSString *const LCOrbitUpdatesDidChangeNotification;

@interface LCOrbitUpdateEngine : NSObject
+ (NSDictionary<NSString *, NSString *> *)legacyKeyMap;
+ (NSArray<NSDictionary *> *)installedApps;
+ (NSDictionary<NSString *, NSDictionary *> *)updates;
+ (void)revalidate;
+ (void)checkForced:(BOOL)force
          gitHubToken:(NSString *)token
             progress:(void (^)(NSInteger done, NSInteger total, NSString *stage))progress
           completion:(void (^)(NSDictionary *summary))completion;
+ (NSDictionary *)ipaInfoAtPath:(NSString *)path;
+ (void)recordInstalledUpdate:(NSDictionary *)update info:(NSDictionary *)info;
@end
