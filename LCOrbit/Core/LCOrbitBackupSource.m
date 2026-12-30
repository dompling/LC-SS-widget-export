#import "LCOrbitBackupSource.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"

static NSString *const kSourceLocationKey = @"LCFloatingMenu.backupLocation";
static NSString *const kSourceBookmarkKey = @"LCFloatingMenu.backupFolderBookmark";
static NSString *const kSourceFolderPathKey = @"LCFloatingMenu.backupDirectory";

/* 偏好 JSON 只能放 JSON 类型，bookmark 以 base64 字符串落盘（与宠物存储目录同法）。 */
static NSString *BookmarkString(NSData *data) {
    return [data base64EncodedStringWithOptions:0];
}

static NSData *BookmarkData(id stored) {
    if ([stored isKindOfClass:NSData.class]) return [(NSData *)stored length] ? stored : nil;
    if (![stored isKindOfClass:NSString.class] || ![(NSString *)stored length]) return nil;
    return [[NSData alloc] initWithBase64EncodedString:(NSString *)stored options:0];
}

static NSError *BSError(NSString *message) {
    return [NSError errorWithDomain:@"LCOrbit.BackupSource" code:1
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

@implementation LCOrbitBackupSource

+ (NSString *)location {
    NSInteger index = [[LCOrbitStorage preferences] integerForKey:kSourceLocationKey];
    NSArray<NSString *> *options = LCOrbitBackupLocationOptions();
    if (index < 0 || index >= (NSInteger)options.count) return options.firstObject ?: @"";
    return options[(NSUInteger)index];
}

+ (BOOL)selectLocation:(NSString *)location externalFolder:(NSURL *)folder error:(NSError **)error {
    NSArray<NSString *> *options = LCOrbitBackupLocationOptions();
    NSUInteger index = [options indexOfObject:location];
    if (index == NSNotFound) {
        if (error) *error = BSError(@"备份位置不可用");
        return NO;
    }
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    [prefs setInteger:(NSInteger)index forKey:kSourceLocationKey];
    if (folder) {
        BOOL scoped = [folder startAccessingSecurityScopedResource];
        NSData *bookmark = [folder bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:error];
        if (scoped) [folder stopAccessingSecurityScopedResource];
        if (!bookmark) return NO;
        [prefs setObject:BookmarkString(bookmark) forKey:kSourceBookmarkKey];
    } else {
        [prefs setObject:nil forKey:kSourceBookmarkKey];
    }
    return [prefs synchronize];
}

+ (BOOL)selectFolder:(NSURL *)folder error:(NSError **)error {
    if (!folder.isFileURL || !folder.path.length) {
        if (error) *error = BSError(@"备份文件夹不可用");
        return NO;
    }
    BOOL scoped = [folder startAccessingSecurityScopedResource];
    NSData *bookmark = [folder bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                          relativeToURL:nil error:error];
    if (!bookmark && error && !*error) *error = BSError(@"无法保存备份文件夹授权");
    if (scoped) [folder stopAccessingSecurityScopedResource];
    if (!bookmark) return NO;
    LCOrbitPreferences *prefs = [LCOrbitStorage preferences];
    [prefs setObject:BookmarkString(bookmark) forKey:kSourceBookmarkKey];
    [prefs setObject:folder.path forKey:kSourceFolderPathKey];
    return [prefs synchronize];
}

+ (NSURL *)openFolder:(NSError **)error {
    NSData *bookmark = BookmarkData([[LCOrbitStorage preferences] objectForKey:kSourceBookmarkKey]);
    if (!bookmark.length) {
        if (error) *error = BSError(@"尚未选择备份文件夹");
        return nil;
    }
    BOOL stale = NO;
    NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:0 relativeToURL:nil
                              bookmarkDataIsStale:&stale error:error];
    if (!url) return nil;
    if (![url startAccessingSecurityScopedResource]) {
        if (error) *error = BSError(@"无法访问备份文件夹");
        return nil;
    }
    return url;
}

+ (void)closeFolder:(NSURL *)folder {
    if (folder) [folder stopAccessingSecurityScopedResource];
}

+ (NSArray<NSURL *> *)snapshotsInFolder:(NSURL *)folder error:(NSError **)error {
    if (!folder) {
        if (error) *error = BSError(@"备份文件夹不可用");
        return @[];
    }
    NSArray<NSURL *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder
                                                          includingPropertiesForKeys:@[NSURLContentModificationDateKey]
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles
                                                                               error:error];
    NSSortDescriptor *byDate = [NSSortDescriptor sortDescriptorWithKey:@"lastPathComponent" ascending:NO];
    return [items ?: @[] sortedArrayUsingDescriptors:@[byDate]];
}

+ (NSURL *)newArchiveInFolder:(NSURL *)folder {
    if (!folder) return nil;
    // 前缀必须与 LCOrbitBackupWebDAV ArchiveName 的白名单一致，否则上传被判无效。
    NSString *name = [NSString stringWithFormat:@"LCOrbitBackup-%@.zip", NSUUID.UUID.UUIDString];
    return [folder URLByAppendingPathComponent:name];
}

+ (BOOL)deleteSnapshot:(NSURL *)snapshot error:(NSError **)error {
    if (!snapshot.isFileURL || !snapshot.path.length) {
        if (error) *error = BSError(@"备份文件不可用");
        return NO;
    }
    NSURL *folder = snapshot.URLByDeletingLastPathComponent;
    if (!folder.path.length) {
        if (error) *error = BSError(@"备份文件不可用");
        return NO;
    }
    BOOL scoped = [folder startAccessingSecurityScopedResource];
    BOOL removed = [NSFileManager.defaultManager removeItemAtURL:snapshot error:error];
    if (scoped) [folder stopAccessingSecurityScopedResource];
    return removed;
}

@end
