#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

static const NSInteger LCOrbitSettingsValueLabelTag = 9235;
static const NSInteger LCOrbitSettingsSliderValueTag = 9237;

@interface LCOrbitSettingsTheme : NSObject
@property(nonatomic,strong) UIColor *background;
@property(nonatomic,strong) UIColor *surface;
@property(nonatomic,strong) UIColor *muted;
@property(nonatomic,strong) UIColor *text;
@property(nonatomic,strong) UIColor *secondary;
@property(nonatomic,strong) UIColor *border;
@property(nonatomic,strong) UIColor *accent;
@property(nonatomic,strong) UIColor *switchGreen;
@property(nonatomic,assign) BOOL dark;
@end

@protocol LCOrbitThemedPage <NSObject>
- (void)updateSettingsTheme:(LCOrbitSettingsTheme *)theme;
@end

@interface LCOrbitSettingsRowControl : UIControl
@property(nonatomic,strong,nullable) UIColor *idleBackgroundColor;
@property(nonatomic,assign) BOOL darkHighlight;
@end

@interface LCOrbitSettingsViews : NSObject
+ (UIScrollView *)attachScrollStack:(UIStackView * _Nullable * _Nonnull)outStack
                             toView:(UIView *)hostView;
+ (UIView *)groupWithTitle:(nullable NSString *)title
                      card:(UIView *)card
                     theme:(LCOrbitSettingsTheme *)theme;
+ (nullable UIView *)groupedCardWithRows:(NSArray<UIView *> *)rows
                                  indent:(CGFloat)indent
                                   theme:(LCOrbitSettingsTheme *)theme;
+ (UIControl *)rowWithTitle:(NSString *)title
                      value:(nullable NSString *)value
                     symbol:(nullable NSString *)symbol
                 badgeColor:(nullable UIColor *)badgeColor
                destructive:(BOOL)destructive
                showChevron:(BOOL)showChevron
                      theme:(LCOrbitSettingsTheme *)theme
                     target:(nullable id)target
                     action:(nullable SEL)action;
+ (UIView *)switchRowWithTitle:(NSString *)title
                          isOn:(BOOL)isOn
                       enabled:(BOOL)enabled
                           tag:(NSInteger)tag
                         theme:(LCOrbitSettingsTheme *)theme
                        target:(id)target
                        action:(SEL)action;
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
                 releaseAction:(nullable SEL)releaseAction;
@end

@interface LCOrbitValuePickerSheet : UIViewController
+ (void)presentFrom:(UIViewController *)presenter
              title:(NSString *)title
            options:(NSArray<NSString *> *)options
      selectedIndex:(NSInteger)selectedIndex
              theme:(LCOrbitSettingsTheme *)theme
           onSelect:(void (^)(NSInteger index))onSelect;
@end

NS_ASSUME_NONNULL_END
