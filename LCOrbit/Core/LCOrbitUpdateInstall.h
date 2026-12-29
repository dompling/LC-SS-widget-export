#import <UIKit/UIKit.h>
#import "LCOrbitUpdateQueue.h"

@interface LCOrbitUpdateInstall : NSObject
+ (void)installBundle:(NSString *)bundleID presenter:(UIViewController *)presenter;
+ (void)toggleBatch:(UINavigationBar *)bar;
+ (BOOL)busy;
+ (LCOrbitUpdateProgress *)progressForBundle:(NSString *)bundleID;
@end
