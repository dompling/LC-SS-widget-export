#import "LCOrbitUpdateInstall.h"
#import "LCOrbitUpdateEngine.h"
#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitUpdateInstallDownload.h"
#import "LCOrbitUpdateInstallPolicy.h"
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitUpdateBadge.h"
#import <UIKit/UIKit.h>

#import "LCOrbitLog.h"
#import <objc/message.h>
#import <objc/runtime.h>

extern BOOL OrbitMethodMatches(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments);

static LCOrbitUpdateQueue *gQueue;
static LCOrbitUpdateInstallDownload *gDownload;
static NSMutableDictionary *gTicket;
static id gObserver;
static NSUInteger gGeneration;
static __weak UINavigationBar *appsBar;
static NSTimer *officialPoll;

typedef void (^OrbitHostCompletion)(bool, NSString *);
typedef void (^OrbitHostProgress)(NSProgress *);

static BOOL HostInstalling(UINavigationBar *bar) {
    for (UIBarButtonItem *item in bar.topItem.leftBarButtonItems)
        if ([item.customView isKindOfClass:UIActivityIndicatorView.class] &&
            [(UIActivityIndicatorView *)item.customView isAnimating]) return YES;
    return NO;
}

static BOOL ObserveOfficialResult(void) {
    static BOOL installed;
    if (installed) return YES;
    Class info = NSClassFromString(@"LCAppInfo");
    NSString *name = @"patchExecAndSignIfNeedWithCompletionHandler:progressHandler:forceSign:";
    if (!OrbitMethodMatches(info, name, @encode(void), @[@"@?", @"@?", @(@encode(BOOL))]) ||
        !OrbitMethodMatches(info, @"bundlePath", @encode(id), @[]) ||
        !OrbitMethodMatches(info, @"bundleIdentifier", @encode(id), @[])) return NO;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(info, selector);
    void (*original)(id, SEL, OrbitHostCompletion, OrbitHostProgress, BOOL) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(id app, OrbitHostCompletion completion, OrbitHostProgress progress, BOOL force) {
        NSMutableDictionary *ticket = NSThread.isMainThread ? gTicket : nil;
        if (!completion || ![ticket[@"official"] boolValue] || ticket[@"signing"]) {
            original(app, selector, completion, progress, force);
            return;
        }
        NSString *path = ((id (*)(id, SEL))objc_msgSend)(app, NSSelectorFromString(@"bundlePath"));
        NSString *bundle = ((id (*)(id, SEL))objc_msgSend)(app, NSSelectorFromString(@"bundleIdentifier"));
        if (![bundle isEqual:ticket[@"bundle"]] ||
            ![path.stringByResolvingSymlinksInPath isEqual:[ticket[@"target"] stringByResolvingSymlinksInPath]]) {
            original(app, selector, completion, progress, force);
            return;
        }
        ticket[@"signing"] = @YES;
        original(app, selector, ^(bool success, NSString *error) {
            completion(success, error);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ticket == gTicket) ticket[@"hostResult"] = @(success);
            });
        }, progress, force);
    });
    class_replaceMethod(info, selector, replacement, method_getTypeEncoding(method));
    installed = YES;
    return YES;
}

static NSString *IStr(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }

static void IPost(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ LCOrbitRefreshUpdateBadges(); });
}

@interface LCOrbitUpdateInstall ()
+ (void)startNext;
@end

@implementation LCOrbitUpdateInstall

+ (BOOL)busy { return gQueue != nil; }

+ (void)observeAppsToolbar:(UINavigationBar *)bar {
    if (!LCOrbitIsAppsBar(bar)) return;
    appsBar = bar;
    if ([gTicket[@"official"] boolValue] && HostInstalling(bar)) gTicket[@"started"] = @YES;
}

+ (LCOrbitUpdateProgress *)progressForBundle:(NSString *)bundleID {
    return bundleID.length ? gQueue.progressByBundleID[bundleID] : nil;
}

+ (void)clearActive {
    ++gGeneration;
    [officialPoll invalidate];
    officialPoll = nil;
    if ([gTicket[@"official"] boolValue]) {
        NSURL *file = gTicket[@"file"];
        if (file) [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
    }
    if (gObserver) [NSNotificationCenter.defaultCenter removeObserver:gObserver];
    gObserver = nil;
    gTicket = nil;
    [gDownload cancel];
    gDownload = nil;
}

+ (void)stop:(NSString *)reason {
    gTicket[@"cancelled"] = @YES;
    [self clearActive];
    [gQueue cancel];
    gQueue = nil;
    [LCOrbitLog appendEvent:@"install-stopped" details:reason kind:@"runtime"];
    IPost();
}

+ (void)finish:(NSString *)status {
    BOOL success = [status isEqual:@"installed"];
    [self clearActive];
    LCOrbitUpdateQueue *queue = gQueue;
    [queue finishCurrentWithSuccess:success];
    [LCOrbitLog appendEvent:@"install-result" details:status kind:@"runtime"];
    if (!queue.current) gQueue = nil;
    else dispatch_async(dispatch_get_main_queue(), ^{
        if (gQueue == queue) [self startNext];
    });
    IPost();
}

+ (void)begin:(NSArray *)items {
    if (gQueue || !items.count || !LCOrbitModulesEnabled()) return;
    LCOrbitUpdateQueue *queue = [[LCOrbitUpdateQueue alloc] initWithUpdates:items
        installedApps:LCOrbitUpdateEngine.installedApps];
    if (!queue.current) return;
    gQueue = queue;
    [self startNext];
}

+ (void)toggleBatch:(UINavigationBar *)bar {
    if (gQueue) { [self stop:@"cancelled"]; return; }
    [self begin:LCOrbitUpdateEngine.updates.allValues];
}

+ (BOOL)isUpdatingBundle:(NSString *)bundleID {
    return [self progressForBundle:bundleID].showsMask;
}

+ (BOOL)cancelBundle:(NSString *)bundleID {
    if (!bundleID.length || !gQueue) return NO;
    LCOrbitUpdateProgress *meter = [self progressForBundle:bundleID];
    if (!meter.showsMask) return NO;
    // 已进入签名 / 安装阶段：不强制中断，避免损坏应用。
    if (meter.stage == LCOrbitUpdateInstalling || gTicket != nil) return NO;
    BOOL isCurrent = [gQueue.current[@"bundleId"] isEqual:bundleID];
    if (isCurrent) {
        // 让正在进行的下载回调、ipaInfoAtPath 回跳和 handOff 全部失效。
        ++gGeneration;
        [gDownload cancel];
        gDownload = nil;
    }
    if (![gQueue cancelBundle:bundleID]) return NO;
    if (isCurrent) {
        LCOrbitUpdateQueue *queue = gQueue;
        if (queue.current) dispatch_async(dispatch_get_main_queue(), ^{
            if (gQueue == queue) [self startNext];
        });
        else gQueue = nil;
    }
    [LCOrbitLog appendEvent:@"install-cancelled" details:bundleID kind:@"runtime"];
    IPost();
    return YES;
}

+ (BOOL)blocksLaunchForBundle:(NSString *)bundleID error:(NSError **)error {
    if (!bundleID.length) return NO;
    LCOrbitUpdateProgress *meter = [self progressForBundle:bundleID];
    if (!meter.showsMask) return NO;
    if (meter.stage == LCOrbitUpdateInstalling) {
        if (error) *error = [NSError errorWithDomain:@"LCOrbitUpdateInstall" code:1
            userInfo:@{NSLocalizedDescriptionKey: @"应用正在更新安装，暂时无法打开。"}];
        return YES;
    }
    // 等待中 / 下载中：取消该 App 的更新，同样不允许打开。
    [self cancelBundle:bundleID];
    if (error) *error = [NSError errorWithDomain:@"LCOrbitUpdateInstall" code:2
        userInfo:@{NSLocalizedDescriptionKey: @"该应用正在更新，已取消更新，请稍后再打开。"}];
    return YES;
}

+ (NSString *)bundleIDForRelativePath:(NSString *)relativePath {
    if (!relativePath.length) return nil;
    NSString *name = relativePath.lastPathComponent;
    for (NSDictionary *app in LCOrbitUpdateEngine.installedApps) {
        NSString *folder = app[@"folder"];
        if (![folder isKindOfClass:NSString.class]) continue;
        if ([folder.lastPathComponent isEqual:name]) return app[@"bundleId"];
    }
    return nil;
}

+ (BOOL)blocksLaunchForGuest:(NSDictionary *)guest error:(NSError **)error {
    if (![guest isKindOfClass:NSDictionary.class]) return NO;
    NSString *bundle = guest[@"bundle"];
    if (![bundle isKindOfClass:NSString.class] || !bundle.length) {
        NSString *folder = guest[@"folder"];
        if ([folder isKindOfClass:NSString.class]) {
            for (NSDictionary *app in LCOrbitUpdateEngine.installedApps) {
                if ([app[@"folder"] isKindOfClass:NSString.class] &&
                    [app[@"folder"] isEqualToString:folder]) { bundle = app[@"bundleId"]; break; }
            }
        }
    }
    if (!bundle.length) bundle = [self bundleIDForRelativePath:guest[@"path"]];
    return [self blocksLaunchForBundle:bundle error:error];
}

+ (void)installBundle:(NSString *)bundleID presenter:(UIViewController *)presenter {
    if (!bundleID.length) return;
    NSDictionary *update = LCOrbitUpdateEngine.updates[bundleID];
    if (update) [self begin:@[update]];
}

+ (void)submitToOfficialHost:(NSMutableDictionary *)ticket start:(NSDate *)start {
    if (HostInstalling(appsBar)) { [self stop:@"host-busy"]; return; }
    if (!ObserveOfficialResult()) { [self stop:@"unsupported-host-result"]; return; }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:@"InstallAppNotification" object:@{@"url":ticket[@"file"]}];
    if (ticket != gTicket) return;
    __block BOOL checkingPlist = NO;
    __block NSTimeInterval nextPlistCheck = 0;
    __block NSTimeInterval plistBackoff = 0.25;
    officialPoll = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        if (ticket != gTicket) { [timer invalidate]; return; }
        if (HostInstalling(appsBar)) {
            ticket[@"started"] = @YES;
            return;
        }
        NSNumber *result = ticket[@"hostResult"];
        if (result && !result.boolValue) { [self stop:@"official-install-failed"]; return; }
        if (!result) {
            if (ticket[@"started"] && !ticket[@"signing"]) [self stop:@"official-cancelled-or-not-replaced"];
            else if (!ticket[@"signing"] && -start.timeIntervalSinceNow > 15) [self stop:@"official-not-accepted"];
            return;
        }
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (checkingPlist || now < nextPlistCheck) return;
        checkingPlist = YES;
        NSString *path = [ticket[@"target"] stringByAppendingPathComponent:@"LCAppInfo.plist"];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSDate *stamp = [NSDictionary dictionaryWithContentsOfFile:path][@"installationDate"];
            dispatch_async(dispatch_get_main_queue(), ^{
                checkingPlist = NO;
                if (ticket != gTicket) return;
                // LC writes installationDate into a plist, which stores whole seconds;
                // our start has sub-second precision. Allow 1s so a same-second stamp
                // is not mistaken for a stale one and skipped forever.
                if (![stamp isKindOfClass:NSDate.class] || [stamp timeIntervalSinceDate:start] < -1.0) {
                    nextPlistCheck = NSProcessInfo.processInfo.systemUptime + plistBackoff;
                    plistBackoff = MIN(1.0, plistBackoff * 2.0);
                    return;
                }
                ticket[@"status"] = @"installed";
                [center postNotificationName:@"LCOrbit.InstallResult" object:ticket];
            });
        });
    }];
}

+ (void)handOff:(NSURL *)file package:(NSDictionary *)package generation:(NSUInteger)generation {
    NSFileManager *files = NSFileManager.defaultManager;
    if (generation != gGeneration) { [files removeItemAtURL:file error:NULL]; return; }
    NSDictionary *update = gQueue.current;
    NSString *bundle = update[@"bundleId"];
    NSString *folder = OrbitUniqueTarget(LCOrbitUpdateEngine.installedApps, bundle);
    NSDictionary *original = folder ? [files attributesOfItemAtPath:folder error:NULL] : nil;
    NSString *version = OrbitPackageVersion(package);
    NSDictionary *local = folder ? [NSDictionary dictionaryWithContentsOfFile:
        [folder stringByAppendingPathComponent:@"Info.plist"]] : nil;
    if (!LCOrbitModulesEnabled() || !original[NSFileSystemFileNumber] ||
        ![OrbitPackageVersion(local) isEqual:update[@"localVersion"]] ||
        ![package[@"CFBundleIdentifier"] isEqual:bundle] || !version.length ||
        OrbitVMCompareVersions(version, update[@"latestVersion"]) != NSOrderedSame ||
        [LCOrbitUpdateBinding isIgnored:bundle version:update[@"latestVersion"]]) {
        [files removeItemAtURL:file error:NULL];
        [self finish:@"invalid-package-or-target"];
        return;
    }
    LCOrbitUpdateProgress *meter = gQueue.progressByBundleID[bundle];
    if (![meter advance:LCOrbitUpdateReady] || ![meter advance:LCOrbitUpdateInstalling]) {
        [files removeItemAtURL:file error:NULL];
        [self stop:@"invalid-transition"];
        return;
    }
    NSDate *start = NSDate.date;
    NSMutableDictionary *ticket = [@{@"file":file, @"target":folder, @"bundle":bundle,
        @"version":version, @"build":IStr(package[@"CFBundleVersion"]) ?: @"",
        @"inode":original[NSFileSystemFileNumber]} mutableCopy];
    gTicket = ticket;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    gObserver = [center addObserverForName:@"LCOrbit.InstallResult" object:ticket
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (generation != gGeneration || ticket != gTicket) return;
        NSString *status = ticket[@"status"];
        if ([status isEqual:@"cancelled"]) { [self stop:status]; return; }
        if (![status isEqual:@"installed"]) { [self finish:@"failed"]; return; }
        NSString *target = OrbitUniqueTarget(LCOrbitUpdateEngine.installedApps, bundle);
        NSDictionary *installed = [NSDictionary dictionaryWithContentsOfFile:
            [folder stringByAppendingPathComponent:@"Info.plist"]];
        NSDictionary *attributes = [files attributesOfItemAtPath:folder error:NULL];
        BOOL replaced = OrbitInstallVerified(package, installed, original[NSFileSystemFileNumber],
            attributes[NSFileSystemFileNumber], start, attributes[NSFileModificationDate]);
        BOOL verified = LCOrbitGridVerified([target isEqual:folder],
            [OrbitPackageVersion(installed) isEqual:version],
            [(installed[@"CFBundleVersion"] ?: @"") isEqual:ticket[@"build"]], replaced);
        if (!verified && [ticket[@"official"] boolValue]) { [self stop:@"official-verification-failed"]; return; }
        if (verified) [LCOrbitUpdateEngine recordInstalledUpdate:update info:installed];
        [LCOrbitUpdateEngine revalidate];
        [self finish:verified ? @"installed" : @"verification-failed"];
    }];
    [center postNotificationName:@"LCOrbit.InstallRequest" object:ticket];
    if (ticket != gTicket) return;
    if (!ticket[@"status"]) {
        ticket[@"official"] = @YES;
        [self submitToOfficialHost:ticket start:start];
        if (ticket != gTicket) return;
    } else if (![ticket[@"status"] isEqual:@"accepted"]) {
        [files removeItemAtURL:file error:NULL];
        [self stop:ticket[@"status"] ?: @"host-unavailable"];
        return;
    }
    IPost();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == gGeneration) [self stop:@"timeout"];
    });
}

+ (void)startNext {
    NSDictionary *current = gQueue.current;
    NSString *bundle = current[@"bundleId"];
    NSURL *url = [NSURL URLWithString:IStr(current[@"downloadURL"]) ?: @""];
    if (!url || !bundle.length) { [self stop:@"invalid-update"]; return; }
    LCOrbitUpdateProgress *meter = gQueue.progressByBundleID[bundle];
    if (![meter advance:LCOrbitUpdateDownloading]) { [self stop:@"invalid-transition"]; return; }
    NSUInteger generation = ++gGeneration;
    gDownload = [LCOrbitUpdateInstallDownload new];
    IPost();
    __block NSTimeInterval lastRefresh = 0;
    [gDownload start:url progress:^(double fraction) {
        if (generation != gGeneration) return;
        [meter written:(int64_t)(fraction * 1000000) expected:1000000];
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (now - lastRefresh >= 0.15 || fraction >= 1) { lastRefresh = now; IPost(); }
    } completion:^(NSURL *file, NSString *error) {
        if (generation != gGeneration) {
            if (file) [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
            return;
        }
        gDownload = nil;
        if (!file || error.length) { [self finish:@"download-failed"]; return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSDictionary *package = [LCOrbitUpdateEngine ipaInfoAtPath:file.path];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self handOff:file package:package generation:generation];
            });
        });
    }];
}

@end

#pragma mark - Update detail presentation

@interface LCOrbitUpdateDetailVC : UIViewController
@property(nonatomic,strong) NSDictionary *update;
@end

@implementation LCOrbitUpdateDetailVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = IStr(self.update[@"appName"]) ?: @"更新详情";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    NSString *latest = IStr(self.update[@"latestVersion"]) ?: @"";
    NSString *local = IStr(self.update[@"localVersion"]) ?: @"";
    NSString *notes = IStr(self.update[@"notes"]) ?: @"无更新说明";
    UITextView *text = [UITextView new];
    text.editable = NO;
    text.translatesAutoresizingMaskIntoConstraints = NO;
    text.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    text.font = [UIFont systemFontOfSize:15];
    text.textContainerInset = UIEdgeInsetsMake(14, 12, 14, 12);
    text.layer.cornerRadius = 12;
    text.clipsToBounds = YES;
    text.text = [NSString stringWithFormat:@"本地版本：%@\n最新版本：%@\n\n%@", local, latest, notes];
    [self.view addSubview:text];
    [NSLayoutConstraint activateConstraints:@[
        [text.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [text.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [text.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [text.heightAnchor constraintEqualToConstant:260]
    ]];
}
@end

void LCOrbitShowUpdate(UIViewController *presenter, NSString *bundleID) {
    if (!presenter || !bundleID.length) return;
    NSDictionary *update = LCOrbitUpdateEngine.updates[bundleID];
    if (!update) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:IStr(update[@"appName"]) ?: bundleID
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"更新" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [LCOrbitUpdateInstall installBundle:bundleID presenter:presenter];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"查看更新详情" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        LCOrbitUpdateDetailVC *detail = [LCOrbitUpdateDetailVC new];
        detail.update = update;
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:detail];
        [presenter presentViewController:nav animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"忽略此版本" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [LCOrbitUpdateBinding setIgnoredVersion:IStr(update[@"latestVersion"]) bundleID:bundleID];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = presenter.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1);
    [presenter presentViewController:sheet animated:YES completion:nil];
}
