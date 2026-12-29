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
/// 靠边隐藏状态变化（YES＝滑出屏幕只露 40%，NO＝探头/恢复整只）。由外层移动宿主中心实现，
/// 触摸热区跟着一起走，贴合 LCUpdateChecker 的 dockFloat / peekFloat。
@property(nonatomic,copy,nullable) void (^onDockStateChanged)(BOOL dockedHidden);

- (instancetype)initWithFrame:(CGRect)frame placement:(LCOrbitPetPlacement)placement;
+ (CGFloat)preferredCapSideForCurrentPetSize;
- (void)reloadFromRuntime;
@end

NS_ASSUME_NONNULL_END
