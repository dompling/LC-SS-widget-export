#import "LCOrbitSettingsViews.h"

@implementation LCOrbitSettingsTheme
@end

@implementation LCOrbitSettingsRowControl
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (!self.userInteractionEnabled || !self.enabled) return;
    if (highlighted) {
        self.backgroundColor = self.darkHighlight
            ? [UIColor colorWithWhite:1.0 alpha:0.12]
            : [UIColor colorWithWhite:0.0 alpha:0.08];
    } else {
        self.backgroundColor = self.idleBackgroundColor ?: UIColor.clearColor;
    }
}
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1.0 : 0.45;
}
@end

@implementation LCOrbitSettingsViews

+ (UIScrollView *)attachScrollStack:(UIStackView * _Nullable * _Nonnull)outStack
                             toView:(UIView *)hostView {
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.backgroundColor = UIColor.clearColor;
    scroll.alwaysBounceVertical = YES;
    scroll.showsVerticalScrollIndicator = YES;
    [hostView addSubview:scroll];

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 20;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:hostView.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:hostView.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:hostView.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:hostView.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-36],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    if (outStack) *outStack = stack;
    return scroll;
}

+ (UIView *)groupWithTitle:(nullable NSString *)title
                      card:(UIView *)card
                     theme:(LCOrbitSettingsTheme *)theme {
    if (!title.length) return card;
    UIView *headerWrap = [UIView new];
    headerWrap.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *heading = [UILabel new];
    heading.translatesAutoresizingMaskIntoConstraints = NO;
    heading.text = title;
    heading.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    heading.textColor = theme.secondary;
    heading.numberOfLines = 1;
    [headerWrap addSubview:heading];
    [NSLayoutConstraint activateConstraints:@[
        [heading.leadingAnchor constraintEqualToAnchor:headerWrap.leadingAnchor constant:12],
        [heading.trailingAnchor constraintEqualToAnchor:headerWrap.trailingAnchor constant:-12],
        [heading.topAnchor constraintEqualToAnchor:headerWrap.topAnchor],
        [heading.bottomAnchor constraintEqualToAnchor:headerWrap.bottomAnchor]
    ]];
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[headerWrap, card]];
    group.axis = UILayoutConstraintAxisVertical;
    group.alignment = UIStackViewAlignmentFill;
    group.spacing = 7;
    return group;
}

+ (nullable UIView *)groupedCardWithRows:(NSArray<UIView *> *)rows
                                  indent:(CGFloat)indent
                                   theme:(LCOrbitSettingsTheme *)theme {
    if (!rows.count) return nil;
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = theme.surface;
    card.layer.cornerRadius = 12;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.masksToBounds = YES;
    card.clipsToBounds = YES;

    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor]
    ]];

    UIColor *sepColor = theme.dark
        ? [UIColor colorWithWhite:1.0 alpha:0.12]
        : [UIColor colorWithWhite:0.0 alpha:0.09];
    CGFloat hairline = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);

    for (NSUInteger i = 0; i < rows.count; i++) {
        UIView *row = rows[i];
        if ([row isKindOfClass:LCOrbitSettingsRowControl.class]) {
            ((LCOrbitSettingsRowControl *)row).idleBackgroundColor = UIColor.clearColor;
        }
        row.backgroundColor = UIColor.clearColor;
        row.layer.cornerRadius = 0;
        [stack addArrangedSubview:row];

        if (i + 1 < rows.count) {
            UIView *sepWrap = [UIView new];
            sepWrap.translatesAutoresizingMaskIntoConstraints = NO;
            sepWrap.backgroundColor = UIColor.clearColor;
            [sepWrap.heightAnchor constraintEqualToConstant:hairline].active = YES;

            UIView *sepLine = [UIView new];
            sepLine.translatesAutoresizingMaskIntoConstraints = NO;
            sepLine.backgroundColor = sepColor;
            [sepWrap addSubview:sepLine];
            [NSLayoutConstraint activateConstraints:@[
                [sepLine.topAnchor constraintEqualToAnchor:sepWrap.topAnchor],
                [sepLine.bottomAnchor constraintEqualToAnchor:sepWrap.bottomAnchor],
                [sepLine.leadingAnchor constraintEqualToAnchor:sepWrap.leadingAnchor constant:indent],
                [sepLine.trailingAnchor constraintEqualToAnchor:sepWrap.trailingAnchor]
            ]];
            [stack addArrangedSubview:sepWrap];
        }
    }
    return card;
}

+ (UIControl *)rowWithTitle:(NSString *)title
                      value:(nullable NSString *)value
                     symbol:(nullable NSString *)symbol
                 badgeColor:(nullable UIColor *)badgeColor
                destructive:(BOOL)destructive
                showChevron:(BOOL)showChevron
                      theme:(LCOrbitSettingsTheme *)theme
                     target:(nullable id)target
                     action:(nullable SEL)action {
    LCOrbitSettingsRowControl *row = [LCOrbitSettingsRowControl new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.darkHighlight = theme.dark;
    row.backgroundColor = theme.surface;
    row.idleBackgroundColor = theme.surface;
    row.layer.cornerRadius = 12;
    [row.heightAnchor constraintEqualToConstant:56].active = YES;

    UIView *badge = nil;
    if (symbol.length) {
        badge = [UIView new];
        badge.translatesAutoresizingMaskIntoConstraints = NO;
        badge.userInteractionEnabled = NO;
        badge.layer.cornerRadius = 7;
        badge.layer.cornerCurve = kCACornerCurveContinuous;
        badge.layer.masksToBounds = YES;
        badge.backgroundColor = badgeColor ?: [UIColor colorWithRed:0 green:122/255.0 blue:1 alpha:1];
        [row addSubview:badge];

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration
            configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
        UIImage *img = [UIImage systemImageNamed:symbol withConfiguration:cfg]
            ?: [UIImage systemImageNamed:symbol];
        UIImageView *icon = [[UIImageView alloc]
            initWithImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        icon.tintColor = UIColor.whiteColor;
        icon.contentMode = UIViewContentModeScaleAspectFit;
        [badge addSubview:icon];

        [NSLayoutConstraint activateConstraints:@[
            [badge.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
            [badge.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [badge.widthAnchor constraintEqualToConstant:30],
            [badge.heightAnchor constraintEqualToConstant:30],
            [icon.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
            [icon.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:18],
            [icon.heightAnchor constraintEqualToConstant:18]
        ]];
    }

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.userInteractionEnabled = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    titleLabel.textColor = destructive ? UIColor.systemRedColor : theme.text;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh
                                                forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:titleLabel];

    UILabel *valueLabel = [UILabel new];
    valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
    valueLabel.userInteractionEnabled = NO;
    valueLabel.tag = LCOrbitSettingsValueLabelTag;
    valueLabel.text = value ?: @"";
    valueLabel.hidden = (value.length == 0);
    valueLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    valueLabel.textColor = theme.secondary;
    valueLabel.textAlignment = NSTextAlignmentRight;
    valueLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [valueLabel setContentHuggingPriority:UILayoutPriorityRequired
                                  forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:valueLabel];

    NSLayoutXAxisAnchor *leftAnchor = badge ? badge.trailingAnchor : row.leadingAnchor;
    CGFloat leftOffset = badge ? 14 : 16;

    if (showChevron) {
        UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration
            configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        UIImageView *chevron = [[UIImageView alloc]
            initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg]];
        chevron.translatesAutoresizingMaskIntoConstraints = NO;
        chevron.userInteractionEnabled = NO;
        chevron.tintColor = [theme.secondary colorWithAlphaComponent:0.7];
        [row addSubview:chevron];

        [NSLayoutConstraint activateConstraints:@[
            [titleLabel.leadingAnchor constraintEqualToAnchor:leftAnchor constant:leftOffset],
            [titleLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
            [chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [chevron.widthAnchor constraintEqualToConstant:9],
            [chevron.heightAnchor constraintEqualToConstant:14],
            [valueLabel.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-8],
            [valueLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [valueLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:titleLabel.trailingAnchor constant:10],
            [valueLabel.widthAnchor constraintLessThanOrEqualToAnchor:row.widthAnchor multiplier:0.52]
        ]];
    } else {
        [NSLayoutConstraint activateConstraints:@[
            [titleLabel.leadingAnchor constraintEqualToAnchor:leftAnchor constant:leftOffset],
            [titleLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [valueLabel.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
            [valueLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [valueLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:titleLabel.trailingAnchor constant:10],
            [valueLabel.widthAnchor constraintLessThanOrEqualToAnchor:row.widthAnchor multiplier:0.55]
        ]];
    }

    if (action && target) {
        [row addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
        row.accessibilityTraits = UIAccessibilityTraitButton;
    } else {
        row.userInteractionEnabled = NO;
        row.accessibilityTraits = UIAccessibilityTraitStaticText;
    }
    row.accessibilityLabel = value.length
        ? [NSString stringWithFormat:@"%@，%@", title, value]
        : title;
    return row;
}

+ (UIView *)switchRowWithTitle:(NSString *)title
                          isOn:(BOOL)isOn
                       enabled:(BOOL)enabled
                           tag:(NSInteger)tag
                         theme:(LCOrbitSettingsTheme *)theme
                        target:(id)target
                        action:(SEL)action {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintEqualToConstant:52].active = YES;

    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = title;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    label.textColor = theme.text;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.8;
    [row addSubview:label];

    UISwitch *toggle = [UISwitch new];
    toggle.translatesAutoresizingMaskIntoConstraints = NO;
    toggle.on = isOn;
    toggle.enabled = enabled;
    toggle.tag = tag;
    toggle.onTintColor = theme.switchGreen;
    toggle.accessibilityLabel = title;
    [toggle addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    [row addSubview:toggle];

    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-10],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [toggle.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [toggle.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    return row;
}

+ (UIView *)sliderRowWithTitle:(NSString *)title
                     valueText:(NSString *)valueText
                           min:(float)min
                           max:(float)max
                         value:(float)value
                           tag:(NSInteger)tag
                    continuous:(BOOL)continuous
                         theme:(LCOrbitSettingsTheme *)theme
                        target:(id)target
                  changeAction:(SEL)changeAction
                 releaseAction:(nullable SEL)releaseAction {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [row.heightAnchor constraintEqualToConstant:66].active = YES;

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = title;
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    titleLabel.textColor = theme.text;
    [row addSubview:titleLabel];

    UILabel *valLabel = [UILabel new];
    valLabel.translatesAutoresizingMaskIntoConstraints = NO;
    valLabel.tag = LCOrbitSettingsSliderValueTag;
    valLabel.text = valueText;
    valLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
    valLabel.textColor = theme.secondary;
    valLabel.textAlignment = NSTextAlignmentRight;
    [valLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [valLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:valLabel];

    UISlider *slider = [UISlider new];
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = value;
    slider.tag = tag;
    slider.continuous = continuous;
    slider.tintColor = theme.accent;
    slider.accessibilityLabel = title;
    slider.accessibilityValue = valueText;
    [slider addTarget:target action:changeAction forControlEvents:UIControlEventValueChanged];
    if (releaseAction) {
        [slider addTarget:target action:releaseAction
         forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    }
    [row addSubview:slider];

    [NSLayoutConstraint activateConstraints:@[
        [titleLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [titleLabel.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
        [valLabel.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [valLabel.firstBaselineAnchor constraintEqualToAnchor:titleLabel.firstBaselineAnchor],
        [valLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:titleLabel.trailingAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [slider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [slider.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:6]
    ]];
    return row;
}

@end
