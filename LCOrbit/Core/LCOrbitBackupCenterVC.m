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
#import <objc/runtime.h>
#import <Security/Security.h>

static NSString *const kBackupDirKey          = @"LCFloatingMenu.backupDirectory";
static NSString *const kBackupExcludeCacheKey = @"LCFloatingMenu.backupExcludeCache";
static NSString *const kBackupExcludeTmpKey   = @"LCFloatingMenu.backupExcludeTmp";
static NSString *const kBackupExcludeSSKey    = @"LCFloatingMenu.backupExcludeSideStore";
static NSString *const kBackupKeepOnlyKey     = @"LCFloatingMenu.backupKeepOnly";
static NSString *const kBackupExcludeAppsKey  = @"LCFloatingMenu.backupExcludeApps";
static NSString *const kBackupRestoreMirrorKey = @"LCFloatingMenu.backupRestoreMirror";

static NSString *LCBackupDefaultFolderName(void) { return @"LiveContainer 备份"; }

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

static void LCBackupAddGroup(UIStackView *stack, NSString *title, NSArray<UIView *> *rows,
                             LCOrbitSettingsTheme *theme) {
    if (!stack || !rows.count) return;
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:rows indent:16 theme:theme];
    if (!card) return;
    UIView *group = [LCOrbitSettingsViews groupWithTitle:title card:card theme:theme];
    [stack addArrangedSubview:group ?: card];
}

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

static NSURL *LCBackupOpenFolder(void) {
    NSString *path = LCBackupPreferenceString(kBackupDirKey);
    if (!path.length) return nil;
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
    if ([NSFileManager.defaultManager fileExistsAtPath:url.path]) return url;
    NSURL *bookmarkFolder = [LCOrbitBackupSource openFolder:NULL];
    if (!bookmarkFolder) return nil;
    NSURL *result = [bookmarkFolder URLByAppendingPathComponent:LCBackupDefaultFolderName() isDirectory:YES];
    if (![NSFileManager.defaultManager fileExistsAtPath:result.path]) {
        [NSFileManager.defaultManager createDirectoryAtURL:result
                               withIntermediateDirectories:YES
                                                attributes:nil
                                                     error:NULL];
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:result.path]) {
        [LCOrbitBackupSource closeFolder:bookmarkFolder];
        return nil;
    }
    return result;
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

static NSSet<NSString *> *LCBackupCacheFolders(void) {
    static NSSet *folders = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        folders = [NSSet setWithArray:@[@"caches", @"cache", @"urcache", @"httpstorages", @"webkit",
                                        @"saved application state"]];
    });
    return folders;
}

static NSSet<NSString *> *LCBackupTempExtensions(void) {
    static NSSet *extensions = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        extensions = [NSSet setWithArray:@[@"tmp", @"temp", @"part"]];
    });
    return extensions;
}

/* 排除缓存 / 临时文件 / SideStore 本体：按 path 片段做过滤，未开启时不拦。 */
static BOOL LCBackupEntryAllowed(NSString *archiveName) {
    if (!archiveName.length) return NO;
    BOOL excludeCache = LCBackupPreferenceBool(kBackupExcludeCacheKey);
    BOOL excludeTmp = LCBackupPreferenceBool(kBackupExcludeTmpKey);
    BOOL excludeSideStore = LCBackupPreferenceBool(kBackupExcludeSSKey);
    NSArray<NSString *> *parts = [archiveName.lowercaseString componentsSeparatedByString:@"/"];
    for (NSString *part in parts) {
        if (excludeCache && [LCBackupCacheFolders() containsObject:part]) return NO;
        if (excludeSideStore && [part isEqualToString:@"sidestore.app"]) return NO;
    }
    if (excludeTmp && [LCBackupTempExtensions() containsObject:parts.lastObject.pathExtension]) return NO;
    return YES;
}

/* 按当前排除设置过滤一组归档条目；保留项只留下列出的前缀。 */
static NSArray<LCOrbitBackupZipEntry *> *LCBackupFilteredEntries(NSArray<LCOrbitBackupZipEntry *> *entries) {
    NSMutableArray<LCOrbitBackupZipEntry *> *kept = [NSMutableArray array];
    BOOL keepOnly = LCBackupPreferenceBool(kBackupKeepOnlyKey);
    for (LCOrbitBackupZipEntry *entry in entries ?: @[]) {
        if (![entry isKindOfClass:LCOrbitBackupZipEntry.class]) continue;
        if (!LCBackupEntryAllowed(entry.name)) continue;
        if (keepOnly && ![entry.name hasPrefix:@"AppGroup"]) continue;
        [kept addObject:entry];
    }
    return kept;
}

/* 按后缀归并目录 / 文件：目录条目以 "xx/" 结尾。 */
static NSArray<LCOrbitBackupZipEntry *> *LCBackupSkippedEntries(NSArray<LCOrbitBackupZipEntry *> *entries) {
    NSMutableArray<LCOrbitBackupZipEntry *> *skipped = [NSMutableArray array];
    for (LCOrbitBackupZipEntry *entry in entries ?: @[]) {
        if (![entry isKindOfClass:LCOrbitBackupZipEntry.class]) continue;
        if (!LCBackupEntryAllowed(entry.name)) [skipped addObject:entry];
    }
    return skipped;
}

/* 归档里被排除设置忽略的条目统计：分开数目录（xx/）与文件。 */
static void LCBackupSkippedCounts(NSArray<LCOrbitBackupZipEntry *> *entries,
                                  NSUInteger *outDirs, NSUInteger *outFiles) {
    NSUInteger dirs = 0, files = 0;
    for (LCOrbitBackupZipEntry *entry in entries ?: @[]) {
        if ([entry.name hasSuffix:@"/"]) dirs++;
        else files++;
    }
    if (outDirs) *outDirs = dirs;
    if (outFiles) *outFiles = files;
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
@class LCOrbitBackupDirectoryVC, LCOrbitBackupCustomVC, LCOrbitBackupVerifyVC,
        LCOrbitRestorePickVC, LCOrbitBackupWebDAVVC, LCOrbitSideloadBackupVC;

@interface LCOrbitBackupDirectoryVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end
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

@interface LCOrbitBackupCenterVC ()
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

/// 进后台时如果备份还在跑，再争取一段后台时间继续；超时后优雅收尾，checkpoint 留着下次续。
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
    [self startBackupToArchive:archive];
}

#pragma mark - 备份执行 + checkpoint

/// 无论从「立即备份」还是从 checkpoint 续，都走这一条路径。
- (void)startBackupToArchive:(NSURL *)archive {
    if (!archive.isFileURL || !archive.path.length) return;
    if (self.backupRunning) { LCBackupAlert(self, @"立即备份", @"备份正在进行中"); return; }
    [self beginBackgroundAssertion];
    self.backupRunning = YES;
    self.backupArchivePath = archive.path;
    LCOrbitBackupCheckpoint *checkpoint = [LCOrbitBackupCheckpoint load];
    BOOL resuming = checkpoint && [checkpoint.archivePath isEqualToString:archive.path];
    NSUInteger startFiles = resuming ? checkpoint.files : 0;
    unsigned long long startBytes = resuming ? checkpoint.bytes : 0;
    [LCOrbitBackupCheckpoint saveWithArchivePath:archive.path files:startFiles bytes:startBytes
                                          cursor:(resuming ? checkpoint.cursor : nil) totalFiles:0];
    [self rebuild];

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableDictionary *progressState = [NSMutableDictionary dictionary];
        progressState[@"at"] = @(0.0);
        NSError *error = nil;
        NSDictionary *result = [LCOrbitBackupEngine createArchiveAtURL:archive
                                                                 roots:[LCOrbitBackupEngine roots]
                                                              progress:^(NSUInteger files, unsigned long long bytes) {
            // 节流：每 10 个文件或 2 秒落一次盘，掉进程也能接上。
            NSTimeInterval now = NSDate.date.timeIntervalSince1970;
            NSTimeInterval last = [progressState[@"at"] doubleValue];
            NSUInteger lastFiles = [progressState[@"files"] unsignedIntegerValue];
            if (files - lastFiles < 10 && now - last < 2) return;
            progressState[@"at"] = @(now);
            progressState[@"files"] = @(files);
            [LCOrbitBackupCheckpoint saveWithArchivePath:archive.path files:files bytes:bytes
                                                  cursor:nil totalFiles:0];
        } error:&error];
        // 备份结束（成功或失败）都清掉 checkpoint；只留归档里那半截文件在目录里。
        [LCOrbitBackupCheckpoint clear];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf endBackgroundAssertion];
            weakSelf.backupRunning = NO;
            if (!result) {
                LCBackupAlert(weakSelf, @"立即备份", error.localizedDescription ?: @"备份失败");
            } else {
                LCBackupAlert(weakSelf, @"备份完成", [NSString stringWithFormat:@"%lu 个文件 · %.1f MB",
                    (unsigned long)[result[@"files"] unsignedIntegerValue],
                    [result[@"bytes"] unsignedLongLongValue] / 1048576.0]);
            }
            [weakSelf rebuild];
        });
    });
}

/// 进后台争取时间：超时后收尾、结束后台任务，靠 checkpoint 在重开 App 后续上。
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

#pragma mark - 未完成 checkpoint 的续备/放弃

- (nullable LCOrbitBackupCheckpoint *)pendingCheckpoint {
    if (self.backupRunning) return nil;
    LCOrbitBackupCheckpoint *checkpoint = [LCOrbitBackupCheckpoint load];
    return checkpoint;
}

- (void)tapResumeCheckpoint {
    LCOrbitBackupCheckpoint *checkpoint = [self pendingCheckpoint];
    if (!checkpoint) { [self rebuild]; return; }
    NSURL *archive = [NSURL fileURLWithPath:checkpoint.archivePath];
    [self startBackupToArchive:archive];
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
    LCBackupPush(self, [[LCOrbitBackupDirectoryVC alloc] initWithTheme:self.theme]);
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
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    NSString *directory = LCBackupPreferenceString(kBackupDirKey);

    /* 1. 备份目录：文件选择器 */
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
                LCBackupRow(@"继续上次备份", nil, YES, NO, self.theme, self, @selector(tapResumeCheckpoint)),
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
        [rows addObject:row];
    }
    LCBackupAddGroup(self.stack, @"备份 · 按时间", rows, self.theme);
}

@end

#pragma mark - 备份目录选择页

@interface LCOrbitBackupDirectoryVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy,nullable) NSString *pickedLocation;
@property(nonatomic,copy,nullable) NSString *pickedPath;
@end

@implementation LCOrbitBackupDirectoryVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) _theme = theme;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"使用此文件夹" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(useFolder)];
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self rebuild];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (void)cancel {
    if (self.navigationController) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)useFolder {
    if (!self.pickedPath.length) return;
    [[LCOrbitStorage preferences] setObject:self.pickedPath forKey:kBackupDirKey];
    [[LCOrbitStorage preferences] synchronize];
    [self cancel];
}

- (void)tapLocation:(UIControl *)sender {
    if (![sender.accessibilityIdentifier length]) return;
    self.pickedLocation = sender.accessibilityIdentifier;
    self.pickedPath = nil;
    [self rebuild];
}

- (void)tapFolder:(UIControl *)sender {
    self.pickedPath = sender.accessibilityIdentifier;
    [self rebuild];
}

- (UIControl *)labelRowWithTitle:(NSString *)title value:(NSString *)value {
    UIControl *row = [LCOrbitSettingsViews rowWithTitle:title value:value symbol:nil badgeColor:nil
                                           destructive:NO showChevron:NO theme:self.theme
                                                target:nil action:NULL];
    row.userInteractionEnabled = YES;
    row.accessibilityTraits = UIAccessibilityTraitStaticText;
    return row;
}

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    NSArray<NSString *> *locations = LCOrbitBackupLocationOptions() ?: @[@"本机", @"iCloud", @"外置"];
    self.title = self.pickedLocation
        ? (self.pickedPath.lastPathComponent.length ? self.pickedPath.lastPathComponent : self.pickedLocation)
        : @"选择备份目录";
    self.navigationItem.rightBarButtonItem.enabled = self.pickedPath.length > 0;

    if (!self.pickedLocation) {
        NSMutableArray<UIView *> *rows = [NSMutableArray array];
        for (NSString *location in locations) {
            UIControl *row = LCBackupRow(location, nil, YES, NO, self.theme, self, @selector(tapLocation:));
            row.accessibilityIdentifier = location;
            [rows addObject:row];
        }
        LCBackupAddGroup(self.stack, @"位置", rows, self.theme);
        return;
    }

    /* 位置 → 文件夹：目录树固定一层，选中的路径就是备份与读取路径。 */
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:LCBackupDefaultFolderName()];
    if (![NSFileManager.defaultManager fileExistsAtPath:folder]) {
        [NSFileManager.defaultManager createDirectoryAtPath:folder
                               withIntermediateDirectories:YES
                                                attributes:nil
                                                     error:NULL];
    }
    NSMutableArray<UIView *> *folderRows = [NSMutableArray array];
    if ([NSFileManager.defaultManager fileExistsAtPath:folder]) {
        UIControl *row = LCBackupRow(folder.lastPathComponent,
                                     [self.pickedPath isEqualToString:folder] ? @"✓" : nil,
                                     YES, NO, self.theme, self, @selector(tapFolder:));
        row.accessibilityIdentifier = folder;
        [folderRows addObject:row];
    } else {
        [folderRows addObject:[self labelRowWithTitle:@"没有子文件夹" value:nil]];
    }
    LCBackupAddGroup(self.stack, self.pickedLocation, folderRows, self.theme);

    LCBackupAddGroup(self.stack, nil, @[
        [self labelRowWithTitle:@"当前路径" value:(self.pickedPath ?: @"未选择")]
    ], self.theme);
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
        NSMutableArray<UIView *> *rows = [NSMutableArray array];
        for (NSString *item in @[@"SideStore 账户", @"签名证书", @"Anisette 服务器"]) {
            [rows addObject:LCBackupRow(item, @"✓", NO, NO, self.theme, nil, NULL)];
        }
        LCBackupAddGroup(self.stack, @"保留项内容", rows, self.theme);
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
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong,nullable) NSURL *archive;
@property(nonatomic,strong,nullable) NSDictionary *result;
@property(nonatomic,copy,nullable) NSString *failure;
@property(nonatomic,assign) NSUInteger skipped;
@property(nonatomic,assign) NSUInteger skippedDirs;
@property(nonatomic,assign) NSUInteger skippedFiles;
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
    [self rebuild];
    [self runVerify];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        [self rebuild];
    }
}

- (NSURL *)latestArchive {
    NSURL *folder = LCBackupOpenFolder();
    return LCBackupZipSnapshots(folder).firstObject;
}

- (void)runVerify {
    NSURL *archive = [self latestArchive];
    self.archive = archive;
    if (!archive) { [self rebuild]; return; }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *result = [LCOrbitBackupEngine verifyArchiveAtURL:archive error:&error];
        NSUInteger skipped = 0, skippedDirs = 0, skippedFiles = 0;
        LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:archive.path];
        if (reader) {
            NSArray<LCOrbitBackupZipEntry *> *all = reader.entries ?: @[];
            skipped = all.count - LCBackupFilteredEntries(all).count;
            LCBackupSkippedCounts(LCBackupSkippedEntries(all), &skippedDirs, &skippedFiles);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.result = result;
            weakSelf.failure = result ? nil : (error.localizedDescription ?: @"校验失败");
            weakSelf.skipped = skipped;
            weakSelf.skippedDirs = skippedDirs;
            weakSelf.skippedFiles = skippedFiles;
            [weakSelf rebuild];
        });
    });
}

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    if (!self.archive) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(@"先选择备份目录并确保有备份包", nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        LCBackupAddGroup(self.stack, @"跳过内容", @[
            LCBackupRow(@"已忽略日志 0 个目录 · 0 个文件", nil, NO, NO, self.theme, nil, NULL)
        ], self.theme);
        return;
    }

    LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(@"校验最新包", LCBackupSnapshotTitle(self.archive), NO, NO, self.theme, nil, NULL)
    ], self.theme);

    NSString *files = self.result ? [NSString stringWithFormat:@"%lu 个",
        (unsigned long)[self.result[@"files"] unsignedIntegerValue]] : @"—";
    NSString *checksum = self.result ? @"通过" : (self.failure ?: @"校验中…");
    NSString *restorable = self.result ? @"完整" : @"—";
    LCBackupAddGroup(self.stack, @"校验结果", @[
        LCBackupRow(@"文件数", files, NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"体积", LCBackupSnapshotSize(self.archive), NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"校验和", checksum, NO, NO, self.theme, nil, NULL),
        LCBackupRow(@"可恢复", restorable, NO, NO, self.theme, nil, NULL)
    ], self.theme);

    LCBackupAddGroup(self.stack, @"跳过内容", @[
        LCBackupRow([NSString stringWithFormat:@"已忽略日志 %lu 个目录 · %lu 个文件",
                     (unsigned long)self.skippedDirs, (unsigned long)self.skippedFiles],
                    nil, NO, NO, self.theme, nil, NULL)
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
    self.catalog = [LCOrbitBackupEngine restoreCatalogAtURL:self.archive error:NULL];
    NSDictionary *paths = [self.catalog[@"paths"] isKindOfClass:NSDictionary.class] ? self.catalog[@"paths"] : @{};
    self.groupKeys = [paths.allKeys sortedArrayUsingSelector:@selector(compare:)];
    [self.selected removeAllObjects];
    for (NSString *key in self.groupKeys) [self.selected addObject:key];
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

- (void)mirrorSwitchChanged:(UISwitch *)sender {
    LCBackupSetBool(kBackupRestoreMirrorKey, sender.isOn);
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

- (void)confirmRestore {
    if (!self.selected.count || self.presentedViewController) return;
    __weak typeof(self) weakSelf = self;
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"恢复所选"
                         message:[NSString stringWithFormat:@"将恢复 %lu 组内容",
                                  (unsigned long)self.selected.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *action) {
        (void)action;
        [weakSelf runRestore];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)runRestore {
    NSURL *archive = self.archive;
    NSSet<NSString *> *selection = [self.selected copy];
    NSDictionary *catalog = self.catalog;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL ok = [LCOrbitBackupEngine mergeArchiveAtURL:archive
                                                  roots:[LCOrbitBackupEngine roots]
                                                catalog:catalog
                                              selection:selection
                                                 mirror:LCBackupPreferenceBool(kBackupRestoreMirrorKey)
                                               progress:nil
                                                  error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            LCBackupAlert(weakSelf, @"恢复所选", ok ? @"已完成" : (error.localizedDescription ?: @"恢复失败"));
        });
    });
}

- (void)rebuild {
    if (!self.stack) return;
    LCBackupClearStack(self.stack);

    if (!self.groupKeys.count) {
        LCBackupAddGroup(self.stack, nil, @[
            LCBackupRow(@"这个备份里没有可恢复的内容", nil, NO, NO, self.theme, nil, NULL)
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

    LCBackupAddGroup(self.stack, @"恢复方式", @[
        [LCOrbitSettingsViews switchRowWithTitle:@"全量镜像恢复"
                                            isOn:LCBackupPreferenceBool(kBackupRestoreMirrorKey)
                                         enabled:YES tag:601 theme:self.theme
                                          target:self action:@selector(mirrorSwitchChanged:)]
    ], self.theme);

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    [confirm setTitle:@"恢复所选" forState:UIControlStateNormal];
    confirm.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    confirm.backgroundColor = self.theme.accent;
    confirm.tintColor = UIColor.whiteColor;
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
                                                         isOn:[LCOrbitSideloadBackup categorySelected:key]
                                                      enabled:YES tag:0
                                                        theme:self.theme target:self
                                                       action:@selector(switchChanged:)];
        for (UIView *sub in row.subviews) {
            if ([sub isKindOfClass:UISwitch.class]) ((UISwitch *)sub).accessibilityIdentifier = key;
        }
        [rows addObject:row];
    }
    LCBackupAddGroup(self.stack, @"备份内容", rows, self.theme);

    LCBackupAddGroup(self.stack, nil, @[
        LCBackupRow(@"只导出 Anisette 偏好；钥匙串扫描（账户 / 证书）本版本未开放",
                    nil, NO, NO, self.theme, nil, NULL)
    ], self.theme);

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
