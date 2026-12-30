#import "LCOrbitSettingsViews.h"

@interface LCOrbitValuePickerSheet ()
@property(nonatomic,copy) NSString *pickerTitle;
@property(nonatomic,copy) NSArray<NSString *> *options;
@property(nonatomic,assign) NSInteger selectedIndex;
@property(nonatomic,strong) LCOrbitSettingsTheme *theme;
@property(nonatomic,copy) void (^onSelect)(NSInteger index);
@end

@implementation LCOrbitValuePickerSheet

+ (void)presentFrom:(UIViewController *)presenter
              title:(NSString *)title
            options:(NSArray<NSString *> *)options
      selectedIndex:(NSInteger)selectedIndex
              theme:(LCOrbitSettingsTheme *)theme
           onSelect:(void (^)(NSInteger index))onSelect {
    if (!presenter || presenter.presentedViewController || !options.count) return;
    LCOrbitValuePickerSheet *sheet = [LCOrbitValuePickerSheet new];
    sheet.pickerTitle = title;
    sheet.options = options;
    sheet.selectedIndex = selectedIndex;
    sheet.theme = theme;
    sheet.onSelect = onSelect;
    sheet.modalPresentationStyle = UIModalPresentationOverFullScreen;
    sheet.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [presenter presentViewController:sheet animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];

    UIControl *mask = [UIControl new];
    mask.translatesAutoresizingMaskIntoConstraints = NO;
    mask.accessibilityLabel = @"关闭选择面板";
    [mask addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:mask];

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = self.theme.surface;
    card.layer.cornerRadius = 14;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [self.view addSubview:card];

    UILabel *header = [UILabel new];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.text = self.pickerTitle;
    header.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    header.textColor = self.theme.secondary;
    header.textAlignment = NSTextAlignmentCenter;
    [card addSubview:header];

    UIStackView *list = [UIStackView new];
    list.translatesAutoresizingMaskIntoConstraints = NO;
    list.axis = UILayoutConstraintAxisVertical;
    list.spacing = 2;
    [card addSubview:list];

    for (NSUInteger i = 0; i < self.options.count; i++) {
        BOOL chosen = ((NSInteger)i == self.selectedIndex);
        LCOrbitSettingsRowControl *opt = [LCOrbitSettingsRowControl new];
        opt.translatesAutoresizingMaskIntoConstraints = NO;
        opt.darkHighlight = self.theme.dark;
        opt.layer.cornerRadius = 10;
        opt.tag = (NSInteger)i;
        [opt.heightAnchor constraintEqualToConstant:50].active = YES;

        UILabel *title = [UILabel new];
        title.translatesAutoresizingMaskIntoConstraints = NO;
        title.userInteractionEnabled = NO;
        title.text = self.options[i];
        title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightRegular];
        title.textColor = self.theme.text;
        [opt addSubview:title];

        [NSLayoutConstraint activateConstraints:@[
            [title.leadingAnchor constraintEqualToAnchor:opt.leadingAnchor constant:14],
            [title.centerYAnchor constraintEqualToAnchor:opt.centerYAnchor],
            [title.trailingAnchor constraintLessThanOrEqualToAnchor:opt.trailingAnchor constant:-40]
        ]];

        if (chosen) {
            UILabel *mark = [UILabel new];
            mark.translatesAutoresizingMaskIntoConstraints = NO;
            mark.userInteractionEnabled = NO;
            mark.text = @"✓";
            mark.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
            mark.textColor = self.theme.accent;
            [opt addSubview:mark];
            [NSLayoutConstraint activateConstraints:@[
                [mark.trailingAnchor constraintEqualToAnchor:opt.trailingAnchor constant:-14],
                [mark.centerYAnchor constraintEqualToAnchor:opt.centerYAnchor]
            ]];
        }

        opt.accessibilityLabel = self.options[i];
        opt.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
        [opt addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [list addArrangedSubview:opt];
    }

    LCOrbitSettingsRowControl *cancelBtn = [LCOrbitSettingsRowControl new];
    cancelBtn.translatesAutoresizingMaskIntoConstraints = NO;
    cancelBtn.darkHighlight = self.theme.dark;
    cancelBtn.backgroundColor = self.theme.muted;
    cancelBtn.idleBackgroundColor = self.theme.muted;
    cancelBtn.layer.cornerRadius = 10;
    [cancelBtn.heightAnchor constraintEqualToConstant:48].active = YES;
    [cancelBtn addTarget:self action:@selector(dismissSheet) forControlEvents:UIControlEventTouchUpInside];

    UILabel *cancelLabel = [UILabel new];
    cancelLabel.translatesAutoresizingMaskIntoConstraints = NO;
    cancelLabel.userInteractionEnabled = NO;
    cancelLabel.text = @"取消";
    cancelLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    cancelLabel.textColor = self.theme.text;
    cancelLabel.textAlignment = NSTextAlignmentCenter;
    [cancelBtn addSubview:cancelLabel];
    [card addSubview:cancelBtn];

    [NSLayoutConstraint activateConstraints:@[
        [mask.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [mask.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [mask.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [mask.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [card.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [header.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [header.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [header.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [list.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:10],
        [list.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:8],
        [list.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-8],
        [cancelBtn.topAnchor constraintEqualToAnchor:list.bottomAnchor constant:8],
        [cancelBtn.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [cancelBtn.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [cancelBtn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [cancelLabel.centerXAnchor constraintEqualToAnchor:cancelBtn.centerXAnchor],
        [cancelLabel.centerYAnchor constraintEqualToAnchor:cancelBtn.centerYAnchor]
    ]];
}

- (void)optionTapped:(UIControl *)sender {
    NSInteger index = sender.tag;
    void (^callback)(NSInteger) = self.onSelect;
    [self dismissViewControllerAnimated:YES completion:^{
        if (callback) callback(index);
    }];
}

- (void)dismissSheet {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
