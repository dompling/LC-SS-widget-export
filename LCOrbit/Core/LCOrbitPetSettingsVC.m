#import "LCOrbitPetSettingsVC.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"

static NSString *const kPetSelectedIdKey    = @"LCFloatingMenu.petSelectedId";
static NSString *const kPetSelectedNameKey  = @"LCFloatingMenu.petSelectedName";
static NSString *const kPetCustomURLKey     = @"LCFloatingMenu.petCustomURL";
static NSString *const kPetSizeKey          = @"LCFloatingMenu.petSize";
static NSString *const kPetDockedAlphaKey   = @"LCFloatingMenu.petDockedAlpha";
static NSString *const kPetHideDelayKey     = @"LCFloatingMenu.petHideDelay";
static NSString *const kPetPeekIntervalKey  = @"LCFloatingMenu.petPeekInterval";
static NSString *const kPetStoragePathKey   = @"LCFloatingMenu.petStoragePath";

static NSInteger ReadPetInt(NSString *key, NSInteger fallback) {
    id obj = [[LCOrbitStorage preferences] objectForKey:key];
    return [obj respondsToSelector:@selector(integerValue)] ? [obj integerValue] : fallback;
}

static NSString *ReadPetString(NSString *key) {
    id obj = [[LCOrbitStorage preferences] objectForKey:key];
    return [obj isKindOfClass:NSString.class] ? obj : @"";
}

@interface LCOrbitPetGalleryVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@end

@implementation LCOrbitPetGalleryVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"宠物形象";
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

- (void)openStore {
    LCOrbitPetDownloadVC *store = [[LCOrbitPetDownloadVC alloc] initWithTheme:self.theme];
    [self.navigationController pushViewController:store animated:YES];
}

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }
    UIControl *emptyRow = [LCOrbitSettingsViews rowWithTitle:@"还没有已下载的形象"
                                                       value:nil
                                                      symbol:nil
                                                  badgeColor:nil
                                                 destructive:NO
                                                 showChevron:NO
                                                       theme:self.theme
                                                      target:nil
                                                      action:NULL];
    for (UIView *child in emptyRow.subviews) {
        if ([child isKindOfClass:UILabel.class]) {
            ((UILabel *)child).textColor = self.theme.secondary;
        }
    }
    UIView *downloadedCard = [LCOrbitSettingsViews groupedCardWithRows:@[emptyRow] indent:16 theme:self.theme];
    if (downloadedCard) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"已下载"
                                                                       card:downloadedCard
                                                                      theme:self.theme]];
    }

    UIControl *storeRow = [LCOrbitSettingsViews rowWithTitle:@"主题商店"
                                                       value:nil
                                                      symbol:@"paintpalette.fill"
                                                  badgeColor:[UIColor colorWithRed:1 green:45/255.0 blue:85/255.0 alpha:1]
                                                 destructive:NO
                                                 showChevron:YES
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(openStore)];
    UIView *storeCard = [LCOrbitSettingsViews groupedCardWithRows:@[storeRow] indent:58 theme:self.theme];
    if (storeCard) [self.stack addArrangedSubview:storeCard];
}

@end

@interface LCOrbitPetDownloadVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,assign) NSInteger sourceIndex;
@end

@implementation LCOrbitPetDownloadVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _sourceIndex = 0;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"主题商店";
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

- (void)sourceChanged:(UISegmentedControl *)control {
    self.sourceIndex = control.selectedSegmentIndex;
    [self rebuild];
}

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }
    // Reason: Only Codex Pets and Clawd official sources are allowed per spec.
    UISegmentedControl *sources = [[UISegmentedControl alloc] initWithItems:@[@"Codex Pets", @"Clawd 官方"]];
    sources.selectedSegmentIndex = self.sourceIndex;
    [sources addTarget:self action:@selector(sourceChanged:) forControlEvents:UIControlEventValueChanged];
    [sources.heightAnchor constraintEqualToConstant:34].active = YES;
    [self.stack addArrangedSubview:sources];

    NSString *sourceName = self.sourceIndex == 0 ? @"Codex Pets" : @"Clawd 官方";
    UIControl *placeholder = [LCOrbitSettingsViews rowWithTitle:[sourceName stringByAppendingString:@" 清单待接入"]
                                                          value:nil
                                                         symbol:nil
                                                     badgeColor:nil
                                                    destructive:NO
                                                    showChevron:NO
                                                          theme:self.theme
                                                         target:nil
                                                         action:NULL];
    for (UIView *child in placeholder.subviews) {
        if ([child isKindOfClass:UILabel.class]) {
            ((UILabel *)child).textColor = self.theme.secondary;
        }
    }
    UIView *card = [LCOrbitSettingsViews groupedCardWithRows:@[placeholder] indent:16 theme:self.theme];
    if (card) [self.stack addArrangedSubview:card];
}

@end

@interface LCOrbitPetSettingsVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@end

@implementation LCOrbitPetSettingsVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
    }
    return self;
}

+ (void)resetPetPreferencesOnly {
    // Reason: Reset only pet-layer keys; leave bead geometry and downloaded files untouched.
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    [prefs setObject:nil forKey:kPetSelectedIdKey];
    [prefs setObject:nil forKey:kPetSelectedNameKey];
    [prefs setObject:nil forKey:kPetCustomURLKey];
    [prefs setObject:@85 forKey:kPetSizeKey];
    [prefs setObject:@20 forKey:kPetDockedAlphaKey];
    [prefs setObject:@10 forKey:kPetHideDelayKey];
    [prefs setObject:@5 forKey:kPetPeekIntervalKey];
    [prefs setObject:nil forKey:kPetStoragePathKey];
    [prefs synchronize];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"宠物";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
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

- (void)openGallery {
    LCOrbitPetGalleryVC *vc = [[LCOrbitPetGalleryVC alloc] initWithTheme:self.theme];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openStore {
    LCOrbitPetDownloadVC *vc = [[LCOrbitPetDownloadVC alloc] initWithTheme:self.theme];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)editCustomURL {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义形象地址"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    NSString *existing = ReadPetString(kPetCustomURLKey);
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"https://example.com/pet.zip";
        field.text = existing;
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *trimmed = [alert.textFields.firstObject.text
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [[LCOrbitStorage preferences] setObject:(trimmed.length ? trimmed : nil) forKey:kPetCustomURLKey];
        [[LCOrbitStorage preferences] synchronize];
        [weakSelf rebuild];
        if (weakSelf.onPetSettingsChanged) weakSelf.onPetSettingsChanged();
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)openStorageOptions {
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:@"存储位置"
                                 options:@[@"默认存储", @"指定下载文件夹"]
                           selectedIndex:ReadPetString(kPetStoragePathKey).length ? 1 : 0
                                   theme:self.theme
                                onSelect:^(NSInteger index) {
        if (index == 0) {
            [[LCOrbitStorage preferences] setObject:nil forKey:kPetStoragePathKey];
            [[LCOrbitStorage preferences] synchronize];
            [self rebuild];
        }
    }];
}

- (void)confirmResetPet {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复宠物默认设置？"
                                                                   message:@"仅重置宠物参数与当前启用项，不删除已下载形象。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [LCOrbitPetSettingsVC resetPetPreferencesOnly];
        [weakSelf rebuild];
        if (weakSelf.onPetSettingsChanged) weakSelf.onPetSettingsChanged();
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)petSliderChanged:(UISlider *)slider {
    NSInteger val = lroundf(slider.value);
    UILabel *label = (UILabel *)[slider.superview viewWithTag:LCOrbitSettingsSliderValueTag];
    NSString *text = @"";
    switch (slider.tag) {
        case 301: text = LCOrbitFormatPetSize(val); break;
        case 302: text = LCOrbitFormatPetDockedAlpha(val); break;
        case 303: text = LCOrbitFormatPetHideDelay(val); break;
        case 304: text = LCOrbitFormatPetPeekInterval(val); break;
        default: return;
    }
    label.text = text;
    slider.accessibilityValue = text;
}

- (void)petSliderReleased:(UISlider *)slider {
    NSInteger raw = lroundf(slider.value);
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    switch (slider.tag) {
        case 301: {
            NSInteger v = LCOrbitClampPetSize(raw);
            slider.value = v;
            [prefs setInteger:v forKey:kPetSizeKey];
            break;
        }
        case 302: {
            NSInteger v = LCOrbitClampPetDockedAlpha(raw);
            slider.value = v;
            [prefs setInteger:v forKey:kPetDockedAlphaKey];
            break;
        }
        case 303: {
            NSInteger v = LCOrbitClampPetHideDelay(raw);
            slider.value = v;
            [prefs setInteger:v forKey:kPetHideDelayKey];
            break;
        }
        case 304: {
            NSInteger v = LCOrbitClampPetPeekInterval(raw);
            slider.value = v;
            [prefs setInteger:v forKey:kPetPeekIntervalKey];
            break;
        }
        default: return;
    }
    [prefs synchronize];
    [self petSliderChanged:slider];
    if (self.onPetSettingsChanged) self.onPetSettingsChanged();
}

- (void)rebuild {
    if (!self.stack) return;
    for (UIView *sub in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:sub];
        [sub removeFromSuperview];
    }

    NSString *petName = ReadPetString(kPetSelectedNameKey);
    NSString *customURL = ReadPetString(kPetCustomURLKey);
    UIControl *galleryRow = [LCOrbitSettingsViews rowWithTitle:@"宠物形象"
                                                         value:(petName.length ? petName : nil)
                                                        symbol:@"pawprint.fill"
                                                    badgeColor:[UIColor colorWithRed:1 green:149/255.0 blue:0 alpha:1]
                                                   destructive:NO
                                                   showChevron:YES
                                                         theme:self.theme
                                                        target:self
                                                        action:@selector(openGallery)];
    UIControl *storeRow = [LCOrbitSettingsViews rowWithTitle:@"主题商店"
                                                       value:nil
                                                      symbol:@"paintpalette.fill"
                                                  badgeColor:[UIColor colorWithRed:1 green:45/255.0 blue:85/255.0 alpha:1]
                                                 destructive:NO
                                                 showChevron:YES
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(openStore)];
    UIControl *urlRow = [LCOrbitSettingsViews rowWithTitle:@"自定义形象地址"
                                                     value:(customURL.length ? @"已配置" : nil)
                                                    symbol:@"link.circle.fill"
                                                badgeColor:[UIColor colorWithRed:0 green:122/255.0 blue:1 alpha:1]
                                               destructive:NO
                                               showChevron:YES
                                                     theme:self.theme
                                                    target:self
                                                    action:@selector(editCustomURL)];
    UIView *topCard = [LCOrbitSettingsViews groupedCardWithRows:@[galleryRow, storeRow, urlRow]
                                                         indent:58
                                                          theme:self.theme];
    if (topCard) [self.stack addArrangedSubview:topCard];

    NSInteger sizeVal = LCOrbitClampPetSize(ReadPetInt(kPetSizeKey, 85));
    NSInteger alphaVal = LCOrbitClampPetDockedAlpha(ReadPetInt(kPetDockedAlphaKey, 20));
    NSInteger hideVal = LCOrbitClampPetHideDelay(ReadPetInt(kPetHideDelayKey, 10));
    NSInteger peekVal = LCOrbitClampPetPeekInterval(ReadPetInt(kPetPeekIntervalKey, 5));

    UIView *s1 = [LCOrbitSettingsViews sliderRowWithTitle:@"宠物大小"
                                                valueText:LCOrbitFormatPetSize(sizeVal)
                                                      min:24 max:120 value:sizeVal tag:301
                                               continuous:YES theme:self.theme target:self
                                             changeAction:@selector(petSliderChanged:)
                                            releaseAction:@selector(petSliderReleased:)];
    UIView *s2 = [LCOrbitSettingsViews sliderRowWithTitle:@"靠边后透明度"
                                                valueText:LCOrbitFormatPetDockedAlpha(alphaVal)
                                                      min:10 max:90 value:alphaVal tag:302
                                               continuous:YES theme:self.theme target:self
                                             changeAction:@selector(petSliderChanged:)
                                            releaseAction:@selector(petSliderReleased:)];
    UIView *s3 = [LCOrbitSettingsViews sliderRowWithTitle:@"靠边隐藏延迟"
                                                valueText:LCOrbitFormatPetHideDelay(hideVal)
                                                      min:0 max:60 value:hideVal tag:303
                                               continuous:YES theme:self.theme target:self
                                             changeAction:@selector(petSliderChanged:)
                                            releaseAction:@selector(petSliderReleased:)];
    UIView *s4 = [LCOrbitSettingsViews sliderRowWithTitle:@"探头间隔"
                                                valueText:LCOrbitFormatPetPeekInterval(peekVal)
                                                      min:0 max:30 value:peekVal tag:304
                                               continuous:YES theme:self.theme target:self
                                             changeAction:@selector(petSliderChanged:)
                                            releaseAction:@selector(petSliderReleased:)];
    UIView *sliderCard = [LCOrbitSettingsViews groupedCardWithRows:@[s1, s2, s3, s4]
                                                            indent:16
                                                             theme:self.theme];
    if (sliderCard) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"外观"
                                                                       card:sliderCard
                                                                      theme:self.theme]];
    }

    NSString *storagePath = ReadPetString(kPetStoragePathKey);
    UIControl *storageRow = [LCOrbitSettingsViews rowWithTitle:@"存储位置"
                                                         value:(storagePath.length ? storagePath.lastPathComponent : @"默认")
                                                        symbol:@"icloud.and.arrow.up.fill"
                                                    badgeColor:[UIColor colorWithRed:90/255.0 green:200/255.0 blue:250/255.0 alpha:1]
                                                   destructive:NO
                                                   showChevron:YES
                                                         theme:self.theme
                                                        target:self
                                                        action:@selector(openStorageOptions)];
    UIControl *resetRow = [LCOrbitSettingsViews rowWithTitle:@"恢复默认设置"
                                                       value:nil
                                                      symbol:nil
                                                  badgeColor:nil
                                                 destructive:YES
                                                 showChevron:YES
                                                       theme:self.theme
                                                      target:self
                                                      action:@selector(confirmResetPet)];
    UIView *bottomCard = [LCOrbitSettingsViews groupedCardWithRows:@[storageRow, resetRow]
                                                            indent:16
                                                             theme:self.theme];
    if (bottomCard) [self.stack addArrangedSubview:bottomCard];
}

@end
