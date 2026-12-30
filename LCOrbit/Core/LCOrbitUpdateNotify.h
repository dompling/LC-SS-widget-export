#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 系统通知：有新的 App 更新时发一条本地通知（已通知过的版本不重复发）。
/// 与 LCUpdateChecker 的 NotifyNewUpdates 语义一致：新发现必发，同版本不重发。
@interface LCOrbitUpdateNotify : NSObject
+ (void)notifyNewUpdatesFrom:(NSDictionary<NSString *, NSDictionary *> *)previous
                          to:(NSDictionary<NSString *, NSDictionary *> *)current;
@end

@interface LCOrbitUpdateNotify (Presentation)
+ (void)prepareForegroundNotifications;
@end

NS_ASSUME_NONNULL_END
