#import "LCOrbitPetGalleryVC.h"
#import "LCOrbitPetStoreVC.h"
#import "LCOrbitPetRuntime.h"
#import "LCOrbitMigration.h"

@interface LCOrbitPetGalleryVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy) NSArray<LCOrbitInstalledPet *> *pets;
@property(nonatomic,strong) NSOperationQueue *previews;
@end

@implementation LCOrbitPetGalleryVC

- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _theme = theme;
        _previews = [NSOperationQueue new];
        _previews.maxConcurrentOperationCount = 1;
    }
    return self;
}

- (void)dealloc {
    [_previews cancelAllOperations];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"宠物形象";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIStackView *stack = nil;
    [LCOrbitSettingsViews attachScrollStack:&stack toView:self.view];
    self.stack = stack;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadPets];
}

- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme {
    self.theme = theme;
    if (self.isViewLoaded) [self rebuild];
}

- (void)reloadPets {
    if (!LCOrbitModulesEnabled()) return;
    self.pets = [LCOrbitPetStore scanAllInstalledPets];
    [self rebuild];
}

- (void)openStore {
    LCOrbitPetDownloadVC *store = [[LCOrbitPetDownloadVC alloc] initWithTheme:self.theme];
    store.onPetActivated = self.onPetActivated;
    [self.navigationController pushViewController:store animated:YES];
}

- (void)showError:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)confirmRemoval:(NSArray<LCOrbitInstalledPet *> *)pets title:(NSString *)title {
    if (!pets.count || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        if (!LCOrbitModulesEnabled()) return;
        BOOL failed = NO;
        for (LCOrbitInstalledPet *pet in pets) {
            LCOrbitInstalledPet *current = [LCOrbitPetStore inspectFolderAtPath:pet.folderPath];
            if (![current.selectionKey isEqual:pet.selectionKey] ||
                ![LCOrbitPetStore deleteInstalledPet:current error:nil]) failed = YES;
        }
        [[LCOrbitPetRuntime sharedRuntime] notifyParametersChanged];
        [self reloadPets];
        if (self.onPetActivated) self.onPetActivated();
        if (failed) [self showError:@"部分形象未能删除"];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clearDownloads {
    [self confirmRemoval:self.pets title:@"清理全部已下载形象？"];
}

- (void)removePet:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    UIView *tile = gesture.view;
    if (tile.tag >= (NSInteger)self.pets.count) return;
    LCOrbitInstalledPet *pet = self.pets[tile.tag];
    [self confirmRemoval:@[pet] title:[NSString stringWithFormat:@"删除「%@」？", pet.name]];
}

- (void)selectPet:(UIControl *)tile {
    if (!LCOrbitModulesEnabled() || tile.tag >= (NSInteger)self.pets.count) return;
    if ([[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:self.pets[tile.tag] enableBeadForm:YES]) {
        if (self.onPetActivated) self.onPetActivated();
    } else {
        [self showError:@"无法启用形象"];
    }
    [self reloadPets];
}

- (UIView *)tileForPet:(LCOrbitInstalledPet *)pet index:(NSUInteger)index {
    BOOL selected = [pet.selectionKey isEqual:LCOrbitPetRuntime.sharedRuntime.activePet.selectionKey];
    UIControl *tile = [UIControl new];
    tile.tag = index;
    tile.backgroundColor = self.theme.surface;
    tile.layer.cornerRadius = 12;
    tile.layer.borderColor = self.theme.accent.CGColor;
    tile.layer.borderWidth = selected ? 2 : 0;
    tile.isAccessibilityElement = YES;
    tile.accessibilityLabel = pet.name;
    tile.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [tile addTarget:self action:@selector(selectPet:) forControlEvents:UIControlEventTouchUpInside];
    [tile addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(removePet:)]];

    UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"pawprint.fill"]];
    image.contentMode = UIViewContentModeScaleAspectFit;
    image.tintColor = self.theme.secondary;
    UILabel *name = [UILabel new];
    name.text = selected ? [@"✓ " stringByAppendingString:pet.name] : pet.name;
    name.textAlignment = NSTextAlignmentCenter;
    name.textColor = selected ? self.theme.accent : self.theme.text;
    name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[image, name]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 6;
    content.userInteractionEnabled = NO;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [tile addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:tile.leadingAnchor constant:8],
        [content.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:-8],
        [content.topAnchor constraintEqualToAnchor:tile.topAnchor constant:8],
        [content.bottomAnchor constraintEqualToAnchor:tile.bottomAnchor constant:-8],
        [image.heightAnchor constraintEqualToConstant:90]
    ]];
    __weak UIImageView *target = image;
    [self.previews addOperationWithBlock:^{
        CGImageRef frame = [LCOrbitPetRuntime copyPreviewImageForPet:pet maxPixels:256];
        if (!frame) return;
        UIImage *preview = [UIImage imageWithCGImage:frame];
        CGImageRelease(frame);
        dispatch_async(dispatch_get_main_queue(), ^{ target.image = preview; });
    }];
    return tile;
}

- (void)rebuild {
    [self.previews cancelAllOperations];
    self.view.backgroundColor = self.theme.background;
    for (UIView *row in self.stack.arrangedSubviews) [row removeFromSuperview];
    NSArray *titles = @[@"Codex Pets", @"Clawd 主题", @"自定义"];
    for (NSInteger kind = LCOrbitPetSourceCodex; kind <= LCOrbitPetSourceCustom; kind++) {
        UIStackView *grid = [UIStackView new];
        grid.axis = UILayoutConstraintAxisVertical;
        grid.spacing = 10;
        UIStackView *row = nil;
        NSUInteger index = 0;
        for (LCOrbitInstalledPet *pet in self.pets) {
            NSUInteger tileIndex = index++;
            if (pet.sourceKind != kind) continue;
            if (!row || row.arrangedSubviews.count == 2) {
                row = [UIStackView new];
                row.distribution = UIStackViewDistributionFillEqually;
                row.spacing = 10;
                [grid addArrangedSubview:row];
            }
            [row addArrangedSubview:[self tileForPet:pet index:tileIndex]];
        }
        if (!row) continue;
        if (row.arrangedSubviews.count == 1) [row addArrangedSubview:[UIView new]];
        NSString *title = [@"已下载 · " stringByAppendingString:titles[kind]];
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:title card:grid theme:self.theme]];
    }
    BOOL hasPets = self.pets.count > 0;
    UIControl *clear = [LCOrbitSettingsViews rowWithTitle:hasPets ? @"清理已下载" : @"暂无已下载形象"
        value:nil symbol:nil badgeColor:nil destructive:hasPets showChevron:NO theme:self.theme
        target:hasPets ? self : nil action:hasPets ? @selector(clearDownloads) : NULL];
    UIControl *store = [LCOrbitSettingsViews rowWithTitle:@"主题商店" value:nil symbol:@"paintpalette.fill"
        badgeColor:self.theme.accent destructive:NO showChevron:YES theme:self.theme target:self action:@selector(openStore)];
    [self.stack addArrangedSubview:[LCOrbitSettingsViews groupedCardWithRows:@[clear, store] indent:16 theme:self.theme]];
}

@end
