#import "LCOrbitSideloadBackup.h"
#import "LCOrbitBackupSource.h"
#import "LCOrbitStorage.h"

#import <errno.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

/* 偏好键：写进 LCFloatingMenu 命名空间，LCOrbitStorage 的键白名单才认。 */
static NSString *const kSideloadCategoriesKey = @"LCFloatingMenu.sideloadBackupCategories";
static NSString *const kSideloadLastExportKey = @"LCFloatingMenu.sideloadBackupLastExport";
static NSString *const kSideloadAccountKey = @"LCFloatingMenu.sideloadBackupAccount";
static NSString *const kSideloadCertKey = @"LCFloatingMenu.sideloadBackupCert";
static NSString *const kSideloadAnisetteKey = @"LCFloatingMenu.sideloadBackupAnisette";

/* 能真正落到偏好的只有这三项；账户 / 证书要读钥匙串，本库不做全量扫描。 */
static NSString *const kCatAccount = @"account";
static NSString *const kCatCert = @"cert";
static NSString *const kCatAnisette = @"anisette";

static NSString *const kFormat = @"lcorbit-sideload-1";

static NSError *SideloadError(NSString *message) {
    return [NSError errorWithDomain:@"LCOrbit.SideloadBackup" code:1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"侧载信息备份失败"}];
}

#pragma mark - 偏好读写

static LCOrbitPreferences *SideloadPrefs(void) { return [LCOrbitStorage preferences]; }

static NSString *CategoryKey(NSString *category) {
    if ([category isEqualToString:kCatAccount]) return kSideloadAccountKey;
    if ([category isEqualToString:kCatCert]) return kSideloadCertKey;
    if ([category isEqualToString:kCatAnisette]) return kSideloadAnisetteKey;
    return nil;
}

/* 每个类别一个 bool，默认全选（与原型首次进入一致）。 */
static BOOL StoredSelection(NSString *category) {
    NSString *key = CategoryKey(category);
    if (!key) return NO;
    id value = [SideloadPrefs() objectForKey:key];
    if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    return YES;
}

/* 写入 categories 数组：只在使用者改名或 toggle 时落盘，供 UI 与诊断读。 */
static void WriteSelectionArray(NSArray<NSString *> *selected) {
    [SideloadPrefs() setObject:(selected ?: @[]) forKey:kSideloadCategoriesKey];
    [SideloadPrefs() synchronize];
}

#pragma mark - anisette 偏好键

/* 键名含 anisette 才算 anisette 配置；插件自身开关（lcuc./LCOrbit.）不算。 */
static BOOL IsAnisetteKey(NSString *key) {
    if (![key isKindOfClass:NSString.class]) return NO;
    NSString *lower = key.lowercaseString;
    if ([lower hasPrefix:@"lcuc."] || [lower hasPrefix:@"lcorbit."]) return NO;
    return [lower containsString:@"anisette"];
}

static id JSONSafeValue(id value) {
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return value;
    if ([value isKindOfClass:NSData.class])
        return @{@"__lcorbitDataB64": [(NSData *)value base64EncodedStringWithOptions:0]};
    if ([value isKindOfClass:NSDate.class])
        return @{@"__lcorbitDate": @([(NSDate *)value timeIntervalSince1970])};
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (id item in (NSArray *)value) {
            id safe = JSONSafeValue(item);
            if (!safe) return nil;
            [out addObject:safe];
        }
        return out;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (id key in (NSDictionary *)value) {
            if (![key isKindOfClass:NSString.class]) return nil;
            id safe = JSONSafeValue(((NSDictionary *)value)[key]);
            if (!safe) return nil;
            out[key] = safe;
        }
        return out;
    }
    return nil;
}

static id ValueFromJSONSafe(id value) {
    if ([value isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = value;
        if (dict.count == 1 && [dict[@"__lcorbitDataB64"] isKindOfClass:NSString.class])
            return [[NSData alloc] initWithBase64EncodedString:dict[@"__lcorbitDataB64"] options:0];
        if (dict.count == 1 && [dict[@"__lcorbitDate"] isKindOfClass:NSNumber.class])
            return [NSDate dateWithTimeIntervalSince1970:[dict[@"__lcorbitDate"] doubleValue]];
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (id key in dict) out[key] = ValueFromJSONSafe(dict[key]) ?: [NSNull null];
        return out;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        for (id item in (NSArray *)value) [out addObject:ValueFromJSONSafe(item) ?: [NSNull null]];
        return out;
    }
    return ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) ? value : nil;
}

/* 能导出的 anisette 项：先看插件自己存的偏好（LCOrbitStorage），再看当前进程的
   NSUserDefaults。没有就返回空数组，不编造。 */
static NSArray<NSDictionary *> *CollectAnisettePrefs(void) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSArray<NSDictionary *> *sources = @[SideloadPrefs().dictionaryRepresentation ?: @{},
                                         NSUserDefaults.standardUserDefaults.dictionaryRepresentation ?: @{}];
    for (NSDictionary *values in sources) {
        for (NSString *key in values) {
            if (!IsAnisetteKey(key) || [seen containsObject:key]) continue;
            id safe = JSONSafeValue(values[key]);
            if (!safe) continue;
            [seen addObject:key];
            [out addObject:@{@"key": key, @"value": safe}];
        }
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"key"] compare:b[@"key"]];
    }];
    return out;
}

#pragma mark - 文件名 / 写文件

static NSURL *SideloadChildURL(NSURL *folder, NSString *name) {
    /* 只接受裸文件名，防止构造出来的相对路径写到目录外。 */
    if (!folder || !name.length || [name containsString:@"/"] || [name isEqual:@"."] || [name isEqual:@".."])
        return nil;
    return [folder URLByAppendingPathComponent:name isDirectory:NO];
}

/* 私有文件写：以 0600 权限独占创建（文件里是侧载配置，不给同组/其他读），已存在则失败不覆盖。 */
static BOOL WritePrivateFile(NSString *path, NSData *data) {
    if (!path.length || !data) return NO;
    int fd = open(path.fileSystemRepresentation, O_CREAT | O_EXCL | O_WRONLY, 0600);
    if (fd < 0) return NO;
    const uint8_t *bytes = data.bytes;
    NSUInteger left = data.length;
    BOOL ok = YES;
    while (left > 0) {
        ssize_t written = write(fd, bytes, left);
        if (written <= 0) { ok = NO; break; }
        bytes += written;
        left -= (NSUInteger)written;
    }
    if (ok && fsync(fd) != 0) ok = NO;
    close(fd);
    if (!ok) unlink(path.fileSystemRepresentation);
    return ok;
}

static NSString *TimestampName(NSDate *date) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyyMMdd-HHmmss";
    });
    return [formatter stringFromDate:date ?: NSDate.date];
}

static NSString *FolderPath(id folder) {
    if ([folder isKindOfClass:NSURL.class] && [(NSURL *)folder isFileURL]) return [(NSURL *)folder path];
    if ([folder isKindOfClass:NSString.class]) return (NSString *)folder;
    return nil;
}

#pragma mark - 侧载备份

@implementation LCOrbitSideloadBackup

+ (NSArray<NSString *> *)categories {
    return @[kCatAccount, kCatCert, kCatAnisette];
}

+ (BOOL)isKnownCategory:(NSString *)category {
    return [self.categories containsObject:category ?: @""];
}

+ (NSArray<NSString *> *)selectedCategories {
    NSMutableArray<NSString *> *selected = [NSMutableArray array];
    for (NSString *category in self.categories)
        if (StoredSelection(category)) [selected addObject:category];
    return selected;
}

+ (void)setCategory:(NSString *)category selected:(BOOL)selected {
    NSString *key = CategoryKey(category);
    if (!key) return;
    [SideloadPrefs() setBool:selected forKey:key];
    NSMutableArray<NSString *> *list = [NSMutableArray array];
    for (NSString *item in self.categories)
        if (StoredSelection(item)) [list addObject:item];
    WriteSelectionArray(list);
    [SideloadPrefs() synchronize];
}

+ (BOOL)categorySelected:(NSString *)category {
    if (![self isKnownCategory:category]) return NO;
    return StoredSelection(category);
}

+ (NSData *)exportDataWithError:(NSError **)error {
    NSArray<NSString *> *selected = [self selectedCategories];
    if (!selected.count) {
        if (error) *error = SideloadError(@"至少勾选一类要备份的侧载信息");
        return nil;
    }

    /* 账户 / 证书：本库不做钥匙串全量扫描（SecItemCopyMatching 需要额外授权，
       且会把无关钥匙串项一起读出来）。这里明确写 unavailable，不编造。 */
    BOOL wantsAccount = [selected containsObject:kCatAccount];
    BOOL wantsCert = [selected containsObject:kCatCert];
    BOOL wantsAnisette = [selected containsObject:kCatAnisette];
    BOOL accountAvailable = NO;
    BOOL certAvailable = NO;

    NSArray<NSDictionary *> *anisette = wantsAnisette ? CollectAnisettePrefs() : @[];
    BOOL anyContent = anisette.count > 0;
    if (!anyContent && !accountAvailable && !certAvailable) {
        if (error) *error = SideloadError(@"没有可备份的侧载信息：钥匙串扫描未开放，Anisette 偏好里也没有可导出的键");
        return nil;
    }

    NSDictionary *payload = @{
        @"format": kFormat,
        @"created": @(NSDate.date.timeIntervalSince1970),
        @"categories": selected,
        @"selection": @{
            kCatAccount: @(wantsAccount),
            kCatCert: @(wantsCert),
            kCatAnisette: @(wantsAnisette)
        },
        @"unavailable": @{
            kCatAccount: @(!accountAvailable),
            kCatCert: @(!certAvailable)
        },
        @"account": wantsAccount && accountAvailable
            ? @{} : @{@"unavailable": @YES, @"reason": @"keychain-scan-not-permitted"},
        @"cert": wantsCert && certAvailable
            ? @{} : @{@"unavailable": @YES, @"reason": @"keychain-scan-not-permitted"},
        @"anisette": @{@"prefs": anisette},
        @"note": @"本文件不含 Apple ID / 证书私钥；账户与证书需要钥匙串访问，当前版本未做。"
    };
    return [NSJSONSerialization dataWithJSONObject:payload
        options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:error];
}

+ (NSURL *)exportToFolder:(NSURL *)folder error:(NSError **)error {
    NSString *folderPath = FolderPath(folder);
    NSFileManager *manager = NSFileManager.defaultManager;
    if (!folderPath.length || ![manager fileExistsAtPath:folderPath isDirectory:NULL]) {
        if (error) *error = SideloadError(@"请先选择备份目录");
        return nil;
    }
    NSData *data = [self exportDataWithError:error];
    if (!data) return nil;

    NSString *base = [@"SideStoreInfoBackup-" stringByAppendingString:TimestampName(NSDate.date)];
    for (int attempt = 1; attempt <= 99; attempt++) {
        NSString *name = attempt == 1
            ? [base stringByAppendingString:@".json"]
            : [NSString stringWithFormat:@"%@-%d.json", base, attempt];
        NSURL *url = SideloadChildURL(folder, name);
        if (!url) {
            if (error) *error = SideloadError(@"备份文件名不可用");
            return nil;
        }
        if (WritePrivateFile(url.path, data)) {
            [SideloadPrefs() setObject:url.path forKey:kSideloadLastExportKey];
            [SideloadPrefs() synchronize];
            return url;
        }
        if (![manager fileExistsAtPath:url.path]) {
            if (error) *error = SideloadError(@"备份文件写入失败");
            return nil;
        }
    }
    if (error) *error = SideloadError(@"备份文件名重复，无法写入");
    return nil;
}

+ (BOOL)restoreFromURL:(NSURL *)archive error:(NSError **)error {
    NSString *path = FolderPath(archive);
    if (!path.length || ![archive.pathExtension.lowercaseString isEqualToString:@"json"]) {
        if (error) *error = SideloadError(@"请选择 SideStoreInfoBackup-*.json 文件");
        return NO;
    }
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:error];
    if (!data) return NO;
    id payload = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![payload isKindOfClass:NSDictionary.class] || ![((NSDictionary *)payload)[@"format"] isEqual:kFormat]) {
        if (error) *error = SideloadError(@"不是本插件导出的侧载信息备份");
        return NO;
    }
    NSDictionary *file = payload;
    /* 只回溯 categories 三选一，其余键按白名单读，绝不接受任意键写偏好。 */
    NSDictionary *selection = [file[@"selection"] isKindOfClass:NSDictionary.class] ? file[@"selection"] : @{};
    NSMutableArray<NSString *> *restored = [NSMutableArray array];
    for (NSString *category in self.categories) {
        id flag = selection[category];
        if (![flag isKindOfClass:NSNumber.class]) continue;
        [SideloadPrefs() setBool:[flag boolValue] forKey:CategoryKey(category)];
        [restored addObject:category];
    }
    if (restored.count) {
        NSMutableArray<NSString *> *list = [NSMutableArray array];
        for (NSString *category in self.categories)
            if (StoredSelection(category)) [list addObject:category];
        WriteSelectionArray(list);
    }

    /* Anisette 偏好：只写 key 通过 anisette 判定的项，其它键忽略。 */
    NSUInteger anisetteRestored = 0;
    id anisette = file[@"anisette"];
    NSArray<NSDictionary *> *entries = [anisette isKindOfClass:NSDictionary.class]
        && [((NSDictionary *)anisette)[@"prefs"] isKindOfClass:NSArray.class]
        ? ((NSDictionary *)anisette)[@"prefs"] : @[];
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) continue;
        NSString *key = entry[@"key"];
        id value = ValueFromJSONSafe(entry[@"value"]);
        if (!IsAnisetteKey(key) || !value) continue;
        [NSUserDefaults.standardUserDefaults setObject:value forKey:key];
        anisetteRestored++;
    }
    if (anisetteRestored) [NSUserDefaults.standardUserDefaults synchronize];

    if (!restored.count && !anisetteRestored) {
        if (error) *error = SideloadError(@"这个备份里没有可还原的项目");
        return NO;
    }
    return YES;
}

@end
