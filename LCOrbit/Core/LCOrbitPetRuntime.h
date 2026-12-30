#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "LCOrbitPetArchive.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const LCOrbitPetSelectionDidChangeNotification;

typedef NS_ENUM(NSInteger, LCOrbitPetPosition) {
    LCOrbitPetPositionVisible,
    LCOrbitPetPositionDocked,
    LCOrbitPetPositionPeeking
};

FOUNDATION_EXPORT CGFloat LCOrbitPetCenterX(LCOrbitPetPosition position, BOOL left, CGFloat width, CGFloat size);

typedef NS_ENUM(NSInteger, LCOrbitPetLogicalState) {
    LCOrbitPetLogicalStateIdle = 0,
    LCOrbitPetLogicalStateDragging,
    LCOrbitPetLogicalStatePeeking,
    LCOrbitPetLogicalStateAppUpdate,  // Yellow tint / alert
    LCOrbitPetLogicalStateSelfUpdate, // Red tint / alert
    LCOrbitPetLogicalStateHappy
};

typedef NS_ENUM(NSInteger, LCOrbitPetAlertTint) {
    LCOrbitPetAlertTintNone = 0,
    LCOrbitPetAlertTintYellow,
    LCOrbitPetAlertTintRed
};

@interface LCOrbitPetClip : NSObject
@property(nonatomic,readonly) NSUInteger frameCount;
@property(nonatomic,readonly) double totalDurationMs;
+ (nullable instancetype)cachedClipForPet:(LCOrbitInstalledPet *)pet
                               assetToken:(NSString *)assetToken
                             maxPixelSize:(CGFloat)maxPixelSize;
+ (nullable instancetype)clipForPet:(LCOrbitInstalledPet *)pet
                         assetToken:(NSString *)assetToken
                       maxPixelSize:(CGFloat)maxPixelSize;
+ (void)loadClipForPet:(LCOrbitInstalledPet *)pet
            assetToken:(NSString *)assetToken
          maxPixelSize:(CGFloat)maxPixelSize
            completion:(void (^)(LCOrbitPetClip * _Nullable clip))completion;
- (NSUInteger)frameIndexAtElapsedMs:(double)elapsedMs
                               loop:(BOOL)loop
                   didFinishOneShot:(BOOL * _Nullable)outFinished;
- (nullable CGImageRef)copyCachedFrameAtIndex:(NSUInteger)index CF_RETURNS_RETAINED;
- (void)prefetchFrameAtIndex:(NSUInteger)index completion:(nullable void (^)(NSUInteger index))completion;
- (nullable CGImageRef)copyFrameAtIndex:(NSUInteger)index CF_RETURNS_RETAINED;
@end

@interface LCOrbitPetStateSnapshot : NSObject
@property(nonatomic,assign) LCOrbitPetLogicalState state;
@property(nonatomic,assign) LCOrbitPetAlertTint alertTint;
@property(nonatomic,copy) NSString *assetToken;
@property(nonatomic,assign) BOOL loopClip;
@property(nonatomic,assign) LCOrbitPetPosition position;
@property(nonatomic,readonly) BOOL dockedHidden;
@property(nonatomic,assign) CGFloat layerAlpha;
@property(nonatomic,assign) CGFloat petSizePt;
@property(nonatomic,assign) BOOL mirrored;
@end

@interface LCOrbitPetStateMachine : NSObject
@property(nonatomic,strong,nullable) LCOrbitInstalledPet *pet;
@property(nonatomic,assign) BOOL onLeft;
@property(nonatomic,assign) BOOL selfUpdateAvailable;
@property(nonatomic,assign) BOOL appUpdateAvailable;
@property(nonatomic,assign) NSInteger petSize;          // 24..120, default 85
@property(nonatomic,assign) NSInteger dockedAlphaPct;   // 10..90, default 20
@property(nonatomic,assign) NSInteger hideDelaySec;     // 0..60, default 10 (0 = never)
@property(nonatomic,assign) NSInteger peekIntervalSec;  // 0..30, default 5 (0 = never)

- (instancetype)initWithPet:(nullable LCOrbitInstalledPet *)pet nowMs:(double)nowMs;
- (void)resetTimersAtMs:(double)nowMs;
- (void)setDragging:(BOOL)dragging nowMs:(double)nowMs;
- (LCOrbitPetStateSnapshot *)evaluateAtMs:(double)nowMs;
@end

@interface LCOrbitPetRuntime : NSObject
+ (instancetype)sharedRuntime;

@property(nonatomic,readonly,nullable) LCOrbitInstalledPet *activePet;
@property(nonatomic,readonly) BOOL shouldDisplayPetInBead;
@property(nonatomic,readonly) BOOL shouldDisplayPetOnDrawer;

- (void)reloadActivePet;
- (BOOL)selectInstalledPet:(nullable LCOrbitInstalledPet *)pet enableBeadForm:(BOOL)enableBeadForm;
- (void)clearSelectionIfMatchesKey:(NSString *)selectionKey;
- (void)notifyParametersChanged;

+ (nullable CGImageRef)copyPreviewImageForPet:(LCOrbitInstalledPet *)pet
                                    maxPixels:(size_t)maxPixels CF_RETURNS_RETAINED;
@end

NS_ASSUME_NONNULL_END
