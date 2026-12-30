#import "LCOrbitPetBeadView.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitPetMotion.h"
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
    LCOrbitPetMotionStateMachine *_motion;
    LCOrbitPetMotionDisplayDecision *_lastDecision;
    CGPoint _dragStartCenter;
    CGFloat _lastDragX;
    CGPoint _menuCenter;
    BOOL _loopMotion;
    NSTimer *_motionDeadline;
    NSUInteger _motionLoadGen;
    NSString *_pendingClipToken;
    BOOL _loadingClip;
    BOOL _inBackground;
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
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(petBackground:)
            name:UIApplicationDidEnterBackgroundNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(petForeground:)
            name:UIApplicationDidBecomeActiveNotification object:nil];
        [self reloadFromRuntime];
    }
    return self;
}

- (void)dealloc {
    if (_changeObserver) [NSNotificationCenter.defaultCenter removeObserver:_changeObserver];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_motionDeadline invalidate];
    [_displayLink invalidate];
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if (!newWindow) [self _stopLink];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self syncMotion];
    if (self.window) [self _updateLinkRunning];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    if (!hidden) [self syncMotion];
    [self _updateLinkRunning];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (_motion) {
        _spriteView.bounds = b;
        _spriteView.center = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
        _tintOverlay.frame = b;
    } else if (_placement == LCOrbitPetPlacementBead) {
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
    [self syncMotion];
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

    if (!samePet || !_motion) [self loadMotionForPet:pet];
    _currentClip = nil;
    _currentAssetToken = nil;
    _pendingClipToken = nil;
    _loadingClip = NO;
    _currentFrameIndex = NSNotFound;
    if (!pet) {
        _spriteView.image = nil;
        [self _applyAlertTint:LCOrbitPetAlertTintNone];
        [self _stopLink];
        return;
    }
    [self syncMotion];
    [self _stepAtTime:CACurrentMediaTime()];
    [self _updateLinkRunning];
}

- (void)_updateLinkRunning {
    BOOL staticClip = (_motion != nil && _currentClip != nil && _currentClip.frameCount <= 1);
    BOOL shouldRun = (self.window != nil && !self.hidden && !_inBackground && _machine.pet != nil && !staticClip && self.alpha > 0.01);
    if (shouldRun && !_displayLink) {
        _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(_onDisplayLink:)];
        if (@available(iOS 15.0, *)) {
            _displayLink.preferredFrameRateRange = CAFrameRateRangeMake(12, 30, 24);
        }
        [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (self.hidden || _inBackground || !self.window) {
        [self _stopLink];
    } else if (!shouldRun && _displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)_stopLink {
    [_motionDeadline invalidate];
    _motionDeadline = nil;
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

- (BOOL)usesThemeMotion { return _motion != nil; }

- (void)playFeedback:(NSArray<NSString *> *)actions {
    if (!_motion || _inBackground || self.hidden || !self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    for (NSString *action in actions) {
        if ([_motion playReaction:action] <= 0) continue;
        [self applyMotion:[_motion currentDecisionAtMs:CACurrentMediaTime()*1000]];
        return;
    }
}

- (void)setMenuPresented:(BOOL)presented {
    if (_menuPresented == presented) return;
    _menuPresented = presented;
    if (presented) {
        _menuCenter = self.superview.center;
        if (_position != LCOrbitPetPositionVisible || _motion.positionStage == LCOrbitPetMotionPosCrabwalk) {
            self.hidden = YES;
            return;
        }
    } else if (self.hidden) {
        double now = CACurrentMediaTime()*1000;
        if (_motion) _lastDecision = [_motion dockOnEnterAtMs:now];
        self.hidden = NO;
        return;
    }
    if (!_motion) [_machine resetTimersAtMs:CACurrentMediaTime()*1000];
    [self syncMotion];
    if (!presented) [self playFeedback:@[@"waking", @"clickLeft", @"attention"]];
}

- (void)loadMotionForPet:(LCOrbitInstalledPet *)pet {
    [_motionDeadline invalidate];
    _motionDeadline = nil;
    _motion = nil;
    _lastDecision = nil;
    _petHitRect = CGRectZero;
    NSUInteger gen = ++_motionLoadGen;
    if (!pet || _placement != LCOrbitPetPlacementBead) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        LCOrbitPetMotionSnapshot *snapshot;
        if (pet.spriteVersion) {
            snapshot = LCOrbitMotionCodexSnapshot(@{@"id":pet.themeId, @"displayName":pet.name,
                                                   @"spriteVersionNumber":@(pet.spriteVersion)});
        } else {
            NSString *path = [pet.folderPath stringByAppendingPathComponent:@"theme.json"];
            snapshot = [LCOrbitPetMotionSnapshot localSnapshotWithData:[NSData dataWithContentsOfFile:path]
                                                           folderName:pet.themeId];
        }
        if (!snapshot) return;
        NSString *assets = [pet.folderPath stringByAppendingPathComponent:@"assets"];
        NSSet *available = [NSSet setWithArray:[NSFileManager.defaultManager contentsOfDirectoryAtPath:assets error:NULL] ?: @[]];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self || self->_motionLoadGen != gen || self->_machine.pet != pet) return;
            LCOrbitPetMotionStateMachine *motion = [[LCOrbitPetMotionStateMachine alloc] initWithSnapshot:snapshot nowMs:CACurrentMediaTime()*1000];
            motion.assetReadyLookup = ^BOOL(NSString *file) {
                return pet.spriteVersion ? LCOrbitCodexRowFromToken(file) >= 0 : [available containsObject:file];
            };
            NSMutableDictionary<NSString *, NSNumber *> *durations = [NSMutableDictionary dictionary];
            NSMutableSet<NSString *> *loadingDurations = [NSMutableSet set];
            motion.clipDurationMsLookup = ^double(NSString *file) {
                if (!file.length) return 0;
                NSNumber *cachedDur = durations[file];
                if (cachedDur) return cachedDur.doubleValue;
                NSInteger row = pet.spriteVersion ? LCOrbitCodexRowFromToken(file) : -1;
                if (row >= 0) {
                    durations[file] = [LCOrbitCodexRowDelaysMs(row) valueForKeyPath:@"@sum.self"];
                    return durations[file].doubleValue;
                }
                LCOrbitPetClip *clip = [LCOrbitPetClip cachedClipForPet:pet assetToken:file maxPixelSize:128];
                if (clip) {
                    durations[file] = @(clip.totalDurationMs);
                    return clip.totalDurationMs;
                }
                if (![loadingDurations containsObject:file]) {
                    [loadingDurations addObject:file];
                    [LCOrbitPetClip loadClipForPet:pet assetToken:file maxPixelSize:128 completion:^(LCOrbitPetClip *loaded) {
                        [loadingDurations removeObject:file];
                        if (loaded) durations[file] = @(loaded.totalDurationMs);
                    }];
                }
                return 0;
            };
            if (self->_inBackground) [motion enterBackgroundAtMs:CACurrentMediaTime()*1000];
            self->_motion = motion;
            self.autoresizingMask = UIViewAutoresizingNone;
            self->_spriteView.contentMode = UIViewContentModeScaleAspectFit;
            [self setNeedsLayout];
            [self syncMotion];
            if (!self->_machine.hideDelaySec) [self playFeedback:@[@"waking", @"clickLeft"]];
            [self _stepAtTime:CACurrentMediaTime()];
            [self _updateLinkRunning];
        });
    });
}

- (void)syncMotion {
    UIView *host = self.superview.superview;
    if (!_motion || !host || self.hidden || _inBackground || !self.window || CGRectIsEmpty(host.bounds)) return;
    _motion.windowBounds = host.bounds;
    _motion.leftEdge = CGRectGetMinX(host.bounds);
    _motion.rightEdge = CGRectGetMaxX(host.bounds);
    _motion.screenScale = self.window.screen.scale;
    _motion.floatSizePt = _machine.petSize;
    _motion.dockAlpha = _machine.dockedAlphaPct / 100.0;
    double delay = _menuPresented ? 0 : _machine.hideDelaySec * 1000;
    BOOL delayChanged = _motion.dockDelayMs != delay;
    BOOL intervalChanged = _motion.periodicPeekIntervalMs != _machine.peekIntervalSec * 1000;
    _motion.dockDelayMs = delay;
    _motion.periodicPeekEnabled = _machine.peekIntervalSec > 0;
    _motion.periodicPeekIntervalMs = _machine.peekIntervalSec * 1000;
    double now = CACurrentMediaTime()*1000;
    if (delayChanged) [_motion _scheduleDockFromMs:now];
    if (intervalChanged) {
        [_motion _schedulePeriodicPeekFromMs:now];
        if (!_motion.periodicPeekEnabled && !_motion.holdingPeek && _position == LCOrbitPetPositionPeeking)
            [_motion endHoldPeekAtMs:now];
    }
    if (!_lastDecision || _motion.onLeft != _onLeft) {
        [_motion endDragToLeft:_onLeft alreadyNearEdge:YES nowMs:now];
        if (_motion.dockDelayMs > 0) {
            [self applyMotion:[_motion dockOnEnterAtMs:now]];
            return;
        }
    }
    if (!_motion.dockDelayMs && _lastDecision.miniMode) {
        [self applyMotion:[_motion expandFromMiniAtMs:now]];
    } else {
        [self applyMotion:[_motion advanceToMs:now]];
    }
}

- (CGFloat)clampCenterY:(CGFloat)requested height:(CGFloat)height {
    UIView *host = self.superview.superview;
    CGFloat margin = MAX(12, height * .5) + 4;
    CGFloat top = CGRectGetMinY(host.bounds) + host.safeAreaInsets.top + margin;
    CGFloat bottom = CGRectGetMaxY(host.bounds) - host.safeAreaInsets.bottom - margin;
    return MIN(MAX(requested, top), MAX(top, bottom));
}

- (void)applyMotion:(LCOrbitPetMotionDisplayDecision *)dec {
    UIView *btn = self.superview;
    UIView *host = btn.superview;
    UIView *iv = self;
    if (!dec || !host || self.hidden) return;
    _lastDecision = dec;
    _onLeft = dec.onLeft;
    _position = !dec.miniMode ? LCOrbitPetPositionVisible :
        (dec.positionStage >= LCOrbitPetMotionPosPeekWaitingMove && dec.positionStage <= LCOrbitPetMotionPosPeekHolding ?
         LCOrbitPetPositionPeeking : LCOrbitPetPositionDocked);
    BOOL codex = _machine.pet.spriteVersion != 0;
    CGPoint offset = dec.canvasCenterOffsetPt;
    if (dec.imageMirrored && !codex) offset.x = -offset.x;
    CGAffineTransform imgTf = dec.imageMirrored && !codex ? CGAffineTransformMakeScale(-1.0, 1.0) : CGAffineTransformIdentity;
    if (!CGAffineTransformEqualToTransform(_spriteView.transform, imgTf)) {
        _spriteView.transform = imgTf;
    }

    if (dec.positionStage != LCOrbitPetMotionPosDragging) {
        CGSize targetSz = dec.canvasSizePt;
        CGRect targetBounds = CGRectMake(0, 0, targetSz.width, targetSz.height);
        CGFloat clampedY = [self clampCenterY:btn.center.y height:targetSz.height];
        CGPoint targetCenter = _menuPresented ? _menuCenter : CGPointMake(dec.targetCenterX, clampedY);
        CGPoint imageCenter = CGPointMake(targetSz.width * 0.5 + offset.x, targetSz.height * 0.5 + offset.y);
        BOOL geometryChanged = !CGRectEqualToRect(btn.bounds, targetBounds) ||
                               !CGPointEqualToPoint(iv.center, imageCenter) ||
                               !CGPointEqualToPoint(btn.center, targetCenter) ||
                               !CGAffineTransformIsIdentity(btn.transform) ||
                               fabs(btn.alpha - dec.alpha) > 0.0001;
        void (^applyGeometry)(void) = ^{
            btn.transform = CGAffineTransformIdentity;
            btn.bounds = targetBounds;
            iv.bounds = targetBounds;
            iv.center = imageCenter;
            btn.center = targetCenter;
            btn.alpha = dec.alpha;
        };

        BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
        if (geometryChanged && dec.animatePosition && dec.positionAnimDurationSec > 0.01 && !reduceMotion) {
            [UIView animateWithDuration:dec.positionAnimDurationSec
                                  delay:0
                                options:UIViewAnimationOptionBeginFromCurrentState |
                                        UIViewAnimationOptionAllowUserInteraction |
                                        UIViewAnimationOptionCurveEaseInOut
                             animations:applyGeometry completion:nil];
        } else if (geometryChanged) {
            [btn.layer removeAnimationForKey:@"position"];
            [btn.layer removeAnimationForKey:@"opacity"];
            [btn.layer removeAnimationForKey:@"bounds"];
            applyGeometry();
        }
    }

    CGRect projectedFrame = CGRectMake(dec.targetCenterX - dec.canvasSizePt.width * 0.5,
                                       btn.center.y - dec.canvasSizePt.height * 0.5,
                                       dec.canvasSizePt.width,
                                       dec.canvasSizePt.height);
    CGRect imageFrame = CGRectOffset(projectedFrame, offset.x, offset.y);
    CGRect imageHit = LCOrbitPetMotionProjectHitRectInButton(imageFrame, host.bounds, dec.viewBox, dec.hitBox,
                                                       dec.onLeft && !codex, 44.0);
    _petHitRect = CGRectOffset(imageHit, offset.x, offset.y);
    _loopMotion = ![@[@"mini-enter", @"mini-enter-sleep", @"mini-peek", @"yawning", @"collapsing", @"waking"]
                    containsObject:dec.logicalState];
    [self displayAsset:dec.actualFile loop:_loopMotion size:MAX(dec.canvasSizePt.width,dec.canvasSizePt.height)
               atTime:CACurrentMediaTime()];
    [_motionDeadline invalidate];
    _motionDeadline = nil;
    if (dec.nextDeadlineMs <= 0 || !self.window) return;
    NSTimeInterval wait = MAX(.01, dec.nextDeadlineMs / 1000.0 - CACurrentMediaTime());
    __weak typeof(self) weakSelf = self;
    _motionDeadline = [NSTimer timerWithTimeInterval:wait repeats:NO block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self->_motionDeadline != timer || self->_motion.generation != dec.generation) return;
        [self applyMotion:[self->_motion advanceToMs:CACurrentMediaTime()*1000]];
    }];
    [NSRunLoop.mainRunLoop addTimer:_motionDeadline forMode:NSRunLoopCommonModes];
}

- (void)handlePetPan:(UIPanGestureRecognizer *)gr {
    UIView *body = self.superview;
    UIView *host = body.superview;
    if (!_motion || !host) return;
    double now = CACurrentMediaTime()*1000;
    if (gr.state == UIGestureRecognizerStateBegan) {
        _dragging = YES;

        CALayer *pres = body.layer.presentationLayer;
        CGPoint curCenter = pres ? pres.position : body.center;
        [body.layer removeAllAnimations];
        body.center = curCenter;
        body.alpha = 1.0;
        _dragStartCenter = curCenter;
        _lastDragX = 0;
        LCOrbitPetMotionDisplayDecision *dec = [_motion beginDragOnLeft:(curCenter.x < CGRectGetMidX(host.bounds)) nowMs:now];
        [self applyMotion:dec];
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGPoint t = [gr translationInView:host];
        body.center = CGPointMake(MIN(MAX(_dragStartCenter.x + t.x, CGRectGetMinX(host.bounds)+10), CGRectGetMaxX(host.bounds)-10),
                                  MIN(MAX(_dragStartCenter.y + t.y, CGRectGetMinY(host.bounds)+50), CGRectGetMaxY(host.bounds)-50));
        CGFloat delta = t.x - _lastDragX;
        if (fabs(delta) >= 3) {
            _lastDragX = t.x;
            CGAffineTransform tf = delta < 0 ? CGAffineTransformMakeScale(-1.0, 1.0) : CGAffineTransformIdentity;
            if (!CGAffineTransformEqualToTransform(_spriteView.transform, tf)) _spriteView.transform = tf;
        }
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled || gr.state == UIGestureRecognizerStateFailed) {
        _dragging = NO;
        CGPoint vel = [gr velocityInView:host];

        CGFloat projected = MIN(MAX(body.center.x + vel.x * 0.18, CGRectGetMinX(host.bounds)+10), CGRectGetMaxX(host.bounds)-10);
        CGFloat size = _lastDecision ? _lastDecision.canvasSizePt.width : body.bounds.size.width;
        CGFloat edgeZone = round(size * 0.25) + 30.0;
        CGFloat leftGap = projected - size * 0.5 - CGRectGetMinX(host.bounds);
        CGFloat rightGap = CGRectGetMaxX(host.bounds) - (projected + size * 0.5);
        BOOL nearEdge = (leftGap <= edgeZone) || (rightGap <= edgeZone);
        LCOrbitPetMotionDisplayDecision *dec = [_motion endDragAtCenterX:projected nearEdge:nearEdge nowMs:now];
        CGFloat targetY = [self clampCenterY:body.center.y height:dec.canvasSizePt.height];
        CGPoint target = CGPointMake(dec.targetCenterX, targetY);
        CGFloat dist = MAX(fabs(target.x - body.center.x), 1.0);
        CGFloat springVel = MIN(MAX(fabs(vel.x) / dist, 0.0), 2.0);
        [UIView animateWithDuration:0.42
                              delay:0
             usingSpringWithDamping:0.78
              initialSpringVelocity:springVel
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                         animations:^{
            body.center = target;
            body.transform = CGAffineTransformIdentity;
            body.alpha = 1.0;
        } completion:nil];
        [self applyMotion:dec];
        if (gr.state == UIGestureRecognizerStateEnded)
            [self playFeedback:@[@"happy", @"attention", @"clickRight", @"waking"]];
    }
}

- (void)setPeekHeld:(BOOL)held {
    if (_dragging) return;
    if (held && _motion.positionStage == LCOrbitPetMotionPosExpanded) {
        [self playFeedback:@[@"attention", @"clickRight", @"waking"]];
        return;
    }
    double now = CACurrentMediaTime()*1000;
    [self applyMotion:held ? [_motion beginHoldPeekAtMs:now] : [_motion endHoldPeekAtMs:now]];
}

- (BOOL)activatePetAtPoint:(CGPoint)point {
    if (!_motion || _position != LCOrbitPetPositionVisible || _motion.positionStage == LCOrbitPetMotionPosCrabwalk) return YES;
    BOOL open = NO;
    double now = CACurrentMediaTime()*1000;
    [self applyMotion:[_motion tapAtMs:now didOpenSettings:&open]];
    if (open) {
        NSString *reaction = point.x < CGRectGetMidX(self.superview.bounds) ? @"clickLeft" : @"clickRight";
        [self playFeedback:@[reaction, @"attention", @"waking", @"clickLeft", @"clickRight"]];
    }
    return open;
}

- (void)petBackground:(NSNotification *)note {
    _inBackground = YES;
    [self _stopLink];
    if (_lastDecision) _lastDecision = [_motion enterBackgroundAtMs:CACurrentMediaTime()*1000];
}

- (void)petForeground:(NSNotification *)note {
    BOOL returning = _inBackground;
    _inBackground = NO;
    if (returning) [_motion enterForegroundAtMs:CACurrentMediaTime()*1000 isChecking:NO];
    [self syncMotion];
    if (returning) [self playFeedback:@[@"waking", @"clickLeft", @"attention"]];
    [self _updateLinkRunning];
}

- (void)_stepAtTime:(CFTimeInterval)nowSec {
    LCOrbitInstalledPet *pet = _machine.pet;
    if (!pet) return;
    double nowMs = nowSec * 1000.0;
    if (_motion) {
        [self _applyAlertTint:_selfUpdateAvailable ? LCOrbitPetAlertTintRed :
            (_appUpdateAvailable ? LCOrbitPetAlertTintYellow : LCOrbitPetAlertTintNone)];
        if (!_lastDecision || self.hidden) return;
        if (!CGRectEqualToRect(_motion.windowBounds, self.superview.superview.bounds)) {
            [self syncMotion];
        } else {
            [self displayAsset:_lastDecision.actualFile loop:_loopMotion size:MAX(self.bounds.size.width,self.bounds.size.height)
                        atTime:nowSec];
        }
        return;
    }
    if (_menuPresented) [_machine resetTimersAtMs:nowMs];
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

    [self displayAsset:snap.assetToken loop:snap.loopClip size:snap.petSizePt atTime:nowSec];
}

- (void)displayAsset:(NSString *)token loop:(BOOL)loop size:(CGFloat)size atTime:(CFTimeInterval)nowSec {
    if (!token.length) return;
    if (_loadingClip && [token isEqualToString:_currentAssetToken]) {
        _pendingClipToken = nil;
        _loadingClip = NO;
    }
    CGFloat scale = UIScreen.mainScreen.scale ?: 2.0;
    CGFloat px = _motion ? MAX(192, MIN(480, size * scale)) : MAX(144, MAX(CGRectGetWidth(self.bounds), size) * scale);
    if (![token isEqualToString:_currentAssetToken]) {
        LCOrbitInstalledPet *pet = _machine.pet;
        LCOrbitPetClip *cached = [LCOrbitPetClip cachedClipForPet:pet assetToken:token maxPixelSize:px];
        if (cached) {
            _currentAssetToken = [token copy];
            _pendingClipToken = nil;
            _loadingClip = NO;
            _currentClip = cached;
            _clipStartSec = nowSec;
            _currentFrameIndex = NSNotFound;
            [self _updateLinkRunning];
        } else {
            if (!_loadingClip || ![token isEqualToString:_pendingClipToken]) {
                _pendingClipToken = [token copy];
                _loadingClip = YES;
                NSString *requestedToken = _pendingClipToken;
                __weak typeof(self) weakSelf = self;
                [LCOrbitPetClip loadClipForPet:pet assetToken:requestedToken maxPixelSize:px completion:^(LCOrbitPetClip *clip) {
                    __strong typeof(weakSelf) self = weakSelf;
                    if (!self || ![self->_pendingClipToken isEqualToString:requestedToken] || self->_machine.pet != pet) return;
                    self->_loadingClip = NO;
                    self->_pendingClipToken = nil;
                    self->_currentAssetToken = [requestedToken copy];
                    self->_currentClip = clip;
                    self->_clipStartSec = CACurrentMediaTime();
                    self->_currentFrameIndex = NSNotFound;
                    [self _updateLinkRunning];
                    [self displayAsset:requestedToken loop:loop size:size atTime:self->_clipStartSec];
                }];
            }
            return;
        }
    }
    if (!_currentClip) return;

    double elapsedMs = MAX(0.0, (nowSec - _clipStartSec) * 1000.0);
    NSUInteger frameIdx = [_currentClip frameIndexAtElapsedMs:elapsedMs loop:loop didFinishOneShot:NULL];
    if (frameIdx != _currentFrameIndex) {
        CGImageRef cg = [_currentClip copyCachedFrameAtIndex:frameIdx];
        if (cg) {
            _spriteView.image = [UIImage imageWithCGImage:cg];
            CGImageRelease(cg);
            _currentFrameIndex = frameIdx;
            if (_currentClip.frameCount > 1) {
                NSUInteger nextIdx = loop ? ((frameIdx + 1) % _currentClip.frameCount) : MIN(frameIdx + 1, _currentClip.frameCount - 1);
                if (nextIdx != frameIdx) [_currentClip prefetchFrameAtIndex:nextIdx completion:nil];
            }
        } else {
            LCOrbitPetClip *clip = _currentClip;
            __weak typeof(self) weakSelf = self;
            [clip prefetchFrameAtIndex:frameIdx completion:^(NSUInteger readyIdx) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self || self->_currentClip != clip) return;
                if (self->_currentFrameIndex == readyIdx) return;
                CGImageRef ready = [clip copyCachedFrameAtIndex:readyIdx];
                if (ready) {
                    self->_spriteView.image = [UIImage imageWithCGImage:ready];
                    CGImageRelease(ready);
                    self->_currentFrameIndex = readyIdx;
                }
            }];
        }
    }
}

@end
