#import "LCOrbitPetBeadView.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"
#import <QuartzCore/QuartzCore.h>

static NSInteger ReadStoredPetInt(NSString *key, NSInteger fallback) {
    id v = [[LCOrbitStorage preferences] objectForKey:key];
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : fallback;
}

@implementation LCOrbitPetBeadView {
    UIImageView *_spriteView;
    UIView *_tintOverlay;
    LCOrbitPetStateMachine *_machine;
    LCOrbitPetClip *_currentClip;
    NSString *_currentAssetToken;
    NSUInteger _currentFrameIndex;
    CFTimeInterval _clipStartSec;
    CADisplayLink *_displayLink;
    LCOrbitPetAlertTint _appliedTint;
    id _changeObserver;
    LCOrbitPetPosition _position;
    CGFloat _targetAlpha;
}

+ (CGFloat)preferredCapSideForCurrentPetSize {
    NSInteger raw = LCOrbitClampPetSize(ReadStoredPetInt(@"LCFloatingMenu.petSize", 85));
    return fmax(36.0, fmin(72.0, round((CGFloat)raw * 0.65)));
}

- (instancetype)initWithFrame:(CGRect)frame placement:(LCOrbitPetPlacement)placement {
    if ((self = [super initWithFrame:frame])) {
        _placement = placement;
        _targetAlpha = 1;
        _onLeft = YES;
        _currentFrameIndex = NSNotFound;
        self.userInteractionEnabled = NO;
        self.clipsToBounds = (placement == LCOrbitPetPlacementBead);
        self.backgroundColor = UIColor.clearColor;

        _spriteView = [[UIImageView alloc] initWithFrame:self.bounds];
        _spriteView.contentMode = (placement == LCOrbitPetPlacementBead)
            ? UIViewContentModeScaleAspectFill
            : UIViewContentModeScaleAspectFit;
        _spriteView.clipsToBounds = (placement == LCOrbitPetPlacementBead);
        [self addSubview:_spriteView];

        _tintOverlay = [[UIView alloc] initWithFrame:self.bounds];
        _tintOverlay.userInteractionEnabled = NO;
        _tintOverlay.alpha = 0.0;
        _tintOverlay.layer.cornerRadius = 8;
        [self addSubview:_tintOverlay];

        __weak typeof(self) weakSelf = self;
        _changeObserver = [NSNotificationCenter.defaultCenter
            addObserverForName:LCOrbitPetSelectionDidChangeNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
                        [weakSelf reloadFromRuntime];
                    }];
        [self reloadFromRuntime];
    }
    return self;
}

- (void)dealloc {
    if (_changeObserver) [NSNotificationCenter.defaultCenter removeObserver:_changeObserver];
    [_displayLink invalidate];
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if (!newWindow) [self _stopLink];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self _updateLinkRunning];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self _updateLinkRunning];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (_placement == LCOrbitPetPlacementBead) {
        CGFloat side = MIN(CGRectGetWidth(b), CGRectGetHeight(b));
        CGFloat boxW = MAX(side, CGRectGetWidth(b) - 2.0);
        CGFloat boxH = MIN(CGRectGetHeight(b) - 4.0, boxW * 1.15);
        _spriteView.bounds = CGRectMake(0, 0, MAX(12, boxW), MAX(12, boxH));
        _spriteView.center = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
        _tintOverlay.frame = b;
    } else {
        _spriteView.bounds = b;
        _spriteView.center = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
        _tintOverlay.frame = CGRectInset(b, 4, 4);
        _tintOverlay.layer.cornerRadius = MIN(CGRectGetWidth(_tintOverlay.bounds), CGRectGetHeight(_tintOverlay.bounds)) * 0.45;
    }
}

- (void)setOnLeft:(BOOL)onLeft {
    if (_onLeft == onLeft) return;
    _onLeft = onLeft;
    _machine.onLeft = onLeft;
    [self _stepAtTime:CACurrentMediaTime()];
}

- (void)setSelfUpdateAvailable:(BOOL)selfUpdateAvailable {
    if (_selfUpdateAvailable == selfUpdateAvailable) return;
    _selfUpdateAvailable = selfUpdateAvailable;
    _machine.selfUpdateAvailable = selfUpdateAvailable;
    [self _stepAtTime:CACurrentMediaTime()];
}

- (void)setAppUpdateAvailable:(BOOL)appUpdateAvailable {
    if (_appUpdateAvailable == appUpdateAvailable) return;
    _appUpdateAvailable = appUpdateAvailable;
    _machine.appUpdateAvailable = appUpdateAvailable;
    [self _stepAtTime:CACurrentMediaTime()];
}

- (void)setDragging:(BOOL)dragging {
    if (_dragging == dragging) return;
    _dragging = dragging;
    [_machine setDragging:dragging nowMs:CACurrentMediaTime() * 1000.0];
    [self _stepAtTime:CACurrentMediaTime()];
}

- (void)wakePet {
    CFTimeInterval now = CACurrentMediaTime();
    [_machine resetTimersAtMs:now * 1000.0];
    [self _stepAtTime:now];
}

- (void)reloadFromRuntime {
    LCOrbitInstalledPet *pet = [LCOrbitPetRuntime sharedRuntime].activePet;
    double nowMs = CACurrentMediaTime() * 1000.0;
    BOOL samePet = pet && [_machine.pet.selectionKey isEqual:pet.selectionKey];
    if (!_machine) {
        _machine = [[LCOrbitPetStateMachine alloc] initWithPet:pet nowMs:nowMs];
    } else {
        _machine.pet = pet;
    }
    _machine.onLeft = _onLeft;
    _machine.selfUpdateAvailable = _selfUpdateAvailable;
    _machine.appUpdateAvailable = _appUpdateAvailable;
    _machine.petSize = LCOrbitClampPetSize(ReadStoredPetInt(@"LCFloatingMenu.petSize", 85));
    _machine.dockedAlphaPct = LCOrbitClampPetDockedAlpha(ReadStoredPetInt(@"LCFloatingMenu.petDockedAlpha", 20));
    _machine.hideDelaySec = LCOrbitClampPetHideDelay(ReadStoredPetInt(@"LCFloatingMenu.petHideDelay", 10));
    _machine.peekIntervalSec = LCOrbitClampPetPeekInterval(ReadStoredPetInt(@"LCFloatingMenu.petPeekInterval", 5));
    if (!samePet || _position == LCOrbitPetPositionVisible || !_machine.hideDelaySec)
        [_machine resetTimersAtMs:nowMs];

    _currentClip = nil;
    _currentAssetToken = nil;
    _currentFrameIndex = NSNotFound;
    if (!pet) {
        _spriteView.image = nil;
        [self _applyAlertTint:LCOrbitPetAlertTintNone];
        [self _stopLink];
        return;
    }
    [self _stepAtTime:CACurrentMediaTime()];
    [self _updateLinkRunning];
}

- (void)_updateLinkRunning {
    BOOL shouldRun = (self.window != nil && !self.hidden && _machine.pet != nil);
    if (shouldRun && !_displayLink) {
        _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(_onDisplayLink:)];
        if (@available(iOS 15.0, *)) {
            _displayLink.preferredFrameRateRange = CAFrameRateRangeMake(12, 24, 24);
        }
        [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!shouldRun && _displayLink) {
        [self _stopLink];
    }
}

- (void)_stopLink {
    [_displayLink invalidate];
    _displayLink = nil;
}

- (void)_onDisplayLink:(CADisplayLink *)link {
    [self _stepAtTime:link.timestamp];
}

- (void)_applyAlertTint:(LCOrbitPetAlertTint)tint {
    if (_appliedTint == tint) return;
    _appliedTint = tint;
    [_tintOverlay.layer removeAnimationForKey:@"orbit.pet.tint.pulse"];
    if (tint == LCOrbitPetAlertTintNone) {
        _tintOverlay.alpha = 0.0;
        return;
    }
    _tintOverlay.backgroundColor = (tint == LCOrbitPetAlertTintRed)
        ? [UIColor colorWithRed:1.0 green:0.23 blue:0.19 alpha:0.26]
        : [UIColor colorWithRed:1.0 green:0.80 blue:0.00 alpha:0.26];
    _tintOverlay.alpha = 1.0;
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @0.15;
        pulse.toValue = @0.85;
        pulse.duration = 0.95;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_tintOverlay.layer addAnimation:pulse forKey:@"orbit.pet.tint.pulse"];
    }
}

- (void)_stepAtTime:(CFTimeInterval)nowSec {
    LCOrbitInstalledPet *pet = _machine.pet;
    if (!pet) return;
    double nowMs = nowSec * 1000.0;
    LCOrbitPetStateSnapshot *snap = [_machine evaluateAtMs:nowMs];

    _spriteView.transform = snap.mirrored ? CGAffineTransformMakeScale(-1, 1) : CGAffineTransformIdentity;
    if (self.onDockStateChanged) {
        if (_position != snap.position || _targetAlpha != snap.layerAlpha) {
            BOOL cancelled = _position == LCOrbitPetPositionPeeking && !_machine.peekIntervalSec;
            _position = snap.position;
            _targetAlpha = snap.layerAlpha;
            self.onDockStateChanged(snap.position, snap.layerAlpha, cancelled);
        }
    } else {
        _spriteView.alpha = snap.layerAlpha;
    }
    [self _applyAlertTint:snap.alertTint];

    if (![snap.assetToken isEqualToString:_currentAssetToken]) {
        _currentAssetToken = [snap.assetToken copy];
        CGFloat scale = UIScreen.mainScreen.scale ?: 2.0;
        CGFloat px = MAX(144.0, MAX(CGRectGetWidth(self.bounds), snap.petSizePt) * scale);
        _currentClip = [LCOrbitPetClip clipForPet:pet assetToken:_currentAssetToken maxPixelSize:px];
        _clipStartSec = nowSec;
        _currentFrameIndex = NSNotFound;
    }
    if (!_currentClip) return;

    double elapsedMs = MAX(0.0, (nowSec - _clipStartSec) * 1000.0);
    NSUInteger frameIdx = [_currentClip frameIndexAtElapsedMs:elapsedMs loop:snap.loopClip didFinishOneShot:NULL];
    if (frameIdx != _currentFrameIndex) {
        CGImageRef cg = [_currentClip copyFrameAtIndex:frameIdx];
        if (cg) {
            _spriteView.image = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
            _currentFrameIndex = frameIdx;
        }
    }
}

@end
