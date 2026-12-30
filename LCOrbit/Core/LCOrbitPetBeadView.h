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
@property(nonatomic,copy,nullable) void (^onDockStateChanged)(LCOrbitPetPosition position, CGFloat alpha, BOOL cancelledPeek);

- (instancetype)initWithFrame:(CGRect)frame placement:(LCOrbitPetPlacement)placement;
+ (CGFloat)preferredCapSideForCurrentPetSize;
- (void)reloadFromRuntime;
@property(nonatomic,readonly) LCOrbitPetPosition position;
@property(nonatomic,readonly) CGRect petHitRect;
@property(nonatomic,readonly) BOOL usesThemeMotion;
@property(nonatomic,assign) BOOL menuPresented;
- (void)syncMotion;
- (void)handlePetPan:(UIPanGestureRecognizer *)gesture;
- (void)setPeekHeld:(BOOL)held;
- (BOOL)activatePetAtPoint:(CGPoint)point;
@end

NS_ASSUME_NONNULL_END
