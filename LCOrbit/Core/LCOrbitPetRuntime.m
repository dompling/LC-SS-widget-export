#import "LCOrbitPetRuntime.h"
#import "LCOrbitMigration.h"
#import "LCOrbitPetSvg.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"
#import <ImageIO/ImageIO.h>
#import <math.h>

NSNotificationName const LCOrbitPetSelectionDidChangeNotification = @"LCOrbitPetSelectionDidChangeNotification";

static double ExtractImageIOFrameDelaySec(CGImageSourceRef src, size_t idx) {
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, idx, NULL);
    if (![props isKindOfClass:NSDictionary.class]) return 0.0;
    for (NSString *k in @[(NSString *)kCGImagePropertyWebPDictionary,
                          (NSString *)kCGImagePropertyPNGDictionary,
                          (NSString *)kCGImagePropertyGIFDictionary]) {
        NSDictionary *d = [props[k] isKindOfClass:NSDictionary.class] ? props[k] : nil;
        if (!d) continue;
        NSNumber *v = d[(NSString *)kCGImagePropertyGIFUnclampedDelayTime] ?: d[@"UnclampedDelayTime"]
                   ?: d[(NSString *)kCGImagePropertyGIFDelayTime] ?: d[@"DelayTime"] ?: d[@"delayTime"];
        if ([v isKindOfClass:NSNumber.class] && v.doubleValue > 0.005) return v.doubleValue;
    }
    return 0.0;
}

static NSArray<NSNumber *> *ParseAPNGDelaysSec(NSData *data) {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length;
    if (n < 8 || memcmp(b, "\x89PNG\r\n\x1a\n", 8) != 0) return nil;
    NSMutableArray<NSNumber *> *out = [NSMutableArray array];
    NSUInteger off = 8;
    while (off + 12 <= n) {
        uint32_t len = ((uint32_t)b[off] << 24) | ((uint32_t)b[off + 1] << 16) |
                       ((uint32_t)b[off + 2] << 8) | b[off + 3];
        if (off + 12 + (NSUInteger)len > n) break;
        if (memcmp(b + off + 4, "fcTL", 4) == 0 && len >= 26) {
            const uint8_t *f = b + off + 8;
            uint16_t num = (uint16_t)((f[20] << 8) | f[21]);
            uint16_t den = (uint16_t)((f[22] << 8) | f[23]);
            double d = den ? ((double)num / (double)den) : ((double)num / 100.0);
            [out addObject:@(d > 0.005 ? d : 0.08)];
        }
        if (memcmp(b + off + 4, "IEND", 4) == 0) break;
        off += 12 + (NSUInteger)len;
    }
    return out.count ? out : nil;
}

static dispatch_queue_t PetDecodeQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0);
        queue = dispatch_queue_create("LCOrbit.pet-decode", attr);
    });
    return queue;
}

static NSCache<NSString *, LCOrbitPetClip *> *PetClipCache(void) {
    static NSCache<NSString *, LCOrbitPetClip *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 24;
    });
    return cache;
}

static NSString *PetClipCacheKey(LCOrbitInstalledPet *pet, NSString *assetToken, CGFloat maxPixelSize) {
    CGFloat clamped = MAX(64.0, MIN(512.0, maxPixelSize));
    return [NSString stringWithFormat:@"%@|%@|%@|%ld",
            pet.selectionKey ?: @"",
            pet.folderPath ?: @"",
            assetToken ?: @"",
            (long)lround(clamped)];
}

static const NSUInteger PetRingFrameLimit = 32;
static const NSUInteger PetRingByteBudget = 8 * 1024 * 1024;

@implementation LCOrbitPetClip {
    CGImageRef _codexSheet;
    NSInteger _codexRow;
    CGImageSourceRef _imgSource;
    NSData *_mappedData;
    LCOrbitPetSvgDocument *_svgDoc;
    CGFloat _maxPx;
    NSArray<NSNumber *> *_delaysMs;
    NSArray<NSNumber *> *_cumEndsMs;
    NSMutableDictionary<NSNumber *, id> *_ringCache;
    NSMutableDictionary<NSNumber *, NSNumber *> *_ringCosts;
    NSMutableArray<NSNumber *> *_lruOrder;
    NSUInteger _ringBytes;
    NSMutableSet<NSNumber *> *_inFlightIndices;
}

- (void)dealloc {
    if (_codexSheet) CGImageRelease(_codexSheet);
    if (_imgSource) CFRelease(_imgSource);
}

+ (instancetype)cachedClipForPet:(LCOrbitInstalledPet *)pet
                      assetToken:(NSString *)assetToken
                    maxPixelSize:(CGFloat)maxPixelSize {
    if (!pet || !assetToken.length) return nil;
    return [PetClipCache() objectForKey:PetClipCacheKey(pet, assetToken, maxPixelSize)];
}

+ (void)loadClipForPet:(LCOrbitInstalledPet *)pet
            assetToken:(NSString *)assetToken
          maxPixelSize:(CGFloat)maxPixelSize
            completion:(void (^)(LCOrbitPetClip * _Nullable))completion {
    if (!pet || !assetToken.length) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return;
    }
    LCOrbitPetClip *cached = [self cachedClipForPet:pet assetToken:assetToken maxPixelSize:maxPixelSize];
    if (cached) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(cached); });
        return;
    }
    dispatch_async(PetDecodeQueue(), ^{
        LCOrbitPetClip *clip = [self clipForPet:pet assetToken:assetToken maxPixelSize:maxPixelSize];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(clip); });
        }
    });
}

+ (instancetype)clipForPet:(LCOrbitInstalledPet *)pet
                assetToken:(NSString *)assetToken
              maxPixelSize:(CGFloat)maxPixelSize {
    if (!pet || !assetToken.length) return nil;
    NSString *cacheKey = PetClipCacheKey(pet, assetToken, maxPixelSize);
    LCOrbitPetClip *cached = [PetClipCache() objectForKey:cacheKey];
    if (cached) return cached;

    NSInteger codexRow = LCOrbitCodexRowFromToken(assetToken);
    NSString *sheetPath = [pet.folderPath stringByAppendingPathComponent:@"spritesheet.webp"];
    if (codexRow >= 0 && [NSFileManager.defaultManager fileExistsAtPath:sheetPath]) {
        NSData *data = [NSData dataWithContentsOfFile:sheetPath options:NSDataReadingMappedIfSafe error:NULL];
        if (!data.length) return nil;
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (!src) return nil;
        CGImageRef sheet = CGImageSourceCreateImageAtIndex(src, 0, NULL);
        CFRelease(src);
        if (!sheet) return nil;
        NSArray<NSNumber *> *delays = LCOrbitCodexRowDelaysMs((NSUInteger)codexRow);
        if (!delays.count) { CGImageRelease(sheet); return nil; }
        NSMutableArray<NSNumber *> *ends = [NSMutableArray arrayWithCapacity:delays.count];
        double acc = 0;
        for (NSNumber *d in delays) { acc += d.doubleValue; [ends addObject:@(acc)]; }
        LCOrbitPetClip *clip = [LCOrbitPetClip new];
        clip->_codexSheet = sheet;
        clip->_codexRow = codexRow;
        clip->_delaysMs = delays;
        clip->_cumEndsMs = ends;
        clip->_frameCount = delays.count;
        clip->_totalDurationMs = acc;
        clip->_ringCache = [NSMutableDictionary dictionaryWithCapacity:16];
        clip->_ringCosts = [NSMutableDictionary dictionaryWithCapacity:16];
        clip->_lruOrder = [NSMutableArray arrayWithCapacity:16];
        clip->_inFlightIndices = [NSMutableSet set];
        [PetClipCache() setObject:clip forKey:cacheKey];
        return clip;
    }

    if (!LCOrbitPetIsSafeAssetFile(assetToken)) return nil;
    NSString *assetPath = [[pet.folderPath stringByAppendingPathComponent:@"assets"] stringByAppendingPathComponent:assetToken];
    NSData *data = [NSData dataWithContentsOfFile:assetPath options:NSDataReadingMappedIfSafe error:NULL];
    if (!data.length) return nil;
    BOOL isSvg = [assetToken.pathExtension.lowercaseString isEqualToString:@"svg"];
    LCOrbitPetSvgDocument *svg = isSvg ? [[LCOrbitPetSvgDocument alloc] initWithData:data] : nil;
    CGImageSourceRef src = isSvg ? NULL : CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!svg && !src) return nil;
    size_t cnt = svg ? svg.frameCount : CGImageSourceGetCount(src);
    if (!cnt) { if (src) CFRelease(src); return nil; }

    NSArray<NSNumber *> *apng = isSvg ? nil : ParseAPNGDelaysSec(data);
    NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:cnt];
    NSMutableArray<NSNumber *> *ends = [NSMutableArray arrayWithCapacity:cnt];
    double acc = 0;
    for (size_t i = 0; i < cnt; i++) {
        double sec = isSvg ? (1.0 / 24.0) : ExtractImageIOFrameDelaySec(src, i);
        if (sec <= 0.0 && i < apng.count) sec = apng[i].doubleValue;
        if (sec <= 0.005) sec = 1.0 / 24.0;
        acc += sec * 1000.0;
        [delays addObject:@(sec * 1000.0)];
        [ends addObject:@(acc)];
    }

    LCOrbitPetClip *clip = [LCOrbitPetClip new];
    clip->_codexRow = -1;
    clip->_svgDoc = svg;
    clip->_imgSource = src;
    clip->_mappedData = isSvg ? nil : data;
    clip->_maxPx = MAX(64.0, MIN(512.0, maxPixelSize));
    clip->_frameCount = (NSUInteger)cnt;
    clip->_totalDurationMs = acc;
    clip->_delaysMs = delays;
    clip->_cumEndsMs = ends;
    clip->_ringCache = [NSMutableDictionary dictionaryWithCapacity:16];
    clip->_ringCosts = [NSMutableDictionary dictionaryWithCapacity:16];
    clip->_lruOrder = [NSMutableArray arrayWithCapacity:16];
    clip->_inFlightIndices = [NSMutableSet set];
    [PetClipCache() setObject:clip forKey:cacheKey];
    return clip;
}

- (NSUInteger)frameIndexAtElapsedMs:(double)elapsedMs
                               loop:(BOOL)loop
                   didFinishOneShot:(BOOL *)outFinished {
    if (outFinished) *outFinished = NO;
    if (_frameCount <= 1 || _totalDurationMs <= 0.0) return 0;
    double t = fmax(0.0, elapsedMs);
    if (!loop && t >= _totalDurationMs) {
        if (outFinished) *outFinished = YES;
        return _frameCount - 1;
    }
    t = fmod(t, _totalDurationMs);
    NSUInteger lo = 0, hi = _frameCount - 1;
    while (lo < hi) {
        NSUInteger mid = lo + (hi - lo) / 2;
        if (t < _cumEndsMs[mid].doubleValue) hi = mid;
        else lo = mid + 1;
    }
    return lo;
}

- (CGImageRef)copyCachedFrameAtIndex:(NSUInteger)index {
    if (index >= _frameCount) return NULL;
    NSNumber *key = @(index);
    @synchronized (_ringCache) {
        id cached = _ringCache[key];
        if (!cached) return NULL;
        [_lruOrder removeObject:key];
        [_lruOrder addObject:key];
        return CGImageRetain((__bridge CGImageRef)cached);
    }
}

- (void)storeFrame:(CGImageRef)decoded atIndex:(NSUInteger)index {
    if (!decoded) return;
    NSNumber *key = @(index);
    NSUInteger cost = CGImageGetBytesPerRow(decoded) * CGImageGetHeight(decoded);
    @synchronized (_ringCache) {
        NSNumber *prevCost = _ringCosts[key];
        if (prevCost) _ringBytes = (_ringBytes >= prevCost.unsignedIntegerValue) ? (_ringBytes - prevCost.unsignedIntegerValue) : 0;
        _ringCache[key] = (__bridge id)decoded;
        _ringCosts[key] = @(cost);
        _ringBytes += cost;
        [_lruOrder removeObject:key];
        [_lruOrder addObject:key];
        // Reason: Evict least-recently-used frames incrementally instead of wiping the whole cache.
        while (_lruOrder.count > 1 &&
               (_lruOrder.count > PetRingFrameLimit || _ringBytes > PetRingByteBudget)) {
            NSNumber *oldest = _lruOrder.firstObject;
            [_lruOrder removeObjectAtIndex:0];
            NSNumber *oldCost = _ringCosts[oldest];
            if (oldCost) _ringBytes = (_ringBytes >= oldCost.unsignedIntegerValue) ? (_ringBytes - oldCost.unsignedIntegerValue) : 0;
            [_ringCache removeObjectForKey:oldest];
            [_ringCosts removeObjectForKey:oldest];
        }
    }
}

- (CGImageRef)copyFrameAtIndex:(NSUInteger)index {
    if (index >= _frameCount) return NULL;
    CGImageRef cached = [self copyCachedFrameAtIndex:index];
    if (cached) return cached;
    CGImageRef decoded = NULL;
    @synchronized (self) {
        cached = [self copyCachedFrameAtIndex:index];
        if (cached) return cached;
        if (_codexSheet && _codexRow >= 0) {
            decoded = CGImageCreateWithImageInRect(_codexSheet, CGRectMake(index * 192, _codexRow * 208, 192, 208));
        } else if (_svgDoc) {
            decoded = [_svgDoc copyImageAtTime:(double)index / 24.0 pixels:(size_t)lround(_maxPx)];
        } else if (_imgSource) {
            NSDictionary *opts = @{
                (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                (id)kCGImageSourceThumbnailMaxPixelSize: @(lround(_maxPx)),
                (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                (id)kCGImageSourceShouldCacheImmediately: @YES
            };
            decoded = CGImageSourceCreateThumbnailAtIndex(_imgSource, index, (__bridge CFDictionaryRef)opts);
            if (!decoded) decoded = CGImageSourceCreateImageAtIndex(_imgSource, index, NULL);
        }
        [self storeFrame:decoded atIndex:index];
    }
    return decoded;
}

- (void)prefetchFrameAtIndex:(NSUInteger)index completion:(void (^)(NSUInteger))completion {
    if (index >= _frameCount) return;
    CGImageRef cached = [self copyCachedFrameAtIndex:index];
    if (cached) {
        CGImageRelease(cached);
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(index); });
        return;
    }
    NSNumber *key = @(index);
    @synchronized (_inFlightIndices) {
        if ([_inFlightIndices containsObject:key]) return;
        [_inFlightIndices addObject:key];
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(PetDecodeQueue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        CGImageRef img = [self copyFrameAtIndex:index];
        if (img) CGImageRelease(img);
        @synchronized (self->_inFlightIndices) {
            [self->_inFlightIndices removeObject:key];
        }
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(index); });
        }
    });
}

@end

CGFloat LCOrbitPetCenterX(LCOrbitPetPosition position, BOOL left, CGFloat width, CGFloat size) {
    if (position == LCOrbitPetPositionDocked) return left ? -size * 0.1 : width + size * 0.1;
    if (position == LCOrbitPetPositionPeeking) return left ? size * 0.35 : width - size * 0.35;
    return left ? size * 0.5 + 6 : width - size * 0.5 - 6;
}

@implementation LCOrbitPetStateSnapshot
- (BOOL)dockedHidden { return self.position == LCOrbitPetPositionDocked; }
@end

@implementation LCOrbitPetStateMachine {
    double _lastActiveMs;
    double _nextPeekMs;
    BOOL _dragging;
    double _peekEndMs;
}

- (instancetype)initWithPet:(LCOrbitInstalledPet *)pet nowMs:(double)nowMs {
    if ((self = [super init])) {
        _pet = pet;
        _onLeft = YES;
        _petSize = 85;
        _dockedAlphaPct = 20;
        _hideDelaySec = 10;
        _peekIntervalSec = 5;
        [self resetTimersAtMs:nowMs];
    }
    return self;
}

- (void)resetTimersAtMs:(double)nowMs {
    _lastActiveMs = nowMs;
    _peekEndMs = 0;
    _nextPeekMs = 0;
}

- (void)setDragging:(BOOL)dragging nowMs:(double)nowMs {
    _dragging = dragging;
    [self resetTimersAtMs:nowMs];
}

- (LCOrbitPetStateSnapshot *)evaluateAtMs:(double)nowMs {
    LCOrbitPetStateSnapshot *snap = [LCOrbitPetStateSnapshot new];
    snap.petSizePt = (CGFloat)LCOrbitClampPetSize(_petSize);
    snap.mirrored = _onLeft && _pet.spriteVersion == 0;
    snap.loopClip = YES;
    snap.alertTint = LCOrbitPetAlertTintNone;

    BOOL dockedHidden = (!_dragging && _hideDelaySec > 0 &&
                         (nowMs - _lastActiveMs) >= (double)_hideDelaySec * 1000.0);
    if (!dockedHidden || _peekIntervalSec <= 0) {
        _peekEndMs = 0;
        _nextPeekMs = 0;
    } else if (_peekEndMs > 0 && nowMs >= _peekEndMs) {
        _peekEndMs = 0;
        _nextPeekMs = nowMs + 450 + _peekIntervalSec * 1000.0;
    } else if (!_peekEndMs) {
        if (!_nextPeekMs) _nextPeekMs = nowMs + 450 + _peekIntervalSec * 1000.0;
        if (nowMs >= _nextPeekMs) _peekEndMs = nowMs + 1800;
    }
    snap.position = _peekEndMs ? LCOrbitPetPositionPeeking :
        (dockedHidden ? LCOrbitPetPositionDocked : LCOrbitPetPositionVisible);
    snap.layerAlpha = snap.dockedHidden ? LCOrbitClampPetDockedAlpha(_dockedAlphaPct) / 100.0 : 1.0;

    if (_dragging) {
        snap.state = LCOrbitPetLogicalStateDragging;
        snap.assetToken = _pet.dragFile ?: ([_pet primaryAssetForState:@"working" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_selfUpdateAvailable) {
        snap.state = LCOrbitPetLogicalStateSelfUpdate;
        snap.alertTint = LCOrbitPetAlertTintRed;
        snap.assetToken = [_pet primaryAssetForState:@"alert" preferMini:YES]
            ?: ([_pet primaryAssetForState:@"error" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_appUpdateAvailable) {
        snap.state = LCOrbitPetLogicalStateAppUpdate;
        snap.alertTint = LCOrbitPetAlertTintYellow;
        snap.assetToken = [_pet primaryAssetForState:@"notification" preferMini:NO]
            ?: ([_pet primaryAssetForState:@"attention" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_peekEndMs) {
        snap.state = LCOrbitPetLogicalStatePeeking;
        snap.loopClip = NO;
        snap.assetToken = [_pet primaryAssetForState:@"peek" preferMini:YES]
            ?: ([_pet primaryAssetForState:@"waking" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else {
        snap.state = LCOrbitPetLogicalStateIdle;
        snap.assetToken = [_pet primaryAssetForState:@"idle" preferMini:dockedHidden] ?: @"";
    }
    return snap;
}

@end

@implementation LCOrbitPetRuntime {
    LCOrbitInstalledPet *_activePet;
    BOOL _loadedOnce;
}

+ (instancetype)sharedRuntime {
    static LCOrbitPetRuntime *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [LCOrbitPetRuntime new]; });
    return shared;
}

- (BOOL)isCoexistenceBlocked {
    return !LCOrbitModulesEnabled();
}

- (LCOrbitInstalledPet *)activePet {
    if ([self isCoexistenceBlocked]) return nil;
    if (!_loadedOnce) [self reloadActivePet];
    return _activePet;
}

- (BOOL)shouldDisplayPetInBead {
    if ([self isCoexistenceBlocked]) return NO;
    return [[LCOrbitStorage preferences] boolForKey:@"LCFloatingMenu.petInBead"] && self.activePet != nil;
}

- (BOOL)shouldDisplayPetOnDrawer {
    if ([self isCoexistenceBlocked]) return NO;
    return self.shouldDisplayPetInBead || ([[LCOrbitStorage preferences] boolForKey:@"LCFloatingMenu.dockPetForm"] && self.activePet != nil);
}

- (void)reloadActivePet {
    _loadedOnce = YES;
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    NSString *selectedKey = [prefs stringForKey:@"LCFloatingMenu.petSelectedId"];
    if (!selectedKey.length) {
        _activePet = nil;
        return;
    }
    NSArray<LCOrbitInstalledPet *> *installed = [LCOrbitPetStore scanAllInstalledPets];
    LCOrbitInstalledPet *matched = nil;
    for (LCOrbitInstalledPet *item in installed) {
        if ([item.selectionKey isEqualToString:selectedKey] || [item.themeId isEqualToString:selectedKey]) {
            matched = item;
            break;
        }
    }
    _activePet = matched;
}

- (BOOL)selectInstalledPet:(LCOrbitInstalledPet *)pet enableBeadForm:(BOOL)enableBeadForm {
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    if (!pet) {
        _activePet = nil;
        _loadedOnce = YES;
        [prefs setObject:nil forKey:@"LCFloatingMenu.petSelectedId"];
        [prefs setObject:nil forKey:@"LCFloatingMenu.petSelectedName"];
        [prefs synchronize];
        [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitPetSelectionDidChangeNotification object:self];
        return YES;
    }
    LCOrbitInstalledPet *verified = [LCOrbitPetStore inspectFolderAtPath:pet.folderPath];
    if (!verified) return NO;
    _activePet = verified;
    _loadedOnce = YES;
    [prefs setObject:verified.selectionKey forKey:@"LCFloatingMenu.petSelectedId"];
    [prefs setObject:verified.name forKey:@"LCFloatingMenu.petSelectedName"];
    if (enableBeadForm) [prefs setBool:YES forKey:@"LCFloatingMenu.petInBead"];
    [prefs synchronize];
    [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitPetSelectionDidChangeNotification object:self];
    return YES;
}

- (void)clearSelectionIfMatchesKey:(NSString *)selectionKey {
    if (!selectionKey.length) return;
    NSString *current = [[LCOrbitStorage preferences] stringForKey:@"LCFloatingMenu.petSelectedId"];
    if ([current isEqualToString:selectionKey]) {
        [self selectInstalledPet:nil enableBeadForm:NO];
    } else {
        [self reloadActivePet];
        [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitPetSelectionDidChangeNotification object:self];
    }
}

- (void)notifyParametersChanged {
    [self reloadActivePet];
    [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitPetSelectionDidChangeNotification object:self];
}

+ (CGImageRef)copyPreviewImageForPet:(LCOrbitInstalledPet *)pet maxPixels:(size_t)maxPixels {
    if (!pet) return NULL;
    NSString *token = [pet primaryAssetForState:@"idle" preferMini:YES]
        ?: [pet primaryAssetForState:@"idle" preferMini:NO];
    if (!token.length) return NULL;
    LCOrbitPetClip *clip = [LCOrbitPetClip clipForPet:pet assetToken:token maxPixelSize:(CGFloat)MAX(64, maxPixels)];
    return [clip copyFrameAtIndex:0];
}

@end
