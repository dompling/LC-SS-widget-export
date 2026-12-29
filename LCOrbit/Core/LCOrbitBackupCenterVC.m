#import "LCOrbitBackupCenterVC.h"
#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupSource.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"

static NSString *const kBackupLocationKey     = @"LCFloatingMenu.backupLocation";
static NSString *const kBackupLastSnapshotKey = @"LCFloatingMenu.backupLastSnapshot";
static NSString *const kBackupWebDAVURLKey    = @"LCFloatingMenu.backupWebDAVURL";

@interface LCOrbitBackupCenterVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@end

@implementation LCOrbitBackupCenterVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"备份管理";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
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

- (NSInteger)backupLocation {
    id val = [[LCOrbitStorage preferences] objectForKey:kBackupLocationKey];
    return [val respondsToSelector:@selector(integerValue)] ? [val integerValue] : 0;
}

- (NSString *)lastSnapshotLabel {
    id val = [[LCOrbitStorage preferences] objectForKey:kBackupLastSnapshotKey];
    return ([val isKindOfClass:NSString.class] && [(NSString *)val length]) ? val : @"无";
}

- (NSString *)webDAVStatusLabel {
    id val = [[LCOrbitStorage preferences] objectForKey:kBackupWebDAVURLKey];
    return ([val isKindOfClass:NSString.class] && [(NSString *)val length]) ? @"已配置" : @"未配置";
}

- (void)showMessage:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tapBackupNow {
    NSError *folderError = nil;
    NSURL *folder = [LCOrbitBackupSource openFolder:&folderError];
    if (!folder) { [self showMessage:@"立即备份" message:folderError.localizedDescription ?: @"请先选择备份文件夹"]; return; }
    NSURL *archive = [LCOrbitBackupSource newArchiveInFolder:folder];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *result = [LCOrbitBackupEngine createArchiveAtURL:archive
                                                                 roots:[LCOrbitBackupEngine roots]
                                                              progress:nil error:&error];
        [LCOrbitBackupSource closeFolder:folder];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!result) [weakSelf showMessage:@"立即备份" message:error.localizedDescription ?: @"备份失败"];
            else [weakSelf showMessage:@"备份完成" message:[NSString stringWithFormat:@"%lu 个文件 · %.1f MB",
                (unsigned long)[result[@"files"] unsignedIntegerValue], [result[@"bytes"] unsignedLongLongValue] / 1048576.0]];
            [weakSelf rebuild];
        });
    });
}
- (void)tapRecentSnapshot {
    NSError *folderError = nil;
    NSURL *folder = [LCOrbitBackupSource openFolder:&folderError];
    if (!folder) { [self showMessage:@"最近快照" message:folderError.localizedDescription ?: @"请先选择备份文件夹"]; return; }
    NSArray<NSURL *> *snapshots = [LCOrbitBackupSource snapshotsInFolder:folder error:&folderError];
    [LCOrbitBackupSource closeFolder:folder];
    if (!snapshots.count) { [self showMessage:@"最近快照" message:@"还没有备份"]; return; }
    [self showMessage:@"最近快照" message:snapshots.firstObject.lastPathComponent];
}
- (void)tapVerifyBackup {
    NSError *folderError = nil;
    NSURL *folder = [LCOrbitBackupSource openFolder:&folderError];
    if (!folder) { [self showMessage:@"校验备份" message:folderError.localizedDescription ?: @"请先选择备份文件夹"]; return; }
    NSArray<NSURL *> *snapshots = [LCOrbitBackupSource snapshotsInFolder:folder error:&folderError];
    [LCOrbitBackupSource closeFolder:folder];
    if (!snapshots.count) { [self showMessage:@"校验备份" message:@"还没有备份"]; return; }
    NSURL *latest = snapshots.firstObject;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSDictionary *result = [LCOrbitBackupEngine verifyArchiveAtURL:latest error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!result) [weakSelf showMessage:@"校验备份" message:error.localizedDescription ?: @"校验失败"];
            else [weakSelf showMessage:@"校验通过" message:[NSString stringWithFormat:@"%lu 个文件",
                (unsigned long)[result[@"files"] unsignedIntegerValue]]];
        });
    });
}
- (void)tapRestoreBackup {
    NSError *folderError = nil;
    NSURL *folder = [LCOrbitBackupSource openFolder:&folderError];
    if (!folder) { [self showMessage:@"恢复备份" message:folderError.localizedDescription ?: @"请先选择备份文件夹"]; return; }
    NSArray<NSURL *> *snapshots = [LCOrbitBackupSource snapshotsInFolder:folder error:&folderError];
    [LCOrbitBackupSource closeFolder:folder];
    if (!snapshots.count) { [self showMessage:@"恢复备份" message:@"还没有备份"]; return; }
    NSError *error = nil;
    NSDictionary *catalog = [LCOrbitBackupEngine restoreCatalogAtURL:snapshots.firstObject error:&error];
    if (!catalog) { [self showMessage:@"恢复备份" message:error.localizedDescription ?: @"无法读取备份"]; return; }
    NSUInteger groups = ((NSDictionary *)catalog[@"paths"]).count;
    [self showMessage:@"恢复备份" message:[NSString stringWithFormat:@"可恢复 %lu 组", (unsigned long)groups]];
}
- (void)tapWebDAV { [self showMessage:@"WebDAV" message:@"WebDAV 尚未接入"]; }
- (void)tapSideloadBackup { [self showMessage:@"侧载信息备份" message:@"侧载信息备份尚未接入"]; }

- (void)pickBackupLocation {
    NSInteger current = [self backupLocation];
    __weak typeof(self) weakSelf = self;
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:@"备份位置"
                                 options:LCOrbitBackupLocationOptions()
                           selectedIndex:current
                                   theme:self.theme
                                onSelect:^(NSInteger index) {
        [[LCOrbitStorage preferences] setInteger:index forKey:kBackupLocationKey];
        [[LCOrbitStorage preferences] synchronize];
        [weakSelf rebuild];
    }];
}

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }

    UIControl *r1 = [LCOrbitSettingsViews rowWithTitle:@"立即备份"
                                                 value:nil symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapBackupNow)];
    UIControl *r2 = [LCOrbitSettingsViews rowWithTitle:@"最近快照"
                                                 value:[self lastSnapshotLabel] symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapRecentSnapshot)];
    UIControl *r3 = [LCOrbitSettingsViews rowWithTitle:@"校验备份"
                                                 value:nil symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapVerifyBackup)];
    UIControl *r4 = [LCOrbitSettingsViews rowWithTitle:@"恢复备份"
                                                 value:nil symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapRestoreBackup)];
    UIView *card1 = [LCOrbitSettingsViews groupedCardWithRows:@[r1, r2, r3, r4] indent:16 theme:self.theme];
    if (card1) [self.stack addArrangedSubview:card1];

    UIControl *r5 = [LCOrbitSettingsViews rowWithTitle:@"备份位置"
                                                 value:LCOrbitBackupLocationLabel([self backupLocation])
                                                symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(pickBackupLocation)];
    UIControl *r6 = [LCOrbitSettingsViews rowWithTitle:@"WebDAV"
                                                 value:[self webDAVStatusLabel]
                                                symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapWebDAV)];
    UIControl *r7 = [LCOrbitSettingsViews rowWithTitle:@"侧载信息备份"
                                                 value:nil symbol:nil badgeColor:nil
                                           destructive:NO showChevron:YES theme:self.theme
                                                target:self action:@selector(tapSideloadBackup)];
    UIView *card2 = [LCOrbitSettingsViews groupedCardWithRows:@[r5, r6, r7] indent:16 theme:self.theme];
    if (card2) [self.stack addArrangedSubview:card2];
}

@end
