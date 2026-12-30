#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupCheckpoint.h"
#import "LCOrbitStorage.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitBackupSource.h"
#import "LCOrbitHost.h"
#import <assert.h>

@implementation LCOrbitHost
+ (NSUserDefaults *)hostDefaults { return NSUserDefaults.standardUserDefaults; }
+ (BOOL)isHostUI { return YES; }
+ (NSString *)appGroupPath { return nil; }
+ (NSDictionary *)guestInfo { return nil; }
+ (NSString *)guestIdentifier { return @"test"; }
+ (UIWindowScene *)activeScene { return nil; }
+ (BOOL)isSupportedGuest { return NO; }
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSString *root = [@(argv[1]) stringByAppendingPathComponent:@"Documents"];
        setenv("LC_HOME_PATH", argv[1], 1);
        NSFileManager *files = NSFileManager.defaultManager;
        assert([files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *source = [root stringByAppendingPathComponent:@"file"];
        NSData *data = [@"sample" dataUsingEncoding:NSUTF8StringEncoding];
        assert([data writeToFile:source atomically:YES]);
        NSURL *archive = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-test.zip"]];
        NSDictionary *roots = @{@"documents":root};
        assert(!LCOrbitBackupAllowed(@"documents/LCOrbitBackup-old.zip"));
        NSDictionary *result = [LCOrbitBackupEngine createArchiveAtURL:archive roots:roots progress:nil error:NULL];
        assert([result[@"files"] integerValue] == 1);
        NSData *saved = [NSData dataWithContentsOfURL:archive];
        assert(saved.length);
        assert(![LCOrbitBackupEngine createArchiveAtURL:archive roots:roots progress:nil error:NULL]);
        assert([saved isEqual:[NSData dataWithContentsOfURL:archive]]);
        NSDictionary *catalog = [LCOrbitBackupEngine restoreCatalogAtURL:archive error:NULL];
        NSSet *selection = [NSSet setWithArray:[catalog[@"paths"] allKeys]];
        assert(selection.count == 1);
        NSString *other = [root stringByAppendingPathComponent:@"other"];
        assert([data writeToFile:other atomically:YES]);
        assert(![LCOrbitBackupEngine mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:YES progress:nil error:NULL]);
        assert([files fileExistsAtPath:other]);
        assert([files removeItemAtPath:source error:NULL]);
        assert([LCOrbitBackupEngine mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:NO progress:nil error:NULL]);
        assert([data isEqual:[NSData dataWithContentsOfFile:source]]);
        assert([LCOrbitBackupEngine verifyArchiveAtURL:archive error:NULL]);
        NSMutableData *broken = [saved mutableCopy];
        NSRange payload = [broken rangeOfData:data options:0 range:NSMakeRange(0, broken.length)];
        assert(payload.location != NSNotFound);
        ((uint8_t *)broken.mutableBytes)[payload.location] ^= 1;
        assert([broken writeToURL:archive atomically:YES]);
        assert(![LCOrbitBackupEngine verifyArchiveAtURL:archive error:NULL]);
        assert(![LCOrbitBackupEngine mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:NO progress:nil error:NULL]);
        assert([data isEqual:[NSData dataWithContentsOfFile:source]]);
        for (NSString *prefix in @[@"Documents", @"Library", @"AppGroup-Shared", @"Missing"]) {
            NSURL *legacy = [NSURL fileURLWithPath:[@(argv[1]) stringByAppendingPathComponent:[prefix stringByAppendingPathExtension:@"zip"]]];
            LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:legacy.path];
            NSString *relative = [@"LiveContainer" stringByAppendingPathComponent:prefix];
            assert([writer addData:data name:[prefix stringByAppendingPathComponent:relative] mode:0600]);
            assert([writer finish]);
            NSDictionary *index = [LCOrbitBackupEngine restoreCatalogAtURL:legacy error:NULL];
            NSDictionary *destinations = @{@"documents":root, @"library":root, @"appgroup":root};
            BOOL success = [LCOrbitBackupEngine mergeArchiveAtURL:legacy roots:destinations catalog:index
                selection:[NSSet setWithArray:[index[@"paths"] allKeys]] mirror:NO progress:nil error:NULL];
            assert(success == ![prefix isEqual:@"Missing"]);
            assert(success == [files fileExistsAtPath:[root stringByAppendingPathComponent:relative]]);
        }
        LCOrbitPreferences *prefs = LCOrbitStorage.preferences;
        for (NSString *key in @[@"backupExcludeCache", @"backupExcludeTmp", @"backupExcludeSideStore"])
            [prefs setBool:YES forKey:[@"LCFloatingMenu." stringByAppendingString:key]];
        [prefs setObject:@[@"test.app"] forKey:@"LCFloatingMenu.backupExcludeApps"];
        for (NSString *dir in @[@"Applications/A.app", @"Data/Application/uuid1", @"Data/Application/uuid2",
                                 @"cache", @"Applications/SideStore.app", @"keep"]) {
            NSString *path = [root stringByAppendingPathComponent:dir];
            assert([files createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL]);
            assert([data writeToFile:[path stringByAppendingPathComponent:@"file"] atomically:YES]);
        }
        assert([data writeToFile:[root stringByAppendingPathComponent:@"test.tmp"] atomically:YES]);
        NSDictionary *info = @{@"CFBundleIdentifier":@"test.app"};
        NSDictionary *local = @{@"LCDataUUID":@"uuid1", @"LCContainers":@[@{@"folderName":@"uuid2"}]};
        assert([info writeToFile:[root stringByAppendingPathComponent:@"Applications/A.app/Info.plist"] atomically:YES]);
        assert([local writeToFile:[root stringByAppendingPathComponent:@"Applications/A.app/LCAppInfo.plist"] atomically:YES]);
        NSURL *filtered = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-filtered.zip"]];
        [LCOrbitBackupCheckpoint saveWithArchivePath:filtered.path files:1 bytes:2 cursor:nil totalFiles:0];
        assert(LCOrbitBackupCheckpoint.load);
        assert([LCOrbitBackupEngine createArchiveAtURL:filtered roots:roots progress:nil error:NULL]);
        assert(!LCOrbitBackupCheckpoint.load);
        LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:filtered.path];
        assert([reader entryNamed:@"documents/keep/file"]);
        for (NSString *path in @[@"Applications/A.app/file", @"Data/Application/uuid1/file", @"Data/Application/uuid2/file",
                                  @"cache/file", @"Applications/SideStore.app/file", @"test.tmp"])
            assert(![reader entryNamed:[@"documents" stringByAppendingPathComponent:path]]);
        NSString *addons = [root stringByAppendingPathComponent:@"Tweaks/UIAddOns"];
        NSString *framework = [addons stringByAppendingPathComponent:@"Kit.framework.disabled"];
        assert([files createDirectoryAtPath:framework withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *binary = [framework stringByAppendingPathComponent:@"Kit"];
        assert([data writeToFile:binary atomically:YES]);
        assert([data writeToFile:[framework stringByAppendingPathComponent:@"Info.plist"] atomically:YES]);
        assert([data writeToFile:[addons stringByAppendingPathComponent:@"Kit.dylib"] atomically:YES]);
        NSURL *addonArchive = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-addon.zip"]];
        assert([LCOrbitBackupEngine createArchiveAtURL:addonArchive roots:roots progress:nil error:NULL]);
        catalog = [LCOrbitBackupEngine restoreCatalogAtURL:addonArchive error:NULL];
        NSString *group = @"documents/Tweaks/UIAddOns/Kit.framework.disabled";
        assert([catalog[@"paths"][group] count] == 2);
        assert([catalog[@"paths"][@"documents/Tweaks/UIAddOns/Kit.dylib"] count] == 1);
        assert([files removeItemAtPath:binary error:NULL]);
        assert([LCOrbitBackupEngine mergeArchiveAtURL:addonArchive roots:roots catalog:catalog
            selection:[NSSet setWithObject:group] mirror:NO progress:nil error:NULL]);
        assert([data isEqual:[NSData dataWithContentsOfFile:binary]]);
        [prefs setBool:YES forKey:@"LCFloatingMenu.backupKeepOnly"];
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"testAnisette":@"test"}];
        NSURL *only = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-only.zip"]];
        assert([LCOrbitBackupEngine createArchiveAtURL:only roots:roots progress:nil error:NULL]);
        reader = [LCOrbitBackupZipReader readerWithPath:only.path];
        assert(reader.entries.count == 2 && [reader.entries.firstObject.name hasPrefix:@"documents/SideStoreInfoBackup-"]);
        assert([LCOrbitBackupEngine verifyArchiveAtURL:only error:NULL]);
        // 删除单个备份：只删选中的 zip，其他备份不受影响。
        NSURL *keep = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-keep.zip"]];
        NSURL *drop = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-drop.zip"]];
        assert([data writeToURL:keep atomically:YES]);
        assert([data writeToURL:drop atomically:YES]);
        assert([LCOrbitBackupSource deleteSnapshot:drop error:NULL]);
        assert(![files fileExistsAtPath:drop.path]);
        assert([files fileExistsAtPath:keep.path]);
        assert(![LCOrbitBackupSource deleteSnapshot:drop error:NULL]);
        puts("Backup tests PASS");
    }
}
