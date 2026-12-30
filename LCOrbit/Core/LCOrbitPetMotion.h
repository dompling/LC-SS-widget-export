#pragma once
#import "LCOrbitPetArchive.h"
#include <math.h>

static inline NSString *LCOrbitPetMotionExpectedExtension(NSString *fileName) {
    if (![fileName isKindOfClass:NSString.class]) return nil;
    NSString *ext = fileName.pathExtension.lowercaseString;
    return [@[@"webp", @"apng", @"png", @"svg"] containsObject:ext] ? ext : nil;
}
static inline BOOL LCOrbitPetMotionIsSafeAssetFileName(NSString *name, NSString *expectedExt) {
    return LCOrbitPetIsSafeAssetFile(name) &&
        (!expectedExt.length || [name.pathExtension.lowercaseString isEqual:expectedExt.lowercaseString]);
}

static inline BOOL LCOrbitPetMotionParseFiniteNumber(id v, double *outVal) {
    if (![v isKindOfClass:NSNumber.class]) return NO;

    if (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) return NO;
    double d = [(NSNumber *)v doubleValue];
    if (!isfinite(d)) return NO;
    if (outVal) *outVal = d;
    return YES;
}

static inline BOOL LCOrbitPetMotionParseBox(id raw, CGRect *outRect) {
    if (![raw isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *d = (NSDictionary *)raw;
    double x = 0, y = 0, w = 0, h = 0;
    if (!LCOrbitPetMotionParseFiniteNumber(d[@"x"], &x)) return NO;
    if (!LCOrbitPetMotionParseFiniteNumber(d[@"y"], &y)) return NO;
    id wObj = d[@"width"] ?: d[@"w"];
    id hObj = d[@"height"] ?: d[@"h"];
    if (!LCOrbitPetMotionParseFiniteNumber(wObj, &w) || !LCOrbitPetMotionParseFiniteNumber(hObj, &h)) return NO;
    if (w <= 0.0 || h <= 0.0) return NO;
    if (outRect) *outRect = CGRectMake((CGFloat)x, (CGFloat)y, (CGFloat)w, (CGFloat)h);
    return YES;
}

typedef struct {
    BOOL hasOffsetRatio;
    double offsetRatio;
    BOOL hasDelayMs;
    double delayMs;
    BOOL hasDurationMs;
    double durationMs;
} LCOrbitPetMotionPeekSpec;

typedef struct {
    BOOL hasContentBox;
    CGRect contentBox;
    BOOL hasCenterX;
    double centerX;
    double centerXRatio;
    BOOL hasBaselineY;
    double baselineY;
    BOOL hasVisibleHeightRatio;
    double visibleHeightRatio;
    BOOL hasBaselineBottomRatio;
    double baselineBottomRatio;
} LCOrbitPetMotionLayoutSpec;

@interface LCOrbitPetMotionSnapshot : NSObject
@property (readonly, copy) NSString *themeId;
@property (readonly, copy) NSString *version;
@property (readonly, copy) NSString *displayName;
@property (readonly, copy) NSString *author;
@property (readonly, copy) NSString *license;
@property (readonly, copy) NSString *expectedExtension;

@property (readonly) CGRect viewBox;
@property (readonly) CGRect miniViewBox;
@property (readonly) BOOL miniSupported;
@property (readonly) double miniOffsetRatio;
@property (readonly) LCOrbitPetMotionLayoutSpec layout;
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *fileScales;

@property (readonly, copy) NSDictionary<NSString *, NSArray<NSString *> *> *states;
@property (readonly, copy) NSDictionary<NSString *, NSArray<NSString *> *> *miniStates;
@property (readonly, copy) NSString *dragReactionFile;
@property (readonly, copy) NSDictionary<NSString *, NSArray<NSString *> *> *reactionFiles;
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *reactionDurationsMs;
@property (readonly, copy) NSArray<NSString *> *activityStates;
@property (readonly, copy) NSArray<NSString *> *miniActivityStates;
@property (readonly, copy) NSString *dndSleepTransitionFile;
@property (readonly, copy) NSString *sleepSequenceMode;
@property (readonly, copy) NSArray<NSDictionary *> *idleAnimations;

@property (readonly, copy) NSDictionary<NSString *, NSValue *> *fileViewBoxes;
@property (readonly, copy) NSDictionary<NSString *, NSValue *> *hitBoxes;
@property (readonly, copy) NSDictionary<NSString *, NSValue *> *fileHitBoxes;
@property (readonly, copy) NSSet<NSString *> *sleepingHitboxFiles;
@property (readonly, copy) NSSet<NSString *> *wideHitboxFiles;
@property (readonly, copy) NSDictionary<NSString *, NSString *> *mirroredFiles;

@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *minDisplayMs;
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *autoReturnMs;
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *miniMinDisplayMs;
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *miniAutoReturnMs;

@property (readonly) double yawnDurationMs;
@property (readonly) double collapseDurationMs;
@property (readonly) double wakeDurationMs;
@property (readonly) double dndSleepTransitionDurationMs;
@property (readonly) double mouseIdleTimeoutMs;
@property (readonly) double mouseSleepTimeoutMs;
@property (readonly) double deepSleepTimeoutMs;

@property (readonly) LCOrbitPetMotionPeekSpec peekSpec;
@property (readonly) LCOrbitPetMotionPeekSpec sleepPeekSpec;

+ (instancetype)snapshotWithThemeId:(NSString *)themeId
                           jsonData:(NSData *)data
                              error:(NSString **)outError;
+ (instancetype)localSnapshotWithData:(NSData *)data folderName:(NSString *)folderName;

- (NSString *)primaryFileForState:(NSString *)state mini:(BOOL)mini;
- (NSArray<NSString *> *)allReferencedFiles;
- (NSArray<NSString *> *)coreBootstrapFiles;
- (NSArray<NSString *> *)prefetchFilesForLeftSide:(BOOL)onLeft;
- (CGRect)resolvedViewBoxForOriginalFile:(NSString *)origFile
                              actualFile:(NSString *)actualFile
                                    mini:(BOOL)mini;
- (CGRect)resolvedHitBoxForOriginalFile:(NSString *)origFile
                             actualFile:(NSString *)actualFile
                             isSleeping:(BOOL)isSleeping;
@end

static BOOL LCOrbitPetMotionParseTimingMap(id raw, NSDictionary<NSString *, NSNumber *> **outMap, NSString **outErr) {
    if (!raw || raw == NSNull.null) { *outMap = @{}; return YES; }
    if (![raw isKindOfClass:NSDictionary.class]) {
        if (outErr) *outErr = (@"timings 子表结构无效");
        return NO;
    }
    NSMutableDictionary *m = [NSMutableDictionary dictionary];
    NSDictionary *dict = (NSDictionary *)raw;
    for (id k in dict) {
        if (![k isKindOfClass:NSString.class]) continue;
        double v = 0;
        if (!LCOrbitPetMotionParseFiniteNumber(dict[k], &v) || v < 0.0) {
            if (outErr) *outErr = [NSString stringWithFormat:(@"负延时或非法时序：%@"), k];
            return NO;
        }
        m[k] = @(v);
    }
    *outMap = [m copy];
    return YES;
}

static BOOL LCOrbitPetMotionParsePeekSpec(id raw, LCOrbitPetMotionPeekSpec *outSpec, NSString **outErr) {
    LCOrbitPetMotionPeekSpec s = {0};
    if (!raw || raw == NSNull.null) { *outSpec = s; return YES; }
    if (![raw isKindOfClass:NSDictionary.class]) {
        if (outErr) *outErr = (@"peek 结构无效");
        return NO;
    }
    NSDictionary *d = (NSDictionary *)raw;
    if (d[@"offsetRatio"] && d[@"offsetRatio"] != NSNull.null) {
        double r = 0;
        if (!LCOrbitPetMotionParseFiniteNumber(d[@"offsetRatio"], &r) || r < 0.0 || r > 0.95) {
            if (outErr) *outErr = (@"peek.offsetRatio 越界或无效");
            return NO;
        }
        s.hasOffsetRatio = YES; s.offsetRatio = r;
    }
    if (d[@"delayMs"] && d[@"delayMs"] != NSNull.null) {
        double ms = 0;
        if (!LCOrbitPetMotionParseFiniteNumber(d[@"delayMs"], &ms) || ms < 0.0) {
            if (outErr) *outErr = (@"peek.delayMs 为负或无效");
            return NO;
        }
        s.hasDelayMs = YES; s.delayMs = ms;
    }
    if (d[@"durationMs"] && d[@"durationMs"] != NSNull.null) {
        double ms = 0;
        if (!LCOrbitPetMotionParseFiniteNumber(d[@"durationMs"], &ms) || ms < 0.0) {
            if (outErr) *outErr = (@"peek.durationMs 为负或无效");
            return NO;
        }
        s.hasDurationMs = YES; s.durationMs = ms;
    }
    *outSpec = s;
    return YES;
}

static BOOL LCOrbitPetMotionParseStateFilesMap(id raw,
                                        NSString *expectedExt,
                                        NSDictionary<NSString *, NSArray<NSString *> *> **outMap,
                                        NSString **outErr) {
    if (![raw isKindOfClass:NSDictionary.class]) {
        if (outErr) *outErr = (@"states 必须是字典");
        return NO;
    }
    NSDictionary *d = (NSDictionary *)raw;
    NSMutableDictionary *res = [NSMutableDictionary dictionaryWithCapacity:d.count];
    for (id key in d) {
        if (![key isKindOfClass:NSString.class]) continue;
        id arrObj = d[key];
        if (![arrObj isKindOfClass:NSArray.class]) {
            if (outErr) *outErr = [NSString stringWithFormat:(@"状态 %@ 文件列表不是数组"), key];
            return NO;
        }
        NSMutableArray *clean = [NSMutableArray array];
        for (id item in (NSArray *)arrObj) {
            if (![item isKindOfClass:NSString.class] || !LCOrbitPetMotionIsSafeAssetFileName(item, expectedExt)) {
                if (outErr) *outErr = [NSString stringWithFormat:(@"状态 %@ 含非法或格式不符文件名：%@"), key, item];
                return NO;
            }
            [clean addObject:item];
        }
        if (clean.count) res[key] = [clean copy];
    }
    *outMap = [res copy];
    return YES;
}

@interface LCOrbitPetMotionSnapshot ()
@property (nonatomic) BOOL miniUsesExpandedScale;
@end

@implementation LCOrbitPetMotionSnapshot

+ (instancetype)snapshotWithThemeId:(NSString *)themeId
                           jsonData:(NSData *)data
                              error:(NSString **)outError {
    if (!LCOrbitPetIsValidThemeId(themeId)) {
        if (outError) *outError = (@"主题 ID 不安全");
        return nil;
    }
    if (!data.length) {
        if (outError) *outError = (@"主题清单为空");
        return nil;
    }
    NSError *jsonErr = nil;
    id rootObj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
    if (![rootObj isKindOfClass:NSDictionary.class]) {
        if (outError) *outError = jsonErr.localizedDescription ?: (@"主题清单 JSON 解析失败");
        return nil;
    }
    return [self _snapshotWithThemeId:themeId manifest:rootObj error:outError];
}

+ (instancetype)localSnapshotWithData:(NSData *)data folderName:(NSString *)folderName {
    if (!data.length) return nil;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![root isKindOfClass:NSDictionary.class]) return nil;
    NSString *folderId = [folderName isKindOfClass:NSString.class] ? folderName.lowercaseString : nil;
    if (!folderId || !LCOrbitPetIsValidThemeId(folderId)) return nil;
    BOOL hasId = [root.allKeys containsObject:@"id"];
    BOOL hasThemeId = [root.allKeys containsObject:@"themeId"];
    NSString *themeId = folderId;
    if (hasId || hasThemeId) {
        id rawId = hasId ? root[@"id"] : root[@"themeId"];
        id rawThemeId = root[@"themeId"];
        if (![rawId isKindOfClass:NSString.class] || (hasThemeId && ![rawThemeId isKindOfClass:NSString.class])) return nil;
        themeId = [rawId lowercaseString];
        if (!LCOrbitPetIsValidThemeId(themeId) || ![themeId isEqualToString:folderId] ||
            (hasId && hasThemeId && ![themeId isEqualToString:[rawThemeId lowercaseString]])) return nil;
    }
    return [self _snapshotWithThemeId:themeId manifest:root error:NULL];
}

+ (instancetype)_snapshotWithThemeId:(NSString *)themeId manifest:(NSDictionary *)root error:(NSString **)outError {
    double schemaVer = 0;
    if (!LCOrbitPetMotionParseFiniteNumber(root[@"schemaVersion"], &schemaVer) || (NSInteger)schemaVer != 1 || schemaVer != 1.0) {
        if (outError) *outError = (@"未知 schemaVersion，仅支持 1");
        return nil;
    }
    NSString *ver = [root[@"version"] isKindOfClass:NSString.class] ? root[@"version"] : nil;
    NSString *author = [root[@"author"] isKindOfClass:NSString.class] ? root[@"author"] : nil;
    NSString *license = [root[@"license"] isKindOfClass:NSString.class] ? root[@"license"] : nil;
    if (!ver.length || !author.length) {
        if (outError) *outError = (@"缺少 version / author");
        return nil;
    }
    NSString *dispName = themeId;
    if ([root[@"name"] isKindOfClass:NSString.class]) dispName = root[@"name"];
    else if ([root[@"name"] isKindOfClass:NSDictionary.class]) {
        NSDictionary *nd = root[@"name"];
        dispName = [nd[@"zh"] isKindOfClass:NSString.class] ? nd[@"zh"] :
                   ([nd[@"en"] isKindOfClass:NSString.class] ? nd[@"en"] : themeId);
    }

    CGRect rootVB = CGRectZero;
    if (!LCOrbitPetMotionParseBox(root[@"viewBox"], &rootVB)) {
        if (outError) *outError = (@"根 viewBox 缺失或尺寸无效");
        return nil;
    }
    NSDictionary *miniDict = [root[@"miniMode"] isKindOfClass:NSDictionary.class] ? root[@"miniMode"] : nil;
    BOOL miniSupported = miniDict[@"supported"] != (__bridge id)kCFBooleanFalse;
    if (!miniSupported) miniDict = nil;
    double miniOff = 0.5;
    if (miniDict[@"offsetRatio"] && (!LCOrbitPetMotionParseFiniteNumber(miniDict[@"offsetRatio"], &miniOff) || miniOff < 0.0 || miniOff >= 0.95))
        miniOff = 0.5;
    CGRect miniVB = rootVB;
    if (miniDict[@"viewBox"] && miniDict[@"viewBox"] != NSNull.null) {
        if (!LCOrbitPetMotionParseBox(miniDict[@"viewBox"], &miniVB)) {
            if (outError) *outError = (@"miniMode.viewBox 尺寸无效");
            return nil;
        }
    }

    NSString *ext = nil;
    NSDictionary *statesMap = nil, *miniStatesMap = nil;
    if (!LCOrbitPetMotionParseStateFilesMap(root[@"states"], ext, &statesMap, outError)) return nil;
    if (!LCOrbitPetMotionParseStateFilesMap(miniDict[@"states"] ?: @{}, ext, &miniStatesMap, outError)) return nil;
    if (![statesMap[@"idle"] count]) {
        if (outError) *outError = (@"主题缺少 idle 状态");
        return nil;
    }
    if (miniSupported && !miniStatesMap[@"mini-idle"]) {
        NSMutableDictionary *fallback = [miniStatesMap mutableCopy];
        fallback[@"mini-idle"] = statesMap[@"idle"];
        miniStatesMap = [fallback copy];
    }

    NSMutableDictionary *reactionLists = [NSMutableDictionary dictionary];
    NSMutableDictionary *durations = [NSMutableDictionary dictionary];
    if ([root[@"reactions"] isKindOfClass:NSDictionary.class]) {
        for (NSString *name in @[@"drag", @"clickLeft", @"clickRight", @"double"]) {
            NSDictionary *entry = root[@"reactions"][name];
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            id file = entry[@"file"];
            if (file && file != NSNull.null && !LCOrbitPetMotionIsSafeAssetFileName(file, ext)) {
                if (outError) *outError = [NSString stringWithFormat:(@"reactions.%@.file 文件名非法"), name];
                return nil;
            }
            if (entry[@"files"]) reactionLists[name] = entry[@"files"];
            else if (file && file != NSNull.null) reactionLists[name] = @[file];
            double duration = 0;
            if (entry[@"duration"] && (!LCOrbitPetMotionParseFiniteNumber(entry[@"duration"], &duration) || duration < 0)) {
                if (outError) *outError = [NSString stringWithFormat:(@"reactions.%@.duration 非法"), name];
                return nil;
            }
            if (duration > 0) durations[name] = @(duration);
        }
    }
    NSDictionary *reactionFiles = nil;
    if (!LCOrbitPetMotionParseStateFilesMap(reactionLists, ext, &reactionFiles, outError)) return nil;

    NSArray *excluded = @[@"idle", @"roam", @"sleeping", @"waking", @"yawning", @"dozing",
                          @"collapsing", @"error", @"notification", @"dizzy", @"alert"];
    NSMutableArray *activities = [NSMutableArray array];
    for (NSString *state in statesMap) {
        if (![state hasPrefix:@"mini-"] && ![excluded containsObject:state]) [activities addObject:state];
    }
    NSMutableArray *miniActivities = [NSMutableArray array];
    for (NSString *state in miniStatesMap) {
        if (![state hasPrefix:@"mini-"]) continue;
        NSString *action = [state substringFromIndex:5];
        if ([excluded containsObject:action] || [action hasPrefix:@"enter"] || [action hasPrefix:@"peek"] ||
            [action hasPrefix:@"sleep"] || [action isEqualToString:@"crabwalk"]) continue;
        [miniActivities addObject:state];
    }

    NSString *sleepMode = @"full";
    if ([root[@"sleepSequence"] isKindOfClass:NSDictionary.class]) {
        id m = root[@"sleepSequence"][@"mode"];
        if ([m isKindOfClass:NSString.class] && [(NSString *)m length]) sleepMode = m;
    }

    NSMutableArray *idleAnims = [NSMutableArray array];
    if ([root[@"idleAnimations"] isKindOfClass:NSArray.class]) {
        for (id e in (NSArray *)root[@"idleAnimations"]) {
            if (![e isKindOfClass:NSDictionary.class]) continue;
            NSString *f = e[@"file"];
            double dur = 0;
            if (!LCOrbitPetMotionIsSafeAssetFileName(f, ext)) {
                if (outError) *outError = (@"idleAnimations 含非法文件名");
                return nil;
            }
            if (e[@"duration"] && (!LCOrbitPetMotionParseFiniteNumber(e[@"duration"], &dur) || dur < 0)) {
                if (outError) *outError = (@"idleAnimations.duration 非法");
                return nil;
            }
            [idleAnims addObject:@{@"file": f, @"duration": @(dur)}];
        }
    }

    NSMutableDictionary *fvb = [NSMutableDictionary dictionary];
    if (root[@"fileViewBoxes"] && root[@"fileViewBoxes"] != NSNull.null) {
        if (![root[@"fileViewBoxes"] isKindOfClass:NSDictionary.class]) {
            if (outError) *outError = (@"fileViewBoxes 结构无效");
            return nil;
        }
        NSDictionary *rawFVB = root[@"fileViewBoxes"];
        for (id k in rawFVB) {
            if (![k isKindOfClass:NSString.class] || !LCOrbitPetMotionIsSafeAssetFileName(k, ext)) {
                if (outError) *outError = (@"fileViewBoxes 含非法文件名");
                return nil;
            }
            CGRect r = CGRectZero;
            if (!LCOrbitPetMotionParseBox(rawFVB[k], &r)) {
                if (outError) *outError = [NSString stringWithFormat:(@"fileViewBoxes[%@] 尺寸无效"), k];
                return nil;
            }
            fvb[k] = [NSValue valueWithBytes:&r objCType:@encode(CGRect)];
        }
    }

    NSMutableDictionary *hb = [NSMutableDictionary dictionary];
    if (root[@"hitBoxes"] && root[@"hitBoxes"] != NSNull.null) {
        if (![root[@"hitBoxes"] isKindOfClass:NSDictionary.class]) {
            if (outError) *outError = (@"hitBoxes 结构无效");
            return nil;
        }
        NSDictionary *rawHB = root[@"hitBoxes"];
        for (id k in rawHB) {
            if (![k isKindOfClass:NSString.class]) continue;
            CGRect r = CGRectZero;
            if (!LCOrbitPetMotionParseBox(rawHB[k], &r)) {
                if (outError) *outError = [NSString stringWithFormat:(@"hitBoxes[%@] 尺寸无效"), k];
                return nil;
            }
            hb[k] = [NSValue valueWithBytes:&r objCType:@encode(CGRect)];
        }
    }

    NSMutableDictionary *fhb = [NSMutableDictionary dictionary];
    if (root[@"fileHitBoxes"] && root[@"fileHitBoxes"] != NSNull.null) {
        if (![root[@"fileHitBoxes"] isKindOfClass:NSDictionary.class]) {
            if (outError) *outError = (@"fileHitBoxes 结构无效");
            return nil;
        }
        NSDictionary *rawFHB = root[@"fileHitBoxes"];
        for (id k in rawFHB) {
            if (![k isKindOfClass:NSString.class] || !LCOrbitPetMotionIsSafeAssetFileName(k, ext)) {
                if (outError) *outError = (@"fileHitBoxes 含非法文件名");
                return nil;
            }
            CGRect r = CGRectZero;
            if (!LCOrbitPetMotionParseBox(rawFHB[k], &r)) {
                if (outError) *outError = [NSString stringWithFormat:(@"fileHitBoxes[%@] 尺寸无效"), k];
                return nil;
            }
            fhb[k] = [NSValue valueWithBytes:&r objCType:@encode(CGRect)];
        }
    }

    NSMutableSet *sleepHBSet = [NSMutableSet set];
    if ([root[@"sleepingHitboxFiles"] isKindOfClass:NSArray.class]) {
        for (id f in (NSArray *)root[@"sleepingHitboxFiles"])
            if ([f isKindOfClass:NSString.class] && LCOrbitPetMotionIsSafeAssetFileName(f, ext)) [sleepHBSet addObject:f];
    }
    NSMutableSet *wideHBSet = [NSMutableSet set];
    if ([root[@"wideHitboxFiles"] isKindOfClass:NSArray.class]) {
        for (id f in (NSArray *)root[@"wideHitboxFiles"])
            if ([f isKindOfClass:NSString.class] && LCOrbitPetMotionIsSafeAssetFileName(f, ext)) [wideHBSet addObject:f];
    }

    NSMutableDictionary *mirrors = [NSMutableDictionary dictionary];
    if (root[@"mirroredFiles"] && root[@"mirroredFiles"] != NSNull.null) {
        if (![root[@"mirroredFiles"] isKindOfClass:NSDictionary.class]) {
            if (outError) *outError = (@"mirroredFiles 结构无效");
            return nil;
        }
        NSDictionary *rawM = root[@"mirroredFiles"];
        for (id k in rawM) {
            id v = rawM[k];
            if (![k isKindOfClass:NSString.class] || ![v isKindOfClass:NSString.class] ||
                !LCOrbitPetMotionIsSafeAssetFileName(k, ext) || !LCOrbitPetMotionIsSafeAssetFileName(v, ext)) {
                if (outError) *outError = (@"mirroredFiles 含非法文件名");
                return nil;
            }
            mirrors[k] = v;
        }
    }

    LCOrbitPetMotionLayoutSpec lay = {.centerXRatio = 0.5};
    if (root[@"layout"] && root[@"layout"] != NSNull.null) {
        if (![root[@"layout"] isKindOfClass:NSDictionary.class]) {
            if (outError) *outError = (@"layout 结构无效");
            return nil;
        }
        NSDictionary *ld = root[@"layout"];
        if (ld[@"centerXRatio"] && ld[@"centerXRatio"] != NSNull.null &&
            (!LCOrbitPetMotionParseFiniteNumber(ld[@"centerXRatio"], &lay.centerXRatio) ||
             lay.centerXRatio < 0 || lay.centerXRatio > 1)) {
            if (outError) *outError = (@"layout.centerXRatio 越界");
            return nil;
        }
        if (ld[@"contentBox"] && ld[@"contentBox"] != NSNull.null) {
            if (!LCOrbitPetMotionParseBox(ld[@"contentBox"], &lay.contentBox)) {
                if (outError) *outError = (@"layout.contentBox 尺寸无效");
                return nil;
            }
            lay.hasContentBox = YES;
        }
        if (ld[@"centerX"] && ld[@"centerX"] != NSNull.null) {
            if (!LCOrbitPetMotionParseFiniteNumber(ld[@"centerX"], &lay.centerX)) {
                if (outError) *outError = (@"layout.centerX 无效");
                return nil;
            }
            lay.hasCenterX = YES;
        }
        if (ld[@"baselineY"] && ld[@"baselineY"] != NSNull.null) {
            if (!LCOrbitPetMotionParseFiniteNumber(ld[@"baselineY"], &lay.baselineY)) {
                if (outError) *outError = (@"layout.baselineY 无效");
                return nil;
            }
            lay.hasBaselineY = YES;
        }
        if (ld[@"visibleHeightRatio"] && ld[@"visibleHeightRatio"] != NSNull.null) {
            if (!LCOrbitPetMotionParseFiniteNumber(ld[@"visibleHeightRatio"], &lay.visibleHeightRatio) ||
                lay.visibleHeightRatio <= 0.0 || lay.visibleHeightRatio > 2.0) {
                if (outError) *outError = (@"layout.visibleHeightRatio 越界");
                return nil;
            }
            lay.hasVisibleHeightRatio = YES;
        }
        if (ld[@"baselineBottomRatio"] && ld[@"baselineBottomRatio"] != NSNull.null) {
            if (!LCOrbitPetMotionParseFiniteNumber(ld[@"baselineBottomRatio"], &lay.baselineBottomRatio) ||
                lay.baselineBottomRatio < 0.0 || lay.baselineBottomRatio >= 1.0) {
                if (outError) *outError = (@"layout.baselineBottomRatio 越界");
                return nil;
            }
            lay.hasBaselineBottomRatio = YES;
        }
    }

    NSDictionary *objectScale = [root[@"objectScale"] isKindOfClass:NSDictionary.class] ? root[@"objectScale"] : nil;
    NSDictionary *fileScales = objectScale[@"fileScales"];
    if (![fileScales isKindOfClass:NSDictionary.class]) fileScales = nil;
    for (NSString *file in fileScales) {
        double scale = 0;
        if (!LCOrbitPetMotionParseFiniteNumber(fileScales[file], &scale) || scale <= 0) {
            if (outError) *outError = (@"objectScale.fileScales 比例无效");
            return nil;
        }
    }

    NSDictionary *timings = [root[@"timings"] isKindOfClass:NSDictionary.class] ? root[@"timings"] : @{};
    NSDictionary *miniTimings = [miniDict[@"timings"] isKindOfClass:NSDictionary.class] ? miniDict[@"timings"] : @{};
    NSDictionary *minDisp = nil, *autoRet = nil, *miniMinDisp = nil, *miniAutoRet = nil;
    if (!LCOrbitPetMotionParseTimingMap(timings[@"minDisplay"], &minDisp, outError)) return nil;
    if (!LCOrbitPetMotionParseTimingMap(timings[@"autoReturn"], &autoRet, outError)) return nil;
    if (!LCOrbitPetMotionParseTimingMap(miniTimings[@"minDisplay"], &miniMinDisp, outError)) return nil;
    if (!LCOrbitPetMotionParseTimingMap(miniTimings[@"autoReturn"], &miniAutoRet, outError)) return nil;

    double yawnMs = 5000, collapseMs = 5000, wakeMs = 5000, dndMs = 5000;
    double idleTimeoutMs = 20000, sleepTimeoutMs = 60000, deepTimeoutMs = 600000;
    #define LCOrbitMotion_READ_OPT_MS(dict, key, dst) do { \
        if (dict[key] && dict[key] != NSNull.null) { \
            if (!LCOrbitPetMotionParseFiniteNumber(dict[key], &(dst)) || (dst) < 0.0) { \
                if (outError) *outError = [NSString stringWithFormat:@"%@ 为负或无效", key]; \
                return nil; \
            } \
        } \
    } while(0)
    LCOrbitMotion_READ_OPT_MS(timings, @"yawnDuration", yawnMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"collapseDuration", collapseMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"wakeDuration", wakeMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"dndSleepTransitionDuration", dndMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"mouseIdleTimeout", idleTimeoutMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"mouseSleepTimeout", sleepTimeoutMs);
    LCOrbitMotion_READ_OPT_MS(timings, @"deepSleepTimeout", deepTimeoutMs);
    #undef LCOrbitMotion_READ_OPT_MS

    NSString *dndFile = nil;
    if (timings[@"dndSleepTransitionSvg"] && timings[@"dndSleepTransitionSvg"] != NSNull.null) {
        if (!LCOrbitPetMotionIsSafeAssetFileName(timings[@"dndSleepTransitionSvg"], ext)) {
            if (outError) *outError = (@"dndSleepTransitionSvg 文件名非法");
            return nil;
        }
        dndFile = timings[@"dndSleepTransitionSvg"];
    }

    LCOrbitPetMotionPeekSpec peek = {0}, sleepPeek = {0};
    if (!LCOrbitPetMotionParsePeekSpec(miniDict[@"peek"], &peek, outError)) return nil;
    if (!LCOrbitPetMotionParsePeekSpec(miniDict[@"sleepPeek"], &sleepPeek, outError)) return nil;

    LCOrbitPetMotionSnapshot *snap = [LCOrbitPetMotionSnapshot new];
    snap->_themeId = [themeId copy];
    snap->_version = [ver copy];
    snap->_displayName = [dispName copy];
    snap->_author = [author copy];
    snap->_license = [license copy] ?: @"";
    NSString *defaultFile = [statesMap[@"idle"] firstObject] ?: [miniStatesMap[@"mini-idle"] firstObject];
    snap->_expectedExtension = [LCOrbitPetMotionExpectedExtension(defaultFile) copy];
    snap->_viewBox = rootVB;
    snap->_miniViewBox = miniVB;
    snap->_miniSupported = miniSupported;
    snap->_miniOffsetRatio = miniOff;
    snap->_layout = lay;
    snap->_fileScales = [fileScales copy];
    snap->_states = statesMap;
    snap->_miniStates = miniStatesMap;
    snap->_reactionFiles = reactionFiles;
    snap->_reactionDurationsMs = [durations copy];
    snap->_dragReactionFile = [reactionFiles[@"drag"] firstObject];
    snap->_activityStates = [activities copy];
    snap->_miniActivityStates = [miniActivities copy];
    snap->_dndSleepTransitionFile = [dndFile copy];
    snap->_sleepSequenceMode = [sleepMode copy];
    snap->_idleAnimations = [idleAnims copy];
    snap->_fileViewBoxes = [fvb copy];
    snap->_hitBoxes = [hb copy];
    snap->_fileHitBoxes = [fhb copy];
    snap->_sleepingHitboxFiles = [sleepHBSet copy];
    snap->_wideHitboxFiles = [wideHBSet copy];
    snap->_mirroredFiles = [mirrors copy];
    snap->_minDisplayMs = minDisp;
    snap->_autoReturnMs = autoRet;
    snap->_miniMinDisplayMs = miniMinDisp;
    snap->_miniAutoReturnMs = miniAutoRet;
    snap->_yawnDurationMs = yawnMs;
    snap->_collapseDurationMs = collapseMs;
    snap->_wakeDurationMs = wakeMs;
    snap->_dndSleepTransitionDurationMs = dndMs;
    snap->_mouseIdleTimeoutMs = idleTimeoutMs;
    snap->_mouseSleepTimeoutMs = sleepTimeoutMs;
    snap->_deepSleepTimeoutMs = deepTimeoutMs;
    snap->_peekSpec = peek;
    snap->_sleepPeekSpec = sleepPeek;
    return snap;
}

- (NSString *)primaryFileForState:(NSString *)state mini:(BOOL)mini {
    if (!state.length) return nil;
    NSArray<NSString *> *arr = mini ? self.miniStates[state] : self.states[state];
    return arr.firstObject;
}

- (NSArray<NSString *> *)allReferencedFiles {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    for (NSArray<NSString *> *arr in self.states.allValues) [set addObjectsFromArray:arr];
    for (NSArray<NSString *> *arr in self.miniStates.allValues) [set addObjectsFromArray:arr];
    for (NSArray *files in self.reactionFiles.allValues) [set addObjectsFromArray:files];
    if (self.dndSleepTransitionFile.length) [set addObject:self.dndSleepTransitionFile];
    for (NSDictionary *ia in self.idleAnimations) if (ia[@"file"]) [set addObject:ia[@"file"]];
    for (NSString *orig in [set.array copy]) {
        NSString *m = self.mirroredFiles[orig];
        if (m.length) [set addObject:m];
    }
    return set.array;
}

- (NSArray<NSString *> *)coreBootstrapFiles {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    NSString *idle = [self primaryFileForState:@"idle" mini:NO];
    NSString *mEnter = [self primaryFileForState:@"mini-enter" mini:YES];
    NSString *mIdle = [self primaryFileForState:@"mini-idle" mini:YES];
    NSString *mPeek = [self primaryFileForState:@"mini-peek" mini:YES];
    if (idle) [set addObject:idle];
    if (mEnter) [set addObject:mEnter];
    if (mIdle) [set addObject:mIdle];
    if (mPeek) [set addObject:mPeek];
    return set.array;
}

- (NSArray<NSString *> *)prefetchFilesForLeftSide:(BOOL)onLeft {
    NSArray *core = self.coreBootstrapFiles;
    if (!onLeft) return core;
    NSMutableOrderedSet *files = [NSMutableOrderedSet orderedSetWithArray:core];
    for (NSString *file in core) {
        if (self.mirroredFiles[file]) [files addObject:self.mirroredFiles[file]];
    }
    return files.array;
}

static inline BOOL LCOrbitMotionUnboxRect(NSValue *val, CGRect *outR) {
    if (!val) return NO;
    CGRect r = CGRectZero;
    [val getValue:&r];
    if (r.size.width <= 0 || r.size.height <= 0) return NO;
    if (outR) *outR = r;
    return YES;
}

- (CGRect)resolvedViewBoxForOriginalFile:(NSString *)origFile
                              actualFile:(NSString *)actualFile
                                    mini:(BOOL)mini {
    CGRect r = CGRectZero;
    if (actualFile.length && LCOrbitMotionUnboxRect(self.fileViewBoxes[actualFile], &r)) return r;
    if (origFile.length && LCOrbitMotionUnboxRect(self.fileViewBoxes[origFile], &r)) return r;
    return mini ? self.miniViewBox : self.viewBox;
}

- (CGRect)resolvedHitBoxForOriginalFile:(NSString *)origFile
                             actualFile:(NSString *)actualFile
                             isSleeping:(BOOL)isSleeping {
    CGRect r = CGRectZero;
    if (actualFile.length && LCOrbitMotionUnboxRect(self.fileHitBoxes[actualFile], &r)) return r;
    if (origFile.length && LCOrbitMotionUnboxRect(self.fileHitBoxes[origFile], &r)) return r;
    if ((isSleeping || (actualFile && [self.sleepingHitboxFiles containsObject:actualFile]) ||
         (origFile && [self.sleepingHitboxFiles containsObject:origFile])) &&
        LCOrbitMotionUnboxRect(self.hitBoxes[@"sleeping"], &r)) return r;
    if (((actualFile && [self.wideHitboxFiles containsObject:actualFile]) ||
         (origFile && [self.wideHitboxFiles containsObject:origFile])) &&
        LCOrbitMotionUnboxRect(self.hitBoxes[@"wide"], &r)) return r;
    if (LCOrbitMotionUnboxRect(self.hitBoxes[@"default"], &r)) return r;
    return self.miniViewBox;
}

@end

typedef struct {
    double offsetPt;
    double delayMs;
    double durationMs;
} LCOrbitPetMotionResolvedPeekMotion;

static inline LCOrbitPetMotionResolvedPeekMotion LCOrbitPetMotionResolvePeekMotion(LCOrbitPetMotionSnapshot *snap,
                                                                     CGFloat canvasWidthPt,
                                                                     BOOL sleeping) {
    LCOrbitPetMotionResolvedPeekMotion m = {0, 0, 200.0};
    if (!snap || canvasWidthPt <= 0) return m;
    LCOrbitPetMotionPeekSpec wake = snap.peekSpec;
    LCOrbitPetMotionPeekSpec slp = snap.sleepPeekSpec;

    BOOL hasRatio = NO; double ratio = 0;
    if (sleeping && slp.hasOffsetRatio) { hasRatio = YES; ratio = slp.offsetRatio; }
    else if (wake.hasOffsetRatio) { hasRatio = YES; ratio = wake.offsetRatio; }

    double hiddenWidth = (double)canvasWidthPt * snap.miniOffsetRatio;
    if (hasRatio) {
        m.offsetPt = (double)canvasWidthPt * ratio;
    } else {
        m.offsetPt = 25.0;
    }
    if (m.offsetPt > hiddenWidth) m.offsetPt = hiddenWidth;
    if (m.offsetPt < 0.0) m.offsetPt = 0.0;

    if (sleeping && slp.hasDelayMs) m.delayMs = slp.delayMs;
    else if (wake.hasDelayMs) m.delayMs = wake.delayMs;
    else m.delayMs = 0.0;

    if (sleeping && slp.hasDurationMs) m.durationMs = slp.durationMs;
    else if (wake.hasDurationMs) m.durationMs = wake.durationMs;
    else m.durationMs = 200.0;
    return m;
}

static inline CGFloat LCOrbitMotionPixelAlign(CGFloat v, CGFloat scale) {
    if (scale <= 0.0) return v;
    return round(v * scale) / scale;
}

static inline CGFloat LCOrbitPetMotionMiniDockedCenterX(CGFloat leftEdge,
                                                 CGFloat rightEdge,
                                                 CGFloat canvasWidthPt,
                                                 double offsetRatio,
                                                 BOOL onLeft,
                                                 CGFloat screenScale) {
    CGFloat delta = canvasWidthPt * (CGFloat)(0.5 - offsetRatio);
    CGFloat raw = onLeft ? (leftEdge + delta) : (rightEdge - delta);
    return LCOrbitMotionPixelAlign(raw, screenScale);
}

static inline CGFloat LCOrbitPetMotionMiniPeekCenterX(CGFloat leftEdge,
                                               CGFloat rightEdge,
                                               CGFloat canvasWidthPt,
                                               double offsetRatio,
                                               double peekOffsetPt,
                                               BOOL onLeft,
                                               CGFloat screenScale) {
    CGFloat delta = canvasWidthPt * (CGFloat)(0.5 - offsetRatio);
    CGFloat base = onLeft ? (leftEdge + delta) : (rightEdge - delta);
    CGFloat raw = onLeft ? (base + (CGFloat)peekOffsetPt) : (base - (CGFloat)peekOffsetPt);
    return LCOrbitMotionPixelAlign(raw, screenScale);
}

static inline CGSize LCOrbitPetMotionCanvasSizeForViewBox(CGRect vb, CGFloat baseFloatSize, BOOL mini,
                                                   LCOrbitPetMotionSnapshot *snapshot, NSString *file,
                                                   CGPoint *centerOffset) {
    LCOrbitPetMotionLayoutSpec layout = snapshot.layout;
    BOOL normalized = NO;
    CGFloat reference = mini ? snapshot.miniViewBox.size.width : snapshot.viewBox.size.width;
    CGFloat unit = baseFloatSize / reference;
    if ((!mini || snapshot.miniUsesExpandedScale) && layout.hasContentBox) {
        CGFloat ratio = layout.hasVisibleHeightRatio ? layout.visibleHeightRatio : 0.58;
        NSNumber *scale = file ? snapshot.fileScales[file] : nil;
        CGFloat legacyUnit = baseFloatSize / 960.0;
        CGFloat normalizedUnit = baseFloatSize * ratio * (scale ? scale.doubleValue : 1.0) / layout.contentBox.size.height;
        normalized = normalizedUnit > legacyUnit;
        unit = MAX(legacyUnit, normalizedUnit);
    }
    unit = MIN(unit, 2.2 * baseFloatSize / MAX(vb.size.width, vb.size.height));
    CGSize size = CGSizeMake(MAX(16.0, vb.size.width * unit), MAX(16.0, vb.size.height * unit));
    if (centerOffset) {
        *centerOffset = CGPointZero;
        if (!mini && normalized) {
            CGFloat centerX = layout.hasCenterX ? layout.centerX : CGRectGetMidX(layout.contentBox);
            CGFloat baselineY = layout.hasBaselineY ? layout.baselineY : CGRectGetMaxY(layout.contentBox);
            CGFloat bottom = layout.hasBaselineBottomRatio ? layout.baselineBottomRatio : 0.05;
            CGFloat dx = (layout.centerXRatio - 0.5) * baseFloatSize + (CGRectGetMidX(vb) - centerX) * unit;
            CGFloat dy = (0.5 - bottom) * baseFloatSize + (CGRectGetMidY(vb) - baselineY) * unit;
            if (isfinite(dx) && isfinite(dy) && fabs(dx) <= baseFloatSize && fabs(dy) <= baseFloatSize)
                *centerOffset = CGPointMake(dx, dy);
        }
    }
    return size;
}

static inline CGRect LCOrbitPetMotionProjectHitRectInButton(CGRect buttonFrameInWindow,
                                                     CGRect windowBounds,
                                                     CGRect viewBox,
                                                     CGRect hitBox,
                                                     BOOL flipLeft,
                                                     CGFloat minTouchPt) {
    CGSize btnSize = buttonFrameInWindow.size;
    if (btnSize.width <= 0 || btnSize.height <= 0 || viewBox.size.width <= 0 || viewBox.size.height <= 0) {
        return CGRectMake(0, 0, btnSize.width, btnSize.height);
    }
    CGFloat relX = hitBox.origin.x - viewBox.origin.x;
    CGFloat relY = hitBox.origin.y - viewBox.origin.y;
    if (flipLeft) {
        relX = viewBox.size.width - relX - hitBox.size.width;
    }
    CGFloat sx = btnSize.width / viewBox.size.width;
    CGFloat sy = btnSize.height / viewBox.size.height;
    CGRect local = CGRectMake(relX * sx, relY * sy, hitBox.size.width * sx, hitBox.size.height * sy);
    CGRect inWin = CGRectOffset(local, buttonFrameInWindow.origin.x, buttonFrameInWindow.origin.y);
    CGRect vis = CGRectIntersection(inWin, windowBounds);
    if (CGRectIsNull(vis) || vis.size.width <= 0 || vis.size.height <= 0) {

        CGFloat y0 = MAX(windowBounds.origin.y, CGRectGetMidY(buttonFrameInWindow) - minTouchPt * 0.5);
        CGFloat x0 = (CGRectGetMidX(buttonFrameInWindow) < CGRectGetMidX(windowBounds))
                     ? windowBounds.origin.x : (CGRectGetMaxX(windowBounds) - minTouchPt);
        vis = CGRectMake(x0, y0, minTouchPt, minTouchPt);
    } else {

        if (vis.size.width < minTouchPt) {
            CGFloat need = minTouchPt - vis.size.width;
            BOOL atLeft = (CGRectGetMidX(buttonFrameInWindow) < CGRectGetMidX(windowBounds));
            if (atLeft) vis.size.width += need;
            else { vis.origin.x -= need; vis.size.width += need; }
        }
        if (vis.size.height < minTouchPt) {
            CGFloat need = minTouchPt - vis.size.height;
            vis.origin.y -= need * 0.5;
            vis.size.height += need;
        }

        vis = CGRectIntersection(vis, windowBounds);
    }
    return CGRectOffset(vis, -buttonFrameInWindow.origin.x, -buttonFrameInWindow.origin.y);
}

static inline NSString *LCOrbitPetMotionResolveAssetFile(LCOrbitPetMotionSnapshot *snap,
                                                  NSString *origFile,
                                                  BOOL onLeft,
                                                  BOOL mini,
                                                  BOOL (^isFileReady)(NSString *fileName),
                                                  BOOL *outUsedFallback) {
    if (outUsedFallback) *outUsedFallback = NO;
    if (!snap || !origFile.length) return nil;
    NSString *candidate = origFile;
    BOOL hasDeclaredMirror = NO;
    if (onLeft && snap.mirroredFiles[origFile].length) {
        candidate = snap.mirroredFiles[origFile];
        hasDeclaredMirror = YES;
    }
    if (!isFileReady || isFileReady(candidate)) return candidate;

    if (outUsedFallback) *outUsedFallback = YES;
    NSString *safeOrig = [snap primaryFileForState:(mini ? @"mini-idle" : @"idle") mini:mini];
    if (!safeOrig.length) return hasDeclaredMirror ? nil : origFile;
    NSString *safeCand = (onLeft && snap.mirroredFiles[safeOrig].length) ? snap.mirroredFiles[safeOrig] : safeOrig;
    if (!isFileReady || isFileReady(safeCand)) return safeCand;
    return isFileReady(safeOrig) ? safeOrig : nil;
}

typedef NS_ENUM(NSInteger, LCOrbitPetMotionPositionStage) {
    LCOrbitPetMotionPosExpanded = 0,
    LCOrbitPetMotionPosDragging,
    LCOrbitPetMotionPosCrabwalk,
    LCOrbitPetMotionPosEnteringMini,
    LCOrbitPetMotionPosDocked,
    LCOrbitPetMotionPosPeekWaitingMove,
    LCOrbitPetMotionPosPeekingOut,
    LCOrbitPetMotionPosPeekHolding,
    LCOrbitPetMotionPosPeekingBack,
    LCOrbitPetMotionPosExpanding
};

typedef NS_ENUM(NSInteger, LCOrbitPetMotionTaskKind) {
    LCOrbitPetMotionTaskIdle = 0,
    LCOrbitPetMotionTaskChecking,
    LCOrbitPetMotionTaskResultNewUpdate,
    LCOrbitPetMotionTaskResultNoUpdate,
    LCOrbitPetMotionTaskResultError
};

typedef NS_ENUM(NSInteger, LCOrbitPetMotionSleepStage) {
    LCOrbitPetMotionSleepAwake = 0,
    LCOrbitPetMotionSleepYawning,
    LCOrbitPetMotionSleepDozing,
    LCOrbitPetMotionSleepCollapsing,
    LCOrbitPetMotionSleepSleeping,
    LCOrbitPetMotionSleepWaking
};

@interface LCOrbitPetMotionDisplayDecision : NSObject
@property NSUInteger generation;
@property (copy) NSString *themeId;
@property (copy) NSString *themeVersion;
@property LCOrbitPetMotionPositionStage positionStage;
@property LCOrbitPetMotionTaskKind taskKind;
@property LCOrbitPetMotionSleepStage sleepStage;
@property BOOL miniMode;
@property BOOL onLeft;
@property BOOL imageMirrored;
@property BOOL showErrorIndicator;
@property BOOL usedFallbackAsset;
@property (copy) NSString *logicalState;
@property (copy) NSString *originalFile;
@property (copy) NSString *actualFile;
@property CGFloat targetCenterX;
@property CGFloat positionAnimDurationSec;
@property BOOL animatePosition;
@property CGRect viewBox;
@property CGRect hitBox;
@property CGSize canvasSizePt;
@property CGPoint canvasCenterOffsetPt;
@property CGFloat alpha;
@property double nextDeadlineMs;
@end
@implementation LCOrbitPetMotionDisplayDecision @end

@interface LCOrbitPetMotionStateMachine : NSObject {
    double _lastInteractMs, _dockDeadlineMs, _stageMoveStartMs, _stageMoveEndMs, _clipEndMs;
    NSString *_activityFrequency, *_visualFile, *_requestedFile, *_lastActivityFile;
    double _activityAtMs, _activityAfterPeekMs, _visualEndMs, _reactionDurationMs;
    double _minDisplayUntilMs, _autoReturnAtMs, _sleepStageEndMs, _periodicPeekAtMs, _dockDelayMs;
    BOOL _periodicPeekActive, _inBackground, _peekWasSleeping, _peekClipFinished;
    BOOL _hasPendingBatch, _pendingHasNew, _pendingHadError, _onLeft, _holdingPeek, _hasErrorHint, _periodicPeekEnabled;
    NSUInteger _pendingBatchId, _generation, _lastConsumedBatchId;
    LCOrbitPetMotionSnapshot *_snapshot;
    LCOrbitPetMotionPositionStage _positionStage;
    LCOrbitPetMotionTaskKind _taskKind;
    LCOrbitPetMotionSleepStage _sleepStage;
    CGRect _windowBounds;
    CGFloat _leftEdge, _rightEdge, _screenScale, _floatSizePt, _dockAlpha;
    CGFloat _expandedCenterX;
    BOOL _freeExpanded;
    BOOL (^_assetReadyLookup)(NSString *);
    double (^_clipDurationMsLookup)(NSString *);
}
@property (readonly) LCOrbitPetMotionSnapshot *snapshot;
@property (readonly) NSUInteger generation;
@property (readonly) LCOrbitPetMotionPositionStage positionStage;
@property (readonly) LCOrbitPetMotionTaskKind taskKind;
@property (readonly) LCOrbitPetMotionSleepStage sleepStage;
@property (readonly) BOOL onLeft;
@property (readonly) BOOL holdingPeek;
@property (readonly) NSUInteger lastConsumedBatchId;
@property (readonly) BOOL hasErrorHint;

@property CGRect windowBounds;
@property CGFloat leftEdge;
@property CGFloat rightEdge;
@property CGFloat screenScale;
@property CGFloat floatSizePt;
@property CGFloat dockAlpha;
@property double dockDelayMs;
@property BOOL periodicPeekEnabled;
@property double periodicPeekIntervalMs;

@property (copy) BOOL (^assetReadyLookup)(NSString *fileName);
@property (copy) double (^clipDurationMsLookup)(NSString *fileName);

- (instancetype)initWithSnapshot:(LCOrbitPetMotionSnapshot *)snapshot nowMs:(double)nowMs;
- (void)replaceSnapshot:(LCOrbitPetMotionSnapshot *)snapshot nowMs:(double)nowMs;
- (void)setActivityFrequency:(NSString *)frequency;
- (NSTimeInterval)playReaction:(NSString *)name;

- (LCOrbitPetMotionDisplayDecision *)beginDragOnLeft:(BOOL)onLeft nowMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)endDragToLeft:(BOOL)onLeft alreadyNearEdge:(BOOL)nearEdge nowMs:(double)nowMs;

- (LCOrbitPetMotionDisplayDecision *)endDragAtCenterX:(CGFloat)centerX nearEdge:(BOOL)nearEdge nowMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)tapAtMs:(double)nowMs didOpenSettings:(BOOL *)outOpenSettings;
- (LCOrbitPetMotionDisplayDecision *)beginHoldPeekAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)endHoldPeekAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)enterMiniNowAtMs:(double)nowMs skipCrabwalk:(BOOL)skipCrabwalk;
- (LCOrbitPetMotionDisplayDecision *)expandFromMiniAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)dockOnEnterAtMs:(double)nowMs;

- (void)_bumpGeneration;
- (BOOL)_isMiniPosition;
- (BOOL)_isInTransition;
- (double)_clipOneShotDurationMsForFile:(NSString *)origFile fallbackMs:(double)fb;
- (void)_scheduleDockFromMs:(double)nowMs;
- (void)_schedulePeriodicPeekFromMs:(double)nowMs;
- (void)_cancelPeekTimers;
- (void)_wakeIfSleepingAtMs:(double)nowMs playWake:(BOOL)playWake;
- (void)_consumePendingBatchIfReadyAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)_startMiniEnterClipAtMs:(double)nowMs;
@end

@interface LCOrbitPetMotionStateMachine (LCOrbitMotionTimeline)
- (double)_activityDelayMsFirst:(BOOL)first;
- (LCOrbitPetMotionDisplayDecision *)currentDecisionAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)advanceToMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)setChecking:(BOOL)checking nowMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)noteCheckBatch:(NSUInteger)batchId
                               hasNewUpdates:(BOOL)hasNewUpdates
                                    hadError:(BOOL)hadError
                               stillChecking:(BOOL)stillChecking
                                       nowMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)enterBackgroundAtMs:(double)nowMs;
- (LCOrbitPetMotionDisplayDecision *)enterForegroundAtMs:(double)nowMs isChecking:(BOOL)checking;
@end

@implementation LCOrbitPetMotionStateMachine

- (instancetype)initWithSnapshot:(LCOrbitPetMotionSnapshot *)snapshot nowMs:(double)nowMs {
    if ((self = [super init])) {
        _snapshot = snapshot;
        _generation = 1;
        _positionStage = LCOrbitPetMotionPosExpanded;
        _taskKind = LCOrbitPetMotionTaskIdle;
        _sleepStage = LCOrbitPetMotionSleepAwake;
        _onLeft = NO;
        _windowBounds = CGRectMake(0, 0, 390, 844);
        _leftEdge = 0;
        _rightEdge = 390;
        _screenScale = 3.0;
        _floatSizePt = 56.0;
        _dockAlpha = 0.35;
        _dockDelayMs = 3000.0;
        _periodicPeekEnabled = NO;
        _activityFrequency = @"high";
        if (snapshot.activityStates.count || snapshot.idleAnimations.count)
            _activityAtMs = nowMs + [self _activityDelayMsFirst:YES];
        _lastInteractMs = nowMs;
        _freeExpanded = NO;
        _expandedCenterX = 0;
        [self _scheduleDockFromMs:nowMs];
    }
    return self;
}

- (void)_bumpGeneration {
    _generation++;
    _visualFile = nil;
    _activityAtMs = _visualEndMs = _reactionDurationMs = 0;
    _requestedFile = nil;
}

- (void)setActivityFrequency:(NSString *)frequency {
    if (![@[@"low", @"medium", @"high"] containsObject:frequency]) frequency = @"high";
    if ([_activityFrequency isEqualToString:frequency]) return;
    _activityFrequency = [frequency copy];
    _activityAtMs = _activityAfterPeekMs = 0;
}

- (BOOL)_canDisplayFile:(NSString *)file {
    NSString *candidate = _onLeft ? (_snapshot.mirroredFiles[file] ?: file) : file;
    return !_assetReadyLookup || _assetReadyLookup(candidate);
}

- (NSTimeInterval)playReaction:(NSString *)name {
    if (_inBackground || _positionStage != LCOrbitPetMotionPosExpanded ||
        _taskKind != LCOrbitPetMotionTaskIdle || _sleepStage != LCOrbitPetMotionSleepAwake ||
        !name.length || [name isEqualToString:@"drag"]) return 0;
    NSArray *files = _snapshot.reactionFiles[name] ?: _snapshot.states[name];
    if (!files.count) return 0;
    NSUInteger start = arc4random_uniform((uint32_t)files.count);
    NSString *selected = nil;
    for (NSUInteger index = 0; index < files.count; index++) {
        NSString *file = files[(start + index) % files.count];
        if ([self _canDisplayFile:file]) {
            selected = file;
            break;
        }
    }
    if (!selected) return 0;
    [self _bumpGeneration];
    _visualFile = selected;
    NSString *candidate = _onLeft ? (_snapshot.mirroredFiles[_visualFile] ?: _visualFile) : _visualFile;
    _reactionDurationMs = (_snapshot.reactionDurationsMs[name] ?: _snapshot.autoReturnMs[name]).doubleValue;
    if (_reactionDurationMs <= 0) {
        _reactionDurationMs = [self _clipOneShotDurationMsForFile:candidate fallbackMs:3000];
    }
    return _reactionDurationMs / 1000.0;
}

- (void)replaceSnapshot:(LCOrbitPetMotionSnapshot *)snapshot nowMs:(double)nowMs {
    if (!snapshot) return;
    _snapshot = snapshot;
    _lastActivityFile = nil;
    [self _bumpGeneration];
    _lastInteractMs = nowMs;
    _stageMoveStartMs = 0; _stageMoveEndMs = 0; _clipEndMs = 0;
    _freeExpanded = NO;
    _expandedCenterX = 0;
    _minDisplayUntilMs = 0; _autoReturnAtMs = 0; _sleepStageEndMs = 0;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    _sleepStage = LCOrbitPetMotionSleepAwake;
    _hasErrorHint = NO;
    if (_taskKind != LCOrbitPetMotionTaskChecking) _taskKind = LCOrbitPetMotionTaskIdle;
    if ([self _isMiniPosition]) _positionStage = LCOrbitPetMotionPosDocked;
    else _positionStage = LCOrbitPetMotionPosExpanded;
    [self _scheduleDockFromMs:nowMs];
    [self _consumePendingBatchIfReadyAtMs:nowMs];
}

- (BOOL)_isMiniPosition {
    return _positionStage == LCOrbitPetMotionPosEnteringMini ||
           _positionStage == LCOrbitPetMotionPosDocked ||
           _positionStage == LCOrbitPetMotionPosPeekWaitingMove ||
           _positionStage == LCOrbitPetMotionPosPeekingOut ||
           _positionStage == LCOrbitPetMotionPosPeekHolding ||
           _positionStage == LCOrbitPetMotionPosPeekingBack;
}

- (BOOL)_isInTransition {
    return _positionStage == LCOrbitPetMotionPosDragging ||
           _positionStage == LCOrbitPetMotionPosCrabwalk ||
           _positionStage == LCOrbitPetMotionPosEnteringMini ||
           _positionStage == LCOrbitPetMotionPosExpanding;
}

- (double)_clipOneShotDurationMsForFile:(NSString *)origFile fallbackMs:(double)fb {
    if (origFile.length && self.clipDurationMsLookup) {
        double d = self.clipDurationMsLookup(origFile);
        if (d > 50.0) return d;
    }
    return fb;
}

- (void)_scheduleDockFromMs:(double)nowMs {
    if (_snapshot.miniSupported && _dockDelayMs > 0.0 && _positionStage == LCOrbitPetMotionPosExpanded && !_inBackground && !_freeExpanded) {
        _dockDeadlineMs = nowMs + _dockDelayMs;
    } else {
        _dockDeadlineMs = 0.0;
    }
}

- (void)_schedulePeriodicPeekFromMs:(double)nowMs {
    if (_periodicPeekEnabled && _positionStage == LCOrbitPetMotionPosDocked &&
        _taskKind == LCOrbitPetMotionTaskIdle && _sleepStage == LCOrbitPetMotionSleepAwake && !_inBackground) {
        _periodicPeekAtMs = nowMs + (_periodicPeekIntervalMs >= 1000.0 ? _periodicPeekIntervalMs : 5000.0);
    } else {
        _periodicPeekAtMs = 0.0;
    }
}

- (void)_cancelPeekTimers {
    _activityAfterPeekMs = 0;
    _stageMoveStartMs = 0;
    _stageMoveEndMs = 0;
    _clipEndMs = 0;
    _periodicPeekAtMs = 0;
    _periodicPeekActive = NO;
    _peekClipFinished = NO;
}

- (void)_wakeIfSleepingAtMs:(double)nowMs playWake:(BOOL)playWake {
    if (_sleepStage == LCOrbitPetMotionSleepAwake) return;
    _sleepStageEndMs = 0;
    if (playWake && ![self _isMiniPosition] && [_snapshot primaryFileForState:@"waking" mini:NO]) {
        _sleepStage = LCOrbitPetMotionSleepWaking;
        _sleepStageEndMs = nowMs + (_snapshot.wakeDurationMs > 0 ? _snapshot.wakeDurationMs : 5000.0);
    } else {
        _sleepStage = LCOrbitPetMotionSleepAwake;
    }
}

- (void)_applyResultTask:(LCOrbitPetMotionTaskKind)kind hadError:(BOOL)hadError nowMs:(double)nowMs {
    _taskKind = kind;
    _hasErrorHint = hadError;
    [self _wakeIfSleepingAtMs:nowMs playWake:NO];
    BOOL mini = [self _isMiniPosition];
    NSString *st = nil;
    if (mini) {
        st = (kind == LCOrbitPetMotionTaskResultNoUpdate) ? @"mini-happy" : @"mini-alert";
    } else {
        if (kind == LCOrbitPetMotionTaskResultNewUpdate) st = @"notification";
        else if (kind == LCOrbitPetMotionTaskResultNoUpdate) st = @"attention";
        else st = @"error";
    }
    NSDictionary<NSString *, NSNumber *> *minMap = mini ? _snapshot.miniMinDisplayMs : _snapshot.minDisplayMs;
    NSDictionary<NSString *, NSNumber *> *retMap = mini ? _snapshot.miniAutoReturnMs : _snapshot.autoReturnMs;
    NSNumber *minNum = minMap[st];
    NSNumber *retNum = retMap[st];
    double minMs = minNum ? minNum.doubleValue : 0.0;
    double retMs = 0.0;
    if (retNum) {
        retMs = retNum.doubleValue;
    } else {
        NSString *f = [_snapshot primaryFileForState:st mini:mini];
        retMs = [self _clipOneShotDurationMsForFile:f fallbackMs:3500.0];
    }

    double holdMs = fmax(minMs, retMs);
    _minDisplayUntilMs = minMs > 0 ? (nowMs + minMs) : 0.0;
    _autoReturnAtMs = holdMs > 0 ? (nowMs + holdMs) : (nowMs + 3500.0);
}

- (void)_consumePendingBatchIfReadyAtMs:(double)nowMs {
    if (!_hasPendingBatch) return;
    if (_taskKind == LCOrbitPetMotionTaskChecking) return;
    if ([self _isInTransition]) return;
    NSUInteger bid = _pendingBatchId;
    BOOL hasNew = _pendingHasNew;
    BOOL err = _pendingHadError;
    _hasPendingBatch = NO;
    if (bid != 0 && bid == _lastConsumedBatchId) return;
    if (bid != 0) _lastConsumedBatchId = bid;

    LCOrbitPetMotionTaskKind kind = err ? LCOrbitPetMotionTaskResultError
                                 : (hasNew ? LCOrbitPetMotionTaskResultNewUpdate : LCOrbitPetMotionTaskResultNoUpdate);
    [self _bumpGeneration];
    [self _applyResultTask:kind hadError:err nowMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)beginDragOnLeft:(BOOL)onLeft nowMs:(double)nowMs {
    [self _bumpGeneration];
    _onLeft = onLeft;
    _lastInteractMs = nowMs;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    _dockDeadlineMs = 0;
    [self _wakeIfSleepingAtMs:nowMs playWake:NO];

    if (_taskKind != LCOrbitPetMotionTaskChecking) {
        _taskKind = LCOrbitPetMotionTaskIdle;
        _minDisplayUntilMs = 0;
        _autoReturnAtMs = 0;
    }
    _positionStage = LCOrbitPetMotionPosDragging;
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)endDragToLeft:(BOOL)onLeft alreadyNearEdge:(BOOL)nearEdge nowMs:(double)nowMs {
    [self _bumpGeneration];
    _onLeft = onLeft;
    _lastInteractMs = nowMs;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    _positionStage = LCOrbitPetMotionPosExpanded;
    _freeExpanded = NO;
    _expandedCenterX = 0;
    [self _scheduleDockFromMs:nowMs];
    [self _consumePendingBatchIfReadyAtMs:nowMs];
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)endDragAtCenterX:(CGFloat)centerX nearEdge:(BOOL)nearEdge nowMs:(double)nowMs {
    [self _bumpGeneration];
    _lastInteractMs = nowMs;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    [self _wakeIfSleepingAtMs:nowMs playWake:NO];
    _positionStage = LCOrbitPetMotionPosExpanded;
    CGFloat mid = (_leftEdge + _rightEdge) * 0.5;
    _onLeft = centerX < mid;
    if (nearEdge) {

        _freeExpanded = NO;
        _expandedCenterX = 0;
        [self _scheduleDockFromMs:nowMs];
    } else {

        _freeExpanded = YES;
        _expandedCenterX = centerX;
        _dockDeadlineMs = 0;
    }
    [self _consumePendingBatchIfReadyAtMs:nowMs];
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)tapAtMs:(double)nowMs didOpenSettings:(BOOL *)outOpenSettings {
    if (outOpenSettings) *outOpenSettings = NO;
    if (_positionStage == LCOrbitPetMotionPosExpanding) {

        if (outOpenSettings) *outOpenSettings = YES;
        return [self currentDecisionAtMs:nowMs];
    }
    _lastInteractMs = nowMs;
    if ([self _isMiniPosition] || _positionStage == LCOrbitPetMotionPosCrabwalk) {

        if (outOpenSettings) *outOpenSettings = YES;
        return [self expandFromMiniAtMs:nowMs];
    }
    [self _bumpGeneration];
    [self _wakeIfSleepingAtMs:nowMs playWake:YES];
    [self _scheduleDockFromMs:nowMs];
    if (outOpenSettings) *outOpenSettings = YES;
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)expandFromMiniAtMs:(double)nowMs {
    if (![self _isMiniPosition] && _positionStage != LCOrbitPetMotionPosCrabwalk) {
        return [self currentDecisionAtMs:nowMs];
    }
    [self _bumpGeneration];
    _lastInteractMs = nowMs;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    [self _wakeIfSleepingAtMs:nowMs playWake:NO];
    _positionStage = LCOrbitPetMotionPosExpanding;
    _dockDeadlineMs = 0;
    _freeExpanded = NO;
    _expandedCenterX = 0;
    _stageMoveStartMs = nowMs;
    _stageMoveEndMs = nowMs + 280.0;
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)enterMiniNowAtMs:(double)nowMs skipCrabwalk:(BOOL)skipCrabwalk {
    if (!_snapshot.miniSupported || [self _isMiniPosition] || _positionStage == LCOrbitPetMotionPosDragging ||
        _positionStage == LCOrbitPetMotionPosExpanding) {
        return [self currentDecisionAtMs:nowMs];
    }
    [self _bumpGeneration];
    _dockDeadlineMs = 0;
    _freeExpanded = NO;
    _expandedCenterX = 0;
    _holdingPeek = NO;
    [self _cancelPeekTimers];

    if (!skipCrabwalk && [_snapshot primaryFileForState:@"mini-crabwalk" mini:YES]) {
        _positionStage = LCOrbitPetMotionPosCrabwalk;
        NSString *cw = [_snapshot primaryFileForState:@"mini-crabwalk" mini:YES];
        _clipEndMs = nowMs + fmin(650.0, [self _clipOneShotDurationMsForFile:cw fallbackMs:450.0]);
        return [self currentDecisionAtMs:nowMs];
    }
    return [self _startMiniEnterClipAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)dockOnEnterAtMs:(double)nowMs {
    if (!_snapshot.miniSupported || _positionStage == LCOrbitPetMotionPosDragging) {
        return [self currentDecisionAtMs:nowMs];
    }
    [self _bumpGeneration];
    _dockDeadlineMs = 0;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    _stageMoveStartMs = _stageMoveEndMs = 0;
    _clipEndMs = 0;
    _freeExpanded = NO;
    _expandedCenterX = 0;
    _sleepStage = LCOrbitPetMotionSleepAwake;
    _sleepStageEndMs = 0;
    _positionStage = LCOrbitPetMotionPosDocked;
    [self _schedulePeriodicPeekFromMs:nowMs];
    [self _consumePendingBatchIfReadyAtMs:nowMs];
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)_startMiniEnterClipAtMs:(double)nowMs {
    BOOL sleeping = (_sleepStage == LCOrbitPetMotionSleepSleeping || _sleepStage == LCOrbitPetMotionSleepCollapsing);
    if (sleeping) {
        _sleepStage = LCOrbitPetMotionSleepSleeping;
        _sleepStageEndMs = 0;
    } else if (_sleepStage != LCOrbitPetMotionSleepAwake) {
        _sleepStage = LCOrbitPetMotionSleepAwake;
        _sleepStageEndMs = 0;
    }
    NSString *enterState = (sleeping && [_snapshot primaryFileForState:@"mini-enter-sleep" mini:YES])
                           ? @"mini-enter-sleep" : @"mini-enter";
    NSString *enterFile = [_snapshot primaryFileForState:enterState mini:YES];
    BOOL enterReady = enterFile && (!self.assetReadyLookup || self.assetReadyLookup(enterFile));

    _positionStage = LCOrbitPetMotionPosEnteringMini;
    _stageMoveStartMs = nowMs;
    _stageMoveEndMs = nowMs + 280.0;
    double dur = enterReady ? [self _clipOneShotDurationMsForFile:enterFile fallbackMs:1200.0] : 0;
    _clipEndMs = nowMs + fmax(280.0, dur);
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)beginHoldPeekAtMs:(double)nowMs {
    if (_positionStage == LCOrbitPetMotionPosExpanded && _visualFile) {
        [self _bumpGeneration];
        _lastInteractMs = nowMs;
        [self _scheduleDockFromMs:nowMs];
    }

    if (![self _isMiniPosition] || _positionStage == LCOrbitPetMotionPosEnteringMini) {
        return [self currentDecisionAtMs:nowMs];
    }
    if (_holdingPeek) return [self currentDecisionAtMs:nowMs];
    [self _bumpGeneration];
    _holdingPeek = YES;
    _periodicPeekActive = NO;
    _periodicPeekAtMs = 0;

    BOOL sleeping = (_sleepStage == LCOrbitPetMotionSleepSleeping);
    _peekWasSleeping = sleeping;
    _peekClipFinished = NO;
    if (!sleeping) {
        _lastInteractMs = nowMs;

        if (_taskKind != LCOrbitPetMotionTaskChecking) {
            _taskKind = LCOrbitPetMotionTaskIdle;
            _minDisplayUntilMs = 0;
            _autoReturnAtMs = 0;
        }
    }

    CGSize miniSz = LCOrbitPetMotionCanvasSizeForViewBox(_snapshot.miniViewBox, _floatSizePt, YES, _snapshot, nil, NULL);
    LCOrbitPetMotionResolvedPeekMotion motion = LCOrbitPetMotionResolvePeekMotion(_snapshot, miniSz.width, sleeping);

    if (!sleeping) {
        NSNumber *ar = _snapshot.miniAutoReturnMs[@"mini-peek"];
        if (ar) {
            _clipEndMs = nowMs + ar.doubleValue;
        } else {
            NSString *pf = [_snapshot primaryFileForState:@"mini-peek" mini:YES];
            _clipEndMs = nowMs + [self _clipOneShotDurationMsForFile:pf fallbackMs:1500.0];
        }
    } else {
        NSString *spf = [_snapshot primaryFileForState:@"mini-sleep-peek" mini:YES];
        if (spf) {
            NSNumber *ar = _snapshot.miniAutoReturnMs[@"mini-sleep-peek"];
            _clipEndMs = ar ? (nowMs + ar.doubleValue) : 0.0;
        } else {
            _clipEndMs = 0.0;
        }
    }

    if (motion.delayMs > 0.0) {
        _positionStage = LCOrbitPetMotionPosPeekWaitingMove;
        _stageMoveStartMs = nowMs + motion.delayMs;
        _stageMoveEndMs = _stageMoveStartMs + motion.durationMs;
    } else {
        _positionStage = motion.durationMs > 0.0 ? LCOrbitPetMotionPosPeekingOut : LCOrbitPetMotionPosPeekHolding;
        _stageMoveStartMs = nowMs;
        _stageMoveEndMs = nowMs + motion.durationMs;
    }
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)endHoldPeekAtMs:(double)nowMs {
    if (!_holdingPeek && !_periodicPeekActive) return [self currentDecisionAtMs:nowMs];
    [self _bumpGeneration];
    BOOL wasWaiting = (_positionStage == LCOrbitPetMotionPosPeekWaitingMove);
    _holdingPeek = NO;
    _periodicPeekActive = NO;
    _clipEndMs = 0;
    _peekClipFinished = NO;
    if (!_peekWasSleeping && !_activityAfterPeekMs) _lastInteractMs = nowMs;

    if (wasWaiting) {

        _stageMoveStartMs = 0;
        _stageMoveEndMs = 0;
        _positionStage = LCOrbitPetMotionPosDocked;
        [self _schedulePeriodicPeekFromMs:nowMs];
        return [self currentDecisionAtMs:nowMs];
    }

    CGSize miniSz = LCOrbitPetMotionCanvasSizeForViewBox(_snapshot.miniViewBox, _floatSizePt, YES, _snapshot, nil, NULL);
    LCOrbitPetMotionResolvedPeekMotion motion = LCOrbitPetMotionResolvePeekMotion(_snapshot, miniSz.width, _peekWasSleeping);
    double backDur = motion.durationMs > 0.0 ? motion.durationMs : 200.0;
    _positionStage = LCOrbitPetMotionPosPeekingBack;
    _stageMoveStartMs = nowMs;
    _stageMoveEndMs = nowMs + backDur;
    return [self currentDecisionAtMs:nowMs];
}

@end

@implementation LCOrbitPetMotionStateMachine (LCOrbitMotionTimeline)

- (double)_activityDelayMsFirst:(BOOL)first {
    if ([_activityFrequency isEqualToString:@"low"]) {
        return first ? 30000 + arc4random_uniform(15000) : 120000 + arc4random_uniform(60000);
    }
    if ([_activityFrequency isEqualToString:@"medium"]) {
        return first ? 20000 + arc4random_uniform(10000) : 60000 + arc4random_uniform(40000);
    }
    if (_positionStage == LCOrbitPetMotionPosDocked) return 6000 + arc4random_uniform(6000);
    return first ? 2000 + arc4random_uniform(2000) : 5000 + arc4random_uniform(5000);
}

- (void)_updateIdleVisualAtMs:(double)nowMs {
    BOOL docked = _positionStage == LCOrbitPetMotionPosDocked;
    if (_inBackground || _taskKind != LCOrbitPetMotionTaskIdle || _sleepStage != LCOrbitPetMotionSleepAwake ||
        (!docked && _positionStage != LCOrbitPetMotionPosExpanded)) return;
    if (docked && _periodicPeekEnabled && !_periodicPeekAtMs) [self _schedulePeriodicPeekFromMs:nowMs];
    if (_reactionDurationMs > 0 && !_visualEndMs) {
        _lastInteractMs = nowMs;
        _visualEndMs = nowMs + _reactionDurationMs;
        [self _scheduleDockFromMs:nowMs];
        if (_dockDeadlineMs > 0) _dockDeadlineMs = fmax(_dockDeadlineMs, _visualEndMs);
    }
    if (_visualEndMs > nowMs) return;
    if (_visualFile) {
        BOOL reaction = _reactionDurationMs > 0;
        [self _bumpGeneration];
        _activityAtMs = nowMs + [self _activityDelayMsFirst:reaction];
    }
    NSArray *states = docked ? _snapshot.miniActivityStates : _snapshot.activityStates;
    NSArray *idleAnimations = docked ? nil : _snapshot.idleAnimations;
    if (!states.count && !idleAnimations.count) return;
    if (!_activityAtMs) _activityAtMs = nowMs + [self _activityDelayMsFirst:YES];
    if (nowMs < _activityAtMs) return;

    NSMutableDictionary<NSString *, NSNumber *> *choices = [NSMutableDictionary dictionary];
    for (NSString *state in states) {
        NSNumber *duration = (docked ? _snapshot.miniAutoReturnMs : _snapshot.autoReturnMs)[state];
        for (NSString *file in (docked ? _snapshot.miniStates : _snapshot.states)[state]) {
            if ([self _canDisplayFile:file]) choices[file] = duration ?: @0;
        }
    }
    for (NSDictionary *animation in idleAnimations) {
        if ([self _canDisplayFile:animation[@"file"]]) choices[animation[@"file"]] = animation[@"duration"];
    }
    NSString *rest = [_snapshot primaryFileForState:docked ? @"mini-idle" : @"idle" mini:docked];
    if (rest) [choices removeObjectForKey:rest];
    if (choices.count > 1 && _lastActivityFile) [choices removeObjectForKey:_lastActivityFile];
    if (!choices.count) {
        _activityAtMs = 0;
        return;
    }
    NSString *selected = choices.allKeys[arc4random_uniform((uint32_t)choices.count)];
    [self _bumpGeneration];
    _lastActivityFile = _visualFile = selected;
    double duration = choices[selected].doubleValue;
    if (duration <= 0) duration = [self _clipOneShotDurationMsForFile:selected fallbackMs:3000];
    _visualEndMs = nowMs + fmin(8000, fmax(300, duration));
}

- (LCOrbitPetMotionDisplayDecision *)setChecking:(BOOL)checking nowMs:(double)nowMs {
    if (checking) {
        if (_taskKind != LCOrbitPetMotionTaskChecking) {
            [self _bumpGeneration];
            _taskKind = LCOrbitPetMotionTaskChecking;
            _minDisplayUntilMs = 0;
            _autoReturnAtMs = 0;

            [self _wakeIfSleepingAtMs:nowMs playWake:NO];
            if (_holdingPeek || _periodicPeekActive ||
                _positionStage == LCOrbitPetMotionPosPeekWaitingMove ||
                _positionStage == LCOrbitPetMotionPosPeekingOut ||
                _positionStage == LCOrbitPetMotionPosPeekHolding) {
                _holdingPeek = NO;
                [self _cancelPeekTimers];
                if ([self _isMiniPosition]) _positionStage = LCOrbitPetMotionPosDocked;
            }
            _lastInteractMs = nowMs;
        }
    } else {
        if (_taskKind == LCOrbitPetMotionTaskChecking) {
            [self _bumpGeneration];
            _taskKind = LCOrbitPetMotionTaskIdle;
            [self _consumePendingBatchIfReadyAtMs:nowMs];
        }
    }
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)noteCheckBatch:(NSUInteger)batchId
                               hasNewUpdates:(BOOL)hasNewUpdates
                                    hadError:(BOOL)hadError
                               stillChecking:(BOOL)stillChecking
                                       nowMs:(double)nowMs {
    if (batchId != 0 && batchId == _lastConsumedBatchId) {
        return [self currentDecisionAtMs:nowMs];
    }
    _hasPendingBatch = YES;
    _pendingBatchId = batchId;
    _pendingHasNew = hasNewUpdates;
    _pendingHadError = hadError;
    if (!stillChecking) {
        if (_taskKind == LCOrbitPetMotionTaskChecking) _taskKind = LCOrbitPetMotionTaskIdle;
        [self _consumePendingBatchIfReadyAtMs:nowMs];
    }
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)enterBackgroundAtMs:(double)nowMs {
    [self _bumpGeneration];
    _inBackground = YES;
    _holdingPeek = NO;
    [self _cancelPeekTimers];
    _dockDeadlineMs = 0;
    if (_positionStage == LCOrbitPetMotionPosDragging || _positionStage == LCOrbitPetMotionPosExpanding) {
        _positionStage = LCOrbitPetMotionPosExpanded;
    } else if ([self _isMiniPosition] || _positionStage == LCOrbitPetMotionPosCrabwalk) {
        _positionStage = LCOrbitPetMotionPosDocked;
    }
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)enterForegroundAtMs:(double)nowMs isChecking:(BOOL)checking {
    [self _bumpGeneration];
    _inBackground = NO;

    if (checking) {
        _taskKind = LCOrbitPetMotionTaskChecking;
        [self _wakeIfSleepingAtMs:nowMs playWake:NO];
    } else if (_taskKind == LCOrbitPetMotionTaskChecking) {
        _taskKind = LCOrbitPetMotionTaskIdle;
    }
    [self _consumePendingBatchIfReadyAtMs:nowMs];
    if (_positionStage == LCOrbitPetMotionPosExpanded) {
        _lastInteractMs = nowMs;
        [self _scheduleDockFromMs:nowMs];
    } else if (_positionStage == LCOrbitPetMotionPosDocked) {
        [self _schedulePeriodicPeekFromMs:nowMs];
    }
    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)advanceToMs:(double)nowMs {
    if (_inBackground) return [self currentDecisionAtMs:nowMs];

    if (_positionStage == LCOrbitPetMotionPosExpanding && _stageMoveEndMs > 0 && nowMs >= _stageMoveEndMs) {
        [self _bumpGeneration];
        _stageMoveStartMs = _stageMoveEndMs = 0;
        _positionStage = LCOrbitPetMotionPosExpanded;
        [self _scheduleDockFromMs:nowMs];
        [self _consumePendingBatchIfReadyAtMs:nowMs];
    }
    if (_positionStage == LCOrbitPetMotionPosCrabwalk && _clipEndMs > 0 && nowMs >= _clipEndMs) {
        [self _bumpGeneration];
        _clipEndMs = 0;
        [self _startMiniEnterClipAtMs:nowMs];
    }
    if (_positionStage == LCOrbitPetMotionPosEnteringMini && _clipEndMs > 0 && nowMs >= _clipEndMs) {
        [self _bumpGeneration];
        _clipEndMs = 0;
        _stageMoveEndMs = 0;
        _positionStage = LCOrbitPetMotionPosDocked;
        [self _consumePendingBatchIfReadyAtMs:nowMs];
        [self _schedulePeriodicPeekFromMs:nowMs];
    }
    if (_positionStage == LCOrbitPetMotionPosPeekWaitingMove && _stageMoveStartMs > 0 && nowMs >= _stageMoveStartMs) {
        if (_holdingPeek || _periodicPeekActive) {
            [self _bumpGeneration];
            _positionStage = (_stageMoveEndMs > nowMs) ? LCOrbitPetMotionPosPeekingOut : LCOrbitPetMotionPosPeekHolding;
        }
    }
    if (_positionStage == LCOrbitPetMotionPosPeekingOut && _stageMoveEndMs > 0 && nowMs >= _stageMoveEndMs) {
        if (_holdingPeek || _periodicPeekActive) {
            [self _bumpGeneration];
            _positionStage = LCOrbitPetMotionPosPeekHolding;
        }
    }

    if ((_positionStage == LCOrbitPetMotionPosPeekWaitingMove ||
         _positionStage == LCOrbitPetMotionPosPeekingOut ||
         _positionStage == LCOrbitPetMotionPosPeekHolding) &&
        !_peekClipFinished && _clipEndMs > 0 && nowMs >= _clipEndMs) {
        [self _bumpGeneration];
        _peekClipFinished = YES;
        _clipEndMs = 0;
        if (_periodicPeekActive && !_holdingPeek) {
            return [self endHoldPeekAtMs:nowMs];
        }
    }
    if (_positionStage == LCOrbitPetMotionPosPeekingBack && _stageMoveEndMs > 0 && nowMs >= _stageMoveEndMs) {
        [self _bumpGeneration];
        _activityAtMs = _activityAfterPeekMs;
        _activityAfterPeekMs = 0;
        _stageMoveStartMs = 0;
        _stageMoveEndMs = 0;
        _positionStage = LCOrbitPetMotionPosDocked;
        [self _consumePendingBatchIfReadyAtMs:nowMs];
        [self _schedulePeriodicPeekFromMs:nowMs];
    }

    if ((_taskKind == LCOrbitPetMotionTaskResultNewUpdate ||
         _taskKind == LCOrbitPetMotionTaskResultNoUpdate ||
         _taskKind == LCOrbitPetMotionTaskResultError) &&
        _autoReturnAtMs > 0 && nowMs >= _autoReturnAtMs &&
        (_minDisplayUntilMs <= 0 || nowMs >= _minDisplayUntilMs)) {
        [self _bumpGeneration];
        _taskKind = LCOrbitPetMotionTaskIdle;
        _minDisplayUntilMs = 0;
        _autoReturnAtMs = 0;
        _lastInteractMs = nowMs;
        if (_positionStage == LCOrbitPetMotionPosDocked) [self _schedulePeriodicPeekFromMs:nowMs];
    }

    [self _consumePendingBatchIfReadyAtMs:nowMs];

    if (_positionStage == LCOrbitPetMotionPosExpanded && _dockDelayMs > 0 && _dockDeadlineMs > 0 && nowMs >= _dockDeadlineMs) {
        _dockDeadlineMs = 0;
        return [self enterMiniNowAtMs:nowMs skipCrabwalk:YES];
    }

    if (_taskKind == LCOrbitPetMotionTaskIdle && !_holdingPeek && !_periodicPeekActive && ![self _isInTransition]) {
        if (_sleepStage == LCOrbitPetMotionSleepWaking && _sleepStageEndMs > 0 && nowMs >= _sleepStageEndMs) {
            [self _bumpGeneration];
            _sleepStage = LCOrbitPetMotionSleepAwake;
            _sleepStageEndMs = 0;
        }
        double idleElapsed = nowMs - _lastInteractMs;
        if (![self _isMiniPosition]) {
            if (_sleepStage == LCOrbitPetMotionSleepAwake && _snapshot.mouseIdleTimeoutMs > 0 &&
                idleElapsed >= _snapshot.mouseIdleTimeoutMs &&
                ([_snapshot primaryFileForState:@"yawning" mini:NO] || [_snapshot primaryFileForState:@"dozing" mini:NO])) {
                if ([_snapshot primaryFileForState:@"yawning" mini:NO]) {
                    [self _bumpGeneration];
                    _sleepStage = LCOrbitPetMotionSleepYawning;
                    _sleepStageEndMs = nowMs + (_snapshot.yawnDurationMs > 0 ? _snapshot.yawnDurationMs : 5000.0);
                } else {
                    [self _bumpGeneration];
                    _sleepStage = LCOrbitPetMotionSleepDozing;
                }
            } else if (_sleepStage == LCOrbitPetMotionSleepYawning && _sleepStageEndMs > 0 && nowMs >= _sleepStageEndMs) {
                [self _bumpGeneration];
                _sleepStage = LCOrbitPetMotionSleepDozing;
                _sleepStageEndMs = 0;
            } else if ((_sleepStage == LCOrbitPetMotionSleepDozing || _sleepStage == LCOrbitPetMotionSleepAwake) &&
                       _snapshot.mouseSleepTimeoutMs > 0 && idleElapsed >= _snapshot.mouseSleepTimeoutMs) {
                if ([_snapshot primaryFileForState:@"collapsing" mini:NO]) {
                    [self _bumpGeneration];
                    _sleepStage = LCOrbitPetMotionSleepCollapsing;
                    _sleepStageEndMs = nowMs + (_snapshot.collapseDurationMs > 0 ? _snapshot.collapseDurationMs : 5000.0);
                } else if ([_snapshot primaryFileForState:@"sleeping" mini:NO]) {
                    [self _bumpGeneration];
                    _sleepStage = LCOrbitPetMotionSleepSleeping;
                }
            } else if (_sleepStage == LCOrbitPetMotionSleepCollapsing && _sleepStageEndMs > 0 && nowMs >= _sleepStageEndMs) {
                [self _bumpGeneration];
                _sleepStage = LCOrbitPetMotionSleepSleeping;
                _sleepStageEndMs = 0;
            }
        } else if (_positionStage == LCOrbitPetMotionPosDocked) {

            if (_sleepStage != LCOrbitPetMotionSleepSleeping && _snapshot.mouseSleepTimeoutMs > 0 &&
                idleElapsed >= _snapshot.mouseSleepTimeoutMs &&
                [_snapshot primaryFileForState:@"mini-sleep" mini:YES]) {
                [self _bumpGeneration];
                _sleepStage = LCOrbitPetMotionSleepSleeping;
                _periodicPeekAtMs = 0;
                NSString *es = [_snapshot primaryFileForState:@"mini-enter-sleep" mini:YES];
                if (es) {
                    _positionStage = LCOrbitPetMotionPosEnteringMini;
                    _clipEndMs = nowMs + [self _clipOneShotDurationMsForFile:es fallbackMs:2000.0];
                }
            }
        }
    }

    if (_periodicPeekEnabled && !_holdingPeek && !_periodicPeekActive &&
        _positionStage == LCOrbitPetMotionPosDocked && _taskKind == LCOrbitPetMotionTaskIdle &&
        _sleepStage == LCOrbitPetMotionSleepAwake && _periodicPeekAtMs > 0 && nowMs >= _periodicPeekAtMs) {
        if (_visualFile || (_activityAtMs > 0 && _activityAtMs <= nowMs)) {
            [self _schedulePeriodicPeekFromMs:nowMs];
            return [self currentDecisionAtMs:nowMs];
        }
        _periodicPeekAtMs = 0;
        double nextActivity = _activityAtMs;
        double lastInteraction = _lastInteractMs;
        [self beginHoldPeekAtMs:nowMs];
        _activityAfterPeekMs = nextActivity;
        _lastInteractMs = lastInteraction;
        _holdingPeek = NO;
        _periodicPeekActive = YES;
        if (_clipEndMs <= 0) _clipEndMs = nowMs + 1800.0;
    }

    return [self currentDecisionAtMs:nowMs];
}

- (LCOrbitPetMotionDisplayDecision *)currentDecisionAtMs:(double)nowMs {
    [self _updateIdleVisualAtMs:nowMs];
    LCOrbitPetMotionDisplayDecision *d = [LCOrbitPetMotionDisplayDecision new];
    d.generation = _generation;
    d.themeId = _snapshot.themeId;
    d.themeVersion = _snapshot.version;
    d.positionStage = _positionStage;
    d.taskKind = _taskKind;
    d.sleepStage = _sleepStage;
    d.onLeft = _onLeft;
    d.imageMirrored = _onLeft;
    d.showErrorIndicator = _hasErrorHint;

    BOOL mini = [self _isMiniPosition];
    d.miniMode = mini;

    NSString *logical = nil;
    NSString *origFile = nil;

    if (_positionStage == LCOrbitPetMotionPosDragging) {
        logical = @"drag";
        origFile = _snapshot.dragReactionFile ?: [_snapshot primaryFileForState:@"working" mini:NO]
            ?: [_snapshot primaryFileForState:@"idle" mini:NO];
    } else if (_positionStage == LCOrbitPetMotionPosCrabwalk) {
        logical = @"mini-crabwalk";
        origFile = [_snapshot primaryFileForState:@"mini-crabwalk" mini:YES] ?: [_snapshot primaryFileForState:@"idle" mini:NO];
    } else if (mini) {
        if (_positionStage == LCOrbitPetMotionPosEnteringMini) {
            BOOL slp = (_sleepStage == LCOrbitPetMotionSleepSleeping);
            logical = (slp && [_snapshot primaryFileForState:@"mini-enter-sleep" mini:YES]) ? @"mini-enter-sleep" : @"mini-enter";
        } else if (_positionStage == LCOrbitPetMotionPosPeekWaitingMove ||
                   _positionStage == LCOrbitPetMotionPosPeekingOut ||
                   _positionStage == LCOrbitPetMotionPosPeekHolding) {
            if (_peekWasSleeping) {
                if ([_snapshot primaryFileForState:@"mini-sleep-peek" mini:YES]) logical = @"mini-sleep-peek";
                else logical = @"mini-sleep";
            } else if (!_peekClipFinished) {
                logical = @"mini-peek";
            } else {

                logical = [_snapshot primaryFileForState:@"mini-peek-hold" mini:YES] ? @"mini-peek-hold" : @"mini-idle";
            }
        } else if (_positionStage == LCOrbitPetMotionPosPeekingBack) {
            logical = _peekWasSleeping ? @"mini-sleep" : @"mini-idle";
        } else {

            if (_taskKind == LCOrbitPetMotionTaskChecking) logical = @"mini-working";
            else if (_taskKind == LCOrbitPetMotionTaskResultNewUpdate || _taskKind == LCOrbitPetMotionTaskResultError) logical = @"mini-alert";
            else if (_taskKind == LCOrbitPetMotionTaskResultNoUpdate) logical = @"mini-happy";
            else if (_sleepStage == LCOrbitPetMotionSleepSleeping) logical = @"mini-sleep";
            else logical = @"mini-idle";
        }
        origFile = [_snapshot primaryFileForState:logical mini:YES];
        if (!origFile) {
            logical = @"mini-idle";
            origFile = [_snapshot primaryFileForState:@"mini-idle" mini:YES];
        }
    } else {

        if (_taskKind == LCOrbitPetMotionTaskChecking) logical = @"working";
        else if (_taskKind == LCOrbitPetMotionTaskResultNewUpdate) logical = @"notification";
        else if (_taskKind == LCOrbitPetMotionTaskResultNoUpdate) logical = @"attention";
        else if (_taskKind == LCOrbitPetMotionTaskResultError) logical = @"error";
        else {
            switch (_sleepStage) {
                case LCOrbitPetMotionSleepYawning:    logical = @"yawning"; break;
                case LCOrbitPetMotionSleepDozing:     logical = @"dozing"; break;
                case LCOrbitPetMotionSleepCollapsing: logical = @"collapsing"; break;
                case LCOrbitPetMotionSleepSleeping:   logical = @"sleeping"; break;
                case LCOrbitPetMotionSleepWaking:     logical = @"waking"; break;
                default:                       logical = @"idle"; break;
            }
        }
        origFile = [_snapshot primaryFileForState:logical mini:NO];
        if (!origFile) {
            logical = @"idle";
            origFile = [_snapshot primaryFileForState:@"idle" mini:NO];
        }
    }

    BOOL usedFb = NO;
    NSString *restFile = origFile;
    if (_visualFile) origFile = _visualFile;
    NSString *actual = LCOrbitPetMotionResolveAssetFile(_snapshot, origFile, _onLeft, mini, self.assetReadyLookup, &usedFb);
    if (_visualFile && usedFb) {
        _requestedFile = _visualFile;
        _visualFile = nil;
        _visualEndMs = _reactionDurationMs = 0;
        _activityAtMs = nowMs + 4000;
        origFile = restFile;
    }
    if (!actual.length) actual = origFile;
    d.logicalState = logical;
    d.originalFile = _requestedFile ?: origFile;
    d.actualFile = actual;
    d.usedFallbackAsset = usedFb || _requestedFile != nil;
    _requestedFile = nil;

    BOOL vbMini = mini;
    CGRect vb = [_snapshot resolvedViewBoxForOriginalFile:origFile actualFile:actual mini:vbMini];
    CGPoint centerOffset;
    CGSize canvasSz = LCOrbitPetMotionCanvasSizeForViewBox(vb, _floatSizePt, mini, _snapshot, actual, &centerOffset);
    d.canvasCenterOffsetPt = centerOffset;
    d.viewBox = vb;
    d.canvasSizePt = canvasSz;

    BOOL isSlp = (_sleepStage == LCOrbitPetMotionSleepSleeping || [logical containsString:@"sleep"]);
    d.hitBox = [_snapshot resolvedHitBoxForOriginalFile:origFile actualFile:actual isSleeping:isSlp];

    if (mini) {
        CGFloat W = canvasSz.width;
        BOOL peekOut = (_positionStage == LCOrbitPetMotionPosPeekingOut || _positionStage == LCOrbitPetMotionPosPeekHolding);
        LCOrbitPetMotionResolvedPeekMotion motion = LCOrbitPetMotionResolvePeekMotion(_snapshot, W, _peekWasSleeping);
        if (peekOut) {
            d.targetCenterX = LCOrbitPetMotionMiniPeekCenterX(_leftEdge, _rightEdge, W, _snapshot.miniOffsetRatio,
                                                       motion.offsetPt, _onLeft, _screenScale);
            d.alpha = 1.0;
            d.animatePosition = (_positionStage == LCOrbitPetMotionPosPeekingOut && _stageMoveEndMs > nowMs);
            d.positionAnimDurationSec = d.animatePosition ? ((_stageMoveEndMs - nowMs) / 1000.0) : 0.0;
        } else {
            d.targetCenterX = LCOrbitPetMotionMiniDockedCenterX(_leftEdge, _rightEdge, W, _snapshot.miniOffsetRatio,
                                                         _onLeft, _screenScale);
            d.alpha = (_positionStage == LCOrbitPetMotionPosPeekWaitingMove) ? 1.0 : _dockAlpha;
            if (_positionStage == LCOrbitPetMotionPosPeekingBack && _stageMoveEndMs > nowMs) {
                d.animatePosition = YES;
                d.positionAnimDurationSec = (_stageMoveEndMs - nowMs) / 1000.0;
            } else if (_positionStage == LCOrbitPetMotionPosEnteringMini && _stageMoveEndMs > nowMs) {
                d.animatePosition = YES;
                d.positionAnimDurationSec = (_stageMoveEndMs - nowMs) / 1000.0;
            } else {
                d.animatePosition = NO;
                d.positionAnimDurationSec = 0.0;
            }
        }
    } else {
        CGFloat margin = 6.0;
        CGFloat halfW = canvasSz.width * 0.5;
        CGFloat rawX = _onLeft ? (_leftEdge + halfW + margin) : (_rightEdge - halfW - margin);
        if (_freeExpanded && _expandedCenterX > 0) rawX = _expandedCenterX;
        d.targetCenterX = LCOrbitMotionPixelAlign(rawX, _screenScale);
        d.alpha = 1.0;
        d.animatePosition = (_positionStage == LCOrbitPetMotionPosExpanding && _stageMoveEndMs > nowMs);
        d.positionAnimDurationSec = d.animatePosition ? ((_stageMoveEndMs - nowMs) / 1000.0) : 0.0;
    }

    double next = 0.0;
    #define LCOrbitMotion_CONSIDER_DEADLINE(t) do { \
        if ((t) > nowMs && (next <= 0.0 || (t) < next)) next = (t); \
    } while(0)
    if (!_inBackground) {
        if (_positionStage == LCOrbitPetMotionPosPeekWaitingMove) LCOrbitMotion_CONSIDER_DEADLINE(_stageMoveStartMs);
        if (_positionStage == LCOrbitPetMotionPosPeekingOut ||
            _positionStage == LCOrbitPetMotionPosPeekingBack ||
            _positionStage == LCOrbitPetMotionPosExpanding ||
            _positionStage == LCOrbitPetMotionPosEnteringMini) LCOrbitMotion_CONSIDER_DEADLINE(_stageMoveEndMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_clipEndMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_minDisplayUntilMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_autoReturnAtMs);
        if (_dockDelayMs > 0) LCOrbitMotion_CONSIDER_DEADLINE(_dockDeadlineMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_activityAtMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_visualEndMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_sleepStageEndMs);
        LCOrbitMotion_CONSIDER_DEADLINE(_periodicPeekAtMs);
        if (_taskKind == LCOrbitPetMotionTaskIdle && !_holdingPeek && !_periodicPeekActive && ![self _isInTransition]) {
            if (!mini && _sleepStage == LCOrbitPetMotionSleepAwake && _snapshot.mouseIdleTimeoutMs > 0) {
                LCOrbitMotion_CONSIDER_DEADLINE(_lastInteractMs + _snapshot.mouseIdleTimeoutMs);
            }
            if (_sleepStage != LCOrbitPetMotionSleepSleeping && _snapshot.mouseSleepTimeoutMs > 0) {
                LCOrbitMotion_CONSIDER_DEADLINE(_lastInteractMs + _snapshot.mouseSleepTimeoutMs);
            }
        }
    }
    #undef LCOrbitMotion_CONSIDER_DEADLINE
    d.nextDeadlineMs = next;
    return d;
}

@end

static LCOrbitPetMotionSnapshot *LCOrbitMotionCodexSnapshot(NSDictionary *pet) {
    NSDictionary *box = @{@"x":@0,@"y":@0,@"width":@192,@"height":@208};
    NSMutableDictionary *states = [NSMutableDictionary dictionary];
    NSDictionary *mapping = @{@"idle":@0, @"working":@7, @"notification":@6, @"error":@5,
        @"attention":@4, @"sleeping":@0, @"waking":@3};
    for (NSString *state in mapping) states[state] = @[LCOrbitCodexRowToken([mapping[state] unsignedIntegerValue])];
    NSDictionary *mini = @{@"mini-idle":@[LCOrbitCodexRowToken(0)], @"mini-working":@[LCOrbitCodexRowToken(7)],
        @"mini-alert":@[LCOrbitCodexRowToken(5)], @"mini-happy":@[LCOrbitCodexRowToken(4)],
        @"mini-peek":@[LCOrbitCodexRowToken(3)], @"mini-sleep":@[LCOrbitCodexRowToken(0)]};
    NSDictionary *root = @{@"schemaVersion":@1, @"name":pet[@"displayName"], @"version":[pet[@"spriteVersionNumber"] stringValue],
        @"author":@"Codex Pets", @"license":(@"作者及使用条款请查看 codex-pets.net 上的作品页面。"),
        @"viewBox":box, @"states":states, @"reactions":@{
            @"drag":@{@"file":LCOrbitCodexRowToken(1)},
            @"clickLeft":@{@"file":LCOrbitCodexRowToken(3)},
            @"clickRight":@{@"file":LCOrbitCodexRowToken(4)}},
        @"layout":@{@"contentBox":box}, @"miniMode":@{@"supported":@YES,@"offsetRatio":@0.6,@"viewBox":box,@"states":mini}};
    LCOrbitPetMotionSnapshot *snapshot = [LCOrbitPetMotionSnapshot snapshotWithThemeId:pet[@"id"]
        jsonData:[NSJSONSerialization dataWithJSONObject:root options:0 error:NULL] error:NULL];
    snapshot.miniUsesExpandedScale = YES;
    return snapshot;
}
