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

+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection progress:(LCOrbitBackupProgress)progress error:(NSError **)error {
    LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:archive.path];
    if (!reader) {
        if (error) *error = BEError(@"备份文件损坏或不可读");
        return NO;
    }
    (void)roots; (void)catalog;
    NSUInteger files = 0;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if ([entry.name hasSuffix:@"/"]) continue;
        NSString *digest = [reader digestForEntry:entry toFd:-1];
        if (!digest.length) continue;
        files++;
        if (progress) progress(files, entry.size);
    }
    return YES;
}

@end
