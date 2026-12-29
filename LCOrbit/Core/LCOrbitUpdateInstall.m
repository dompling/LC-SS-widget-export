#import "LCOrbitUpdateInstall.h"
#import "LCOrbitUpdateEngine.h"
#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitUpdateInstallDownload.h"
#import "LCOrbitUpdateInstallPolicy.h"
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitUpdateBadge.h"
#import <UIKit/UIKit.h>

static LCOrbitUpdateQueue *gQueue;
static LCOrbitUpdateInstallDownload *gDownload;
static NSString *gActiveBundle;
static BOOL gBatch;
static NSUInteger gGeneration;

static NSDictionary *IDict(id v) { return [v isKindOfClass:NSDictionary.class] ? v : @{}; }
static NSArray *IArr(id v) { return [v isKindOfClass:NSArray.class] ? v : @[]; }
static NSString *IStr(id v) { return [v isKindOfClass:NSString.class] ? v : nil; }

static void IPost(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        LCOrbitRefreshUpdateBadges();
    });
}

static void IHandToLC(NSURL *file) {
    if (!file) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSURLComponents *parts = [NSURLComponents componentsWithString:@"livecontainer://install"];
        parts.queryItems = @[[NSURLQueryItem queryItemWithName:@"url" value:file.absoluteString]];
        if (parts.URL) {
            [UIApplication.sharedApplication openURL:parts.URL options:@{} completionHandler:^(BOOL ok) {
                if (!ok) {
                    [NSNotificationCenter.defaultCenter postNotificationName:@"InstallAppNotification"
                                                                      object:@{@"url": file}];
                }
            }];
        }
        // After handing to LC, re-check the installed version a few times so an
        // overwrite install clears the badge without waiting for the next scan.
        for (NSNumber *sec in @[@5, @15, @30]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sec.doubleValue * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [LCOrbitUpdateEngine revalidate]; });
        }
    });
}

static NSURL *IDownloadFile(NSString *bundleID) {
    NSString *name = [NSString stringWithFormat:@"LCOrbit-%@.ipa",
                      [bundleID stringByReplacingOccurrencesOfString:@"/" withString:@"_"]];
    return [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:name];
}

@interface LCOrbitUpdateInstall ()
+ (void)startNext;
+ (void)finishActive:(BOOL)success;
@end

@implementation LCOrbitUpdateInstall

+ (BOOL)busy {
    @synchronized (self) { return gQueue != nil; }
}

+ (LCOrbitUpdateProgress *)progressForBundle:(NSString *)bundleID {
    if (!bundleID.length) return nil;
    @synchronized (self) { return gQueue.progressByBundleID[bundleID]; }
}

+ (void)toggleBatch:(UINavigationBar *)bar {
    (void)bar;
    @synchronized (self) {
        if (gQueue) {
            [gQueue cancel];
            [gDownload cancel];
            gDownload = nil;
            gQueue = nil;
            gActiveBundle = nil;
            IPost();
            return;
        }
    }
    NSArray *updates = LCOrbitUpdateEngine.updates.allValues;
    NSArray *apps = LCOrbitUpdateEngine.installedApps;
    if (!updates.count) return;
    LCOrbitUpdateQueue *queue = [[LCOrbitUpdateQueue alloc] initWithUpdates:updates installedApps:apps];
    if (!queue.current) { IPost(); return; }
    @synchronized (self) { gQueue = queue; gBatch = YES; }
    [self startNext];
    IPost();
}

+ (void)installBundle:(NSString *)bundleID presenter:(UIViewController *)presenter {
    (void)presenter;
    if (!bundleID.length) return;
    NSDictionary *update = LCOrbitUpdateEngine.updates[bundleID];
    if (!update) return;
    NSArray *apps = LCOrbitUpdateEngine.installedApps;
    LCOrbitUpdateQueue *queue = [[LCOrbitUpdateQueue alloc] initWithUpdates:@[update] installedApps:apps];
    if (!queue.current) return;
    @synchronized (self) { gQueue = queue; gBatch = NO; }
    [self startNext];
    IPost();
}

+ (void)startNext {
    LCOrbitUpdateQueue *queue;
    @synchronized (self) { queue = gQueue; }
    NSDictionary *current = queue.current;
    if (!current) {
        @synchronized (self) { gQueue = nil; gActiveBundle = nil; }
        IPost();
        return;
    }
    NSString *bid = IStr(current[@"bundleId"]);
    NSString *urlString = IStr(current[@"downloadURL"]);
    if (!bid.length || !urlString.length) { [self finishActive:NO]; return; }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { [self finishActive:NO]; return; }
    NSUInteger generation;
    @synchronized (self) { gActiveBundle = bid; generation = ++gGeneration; }
    LCOrbitUpdateProgress *meter = queue.progressByBundleID[bid];
    [meter advance:LCOrbitUpdateDownloading];
    IPost();
    LCOrbitUpdateInstallDownload *download = [LCOrbitUpdateInstallDownload new];
    @synchronized (self) { gDownload = download; }
    [download start:url progress:^(double fraction) {
        @synchronized (self) { if (generation != gGeneration) return; }
        @synchronized (self) { [meter written:(int64_t)(fraction * 1000000) expected:1000000]; }
    } completion:^(NSURL *file, NSString *error) {
        BOOL current;
        @synchronized (self) {
            current = (generation == gGeneration);
            if (current) gDownload = nil;
        }
        if (!current) return;
        if (!file || error.length) { [self finishActive:NO]; return; }
        [meter advance:LCOrbitUpdateReady];
        IPost();
        IHandToLC(file);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [meter advance:LCOrbitUpdateSucceeded];
            [self finishActive:YES];
        });
    }];
}

+ (void)finishActive:(BOOL)success {
    LCOrbitUpdateQueue *queue;
    @synchronized (self) { queue = gQueue; }
    if (!queue) return;
    [queue finishCurrentWithSuccess:success];
    IPost();
    if (queue.current) dispatch_async(dispatch_get_main_queue(), ^{ [self startNext]; });
    else { @synchronized (self) { gQueue = nil; gActiveBundle = nil; } IPost(); }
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
