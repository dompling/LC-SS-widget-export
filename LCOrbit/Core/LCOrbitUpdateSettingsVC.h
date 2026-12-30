#import <UIKit/UIKit.h>
#import "LCOrbitSettingsViews.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitUpdateSettingsVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,copy,nullable) void (^onAutoCheckChanged)(BOOL enabled);
@property(nonatomic,copy,nullable) void (^onCheckSelfUpdate)(UIViewController *presenter);
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
- (void)rebuild;
@end

NS_ASSUME_NONNULL_END
