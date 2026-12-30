#import "LCOrbitBackupCenterVC.h"
#import "LCOrbitBackupCheckpoint.h"
#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitBackupSource.h"
#import "LCOrbitBackupWebDAV.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitSideloadBackup.h"
#import "LCOrbitGuestService.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <Security/Security.h>

static NSString *const kBackupDirKey          = @"LCFloatingMenu.backupDirectory";
static NSString *const kBackupExcludeCacheKey = @"LCFloatingMenu.backupExcludeCache";
static NSString *const kBackupExcludeTmpKey   = @"LCFloatingMenu.backupExcludeTmp";
static NSString *const kBackupExcludeSSKey    = @"LCFloatingMenu.backupExcludeSideStore";
static NSString *const kBackupKeepOnlyKey     = @"LCFloatingMenu.backupKeepOnly";
static NSString *const kBackupExcludeAppsKey  = @"LCFloatingMenu.backupExcludeApps";

#pragma mark - 共享

static void LCBackupPush(UIViewController *host, UIViewController *next) {
    if (!next) return;
    if (host.navigationController) [host.navigationController pushViewController:next animated:YES];
    else [host presentViewController:next animated:YES completion:nil];
}

static void LCBackupAlert(UIViewController *host, NSString *title, NSString *message) {
    if (!host || host.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:alert animated:YES completion:nil];
}

static void LCBackupClearStack(UIStackView *stack) {
    if (!stack) return;
    for (UIView *sub in [stack.arrangedSubviews copy]) {
        [stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }
}

static BOOL LCBackupOperationRunning;

static LCOrbitBackupStatus LCBackupShowProgress(UIStackView *stack, LCOrbitSettingsTheme *theme, NSString *title) {
    LCBackupClearStack(stack);
    UILabel *stage = [UILabel new];
    stage.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    stage.textColor = theme.text;
    stage.text = title;
    stage.numberOfLines = 0;
    UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    bar.progressTintColor = UIColor.systemBlueColor;
    UILabel *detail = [UILabel new];
    detail.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
    detail.textColor = theme.secondary;
    detail.numberOfLines = 0;
    detail.text = @"正在准备…";
    [stack addArrangedSubview:stage];
    [stack addArrangedSubview:bar];
    [stack addArrangedSubview:detail];
    if ([stack.superview isKindOfClass:UIScrollView.class]) [(UIScrollView *)stack.superview setContentOffset:CGPointZero];
    __block NSTimeInterval last = 0;
    __block NSString *previous = nil;
    return ^(NSString *phase, NSUInteger files, unsigned long long bytes, double fraction) {
        NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
        if (fraction < 1 && [previous isEqual:phase] && now-last < .12) return;
        previous = phase;
        last = now;
        dispatch_async(dispatch_get_main_queue(), ^{
            stage.text = phase;
            bar.hidden = fraction < 0;
            bar.progress = MAX(0, MIN(1, fraction));
            NSString *percent = fraction < 0 ? @"" : [NSString stringWithFormat:@"%d%%  ·  ", (int)(bar.progress*100)];
            detail.text = [NSString stringWithFormat:@"%@%lu 个文件  ·  %@", percent, (unsigned long)files,
                [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]];
        });
    };
}

static void LCBackupAddGroup(UIStackView *stack, NSString *title, NSArray<UIView *> *rows,
                             LCOrbitSettingsTheme *theme) {
    if (!stack || !rows.count) return;
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:rows indent:16 theme:theme];
    if (!card) return;
    UIView *group = [LCOrbitSettingsViews groupWithTitle:title card:card theme:theme];
    [stack addArrangedSubview:group ?: card];
}

#pragma mark - 独立进度弹窗

/// 立即备份时的进度弹窗：独立浮层，不再清空当前备份页面。
/// 显示进度条、百分比、文件数量、数据大小和当前阶段。
/// 完成后由调用方关闭弹窗并提示结果。
@interface LCOrbitBackupProgressVC : UIViewController
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,copy) NSString *stageTitle;
@property(nonatomic,strong) UILabel *stageLabel;
@property(nonatomic,strong) UILabel *detailLabel;
@property(nonatomic,strong) UIProgressView *bar;
@property(nonatomic,strong) UIVisualEffectView *panel;
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme title:(NSString *)title;
- (void)updatePhase:(NSString *)phase files:(NSUInteger)files
              bytes:(unsigned long long)bytes fraction:(double)fraction;
@end

@implementation LCOrbitBackupProgressVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme title:(NSString *)title {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _stageTitle = [title copy] ?: @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];

    UIView *panel = [UIView new];
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    panel.backgroundColor = self.theme.surface;
    panel.layer.cornerRadius = 16;
    panel.layer.cornerCurve = kCACornerCurveContinuous;
    panel.clipsToBounds = YES;
    self.panel = panel;
    [self.view addSubview:panel];

    UILabel *stage = [UILabel new];
    stage.translatesAutoresizingMaskIntoConstraints = NO;
    stage.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    stage.textColor = self.theme.text;
    stage.text = self.stageTitle;
    stage.numberOfLines = 0;
    self.stageLabel = stage;
    [panel addSubview:stage];

    UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.progressTintColor = UIColor.systemBlueColor;
    self.bar = bar;
    [panel addSubview:bar];

    UILabel *detail = [UILabel new];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    detail.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
    detail.textColor = self.theme.secondary;
    detail.numberOfLines = 0;
    detail.text = @"正在准备…";
    self.detailLabel = detail;
    [panel addSubview:detail];

    [NSLayoutConstraint activateConstraints:@[
        [panel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [panel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [panel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [stage.topAnchor constraintEqualToAnchor:panel.topAnchor constant:20],
        [stage.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:20],
        [stage.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-20],
        [bar.topAnchor constraintEqualToAnchor:stage.bottomAnchor constant:14],
        [bar.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:20],
        [bar.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-20],
        [detail.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:12],
        [detail.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:20],
        [detail.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-20],
        [detail.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor constant:-20]
    ]];
}

- (void)updatePhase:(NSString *)phase files:(NSUInteger)files
              bytes:(unsigned long long)bytes fraction:(double)fraction {
    self.stageLabel.text = phase;
    self.bar.hidden = fraction < 0;
    self.bar.progress = MAX(0, MIN(1, fraction));
    NSString *percent = fraction < 0 ? @"" : [NSString stringWithFormat:@"%d%%  ·  ", (int)(self.bar.progress * 100)];
    self.detailLabel.text = [NSString stringWithFormat:@"%@%lu 个文件  ·  %@", percent,
        (unsigned long)files,
        [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile]];
}

@end

static UIControl *LCBackupRow(NSString *title, NSString *value, BOOL chevron, BOOL destructive,
                              LCOrbitSettingsTheme *theme, id target, SEL action) {
    return [LCOrbitSettingsViews rowWithTitle:title value:value symbol:nil badgeColor:nil
                                 destructive:destructive showChevron:chevron theme:theme
                                      target:(action ? target : nil) action:action];
}

static NSString *LCBackupPreferenceString(NSString *key) {
    id val = [[LCOrbitStorage preferences] objectForKey:key];
    return ([val isKindOfClass:NSString.class] && [(NSString *)val length]) ? val : nil;
}

static BOOL LCBackupPreferenceBool(NSString *key) {
    return [[LCOrbitStorage preferences] boolForKey:key];
}

static void LCBackupSetBool(NSString *key, BOOL value) {
    [[LCOrbitStorage preferences] setBool:value forKey:key];
    [[LCOrbitStorage preferences] synchronize];
}

static NSArray<NSString *> *LCBackupExcludedApps(void) {
    id stored = [[LCOrbitStorage preferences] objectForKey:kBackupExcludeAppsKey];
    NSMutableArray<NSString *> *apps = [NSMutableArray array];
    if ([stored isKindOfClass:NSArray.class]) {
        for (id entry in (NSArray *)stored) {
            if ([entry isKindOfClass:NSString.class] && [(NSString *)entry length]) [apps addObject:entry];
        }
    } else if ([stored isKindOfClass:NSDictionary.class]) {
        for (id key in (NSDictionary *)stored) {
            if ([key isKindOfClass:NSString.class] && [((NSDictionary *)stored)[key] boolValue]) [apps addObject:key];
        }
    }
    return apps;
}

static void LCBackupSetAppExcluded(NSString *identifier, BOOL excluded) {
    if (!identifier.length) return;
    NSMutableArray<NSString *> *apps = [LCBackupExcludedApps() mutableCopy];
    [apps removeObject:identifier];
    if (excluded) [apps addObject:identifier];
    [[LCOrbitStorage preferences] setObject:apps forKey:kBackupExcludeAppsKey];
    [[LCOrbitStorage preferences] synchronize];
}

/* 备份目录 = 系统文件夹选择器选中的那个文件夹本身（bookmark 解析），不再拼子目录。
   没有 bookmark 时才回退旧路径偏好。 */
static NSURL *LCBackupOpenFolder(void) {
    NSURL *bookmarkFolder = [LCOrbitBackupSource openFolder:NULL];
    if (bookmarkFolder) return bookmarkFolder;
    NSString *path = LCBackupPreferenceString(kBackupDirKey);
    if (!path.length) return nil;
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
    return [NSFileManager.defaultManager fileExistsAtPath:url.path] ? url : nil;
}

/* 备份目录行显示的路径：以 bookmark 解析出的目录为准，其次才是旧路径偏好。 */
static NSString *LCBackupDirectoryDisplayPath(void) {
    NSURL *folder = LCBackupOpenFolder();
    if (folder.path.length) {
        NSString *path = folder.path;
        [LCOrbitBackupSource closeFolder:folder];
        return path;
    }
    return LCBackupPreferenceString(kBackupDirKey);
}

static NSArray<NSURL *> *LCBackupZipSnapshots(NSURL *folder) {
    if (!folder) return @[];
    NSArray<NSURL *> *items = [LCOrbitBackupSource snapshotsInFolder:folder error:NULL] ?: @[];
    NSMutableArray<NSURL *> *zips = [NSMutableArray array];
    for (NSURL *url in items) {
        if ([url.pathExtension.lowercaseString isEqualToString:@"zip"]) [zips addObject:url];
    }
    [zips sortUsingComparator:^NSComparisonResult(NSURL *left, NSURL *right) {
        NSDate *leftDate = nil, *rightDate = nil;
        [left getResourceValue:&leftDate forKey:NSURLContentModificationDateKey error:NULL];
        [right getResourceValue:&rightDate forKey:NSURLContentModificationDateKey error:NULL];
        NSComparisonResult byDate = [(rightDate ?: NSDate.distantPast) compare:(leftDate ?: NSDate.distantPast)];
        if (byDate != NSOrderedSame) return byDate;
        return [right.lastPathComponent compare:left.lastPathComponent];
    }];
    return zips;
}

static NSString *LCBackupSnapshotTitle(NSURL *url) {
    NSDate *date = nil;
    [url getResourceValue:&date forKey:NSURLContentModificationDateKey error:NULL];
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm";
    });
    return date ? [formatter stringFromDate:date] : url.lastPathComponent;
}

static NSString *LCBackupSnapshotSize(NSURL *url) {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:NULL];
    unsigned long long bytes = [attributes[NSFileSize] unsignedLongLongValue];
    if (!bytes) return nil;
    return [NSString stringWithFormat:@"%.1f MB", bytes / 1048576.0];
}

#pragma mark - 行控件携带快照

@interface LCOrbitSettingsRowControl (LCOrbitBackupCenter)
@property(nonatomic,strong,nullable) id backupPayload;
@end

@implementation LCOrbitSettingsRowControl (LCOrbitBackupCenter)
- (id)backupPayload { return objc_getAssociatedObject(self, @selector(backupPayload)); }
- (void)setBackupPayload:(id)payload {
    objc_setAssociatedObject(self, @selector(backupPayload), payload, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* 页面类之间的前向声明：子页面实现在本文件后半部分。 */
@class LCOrbitBackupCustomVC, LCOrbitBackupVerifyVC,
        LCOrbitRestorePickVC, LCOrbitBackupWebDAVVC, LCOrbitSideloadBackupVC;

@interface LCOrbitBackupCustomVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end
@interface LCOrbitBackupVerifyVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end
@interface LCOrbitRestorePickVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithArchive:(NSURL *)archive theme:(LCOrbitSettingsTheme *)theme;
@end
@interface LCOrbitBackupWebDAVVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@property(nonatomic,copy,nullable) NSURL *(^backupSourceProvider)(void);
@end
@interface LCOrbitSideloadBackupVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end

#pragma mark - 备份管理

@interface LCOrbitBackupCenterVC () <UIDocumentPickerDelegate>
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
/// 备份进行中（防止重入 + 进后台时知道要不要占后台时间）。
@property(nonatomic,assign) BOOL backupRunning;
/// 当前这次备份的目标归档路径。
@property(nonatomic,copy,nullable) NSString *backupArchivePath;
/// beginBackgroundTaskWithName: 的令牌。
@property(nonatomic,assign) UIBackgroundTaskIdentifier backgroundTask;
@end

@implementation LCOrbitBackupCenterVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _backgroundTask = UIBackgroundTaskInvalid;
    }
    return self;
}

- (void)dealloc {
    if (_backgroundTask != UIBackgroundTaskInvalid) {
        [UIApplication.sharedApplication endBackgroundTask:_backgroundTask];
        _backgroundTask = UIBackgroundTaskInvalid;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"备份管理";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [NSNotificationCenter.defaultCenter addObserver:self
                                          selector:@selector(handleDidEnterBackground:)
                                              name:UIApplicationDidEnterBackgroundNotification
                                            object:nil];
    [self rebuild];
}

- (void)handleDidEnterBackground:(NSNotification *)notification {
    (void)notification;
    if (!self.backupRunning) return;
    [self beginBackgroundAssertion];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (NSUInteger)excludeCount {
    NSUInteger count = 0;
    if (LCBackupPreferenceBool(kBackupExcludeCacheKey)) count++;
    if (LCBackupPreferenceBool(kBackupExcludeTmpKey)) count++;
    if (LCBackupPreferenceBool(kBackupExcludeSSKey)) count++;
    count += LCBackupExcludedApps().count;
    return count;
}

- (NSString *)excludeSummary {
    NSUInteger count = [self excludeCount];
    return count ? [NSString stringWithFormat:@"已排除 %lu 项", (unsigned long)count] : @"未排除";
}

- (void)tapBackupNow {
    NSURL *folder = LCBackupOpenFolder();
    if (!folder) { LCBackupAlert(self, @"立即备份", @"请先选择备份目录"); return; }
    NSURL *archive = [LCOrbitBackupSource newArchiveInFolder:folder];
    if (!archive) { LCBackupAlert(self, @"立即备份", @"无法创建备份文件"); return; }
    [self startBackupToArchive:archive folder:folder];
}

#pragma mark - 备份执行 + checkpoint

- (void)startBackupToArchive:(NSURL *)archive folder:(NSURL *)folder {
    if (LCBackupOperationRunning) {
        [LCOrbitBackupSource closeFolder:folder];
        LCBackupAlert(self, @"立即备份", @"已有备份或恢复任务正在进行中");
        return;
    }
    LCBackupOperationRunning = YES;
    [self beginBackgroundAssertion];
    self.backupRunning = YES;
    self.backupArchivePath = archive.path;
    [LCOrbitBackupCheckpoint saveWithArchivePath:archive.path files:0 bytes:0 cursor:nil totalFiles:0];

    // 独立进度弹窗，不再清空当前备份页面。
    LCOrbitBackupProgressVC *progress = [[LCOrbitBackupProgressVC alloc] initWithTheme:self.theme
                                                                                 title:@"正在备份"];
    progress.modalPresentationStyle = UIModalPresentationOverFullScreen;
    progress.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:progress animated:YES completion:nil];
    LCOrbitBackupStatus status = ^(NSString *phase, NSUInteger files, unsigned long long bytes, double fraction) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [progress updatePhase:phase files:files bytes:bytes fraction:fraction];
        });
    };

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableDictionary *progressState = [NSMutableDictionary dictionary];
        progressState[@"at"] = @(0.0);
        NSError *error = nil;
        NSDictionary *result = [LCOrbitBackupEngine createArchiveAtURL:archive
                                                                 roots:[LCOrbitBackupEngine roots]
                                                              progress:^(NSUInteger files, unsigned long long bytes) {
            NSTimeInterval now = NSDate.date.timeIntervalSince1970;
            NSTimeInterval last = [progressState[@"at"] doubleValue];
            NSUInteger lastFiles = [progressState[@"files"] unsignedIntegerValue];
            if (files - lastFiles < 10 && now - last < 2) return;
            progressState[@"at"] = @(now);
            progressState[@"files"] = @(files);
            [LCOrbitBackupCheckpoint saveWithArchivePath:archive.path files:files bytes:bytes
                                                  cursor:nil totalFiles:0];
        } status:status error:&error];
        if (result) [LCOrbitBackupCheckpoint clear];
        [LCOrbitBackupSource closeFolder:folder];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf endBackgroundAssertion];
            LCBackupOperationRunning = NO;
            weakSelf.backupRunning = NO;
            // 先关掉进度弹窗，再提示结果并刷新备份列表。
            [progress dismissViewControllerAnimated:YES completion:^{
                if (!result) {
                    LCBackupAlert(weakSelf, @"立即备份", error.localizedDescription ?: @"备份失败");
                } else {
                    LCBackupAlert(weakSelf, @"备份完成", [NSString stringWithFormat:@"%lu 个文件 · %.1f MB",
                        (unsigned long)[result[@"files"] unsignedIntegerValue],
                        [result[@"bytes"] unsignedLongLongValue] / 1048576.0]);
                }
                [weakSelf rebuild];
            }];
        });
    });
}

- (BOOL)beginBackgroundAssertion {
    if (self.backgroundTask != UIBackgroundTaskInvalid) return YES;
    UIApplication *app = UIApplication.sharedApplication;
    if (!app) return NO;
    __weak typeof(self) weakSelf = self;
    self.backgroundTask = [app beginBackgroundTaskWithName:@"LCOrbitBackup" expirationHandler:^{
        // 时间到了：交出后台执行权，别硬写坏归档。checkpoint 已经落盘。
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf endBackgroundAssertion]; });
    }];
    return self.backgroundTask != UIBackgroundTaskInvalid;
}

- (void)endBackgroundAssertion {
    if (self.backgroundTask == UIBackgroundTaskInvalid) return;
    UIBackgroundTaskIdentifier identifier = self.backgroundTask;
    self.backgroundTask = UIBackgroundTaskInvalid;
    [UIApplication.sharedApplication endBackgroundTask:identifier];
}


- (nullable LCOrbitBackupCheckpoint *)pendingCheckpoint {
    if (self.backupRunning) return nil;
    LCOrbitBackupCheckpoint *checkpoint = [LCOrbitBackupCheckpoint load];
    return checkpoint;
}

- (void)tapResumeCheckpoint {
    LCOrbitBackupCheckpoint *checkpoint = [self pendingCheckpoint];
    if (!checkpoint) { [self rebuild]; return; }
    [self tapBackupNow];
}

- (void)tapDiscardCheckpoint {
    [LCOrbitBackupCheckpoint clear];
    [self rebuild];
}

- (void)tapRestoreBackup {
    NSURL *folder = LCBackupOpenFolder();
    NSArray<NSURL *> *snapshots = LCBackupZipSnapshots(folder);
    if (!snapshots.count) { LCBackupAlert(self, @"恢复备份", @"这个目录里还没有备份"); return; }
    [self restoreArchiveAtURL:snapshots.firstObject];
}

- (void)restoreArchiveAtURL:(NSURL *)archive {
    if (!archive) return;
    LCBackupPush(self, [[LCOrbitRestorePickVC alloc] initWithArchive:archive theme:self.theme]);
}

- (void)tapSnapshot:(UIControl *)sender {
    NSURL *url = [sender isKindOfClass:LCOrbitSettingsRowControl.class]
        ? ((LCOrbitSettingsRowControl *)sender).backupPayload : nil;
    if ([url isKindOfClass:NSURL.class]) [self restoreArchiveAtURL:url];
}

- (void)tapVerifyBackup {
    LCBackupPush(self, [[LCOrbitBackupVerifyVC alloc] initWithTheme:self.theme]);
}

- (void)openBackupDirectory {
    if (self.presentedViewController) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

#pragma mark - 系统文件夹选择器

- (void)documentPicker:(UIDocumentPickerViewController *)controller
        didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *folder = urls.firstObject;
    if (!folder) return;
    NSError *error = nil;
    if (![LCOrbitBackupSource selectFolder:folder error:&error]) {
        LCBackupAlert(self, @"备份目录", error.localizedDescription ?: @"无法使用这个目录");
        return;
    }
    [self rebuild];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    (void)controller;
    [self rebuild];
}

- (void)openBackupCustom {
    LCBackupPush(self, [[LCOrbitBackupCustomVC alloc] initWithTheme:self.theme]);
}

- (void)tapWebDAV {
    LCOrbitBackupWebDAVVC *vc = [[LCOrbitBackupWebDAVVC alloc] initWithTheme:self.theme];
    vc.backupSourceProvider = ^NSURL *{ return LCBackupOpenFolder(); };
    LCBackupPush(self, vc);
}

- (void)tapSideloadBackup {
    LCBackupPush(self, [[LCOrbitSideloadBackupVC alloc] initWithTheme:self.theme]);
}

- (void)rebuild {
    if (!self.stack || self.backupRunning) return;
    LCBackupClearStack(self.stack);

    NSString *directory = LCBackupDirectoryDisplayPath();

    /* 1. 备份目录：系统文件夹选择器 */
    LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(@"备份目录", directory ?: @"未选择", YES, NO, self.theme, self, @selector(openBackupDirectory))
    ], self.theme);

    /* 2. 未完成的备份（上次被系统杀掉 / 退到后台没跑完） */
    LCOrbitBackupCheckpoint *pending = [self pendingCheckpoint];
    if (pending) {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.dateFormat = @"MM-dd HH:mm";
        NSString *when = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:pending.startedAt]];
        NSString *progress = pending.totalFiles
            ? [NSString stringWithFormat:@"%lu/%lu 个文件", (unsigned long)pending.files, (unsigned long)pending.totalFiles]
            : [NSString stringWithFormat:@"已写 %lu 个文件", (unsigned long)pending.files];
        LCBackupAddGroup(self.stack,
            [NSString stringWithFormat:@"上次备份未完成 · %@ · %@", when ?: @"", progress], @[
                LCBackupRow(@"重新备份", nil, YES, NO, self.theme, self, @selector(tapResumeCheckpoint)),
                LCBackupRow(@"放弃上次备份", nil, NO, YES, self.theme, self, @selector(tapDiscardCheckpoint))
            ], self.theme);
    }

    /* 3. 备份与恢复（迁移自 LCUC） */
    LCBackupAddGroup(self.stack, @"备份与恢复", @[
        LCBackupRow(@"立即备份", nil, YES, NO, self.theme, self, @selector(tapBackupNow)),
        LCBackupRow(@"恢复备份", nil, YES, NO, self.theme, self, @selector(tapRestoreBackup)),
        LCBackupRow(@"校验备份", nil, YES, NO, self.theme, self, @selector(tapVerifyBackup)),
        LCBackupRow(@"自定义", [self excludeSummary], YES, NO, self.theme, self, @selector(openBackupCustom)),
        LCBackupRow(@"WebDAV", ([LCOrbitBackupWebDAV savedClient] ? @"已配置" : @"未配置"), YES, NO,
                    self.theme, self, @selector(tapWebDAV)),
        LCBackupRow(@"侧载信息备份", nil, YES, NO, self.theme, self, @selector(tapSideloadBackup))
    ], self.theme);

    /* 4. 自动读取的备份列表（按时间倒序） */
    if (!directory.length) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(@"选择备份目录后自动读取", nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        return;
    }

    NSArray<NSURL *> *snapshots = LCBackupZipSnapshots(LCBackupOpenFolder());
    if (!snapshots.count) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(@"这个目录里还没有备份", nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        return;
    }

    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithCapacity:snapshots.count];
    for (NSURL *snapshot in snapshots) {
        UIControl *row = LCBackupRow(LCBackupSnapshotTitle(snapshot), LCBackupSnapshotSize(snapshot),
                                     YES, NO, self.theme, self, @selector(tapSnapshot:));
        if ([row isKindOfClass:LCOrbitSettingsRowControl.class]) {
            ((LCOrbitSettingsRowControl *)row).backupPayload = snapshot;
        }
        // 长按删除：只挂在备份列表的行上，不改 LCOrbitSettingsRowControl 本身的行为。
        UILongPressGestureRecognizer *longPress =
            [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressSnapshot:)];
        longPress.minimumPressDuration = 0.5;
        [row addGestureRecognizer:longPress];
        [rows addObject:row];
    }
    LCBackupAddGroup(self.stack, @"备份 · 按时间", rows, self.theme);
}

#pragma mark - 长按删除

- (void)longPressSnapshot:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;
    UIView *row = recognizer.view;
    NSURL *snapshot = [row isKindOfClass:LCOrbitSettingsRowControl.class]
        ? ((LCOrbitSettingsRowControl *)row).backupPayload : nil;
    if (![snapshot isKindOfClass:NSURL.class]) return;
    if (self.presentedViewController) return;
    NSString *title = LCBackupSnapshotTitle(snapshot);
    NSString *size = LCBackupSnapshotSize(snapshot) ?: @"未知大小";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除备份"
                                                                   message:[NSString stringWithFormat:@"%@ · %@\n删除后无法恢复，不影响其他备份和 WebDAV 远端文件。", title, size]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        if (![LCOrbitBackupSource deleteSnapshot:snapshot error:&error]) {
            LCBackupAlert(weakSelf, @"删除备份", error.localizedDescription ?: @"删除失败");
            return;
        }
        [weakSelf rebuild];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - 自定义（排除项 / 保留项）

@interface LCOrbitBackupCustomVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) NSArray<NSDictionary<NSString *, NSString *> *> *apps;
@end

@implementation LCOrbitBackupCustomVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) _theme = theme;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自定义";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (NSArray<NSDictionary<NSString *, NSString *> *> *)loadApps {
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *apps = [NSMutableArray array];
    for (NSDictionary *app in ([LCOrbitGuestService installedApps] ?: @[])) {
        NSString *name = [app[@"title"] isKindOfClass:NSString.class] ? app[@"title"] : nil;
        NSString *identifier = [app[@"bundle"] isKindOfClass:NSString.class] ? app[@"bundle"]
            : ([app[@"uuid"] isKindOfClass:NSString.class] ? app[@"uuid"] : nil);
        if (!name.length) name = identifier;
        if (!name.length || !identifier.length) continue;
        [apps addObject:@{@"id": identifier, @"name": name}];
    }
    return apps;
}

- (void)switchChanged:(UISwitch *)sender {
    switch (sender.tag) {
        case 501: LCBackupSetBool(kBackupExcludeCacheKey, sender.isOn); break;
        case 502: LCBackupSetBool(kBackupExcludeTmpKey, sender.isOn); break;
        case 503: LCBackupSetBool(kBackupExcludeSSKey, sender.isOn); break;
        case 504: LCBackupSetBool(kBackupKeepOnlyKey, sender.isOn); [self rebuild]; break;
        default: break;
    }
}

- (void)appSwitchChanged:(UISwitch *)sender {
    LCBackupSetAppExcluded(sender.accessibilityIdentifier, sender.isOn);
}

- (UIView *)switchRow:(NSString *)title on:(BOOL)on tag:(NSInteger)tag {
    return [LCOrbitSettingsViews switchRowWithTitle:title isOn:on enabled:YES tag:tag
                                              theme:self.theme target:self action:@selector(switchChanged:)];
}

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    LCBackupAddGroup(self.stack, @"排除项", @[
        [self switchRow:@"排除缓存" on:LCBackupPreferenceBool(kBackupExcludeCacheKey) tag:501],
        [self switchRow:@"排除临时文件" on:LCBackupPreferenceBool(kBackupExcludeTmpKey) tag:502],
        [self switchRow:@"排除 SideStore 本体" on:LCBackupPreferenceBool(kBackupExcludeSSKey) tag:503]
    ], self.theme);

    BOOL keepOnly = LCBackupPreferenceBool(kBackupKeepOnlyKey);
    LCBackupAddGroup(self.stack, @"保留项", @[
        [self switchRow:@"仅备份保留项" on:keepOnly tag:504]
    ], self.theme);

    if (keepOnly) {
        LCBackupAddGroup(self.stack, @"保留项内容", @[
            LCBackupRow(@"Anisette 服务器", [LCOrbitSideloadBackup categorySelected:@"anisette"] ? @"✓" : @"关", NO, NO, self.theme, nil, NULL)
        ], self.theme);
    }

    NSArray<NSDictionary<NSString *, NSString *> *> *apps = [self loadApps];
    self.apps = apps;
    NSArray<NSString *> *excluded = LCBackupExcludedApps();
    NSMutableArray<UIView *> *appRows = [NSMutableArray array];
    for (NSDictionary<NSString *, NSString *> *app in apps) {
        UIView *row = [LCOrbitSettingsViews switchRowWithTitle:app[@"name"]
                                                         isOn:[excluded containsObject:app[@"id"]]
                                                      enabled:YES tag:0
                                                        theme:self.theme target:self
                                                       action:@selector(appSwitchChanged:)];
        for (UIView *sub in row.subviews) {
            if ([sub isKindOfClass:UISwitch.class]) {
                ((UISwitch *)sub).accessibilityIdentifier = app[@"id"];
            }
        }
        [appRows addObject:row];
    }
    if (!appRows.count) {
        [appRows addObject:LCBackupRow(@"没有可排除的 App", nil, NO, NO, self.theme, nil, NULL)];
    }
    LCBackupAddGroup(self.stack, @"按 App 排除", appRows, self.theme);
}

@end

#pragma mark - 校验备份页

@interface LCOrbitBackupVerifyVC ()
@property(nonatomic,copy) NSString *archiveTitle;
@property(nonatomic,copy) NSString *archiveSize;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong,nullable) NSURL *archive;
@property(nonatomic,strong,nullable) NSDictionary *result;
@property(nonatomic,copy,nullable) NSString *failure;
@property(nonatomic,assign) NSUInteger skipped;
@property(nonatomic,assign) BOOL verifying;
@end

@implementation LCOrbitBackupVerifyVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) _theme = theme;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"校验备份";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self runVerify];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (void)runVerify {
    if (self.verifying) return;
    self.verifying = YES;
    LCOrbitBackupStatus status = LCBackupShowProgress(self.stack, self.theme, @"正在查找最新备份…");
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *folder = LCBackupOpenFolder();
        NSURL *archive = LCBackupZipSnapshots(folder).firstObject;
        NSString *title = archive ? LCBackupSnapshotTitle(archive) : nil;
        NSString *size = archive ? LCBackupSnapshotSize(archive) : nil;
        NSError *error = nil;
        NSDictionary *result = archive ? [LCOrbitBackupEngine verifyArchiveAtURL:archive status:status error:&error] : nil;
        NSString *empty = folder ? @"此目录没有可校验的备份包" : @"请先选择可访问的备份目录";
        [LCOrbitBackupSource closeFolder:folder];
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.verifying = NO;
            weakSelf.archive = archive;
            weakSelf.archiveTitle = title;
            weakSelf.archiveSize = size;
            weakSelf.result = result;
            weakSelf.failure = archive ? (result ? nil : (error.localizedDescription ?: @"校验失败")) : empty;
            weakSelf.skipped = [result[@"skipped"] unsignedIntegerValue];
            [weakSelf rebuild];
        });
    });
}

- (void)rebuild {
    if (!self.stack || self.verifying) return;
    LCBackupClearStack(self.stack);

    if (!self.archive) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(self.failure, nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        return;
    }

    LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(@"校验最新包", self.archiveTitle, NO, NO, self.theme, nil, NULL)
    ], self.theme);

    NSString *files = self.result ? [NSString stringWithFormat:@"%lu 个",
        (unsigned long)[self.result[@"files"] unsignedIntegerValue]] : @"—";
    NSString *checksum = self.result ? @"通过" : (self.failure ?: @"校验中…");
    NSString *restorable = self.result ? @"完整" : @"—";
    LCBackupAddGroup(self.stack, @"校验结果", @[
        LCBackupRow(@"文件数", files, NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"体积", self.archiveSize, NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"校验和", checksum, NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"可恢复", restorable, NO, NO, self.theme, nil, NULL)
    ], self.theme);

    if (self.result) LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(@"跳过项", @(self.skipped).stringValue, NO, NO, self.theme, nil, NULL)
    ], self.theme);
}

@end

#pragma mark - 选择恢复内容页

@interface LCOrbitRestorePickVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) NSURL *archive;
@property(nonatomic,strong,nullable) NSDictionary *catalog;
@property(nonatomic,copy) NSArray<NSString *> *groupKeys;
@property(nonatomic,strong) NSMutableSet<NSString *> *selected;
@property(nonatomic,assign) BOOL mirror;
@property(nonatomic,assign) BOOL busy;
@property(nonatomic,copy) NSString *catalogError;
@property(nonatomic,copy) NSSet<NSString *> *mirrorGroups;
@end

@implementation LCOrbitRestorePickVC

- (instancetype)initWithArchive:(NSURL *)archive theme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _archive = archive;
        _theme = theme;
        _selected = [NSMutableSet set];
        _groupKeys = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择恢复内容";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self loadCatalog];
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (void)loadCatalog {
    self.busy = YES;
    LCBackupShowProgress(self.stack, self.theme, @"正在读取备份目录…");
    NSURL *archive = self.archive;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *catalog = [LCOrbitBackupEngine restoreCatalogAtURL:archive error:&error];
        NSDictionary *paths = catalog[@"paths"];
        NSMutableSet *groups = [NSMutableSet set];
        NSMutableArray *keys = [NSMutableArray array];
        for (NSString *key in paths) {
            NSDictionary *files = paths[key];
            if (!files.count) continue;
            [keys addObject:key];
            if (!catalog[@"mirrorID"]) continue;
            for (NSString *file in files) {
                NSString *scope = LCOrbitBackupScope(file);
                if (scope && ![scope isEqual:file]) { [groups addObject:key]; break; }
            }
        }
        [keys sortUsingSelector:@selector(compare:)];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.catalog = catalog;
            self.catalogError = error.localizedDescription;
            self.groupKeys = keys;
            self.selected = [NSMutableSet setWithArray:keys];
            self.mirrorGroups = groups;
            self.busy = NO;
            [self rebuild];
        });
    });
}

- (NSString *)titleForGroup:(NSString *)key {
    NSDictionary *titles = [self.catalog[@"titles"] isKindOfClass:NSDictionary.class] ? self.catalog[@"titles"] : nil;
    NSString *title = [titles[key] isKindOfClass:NSString.class] ? titles[key] : nil;
    if (title.length) return title;
    if ([key hasPrefix:@"app:"]) return [key substringFromIndex:4];
    if ([key hasPrefix:@"data:"]) return [key substringFromIndex:5];
    return key;
}

- (void)toggleAll {
    if (self.selected.count == self.groupKeys.count) {
        [self.selected removeAllObjects];
    } else {
        [self.selected removeAllObjects];
        for (NSString *key in self.groupKeys) [self.selected addObject:key];
    }
    [self rebuild];
}

/* 原型把恢复内容分成「基础数据」（base / data: 等）与「应用及数据」（app:）两组。 */
- (NSArray<NSString *> *)keysInAppGroup {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSString *key in self.groupKeys) {
        if ([key hasPrefix:@"app:"]) [keys addObject:key];
    }
    return keys;
}

- (NSArray<NSString *> *)keysInBaseGroup {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSString *key in self.groupKeys) {
        if (![key hasPrefix:@"app:"]) [keys addObject:key];
    }
    return keys;
}

- (NSArray<UIView *> *)pickRowsForKeys:(NSArray<NSString *> *)keys {
    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSString *key in keys) {
        BOOL on = [self.selected containsObject:key];
        UIControl *row = LCBackupRow([self titleForGroup:key], on ? @"✓" : @"○", NO, NO,
                                     self.theme, self, @selector(toggleGroup:));
        row.accessibilityIdentifier = key;
        [rows addObject:row];
    }
    return rows;
}

- (void)toggleGroup:(UIControl *)sender {
    NSString *key = sender.accessibilityIdentifier;
    if (!key.length) return;
    if ([self.selected containsObject:key]) [self.selected removeObject:key];
    else [self.selected addObject:key];
    [self rebuild];
}

- (void)mirrorChanged:(UISwitch *)sender {
    self.mirror = sender.isOn && [self.mirrorGroups intersectsSet:self.selected];
    [self rebuild];
}

- (void)confirmRestore {
    if (self.busy || !self.selected.count || self.presentedViewController) return;
    __weak typeof(self) weakSelf = self;
    NSString *message = [NSString stringWithFormat:@"将恢复 %lu 组内容，覆盖同名文件。", (unsigned long)self.selected.count];
    if (self.mirror) message = [message stringByAppendingString:@"\n\n镜像恢复还会将所选目录中备份未包含的普通文件移至对应根目录的 .lcorbit-mirror-… 隔离目录。未选分组和排除项不清理。请先关闭相关应用，确认备份来源可信。"];
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:self.mirror ? @"确认全量镜像恢复？" : @"恢复所选"
                         message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:self.mirror ? @"确认镜像恢复" : @"恢复" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        (void)action;
        [weakSelf runRestore];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)runRestore {
    if (self.busy || !self.selected.count) return;
    if (LCBackupOperationRunning) {
        LCBackupAlert(self, @"恢复所选", @"已有备份或恢复任务正在进行中");
        return;
    }
    self.busy = YES;
    LCBackupOperationRunning = YES;
    self.navigationItem.hidesBackButton = YES;
    BOOL mirror = self.mirror;
    LCOrbitBackupStatus report = LCBackupShowProgress(self.stack, self.theme, @"准备恢复");
    NSURL *archive = self.archive;
    NSSet<NSString *> *selection = [self.selected copy];
    NSDictionary *catalog = self.catalog;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        __block NSString *result = nil;
        BOOL ok = [LCOrbitBackupEngine mergeArchiveAtURL:archive
                                                  roots:[LCOrbitBackupEngine roots]
                                                catalog:catalog
                                              selection:selection
                                                 mirror:mirror
                                               progress:nil
                                                 status:^(NSString *phase, NSUInteger files, unsigned long long bytes, double fraction) {
            report(phase, files, bytes, fraction);
            if (fraction == 1) result = [NSString stringWithFormat:@"已恢复 %lu 个文件 · %@\n%@",
                (unsigned long)files, [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile], phase];
        }
                                                  error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            LCBackupOperationRunning = NO;
            self.busy = NO;
            self.navigationItem.hidesBackButton = NO;
            self.mirror = NO;
            [self rebuild];
            LCBackupAlert(self, @"恢复所选", ok ? result : (error.localizedDescription ?: @"恢复失败"));
        });
    });
}

- (void)rebuild {
    if (!self.stack || self.busy) return;
    LCBackupClearStack(self.stack);

    if (!self.groupKeys.count) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(self.catalogError ?: @"这个备份里没有可恢复的内容", nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        return;
    }

    BOOL all = self.selected.count == self.groupKeys.count;
    LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(all ? @"取消全选" : @"全选",
                    [NSString stringWithFormat:@"已选 %lu / %lu 项",
                     (unsigned long)self.selected.count, (unsigned long)self.groupKeys.count],
                    NO, NO, self.theme, self, @selector(toggleAll))
    ], self.theme);

    LCBackupAddGroup(self.stack, @"基础数据", [self pickRowsForKeys:[self keysInBaseGroup]], self.theme);
    LCBackupAddGroup(self.stack, @"应用及数据", [self pickRowsForKeys:[self keysInAppGroup]], self.theme);

    BOOL canMirror = [self.mirrorGroups intersectsSet:self.selected];
    if (!canMirror) self.mirror = NO;
    LCBackupAddGroup(self.stack, @"恢复方式", @[
        [LCOrbitSettingsViews switchRowWithTitle:@"全量镜像恢复"
                                            isOn:self.mirror
                                         enabled:canMirror tag:601 theme:self.theme
                                          target:self action:@selector(mirrorChanged:)]
    ], self.theme);
    UILabel *hint = [UILabel new];
    hint.font = [UIFont systemFontOfSize:13];
    hint.textColor = self.theme.secondary;
    hint.numberOfLines = 0;
    hint.text = !self.catalog[@"mirrorID"] ? @"此备份缺少完整目录清单，仅支持合并恢复。请用新版重新备份后再使用镜像恢复。" :
        !canMirror ? @"请选择至少一个包含完整目录的分组。" :
        self.mirror ? @"仅清理所选目录中的多余文件。单独文件只覆盖，不清理同级内容。" : @"默认合并恢复，保留现有的其他文件。";
    [self.stack addArrangedSubview:hint];

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeCustom];
    [confirm setTitle:[NSString stringWithFormat:@"恢复所选（%lu）", (unsigned long)self.selected.count] forState:UIControlStateNormal];
    [confirm setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    confirm.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    confirm.backgroundColor = !self.selected.count ? UIColor.systemGrayColor :
        (self.mirror ? UIColor.systemRedColor : UIColor.systemBlueColor);
    confirm.layer.cornerRadius = 12;
    confirm.enabled = self.selected.count > 0;
    confirm.alpha = confirm.enabled ? 1.0 : 0.4;
    [confirm.heightAnchor constraintEqualToConstant:48].active = YES;
    [confirm addTarget:self action:@selector(confirmRestore) forControlEvents:UIControlEventTouchUpInside];
    [self.stack addArrangedSubview:confirm];
}

@end

#pragma mark - WebDAV 页

@interface LCOrbitBackupWebDAVVC () <UITextFieldDelegate>
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UITextField *addressField;
@property(nonatomic,strong) UITextField *userField;
@property(nonatomic,strong) UITextField *secretField;
@property(nonatomic,copy) NSArray<NSString *> *remoteNames;
@property(nonatomic,copy) NSString *status;
@end

@implementation LCOrbitBackupWebDAVVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _remoteNames = @[];
        _status = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"WebDAV";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;

    self.addressField = [self fieldWithPlaceholder:@"https://example.com/dav/" secure:NO];
    self.addressField.keyboardType = UIKeyboardTypeURL;
    self.userField = [self fieldWithPlaceholder:@"用户名" secure:NO];
    self.secretField = [self fieldWithPlaceholder:@"密码" secure:YES];

    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;

    LCOrbitBackupWebDAV *saved = [LCOrbitBackupWebDAV savedClient];
    if (saved) {
        self.addressField.text = saved.folder.absoluteString ?: @"";
        self.status = @"已配置";
    }
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder secure:(BOOL)secure {
    UITextField *field = [UITextField new];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.placeholder = placeholder;
    field.secureTextEntry = secure;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.font = [UIFont systemFontOfSize:15];
    field.textColor = self.theme.text;
    field.delegate = self;
    [field.heightAnchor constraintEqualToConstant:44].active = YES;
    return field;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)saveAction {
    NSString *address = [self.addressField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *user = [self.userField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *secret = self.secretField.text ?: @"";
    if (![LCOrbitBackupWebDAV validatedFolder:address]) {
        LCBackupAlert(self, @"WebDAV", @"请输入 https:// 开头的 WebDAV 目录地址");
        return;
    }
    BOOL ok = [LCOrbitBackupWebDAV saveFolder:address user:user secret:secret];
    self.status = ok ? @"已保存" : @"保存失败，请检查地址与账号";
    if (ok) self.secretField.text = @"";
    [self rebuild];
}

- (void)forgetAction {
    [LCOrbitBackupWebDAV forget];
    self.addressField.text = @"";
    self.userField.text = @"";
    self.secretField.text = @"";
    self.remoteNames = @[];
    self.status = @"已清除";
    [self rebuild];
}

- (void)listAction {
    LCOrbitBackupWebDAV *client = [LCOrbitBackupWebDAV savedClient];
    if (!client) { LCBackupAlert(self, @"WebDAV", @"请先保存 WebDAV 设置"); return; }
    self.status = @"正在读取目录…";
    [self rebuild];
    __weak typeof(self) weakSelf = self;
    [client list:^(NSArray<NSString *> *names, NSString *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.remoteNames = names ?: @[];
            weakSelf.status = failure ?: [NSString stringWithFormat:@"远端 %lu 个备份",
                                          (unsigned long)weakSelf.remoteNames.count];
            [weakSelf rebuild];
        });
    }];
}

- (void)uploadLatestAction {
    LCOrbitBackupWebDAV *client = [LCOrbitBackupWebDAV savedClient];
    if (!client) { LCBackupAlert(self, @"WebDAV", @"请先保存 WebDAV 设置"); return; }
    NSURL *folder = self.backupSourceProvider ? self.backupSourceProvider() : nil;
    if (!folder) { LCBackupAlert(self, @"WebDAV", @"请先选择备份目录"); return; }
    NSURL *latest = LCBackupZipSnapshots(folder).firstObject;
    if (!latest) { LCBackupAlert(self, @"WebDAV", @"本地还没有备份"); return; }
    self.status = @"正在上传…";
    [self rebuild];
    __weak typeof(self) weakSelf = self;
    [client upload:latest as:latest.lastPathComponent done:^(NSString *failure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.status = failure ?: @"上传完成";
            [weakSelf rebuild];
        });
    }];
}

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    NSArray<NSString *> *labels = @[@"地址", @"用户名", @"密码"];
    NSArray<UITextField *> *fields = @[self.addressField, self.userField, self.secretField];
    NSMutableArray<UIView *> *fieldRows = [NSMutableArray array];
    for (NSUInteger index = 0; index < fields.count; index++) {
        UITextField *field = fields[index];
        if (field.superview) [field removeFromSuperview];
        UILabel *label = [UILabel new];
        label.text = labels[index];
        label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        label.textColor = self.theme.text;
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, field]];
        row.axis = UILayoutConstraintAxisVertical;
        row.spacing = 4;
        row.layoutMargins = UIEdgeInsetsMake(10, 16, 10, 16);
        row.layoutMarginsRelativeArrangement = YES;
        [fieldRows addObject:row];
    }

    UIView *fieldsCard = [LCOrbitSettingsViews groupedCardWithRows:fieldRows indent:16 theme:self.theme];
    if (fieldsCard) {
        UIView *group = [LCOrbitSettingsViews groupWithTitle:@"连接" card:fieldsCard theme:self.theme];
        [self.stack addArrangedSubview:group ?: fieldsCard];
    }

    LCBackupAddGroup(self.stack, @"操作", @[
        LCBackupRow(@"保存设置", nil, NO, NO, self.theme, self, @selector(saveAction)),
        LCBackupRow(@"读取远端备份", nil, NO, NO, self.theme, self, @selector(listAction)),
        LCBackupRow(@"上传最新备份", nil, NO, NO, self.theme, self, @selector(uploadLatestAction)),
        LCBackupRow(@"清除配置", nil, NO, YES, self.theme, self, @selector(forgetAction))
    ], self.theme);

    if (self.status.length) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(self.status, nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
    }

    if (self.remoteNames.count) {
        NSMutableArray<UIView *> *rows = [NSMutableArray array];
        for (NSString *name in self.remoteNames) {
            [rows addObject:LCBackupRow(name, nil, NO, NO, self.theme, nil, NULL)];
        }
        LCBackupAddGroup(self.stack, @"远端备份", rows, self.theme);
    }
}

@end

#pragma mark - 侧载信息备份页

@interface LCOrbitSideloadBackupVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy) NSString *status;
@property(nonatomic,strong) NSArray<NSURL *> *backups;
@end

@implementation LCOrbitSideloadBackupVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _status = @"";
        _backups = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"侧载信息备份";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self reloadBackups];
    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadBackups];
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

#pragma mark - 行为

/* 备份目录里的 SideStoreInfoBackup-*.json；按名字倒序（时间戳在前缀里）。 */
- (void)reloadBackups {
    NSURL *folder = LCBackupOpenFolder();
    NSArray<NSURL *> *items = folder ? ([LCOrbitBackupSource snapshotsInFolder:folder error:NULL] ?: @[]) : @[];
    NSMutableArray<NSURL *> *jsons = [NSMutableArray array];
    for (NSURL *url in items) {
        if ([url.lastPathComponent hasPrefix:@"SideStoreInfoBackup-"] &&
            [url.pathExtension.lowercaseString isEqualToString:@"json"]) {
            [jsons addObject:url];
        }
    }
    [jsons sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [b.lastPathComponent compare:a.lastPathComponent];
    }];
    self.backups = jsons;
}

- (void)switchChanged:(UISwitch *)sender {
    NSString *key = sender.accessibilityIdentifier;
    if (!key.length) return;
    [LCOrbitSideloadBackup setCategory:key selected:sender.isOn];
    [self rebuild];
}

- (void)backupNow {
    NSURL *folder = LCBackupOpenFolder();
    if (!folder) { LCBackupAlert(self, @"侧载信息备份", @"请先选择备份目录"); return; }
    NSError *error = nil;
    NSURL *url = [LCOrbitSideloadBackup exportToFolder:folder error:&error];
    if (!url) {
        self.status = error.localizedDescription ?: @"备份失败";
        [self rebuild];
        return;
    }
    self.status = [NSString stringWithFormat:@"已生成 %@", url.lastPathComponent];
    [self reloadBackups];
    [self rebuild];
}

- (void)restoreAction {
    NSURL *url = self.backups.firstObject;
    if (!url) { LCBackupAlert(self, @"恢复", @"还没有 SideStoreInfoBackup 备份"); return; }
    [self restoreURL:url];
}

- (void)tapBackup:(UIControl *)sender {
    NSURL *url = [sender isKindOfClass:LCOrbitSettingsRowControl.class]
        ? ((LCOrbitSettingsRowControl *)sender).backupPayload : nil;
    if ([url isKindOfClass:NSURL.class]) [self restoreURL:url];
}

- (void)restoreURL:(NSURL *)url {
    NSError *error = nil;
    if (![LCOrbitSideloadBackup restoreFromURL:url error:&error]) {
        self.status = error.localizedDescription ?: @"恢复失败";
    } else {
        self.status = [NSString stringWithFormat:@"已恢复 %@ 的选择状态与 Anisette 偏好", url.lastPathComponent];
    }
    [self rebuild];
}

#pragma mark - 界面

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    NSArray<NSString *> *labels = @[@"SideStore 账户", @"签名证书", @"Anisette 服务器"];
    NSArray<NSString *> *keys = @[@"account", @"cert", @"anisette"];
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (NSUInteger index = 0; index < labels.count; index++) {
        NSString *key = keys[index];
        UIView *row = [LCOrbitSettingsViews switchRowWithTitle:labels[index]
                                                         isOn:index == 2 && [LCOrbitSideloadBackup categorySelected:key]
                                                      enabled:index == 2 tag:0
                                                        theme:self.theme target:self
                                                       action:@selector(switchChanged:)];
        for (UIView *sub in row.subviews) {
            if ([sub isKindOfClass:UISwitch.class]) ((UISwitch *)sub).accessibilityIdentifier = key;
        }
        [rows addObject:row];
    }
    LCBackupAddGroup(self.stack, @"备份内容", rows, self.theme);

    LCBackupAddGroup(self.stack, @"操作", @[
        LCBackupRow(@"立即备份", nil, YES, NO, self.theme, self, @selector(backupNow)),
        LCBackupRow(@"恢复备份", nil, YES, NO, self.theme, self, @selector(restoreAction))
    ], self.theme);

    if (self.status.length) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(self.status, nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
    }

    if (self.backups.count) {
        NSMutableArray<UIView *> *backupRows = [NSMutableArray arrayWithCapacity:self.backups.count];
        for (NSURL *url in self.backups) {
            UIControl *row = LCBackupRow(url.lastPathComponent, nil, YES, NO,
                                         self.theme, self, @selector(tapBackup:));
            if ([row isKindOfClass:LCOrbitSettingsRowControl.class]) {
                ((LCOrbitSettingsRowControl *)row).backupPayload = url;
            }
            [backupRows addObject:row];
        }
        LCBackupAddGroup(self.stack, @"侧载备份", backupRows, self.theme);
    }
}

@end
