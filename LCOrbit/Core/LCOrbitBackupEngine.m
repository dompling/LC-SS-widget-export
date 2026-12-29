#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitHost.h"
#import "LCOrbitStorage.h"
#import "LCOrbitSideloadBackup.h"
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

static NSString *const BEManifest = @"LCOrbitManifest.json";

static NSSet *BEExcludedFolders(NSDictionary *roots, NSDictionary *preferences) {
    id raw = preferences[@"LCFloatingMenu.backupExcludeApps"];
    NSMutableSet *excluded = [NSMutableSet set];
    if ([raw isKindOfClass:NSArray.class]) [excluded addObjectsFromArray:raw];
    if ([raw isKindOfClass:NSDictionary.class]) {
        for (NSString *key in raw) if ([raw[key] boolValue]) [excluded addObject:key];
    }
    NSMutableSet *folders = [NSMutableSet set];
    if (!excluded.count) return folders;
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *key in roots) {
        NSString *base = roots[key];
        if ([LCOrbitBackupRootKey(key) isEqual:@"appgroup"]) base = [base stringByAppendingPathComponent:@"LiveContainer"];
        else if (![LCOrbitBackupRootKey(key) isEqual:@"documents"]) continue;
        NSString *apps = [base stringByAppendingPathComponent:@"Applications"];
        for (NSString *name in [files contentsOfDirectoryAtPath:apps error:NULL]) {
            if (![name hasSuffix:@".app"]) continue;
            NSString *folder = [apps stringByAppendingPathComponent:name];
            NSDictionary *local = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"LCAppInfo.plist"]];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"Info.plist"]];
            NSString *bundle = local[@"LCOrignalBundleIdentifier"] ?: info[@"CFBundleIdentifier"];
            if (![excluded containsObject:bundle] && ![excluded containsObject:local[@"LCDataUUID"]]) continue;
            [folders addObject:name.lowercaseString];
            id uuid = local[@"LCDataUUID"];
            if ([uuid isKindOfClass:NSString.class]) [folders addObject:[uuid lowercaseString]];
            id containers = local[@"LCContainers"] ?: local[@"containers"];
            if ([containers isKindOfClass:NSArray.class]) for (id item in containers) {
                id identifier = [item isKindOfClass:NSDictionary.class] ? item[@"folderName"] : item;
                if ([identifier isKindOfClass:NSString.class]) [folders addObject:[identifier lowercaseString]];
            }
        }
        NSString *data = [base stringByAppendingPathComponent:@"Data/Application"];
        for (NSString *name in [files contentsOfDirectoryAtPath:data error:NULL]) {
            NSString *path = [[data stringByAppendingPathComponent:name] stringByAppendingPathComponent:@"LCContainerInfo.plist"];
            NSString *owner = [NSDictionary dictionaryWithContentsOfFile:path][@"appIdentifier"];
            if ([excluded containsObject:owner] || [excluded containsObject:name]) [folders addObject:name.lowercaseString];
        }
    }
    return folders;
}

static BOOL BEInclude(NSString *path, NSDictionary *preferences, NSSet *excluded) {
    if (!LCOrbitBackupAllowed(path)) return NO;
    NSArray *parts = [path.lowercaseString componentsSeparatedByString:@"/"];
    BOOL cache = [preferences[@"LCFloatingMenu.backupExcludeCache"] boolValue];
    BOOL temporary = [preferences[@"LCFloatingMenu.backupExcludeTmp"] boolValue];
    BOOL sideStore = [preferences[@"LCFloatingMenu.backupExcludeSideStore"] boolValue];
    for (NSString *part in parts) {
        if ([excluded containsObject:part]) return NO;
        if (cache && [@[@"cache",@"caches",@"urcache",@"httpstorages",@"webkit",@"saved application state"] containsObject:part]) return NO;
        if (temporary && [part isEqual:@"tmp"]) return NO;
        if (sideStore && [part isEqual:@"sidestore.app"]) return NO;
    }
    return !temporary || ![@[@"tmp",@"temp",@"part"] containsObject:path.pathExtension.lowercaseString];
}

static NSDictionary *BEReadManifest(LCOrbitBackupZipReader *reader) {
    LCOrbitBackupZipEntry *entry = [reader entryNamed:BEManifest];
    if (!entry) return @{};
    NSData *data = [reader dataForEntry:entry maxSize:64 * 1024 * 1024];
    id manifest = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![manifest isKindOfClass:NSDictionary.class] || ![manifest[@"sha256"] isKindOfClass:NSDictionary.class] ||
        ![manifest[@"skipped"] isKindOfClass:NSNumber.class]) return nil;
    return manifest;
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
    NSDictionary *preferences = LCOrbitStorage.preferences.dictionaryRepresentation;
    BOOL keepOnly = [preferences[@"LCFloatingMenu.backupKeepOnly"] boolValue];
    NSSet *excluded = BEExcludedFolders(roots, preferences);
    NSUInteger skipped = 0;
    if (keepOnly) {
        NSData *payload = [LCOrbitSideloadBackup exportDataWithError:error];
        NSString *name = [NSString stringWithFormat:@"documents/SideStoreInfoBackup-%@.json", NSUUID.UUID.UUIDString];
        if (!payload || ![writer addData:payload name:name mode:0600]) {
            [writer abort];
            unlink(temporary.fileSystemRepresentation);
            if (payload && error) *error = BEError(@"无法写入侧载保留项");
            return nil;
        }
        byteCount = payload.length;
        fileCount = 1;
    }
    NSMutableSet<NSString *> *seenRoots = [NSMutableSet set];
    for (NSString *name in (keepOnly ? @[] : roots.allKeys)) {
        NSString *rootPath = roots[name];
        NSString *canonical = BECanonical(rootPath);
        if (!canonical.length || [seenRoots containsObject:canonical]) continue;
        [seenRoots addObject:canonical];
        NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:rootPath];
        for (NSString *relative in enumerator) {
            NSString *full = [rootPath stringByAppendingPathComponent:relative];
            NSString *archiveName = [name stringByAppendingPathComponent:relative];
            if (!BEInclude(archiveName, preferences, excluded)) {
                [enumerator skipDescendants];
                skipped++;
                continue;
            }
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
                skipped++;
                continue;
            }
            fileCount++;
            byteCount += [attrs[NSFileSize] unsignedLongLongValue];
            if (progress) progress(fileCount, byteCount);
        }
    }
    NSMutableDictionary *digests = [NSMutableDictionary dictionary];
    for (LCOrbitBackupZipEntry *entry in writer.entries) digests[entry.name] = entry.digest;
    NSData *manifest = [NSJSONSerialization dataWithJSONObject:@{@"sha256":digests, @"skipped":@(skipped)}
        options:0 error:NULL];
    if (!fileCount || !manifest.length || manifest.length > 64 * 1024 * 1024 ||
        ![writer addData:manifest name:BEManifest mode:0600] || ![writer finish] ||
        renamex_np(temporary.fileSystemRepresentation, archive.fileSystemRepresentation, RENAME_EXCL)) {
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
    NSDictionary *manifest = BEReadManifest(reader);
    NSDictionary *digests = manifest[@"sha256"];
    NSMutableSet *names = [NSMutableSet set];
    unsigned long long bytes = 0;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if ([entry.name hasSuffix:@"/"] || [entry.name isEqual:BEManifest]) continue;
        NSString *digest = [reader digestForEntry:entry toFd:-1];
        if (!digest || [names containsObject:entry.name] || (digests && ![digest isEqual:digests[entry.name]])) {
            if (error) *error = BEError([@"校验失败：" stringByAppendingString:entry.name]);
            return nil;
        }
        [names addObject:entry.name];
        bytes += entry.size;
    }
    if (!manifest || !names.count || (digests && digests.count != names.count)) {
        if (error) *error = BEError(@"归档为空或清单不完整");
        return nil;
    }
    return @{@"archive":archive.path, @"files":@(names.count), @"bytes":@(bytes), @"skipped":manifest[@"skipped"] ?: @0};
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
        if (![groupPaths isKindOfClass:NSDictionary.class] || !groupPaths.count) {
            if (error) *error = BEError(@"所选分组已失效");
            return NO;
        }
        [wanted unionSet:[NSSet setWithArray:groupPaths.allKeys]];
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
    if (!plan.count || plan.count != wanted.count) {
        if (error) *error = BEError(@"所选文件缺失或重复");
        return NO;
    }
    NSDictionary *manifest = BEReadManifest(reader);
    NSMutableSet *destinations = [NSMutableSet set];
    NSMutableDictionary *mapped = [NSMutableDictionary dictionary];
    for (NSString *key in roots) {
        NSString *canonical = LCOrbitBackupRootKey(key);
        if (canonical) mapped[canonical] = roots[key];
    }
    for (LCOrbitBackupZipEntry *entry in plan) {
        NSArray *parts = [entry.name componentsSeparatedByString:@"/"];
        NSString *key = LCOrbitBackupRootKey(parts.firstObject);
        NSString *root = key ? mapped[key] : nil;
        if (![root isKindOfClass:NSString.class] || !root.isAbsolutePath) {
            if (error) *error = BEError([@"无法映射备份根目录：" stringByAppendingString:parts.firstObject]);
            return NO;
        }
        NSString *destination = [root stringByAppendingPathComponent:[entry.name substringFromIndex:[parts.firstObject length]+1]];
        NSString *identity = destination.lowercaseString.precomposedStringWithCanonicalMapping;
        entry.digest = [reader digestForEntry:entry toFd:-1];
        if (!manifest || !entry.digest.length || [destinations containsObject:identity] ||
            (manifest[@"sha256"] && ![entry.digest isEqual:manifest[@"sha256"][entry.name]]) ||
            !LCOrbitBackupInstall(reader, entry, root, entry.digest, YES)) {
            if (error) *error = BEError([@"恢复预检失败：" stringByAppendingString:entry.name]);
            return NO;
        }
        [destinations addObject:identity];
    }
    NSUInteger files = 0, failed = 0;
    unsigned long long bytes = 0;
    for (LCOrbitBackupZipEntry *entry in plan) {
        NSString *key = LCOrbitBackupRootKey([entry.name componentsSeparatedByString:@"/"].firstObject);
        if (!LCOrbitBackupInstall(reader, entry, mapped[key], entry.digest, NO)) {
            failed++;
            continue;
        }
        files++;
        bytes += entry.size;
        if (progress) progress(files, bytes);
    }
    if (failed || !files) {
        if (error) *error = BEError([NSString stringWithFormat:@"%lu 个文件恢复失败", (unsigned long)failed]);
        return NO;
    }
    return YES;
}

@end
