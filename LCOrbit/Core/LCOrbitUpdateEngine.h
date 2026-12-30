#import <Foundation/Foundation.h>
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitUpdateQueue.h"

FOUNDATION_EXPORT NSString *const LCOrbitUpdatesDidChangeNotification;

@interface LCOrbitUpdateEngine : NSObject
+ (NSInteger)checkScope;
+ (NSInteger)autoCheckIntervalHours;
+ (NSDictionary<NSString *, NSString *> *)legacyKeyMap;
+ (NSArray<NSDictionary *> *)installedApps;
+ (NSDictionary<NSString *, NSDictionary *> *)updates;
+ (void)revalidate;
+ (void)checkBundleID:(NSString *)bundleID completion:(void (^)(NSDictionary *summary))completion;
+ (void)checkForced:(BOOL)force
          gitHubToken:(NSString *)token
             progress:(void (^)(NSInteger done, NSInteger total, NSString *stage))progress
           completion:(void (^)(NSDictionary *summary))completion;
+ (NSDictionary *)ipaInfoAtPath:(NSString *)path;
+ (void)recordInstalledUpdate:(NSDictionary *)update info:(NSDictionary *)info;

/// 内置五大源（SideStore Community / AltGallery / CyPwn / Quantum Source++ / WuXu），
/// URL 与 LCUpdateChecker 的 kBuiltinSources 保持一致。
+ (NSArray<NSString *> *)builtinSourceURLs;
/// 「内置源聚合」开关（LCFloatingMenu.builtinSourcesEnabled），未设置时为 YES。
+ (BOOL)builtinSourcesEnabled;
/// 用户停用的源地址（LCFloatingMenu.disabledSources），不参与检测。
+ (NSArray<NSString *> *)disabledSourceURLs;
/// 合成后的源列表：LC 已装源 + 内置五源（开关打开时），去重并剔除停用项。
+ (NSArray<NSURL *> *)sourceURLs;
/// 后台轻量检测：只查已安装源与已绑定 GitHub 仓库，不做全网搜索/本地 IPA/本体自检。
/// 失败渠道沿用有效缓存；已有任务时可复用其完成回调，避免提前释放后台时间。
+ (BOOL)checkLightWithCompletion:(void (^)(NSDictionary *summary))completion;

/// 自动检测入口：读「检测间隔」设置（小时，0 = 手动），未到点直接返回。
/// trigger 用于日志/诊断，force 绕过节流（手动「立即检测」用 checkForced:YES）。
+ (void)checkIfDueWithTrigger:(NSString *)trigger
                     progress:(void (^)(NSInteger done, NSInteger total, NSString *stage))progress
                   completion:(void (^)(NSDictionary *summary))completion;
@end
