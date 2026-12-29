#import "LCOrbitUpdateSettingsVC.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitUpdateEngine.h"
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitStorage.h"
#import "LCOrbitHost.h"

static NSString *const kAutoCheckUpdateKey = @"LCFloatingMenu.autoCheckUpdate";
static NSString *const kUpdateIntervalKey  = @"LCFloatingMenu.updateCheckIntervalHours";
static NSString *const kUpdateScopeKey     = @"LCFloatingMenu.updateCheckScope";
static NSString *const kAltStoreSourceURLsKey = @"LCAltStoreSourceURLs";

@interface LCOrbitUpdateListPlaceholderVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTitle:(NSString *)title
                         rows:(NSArray<NSDictionary<NSString *, NSString *> *> *)rows
                        theme:(LCOrbitSettingsTheme *)theme;
@end

@interface LCOrbitUpdateListPlaceholderVC ()
@property(nonatomic,copy) NSArray<NSDictionary<NSString *, NSString *> *> *rows;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy) NSString *lastCheckSummary;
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
@property(nonatomic,copy) NSString *lastCheckSummary;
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
    __weak typeof(self) weakSelf = self;
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"立即检测"
                                                                     message:@"正在检测…"
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:^{
        __block int64_t done = 0, total = 0;
        __block NSString *stage = @"扫描已安装 App…";
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [LCOrbitUpdateEngine checkForced:YES gitHubToken:@"" progress:^(NSInteger d, NSInteger t, NSString *s) {
                done = d; total = t; stage = s ?: stage;
            } completion:^(NSDictionary *summary) {
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
            dispatch_async(dispatch_get_main_queue(), ^{
                [progress dismissViewControllerAnimated:YES completion:^{
                    weakSelf.lastCheckSummary = [NSString stringWithFormat:@"%ld 个应用，%ld 个有更新",
                        (long)total, (long)[LCOrbitUpdateEngine updates].count];
                    [weakSelf showMessage:@"检测完成" message:weakSelf.lastCheckSummary];
                    [weakSelf rebuild];
                }];
            });
        });
    }];
}

- (void)showMessage:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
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

#pragma mark - 仓库源

- (NSArray<NSString *> *)sourceURLStrings {
    NSArray *raw = [[LCOrbitHost hostDefaults] arrayForKey:kAltStoreSourceURLsKey];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in raw) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *url = [(NSString *)item stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (url.length) [out addObject:url];
    }
    return [out copy];
}

// 与 LCOrbitUpdateEngine sourceURLs / LiveContainer 的源列表保持同一判定：
// 允许 http(s) 地址、file 地址和本地绝对路径，其它一律视为非法。
- (NSString *)normalizedSourceURL:(NSString *)rawValue {
    NSString *trimmed = [(rawValue ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) return nil;
    if ([trimmed hasPrefix:@"/"]) {
        return trimmed;
    }
    NSString *candidate = trimmed;
    NSString *scheme = [NSURLComponents componentsWithString:trimmed].scheme.lowercaseString;
    if (!scheme.length && trimmed.pathExtension.length) {
        candidate = [@"https://" stringByAppendingString:trimmed];
    }
    NSURLComponents *components = [NSURLComponents componentsWithString:candidate];
    scheme = components.scheme.lowercaseString;
    NSString *host = components.host;
    if (!scheme.length || !host.length) return nil;
    if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) {
        return components.URL.absoluteString;
    }
    if ([scheme isEqual:@"file"] && components.path.length > 1) {
        return components.URL.absoluteString;
    }
    return nil;
}

- (void)persistSourceURLStrings:(NSArray<NSString *> *)sources {
    NSUserDefaults *defaults = [LCOrbitHost hostDefaults];
    [defaults setObject:sources forKey:kAltStoreSourceURLsKey];
    [defaults synchronize];
}

- (void)exportSources {
    NSArray<NSString *> *sources = [self sourceURLStrings];
    if (!sources.count) {
        [self showMessage:@"仓库源" message:@"当前没有可分享的仓库源。"];
        return;
    }
    NSString *text = [[sources componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[text] applicationActivities:nil];
    UIPopoverPresentationController *popover = share.popoverPresentationController;
    if (popover) {
        popover.sourceView = self.view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), 100, 1, 1);
    }
    [self presentViewController:share animated:YES completion:nil];
}

- (void)importSources {
    if (self.presentedViewController) return;
    __weak typeof(self) weakSelf = self;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"导入仓库源"
                                                                   message:@"每行粘贴一个仓库源地址，已有的源会自动去重。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"https://example.com/source.json";
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.spellCheckingType = UITextSpellCheckingTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:@"导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        [weakSelf importSourceText:field.text];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)importSourceText:(NSString *)text {
    NSArray<NSString *> *lines = [(text ?: @"") componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSArray<NSString *> *existing = [self sourceURLStrings];
    NSMutableArray<NSString *> *merged = [existing mutableCopy];
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithArray:existing];
    NSUInteger added = 0, invalid = 0, duplicate = 0;
    for (NSString *line in lines) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!trimmed.length) continue;
        NSString *normalized = [self normalizedSourceURL:trimmed];
        if (!normalized) { invalid += 1; continue; }
        if ([seen containsObject:normalized]) { duplicate += 1; continue; }
        [seen addObject:normalized];
        [merged addObject:normalized];
        added += 1;
    }
    if (added) {
        [self persistSourceURLStrings:merged];
        [LCOrbitUpdateEngine revalidate];
        [self rebuild];
    }
    NSString *message = [NSString stringWithFormat:@"新增 %lu 个仓库源，跳过 %lu 个重复项、%lu 个无法识别的地址。",
                         (unsigned long)added, (unsigned long)duplicate, (unsigned long)invalid];
    UIAlertController *result = [UIAlertController alertControllerWithTitle:@"导入仓库源"
                                                                    message:message
                                                             preferredStyle:UIAlertControllerStyleAlert];
    [result addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:result animated:YES completion:nil];
}

- (void)openBindings {
    NSDictionary *sections = [LCOrbitUpdateBinding sectionsForApps:LCOrbitUpdateEngine.installedApps];
    NSArray<NSDictionary *> *pending = sections[@"pending"] ?: @[];
    NSArray<NSDictionary *> *other = sections[@"other"] ?: @[];
    NSArray<NSDictionary *> *bound = sections[@"bound"] ?: @[];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *rows = [NSMutableArray array];
    [rows addObject:@{@"title": @"已绑定", @"value": @(bound.count).stringValue}];
    [rows addObject:@{@"title": @"待确认", @"value": @(pending.count).stringValue}];
    [rows addObject:@{@"title": @"其他 App", @"value": @(other.count).stringValue}];
    for (NSDictionary *app in pending) {
        NSString *name = app[@"name"] ?: app[@"bundleId"] ?: @"";
        [rows addObject:@{@"title": name, @"value": @"待确认"}];
    }
    LCOrbitUpdateListPlaceholderVC *vc = [[LCOrbitUpdateListPlaceholderVC alloc]
        initWithTitle:@"候选绑定" rows:rows theme:self.theme];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openIgnoreList {
    NSArray<NSDictionary *> *entries = [LCOrbitUpdateBinding ignoredEntries];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *rows = [NSMutableArray array];
    [rows addObject:@{@"title": @"已忽略", @"value": @(entries.count).stringValue}];
    for (NSDictionary *entry in entries) {
        NSString *name = entry[@"appName"] ?: entry[@"bid"] ?: @"";
        NSString *type = [entry[@"type"] isEqual:@"app"] ? @"App 忽略" : @"版本忽略";
        NSString *version = entry[@"version"] ?: @"";
        NSString *value = version.length ? [NSString stringWithFormat:@"%@ · %@", type, version] : type;
        [rows addObject:@{@"title": name, @"value": value}];
    }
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
    UIView *mainCard = [LCOrbitSettingsViews groupedCardWithRows:@[
        autoSwitch, checkNowRow, intervalRow, scopeRow
    ] indent:16 theme:self.theme];
    if (mainCard) [self.stack addArrangedSubview:mainCard];

    UIControl *exportRow = [LCOrbitSettingsViews rowWithTitle:@"导出仓库源"
                                                        value:@"分享给其他人"
                                                       symbol:nil
                                                   badgeColor:nil
                                                  destructive:NO
                                                  showChevron:YES
                                                        theme:self.theme
                                                       target:self
                                                       action:@selector(exportSources)];
    UIControl *importRow = [LCOrbitSettingsViews rowWithTitle:@"导入仓库源"
                                                        value:@"从文本导入"
                                                       symbol:nil
                                                   badgeColor:nil
                                                  destructive:NO
                                                  showChevron:YES
                                                        theme:self.theme
                                                       target:self
                                                       action:@selector(importSources)];
    UIView *sourceCard = [LCOrbitSettingsViews groupedCardWithRows:@[
        exportRow, importRow
    ] indent:16 theme:self.theme];
    if (sourceCard) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"仓库源"
                                                                       card:sourceCard
                                                                      theme:self.theme]];
    }
}

@end
