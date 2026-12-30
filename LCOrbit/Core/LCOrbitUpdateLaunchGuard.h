#import <Foundation/Foundation.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

/// 正在更新的 App 不允许打开。
/// 微珠菜单 / 多任务 / Dock 走 LCOrbitGuestService / LCOrbitMultitask 的启动入口，
/// 那里会调用下面的静态内联判定；LC 原生网格走 Swift 的 LCAppModel.runApp，
/// 最终落到 LCSharedUtils 的启动方法，由 LCOrbitInstallUpdateLaunchGuards() 挂钩兜底。
///
/// 用 NSClassFromString 做弱依赖：只编译 GuestService / Multitask 的单元测试里
/// 没有 LCOrbitUpdateInstall，判定直接放行，不影响现有测试链接。
static inline BOOL LCOrbitUpdateBlocksGuest(NSDictionary *guest, NSError **error) {
    Class cls = NSClassFromString(@"LCOrbitUpdateInstall");
    SEL sel = NSSelectorFromString(@"blocksLaunchForGuest:error:");
    if (!cls || ![cls respondsToSelector:sel]) return NO;
    return ((BOOL (*)(id, SEL, NSDictionary *, NSError **))objc_msgSend)(cls, sel, guest, error);
}

/// 在 LCSharedUtils 的两个启动方法上挂钩：从 selected / bundle-name 反查 bundleId，
/// 正在更新（等待/下载/安装）就拦下并清掉残留的 selected 键，避免下次冷启动被拉起。
/// 幂等，可重复调用。
FOUNDATION_EXPORT void LCOrbitInstallUpdateLaunchGuards(void);

NS_ASSUME_NONNULL_END
