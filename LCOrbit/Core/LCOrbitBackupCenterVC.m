#import "LCOrbitBackupCenterVC.h"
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

- (void)showPendingAction:(NSString *)title {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:@"全量备份模块将在后续分片接入。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tapBackupNow { [self showPendingAction:@"立即备份"]; }
- (void)tapRecentSnapshot { [self showPendingAction:@"最近快照"]; }
- (void)tapVerifyBackup { [self showPendingAction:@"校验备份"]; }
- (void)tapRestoreBackup { [self showPendingAction:@"恢复备份"]; }
- (void)tapWebDAV { [self showPendingAction:@"WebDAV"]; }
- (void)tapSideloadBackup { [self showPendingAction:@"侧载信息备份"]; }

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
