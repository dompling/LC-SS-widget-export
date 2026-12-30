#import "LCOrbitPetArchive.h"
#import <CommonCrypto/CommonDigest.h>
#import <math.h>

NSString *const LCOrbitCodexPetsBaseURL = @"https://codex-pets.net";
NSString *const LCOrbitClawdCatalogURL = @"https://raw.githubusercontent.com/rullerzhou-afk/clawd-themes/main/catalog-v1.json";

static BOOL ParseFiniteNum(id v, double *outVal) {
    if (![v isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) return NO;
    double d = [(NSNumber *)v doubleValue];
    if (!isfinite(d)) return NO;
    if (outVal) *outVal = d;
    return YES;
}

BOOL LCOrbitPetIsValidThemeId(NSString *themeId) {
    if (![themeId isKindOfClass:NSString.class] || themeId.length < 1 || themeId.length > 64) return NO;
    for (NSUInteger i = 0; i < themeId.length; i++) {
        unichar c = [themeId characterAtIndex:i];
        if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return NO;
    }
    return YES;
}

BOOL LCOrbitPetIsSafeAssetFile(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length < 3 || name.length > 128) return NO;
    if ([name hasPrefix:@"."] || [name containsString:@".."] || [name containsString:@"/"] ||
        [name containsString:@"\\"] || [name containsString:@":"]) return NO;
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar c = [name characterAtIndex:i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
              c == '-' || c == '_' || c == '.')) return NO;
    }
    return [@[@"webp", @"apng", @"png", @"svg"] containsObject:name.pathExtension.lowercaseString];
}

NSString *LCOrbitPetSHA256Hex(NSData *data) {
    if (!data) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

NSString *LCOrbitCodexRowToken(NSUInteger row) {
    return [NSString stringWithFormat:@"codex-row-%lu.webp", (unsigned long)row];
}

NSInteger LCOrbitCodexRowFromToken(NSString *token) {
    if ([token hasPrefix:@"codex-pet-"]) {
        NSDictionary<NSString *, NSNumber *> *map = @{
            @"codex-pet-idle-loop.svg":@0, @"codex-pet-idle-static.svg":@0,
            @"codex-pet-drag-directional-loop.svg":@1, @"codex-pet-waving-loop.svg":@3,
            @"codex-pet-waving-once.svg":@3, @"codex-pet-jumping-loop.svg":@4,
            @"codex-pet-jumping-once.svg":@4, @"codex-pet-failed-loop.svg":@5,
            @"codex-pet-waiting-loop.svg":@6, @"codex-pet-running-loop.svg":@7,
            @"codex-pet-review-loop.svg":@8
        };
        return map[token] ? map[token].integerValue : -1;
    }
    for (NSInteger r = 0; r < 9; r++) if ([token isEqualToString:LCOrbitCodexRowToken((NSUInteger)r)]) return r;
    return -1;
}

NSArray<NSNumber *> *LCOrbitCodexRowDelaysMs(NSUInteger row) {
    NSArray *rows = @[
        @[@280,@110,@110,@140,@140,@320],
        @[@120,@120,@120,@120,@120,@120,@120,@220],
        @[@120,@120,@120,@120,@120,@120,@120,@220],
        @[@140,@140,@140,@280],
        @[@140,@140,@140,@140,@280],
        @[@140,@140,@140,@140,@140,@140,@140,@240],
        @[@150,@150,@150,@150,@150,@260],
        @[@120,@120,@120,@120,@120,@220],
        @[@150,@150,@150,@150,@150,@280]
    ];
    return row < rows.count ? rows[row] : nil;
}

NSDictionary *LCOrbitParseCodexManifestJSON(NSData *data, NSString *expectedThemeId) {
    if (!LCOrbitPetIsValidThemeId(expectedThemeId) || !data.length || data.length > 65536) return nil;
    NSDictionary *pet = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![pet isKindOfClass:NSDictionary.class] || ![pet[@"id"] isEqual:expectedThemeId] ||
        ![pet[@"spritesheetPath"] isEqual:@"spritesheet.webp"] ||
        ![pet[@"displayName"] isKindOfClass:NSString.class] || ![pet[@"displayName"] length] ||
        [pet[@"displayName"] length] > 256) return nil;
    double ver = 1;
    if (pet[@"spriteVersionNumber"] &&
        (!ParseFiniteNum(pet[@"spriteVersionNumber"], &ver) || (ver != 1 && ver != 2))) return nil;
    NSMutableDictionary *valid = [pet mutableCopy];
    valid[@"spriteVersionNumber"] = @((NSUInteger)ver);
    return valid;
}

NSDictionary *LCOrbitParseCodexPageJSON(NSData *data) {
    if (!data.length || data.length > 2 * 1024 * 1024) return nil;
    NSDictionary *page = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    double num = 0, total = 0;
    if (![page isKindOfClass:NSDictionary.class] || ![page[@"pets"] isKindOfClass:NSArray.class] ||
        [page[@"pets"] count] > 100 || !ParseFiniteNum(page[@"page"], &num) ||
        !ParseFiniteNum(page[@"totalPages"], &total) || num < 1 || total < 0 ||
        num != floor(num) || total != floor(total) || total > 100000) return nil;
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *pet in page[@"pets"]) {
        if (![pet isKindOfClass:NSDictionary.class]) return nil;
        NSString *tid = pet[@"id"], *name = pet[@"displayName"], *rel = pet[@"downloadUrl"];
        if (!LCOrbitPetIsValidThemeId(tid) || [seen containsObject:tid] ||
            ![name isKindOfClass:NSString.class] || !name.length || name.length > 256 ||
            ![rel isKindOfClass:NSString.class]) return nil;
        [seen addObject:tid];
        NSURLComponents *comp = [NSURLComponents componentsWithString:[LCOrbitCodexPetsBaseURL stringByAppendingString:rel]];
        NSString *path = [NSString stringWithFormat:@"/api/pets/%@/download", tid];
        if (![rel hasPrefix:[path stringByAppendingString:@"?v="]] || ![comp.path isEqual:path] ||
            ![comp.scheme isEqual:@"https"] || ![comp.host isEqual:@"codex-pets.net"] ||
            comp.queryItems.count != 1 || ![comp.queryItems[0].name isEqual:@"v"] ||
            !comp.queryItems[0].value.length || comp.fragment) return nil;
        NSString *owner = [pet[@"ownerHandle"] isKindOfClass:NSString.class] ? pet[@"ownerHandle"] : @"";
        NSString *poster = [pet[@"posterUrl"] isKindOfClass:NSString.class] ? pet[@"posterUrl"] : @"";
        NSURL *pURL = poster.length ? [NSURL URLWithString:poster] : nil;
        if (![pURL.scheme isEqual:@"https"] || ![pURL.host isEqual:@"codex-pets.net"]) poster = @"";
        [entries addObject:@{
            @"id": tid, @"name": name, @"url": comp.URL.absoluteString,
            @"preview": poster, @"license": owner.length ? [@"@" stringByAppendingString:owner] : @"Codex Pets",
            @"version": @"", @"codex": @YES
        }];
    }
    return @{@"entries": entries, @"page": @((NSInteger)num), @"totalPages": @((NSInteger)total)};
}

NSArray<NSDictionary *> *LCOrbitParseClawdCatalogJSON(NSData *data) {
    if (!data.length || data.length > 1024 * 1024) return nil;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    double schema = 0;
    if (![root isKindOfClass:NSDictionary.class] || !ParseFiniteNum(root[@"schemaVersion"], &schema) || schema != 1) return nil;
    NSArray *themes = root[@"themes"];
    if (![themes isKindOfClass:NSArray.class] || !themes.count || themes.count > 512) return nil;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:themes.count];
    NSMutableSet *seen = [NSMutableSet set];
    NSCharacterSet *badVer = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-_+"].invertedSet;
    NSCharacterSet *badHex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet;
    for (NSDictionary *t in themes) {
        if (![t isKindOfClass:NSDictionary.class]) return nil;
        NSString *tid = t[@"id"], *ver = t[@"version"];
        if (!LCOrbitPetIsValidThemeId(tid) || [seen containsObject:tid] ||
            ![ver isKindOfClass:NSString.class] || !ver.length || ver.length > 64 ||
            [ver hasPrefix:@"."] || [ver containsString:@".."] ||
            [ver rangeOfCharacterFromSet:badVer].location != NSNotFound) return nil;
        [seen addObject:tid];
        NSDictionary *names = t[@"name"], *arch = t[@"archive"], *prev = t[@"preview"], *lic = t[@"license"];
        if (![names isKindOfClass:NSDictionary.class] || ![arch isKindOfClass:NSDictionary.class] ||
            ![prev isKindOfClass:NSDictionary.class] || ![lic isKindOfClass:NSDictionary.class]) return nil;
        NSString *name = [names[@"zh"] isKindOfClass:NSString.class] && [names[@"zh"] length] ? names[@"zh"] : names[@"en"];
        NSString *spdx = lic[@"spdx"];
        if (![name isKindOfClass:NSString.class] || !name.length || name.length > 128 ||
            ![spdx isKindOfClass:NSString.class] || !spdx.length || spdx.length > 256) return nil;
        double bytes = 0;
        NSString *sha = arch[@"sha256"];
        if (!ParseFiniteNum(arch[@"bytes"], &bytes) || bytes < 1 || bytes > 256 * 1024 * 1024 || floor(bytes) != bytes ||
            ![sha isKindOfClass:NSString.class] || sha.length != 64 ||
            [sha rangeOfCharacterFromSet:badHex].location != NSNotFound) return nil;
        NSString *base = [NSString stringWithFormat:@"https://github.com/rullerzhou-afk/clawd-themes/releases/download/%@-v%@/%@-%@",
                          tid, ver, tid, ver];
        if (![arch[@"url"] isEqual:[base stringByAppendingString:@".clawd-theme.zip"]] ||
            ![prev[@"url"] isEqual:[base stringByAppendingString:@".preview.webp"]]) return nil;
        [out addObject:@{
            @"id": tid, @"name": name, @"version": ver, @"url": arch[@"url"],
            @"bytes": @((int64_t)bytes), @"sha256": sha.lowercaseString,
            @"preview": prev[@"url"], @"license": spdx, @"codex": @NO
        }];
    }
    return out;
}

@implementation LCOrbitInstalledPet

- (NSString *)selectionKey {
    NSString *prefix = self.sourceKind == LCOrbitPetSourceCustom ? @"custom:"
        : (self.sourceKind == LCOrbitPetSourceCodex ? @"codex:" : @"clawd:");
    return [prefix stringByAppendingString:self.themeId ?: @""];
}

- (NSString *)primaryAssetForState:(NSString *)state preferMini:(BOOL)preferMini {
    if (preferMini && self.miniStates.count) {
        NSString *miniKey = [state hasPrefix:@"mini-"] ? state : [@"mini-" stringByAppendingString:state];
        NSArray<NSString *> *files = self.miniStates[miniKey];
        if (files.firstObject.length) return files.firstObject;
    }
    NSArray<NSString *> *files = self.states[state] ?: self.states[@"idle"];
    return files.firstObject;
}

- (NSArray<NSString *> *)coreAssetFiles {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    for (NSArray *files in self.states.allValues) [set addObjectsFromArray:files];
    for (NSArray *files in self.miniStates.allValues) [set addObjectsFromArray:files];
    if (self.dragFile.length) [set addObject:self.dragFile];
    return set.array;
}

@end
