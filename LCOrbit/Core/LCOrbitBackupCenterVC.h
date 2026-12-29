#import <UIKit/UIKit.h>
#import "LCOrbitSettingsViews.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitBackupCenterVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
- (void)rebuild;
@end

NS_ASSUME_NONNULL_END
