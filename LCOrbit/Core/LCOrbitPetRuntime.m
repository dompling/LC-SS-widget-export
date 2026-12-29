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
}

- (void)dealloc {
    if (_codexSheet) CGImageRelease(_codexSheet);
    if (_imgSource) CFRelease(_imgSource);
}

+ (instancetype)clipForPet:(LCOrbitInstalledPet *)pet
                assetToken:(NSString *)assetToken
              maxPixelSize:(CGFloat)maxPixelSize {
    if (!pet || !assetToken.length) return nil;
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
        clip->_ringCache = [NSMutableDictionary dictionaryWithCapacity:8];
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
    clip->_ringCache = [NSMutableDictionary dictionaryWithCapacity:8];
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

- (CGImageRef)copyFrameAtIndex:(NSUInteger)index {
    if (index >= _frameCount) return NULL;
    @synchronized (_ringCache) {
        id cached = _ringCache[@(index)];
        if (cached) return CGImageRetain((__bridge CGImageRef)cached);
    }
    CGImageRef decoded = NULL;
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
    if (decoded) {
        @synchronized (_ringCache) {
            if (_ringCache.count >= 6) [_ringCache removeAllObjects];
            _ringCache[@(index)] = (__bridge id)decoded;
        }
    }
    return decoded;
}

@end

@implementation LCOrbitPetStateSnapshot
@end

@implementation LCOrbitPetStateMachine {
    double _lastActiveMs;
    double _nextPeekMs;
    BOOL _dragging;
    BOOL _peeking;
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
    _peeking = NO;
    _nextPeekMs = nowMs + (_hideDelaySec + _peekIntervalSec) * 1000.0;
}

- (void)setDragging:(BOOL)dragging nowMs:(double)nowMs {
    _dragging = dragging;
    [self resetTimersAtMs:nowMs];
}

- (void)notifyCurrentClipFinishedOneShotAtMs:(double)nowMs {
    if (_peeking) {
        _peeking = NO;
        _nextPeekMs = (_peekIntervalSec > 0) ? (nowMs + _peekIntervalSec * 1000.0) : 0;
    }
}

- (LCOrbitPetStateSnapshot *)evaluateAtMs:(double)nowMs {
    LCOrbitPetStateSnapshot *snap = [LCOrbitPetStateSnapshot new];
    snap.petSizePt = (CGFloat)LCOrbitClampPetSize(_petSize);
    snap.mirrored = !_onLeft;
    snap.loopClip = YES;
    snap.alertTint = LCOrbitPetAlertTintNone;

    BOOL dockedHidden = (!_dragging && _hideDelaySec > 0 &&
                         (nowMs - _lastActiveMs) >= (double)_hideDelaySec * 1000.0);
    if (dockedHidden && !_peeking && _peekIntervalSec > 0) {
        if (_nextPeekMs <= 0) _nextPeekMs = nowMs + (double)_peekIntervalSec * 1000.0;
        if (nowMs >= _nextPeekMs) {
            _peeking = YES;
        }
    } else if (!dockedHidden) {
        _peeking = NO;
    }

    if (_dragging) {
        snap.state = LCOrbitPetLogicalStateDragging;
        snap.dockedHidden = NO;
        snap.layerAlpha = 1.0;
        snap.assetToken = _pet.dragFile ?: ([_pet primaryAssetForState:@"working" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_selfUpdateAvailable) {
        snap.state = LCOrbitPetLogicalStateSelfUpdate;
        snap.alertTint = LCOrbitPetAlertTintRed;
        snap.dockedHidden = NO;
        snap.layerAlpha = 1.0;
        snap.assetToken = [_pet primaryAssetForState:@"alert" preferMini:YES]
            ?: ([_pet primaryAssetForState:@"error" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_appUpdateAvailable) {
        snap.state = LCOrbitPetLogicalStateAppUpdate;
        snap.alertTint = LCOrbitPetAlertTintYellow;
        snap.dockedHidden = NO;
        snap.layerAlpha = 1.0;
        snap.assetToken = [_pet primaryAssetForState:@"notification" preferMini:NO]
            ?: ([_pet primaryAssetForState:@"attention" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else if (_peeking) {
        snap.state = LCOrbitPetLogicalStatePeeking;
        snap.loopClip = NO;
        snap.dockedHidden = NO;
        snap.layerAlpha = 1.0;
        snap.assetToken = [_pet primaryAssetForState:@"peek" preferMini:YES]
            ?: ([_pet primaryAssetForState:@"waking" preferMini:NO] ?: [_pet primaryAssetForState:@"idle" preferMini:NO]);
    } else {
        snap.state = LCOrbitPetLogicalStateIdle;
        snap.dockedHidden = dockedHidden;
        snap.layerAlpha = dockedHidden ? ((CGFloat)LCOrbitClampPetDockedAlpha(_dockedAlphaPct) / 100.0) : 1.0;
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
    if (!matched) {
        // Stale selection (folder deleted externally): clean preference so UI reflects reality.
        [prefs setObject:nil forKey:@"LCFloatingMenu.petSelectedId"];
        [prefs setObject:nil forKey:@"LCFloatingMenu.petSelectedName"];
        [prefs synchronize];
    }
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
