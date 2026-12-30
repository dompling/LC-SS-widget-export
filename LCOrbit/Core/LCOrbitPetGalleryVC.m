#import "LCOrbitPetGalleryVC.h"
#import "LCOrbitPetStoreVC.h"
#import "LCOrbitPetRuntime.h"
#import "LCOrbitMigration.h"

@interface LCOrbitPetGalleryVC ()
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,copy) NSArray<LCOrbitInstalledPet *> *pets;
@property(nonatomic,strong) NSOperationQueue *previews;
@property(nonatomic,assign) BOOL editingPets;
@property(nonatomic,strong) NSMutableSet<NSString *> *selectedKeys;
@property(nonatomic,strong) UIBarButtonItem *editItem;
@property(nonatomic,strong) UIBarButtonItem *storeItem;
@property(nonatomic,strong) UIBarButtonItem *selectAllItem;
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
    self.selectedKeys = [NSMutableSet set];
    UIBarButtonItem *storeItem = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"paintpalette.fill"]
                style:UIBarButtonItemStylePlain target:self action:@selector(openStore)];
    storeItem.accessibilityLabel = @"主题商店";
    self.storeItem = storeItem;
    self.editItem = [[UIBarButtonItem alloc] initWithTitle:@"编辑" style:UIBarButtonItemStylePlain
                                                    target:self action:@selector(toggleEditMode)];
    self.selectAllItem = [[UIBarButtonItem alloc] initWithTitle:@"全选" style:UIBarButtonItemStylePlain
                                                          target:self action:@selector(toggleSelectAll)];
    self.navigationItem.rightBarButtonItems = @[self.editItem, self.storeItem];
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
        if (self.editingPets) {
            [self.selectedKeys removeAllObjects];
            [self toggleEditMode];
        }
        [self reloadPets];
        if (self.onPetActivated) self.onPetActivated();
        if (failed) [self showError:@"部分形象未能删除"];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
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
    if (self.editingPets) {
        LCOrbitInstalledPet *pet = self.pets[tile.tag];
        if ([self.selectedKeys containsObject:pet.selectionKey]) {
            [self.selectedKeys removeObject:pet.selectionKey];
        } else {
            [self.selectedKeys addObject:pet.selectionKey];
        }
        [self refreshEditingState];
        return;
    }
    if ([[LCOrbitPetRuntime sharedRuntime] selectInstalledPet:self.pets[tile.tag] enableBeadForm:YES]) {
        if (self.onPetActivated) self.onPetActivated();
    } else {
        [self showError:@"无法启用形象"];
    }
    [self reloadPets];
}


- (void)toggleEditMode {
    if (!self.pets.count) return;
    self.editingPets = !self.editingPets;
    [self.selectedKeys removeAllObjects];
    if (self.editingPets) {
        self.navigationItem.rightBarButtonItems = @[self.editItem, self.selectAllItem, self.storeItem];
        self.editItem.title = @"完成";
        self.selectAllItem.title = @"全选";
        self.selectAllItem.enabled = YES;
        self.navigationItem.title = @"选择形象";
    } else {
        self.navigationItem.rightBarButtonItems = @[self.editItem, self.storeItem];
        self.editItem.title = @"编辑";
        self.navigationItem.title = @"宠物形象";
    }
    [self rebuild];
}

- (void)toggleSelectAll {
    if (!self.editingPets) return;
    BOOL allSelected = self.selectedKeys.count == self.pets.count && self.pets.count > 0;
    [self.selectedKeys removeAllObjects];
    if (!allSelected) {
        for (LCOrbitInstalledPet *pet in self.pets) [self.selectedKeys addObject:pet.selectionKey];
    }
    [self refreshEditingState];
}

- (void)refreshEditingState {
    if (!self.editingPets) return;
    BOOL allSelected = self.pets.count > 0 && self.selectedKeys.count == self.pets.count;
    self.selectAllItem.title = allSelected ? @"取消全选" : @"全选";
    [self rebuild];
}

- (void)deleteSelected {
    if (!self.editingPets || !self.selectedKeys.count) return;
    NSMutableArray<LCOrbitInstalledPet *> *targets = [NSMutableArray array];
    for (LCOrbitInstalledPet *pet in self.pets) {
        if ([self.selectedKeys containsObject:pet.selectionKey]) [targets addObject:pet];
    }
    if (!targets.count) return;
    [self confirmRemoval:targets
                    title:[NSString stringWithFormat:@"删除选中的 %lu 个形象？", (unsigned long)targets.count]];
}

- (UIView *)tileForPet:(LCOrbitInstalledPet *)pet index:(NSUInteger)index {
    BOOL selected = [pet.selectionKey isEqual:LCOrbitPetRuntime.sharedRuntime.activePet.selectionKey];
    BOOL checked = self.editingPets && [self.selectedKeys containsObject:pet.selectionKey];
    UIControl *tile = [UIControl new];
    tile.tag = index;
    tile.backgroundColor = self.theme.surface;
    tile.layer.cornerRadius = 12;
    tile.layer.borderColor = self.theme.accent.CGColor;
    tile.layer.borderWidth = (self.editingPets ? checked : selected) ? 2 : 0;
    tile.isAccessibilityElement = YES;
    tile.accessibilityLabel = pet.name;
    tile.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [tile addTarget:self action:@selector(selectPet:) forControlEvents:UIControlEventTouchUpInside];
    if (!self.editingPets) {
        [tile addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(removePet:)]];
    }
    if (self.editingPets) {
        UIImageView *mark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:checked ? @"checkmark.circle.fill" : @"circle"]];
        mark.tintColor = checked ? self.theme.accent : self.theme.secondary;
        mark.translatesAutoresizingMaskIntoConstraints = NO;
        mark.userInteractionEnabled = NO;
        [tile addSubview:mark];
        [NSLayoutConstraint activateConstraints:@[
            [mark.topAnchor constraintEqualToAnchor:tile.topAnchor constant:6],
            [mark.trailingAnchor constraintEqualToAnchor:tile.trailingAnchor constant:-6],
            [mark.widthAnchor constraintEqualToConstant:22],
            [mark.heightAnchor constraintEqualToConstant:22]
        ]];
    }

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
    // 不分来源、不分组：已下载的形象在一张卡里一起排，和原型一致。
    UIStackView *grid = [UIStackView new];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 10;
    UIStackView *row = nil;
    NSUInteger index = 0;
    for (LCOrbitInstalledPet *pet in self.pets) {
        NSUInteger tileIndex = index++;
        if (!row || row.arrangedSubviews.count == 2) {
            row = [UIStackView new];
            row.distribution = UIStackViewDistributionFillEqually;
            row.spacing = 10;
            [grid addArrangedSubview:row];
        }
        [row addArrangedSubview:[self tileForPet:pet index:tileIndex]];
    }
    if (row.arrangedSubviews.count == 1) [row addArrangedSubview:[UIView new]];
    if (self.pets.count) {
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"已下载" card:grid theme:self.theme]];
    } else {
        // 没有已下载形象时给一行提示，右上角商店图标仍可进。
        UIControl *empty = [LCOrbitSettingsViews rowWithTitle:@"还没有已下载的形象" value:nil symbol:nil
                                                  badgeColor:nil destructive:NO showChevron:NO
                                                        theme:self.theme target:nil action:NULL];
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupedCardWithRows:@[empty] indent:16 theme:self.theme]];
    }
    if (self.editingPets) {
        NSUInteger count = self.selectedKeys.count;
        NSString *title = count ? [NSString stringWithFormat:@"删除选中（%lu）", (unsigned long)count] : @"未选择形象";
        UIControl *delete = [LCOrbitSettingsViews rowWithTitle:title
                                                         value:nil symbol:nil badgeColor:nil
                                                   destructive:count > 0 showChevron:NO theme:self.theme
                                                        target:count ? self : nil
                                                      action:count ? @selector(deleteSelected) : NULL];
        [self.stack addArrangedSubview:[LCOrbitSettingsViews groupedCardWithRows:@[delete] indent:16 theme:self.theme]];
    }
}

@end
