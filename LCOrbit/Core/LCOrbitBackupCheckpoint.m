#import "LCOrbitBackupCheckpoint.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitStorage.h"

/// 与 LCOrbitBackupSource / LCOrbitBackupCenterVC 的偏好键同域（LCFloatingMenu.*）。
static NSString *const kBackupCheckpointKey = @"LCFloatingMenu.backupCheckpoint";

@implementation LCOrbitBackupCheckpoint

- (instancetype)initWithDictionary:(NSDictionary *)dictionary {
    if (!(self = [super init])) return nil;
    id archive = dictionary[@"archive"];
    if (![archive isKindOfClass:NSString.class] || ![(NSString *)archive length]) return nil;
    _archivePath = [(NSString *)archive copy];
    _startedAt = [dictionary[@"startedAt"] doubleValue];
    _files = (NSUInteger)[dictionary[@"files"] unsignedIntegerValue];
    _bytes = [dictionary[@"bytes"] unsignedLongLongValue];
    id cursor = dictionary[@"cursor"];
    _cursor = [cursor isKindOfClass:NSString.class] && [(NSString *)cursor length] ? [cursor copy] : nil;
    _totalFiles = (NSUInteger)[dictionary[@"totalFiles"] unsignedIntegerValue];
    _updatedAt = [dictionary[@"updatedAt"] doubleValue];
    return self;
}

- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"archive"] = self.archivePath ?: @"";
    out[@"startedAt"] = @(self.startedAt);
    out[@"files"] = @(self.files);
    out[@"bytes"] = @(self.bytes);
    out[@"totalFiles"] = @(self.totalFiles);
    out[@"updatedAt"] = @(self.updatedAt);
    if (self.cursor.length) out[@"cursor"] = self.cursor;
    return out.copy;
}

+ (nullable instancetype)load {
    id stored = [[LCOrbitStorage preferences] objectForKey:kBackupCheckpointKey];
    if (![stored isKindOfClass:NSDictionary.class]) return nil;
    LCOrbitBackupCheckpoint *checkpoint = [[self alloc] initWithDictionary:(NSDictionary *)stored];
    if (checkpoint.archiveExists && [checkpoint.archivePath.lastPathComponent hasPrefix:@"LCOrbitBackup-"] &&
        [LCOrbitBackupZipReader readerWithPath:checkpoint.archivePath]) return nil;
    return checkpoint;
}

+ (instancetype)saveWithArchivePath:(NSString *)archivePath
                              files:(NSUInteger)files
                              bytes:(unsigned long long)bytes
                             cursor:(nullable NSString *)cursor
                         totalFiles:(NSUInteger)totalFiles {
    NSDictionary *existing = [[LCOrbitStorage preferences] objectForKey:kBackupCheckpointKey];
    NSTimeInterval startedAt = [existing isKindOfClass:NSDictionary.class] && [existing[@"archive"] isEqual:archivePath]
        ? [((NSDictionary *)existing)[@"startedAt"] doubleValue] : 0;
    if (startedAt <= 0) startedAt = NSDate.date.timeIntervalSince1970;

    LCOrbitBackupCheckpoint *checkpoint = [[self alloc] initWithDictionary:@{
        @"archive": archivePath ?: @"",
        @"startedAt": @(startedAt),
        @"files": @(files),
        @"bytes": @(bytes),
        @"totalFiles": @(totalFiles),
        @"updatedAt": @(NSDate.date.timeIntervalSince1970),
        @"cursor": cursor ?: @""
    }];
    [[LCOrbitStorage preferences] setObject:[checkpoint dictionaryRepresentation] forKey:kBackupCheckpointKey];
    [[LCOrbitStorage preferences] synchronize];
    return checkpoint;
}

+ (void)clear {
    [[LCOrbitStorage preferences] removeObjectForKey:kBackupCheckpointKey];
    [[LCOrbitStorage preferences] synchronize];
}

- (BOOL)archiveExists {
    return self.archivePath.length && [NSFileManager.defaultManager fileExistsAtPath:self.archivePath];
}

@end
