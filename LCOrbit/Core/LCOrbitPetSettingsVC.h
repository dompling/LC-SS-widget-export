#import <UIKit/UIKit.h>
#import "LCOrbitSettingsViews.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitPetGalleryVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end

@interface LCOrbitPetDownloadVC : UIViewController <LCOrbitThemedPage>
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
@end

@interface LCOrbitPetSettingsVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,copy,nullable) void (^onPetSettingsChanged)(void);
- (instancetype)initWithTheme:(LCOrbitSettingsTheme *)theme;
+ (void)resetPetPreferencesOnly;
@end

NS_ASSUME_NONNULL_END
