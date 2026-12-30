#import <UIKit/UIKit.h>
#import "LCOrbitUpdateQueue.h"

@interface LCOrbitUpdateInstall : NSObject
+ (void)installBundle:(NSString *)bundleID presenter:(UIViewController *)presenter;
+ (void)toggleBatch:(UINavigationBar *)bar;
+ (BOOL)busy;
+ (void)observeAppsToolbar:(UINavigationBar *)bar;
+ (LCOrbitUpdateProgress *)progressForBundle:(NSString *)bundleID;
/// 取消单个 App 的更新。等待中/下载中可取消；签名、安装阶段拒绝（返回 NO），
/// 避免损坏应用。取消的是当前项时会自动开始队列里的下一个 App。
+ (BOOL)cancelBundle:(NSString *)bundleID;
/// 该 App 是否正在更新（等待 / 下载 / 安装，蒙版显示中）。
+ (BOOL)isUpdatingBundle:(NSString *)bundleID;
/// 启动守卫：正在更新的 App 不允许打开。
/// 等待中/下载中会顺手取消该 App 的更新；安装中只拒绝、不中断。
+ (BOOL)blocksLaunchForBundle:(NSString *)bundleID error:(NSError **)error;
/// 同上，入参是 guest 字典（GuestService / Multitask 的 app 字典，带 bundle / folder）。
+ (BOOL)blocksLaunchForGuest:(NSDictionary *)guest error:(NSError **)error;
/// 由 relativeBundlePath（LC 的 selected / bundle-name，形如 Foo.app）反查 bundleId。
+ (NSString *)bundleIDForRelativePath:(NSString *)relativePath;
@end
