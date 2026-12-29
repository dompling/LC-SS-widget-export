#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitHost.h"
#import <sys/stat.h>
#import <unistd.h>

static NSString *BEDocs(void) {
    const char *home = getenv("LC_HOME_PATH");
    if (home && home[0]) return [[NSString stringWithUTF8String:home] stringByAppendingPathComponent:@"Documents"];
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
}

static NSError *BEError(NSString *message) {
    return [NSError errorWithDomain:@"LCOrbit.Backup" code:1
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSString *BECanonical(NSString *path) {
    char buffer[PATH_MAX];
    if (realpath(path.fileSystemRepresentation, buffer)) return [NSString stringWithUTF8String:buffer];
    return path.stringByStandardizingPath;
}

@implementation LCOrbitBackupEngine

+ (NSDictionary<NSString *, NSString *> *)roots {
    NSMutableDictionary *roots = [NSMutableDictionary dictionary];
    NSString *docs = BEDocs();
    if (docs.length) {
        roots[@"documents"] = docs;
        NSString *library = [[docs stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Library"];
        if ([NSFileManager.defaultManager fileExistsAtPath:library]) roots[@"library"] = library;
    }
    NSString *group = [LCOrbitHost appGroupPath];
    if (group.length) roots[@"appgroup"] = group;
    return roots.copy;
}

+ (NSDictionary *)createArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots
                           progress:(LCOrbitBackupProgress)progress error:(NSError **)error {
    if (!archive.isFileURL || !roots.count) {
        if (error) *error = BEError(@"备份位置不可用");
        return nil;
    }
    LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:archive.path];
    if (!writer) {
        if (error) *error = BEError(@"无法创建备份文件");
        return nil;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSUInteger fileCount = 0;
    unsigned long long byteCount = 0;
    NSMutableSet<NSString *> *seenRoots = [NSMutableSet set];
    for (NSString *name in roots) {
        NSString *rootPath = roots[name];
        NSString *canonical = BECanonical(rootPath);
        if (!canonical.length || [seenRoots containsObject:canonical]) continue;
        [seenRoots addObject:canonical];
        NSArray<NSString *> *subpaths = [fm subpathsOfDirectoryAtPath:rootPath error:NULL] ?: @[];
        for (NSString *relative in subpaths) {
            NSString *full = [rootPath stringByAppendingPathComponent:relative];
            NSString *archiveName = [name stringByAppendingPathComponent:relative];
            if (!LCOrbitBackupAllowed(archiveName)) continue;
            NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
            if (!attrs) continue;
            if ([attrs[NSFileType] isEqual:NSFileTypeDirectory]) continue;
            int fdError = 0;
            NSString *stage = nil;
            time_t mtime = [attrs[NSFileModificationDate] timeIntervalSince1970];
            uint32_t mode = (uint32_t)[attrs[NSFilePosixPermissions] unsignedShortValue];
            if (![writer addFile:full name:archiveName mode:mode mtime:mtime
                        progress:^(unsigned long long inFile) { (void)inFile; }
                           stage:&stage err:&fdError]) continue;
            fileCount++;
            byteCount += [attrs[NSFileSize] unsignedLongLongValue];
            if (progress) progress(fileCount, byteCount);
        }
    }
    if (![writer finish]) {
        [writer abort];
        if (error) *error = BEError(@"写入备份失败");
        return nil;
    }
    return @{@"archive": archive.path, @"files": @(fileCount), @"bytes": @(byteCount)};
}

+ (NSDictionary *)verifyArchiveAtURL:(NSURL *)archive error:(NSError **)error {
    if (!archive.isFileURL) {
        if (error) *error = BEError(@"备份文件不可用");
        return nil;
    }
    LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:archive.path];
    if (!reader) {
        if (error) *error = BEError(@"备份文件损坏或不可读");
        return nil;
    }
    NSUInteger files = 0;
    unsigned long long bytes = 0;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if ([entry.name hasSuffix:@"/"]) continue;
        files++;
        bytes += entry.size;
    }
    return @{@"archive": archive.path, @"files": @(files), @"bytes": @(bytes)};
}

+ (NSDictionary *)restoreCatalogAtURL:(NSURL *)archive error:(NSError **)error {
    if (!archive.isFileURL) {
        if (error) *error = BEError(@"备份文件不可用");
        return nil;
    }
    LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:archive.path];
    if (!reader) {
        if (error) *error = BEError(@"备份文件损坏或不可读");
        return nil;
    }
    return LCOrbitBackupGroups(reader);
}

// 选中组覆盖到的目录前缀：路径自身、它的各级父目录。镜像删除只在这个范围里做，
// 范围外的现有文件一律不动。
static void BECollectPrefixes(NSString *path, NSMutableSet<NSString *> *into) {
    NSString *part = path;
    while (part.length && ![into containsObject:part]) {
        [into addObject:part];
        part = part.stringByDeletingLastPathComponent;
    }
}

// 现有文件是否落在选中组覆盖的前缀范围内（任何一级父目录命中即算）。
static BOOL BECoveredByPrefixes(NSString *path, NSSet<NSString *> *prefixes) {
    NSString *part = path;
    while (part.length) {
        if ([prefixes containsObject:part]) return YES;
        part = part.stringByDeletingLastPathComponent;
    }
    return NO;
}

+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection mirror:(BOOL)mirror
                 progress:(LCOrbitBackupProgress)progress error:(NSError **)error {
    if (!archive.isFileURL) {
        if (error) *error = BEError(@"备份文件不可用");
        return NO;
    }
    LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:archive.path];
    if (!reader) {
        if (error) *error = BEError(@"备份文件损坏或不可读");
        return NO;
    }
    if (!selection.count) {
        if (error) *error = BEError(@"没有选中要恢复的内容");
        return NO;
    }
    NSDictionary *titles = [catalog[@"titles"] isKindOfClass:NSDictionary.class] ? catalog[@"titles"] : nil;
    NSDictionary *paths = [catalog[@"paths"] isKindOfClass:NSDictionary.class] ? catalog[@"paths"] : nil;
    // 选中组 -> 该组在归档里的路径。空字典的组（比如只装钥匙串的组）也算选中，只是没有文件。
    NSMutableSet<NSString *> *wanted = [NSMutableSet set];
    for (NSString *group in selection) {
        NSDictionary *groupPaths = paths[group];
        if ([groupPaths isKindOfClass:NSDictionary.class]) [wanted unionSet:[NSSet setWithArray:groupPaths.allKeys]];
    }
    if (!wanted.count) {
        if (error) *error = BEError(@"所选内容在备份里没有可恢复的文件");
        return NO;
    }
    // 先把要恢复的条目挑出来：目录条目、不在白名单里的、符号链接一律不碰。
    NSMutableArray<LCOrbitBackupZipEntry *> *plan = [NSMutableArray array];
    NSMutableSet<NSString *> *prefixes = [NSMutableSet set];
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        NSString *name = entry.name;
        if ([name hasSuffix:@"/"] || !LCOrbitBackupAllowed(name) || S_ISLNK(entry.mode)) continue;
        if (![wanted containsObject:name]) continue;
        [plan addObject:entry];
        BECollectPrefixes(name, prefixes);
    }
    if (!plan.count) {
        if (error) *error = BEError(@"所选内容在备份里没有可恢复的文件");
        return NO;
    }
    // 动任何文件之前先全校验：有一个读不出来就整份放弃，现有数据一个字节都不动。
    for (LCOrbitBackupZipEntry *entry in plan) {
        if (![reader digestForEntry:entry toFd:-1].length) {
            if (error) *error = BEError([NSString stringWithFormat:@"备份文件损坏，无法读取「%@」", entry.name]);
            return NO;
        }
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSUInteger files = 0, failed = 0;
    unsigned long long bytes = 0;
    // root key -> 恢复后剩下的条目名，镜像删除拿它做对照。
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *restored = [NSMutableDictionary dictionary];
    for (LCOrbitBackupZipEntry *entry in plan) {
        NSString *name = entry.name;
        NSString *key = [name componentsSeparatedByString:@"/"].firstObject;
        NSString *root = key.length ? roots[key] : nil;
        if (![root isKindOfClass:NSString.class] || !root.length) continue;
        NSString *digest = [reader digestForEntry:entry toFd:-1];
        if (!digest.length) {
            // 校验过了还读不出来：读备份本身出问题，不是某个目标文件的问题。
            if (error) *error = BEError(@"备份文件损坏或不可读");
            return NO;
        }
        if (!LCOrbitBackupInstall(reader, entry, root, digest, NO)) {
            failed++;
            continue;
        }
        files++;
        bytes += entry.size;
        NSMutableSet<NSString *> *names = restored[key];
        if (!names) restored[key] = names = [NSMutableSet set];
        [names addObject:name];
        if (progress) progress(files, bytes);
    }
    if (failed) {
        // 有拷贝失败绝不镜像删除：删掉的可能是没拷回来的唯一副本。
        if (error) *error = BEError([NSString stringWithFormat:@"%lu 个文件恢复失败", (unsigned long)failed]);
        return NO;
    }
    // 镜像：只有整份备份都选中了才算「恢复成备份的样子」，否则忽略。
    if (mirror && titles.count && [selection isEqualToSet:[NSSet setWithArray:titles.allKeys]]) {
        for (NSString *key in restored) {
            NSString *root = roots[key];
            if (![root isKindOfClass:NSString.class] || !root.length) continue;
            NSSet<NSString *> *names = restored[key];
            NSArray<NSString *> *subpaths = [fm subpathsOfDirectoryAtPath:root error:NULL] ?: @[];
            for (NSString *relative in subpaths) {
                NSString *archiveName = [key stringByAppendingPathComponent:relative];
                if ([names containsObject:archiveName]) continue;
                // 只清选中组范围里多出来的文件；范围外的一律不动。
                if (!BECoveredByPrefixes(archiveName, prefixes)) continue;
                if (!LCOrbitBackupAllowed(archiveName)) continue;
                NSString *full = [root stringByAppendingPathComponent:relative];
                struct stat st;
                if (lstat(full.fileSystemRepresentation, &st) != 0 || S_ISDIR(st.st_mode)) continue;
                [fm removeItemAtPath:full error:NULL];
            }
        }
    }
    return YES;
}

@end
