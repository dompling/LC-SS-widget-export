#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitHost.h"
#import <sys/stat.h>
#import <unistd.h>
#import <stdio.h>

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
    NSURL *temporary = [archive.URLByDeletingLastPathComponent URLByAppendingPathComponent:
        [@".lcorbit-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:temporary.path];
    if (!writer) {
        if (error) *error = BEError(@"无法创建备份文件");
        return nil;
    }
    struct stat output;
    if (fstat(writer.fd, &output)) {
        [writer abort];
        unlink(temporary.fileSystemRepresentation);
        if (error) *error = BEError(@"无法确认备份文件身份");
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
            struct stat input;
            if (lstat(full.fileSystemRepresentation, &input) || !S_ISREG(input.st_mode) ||
                (input.st_dev == output.st_dev && input.st_ino == output.st_ino)) continue;
            NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
            if (!attrs) continue;
            int fdError = 0;
            NSString *stage = nil;
            time_t mtime = [attrs[NSFileModificationDate] timeIntervalSince1970];
            uint32_t mode = (uint32_t)[attrs[NSFilePosixPermissions] unsignedShortValue];
            if (![writer addFile:full name:archiveName mode:mode mtime:mtime
                        progress:^(unsigned long long inFile) { (void)inFile; }
                           stage:&stage err:&fdError]) {
                if ([stage isEqual:@"zip-write"] || writer.fd < 0) {
                    [writer abort];
                    unlink(temporary.fileSystemRepresentation);
                    if (error) *error = BEError(@"写入备份条目失败");
                    return nil;
                }
                continue;
            }
            fileCount++;
            byteCount += [attrs[NSFileSize] unsignedLongLongValue];
            if (progress) progress(fileCount, byteCount);
        }
    }
    if (![writer finish] || renamex_np(temporary.fileSystemRepresentation, archive.fileSystemRepresentation, RENAME_EXCL)) {
        [writer abort];
        unlink(temporary.fileSystemRepresentation);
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
    if (mirror) {
        if (error) *error = BEError(@"归档缺少完整目录清单，无法执行镜像恢复");
        return NO;
    }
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
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        NSString *name = entry.name;
        if ([name hasSuffix:@"/"] || !LCOrbitBackupAllowed(name) || S_ISLNK(entry.mode)) continue;
        if (![wanted containsObject:name]) continue;
        [plan addObject:entry];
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
    NSUInteger files = 0, failed = 0;
    unsigned long long bytes = 0;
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
        if (progress) progress(files, bytes);
    }
    if (failed) {
        // 有拷贝失败绝不镜像删除：删掉的可能是没拷回来的唯一副本。
        if (error) *error = BEError([NSString stringWithFormat:@"%lu 个文件恢复失败", (unsigned long)failed]);
        return NO;
    }
    return YES;
}

@end
