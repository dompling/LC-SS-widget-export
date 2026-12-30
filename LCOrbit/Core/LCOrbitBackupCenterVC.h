#import <UIKit/UIKit.h>

#import "LCOrbitSettingsViews.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitBackupCenterVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
- (void)rebuild;
@property (nonatomic, copy, nullable) void (^openTransfers)(UIViewController *controller, BOOL sideload);
- (void)restoreArchiveAtURL:(NSURL *_Nonnull)archive;
@end

NS_ASSUME_NONNULL_END
