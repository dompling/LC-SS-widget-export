#import <UIKit/UIKit.h>
#import "LCOrbitPetRuntime.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LCOrbitPetPlacement) {
    LCOrbitPetPlacementBead = 0,
    LCOrbitPetPlacementDrawerCap = 1
};

@interface LCOrbitPetBeadView : UIView
@property(nonatomic,assign) LCOrbitPetPlacement placement;
@property(nonatomic,assign) BOOL onLeft;
@property(nonatomic,assign) BOOL selfUpdateAvailable;
@property(nonatomic,assign) BOOL appUpdateAvailable;
@property(nonatomic,assign) BOOL dragging;

- (instancetype)initWithFrame:(CGRect)frame placement:(LCOrbitPetPlacement)placement;
+ (CGFloat)preferredCapSideForCurrentPetSize;
- (void)reloadFromRuntime;
@end

NS_ASSUME_NONNULL_END
