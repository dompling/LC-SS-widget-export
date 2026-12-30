#import "LCOrbitPetSettingsVC.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitMigration.h"
#import "LCOrbitPetGalleryVC.h"
#import "LCOrbitPetStoreVC.h"
#import "LCOrbitPetCatalog.h"
#import "LCOrbitPetRuntime.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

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

NSArray<NSString *> *LCOrbitPetStoreSources(void) {
    return @[@"Codex Pets", @"Clawd 官方"];
}

static NSString *const kPetBookmarkKey = @"LCFloatingMenu.petFolderBookmark";
// 旧版本会把用户选的文件夹再拼一层 LCOrbitPets 子目录存进 kPetStoragePathKey，
// 现在用户选的文件夹本身就是宠物目录，需要识别并回退掉这层历史后缀。
static NSString *const kLegacyPetSubdirectory = @"LCOrbitPets";
static NSURL *petFolderScope;

// 把旧版本存下来的 “…/Pets/LCOrbitPets” 折回用户真正选的 “…/Pets”。
// 只有当路径以 LCOrbitPets 结尾、子目录存在且为空（老逻辑建的壳）时才回退，
// 已经往里面装过主题的老用户保持原样，避免它们丢文件。
static NSString *LCOrbitResolvePetStoragePath(NSString *path) {
    if (!path.length || ![path.lastPathComponent isEqualToString:kLegacyPetSubdirectory]) return path;
    NSString *parent = path.stringByDeletingLastPathComponent;
    if (!parent.length) return path;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:path isDirectory:&isDir] || !isDir) return parent;
    NSArray<NSString *> *children = [fm contentsOfDirectoryAtPath:path error:NULL];
    if (!children.count) return parent;
    return path;
}

static NSString *LCOrbitReadPetStoragePath(void) {
    return LCOrbitResolvePetStoragePath(ReadPetString(kPetStoragePathKey));
}

void LCOrbitRestorePetStorageAccess(void) {
    if (petFolderScope || !LCOrbitModulesEnabled()) return;
    NSString *encoded = ReadPetString(kPetBookmarkKey);
    if (!encoded.length) return;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:encoded options:0];
    if (!data.length) return;
    BOOL stale = NO;
    NSURL *folder = [NSURL URLByResolvingBookmarkData:data options:NSURLBookmarkResolutionWithoutUI
        relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
    if (![folder startAccessingSecurityScopedResource]) return;
    petFolderScope = folder;
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    NSString *path = LCOrbitResolvePetStoragePath(folder.path);
    if (![path isEqual:ReadPetString(kPetStoragePathKey)]) [prefs setObject:path forKey:kPetStoragePathKey];
    if (stale) {
        NSData *fresh = [folder bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
            includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
        if (fresh) [prefs setObject:[fresh base64EncodedStringWithOptions:0] forKey:kPetBookmarkKey];
    }
    [prefs synchronize];
}

@interface LCOrbitPetSettingsVC () <UIDocumentPickerDelegate>
@property(nonatomic,strong) LCOrbitPetCatalog *catalog;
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
    if (!LCOrbitModulesEnabled()) return;
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    [prefs setObject:nil forKey:kPetCustomURLKey];
    [prefs setObject:@85 forKey:kPetSizeKey];
    [prefs setObject:@20 forKey:kPetDockedAlphaKey];
    [prefs setObject:@10 forKey:kPetHideDelayKey];
    [prefs setObject:@5 forKey:kPetPeekIntervalKey];
    [prefs synchronize];
    [[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:nil enableBeadForm:NO];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (!LCOrbitModulesEnabled()) return;
    LCOrbitRestorePetStorageAccess();
    self.catalog = [LCOrbitPetCatalog new];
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
    vc.onPetActivated = self.onPetSettingsChanged;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openStore {
    LCOrbitPetDownloadVC *vc = [[LCOrbitPetDownloadVC alloc] initWithTheme:self.theme];
    vc.onPetActivated = self.onPetSettingsChanged;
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
    UITextField *field = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:@"下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *address = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [weakSelf downloadAddress:address];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showError:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:message message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dealloc {
    [_catalog cancelActiveDownload];
}

- (void)cancelDownload {
    [self.catalog cancelActiveDownload];
}

- (void)downloadAddress:(NSString *)address {
    if (!LCOrbitModulesEnabled() || self.catalog.isDownloading) return;
    NSURL *url = [NSURL URLWithString:address];
    if (![url.scheme.lowercaseString isEqual:@"https"] || !url.host.length || url.user || url.password) {
        [self showError:@"请输入有效的 HTTPS 地址"];
        return;
    }
    self.stack.userInteractionEnabled = NO;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消下载"
        style:UIBarButtonItemStylePlain target:self action:@selector(cancelDownload)];
    __weak typeof(self) weakSelf = self;
    [self.catalog downloadAndInstallCustomURL:url progress:^(double fraction, int64_t received, int64_t expected) {
        if (expected > 0) weakSelf.title = [NSString stringWithFormat:@"下载中 %.0f%%", fraction * 100];
    } completion:^(LCOrbitInstalledPet *pet, BOOL cancelled, NSError *error) {
        LCOrbitPetSettingsVC *page = weakSelf;
        if (!page) return;
        page.stack.userInteractionEnabled = YES;
        page.navigationItem.rightBarButtonItem = nil;
        page.title = @"宠物";
        if (cancelled || !LCOrbitModulesEnabled()) return;
        if (!pet || ![[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:pet enableBeadForm:YES]) {
            [page showError:error.localizedDescription ?: @"无法启用形象"];
            return;
        }
        [[LCOrbitStorage preferences] setObject:address forKey:kPetCustomURLKey];
        [[LCOrbitStorage preferences] synchronize];
        [page rebuild];
        if (page.onPetSettingsChanged) page.onPetSettingsChanged();
    }];
}

- (void)saveFolder:(NSURL *)folder bookmark:(NSData *)bookmark {
    [petFolderScope stopAccessingSecurityScopedResource];
    petFolderScope = folder;
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    // 用户选的文件夹本身就是宠物目录，直接存它，不再拼 LCOrbitPets 子目录。
    [prefs setObject:(folder.path.length ? LCOrbitResolvePetStoragePath(folder.path) : nil) forKey:kPetStoragePathKey];
    [prefs setObject:[bookmark base64EncodedStringWithOptions:0] forKey:kPetBookmarkKey];
    [prefs synchronize];
    [[LCOrbitPetRuntime sharedRuntime] notifyParametersChanged];
    [self rebuild];
    if (self.onPetSettingsChanged) self.onPetSettingsChanged();
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!LCOrbitModulesEnabled()) return;
    NSURL *folder = urls.firstObject;
    BOOL scoped = [folder startAccessingSecurityScopedResource];
    NSData *bookmark = [folder bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
        includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
    NSFileManager *files = NSFileManager.defaultManager;
    if (!scoped || !bookmark ||
        ![[files attributesOfItemAtPath:folder.path error:nil].fileType isEqual:NSFileTypeDirectory] ||
        ![files isWritableFileAtPath:folder.path]) {
        if (scoped) [folder stopAccessingSecurityScopedResource];
        [self showError:@"无法访问下载文件夹"];
        return;
    }
    [self saveFolder:folder bookmark:bookmark];
}

- (void)openStorageOptions {
    [LCOrbitValuePickerSheet presentFrom:self title:@"存储位置"
        options:@[@"恢复默认存储", @"指定下载文件夹"]
        selectedIndex:LCOrbitReadPetStoragePath().length ? 1 : 0
        theme:self.theme onSelect:^(NSInteger index) {
            if (!LCOrbitModulesEnabled()) return;
            if (index == 0) {
                [self saveFolder:nil bookmark:nil];
                return;
            }
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
            picker.delegate = self;
            [self presentViewController:picker animated:YES completion:nil];
        }];
}

- (void)confirmResetPet {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复宠物默认设置？"
                                                                   message:nil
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
    [[LCOrbitPetRuntime sharedRuntime] notifyParametersChanged];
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

    NSString *storagePath = LCOrbitReadPetStoragePath();
    UIControl *storageRow = [LCOrbitSettingsViews rowWithTitle:@"存储位置"
                                                         value:(storagePath.length ? storagePath : @"默认")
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
