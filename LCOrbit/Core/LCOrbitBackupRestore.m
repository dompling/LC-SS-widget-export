#import "LCOrbitBackupRestore.h"
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

NSString *LCOrbitBackupRootKey(NSString *root) {
    NSString *key = root.lowercaseString;
    if ([key isEqual:@"appgroup-shared"]) return @"appgroup";
    return [@[@"documents", @"library", @"appgroup"] containsObject:key] ? key : nil;
}

BOOL LCOrbitBackupAllowed(NSString *path) {
    NSArray<NSString *> *parts = [path.lowercaseString componentsSeparatedByString:@"/"];
    if (parts.count < 2) return NO;
    NSString *root = parts.firstObject;
    if ([root isEqual:@"tmp"]) return NO;
    if ([root hasPrefix:@"appgroup"] && ![@[@"livecontainer", @"shared"] containsObject:parts[1]]) return NO;
    if ([root isEqual:@"library"] && [@[@"preferences", @"cookies", @"httpstorages", @"webkit",
        @"accounts", @"identityservices", @"keychains", @"saved application state"] containsObject:parts[1]]) return NO;
    for (NSString *part in parts) {
        if (!part.length || [part isEqual:@"."] || [part isEqual:@".."] ||
            [part containsString:@"\\"] || [part containsString:@":"] ||
            [part rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [@[@"logs", @"lcorbit", @"lcupdatechecker", @"lc orbit backups",
               @"lcfloatingmenu.json", @"cookies", @".ssh", @".netrc", @".env",
               @"webdav", @"credentials", @"secrets", @"anisette", @"sidestore"] containsObject:part] ||
            [part hasPrefix:@"lcorbitbackup-"] || [part hasPrefix:@"livecontainerbackup-"] || [part hasPrefix:@"sidestorelivecontainerbackup-"] ||
            [part hasPrefix:@"lcfloatingmenu."] || [part hasPrefix:@"lcupdatechecker."] ||
            [part hasPrefix:@".lcorbit-"] || [part containsString:@"keychain"] ||
            [part containsString:@"sideloadbackup"] || [part containsString:@"password"] ||
            [part containsString:@"credential"] || [part containsString:@"token"] ||
            [@[@"p12", @"pfx", @"key", @"pem", @"log", @"mobileprovision"] containsObject:part.pathExtension]) return NO;
    }
    return YES;
}

static NSString *BackupRestoreText(id value) {
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSString *BackupRestorePrefix(NSString *path,BOOL app){
    NSArray *parts=path.pathComponents;
    NSString *root=parts.firstObject;
    NSArray *dirs=nil;
    if([LCOrbitBackupRootKey(root) isEqual:@"documents"])dirs=app?@[@"Applications"]:@[@"Data/Application"];
    else if([LCOrbitBackupRootKey(root) isEqual:@"appgroup"])
        dirs=app?@[@"LiveContainer/Applications",@"LiveContainer/Shared/Applications",@"Shared/Applications"]:
            @[@"LiveContainer/Data/Application",@"LiveContainer/Shared/Data/Application",@"Shared/Data/Application",
              @"LiveContainer/Shared/Data",@"Shared/Data"];
    for(NSString *dir in dirs){
        NSString *base=[root stringByAppendingPathComponent:dir];
        NSUInteger index=base.pathComponents.count;
        if(parts.count<=index||![path hasPrefix:[base stringByAppendingString:@"/"]])continue;
        if(app&&![parts[index] hasSuffix:@".app"])continue;
        if(!app&&[parts[index] isEqual:@"Application"])continue;
        return [base stringByAppendingPathComponent:parts[index]];
    }
    return nil;
}

static void BackupRestoreClaim(NSMutableDictionary *claims,NSString *identifier,NSString *group){
    if(!identifier.length)return;
    if(!claims[identifier])claims[identifier]=group;
    else if(![claims[identifier] isEqual:group])claims[identifier]=NSNull.null;
}

static NSString *BackupRestoreGroup(NSString *path) {
    NSArray<NSString *> *c=[path componentsSeparatedByString:@"/"];
    if(c.count<2)return nil;
    for(NSString *part in c)if(!part.length||[part isEqual:@"."]||[part isEqual:@".."])return nil;
    if([c[0] isEqual:@"tmp"])return @"tmp";
    NSUInteger i=1;
    if([LCOrbitBackupRootKey(c[0]) isEqual:@"appgroup"]&&[c[i] isEqual:@"LiveContainer"])i++;
    BOOL shared=i<c.count&&[c[i] isEqual:@"Shared"];
    if(shared)i++;
    if(i>=c.count)return path;
    NSUInteger end=i;
    if([c[i] isEqual:@"Applications"]&&i+1<c.count)end=i+1;
    else if([c[i] isEqual:@"Data"]&&i+1<c.count)
        end=MIN(c.count-1,i+(shared?1:2));
    else if([c[i] isEqual:@"Tweaks"]&&i+1<c.count){
        end=i+1;
        if(([c[end] isEqual:@"global"]||[c[end] isEqual:@"UIAddOns"])&&end+1<c.count)end++;
    }else if([c[i] isEqual:@"LCUpdateChecker"]&&i+1<c.count)end=i+1;
    else if([c[i] isEqual:@"Library"]&&i+1<c.count)end=i+1;
    if([c[end] isEqual:@"Preferences"]&&end+1<c.count)end++;
    return [[c subarrayWithRange:NSMakeRange(0,end+1)] componentsJoinedByString:@"/"];
}

NSString *LCOrbitBackupScope(NSString *path) {
    return BackupRestorePrefix(path, YES) ?: BackupRestorePrefix(path, NO) ?: BackupRestoreGroup(path);
}

NSDictionary *LCOrbitBackupGroups(LCOrbitBackupZipReader *reader) {
    NSMutableDictionary *metadata = [NSMutableDictionary dictionary], *titles = [NSMutableDictionary dictionary];
    NSMutableSet *apps = [NSMutableSet set], *containers = [NSMutableSet set];
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    for (LCOrbitBackupZipEntry *entry in reader.entries) @autoreleasepool {
        NSString *path = entry.name;
        if ([path hasSuffix:@"/"] || !LCOrbitBackupAllowed(path) || S_ISLNK(entry.mode)) continue;
        NSString *app = BackupRestorePrefix(path, YES);
        NSString *container = app ? nil : BackupRestorePrefix(path, NO);
        if (app) [apps addObject:app];
        if (container) [containers addObject:container];
        if (![path.stringByDeletingLastPathComponent isEqual:app ?: container] ||
            ![@[@"Info.plist", @"LCAppInfo.plist", @"LCContainerInfo.plist"] containsObject:path.lastPathComponent]) continue;
        NSData *data = [reader dataForEntry:entry maxSize:4*1024*1024];
        id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:nil error:NULL] : nil;
        if ([plist isKindOfClass:NSDictionary.class]) metadata[path] = plist;
    }
    NSMutableDictionary *groups=[NSMutableDictionary dictionary],*claims=[NSMutableDictionary dictionary];
    for(NSString *app in apps){
        NSDictionary *info=metadata[[app stringByAppendingPathComponent:@"Info.plist"]];
        NSDictionary *local=metadata[[app stringByAppendingPathComponent:@"LCAppInfo.plist"]];
        NSString *bundle=BackupRestoreText(local[@"LCOrignalBundleIdentifier"])?:BackupRestoreText(info[@"LCOrignalBundleIdentifier"])
            ?:BackupRestoreText(info[@"CFBundleIdentifier"]);
        NSString *group=[@"app:" stringByAppendingString:bundle?:app];
        groups[app]=group;
        titles[group]=BackupRestoreText(info[@"CFBundleDisplayName"])?:BackupRestoreText(info[@"CFBundleName"])
            ?:app.lastPathComponent.stringByDeletingPathExtension;
        BackupRestoreClaim(claims,bundle,group);
        BackupRestoreClaim(claims,BackupRestoreText(info[@"CFBundleIdentifier"]),group);
        BackupRestoreClaim(claims,BackupRestoreText(local[@"LCDataUUID"]),group);
        id containersInfo=local[@"LCContainers"] ?: local[@"containers"];
        for(id item in [containersInfo isKindOfClass:NSArray.class]?containersInfo:@[]){
            if([item isKindOfClass:NSDictionary.class]){
                BackupRestoreClaim(claims,BackupRestoreText(item[@"folderName"]),group);
                BackupRestoreClaim(claims,BackupRestoreText(item[@"uuid"]),group);
            }else BackupRestoreClaim(claims,BackupRestoreText(item),group);
        }
    }
    for(NSString *container in containers){
        NSDictionary *info=metadata[[container stringByAppendingPathComponent:@"LCContainerInfo.plist"]];
        NSString *owner=BackupRestoreText(info[@"appIdentifier"]);
        id byOwner=owner?claims[owner]:nil,byName=claims[container.lastPathComponent];
        NSString *group=BackupRestoreText(byOwner?:byName);
        if(!group||(byOwner&&byName&&![byOwner isEqual:byName])){
            group=[@"data:" stringByAppendingString:container];
            titles[group]=[NSString stringWithFormat:@"独立数据 · %@",owner?:container.lastPathComponent];
        }
        groups[container]=group;
    }

    for (LCOrbitBackupZipEntry *entry in reader.entries) @autoreleasepool {
        NSString *path = entry.name;
        if ([path hasSuffix:@"/"] || !LCOrbitBackupAllowed(path) || S_ISLNK(entry.mode)) continue;
        NSString *prefix = BackupRestorePrefix(path, YES) ?: BackupRestorePrefix(path, NO);
        NSString *key = prefix ? groups[prefix] : BackupRestoreGroup(path);
        if (!key) continue;
        if (!paths[key]) paths[key] = [NSMutableDictionary dictionary];
        paths[key][path] = @(entry.size);
        if (!titles[key]) titles[key] = key;
    }
    return @{@"titles": titles, @"paths": paths};
}

BOOL LCOrbitBackupInstall(LCOrbitBackupZipReader *reader, LCOrbitBackupZipEntry *entry,
                          NSString *root, NSString *digest, BOOL preflight) {
    if (!root.isAbsolutePath || !digest.length || !LCOrbitBackupAllowed(entry.name) || S_ISLNK(entry.mode)) return NO;
    NSArray<NSString *> *parts = [entry.name componentsSeparatedByString:@"/"];
    int parent = open(root.fileSystemRepresentation, O_DIRECTORY | O_NOFOLLOW_ANY | O_RDONLY);
    if (parent < 0) return NO;
    for (NSUInteger index = 1; index+1 < parts.count; index++) {
        const char *part = parts[index].fileSystemRepresentation;
        if (!preflight && mkdirat(parent, part, 0700) && errno != EEXIST) { close(parent); return NO; }
        int next = openat(parent, part, O_DIRECTORY | O_NOFOLLOW | O_RDONLY);
        int failure = errno;
        close(parent);
        if (next < 0) return preflight && failure == ENOENT;
        parent = next;
    }
    const char *leaf = parts.lastObject.fileSystemRepresentation;
    struct stat existing, archive;
    BOOL safe = fstatat(parent, leaf, &existing, AT_SYMLINK_NOFOLLOW) == 0 ?
        S_ISREG(existing.st_mode) && !stat(reader.path.fileSystemRepresentation, &archive) &&
        (archive.st_dev != existing.st_dev || archive.st_ino != existing.st_ino) : errno == ENOENT;
    if (!safe || preflight) { close(parent); return safe; }
    NSString *temporary = [@".lcorbit-" stringByAppendingString:NSUUID.UUID.UUIDString];
    const char *name = temporary.fileSystemRepresentation;
    int output = openat(parent, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if (output < 0) { close(parent); return NO; }
    BOOL success = [[reader digestForEntry:entry toFd:output] isEqual:digest] &&
        !fchmod(output, entry.mode & 0111 ? 0700 : 0600) && !fsync(output);
    success = !close(output) && success && !renameat(parent, name, parent, leaf);
    if (!success) unlinkat(parent, name, 0);
    close(parent);
    return success;
}
