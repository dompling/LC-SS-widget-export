#import "LCOrbitPetSettingsVC.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitPetStoreSources(void);

@interface LCOrbitPetDownloadVC ()
@property(nonatomic,copy,nullable) void (^onPetActivated)(void);
@end

NS_ASSUME_NONNULL_END
