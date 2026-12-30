#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitHost.h"
#import "LCOrbitStorage.h"
#import "LCOrbitSideloadBackup.h"
#import <sys/stat.h>
#import <unistd.h>
#import <stdio.h>
#import <fcntl.h>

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


static NSDictionary *BEMirrorIndex(LCOrbitBackupZipReader *reader, NSDictionary *manifest) {
    NSDictionary *index = manifest[@"mirror"];
    if (![index isKindOfClass:NSDictionary.class] || ![index[@"version"] isEqual:@1] ||
        ![index[@"directories"] isKindOfClass:NSArray.class] || ![index[@"directories"] count] ||
        ![index[@"filters"] isKindOfClass:NSDictionary.class] ||
        ![index[@"excluded"] isKindOfClass:NSArray.class]) return nil;
    for (NSString *key in @[@"LCFloatingMenu.backupExcludeCache", @"LCFloatingMenu.backupExcludeTmp",
                            @"LCFloatingMenu.backupExcludeSideStore"]) {
        if (![index[@"filters"][key] isKindOfClass:NSNumber.class]) return nil;
    }
    for (id item in index[@"excluded"]) if (![item isKindOfClass:NSString.class]) return nil;
    NSMutableSet *dirs = [NSMutableSet set];
    for (NSString *dir in index[@"directories"]) {
        if (![dir isKindOfClass:NSString.class] || !LCOrbitBackupAllowed(dir) ||
            !LCOrbitBackupRootKey(dir.pathComponents.firstObject) || [dirs containsObject:dir]) return nil;
        [dirs addObject:dir];
    }
    NSMutableSet *seen = [NSMutableSet set];
    BOOL scoped = NO;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        NSString *path = entry.name;
        if ([seen containsObject:path]) return nil;
        [seen addObject:path];
        if ([path isEqual:BEManifest]) continue;
        if (!LCOrbitBackupAllowed(path) || !LCOrbitBackupRootKey(path.pathComponents.firstObject) ||
            S_ISLNK(entry.mode) || [dirs containsObject:path] ||
            ![manifest[@"sha256"][path] isKindOfClass:NSString.class]) return nil;
        NSString *parent = path.stringByDeletingLastPathComponent;
        while (parent.pathComponents.count > 1) {
            if (![dirs containsObject:parent]) return nil;
            parent = parent.stringByDeletingLastPathComponent;
        }
        if ([dirs containsObject:LCOrbitBackupScope(path)]) scoped = YES;
    }
    if (!scoped || seen.count != [manifest[@"sha256"] count]+1) return nil;
    return index;
}

static int BEOpenDirectory(NSString *root, NSString *relative, BOOL create) {
    int parent = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY);
    if (parent < 0) return -1;
    for (NSString *part in relative.pathComponents) {
        const char *name = part.fileSystemRepresentation;
        if (create && mkdirat(parent, name, 0700) && errno != EEXIST) { close(parent); return -1; }
        int next = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        close(parent);
        if (next < 0) return -1;
        parent = next;
    }
    return parent;
}

static NSString *BERelative(NSString *path) {
    return [path substringFromIndex:[path.pathComponents.firstObject length]+1];
}

static NSDictionary *BEMirrorPlan(NSDictionary *index, NSDictionary *mapped, NSSet *wanted,
                                  NSDictionary *digests, NSString *archive) {
    NSMutableSet *scopes = [NSMutableSet set];
    NSMutableSet *known = [NSMutableSet set];
    for (NSString *path in digests) [known addObject:path.lowercaseString.precomposedStringWithCanonicalMapping];
    for (NSString *path in wanted) {
        NSString *scope = LCOrbitBackupScope(path);
        if (scope && ![scope isEqual:path]) [scopes addObject:scope];
    }
    if (!scopes.count) return nil;
    NSMutableArray *directories = [NSMutableArray array];
    for (NSString *dir in index[@"directories"]) {
        if ([scopes containsObject:LCOrbitBackupScope(dir)]) [directories addObject:dir];
    }
    NSDictionary *preferences = LCOrbitStorage.preferences.dictionaryRepresentation;
    NSMutableSet *excluded = [NSMutableSet setWithArray:index[@"excluded"]];
    [excluded unionSet:BEExcludedFolders(mapped, preferences)];
    NSMutableDictionary *extras = [NSMutableDictionary dictionary];
    struct stat source;
    if (stat(archive.fileSystemRepresentation, &source)) return nil;
    for (NSString *scope in scopes) {
        NSString *root = mapped[LCOrbitBackupRootKey(scope.pathComponents.firstObject)];
        NSString *base = [root stringByAppendingPathComponent:BERelative(scope)];
        struct stat info;
        if (lstat(base.fileSystemRepresentation, &info)) {
            if (errno == ENOENT) continue;
            return nil;
        }
        if (!S_ISDIR(info.st_mode)) return nil;
        __block BOOL readable = YES;
        NSDirectoryEnumerator *items = [NSFileManager.defaultManager
            enumeratorAtURL:[NSURL fileURLWithPath:base isDirectory:YES] includingPropertiesForKeys:@[] options:0
            errorHandler:^BOOL(NSURL *url, NSError *error) { readable = NO; return NO; }];
        if (!items) return nil;
        for (NSURL *url in items) @autoreleasepool {
            if (![url.path hasPrefix:[base stringByAppendingString:@"/"]]) return nil;
            NSString *path = [scope stringByAppendingPathComponent:[url.path substringFromIndex:base.length+1]];
            struct stat item;
            if (lstat(url.fileSystemRepresentation, &item)) return nil;
            if (!BEInclude(path, index[@"filters"], excluded) || !BEInclude(path, preferences, excluded) ||
                ![LCOrbitBackupScope(path) isEqual:scope]) {
                if (S_ISDIR(item.st_mode)) [items skipDescendants];
                continue;
            }
            if (!S_ISREG(item.st_mode) || item.st_nlink != 1 ||
                (source.st_dev == item.st_dev && source.st_ino == item.st_ino) ||
                [known containsObject:path.lowercaseString.precomposedStringWithCanonicalMapping]) continue;
            extras[path] = [NSData dataWithBytes:&item length:sizeof(item)];
        }
        if (!readable) return nil;
    }
    return @{@"directories":directories, @"extras":extras};
}

static BOOL BEIsolateExtra(NSString *root, NSString *path, NSData *identity, NSString *quarantine) {
    NSString *folder = BERelative(path).stringByDeletingLastPathComponent;
    int parent = BEOpenDirectory(root, folder, NO);
    if (parent < 0) return NO;
    int target = BEOpenDirectory(root, [quarantine stringByAppendingPathComponent:folder], YES);
    const char *name = path.lastPathComponent.fileSystemRepresentation;
    struct stat current, original;
    [identity getBytes:&original length:sizeof(original)];
    BOOL ok = target >= 0 && !fstatat(parent, name, &current, AT_SYMLINK_NOFOLLOW) &&
        S_ISREG(current.st_mode) && current.st_nlink == 1 && current.st_dev == original.st_dev &&
        current.st_ino == original.st_ino && current.st_size == original.st_size &&
        current.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec &&
        current.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec &&
        !renameatx_np(parent, name, target, name, RENAME_EXCL);
    if (target >= 0) close(target);
    close(parent);
    return ok;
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
    return [self createArchiveAtURL:archive roots:roots progress:progress status:nil error:error];
}

+ (NSDictionary *)createArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots
                           progress:(LCOrbitBackupProgress)progress status:(LCOrbitBackupStatus)status error:(NSError **)error {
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
    NSMutableArray<NSString *> *directories = [NSMutableArray array];
    NSMutableArray<NSString *> *inputs = [NSMutableArray array];
    unsigned long long totalBytes = 0;
    __block BOOL complete = !keepOnly;
    if (status) status(@"扫描备份内容", 0, 0, -1);
    for (NSString *name in (keepOnly ? @[] : roots.allKeys)) {
        NSString *rootPath = roots[name];
        NSString *canonical = BECanonical(rootPath);
        if (!canonical.length || [seenRoots containsObject:canonical]) continue;
        [seenRoots addObject:canonical];
        NSURL *base = [NSURL fileURLWithPath:canonical isDirectory:YES];
        NSDirectoryEnumerator *enumerator = [fm enumeratorAtURL:base includingPropertiesForKeys:@[]
            options:0 errorHandler:^BOOL(NSURL *url, NSError *failure) {
                complete = NO;
                return YES;
            }];
        if (!enumerator) complete = NO;
        for (NSURL *url in enumerator) @autoreleasepool {
            NSString *full = url.path;
            if (![full hasPrefix:[canonical stringByAppendingString:@"/"]]) { complete = NO; continue; }
            NSString *relative = [full substringFromIndex:canonical.length+1];
            NSString *archiveName = [name stringByAppendingPathComponent:relative];
            struct stat input;
            if (lstat(full.fileSystemRepresentation, &input)) { complete = NO; skipped++; continue; }
            if (!BEInclude(archiveName, preferences, excluded)) {
                if (S_ISDIR(input.st_mode)) [enumerator skipDescendants];
                skipped++;
                continue;
            }
            if (S_ISDIR(input.st_mode)) { [directories addObject:archiveName]; continue; }
            if (!S_ISREG(input.st_mode) || (input.st_dev == output.st_dev && input.st_ino == output.st_ino)) continue;
            [inputs addObject:archiveName];
            totalBytes += input.st_size;
            if (status && inputs.count % 256 == 0) status(@"扫描备份内容", inputs.count, totalBytes, -1);
        }
    }
    for (NSString *archiveName in inputs) @autoreleasepool {
            NSString *name = archiveName.pathComponents.firstObject;
            NSString *full = [roots[name] stringByAppendingPathComponent:[archiveName substringFromIndex:name.length+1]];
            NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
            if (!attrs) { complete = NO; skipped++; continue; }
            int fdError = 0;
            NSString *stage = nil;
            time_t mtime = [attrs[NSFileModificationDate] timeIntervalSince1970];
            uint32_t mode = (uint32_t)[attrs[NSFilePosixPermissions] unsignedShortValue];
            if (![writer addFile:full name:archiveName mode:mode mtime:mtime
                        progress:^(unsigned long long inFile) {
                            if (status) status(@"写入备份", fileCount, byteCount + inFile,
                                MIN(.99, (double)(byteCount + inFile) / MAX(1ULL, totalBytes)));
                        }
                           stage:&stage err:&fdError]) {
                if ([stage isEqual:@"zip-write"] || writer.fd < 0) {
                    [writer abort];
                    unlink(temporary.fileSystemRepresentation);
                    if (error) *error = BEError(@"写入备份条目失败");
                    return nil;
                }
                complete = NO;
                skipped++;
                continue;
            }
            fileCount++;
            byteCount += writer.entries.lastObject.size;
            if (progress) progress(fileCount, byteCount);
            if (status) status(@"写入备份", fileCount, byteCount, MIN(.99, (double)byteCount / MAX(1ULL, totalBytes)));
    }
    if (status) status(@"保存清单", fileCount, byteCount, .99);
    NSMutableDictionary *digests = [NSMutableDictionary dictionary];
    for (LCOrbitBackupZipEntry *entry in writer.entries) digests[entry.name] = entry.digest;
    NSMutableDictionary *index = [@{@"sha256":digests, @"skipped":@(skipped)} mutableCopy];
    if (complete && directories.count) {
        NSMutableDictionary *filters = [NSMutableDictionary dictionary];
        for (NSString *key in @[@"LCFloatingMenu.backupExcludeCache", @"LCFloatingMenu.backupExcludeTmp",
                                @"LCFloatingMenu.backupExcludeSideStore"]) filters[key] = @([preferences[key] boolValue]);
        index[@"mirror"] = @{@"version":@1, @"directories":directories, @"filters":filters,
                             @"excluded":excluded.allObjects};
    }
    NSData *manifest = [NSJSONSerialization dataWithJSONObject:index options:0 error:NULL];
    if (!fileCount || !manifest.length || manifest.length > 64 * 1024 * 1024 ||
        ![writer addData:manifest name:BEManifest mode:0600] || ![writer finish] ||
        renamex_np(temporary.fileSystemRepresentation, archive.fileSystemRepresentation, RENAME_EXCL)) {
        [writer abort];
        unlink(temporary.fileSystemRepresentation);
        if (error) *error = BEError(@"写入备份失败");
        return nil;
    }
    if (status) status(@"备份完成", fileCount, byteCount, 1);
    return @{@"archive": archive.path, @"files": @(fileCount), @"bytes": @(byteCount)};
}

+ (NSDictionary *)verifyArchiveAtURL:(NSURL *)archive error:(NSError **)error {
    return [self verifyArchiveAtURL:archive status:nil error:error];
}

+ (NSDictionary *)verifyArchiveAtURL:(NSURL *)archive status:(LCOrbitBackupStatus)status error:(NSError **)error {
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
    unsigned long long total = 0;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if (![entry.name hasSuffix:@"/"] && ![entry.name isEqual:BEManifest]) total += entry.size;
    }
    if (status) status(@"校验备份", 0, 0, 0);
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if ([entry.name hasSuffix:@"/"] || [entry.name isEqual:BEManifest]) continue;
        if (status) reader.readProgress = ^(unsigned long long current) {
            status(@"校验备份", names.count, bytes + current, MIN(.99, (double)(bytes + current) / MAX(1ULL, total)));
        };
        NSString *digest = [reader digestForEntry:entry toFd:-1];
        if (!digest || [names containsObject:entry.name] || (digests && ![digest isEqual:digests[entry.name]])) {
            if (error) *error = BEError([@"校验失败：" stringByAppendingString:entry.name]);
            return nil;
        }
        [names addObject:entry.name];
        bytes += entry.size;
        if (status) status(@"校验备份", names.count, bytes, MIN(.99, (double)bytes / MAX(1ULL, total)));
    }
    if (!manifest || !names.count || (digests && digests.count != names.count)) {
        if (error) *error = BEError(@"归档为空或清单不完整");
        return nil;
    }
    if (status) status(@"校验通过", names.count, bytes, 1);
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
    NSDictionary *manifest = BEReadManifest(reader);
    if (!manifest) {
        if (error) *error = BEError(@"备份清单损坏，无法安全恢复");
        return nil;
    }
    NSMutableDictionary *catalog = [LCOrbitBackupGroups(reader) mutableCopy];
    if (BEMirrorIndex(reader, manifest)) {
        catalog[@"mirrorID"] = [reader digestForEntry:[reader entryNamed:BEManifest] toFd:-1];
    }
    return catalog.copy;
}

+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection mirror:(BOOL)mirror
                 progress:(LCOrbitBackupProgress)progress error:(NSError **)error {
    return [self mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:mirror
                          progress:progress status:nil error:error];
}

+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection mirror:(BOOL)mirror
                 progress:(LCOrbitBackupProgress)progress status:(LCOrbitBackupStatus)status error:(NSError **)error {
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
    if (status) status(@"读取恢复清单", 0, 0, -1);
    NSDictionary *manifest = BEReadManifest(reader);
    NSDictionary *index = mirror ? BEMirrorIndex(reader, manifest) : nil;
    if (mirror && (!index || ![catalog[@"mirrorID"] isEqual:[reader digestForEntry:[reader entryNamed:BEManifest] toFd:-1]] ||
                   ![catalog[@"paths"] isEqual:LCOrbitBackupGroups(reader)[@"paths"]])) {
        if (error) *error = BEError(@"归档缺少完整目录清单或备份已变化，请重新选择或使用合并恢复");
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
    NSMutableSet *destinations = [NSMutableSet set];
    NSMutableDictionary *mapped = [NSMutableDictionary dictionary];
    for (NSString *key in roots) {
        NSString *canonical = LCOrbitBackupRootKey(key);
        if (canonical) mapped[canonical] = roots[key];
    }
    unsigned long long total = 0, checked = 0;
    for (LCOrbitBackupZipEntry *entry in plan) total += entry.size;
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
        NSUInteger verified = destinations.count;
        if (status) reader.readProgress = ^(unsigned long long current) {
            status(@"校验所选文件", verified, checked + current, .5 * (checked + current) / MAX(1ULL, total));
        };
        entry.digest = [reader digestForEntry:entry toFd:-1];
        checked += entry.size;
        if (!manifest || !entry.digest.length || [destinations containsObject:identity] ||
            (manifest[@"sha256"] && ![entry.digest isEqual:manifest[@"sha256"][entry.name]]) ||
            !LCOrbitBackupInstall(reader, entry, root, entry.digest, YES)) {
            if (error) *error = BEError([@"恢复预检失败：" stringByAppendingString:entry.name]);
            return NO;
        }
        [destinations addObject:identity];
    }
    reader.readProgress = nil;
    NSDictionary *cleanup = nil;
    if (mirror) {
        if (status) status(@"检查镜像范围", plan.count, checked, .5);
        cleanup = BEMirrorPlan(index, mapped, wanted, manifest[@"sha256"], archive.path);
        if (!cleanup) {
            if (error) *error = BEError(@"所选内容没有可镜像的目录，或目录不可安全读取。请使用合并恢复。");
            return NO;
        }
        for (NSString *dir in cleanup[@"directories"]) {
            NSString *root = mapped[LCOrbitBackupRootKey(dir.pathComponents.firstObject)];
            int descriptor = BEOpenDirectory(root, BERelative(dir), YES);
            if (descriptor < 0) {
                if (error) *error = BEError([@"无法恢复目录：" stringByAppendingString:dir]);
                return NO;
            }
            close(descriptor);
        }
    }
    NSUInteger files = 0, failed = 0;
    unsigned long long bytes = 0;
    for (LCOrbitBackupZipEntry *entry in plan) {
        NSString *key = LCOrbitBackupRootKey([entry.name componentsSeparatedByString:@"/"].firstObject);
        if (status) reader.readProgress = ^(unsigned long long current) {
            status(@"恢复所选文件", files, bytes + current, .5 + .49 * (bytes + current) / MAX(1ULL, total));
        };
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
    NSDictionary *extras = cleanup[@"extras"];
    NSString *quarantine = [@".lcorbit-mirror-" stringByAppendingString:NSUUID.UUID.UUIDString];
    if (extras.count && status) status(@"隔离镜像范围内的多余文件", files, bytes, .99);
    for (NSString *path in extras) {
        NSString *root = mapped[LCOrbitBackupRootKey(path.pathComponents.firstObject)];
        if (!BEIsolateExtra(root, path, extras[path], quarantine)) {
            if (error) *error = BEError([NSString stringWithFormat:@"文件已变化或无法移动：%@。已停止清理，已移动的文件保留在 %@。", path, quarantine]);
            return NO;
        }
    }
    if (status) status(extras.count ? [NSString stringWithFormat:@"已隔离 %lu 个多余文件，保存在各自根目录下的 %@", (unsigned long)extras.count, quarantine] : @"恢复完成", files, bytes, 1);
    return YES;
}

@end
