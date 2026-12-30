#import "LCOrbitAppDetailVC.h"
#import "LCOrbitSettingsViews.h"
#import "LCOrbitStorage.h"
#import "LCOrbitMigration.h"
#import "LCOrbitGuestService.h"
#import "LCOrbitMultitask.h"
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitUpdateEngine.h"

static NSInteger const kAppDetailSliderTag      = 9730;
static NSInteger const kAppDetailOverrideTag    = 9731;
static NSInteger const kAppDetailDoubleTapTag   = 9732;
static NSInteger const kAppDetailAppEnabledTag  = 9733;
static NSInteger const kAppDetailFavoriteTag    = 9734;
static NSInteger const kAppDetailPiPTag         = 9735;
static NSInteger const kAppDetailIgnoreTag      = 9736;
static NSInteger const kAppDetailCompatibilityTag = 9737;
static NSInteger const kAppDetailCandidatesTag  = 9738;
static NSInteger const kAppDetailRepoTag        = 9739;
static NSInteger const kAppDetailChannelTag     = 9740;
static NSInteger const kAppDetailIgnoreVerTag   = 9741;
static NSInteger const kAppDetailCheckNowTag    = 9742;

static NSString *const kFavoritePathsKey = @"LCFloatingMenu.favoritePaths";
static NSString *const kIdleAlphaKey     = @"LCFloatingMenu.idleAlpha";
static NSString *const kConfirmKey       = @"LCFloatingMenu.confirm";

static id AppDetailPref(NSString *key) {
    return [[LCOrbitStorage preferences] objectForKey:key];
}

static BOOL AppDetailBool(NSString *key, BOOL fallback) {
    id value = AppDetailPref(key);
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : fallback;
}

static NSString *AppDetailString(NSDictionary *app, NSString *key) {
    id value = app[key];
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static NSString *AppDetailKey(NSDictionary *app) {
    NSString *identity = AppDetailString(app, @"identity");
    return identity.length ? identity : AppDetailString(app, @"path");
}

/// 应用管理里的 App 字典与更新引擎的 installedApps 用安装目录对齐，
/// 拿不到目录时退回 bundle 名字。
static NSString *AppDetailBundleID(NSDictionary *app) {
    NSString *folder = AppDetailString(app, @"folder");
    if (folder.length) {
        for (NSDictionary *item in [LCOrbitUpdateEngine installedApps]) {
            if ([item[@"folder"] isEqual:folder] && [item[@"bundleId"] isKindOfClass:NSString.class]) {
                return item[@"bundleId"];
            }
        }
    }
    return AppDetailString(app, @"bundle");
}

/// 0 = 默认、1 = UIKit、2 = 物理避让。
static NSInteger AppDetailCompatMode(NSDictionary *app) {
    NSString *bundle = AppDetailString(app, @"path");
    if (!bundle.length) return 0;
    NSInteger mode = [LCOrbitMultitask topInsetModeForBundle:bundle];
    return (mode >= 0 && mode <= 2) ? mode : 0;
}

static NSString *AppDetailFormatBytes(unsigned long long bytes) {
    if (bytes == 0) return @"未知";
    if (bytes < 1024) return [NSString stringWithFormat:@"%llu B", bytes];
    double kb = bytes / 1024.0;
    if (kb < 1024) return [NSString stringWithFormat:@"%.1f KB", kb];
    double mb = kb / 1024.0;
    if (mb < 1024) return [NSString stringWithFormat:@"%.1f MB", mb];
    return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
}

#pragma mark - 子页

@interface LCOrbitAppChannelVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,strong) NSDictionary *app;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy,nullable) void (^onChanged)(void);
@end

@interface LCOrbitAppRepoVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,strong) NSDictionary *app;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy,nullable) void (^onChanged)(void);
@end

@interface LCOrbitAppCandidatesVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,strong) NSDictionary *app;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy,nullable) void (^onChanged)(void);
@end

@implementation LCOrbitAppChannelVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"检测渠道";
    [self.view setBackgroundColor:self.theme.background];
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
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

- (void)rebuild {
    if (!self.isViewLoaded || !self.stack) return;
    self.view.backgroundColor = self.theme.background;
    for (UIView *view in [self.stack.arrangedSubviews copy]) [view removeFromSuperview];
    NSArray<NSString *> *values = @[@"auto", @"source", @"github"];
    NSArray<NSString *> *names = @[@"自动", @"仅源", @"仅 GitHub"];
    NSString *current = [LCOrbitUpdateBinding channelForBundleID:self.bundleID];
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        BOOL on = [current isEqualToString:values[i]];
        UIControl *row = [LCOrbitSettingsViews rowWithTitle:names[i]
                                                      value:(on ? @"✓" : @"")
                                                     symbol:nil badgeColor:nil
                                                destructive:NO
                                                showChevron:NO
                                                      theme:self.theme
                                                     target:self
                                                     action:@selector(pickChannel:)];
        row.tag = (NSInteger)i;
        if (on) {
            UILabel *label = (UILabel *)[row viewWithTag:LCOrbitSettingsValueLabelTag];
            label.textColor = self.theme.accent;
        }
        [rows addObject:row];
    }
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:rows indent:16 theme:self.theme];
    if (card) [self.stack addArrangedSubview:card];
}

- (void)pickChannel:(UIControl *)sender {
    NSArray<NSString *> *values = @[@"auto", @"source", @"github"];
    NSInteger index = sender.tag;
    if (index < 0 || (NSUInteger)index >= values.count) return;
    [LCOrbitUpdateBinding setChannel:values[index] bundleID:self.bundleID];
    if (self.onChanged) self.onChanged();
    [self rebuild];
}

@end

@implementation LCOrbitAppRepoVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"GitHub 仓库";
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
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

- (NSString *)boundRepo {
    NSString *repo = [LCOrbitUpdateBinding bindings][self.bundleID];
    return ([repo isKindOfClass:NSString.class] && repo.length) ? repo : @"";
}

- (void)rebuild {
    if (!self.isViewLoaded || !self.stack) return;
    self.view.backgroundColor = self.theme.background;
    for (UIView *view in [self.stack.arrangedSubviews copy]) [view removeFromSuperview];
    NSString *repo = [self boundRepo];
    UIControl *idRow = [LCOrbitSettingsViews rowWithTitle:@"仓库"
                                                    value:self.bundleID
                                                   symbol:nil badgeColor:nil destructive:NO
                                              showChevron:NO theme:self.theme
                                                   target:nil action:NULL];
    UIControl *editRow = [LCOrbitSettingsViews rowWithTitle:@"仓库地址（owner/repo）"
                                                      value:(repo.length ? repo : @"未设置")
                                                     symbol:nil badgeColor:nil destructive:NO
                                                showChevron:YES theme:self.theme
                                                     target:self action:@selector(editRepo)];
    editRow.tag = kAppDetailRepoTag;
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:@[idRow, editRow] indent:16 theme:self.theme];
    if (card) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:self.app[@"title"]
                                                                      card:card
                                                                     theme:self.theme]];
    }
    UIControl *note = [LCOrbitSettingsViews rowWithTitle:@"绑定后会在检测更新时读取它的 Release"
                                                   value:nil symbol:nil badgeColor:nil
                                              destructive:NO showChevron:NO theme:self.theme
                                                   target:nil action:NULL];
    UIView *noteCard = [LCOrbitSettingsViews groupedCardWithRows:@[note] indent:16 theme:self.theme];
    if (noteCard) [self.stack addArrangedSubview:noteCard];
    if (repo.length) {
        UIControl *clear = [LCOrbitSettingsViews rowWithTitle:@"解除绑定"
                                                        value:nil symbol:nil badgeColor:nil
                                                  destructive:YES showChevron:NO theme:self.theme
                                                       target:self action:@selector(unbind)];
        UIView *clearCard = [LCOrbitSettingsViews groupedCardWithRows:@[clear] indent:16 theme:self.theme];
        if (clearCard) [self.stack addArrangedSubview:clearCard];
    }
}

- (void)editRepo {
    if (self.presentedViewController) return;
    NSString *current = [self boundRepo];
    __weak typeof(self) weakSelf = self;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"仓库地址"
                                                                  message:@"owner/repo"
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"owner/repo";
        field.text = current;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *text = alert.textFields.firstObject.text ?: @"";
        BOOL saved = [LCOrbitUpdateBinding bindRepo:text bundleID:weakSelf.bundleID];
        if (!saved) {
            [weakSelf showMessage:@"仓库地址不对" detail:@"格式应为 owner/repo"];
            return;
        }
        if (weakSelf.onChanged) weakSelf.onChanged();
        [weakSelf rebuild];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)unbind {
    [LCOrbitUpdateBinding unbindBundleID:self.bundleID];
    if (self.onChanged) self.onChanged();
    [self rebuild];
}

- (void)showMessage:(NSString *)title detail:(NSString *)detail {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:detail
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation LCOrbitAppCandidatesVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"候选仓库";
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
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

- (NSArray<NSDictionary *> *)items {
    NSDictionary *candidate = [LCOrbitUpdateBinding candidates][self.bundleID];
    if (![candidate isKindOfClass:NSDictionary.class]) return @[];
    id items = candidate[@"items"];
    return [items isKindOfClass:NSArray.class] ? items : @[];
}

- (void)rebuild {
    if (!self.isViewLoaded || !self.stack) return;
    self.view.backgroundColor = self.theme.background;
    for (UIView *view in [self.stack.arrangedSubviews copy]) [view removeFromSuperview];
    NSArray<NSDictionary *> *items = [self items];
    if (!items.count) {
        UIControl *empty = [LCOrbitSettingsViews rowWithTitle:@"没有待确认的候选"
                                                         value:nil symbol:nil badgeColor:nil
                                                    destructive:NO showChevron:NO theme:self.theme
                                                         target:nil action:NULL];
        UIView *card = [LCOrbitSettingsViews groupedCardWithRows:@[empty] indent:16 theme:self.theme];
        if (card) [self.stack addArrangedSubview:card];
        return;
    }
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSDictionary *item = items[i];
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *repo = [item[@"repo"] isKindOfClass:NSString.class] ? item[@"repo"] : @"";
        if (!repo.length) continue;
        id score = item[@"score"];
        NSString *subtitle = [score respondsToSelector:@selector(integerValue)]
            ? [NSString stringWithFormat:@"选择 · %ld", (long)[score integerValue]]
            : @"选择";
        UIControl *row = [LCOrbitSettingsViews rowWithTitle:repo
                                                      value:subtitle
                                                     symbol:nil badgeColor:nil destructive:NO
                                                showChevron:YES theme:self.theme
                                                     target:self
                                                     action:@selector(pickCandidate:)];
        row.tag = (NSInteger)i;
        [rows addObject:row];
    }
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:rows indent:16 theme:self.theme];
    if (card) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"待确认"
                                                                      card:card
                                                                     theme:self.theme]];
    }
    UIControl *ignoreAll = [LCOrbitSettingsViews rowWithTitle:@"全部忽略"
                                                        value:nil symbol:nil badgeColor:nil
                                                  destructive:YES showChevron:NO theme:self.theme
                                                       target:self action:@selector(ignoreAllCandidates)];
    UIView *ignoreCard = [LCOrbitSettingsViews groupedCardWithRows:@[ignoreAll] indent:16 theme:self.theme];
    if (ignoreCard) [self.stack addArrangedSubview:ignoreCard];
}

- (void)pickCandidate:(UIControl *)sender {
    NSArray<NSDictionary *> *items = [self items];
    NSInteger index = sender.tag;
    if (index < 0 || (NSUInteger)index >= items.count) return;
    NSString *repo = items[index][@"repo"];
    if (![repo isKindOfClass:NSString.class] || !repo.length) return;
    if (![LCOrbitUpdateBinding bindRepo:repo bundleID:self.bundleID]) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"绑定失败"
                                                                       message:repo
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    if (self.onChanged) self.onChanged();
    [self rebuild];
}

- (void)ignoreAllCandidates {
    [LCOrbitUpdateBinding setAppIgnored:YES bundleID:self.bundleID];
    if (self.onChanged) self.onChanged();
    [self rebuild];
}

@end

#pragma mark - 详情页

@interface LCOrbitAppDetailVC ()
@property(nonatomic,strong) NSDictionary *app;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,copy) NSString *version;
@property(nonatomic,copy) NSString *sizeText;
@property(nonatomic,assign) BOOL sizeRequested;
@end

@implementation LCOrbitAppDetailVC

- (instancetype)initWithApp:(NSDictionary *)guest theme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _app = [guest copy] ?: @{};
        _theme = theme;
        _bundleID = [AppDetailBundleID(_app) copy];
        _version = @"";
        _sizeText = @"计算中…";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = AppDetailString(self.app, @"title") ?: @"App";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;
    UIStackView *stack = nil;
    self.scroll = [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
    [self loadLocalInfo];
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

- (void)loadLocalInfo {
    NSString *folder = AppDetailString(self.app, @"folder");
    if (!folder.length) {
        self.sizeText = @"未知";
        return;
    }
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
        [folder stringByAppendingPathComponent:@"Info.plist"]];
    NSString *shortVersion = [info[@"CFBundleShortVersionString"] isKindOfClass:NSString.class]
        ? info[@"CFBundleShortVersionString"] : @"";
    NSString *build = [info[@"CFBundleVersion"] isKindOfClass:NSString.class]
        ? info[@"CFBundleVersion"] : @"";
    self.version = shortVersion.length ? shortVersion : build;
    if (self.sizeRequested) return;
    self.sizeRequested = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        unsigned long long total = 0;
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:folder];
        for (NSString *relative in enumerator) {
            NSDictionary *attrs = enumerator.fileAttributes;
            if ([attrs[NSFileType] isEqual:NSFileTypeRegular]) {
                total += [attrs[NSFileSize] unsignedLongLongValue];
            }
        }
        NSString *text = AppDetailFormatBytes(total);
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.sizeText = text;
            [weakSelf rebuild];
        });
    });
}

#pragma mark - 偏好读写

- (NSString *)appKey {
    return AppDetailKey(self.app);
}

- (BOOL)isFavorite {
    NSArray *pins = AppDetailPref(kFavoritePathsKey);
    if (![pins isKindOfClass:NSArray.class]) return NO;
    NSString *key = [self appKey];
    NSString *path = AppDetailString(self.app, @"path");
    return (key.length && [pins containsObject:key]) || (path.length && [pins containsObject:path]);
}

- (void)setFavorite:(BOOL)favorite {
    NSArray *existing = AppDetailPref(kFavoritePathsKey);
    NSMutableArray *pins = [existing isKindOfClass:NSArray.class] ? [existing mutableCopy]
                                                                 : [NSMutableArray array];
    NSString *key = [self appKey];
    NSString *path = AppDetailString(self.app, @"path");
    if (favorite) {
        if (pins.count >= 4 && ![self isFavorite]) {
            [self showMessage:@"常用应用已满" detail:@"最多固定 4 个应用，请先取消一个固定项。"];
            return;
        }
        if (key.length && ![pins containsObject:key]) [pins addObject:key];
    } else {
        if (key.length && [pins containsObject:key]) [pins removeObject:key];
        if (path.length && [pins containsObject:path]) [pins removeObject:path];
    }
    [[LCOrbitStorage preferences] setObject:[pins copy] forKey:kFavoritePathsKey];
    [[LCOrbitStorage preferences] synchronize];
    if (self.onAppChanged) self.onAppChanged();
}

- (BOOL)automaticPiP {
    return [LCOrbitMultitask automaticPiPEnabledForGuest:self.app];
}

- (void)setAutomaticPiP:(BOOL)enabled sender:(UISwitch *)sender {
    NSError *error = nil;
    if (![LCOrbitMultitask setAutomaticPiPEnabled:enabled forGuest:self.app error:&error]) {
        sender.on = [self automaticPiP];
        [self showMessage:@"设置未保存" detail:error.localizedDescription ?: @"无法设置此 App 的自动画中画。"];
        return;
    }
    if (self.onAppChanged) self.onAppChanged();
}

- (BOOL)ignoredApp {
    NSDictionary *candidate = [LCOrbitUpdateBinding candidates][self.bundleID];
    if (![candidate isKindOfClass:NSDictionary.class]) return NO;
    id flag = candidate[@"ignored"];
    return [flag isKindOfClass:NSNumber.class] && [flag boolValue];
}

- (NSString *)latestVersion {
    NSDictionary *updates = [LCOrbitUpdateEngine updates];
    NSDictionary *entry = self.bundleID.length ? updates[self.bundleID] : nil;
    if (![entry isKindOfClass:NSDictionary.class]) return @"";
    id latest = entry[@"latestVersion"];
    return [latest isKindOfClass:NSString.class] ? latest : @"";
}

- (NSString *)channelLabel {
    NSString *channel = [LCOrbitUpdateBinding channelForBundleID:self.bundleID];
    if ([channel isEqualToString:@"source"]) return @"仅源";
    if ([channel isEqualToString:@"github"]) return @"仅 GitHub";
    return @"自动";
}

- (NSString *)boundRepo {
    NSString *repo = [LCOrbitUpdateBinding bindings][self.bundleID];
    return ([repo isKindOfClass:NSString.class] && repo.length) ? repo : @"";
}

- (NSInteger)candidateCount {
    NSDictionary *candidate = [LCOrbitUpdateBinding candidates][self.bundleID];
    if (![candidate isKindOfClass:NSDictionary.class]) return 0;
    id items = candidate[@"items"];
    return [items isKindOfClass:NSArray.class] ? (NSInteger)[(NSArray *)items count] : 0;
}

#pragma mark - 页面

- (void)rebuild {
    if (!self.isViewLoaded || !self.stack) return;
    self.view.backgroundColor = self.theme.background;
    for (UIView *view in [self.stack.arrangedSubviews copy]) [view removeFromSuperview];
    NSString *title = AppDetailString(self.app, @"title");
    if (!title.length) title = @"App";
    self.title = title;

    UIControl *info = [LCOrbitSettingsViews rowWithTitle:title
                                                  value:self.version
                                                 symbol:nil
                                             badgeColor:nil
                                            destructive:NO
                                            showChevron:NO
                                                  theme:self.theme
                                                 target:nil
                                                 action:NULL];
    info.tag = kAppDetailFavoriteTag + 100;
    UIView *header = info;
    if (self.appIconView) {
        UIView *icon = self.appIconView;
        icon.userInteractionEnabled = NO;
        [icon removeFromSuperview];
        UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[icon, info]];
        line.alignment = UIStackViewAlignmentCenter;
        line.layoutMarginsRelativeArrangement = YES;
        line.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 14, 0, 0);
        info.backgroundColor = UIColor.clearColor;
        header = line;
    }
    UIControl *bundleRow = [LCOrbitSettingsViews rowWithTitle:@"Bundle ID"
                                                       value:self.bundleID
                                                      symbol:nil badgeColor:nil
                                                 destructive:NO showChevron:NO theme:self.theme
                                                      target:nil action:NULL];
    UIControl *sizeRow = [LCOrbitSettingsViews rowWithTitle:@"体积"
                                                     value:self.sizeText
                                                    symbol:nil badgeColor:nil
                                               destructive:NO showChevron:NO theme:self.theme
                                                    target:nil action:NULL];
    UIView *infoCard = [LCOrbitSettingsViews groupedCardWithRows:@[header, bundleRow, sizeRow]
                                                          indent:70
                                                           theme:self.theme];
    if (infoCard) [self.stack addArrangedSubview:infoCard];

    UIView *favRow = [LCOrbitSettingsViews switchRowWithTitle:@"收藏"
                                                        isOn:[self isFavorite]
                                                     enabled:YES
                                                         tag:kAppDetailFavoriteTag
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(favoriteChanged:)];
    UIView *pipRow = [LCOrbitSettingsViews switchRowWithTitle:@"离开 LC 自动画中画"
                                                        isOn:[self automaticPiP]
                                                     enabled:![self.app[@"builtin"] boolValue]
                                                         tag:kAppDetailPiPTag
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(piPChanged:)];
    UIView *compatRow = [self compatibilityRow];
    UIView *toggleCard = [LCOrbitSettingsViews groupedCardWithRows:@[favRow, pipRow, compatRow]
                                                            indent:16
                                                             theme:self.theme];
    if (toggleCard) [self.stack addArrangedSubview:toggleCard];

    if (LCOrbitModulesEnabled() && self.bundleID.length) [self appendUpdateRows];
    if (![self.app[@"builtin"] boolValue]) [self appendIndependentSettings];
}

- (void)appendUpdateRows {
    NSMutableArray<UIView *> *updateRows = [NSMutableArray array];
    NSString *repo = [self boundRepo];
    UIControl *repoRow = [LCOrbitSettingsViews rowWithTitle:@"GitHub 仓库"
                                                     value:(repo.length ? repo : @"未绑定")
                                                    symbol:nil badgeColor:nil
                                               destructive:NO showChevron:YES theme:self.theme
                                                    target:self action:@selector(openRepo)];
    repoRow.tag = kAppDetailRepoTag;
    [updateRows addObject:repoRow];
    UIControl *channelRow = [LCOrbitSettingsViews rowWithTitle:@"检测渠道"
                                                        value:[self channelLabel]
                                                       symbol:nil badgeColor:nil
                                                  destructive:NO showChevron:YES theme:self.theme
                                                       target:self action:@selector(openChannel)];
    channelRow.tag = kAppDetailChannelTag;
    [updateRows addObject:channelRow];
    NSInteger candidateCount = [self candidateCount];
    if (candidateCount > 0) {
        UIControl *candRow = [LCOrbitSettingsViews rowWithTitle:@"候选仓库"
                                                          value:[NSString stringWithFormat:@"待确认 %ld", (long)candidateCount]
                                                         symbol:nil badgeColor:nil
                                                    destructive:NO showChevron:YES theme:self.theme
                                                         target:self action:@selector(openCandidates)];
        candRow.tag = kAppDetailCandidatesTag;
        UILabel *candValue = (UILabel *)[candRow viewWithTag:LCOrbitSettingsValueLabelTag];
        candValue.textColor = self.theme.accent;
        [updateRows addObject:candRow];
    }
    NSString *latest = [self latestVersion];
    if (latest.length) {
        UIControl *latestRow = [LCOrbitSettingsViews rowWithTitle:@"最新版本"
                                                            value:latest
                                                           symbol:nil badgeColor:nil
                                                      destructive:NO showChevron:NO theme:self.theme
                                                           target:nil action:NULL];
        UILabel *latestValue = (UILabel *)[latestRow viewWithTag:LCOrbitSettingsValueLabelTag];
        latestValue.textColor = self.theme.accent;
        [updateRows addObject:latestRow];
    }
    UIView *ignoreRow = [LCOrbitSettingsViews switchRowWithTitle:@"忽略此 App"
                                                          isOn:[self ignoredApp]
                                                       enabled:YES
                                                           tag:kAppDetailIgnoreTag
                                                         theme:self.theme
                                                        target:self
                                                        action:@selector(ignoreChanged:)];
    [updateRows addObject:ignoreRow];
    NSString *ignoredVersion = [LCOrbitUpdateBinding ignoredVersionForBundleID:self.bundleID];
    if (latest.length || ignoredVersion.length) {
        if (ignoredVersion.length) {
            UIControl *ignoredRow = [LCOrbitSettingsViews rowWithTitle:@"已忽略版本"
                                                                value:ignoredVersion
                                                               symbol:nil badgeColor:nil
                                                          destructive:NO showChevron:NO theme:self.theme
                                                               target:self action:@selector(restoreIgnoredVersion)];
            [updateRows addObject:ignoredRow];
        } else {
            UIControl *ignoreVerRow = [LCOrbitSettingsViews rowWithTitle:@"忽略此版本"
                                                                  value:latest
                                                                 symbol:nil badgeColor:nil
                                                            destructive:NO showChevron:YES theme:self.theme
                                                                 target:self action:@selector(ignoreVersion)];
            ignoreVerRow.tag = kAppDetailIgnoreVerTag;
            [updateRows addObject:ignoreVerRow];
        }
    }
    BOOL needsRepo = !repo.length && [[LCOrbitUpdateBinding channelForBundleID:self.bundleID] isEqual:@"github"];
    UIControl *checkRow = [LCOrbitSettingsViews rowWithTitle:@"立即检测更新"
                                                      value:(needsRepo ? @"需先绑定仓库" : @"检测")
                                                     symbol:nil badgeColor:nil
                                                destructive:NO showChevron:YES theme:self.theme
                                                     target:self action:@selector(checkUpdate)];
    checkRow.tag = kAppDetailCheckNowTag;
    checkRow.enabled = !needsRepo;
    [updateRows addObject:checkRow];
    UIView *updateCard = [LCOrbitSettingsViews groupedCardWithRows:updateRows
                                                            indent:16
                                                             theme:self.theme];
    if (updateCard) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"更新"
                                                                      card:updateCard
                                                                     theme:self.theme]];
    }

}

- (void)restoreIgnoredVersion {
    [LCOrbitUpdateBinding setIgnoredVersion:nil bundleID:self.bundleID];
    [self rebuild];
}

- (void)appendIndependentSettings {
    NSString *guestID = self.bundleID;
    if (!guestID.length) return;
    BOOL override = AppDetailBool([@"LCFloatingMenu.override." stringByAppendingString:guestID], NO);
    id idleValue = AppDetailPref(kIdleAlphaKey);
    double idleAlpha = [idleValue isKindOfClass:NSNumber.class] ? [idleValue doubleValue] : 0.72;
    id alphaValue = AppDetailPref([@"LCFloatingMenu.appAlpha." stringByAppendingString:guestID]);
    double alpha = [alphaValue isKindOfClass:NSNumber.class] ? [alphaValue doubleValue] : idleAlpha;
    if (alpha < 0.20) alpha = 0.20;
    if (alpha > 1.0) alpha = 1.0;
    UIView *overrideRow = [LCOrbitSettingsViews switchRowWithTitle:@"启用独立设置"
                                                             isOn:override
                                                          enabled:YES
                                                              tag:kAppDetailOverrideTag
                                                            theme:self.theme
                                                           target:self
                                                           action:@selector(overrideChanged:)];
    UIView *alphaRow = [LCOrbitSettingsViews sliderRowWithTitle:@"微珠透明度"
                                                     valueText:[NSString stringWithFormat:@"%ld%%", lround(alpha * 100)]
                                                           min:0.20f max:1.0f value:(float)alpha
                                                           tag:kAppDetailSliderTag
                                                    continuous:YES
                                                         theme:self.theme
                                                        target:self
                                                  changeAction:@selector(alphaChanged:)
                                                 releaseAction:@selector(alphaReleased:)];
    UIView *doubleTapRow = [LCOrbitSettingsViews switchRowWithTitle:@"双击展开（游戏防误触）"
                                                              isOn:AppDetailBool([@"LCFloatingMenu.doubleTap." stringByAppendingString:guestID], NO)
                                                           enabled:YES
                                                               tag:kAppDetailDoubleTapTag
                                                             theme:self.theme
                                                            target:self
                                                            action:@selector(doubleTapChanged:)];
    BOOL confirmDefault = AppDetailBool(kConfirmKey, YES);
    UIView *confirmRow = [LCOrbitSettingsViews switchRowWithTitle:@"当前 App 切换前确认"
                                                            isOn:AppDetailBool([@"LCFloatingMenu.appEnabled." stringByAppendingString:guestID], confirmDefault)
                                                         enabled:YES
                                                             tag:kAppDetailAppEnabledTag
                                                           theme:self.theme
                                                          target:self
                                                          action:@selector(appEnabledChanged:)];
    UIView *prefsCard = [LCOrbitSettingsViews groupedCardWithRows:@[overrideRow, alphaRow, doubleTapRow, confirmRow]
                                                           indent:16
                                                            theme:self.theme];
    if (prefsCard) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"独立设置"
                                                                      card:prefsCard
                                                                     theme:self.theme]];
    }
}

- (UIView *)compatibilityRow {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintEqualToConstant:56].active = YES;
    row.tag = kAppDetailCompatibilityTag;

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"兼容性启动方式";
    title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    title.textColor = self.theme.text;
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    [title setContentCompressionResistancePriority:UILayoutPriorityDefaultLow
                                            forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:title];

    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"默认", @"UIKit", @"物理"]];
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    seg.selectedSegmentIndex = AppDetailCompatMode(self.app);
    seg.tintColor = self.theme.accent;
    seg.apportionsSegmentWidthsByContent = YES;
    [seg addTarget:self action:@selector(compatChanged:) forControlEvents:UIControlEventValueChanged];
    [seg setContentCompressionResistancePriority:UILayoutPriorityRequired
                                         forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:seg];

    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:seg.leadingAnchor constant:-10],
        [seg.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [seg.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    return row;
}

#pragma mark - 动作

- (void)favoriteChanged:(UISwitch *)sender {
    BOOL wasFavorite = [self isFavorite];
    [self setFavorite:sender.isOn];
    if (sender.isOn && !wasFavorite && ![self isFavorite]) sender.on = NO;
    [self rebuild];
}

- (void)piPChanged:(UISwitch *)sender {
    [self setAutomaticPiP:sender.isOn sender:sender];
}

- (void)compatChanged:(UISegmentedControl *)sender {
    NSString *bundle = AppDetailString(self.app, @"path");
    NSInteger selected = sender.selectedSegmentIndex;
    if (selected < 0 || selected > 2) selected = 0;
    if (bundle.length) [LCOrbitMultitask setTopInsetMode:selected forBundle:bundle];
    if (self.onAppChanged) self.onAppChanged();
}

- (void)openChannel {
    LCOrbitAppChannelVC *vc = [LCOrbitAppChannelVC new];
    vc.app = self.app;
    vc.bundleID = self.bundleID;
    vc.theme = self.theme;
    __weak typeof(self) weakSelf = self;
    vc.onChanged = ^{
        if (weakSelf.onAppChanged) weakSelf.onAppChanged();
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openRepo {
    LCOrbitAppRepoVC *vc = [LCOrbitAppRepoVC new];
    vc.app = self.app;
    vc.bundleID = self.bundleID;
    vc.theme = self.theme;
    __weak typeof(self) weakSelf = self;
    vc.onChanged = ^{
        if (weakSelf.onAppChanged) weakSelf.onAppChanged();
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openCandidates {
    LCOrbitAppCandidatesVC *vc = [LCOrbitAppCandidatesVC new];
    vc.app = self.app;
    vc.bundleID = self.bundleID;
    vc.theme = self.theme;
    __weak typeof(self) weakSelf = self;
    vc.onChanged = ^{
        if (weakSelf.onAppChanged) weakSelf.onAppChanged();
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)ignoreChanged:(UISwitch *)sender {
    [LCOrbitUpdateBinding setAppIgnored:sender.isOn bundleID:self.bundleID];
    if (self.onAppChanged) self.onAppChanged();
    [self rebuild];
}

- (void)ignoreVersion {
    NSString *latest = [self latestVersion];
    if (!latest.length) return;
    [LCOrbitUpdateBinding setIgnoredVersion:latest bundleID:self.bundleID];
    if (self.onAppChanged) self.onAppChanged();
    [self rebuild];
}

- (void)checkUpdate {
    if (self.presentedViewController) return;
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"立即检测更新"
                                                                      message:@"正在检测…"
                                                               preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [self presentViewController:progress animated:YES completion:^{
        [LCOrbitUpdateEngine checkBundleID:weakSelf.bundleID completion:^(NSDictionary *summary) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [progress dismissViewControllerAnimated:YES completion:^{
                    [weakSelf rebuild];
                    if (weakSelf.onAppChanged) weakSelf.onAppChanged();
                    NSString *version = summary[@"version"];
                    NSString *message;
                    if ([summary[@"skipped"] isEqual:@"busy"]) message = @"已有检测任务，请稍后重试。";
                    else if ([summary[@"skipped"] isEqual:@"ineligible"]) message = @"应用未找到、已隐藏、已锁定或存在重复标识，无法单独检测。";
                    else if (summary[@"skipped"] || summary[@"discarded"]) message = @"检测已暂停，请检查更新功能是否已开启。";
                    else if (version.length) message = [NSString stringWithFormat:@"可更新至 %@。%@", version,
                        [summary[@"partial"] boolValue] ? @"部分来源失败，结果可能来自缓存。" : @""];
                    else if ([summary[@"partial"] boolValue]) message = @"部分更新来源请求失败，暂时无法确认最新版本。";
                    else if ([weakSelf ignoredApp] || [LCOrbitUpdateBinding ignoredVersionForBundleID:weakSelf.bundleID].length)
                        message = @"未发现可用更新，请检查忽略设置。";
                    else if ([summary[@"matched"] boolValue]) message = @"在已匹配的来源中，当前版本已是最新。";
                    else message = @"未匹配到可用版本，请检查检测范围、更新源或 GitHub 仓库绑定。";
                    [weakSelf showMessage:@"检测更新" detail:message];
                }];
            });
        }];
    }];
}

- (void)overrideChanged:(UISwitch *)sender {
    NSString *guestID = self.bundleID;
    if (!guestID.length) return;
    [[LCOrbitStorage preferences] setBool:sender.isOn
                                   forKey:[@"LCFloatingMenu.override." stringByAppendingString:guestID]];
    [[LCOrbitStorage preferences] synchronize];
    [self rebuild];
}

- (void)alphaChanged:(UISlider *)sender {
    NSString *guestID = self.bundleID;
    if (!guestID.length) return;
    UILabel *value = (UILabel *)[sender.superview viewWithTag:LCOrbitSettingsSliderValueTag];
    value.text = [NSString stringWithFormat:@"%ld%%", lround(MIN(MAX(sender.value, 0.20f), 1.0f) * 100)];
    [[LCOrbitStorage preferences] setObject:@(sender.value)
                                     forKey:[@"LCFloatingMenu.appAlpha." stringByAppendingString:guestID]];
}

- (void)alphaReleased:(UISlider *)sender {
    [[LCOrbitStorage preferences] synchronize];
    [self rebuild];
}

- (void)doubleTapChanged:(UISwitch *)sender {
    NSString *guestID = self.bundleID;
    if (!guestID.length) return;
    [[LCOrbitStorage preferences] setBool:sender.isOn
                                   forKey:[@"LCFloatingMenu.doubleTap." stringByAppendingString:guestID]];
    [[LCOrbitStorage preferences] synchronize];
}

- (void)appEnabledChanged:(UISwitch *)sender {
    NSString *guestID = self.bundleID;
    if (!guestID.length) return;
    [[LCOrbitStorage preferences] setBool:sender.isOn
                                   forKey:[@"LCFloatingMenu.appEnabled." stringByAppendingString:guestID]];
    [[LCOrbitStorage preferences] synchronize];
}

- (void)showMessage:(NSString *)title detail:(NSString *)detail {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:detail
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
