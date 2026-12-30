#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 后台音频保活（移植自 LC-iOSNative / LC三合一 的无声音频保活）。
///
/// 原理：LC 宿主与 LiveProcess 的 Info.plist 都声明了 audio 后台模式，
/// 进后台循环播近乎无声的音频即可防系统回收，回前台停播。
/// 宿主与每个 Guest 进程各播各的（进程分开，宿主的保活管不到 Guest）。
///
/// 开关就是设置页里现有的「后台保活」（LCFloatingMenu.multitaskKeepAlive）：
/// 打开后同时包含音频保活 + 最小化省电保护（内置），不单独再出一个开关。
@interface LCOrbitKeepAlive : NSObject

/// 启动保活监听（宿主与 Guest 都调；幂等）。
+ (void)start;

/// 开关/时长变更后立刻同步。
+ (void)sync;

/// 读现有「后台保活」开关。
+ (BOOL)enabled;
/// 保活时长（分钟），0 = 无限。
+ (NSInteger)minutes;
+ (void)setMinutes:(NSInteger)minutes;

@end

NS_ASSUME_NONNULL_END
