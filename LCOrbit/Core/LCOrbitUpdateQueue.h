#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LCOrbitUpdateStage) {
    LCOrbitUpdateWaiting, LCOrbitUpdateDownloading, LCOrbitUpdateReady,
    LCOrbitUpdateInstalling, LCOrbitUpdateSucceeded, LCOrbitUpdateFailed
};

@interface LCOrbitUpdateProgress : NSObject
@property(nonatomic,readonly) LCOrbitUpdateStage stage;
@property(nonatomic,readonly) double fraction;
- (BOOL)advance:(LCOrbitUpdateStage)next;
- (void)written:(int64_t)bytes expected:(int64_t)expected;
- (NSString *)caption;
- (BOOL)showsMask;
- (BOOL)clearBadge;
@end

typedef NS_ENUM(NSInteger, LCOrbitGridPhase) {
    LCOrbitGridIdle, LCOrbitGridDownloading, LCOrbitGridAwaitChoice, LCOrbitGridSigning
};
typedef NS_ENUM(NSInteger, LCOrbitGridDecision) { LCOrbitGridWait, LCOrbitGridVerify, LCOrbitGridStop };
FOUNDATION_EXPORT BOOL LCOrbitGridMaySelect(LCOrbitGridPhase phase, BOOL owner, BOOL progressVisible,
    BOOL exactPrompt, NSInteger choices, BOOL exactPath, BOOL samePayload, BOOL originalUnchanged);
FOUNDATION_EXPORT LCOrbitGridDecision LCOrbitGridPoll(LCOrbitGridPhase phase, BOOL connected, BOOL busy,
    BOOL prompt, BOOL expired);
FOUNDATION_EXPORT BOOL LCOrbitGridVerified(BOOL identity, BOOL version, BOOL build, BOOL replaced);

@interface LCOrbitUpdateQueue : NSObject
- (instancetype)initWithUpdates:(NSArray<NSDictionary *> *)updates installedApps:(NSArray<NSDictionary *> *)apps;
@property(nonatomic,readonly) NSDictionary *current;
@property(nonatomic,readonly) NSDictionary<NSString *,LCOrbitUpdateProgress *> *progressByBundleID;
@property(nonatomic,readonly) NSDictionary *summary;
@property(nonatomic,readonly) BOOL cancelled;
- (void)finishCurrentWithSuccess:(BOOL)success;
- (void)cancel;
/// 取消队列里单个 App。等待中/下载中可取消，安装中拒绝（避免损坏应用）。
/// 返回 YES 表示该 App 的进度已进入终态；取消的是当前项时，调用方需继续 startNext。
- (BOOL)cancelBundle:(NSString *)bundleID;
/// 该 bundle 是否处于安装阶段（已建 ticket / 已进入 Installing）。
- (BOOL)isInstallingBundle:(NSString *)bundleID;
@end
