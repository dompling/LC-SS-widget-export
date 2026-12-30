#import "LCOrbitPetStoreVC.h"
#import "LCOrbitPetCatalog.h"
#import "LCOrbitPetRuntime.h"
#import "LCOrbitStorage.h"
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

static UIImage *DownscaledPreviewImage(NSData *data, CGFloat maxPx) {
    if (!data.length || data.length > 4 * 1024 * 1024) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSDictionary *opts = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(lround(maxPx)),
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceShouldCacheImmediately: @YES
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    if (!cg) cg = CGImageSourceCreateImageAtIndex(src, 0, NULL);
    CFRelease(src);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}

@interface LCOrbitPetStoreTileCell : UICollectionViewCell
@property(nonatomic,strong) UIView *thumbWrap;
@property(nonatomic,strong) UIImageView *imageView;
@property(nonatomic,strong) UILabel *nameLabel;
@property(nonatomic,strong) UILabel *metaLabel;
@property(nonatomic,strong) UIButton *badgeButton;
@property(nonatomic,copy,nullable) NSString *representedKey;
@end

@implementation LCOrbitPetStoreTileCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.contentView.layer.cornerRadius = 14;
        self.contentView.layer.cornerCurve = kCACornerCurveContinuous;
        self.contentView.layer.borderWidth = 0.5;
        self.contentView.clipsToBounds = YES;

        _thumbWrap = [UIView new];
        _thumbWrap.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_thumbWrap];

        _imageView = [UIImageView new];
        _imageView.translatesAutoresizingMaskIntoConstraints = NO;
        _imageView.contentMode = UIViewContentModeScaleAspectFit;
        [_thumbWrap addSubview:_imageView];

        _nameLabel = [UILabel new];
        _nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _nameLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_nameLabel];

        _metaLabel = [UILabel new];
        _metaLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _metaLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_metaLabel];

        _badgeButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _badgeButton.translatesAutoresizingMaskIntoConstraints = NO;
        _badgeButton.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        [_badgeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        _badgeButton.contentEdgeInsets = UIEdgeInsetsMake(5, 8, 5, 8);
        _badgeButton.layer.cornerRadius = 10;
        _badgeButton.layer.masksToBounds = YES;
        [self.contentView addSubview:_badgeButton];

        [NSLayoutConstraint activateConstraints:@[
            [_thumbWrap.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_thumbWrap.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_thumbWrap.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_thumbWrap.heightAnchor constraintEqualToAnchor:_thumbWrap.widthAnchor],
            [_imageView.leadingAnchor constraintEqualToAnchor:_thumbWrap.leadingAnchor constant:6],
            [_imageView.trailingAnchor constraintEqualToAnchor:_thumbWrap.trailingAnchor constant:-6],
            [_imageView.topAnchor constraintEqualToAnchor:_thumbWrap.topAnchor constant:6],
            [_imageView.bottomAnchor constraintEqualToAnchor:_thumbWrap.bottomAnchor constant:-6],
            [_nameLabel.topAnchor constraintEqualToAnchor:_thumbWrap.bottomAnchor constant:7],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:8],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [_metaLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:2],
            [_metaLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_metaLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_badgeButton.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:7],
            [_badgeButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-7]
        ]];
    }
    return self;
}
@end

@interface LCOrbitPetDownloadVC () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UISearchBarDelegate>
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) LCOrbitPetCatalog *catalog;
@property(nonatomic,strong) UISegmentedControl *sourceSegment;
@property(nonatomic,strong) UISearchBar *searchBar;
@property(nonatomic,strong) UILabel *statusLabel;
@property(nonatomic,strong) UIProgressView *progressView;
@property(nonatomic,strong) UICollectionView *collectionView;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) UILabel *emptyLabel;

@property(nonatomic,copy) NSArray<NSDictionary *> *codexEntries;
@property(nonatomic,copy) NSArray<NSDictionary *> *clawdEntries;
@property(nonatomic,assign) NSInteger codexPage;
@property(nonatomic,assign) NSInteger codexTotalPages;
@property(nonatomic,assign) BOOL loadingCatalog;
@property(nonatomic,copy,nullable) NSString *catalogErrorText;
@property(nonatomic,copy) NSString *codexQuery;
@property(nonatomic,copy) NSString *clawdQuery;
@property(nonatomic,strong) NSDictionary<NSString *, LCOrbitInstalledPet *> *installedByKey;

@property(nonatomic,strong) NSMutableDictionary<NSString *, UIImage *> *previewCache;
@property(nonatomic,strong) NSMutableArray<NSString *> *previewLRU;
@property(nonatomic,strong) NSMutableSet<NSString *> *previewInflight;
@end

@implementation LCOrbitPetDownloadVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _catalog = [LCOrbitPetCatalog new];
        _codexQuery = @"";
        _clawdQuery = @"";
        _previewCache = [NSMutableDictionary dictionary];
        _previewLRU = [NSMutableArray array];
        _previewInflight = [NSMutableSet set];
    }
    return self;
}

- (void)dealloc {
    [self.catalog cancelActiveDownload];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"主题商店";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = self.theme.background;

    // Reason: Strictly 2 sources only (Codex Pets / Clawd official) per migration spec.
    self.sourceSegment = [[UISegmentedControl alloc] initWithItems:@[@"Codex Pets", @"Clawd 官方"]];
    self.sourceSegment.translatesAutoresizingMaskIntoConstraints = NO;
    self.sourceSegment.selectedSegmentIndex = 0;
    [self.sourceSegment addTarget:self action:@selector(sourceChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.sourceSegment];

    self.searchBar = [UISearchBar new];
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"搜索";
    self.searchBar.delegate = self;
    [self.view addSubview:self.searchBar];

    self.statusLabel = [UILabel new];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.statusLabel.textColor = self.theme.secondary;
    [self.view addSubview:self.statusLabel];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.hidden = YES;
    self.progressView.tintColor = self.theme.accent;
    [self.view addSubview:self.progressView];

    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 10;
    layout.minimumLineSpacing = 12;
    layout.sectionInset = UIEdgeInsetsMake(8, 16, 24, 16);
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    self.collectionView.backgroundColor = UIColor.clearColor;
    self.collectionView.alwaysBounceVertical = YES;
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    [self.collectionView registerClass:LCOrbitPetStoreTileCell.class forCellWithReuseIdentifier:@"tile"];
    [self.view addSubview:self.collectionView];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    self.emptyLabel = [UILabel new];
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel.text = @"没找到匹配的形象";
    self.emptyLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    self.emptyLabel.textColor = self.theme.secondary;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.sourceSegment.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],
        [self.sourceSegment.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.sourceSegment.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.sourceSegment.heightAnchor constraintEqualToConstant:34],
        [self.searchBar.topAnchor constraintEqualToAnchor:self.sourceSegment.bottomAnchor constant:6],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor constant:2],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.progressView.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:4],
        [self.progressView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.progressView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.collectionView.topAnchor constraintEqualToAnchor:self.progressView.bottomAnchor constant:4],
        [self.collectionView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.collectionView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.collectionView.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.collectionView.centerYAnchor],
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.collectionView.centerXAnchor],
        [self.emptyLabel.topAnchor constraintEqualToAnchor:self.collectionView.topAnchor constant:40],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16]
    ]];

    [self _syncNavButtons];
    [self _reloadInstalledMap];
    [self _loadCatalogIfNeeded];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self _reloadInstalledMap];
    [self.collectionView reloadData];
    [self _refreshStatusText];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) {
        self.view.backgroundColor = theme.background;
        self.statusLabel.textColor = theme.secondary;
        self.progressView.tintColor = theme.accent;
        [self.collectionView reloadData];
    }
}

- (BOOL)_isCodexTab {
    return self.sourceSegment.selectedSegmentIndex == 0;
}

- (NSArray<NSDictionary *> *)_visibleEntries {
    if ([self _isCodexTab]) return self.codexEntries ?: @[];
    NSArray<NSDictionary *> *raw = self.clawdEntries ?: @[];
    if (!self.clawdQuery.length) return raw;
    NSMutableArray<NSDictionary *> *filtered = [NSMutableArray array];
    for (NSDictionary *it in raw) {
        for (NSString *k in @[@"name", @"id", @"version", @"license"]) {
            NSString *v = it[k];
            if ([v isKindOfClass:NSString.class] &&
                [v rangeOfString:self.clawdQuery options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound) {
                [filtered addObject:it];
                break;
            }
        }
    }
    return filtered;
}

- (void)_reloadInstalledMap {
    NSMutableDictionary<NSString *, LCOrbitInstalledPet *> *map = [NSMutableDictionary dictionary];
    for (LCOrbitInstalledPet *pet in [LCOrbitPetStore scanAllInstalledPets]) {
        map[pet.selectionKey] = pet;
    }
    self.installedByKey = map;
}

- (NSString *)_selectionKeyForEntry:(NSDictionary *)entry {
    NSString *prefix = [entry[@"codex"] boolValue] ? @"codex:" : @"clawd:";
    return [prefix stringByAppendingString:entry[@"id"] ?: @""];
}

- (void)_syncNavButtons {
    if (self.catalog.isDownloading) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
            initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(_cancelDownload)];
    } else {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
            initWithTitle:@"刷新" style:UIBarButtonItemStylePlain target:self action:@selector(_forceRefreshCatalog)];
    }
    self.searchBar.userInteractionEnabled = !self.catalog.isDownloading;
}

/* 搜索没有命中时展示空态文案；正在拉取 / 下载时不显示。 */
- (void)_updateEmptyLabel {
    BOOL query = [self _isCodexTab] ? self.codexQuery.length > 0 : self.clawdQuery.length > 0;
    BOOL empty = query && [self _visibleEntries].count == 0;
    self.emptyLabel.hidden = !(empty && !self.catalog.isDownloading);
}

- (void)_refreshStatusText {
    [self _updateEmptyLabel];
    if (self.catalog.isDownloading) return;
    NSArray<NSDictionary *> *items = [self _visibleEntries];
    if (self.loadingCatalog && !items.count) {
        self.statusLabel.text = @"正在拉取清单…";
        return;
    }
    if (self.catalogErrorText.length && !items.count) {
        self.statusLabel.text = self.catalogErrorText;
        return;
    }
    NSUInteger dlCount = 0;
    NSString *prefix = [self _isCodexTab] ? @"codex:" : @"clawd:";
    for (NSString *k in self.installedByKey) if ([k hasPrefix:prefix]) dlCount++;
    if ([self _isCodexTab]) {
        NSString *totalStr = self.codexQuery.length
            ? [NSString stringWithFormat:@"%lu 个结果", (unsigned long)items.count]
            : (self.codexTotalPages > 1 ? @"1,200+ 个" : [NSString stringWithFormat:@"%lu 个", (unsigned long)items.count]);
        self.statusLabel.text = [NSString stringWithFormat:@"共 %@ · 已下载 %lu 个", totalStr, (unsigned long)dlCount];
    } else {
        self.statusLabel.text = [NSString stringWithFormat:@"共 %lu 个 · 已下载 %lu 个",
                                 (unsigned long)items.count, (unsigned long)dlCount];
    }
}

- (void)_loadCatalogIfNeeded {
    if ([self _isCodexTab]) {
        if (!self.codexEntries) [self _loadNextCodexPageReset:YES];
        else { [self.collectionView reloadData]; [self _refreshStatusText]; }
    } else {
        if (!self.clawdEntries) [self _loadClawd];
        else { [self.collectionView reloadData]; [self _refreshStatusText]; }
    }
}

- (void)_forceRefreshCatalog {
    self.catalogErrorText = nil;
    if ([self _isCodexTab]) {
        self.codexQuery = [self.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        [self _loadNextCodexPageReset:YES];
    } else {
        self.clawdEntries = nil;
        [self.collectionView reloadData];
        [self _loadClawd];
    }
}

- (void)_loadNextCodexPageReset:(BOOL)reset {
    if (self.loadingCatalog || self.catalog.isDownloading) return;
    if (reset) {
        self.codexEntries = nil;
        self.codexPage = 0;
        self.codexTotalPages = 0;
        [self.collectionView reloadData];
    }
    NSInteger nextPage = self.codexPage + 1;
    self.loadingCatalog = YES;
    self.catalogErrorText = nil;
    if (!self.codexEntries.count) [self.spinner startAnimating];
    [self _refreshStatusText];
    __weak typeof(self) weakSelf = self;
    [self.catalog fetchCodexPage:nextPage query:self.codexQuery completion:^(NSArray<NSDictionary *> *entries, NSInteger page, NSInteger totalPages, NSError *error) {
        typeof(self) s = weakSelf;
        if (!s) return;
        s.loadingCatalog = NO;
        [s.spinner stopAnimating];
        if (entries) {
            NSMutableArray *merged = [s.codexEntries mutableCopy] ?: [NSMutableArray array];
            NSSet *existing = [NSSet setWithArray:[merged valueForKey:@"id"]];
            for (NSDictionary *e in entries) if (![existing containsObject:e[@"id"]]) [merged addObject:e];
            s.codexEntries = merged;
            s.codexPage = page;
            s.codexTotalPages = totalPages;
        } else {
            s.catalogErrorText = error.localizedDescription;
        }
        if ([s _isCodexTab]) {
            [s.collectionView reloadData];
            [s _refreshStatusText];
        }
    }];
}

- (void)_loadClawd {
    if (self.loadingCatalog || self.catalog.isDownloading) return;
    self.loadingCatalog = YES;
    self.catalogErrorText = nil;
    [self.spinner startAnimating];
    [self _refreshStatusText];
    __weak typeof(self) weakSelf = self;
    [self.catalog fetchClawdCatalogWithCompletion:^(NSArray<NSDictionary *> *entries, NSError *error) {
        typeof(self) s = weakSelf;
        if (!s) return;
        s.loadingCatalog = NO;
        [s.spinner stopAnimating];
        if (entries) s.clawdEntries = entries;
        else s.catalogErrorText = error.localizedDescription;
        if (![s _isCodexTab]) {
            [s.collectionView reloadData];
            [s _refreshStatusText];
        }
    }];
}

- (void)sourceChanged:(UISegmentedControl *)seg {
    [self.searchBar resignFirstResponder];
    self.loadingCatalog = NO;
    [self.spinner stopAnimating];
    self.catalogErrorText = nil;
    self.searchBar.text = [self _isCodexTab] ? self.codexQuery : self.clawdQuery;
    [self.collectionView setContentOffset:CGPointZero animated:NO];
    [self.collectionView reloadData];
    [self _updateEmptyLabel];
    [self _loadCatalogIfNeeded];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    if ([self _isCodexTab]) {
        self.codexQuery = [searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        [self _loadNextCodexPageReset:YES];
    }
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *trimmed = [searchText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    if ([self _isCodexTab]) {
        if (!trimmed.length && self.codexQuery.length) {
            self.codexQuery = @"";
            [self _loadNextCodexPageReset:YES];
            [self _updateEmptyLabel];
        }
    } else {
        self.clawdQuery = trimmed;
        [self.collectionView reloadData];
        [self _refreshStatusText];
    }
}

- (void)_cancelDownload {
    [self.catalog cancelActiveDownload];
    self.progressView.hidden = YES;
    [self _syncNavButtons];
    [self _refreshStatusText];
}

- (void)_activateOrDownloadEntry:(NSDictionary *)entry {
    if (self.catalog.isDownloading || !entry) return;
    NSString *selKey = [self _selectionKeyForEntry:entry];
    LCOrbitInstalledPet *installed = self.installedByKey[selKey];
    NSString *activeKey = [[LCOrbitStorage preferences] stringForKey:@"LCFloatingMenu.petSelectedId"];
    if (installed && [activeKey isEqualToString:selKey]) return;
    if (installed) {
        [[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:installed enableBeadForm:YES];
        [self _reloadInstalledMap];
        [self.collectionView reloadData];
        if (self.onPetActivated) self.onPetActivated();
        return;
    }

    self.progressView.hidden = NO;
    self.progressView.progress = 0;
    self.statusLabel.text = [NSString stringWithFormat:@"正在下载 %@ … 0%%", entry[@"name"] ?: @""];
    [self _syncNavButtons];
    __weak typeof(self) weakSelf = self;
    [self.catalog downloadAndInstallEntry:entry progress:^(double fraction, int64_t received, int64_t expected) {
        typeof(self) s = weakSelf;
        if (!s) return;
        s.progressView.progress = (float)fraction;
        s.statusLabel.text = [NSString stringWithFormat:@"正在下载 %@ … %d%%", entry[@"name"] ?: @"", (int)lround(fraction * 100)];
    } completion:^(LCOrbitInstalledPet *pet, BOOL cancelled, NSError *error) {
        typeof(self) s = weakSelf;
        if (!s) return;
        s.progressView.hidden = YES;
        [s _syncNavButtons];
        if (pet && !cancelled) {
            [[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:pet enableBeadForm:YES];
            [s _reloadInstalledMap];
            [s.collectionView reloadData];
            [s _refreshStatusText];
            if (s.onPetActivated) s.onPetActivated();
        } else {
            [s _refreshStatusText];
            if (!cancelled && error && !s.presentedViewController) {
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"下载失败"
                                                                            message:error.localizedDescription
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
                [s presentViewController:ac animated:YES completion:nil];
            }
        }
    }];
}

- (void)_badgeTapped:(UIButton *)sender {
    NSDictionary *entry = objc_getAssociatedObject(sender, "OrbitEntry");
    [self _activateOrDownloadEntry:entry];
}

- (void)_loadPreviewForEntry:(NSDictionary *)entry key:(NSString *)key {
    NSString *urlStr = entry[@"preview"];
    NSURL *url = ([urlStr isKindOfClass:NSString.class] && urlStr.length) ? [NSURL URLWithString:urlStr] : nil;
    if (!url || self.previewCache[key] || [self.previewInflight containsObject:key] || self.previewInflight.count >= 12) return;
    [self.previewInflight addObject:key];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *img = (!e && data) ? DownscaledPreviewImage(data, 320) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = weakSelf;
            if (!s) return;
            [s.previewInflight removeObject:key];
            if (!img) return;
            [s.previewLRU removeObject:key];
            [s.previewLRU addObject:key];
            while (s.previewLRU.count > 36) {
                NSString *old = s.previewLRU.firstObject;
                [s.previewLRU removeObjectAtIndex:0];
                [s.previewCache removeObjectForKey:old];
            }
            s.previewCache[key] = img;
            for (LCOrbitPetStoreTileCell *cell in s.collectionView.visibleCells) {
                if ([cell.representedKey isEqualToString:key]) {
                    cell.imageView.image = img;
                    cell.imageView.tintColor = nil;
                }
            }
        });
    }] resume];
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return [self _visibleEntries].count;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat avail = CGRectGetWidth(collectionView.bounds) - 32 - 20;
    CGFloat w = floor(MAX(88.0, avail / 3.0));
    return CGSizeMake(w, w + 48.0);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    LCOrbitPetStoreTileCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"tile" forIndexPath:indexPath];
    NSArray<NSDictionary *> *items = [self _visibleEntries];
    if (indexPath.item >= (NSInteger)items.count) return cell;
    NSDictionary *entry = items[(NSUInteger)indexPath.item];
    NSString *selKey = [self _selectionKeyForEntry:entry];
    cell.representedKey = selKey;
    cell.contentView.backgroundColor = self.theme.surface;
    cell.contentView.layer.borderColor = self.theme.border.CGColor;
    cell.thumbWrap.backgroundColor = self.theme.muted;
    cell.nameLabel.textColor = self.theme.text;
    cell.metaLabel.textColor = self.theme.secondary;
    cell.nameLabel.text = entry[@"name"] ?: entry[@"id"];

    if ([entry[@"codex"] boolValue]) {
        cell.metaLabel.text = entry[@"license"] ?: @"Codex Pets";
    } else {
        int64_t bytes = [entry[@"bytes"] longLongValue];
        NSString *sz = bytes > 0 ? [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile] : @"";
        cell.metaLabel.text = [NSString stringWithFormat:@"%@ · %@", entry[@"version"] ?: @"", sz];
    }

    NSString *activeKey = [[LCOrbitStorage preferences] stringForKey:@"LCFloatingMenu.petSelectedId"];
    BOOL isInstalled = (self.installedByKey[selKey] != nil);
    BOOL isUsing = isInstalled && [activeKey isEqualToString:selKey];
    if (isUsing) {
        [cell.badgeButton setTitle:@"使用中" forState:UIControlStateNormal];
        cell.badgeButton.backgroundColor = [UIColor colorWithRed:0.39 green:0.39 blue:0.40 alpha:1.0];
    } else if (isInstalled) {
        [cell.badgeButton setTitle:@"已下载" forState:UIControlStateNormal];
        cell.badgeButton.backgroundColor = self.theme.switchGreen;
    } else {
        [cell.badgeButton setTitle:@"下载" forState:UIControlStateNormal];
        cell.badgeButton.backgroundColor = self.theme.accent;
    }
    objc_setAssociatedObject(cell.badgeButton, "OrbitEntry", entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [cell.badgeButton removeTarget:nil action:NULL forControlEvents:UIControlEventTouchUpInside];
    [cell.badgeButton addTarget:self action:@selector(_badgeTapped:) forControlEvents:UIControlEventTouchUpInside];

    UIImage *cached = self.previewCache[selKey];
    if (cached) {
        cell.imageView.image = cached;
        cell.imageView.tintColor = nil;
    } else {
        cell.imageView.image = [UIImage systemImageNamed:@"pawprint.fill"];
        cell.imageView.tintColor = self.theme.secondary;
        [self _loadPreviewForEntry:entry key:selKey];
    }

    if ([self _isCodexTab] && indexPath.item + 6 >= (NSInteger)items.count &&
        self.codexPage < self.codexTotalPages && !self.catalogErrorText) {
        [self _loadNextCodexPageReset:NO];
    }
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.catalog.isDownloading) return;
    NSArray<NSDictionary *> *items = [self _visibleEntries];
    if (indexPath.item >= (NSInteger)items.count) return;
    [self _pushPreviewForEntry:items[(NSUInteger)indexPath.item]];
}

- (void)_pushPreviewForEntry:(NSDictionary *)entry {
    NSString *selKey = [self _selectionKeyForEntry:entry];
    NSString *activeKey = [[LCOrbitStorage preferences] stringForKey:@"LCFloatingMenu.petSelectedId"];
    BOOL isInstalled = (self.installedByKey[selKey] != nil);
    BOOL isUsing = isInstalled && [activeKey isEqualToString:selKey];

    UIViewController *pv = [UIViewController new];
    pv.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    pv.view.backgroundColor = self.theme.background;

    UIView *thumbBox = [UIView new];
    thumbBox.translatesAutoresizingMaskIntoConstraints = NO;
    thumbBox.backgroundColor = self.theme.muted;
    thumbBox.layer.cornerRadius = 16;
    [pv.view addSubview:thumbBox];

    UIImageView *iv = [UIImageView new];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.image = self.previewCache[selKey] ?: [UIImage systemImageNamed:@"pawprint.fill"];
    if (!self.previewCache[selKey]) iv.tintColor = self.theme.secondary;
    [thumbBox addSubview:iv];

    UILabel *nameLbl = [UILabel new];
    nameLbl.translatesAutoresizingMaskIntoConstraints = NO;
    nameLbl.text = entry[@"name"] ?: entry[@"id"];
    nameLbl.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    nameLbl.textColor = self.theme.text;
    nameLbl.textAlignment = NSTextAlignmentCenter;
    [pv.view addSubview:nameLbl];

    UILabel *infoLbl = [UILabel new];
    infoLbl.translatesAutoresizingMaskIntoConstraints = NO;
    infoLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    infoLbl.textColor = self.theme.secondary;
    infoLbl.textAlignment = NSTextAlignmentCenter;
    if ([entry[@"codex"] boolValue]) {
        infoLbl.text = [NSString stringWithFormat:@"%@ · Codex Pets", entry[@"license"] ?: @""];
    } else {
        NSString *sz = [NSByteCountFormatter stringFromByteCount:[entry[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
        infoLbl.text = [NSString stringWithFormat:@"%@ · %@ · Clawd 官方", entry[@"version"] ?: @"", sz];
    }
    [pv.view addSubview:infoLbl];

    UIButton *actBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    actBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [actBtn setTitle:(isUsing ? @"使用中" : (isInstalled ? @"启用" : @"下载")) forState:UIControlStateNormal];
    [actBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    actBtn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    actBtn.backgroundColor = isUsing ? [UIColor colorWithRed:0.39 green:0.39 blue:0.40 alpha:1.0]
        : (isInstalled ? self.theme.switchGreen : self.theme.accent);
    actBtn.layer.cornerRadius = 12;
    actBtn.enabled = !isUsing;
    __weak typeof(self) weakSelf = self;
    [actBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction *a) {
        [weakSelf.navigationController popViewControllerAnimated:YES];
        [weakSelf _activateOrDownloadEntry:entry];
    }] forControlEvents:UIControlEventTouchUpInside];
    [pv.view addSubview:actBtn];

    UILayoutGuide *safe = pv.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [thumbBox.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
        [thumbBox.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [thumbBox.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [thumbBox.heightAnchor constraintEqualToAnchor:thumbBox.widthAnchor],
        [iv.centerXAnchor constraintEqualToAnchor:thumbBox.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:thumbBox.centerYAnchor],
        [iv.widthAnchor constraintEqualToAnchor:thumbBox.widthAnchor multiplier:0.76],
        [iv.heightAnchor constraintEqualToAnchor:thumbBox.heightAnchor multiplier:0.76],
        [nameLbl.topAnchor constraintEqualToAnchor:thumbBox.bottomAnchor constant:16],
        [nameLbl.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [nameLbl.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [infoLbl.topAnchor constraintEqualToAnchor:nameLbl.bottomAnchor constant:5],
        [infoLbl.leadingAnchor constraintEqualToAnchor:nameLbl.leadingAnchor],
        [infoLbl.trailingAnchor constraintEqualToAnchor:nameLbl.trailingAnchor],
        [actBtn.topAnchor constraintEqualToAnchor:infoLbl.bottomAnchor constant:20],
        [actBtn.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [actBtn.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [actBtn.heightAnchor constraintEqualToConstant:50]
    ]];
    [self.navigationController pushViewController:pv animated:YES];
}

@end
