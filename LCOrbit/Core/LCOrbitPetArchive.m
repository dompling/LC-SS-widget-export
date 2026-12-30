#import "LCOrbitPetArchive.h"
#import "LCOrbitPetSvg.h"
#import "LCOrbitStorage.h"
#import <objc/message.h>
#import <ImageIO/ImageIO.h>
#import <compression.h>
#import <sys/stat.h>

static BOOL ParseFiniteStoreNum(id v, double *outVal) {
    if (![v isKindOfClass:NSNumber.class]) return NO;
    if (CFGetTypeID((__bridge CFTypeRef)v) == CFBooleanGetTypeID()) return NO;
    double d = [(NSNumber *)v doubleValue];
    if (!isfinite(d)) return NO;
    if (outVal) *outVal = d;
    return YES;
}

static BOOL ValidateCodexSheetData(NSData *data, NSUInteger spriteVersion) {
    if (!data.length || data.length > 16 * 1024 * 1024 || (spriteVersion != 1 && spriteVersion != 2)) return NO;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return NO;
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL);
    BOOL ok = [props[(id)kCGImagePropertyPixelWidth] unsignedIntegerValue] == 1536 &&
              [props[(id)kCGImagePropertyPixelHeight] unsignedIntegerValue] == (spriteVersion == 2 ? 2288 : 1872) &&
              CGImageSourceGetCount(src) == 1 && CGImageSourceGetType(src) &&
              CFEqual(CGImageSourceGetType(src), CFSTR("org.webmproject.webp"));
    CFRelease(src);
    return ok;
}

static BOOL ValidateAssetDecodable(NSData *data, NSString *ext) {
    if (!data || data.length < 24 || data.length > 48 * 1024 * 1024) return NO;
    const uint8_t *b = data.bytes;
    NSString *lower = ext.lowercaseString;
    if ([lower isEqual:@"svg"]) {
        LCOrbitPetSvgDocument *doc = [[LCOrbitPetSvgDocument alloc] initWithData:data];
        CGImageRef img = [doc copyImageAtTime:0 pixels:64];
        if (!img) return NO;
        CGImageRelease(img);
        return YES;
    }
    if ([lower isEqual:@"webp"]) {
        if (memcmp(b, "RIFF", 4) != 0 || memcmp(b + 8, "WEBP", 4) != 0) return NO;
    } else if ([lower isEqual:@"apng"] || [lower isEqual:@"png"]) {
        if (memcmp(b, "\x89PNG\r\n\x1a\n", 8) != 0) return NO;
    } else return NO;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return NO;
    BOOL ok = CGImageSourceGetCount(src) >= 1;
    if (ok) {
        NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@64};
        CGImageRef img = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
        if (!img) img = CGImageSourceCreateImageAtIndex(src, 0, NULL);
        ok = (img && CGImageGetWidth(img) > 0 && CGImageGetHeight(img) > 0);
        if (img) CGImageRelease(img);
    }
    CFRelease(src);
    return ok;
}

static NSError *PetError(NSString *msg) {
    return [NSError errorWithDomain:@"LCOrbitPetStore" code:1 userInfo:@{NSLocalizedDescriptionKey: msg}];
}

static uint16_t Zip16(const uint8_t *b) { return (uint16_t)(b[0] | (b[1] << 8)); }
static uint32_t Zip32(const uint8_t *b) { return (uint32_t)Zip16(b) | ((uint32_t)Zip16(b + 2) << 16); }

static NSData *InflateDeflate(NSData *inData, NSUInteger exactSize) {
    NSMutableData *out = [NSMutableData dataWithLength:exactSize + 1];
    size_t n = compression_decode_buffer(out.mutableBytes, exactSize + 1, inData.bytes, inData.length, NULL, COMPRESSION_ZLIB);
    if (n != exactSize) return nil;
    out.length = exactSize;
    return out;
}

static BOOL ParseClawdStatesMap(id raw, NSDictionary<NSString *, NSArray<NSString *> *> **outMap) {
    if (![raw isKindOfClass:NSDictionary.class]) return NO;
    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    for (id k in (NSDictionary *)raw) {
        if (![k isKindOfClass:NSString.class]) continue;
        id arr = raw[k];
        if (![arr isKindOfClass:NSArray.class]) return NO;
        NSMutableArray *clean = [NSMutableArray array];
        for (id item in (NSArray *)arr) {
            if (!LCOrbitPetIsSafeAssetFile(item)) return NO;
            [clean addObject:item];
        }
        if (clean.count) res[k] = clean.copy;
    }
    *outMap = res.copy;
    return YES;
}

static LCOrbitInstalledPet *BuildClawdInstalledPet(NSData *jsonData, NSString *folderName, NSString *folderPath, BOOL isCustom) {
    if (!jsonData.length) return nil;
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:NULL];
    double schema = 0;
    if (![root isKindOfClass:NSDictionary.class] || !ParseFiniteStoreNum(root[@"schemaVersion"], &schema) || schema != 1) return nil;
    NSString *tid = [folderName lowercaseString];
    if (!LCOrbitPetIsValidThemeId(tid)) return nil;
    if (root[@"id"] && (![root[@"id"] isKindOfClass:NSString.class] || ![[root[@"id"] lowercaseString] isEqual:tid])) return nil;
    if (root[@"themeId"] && (![root[@"themeId"] isKindOfClass:NSString.class] || ![[root[@"themeId"] lowercaseString] isEqual:tid])) return nil;
    NSString *ver = [root[@"version"] isKindOfClass:NSString.class] ? root[@"version"] : @"";
    NSString *author = [root[@"author"] isKindOfClass:NSString.class] ? root[@"author"] : @"";
    if (!ver.length || !author.length) return nil;
    NSDictionary *vbDict = [root[@"viewBox"] isKindOfClass:NSDictionary.class] ? root[@"viewBox"] : nil;
    double vx = 0, vy = 0, vw = 0, vh = 0;
    if (!vbDict || !ParseFiniteStoreNum(vbDict[@"x"], &vx) || !ParseFiniteStoreNum(vbDict[@"y"], &vy) ||
        !ParseFiniteStoreNum(vbDict[@"width"] ?: vbDict[@"w"], &vw) || !ParseFiniteStoreNum(vbDict[@"height"] ?: vbDict[@"h"], &vh) ||
        vw <= 0 || vh <= 0) return nil;
    NSDictionary *states = nil, *miniStates = @{};
    if (!ParseClawdStatesMap(root[@"states"], &states) || ![states[@"idle"] count]) return nil;
    NSDictionary *mini = [root[@"miniMode"] isKindOfClass:NSDictionary.class] ? root[@"miniMode"] : nil;
    if (mini && mini[@"supported"] != (__bridge id)kCFBooleanFalse && [mini[@"states"] isKindOfClass:NSDictionary.class]) {
        if (!ParseClawdStatesMap(mini[@"states"], &miniStates)) return nil;
    }
    NSString *disp = tid;
    if ([root[@"name"] isKindOfClass:NSString.class] && [root[@"name"] length]) disp = root[@"name"];
    else if ([root[@"name"] isKindOfClass:NSDictionary.class]) {
        id localized = root[@"name"][@"zh"] ?: root[@"name"][@"en"];
        if ([localized isKindOfClass:NSString.class] && [localized length]) disp = localized;
    }
    LCOrbitInstalledPet *pet = [LCOrbitInstalledPet new];
    pet.themeId = tid; pet.name = disp; pet.version = ver; pet.author = author;
    pet.license = [root[@"license"] isKindOfClass:NSString.class] ? root[@"license"] : @"";
    pet.folderPath = folderPath;
    pet.sourceKind = isCustom ? LCOrbitPetSourceCustom : LCOrbitPetSourceClawd;
    pet.viewBox = CGRectMake(vx, vy, vw, vh);
    pet.states = states; pet.miniStates = miniStates;
    NSDictionary *drag = [root[@"reactions"] isKindOfClass:NSDictionary.class] ? root[@"reactions"][@"drag"] : nil;
    if ([drag isKindOfClass:NSDictionary.class] && LCOrbitPetIsSafeAssetFile(drag[@"file"])) pet.dragFile = drag[@"file"];
    return pet;
}

@implementation LCOrbitPetStore

+ (NSString *)defaultStorageDirectory {
    // 默认目录：LiveContainer/Pets（app group 下的 LiveContainer 目录）。
    // 直接用 NSUserDefaults.lcAppGroupPath（与 LCOrbitHost appGroupPath 同一个 host 钩子），
    // 避免宠物测试（只链 Foundation）多一个链接依赖。
    NSString *group = nil;
    SEL groupSel = NSSelectorFromString(@"lcAppGroupPath");
    if ([NSUserDefaults respondsToSelector:groupSel]) {
        id value = ((id(*)(id,SEL))objc_msgSend)(NSUserDefaults.class, groupSel);
        if ([value isKindOfClass:NSString.class]) group = value;
    }
    if (group.length) return [[group stringByAppendingPathComponent:@"LiveContainer"] stringByAppendingPathComponent:@"Pets"];
    return [self legacyStorageDirectory];
}

+ (NSString *)legacyStorageDirectory {
    NSString *root = [LCOrbitStorage rootPath];
    if (!root.length) root = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/LCOrbit"];
    return [root stringByAppendingPathComponent:@"Pets"];
}

+ (NSString *)activeStorageDirectory {
    id custom = [[LCOrbitStorage preferences] objectForKey:@"LCFloatingMenu.petStoragePath"];
    if ([custom isKindOfClass:NSString.class] && [(NSString *)custom length]) {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *p = (NSString *)custom;
        // 旧版本存的是“…/用户选的文件夹/LCOrbitPets”，而用户选的那个文件夹本身就是宠物目录。
        // 这里兜底折回父目录：只要那个 LCOrbitPets 目录不存在，或者它存在但里面没有任何主题
        // （老逻辑建的空壳），就沿用父目录；已经往里面装过主题的老用户保持原样。
        if ([p.lastPathComponent isEqualToString:@"LCOrbitPets"]) {
            NSString *parent = p.stringByDeletingLastPathComponent;
            BOOL pIsDir = NO, parentIsDir = NO;
            BOOL pExists = [fm fileExistsAtPath:p isDirectory:&pIsDir];
            BOOL parentUsable = parent.length &&
                [fm fileExistsAtPath:parent isDirectory:&parentIsDir] && parentIsDir &&
                [fm isReadableFileAtPath:parent];
            if (parentUsable && (!pExists || ![self hasInstalledPetInDirectory:p])) return parent;
        }
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir] && isDir && [fm isReadableFileAtPath:p]) return p;
    }
    return [self defaultStorageDirectory];
}

+ (BOOL)hasInstalledPetInDirectory:(NSString *)directory {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *name in [fm contentsOfDirectoryAtPath:directory error:NULL]) {
        if ([name hasPrefix:@"."]) continue;
        if ([self inspectFolderAtPath:[directory stringByAppendingPathComponent:name]]) return YES;
    }
    return NO;
}

+ (NSArray<NSString *> *)searchRootDirectories {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    NSString *active = [self activeStorageDirectory];
    NSString *def = [self defaultStorageDirectory];
    if (active.length) [set addObject:active];
    if (def.length) [set addObject:def];
    [set addObject:[self legacyStorageDirectory]];
    return set.array;
}

+ (LCOrbitInstalledPet *)inspectFolderAtPath:(NSString *)folderPath {
    NSString *folderName = folderPath.lastPathComponent.lowercaseString;
    if (!LCOrbitPetIsValidThemeId(folderName)) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:folderPath isDirectory:&isDir] || !isDir ||
        ![[fm attributesOfItemAtPath:folderPath error:NULL].fileType isEqual:NSFileTypeDirectory]) return nil;
    BOOL isCustom = [fm fileExistsAtPath:[folderPath stringByAppendingPathComponent:@".orbit-custom"]];

    NSString *petJsonPath = [folderPath stringByAppendingPathComponent:@"pet.json"];
    NSDictionary *petAttrs = [fm attributesOfItemAtPath:petJsonPath error:NULL];
    if ([petAttrs.fileType isEqual:NSFileTypeRegular] && petAttrs.fileSize <= 65536) {
        NSData *petData = [NSData dataWithContentsOfFile:petJsonPath];
        NSDictionary *codex = LCOrbitParseCodexManifestJSON(petData, folderName);
        if (!codex) return nil;
        NSString *sheetPath = [folderPath stringByAppendingPathComponent:@"spritesheet.webp"];
        NSDictionary *sAttrs = [fm attributesOfItemAtPath:sheetPath error:NULL];
        if (![sAttrs.fileType isEqual:NSFileTypeRegular] || sAttrs.fileSize < 24 || sAttrs.fileSize > 16 * 1024 * 1024) return nil;
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:sheetPath];
        NSData *head = [fh readDataOfLength:16]; [fh closeFile];
        const uint8_t *hb = head.bytes;
        if (head.length < 16 || memcmp(hb, "RIFF", 4) != 0 || memcmp(hb + 8, "WEBP", 4) != 0) return nil;
        uint32_t riff = (uint32_t)hb[4] | ((uint32_t)hb[5] << 8) | ((uint32_t)hb[6] << 16) | ((uint32_t)hb[7] << 24);
        if ((uint64_t)riff + 8 > sAttrs.fileSize) return nil;

        LCOrbitInstalledPet *pet = [LCOrbitInstalledPet new];
        pet.themeId = folderName;
        pet.name = codex[@"displayName"];
        pet.version = [codex[@"spriteVersionNumber"] stringValue];
        pet.author = [codex[@"ownerHandle"] isKindOfClass:NSString.class] && [codex[@"ownerHandle"] length]
            ? [@"@" stringByAppendingString:codex[@"ownerHandle"]] : @"Codex Pets";
        pet.license = @"Codex Pets";
        pet.folderPath = folderPath;
        pet.sourceKind = isCustom ? LCOrbitPetSourceCustom : LCOrbitPetSourceCodex;
        pet.spriteVersion = [codex[@"spriteVersionNumber"] unsignedIntegerValue];
        pet.viewBox = CGRectMake(0, 0, 192, 208);
        pet.states = @{
            @"idle": @[LCOrbitCodexRowToken(0)], @"working": @[LCOrbitCodexRowToken(7)],
            @"notification": @[LCOrbitCodexRowToken(6)], @"error": @[LCOrbitCodexRowToken(5)],
            @"attention": @[LCOrbitCodexRowToken(4)], @"waking": @[LCOrbitCodexRowToken(3)]
        };
        pet.miniStates = @{
            @"mini-idle": @[LCOrbitCodexRowToken(0)], @"mini-peek": @[LCOrbitCodexRowToken(3)],
            @"mini-alert": @[LCOrbitCodexRowToken(5)], @"mini-happy": @[LCOrbitCodexRowToken(4)]
        };
        pet.dragFile = LCOrbitCodexRowToken(1);
        return pet;
    }

    NSString *themeJsonPath = [folderPath stringByAppendingPathComponent:@"theme.json"];
    NSDictionary *tAttrs = [fm attributesOfItemAtPath:themeJsonPath error:NULL];
    NSString *assetsDir = [folderPath stringByAppendingPathComponent:@"assets"];
    BOOL assetsIsDir = NO;
    if (![tAttrs.fileType isEqual:NSFileTypeRegular] || tAttrs.fileSize > 1024 * 1024 ||
        ![fm fileExistsAtPath:assetsDir isDirectory:&assetsIsDir] || !assetsIsDir ||
        ![[fm attributesOfItemAtPath:assetsDir error:NULL].fileType isEqual:NSFileTypeDirectory]) return nil;
    NSData *tData = [NSData dataWithContentsOfFile:themeJsonPath];
    LCOrbitInstalledPet *clawd = BuildClawdInstalledPet(tData, folderName, folderPath, isCustom);
    if (!clawd) return nil;
    for (NSString *asset in clawd.coreAssetFiles) {
        NSString *ap = [assetsDir stringByAppendingPathComponent:asset];
        NSDictionary *aa = [fm attributesOfItemAtPath:ap error:NULL];
        if (![aa.fileType isEqual:NSFileTypeRegular] || aa.fileSize < 24) return nil;
    }
    return clawd;
}

+ (NSArray<LCOrbitInstalledPet *> *)scanInstalledPetsInDirectories:(NSArray<NSString *> *)directories {
    NSMutableArray<LCOrbitInstalledPet *> *result = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *dir in directories) {
        NSArray<NSString *> *names = [[fm contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *name in names) {
            if ([name hasPrefix:@"."]) continue;
            @autoreleasepool {
                LCOrbitInstalledPet *pet = [self inspectFolderAtPath:[dir stringByAppendingPathComponent:name]];
                if (pet && ![seen containsObject:pet.selectionKey]) {
                    [seen addObject:pet.selectionKey];
                    [result addObject:pet];
                }
            }
        }
    }
    return result;
}

+ (NSArray<LCOrbitInstalledPet *> *)scanAllInstalledPets {
    return [self scanInstalledPetsInDirectories:[self searchRootDirectories]];
}

+ (int64_t)downloadByteLimitForCatalogEntry:(NSDictionary *)entry {
    if (![entry isKindOfClass:NSDictionary.class]) return 20 * 1024 * 1024;
    if ([entry[@"codex"] boolValue]) return 20 * 1024 * 1024;
    double bytes = 0;
    if (!ParseFiniteStoreNum(entry[@"bytes"], &bytes) || bytes < 1 || bytes > 256 * 1024 * 1024 || floor(bytes) != bytes) return 0;
    return (int64_t)bytes;
}

+ (LCOrbitInstalledPet *)installArchiveAtURL:(NSURL *)zipURL
                               intoDirectory:(NSString *)directory
                                catalogEntry:(NSDictionary *)entry
                                    isCustom:(BOOL)isCustom
                                   cancelled:(BOOL (^)(void))cancelled
                                       error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (!zipURL.isFileURL || !directory.isAbsolutePath) {
        if (error) *error = PetError(@"下载目标目录不可用。");
        return nil;
    }
    if (![fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    NSDictionary *info = [fm attributesOfItemAtPath:zipURL.path error:error];
    if (![info.fileType isEqual:NSFileTypeRegular] || !info.fileSize) {
        if (error && !*error) *error = PetError(@"主题压缩包为空或不可读。");
        return nil;
    }
    BOOL expectCodex = entry ? [entry[@"codex"] boolValue] : NO;
    int64_t limit = isCustom ? (64 * 1024 * 1024) : [self downloadByteLimitForCatalogEntry:entry];
    if (limit <= 0 || (isCustom || expectCodex ? info.fileSize > (uint64_t)limit : info.fileSize != (uint64_t)limit)) {
        if (error) *error = PetError(@"主题压缩包体积超出限制或与清单不符。");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfURL:zipURL options:NSDataReadingMappedIfSafe error:error];
    if (!data || data.length != info.fileSize) return nil;
    if (!isCustom && !expectCodex && ![LCOrbitPetSHA256Hex(data) isEqualToString:entry[@"sha256"]]) {
        if (error) *error = PetError(@"主题压缩包 SHA-256 校验失败。");
        return nil;
    }

    const uint8_t *bytes = data.bytes;
    NSInteger end = (NSInteger)data.length - 22, minEnd = MAX(0, (NSInteger)data.length - 65557);
    while (end >= minEnd && (Zip32(bytes + end) != 0x06054b50 || end + 22 + Zip16(bytes + end + 20) != (NSInteger)data.length)) end--;
    if (end < minEnd) { if (error) *error = PetError(@"主题压缩包格式无效。"); return nil; }
    NSUInteger count = Zip16(bytes + end + 10), central = Zip32(bytes + end + 16);
    if (!count || count > 4096 || Zip32(bytes + end + 4) || Zip16(bytes + end + 8) != count || central + Zip32(bytes + end + 12) != (NSUInteger)end) {
        if (error) *error = PetError(@"主题压缩包目录结构异常。");
        return nil;
    }

    NSString *themeId = [entry[@"id"] isKindOfClass:NSString.class] ? [entry[@"id"] lowercaseString] : nil;
    BOOL detectedCodex = expectCodex;
    if (isCustom) {
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        NSUInteger c = central;
        for (NSUInteger i = 0; i < count && c + 46 <= (NSUInteger)end; i++) {
            NSUInteger nl = Zip16(bytes + c + 28);
            if (c + 46 + nl > (NSUInteger)end || nl > 1024) {
                if (error) *error = PetError(@"压缩包目录损坏。");
                return nil;
            }
            NSString *n = [[NSString alloc] initWithBytes:bytes + c + 46 length:nl encoding:NSUTF8StringEncoding];
            if (n.length) [names addObject:n];
            c += 46 + nl + Zip16(bytes + c + 30) + Zip16(bytes + c + 32);
        }
        if ([names containsObject:@"pet.json"] && [names containsObject:@"spritesheet.webp"]) {
            if (info.fileSize > 20 * 1024 * 1024) {
                if (error) *error = PetError(@"Codex Pets 文件超过 20 MB。");
                return nil;
            }
            detectedCodex = YES;
        } else if (names.count) {
            NSString *firstRoot = [[names.firstObject componentsSeparatedByString:@"/"] firstObject].lowercaseString;
            if (LCOrbitPetIsValidThemeId(firstRoot)) themeId = firstRoot;
        }
    }

    NSString *stage = [directory stringByAppendingPathComponent:[@".orbit-stage-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    if (![fm createDirectoryAtPath:stage withIntermediateDirectories:NO attributes:nil error:error]) return nil;
    @try {
        NSUInteger cursor = central, totalOut = 0;
        for (NSUInteger idx = 0; idx < count; idx++) {
            if (cancelled && cancelled()) { if (error) *error = PetError(@"已取消下载。"); return nil; }
            if (cursor + 46 > (NSUInteger)end || Zip32(bytes + cursor) != 0x02014b50) { if (error) *error = PetError(@"压缩包记录损坏。"); return nil; }
            const uint8_t *rec = bytes + cursor;
            NSUInteger method = Zip16(rec + 10), compSz = Zip32(rec + 20), rawSz = Zip32(rec + 24);
            NSUInteger nameLen = Zip16(rec + 28), off = Zip32(rec + 42);
            cursor += 46 + nameLen + Zip16(rec + 30) + Zip16(rec + 32);
            if (cursor > (NSUInteger)end || !nameLen || nameLen > 1024 || Zip16(rec + 34)) { if (error) *error = PetError(@"压缩包文件名无效。"); return nil; }
            mode_t kind = Zip16(rec + 40) & S_IFMT;
            if (kind == S_IFLNK) { if (error) *error = PetError(@"压缩包包含不允许的符号链接。"); return nil; }
            if ((kind && kind != S_IFDIR && kind != S_IFREG) || (method != 0 && method != 8) || (Zip16(rec + 8) & 1) || off + 30 > central) {
                if (error) *error = PetError(@"压缩包压缩方式不受支持。");
                return nil;
            }
            if (rawSz > (detectedCodex ? 16 : 48) * 1024 * 1024 || (totalOut += rawSz) > (detectedCodex ? 17 : 256) * 1024 * 1024) {
                if (error) *error = PetError(@"主题解压后超过体积限制。");
                return nil;
            }
            const uint8_t *loc = bytes + off;
            NSUInteger start = off + 30 + nameLen + Zip16(loc + 28);
            if (Zip32(loc) != 0x04034b50 || Zip16(loc + 8) != method || Zip16(loc + 26) != nameLen ||
                start + compSz > central || memcmp(loc + 30, rec + 46, nameLen) != 0) {
                if (error) *error = PetError(@"压缩包文件头不匹配。");
                return nil;
            }
            NSString *name = [[NSString alloc] initWithBytes:rec + 46 length:nameLen encoding:NSUTF8StringEncoding];
            if (!name.length || memchr(rec + 46, 0, nameLen)) { if (error) *error = PetError(@"压缩包路径编码无效。"); return nil; }
            if (detectedCodex) {
                if (![@[@"pet.json", @"spritesheet.webp"] containsObject:name]) {
                    if (error) *error = PetError(@"Codex Pet 压缩包仅允许包含 pet.json 与 spritesheet.webp。");
                    return nil;
                }
                name = [(themeId ?: @"custom-codex") stringByAppendingPathComponent:name];
            }
            BOOL isFolder = [name hasSuffix:@"/"];
            if (isFolder) name = [name substringToIndex:name.length - 1];
            NSArray<NSString *> *parts = [name componentsSeparatedByString:@"/"];
            NSString *expectedRoot = detectedCodex ? (themeId ?: @"custom-codex") : themeId;
            if (!expectedRoot.length || ![parts.firstObject.lowercaseString isEqual:expectedRoot] ||
                (!isFolder && parts.count < 2) || [parts containsObject:@""] || [parts containsObject:@"."] ||
                [parts containsObject:@".."] || [name containsString:@"\\"] || [name containsString:@":"]) {
                if (error) *error = PetError(@"主题压缩包包含不安全的路径。");
                return nil;
            }
            NSString *dest = [stage stringByAppendingPathComponent:name];
            if (![fm createDirectoryAtPath:(isFolder ? dest : dest.stringByDeletingLastPathComponent)
               withIntermediateDirectories:YES attributes:nil error:error]) return nil;
            if (isFolder) continue;

            NSData *rawSlice = [NSData dataWithBytesNoCopy:(void *)(bytes + start) length:compSz freeWhenDone:NO];
            NSData *outBytes = (method == 0) ? rawSlice
                : ((!rawSz && compSz == 2 && bytes[start] == 3 && bytes[start + 1] == 0) ? NSData.data : InflateDeflate(rawSlice, rawSz));
            if (!outBytes || outBytes.length != rawSz) { if (error) *error = PetError(@"解压数据长度校验失败。"); return nil; }

            uint32_t crc = UINT32_MAX;
            static uint32_t crcTable[256];
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                for (uint32_t v = 0; v < 256; v++) {
                    uint32_t c = v;
                    for (int b = 0; b < 8; b++) c = (c >> 1) ^ ((c & 1) ? 0xedb88320U : 0);
                    crcTable[v] = c;
                }
            });
            const uint8_t *cb = outBytes.bytes;
            for (NSUInteger p = 0; p < outBytes.length; p++) crc = crcTable[(crc ^ cb[p]) & 255] ^ (crc >> 8);
            if ((crc ^ UINT32_MAX) != Zip32(rec + 16)) { if (error) *error = PetError(@"压缩包 CRC32 校验失败。"); return nil; }

            if (![outBytes writeToFile:dest options:NSDataWritingWithoutOverwriting error:error]) return nil;
        }
        if (cursor != (NSUInteger)end) { if (error) *error = PetError(@"压缩包尾部异常。"); return nil; }

        NSString *stagedFolder = [stage stringByAppendingPathComponent:(detectedCodex ? (themeId ?: @"custom-codex") : themeId)];
        if (detectedCodex && isCustom && !themeId) {
            NSData *pj = [NSData dataWithContentsOfFile:[stagedFolder stringByAppendingPathComponent:@"pet.json"]];
            NSDictionary *raw = pj ? [NSJSONSerialization JSONObjectWithData:pj options:0 error:NULL] : nil;
            NSString *actualId = [raw isKindOfClass:NSDictionary.class] && [raw[@"id"] isKindOfClass:NSString.class] ? [raw[@"id"] lowercaseString] : nil;
            if (!LCOrbitPetIsValidThemeId(actualId)) { if (error) *error = PetError(@"自定义 Codex Pet ID 无效。"); return nil; }
            themeId = actualId;
            NSString *renamed = [stage stringByAppendingPathComponent:themeId];
            if (![fm moveItemAtPath:stagedFolder toPath:renamed error:error]) return nil;
            stagedFolder = renamed;
        }
        if (isCustom) [NSData.data writeToFile:[stagedFolder stringByAppendingPathComponent:@".orbit-custom"] atomically:YES];

        if (detectedCodex) {
            NSData *pj = [NSData dataWithContentsOfFile:[stagedFolder stringByAppendingPathComponent:@"pet.json"]];
            NSDictionary *manifest = LCOrbitParseCodexManifestJSON(pj, themeId);
            NSData *sheet = [NSData dataWithContentsOfFile:[stagedFolder stringByAppendingPathComponent:@"spritesheet.webp"]];
            if (!manifest || !ValidateCodexSheetData(sheet, [manifest[@"spriteVersionNumber"] unsignedIntegerValue])) {
                if (error) *error = PetError(@"Codex Pet 清单或精灵图尺寸校验失败。");
                return nil;
            }
        } else {
            LCOrbitInstalledPet *validated = [self inspectFolderAtPath:stagedFolder];
            if (!validated || (!isCustom && entry[@"version"] && ![validated.version isEqual:entry[@"version"]])) {
                if (error) *error = PetError(@"Clawd 主题清单无效或版本不匹配。");
                return nil;
            }
            NSString *assetsDir = [stagedFolder stringByAppendingPathComponent:@"assets"];
            for (NSString *core in validated.coreAssetFiles) {
                NSData *ad = [NSData dataWithContentsOfFile:[assetsDir stringByAppendingPathComponent:core]];
                if (!ValidateAssetDecodable(ad, core.pathExtension)) {
                    if (error) *error = PetError(@"主题核心动画资源损坏或无法解码。");
                    return nil;
                }
            }
        }

        NSString *finalPath = [directory stringByAppendingPathComponent:themeId];
        NSString *backupAside = nil;
        if ([fm fileExistsAtPath:finalPath]) {
            LCOrbitInstalledPet *existing = [self inspectFolderAtPath:finalPath];
            LCOrbitPetSourceKind source = isCustom ? LCOrbitPetSourceCustom : (detectedCodex ? LCOrbitPetSourceCodex : LCOrbitPetSourceClawd);
            if (!existing || existing.sourceKind != source) {
                if (error) *error = PetError(@"已有同名目录，无法覆盖。");
                return nil;
            }
            backupAside = [finalPath stringByAppendingFormat:@".orbit-old-%@", NSUUID.UUID.UUIDString];
            if (![fm moveItemAtPath:finalPath toPath:backupAside error:error]) return nil;
        }
        if (![fm moveItemAtPath:stagedFolder toPath:finalPath error:error]) {
            if (backupAside) [fm moveItemAtPath:backupAside toPath:finalPath error:NULL];
            return nil;
        }
        if (backupAside) [fm removeItemAtPath:backupAside error:NULL];
        [[NSURL fileURLWithPath:finalPath] setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
        return [self inspectFolderAtPath:finalPath];
    } @finally {
        [fm removeItemAtPath:stage error:NULL];
    }
}

+ (BOOL)deleteInstalledPet:(LCOrbitInstalledPet *)pet error:(NSError **)error {
    if (!pet || !LCOrbitPetIsValidThemeId(pet.themeId) || !pet.folderPath.isAbsolutePath) return NO;
    NSString *resolved = pet.folderPath.stringByResolvingSymlinksInPath;
    NSString *parent = resolved.stringByDeletingLastPathComponent;
    BOOL allowedParent = NO;
    for (NSString *root in [self searchRootDirectories]) {
        if ([parent isEqualToString:root.stringByResolvingSymlinksInPath]) { allowedParent = YES; break; }
    }
    if (!allowedParent || ![resolved.lastPathComponent.lowercaseString isEqualToString:pet.themeId]) return NO;
    return [NSFileManager.defaultManager removeItemAtPath:resolved error:error];
}

+ (unsigned long long)totalBytesForInstalledPets:(NSArray<LCOrbitInstalledPet *> *)pets {
    unsigned long long bytes = 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (LCOrbitInstalledPet *pet in pets) {
        for (NSString *rel in [fm enumeratorAtPath:pet.folderPath]) {
            NSDictionary *a = [fm attributesOfItemAtPath:[pet.folderPath stringByAppendingPathComponent:rel] error:NULL];
            if ([a.fileType isEqual:NSFileTypeRegular]) bytes += a.fileSize;
        }
    }
    return bytes;
}

@end
