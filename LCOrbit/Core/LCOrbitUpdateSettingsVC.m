#import "LCOrbitUpdateSettingsVC.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"

static NSString *const kAutoCheckUpdateKey = @"LCFloatingMenu.autoCheckUpdate";
static NSString *const kUpdateIntervalKey  = @"LCFloatingMenu.updateCheckIntervalHours";
static NSString *const kUpdateScopeKey     = @"LCFloatingMenu.updateCheckScope";

@interface LCOrbitUpdateListPlaceholderVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTitle:(NSString *)title
                         rows:(NSArray<NSDictionary<NSString *, NSString *> *> *)rows
                        theme:(LCOrbitSettingsTheme *)theme;
@end

@interface LCOrbitUpdateListPlaceholderVC ()
@property(nonatomic,copy) NSArray<NSDictionary<NSString *, NSString *> *> *rows;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@end

@implementation LCOrbitUpdateListPlaceholderVC

- (instancetype)initWithTitle:(NSString *)title
                         rows:(NSArray<NSDictionary<NSString *, NSString *> *> *)rows
                        theme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        self.title = title;
        _rows = [rows copy];
        _theme = theme;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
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

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithCapacity:self.rows.count];
    for (NSDictionary<NSString *, NSString *> *entry in self.rows) {
        [views addObject:[LCOrbitSettingsViews rowWithTitle:entry[@"title"] ?: @""
                                                      value:entry[@"value"]
                                                     symbol:nil
                                                 badgeColor:nil
                                                destructive:NO
                                                showChevron:NO
                                                      theme:self.theme
                                                     target:nil
                                                     action:NULL]];
    }
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:views indent:16 theme:self.theme];
    if (card) [self.stack addArrangedSubview:card];
}

@end

@interface LCOrbitUpdateSettingsVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@end

@implementation LCOrbitUpdateSettingsVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"更新设置";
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

- (BOOL)autoCheckEnabled {
    id val = [[LCOrbitStorage preferences] objectForKey:kAutoCheckUpdateKey];
    return [val respondsToSelector:@selector(boolValue)] ? [val boolValue] : YES;
}

- (NSInteger)intervalHours {
    id val = [[LCOrbitStorage preferences] objectForKey:kUpdateIntervalKey];
    return [val respondsToSelector:@selector(integerValue)] ? [val integerValue] : 6;
}

- (NSInteger)checkScope {
    id val = [[LCOrbitStorage preferences] objectForKey:kUpdateScopeKey];
    return [val respondsToSelector:@selector(integerValue)] ? [val integerValue] : 2;
}

- (void)autoCheckToggled:(UISwitch *)sender {
    [[LCOrbitStorage preferences] setBool:sender.isOn forKey:kAutoCheckUpdateKey];
    [[LCOrbitStorage preferences] synchronize];
    if (self.onAutoCheckChanged) self.onAutoCheckChanged(sender.isOn);
}

- (void)triggerImmediateCheck {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"立即检测"
                                                                   message:@"应用更新检测引擎将在后续分片接入。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pickInterval {
    NSInteger currentIndex = LCOrbitUpdateIntervalIndexForHours([self intervalHours]);
    __weak typeof(self) weakSelf = self;
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:@"检测间隔"
                                 options:LCOrbitUpdateIntervalOptions()
                           selectedIndex:currentIndex
                                   theme:self.theme
                                onSelect:^(NSInteger index) {
        NSInteger hours = LCOrbitUpdateIntervalHoursForIndex(index);
        [[LCOrbitStorage preferences] setInteger:hours forKey:kUpdateIntervalKey];
        [[LCOrbitStorage preferences] synchronize];
        [weakSelf rebuild];
    }];
}

- (void)pickScope {
    NSInteger currentScope = [self checkScope];
    __weak typeof(self) weakSelf = self;
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:@"检测范围"
                                 options:LCOrbitUpdateScopeOptions()
                           selectedIndex:currentScope
                                   theme:self.theme
                                onSelect:^(NSInteger index) {
        [[LCOrbitStorage preferences] setInteger:index forKey:kUpdateScopeKey];
        [[LCOrbitStorage preferences] synchronize];
        [weakSelf rebuild];
    }];
}

- (void)openBindings {
    NSArray *rows = @[
        @{@"title": @"待确认", @"value": @"0"},
        @{@"title": @"其他 App", @"value": @"0"}
    ];
    LCOrbitUpdateListPlaceholderVC *vc = [[LCOrbitUpdateListPlaceholderVC alloc]
        initWithTitle:@"候选绑定" rows:rows theme:self.theme];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openIgnoreList {
    NSArray *rows = @[@{@"title": @"已忽略", @"value": @"0"}];
    LCOrbitUpdateListPlaceholderVC *vc = [[LCOrbitUpdateListPlaceholderVC alloc]
        initWithTitle:@"忽略列表" rows:rows theme:self.theme];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)checkSelfUpdate {
    if (self.onCheckSelfUpdate) self.onCheckSelfUpdate(self);
}

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }

    UIView *autoSwitch = [LCOrbitSettingsViews switchRowWithTitle:@"自动检测更新"
                                                             isOn:[self autoCheckEnabled]
                                                          enabled:YES
                                                              tag:401
                                                            theme:self.theme
                                                           target:self
                                                           action:@selector(autoCheckToggled:)];
    UIControl *checkNowRow = [LCOrbitSettingsViews rowWithTitle:@"立即检测"
                                                          value:nil
                                                         symbol:nil
                                                     badgeColor:nil
                                                    destructive:NO
                                                    showChevron:YES
                                                          theme:self.theme
                                                         target:self
                                                         action:@selector(triggerImmediateCheck)];
    UIControl *intervalRow = [LCOrbitSettingsViews rowWithTitle:@"检测间隔"
                                                          value:LCOrbitUpdateIntervalLabelForHours([self intervalHours])
                                                         symbol:nil
                                                     badgeColor:nil
                                                    destructive:NO
                                                    showChevron:YES
                                                          theme:self.theme
                                                         target:self
                                                         action:@selector(pickInterval)];
    UIControl *scopeRow = [LCOrbitSettingsViews rowWithTitle:@"检测范围"
                                                       value:LCOrbitUpdateScopeLabel([self checkScope])
                                                      symbol:nil
                                                  badgeColor:nil
                                                 destructive:NO
                                                 showChevron:YES
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(pickScope)];
    UIControl *bindRow = [LCOrbitSettingsViews rowWithTitle:@"候选绑定"
                                                      value:nil
                                                     symbol:nil
                                                 badgeColor:nil
                                                destructive:NO
                                                showChevron:YES
                                                      theme:self.theme
                                                     target:self
                                                     action:@selector(openBindings)];
    UIControl *ignoreRow = [LCOrbitSettingsViews rowWithTitle:@"忽略列表"
                                                        value:nil
                                                       symbol:nil
                                                   badgeColor:nil
                                                  destructive:NO
                                                  showChevron:YES
                                                        theme:self.theme
                                                       target:self
                                                       action:@selector(openIgnoreList)];

    UIView *mainCard = [LCOrbitSettingsViews groupedCardWithRows:@[
        autoSwitch, checkNowRow, intervalRow, scopeRow, bindRow, ignoreRow
    ] indent:16 theme:self.theme];
    if (mainCard) [self.stack addArrangedSubview:mainCard];

    UIControl *selfUpdateRow = [LCOrbitSettingsViews rowWithTitle:@"检查本体更新"
                                                            value:nil
                                                           symbol:nil
                                                       badgeColor:nil
                                                      destructive:NO
                                                      showChevron:YES
                                                            theme:self.theme
                                                           target:self
                                                           action:@selector(checkSelfUpdate)];
    UIView *selfCard = [LCOrbitSettingsViews groupedCardWithRows:@[selfUpdateRow] indent:16 theme:self.theme];
    if (selfCard) [self.stack addArrangedSubview:selfCard];
}

@end
