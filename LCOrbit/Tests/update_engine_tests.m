#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitUpdateInstallPolicy.h"
#import "LCOrbitUpdateNotify.h"
#import "LCOrbitBackupZip.h"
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

@implementation LCOrbitUpdateNotify
+ (void)notifyNewUpdatesFrom:(NSDictionary *)previous to:(NSDictionary *)current {}
@end

int main(void) {
    @autoreleasepool {
        NSString *home = @(getenv("LC_HOME_PATH"));
        NSString *folder = [home stringByAppendingPathComponent:@"Documents/Applications/Test.app"];
        NSFileManager *files = NSFileManager.defaultManager;
        assert([files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSDictionary *installed = @{@"CFBundleIdentifier":@"test.app", @"CFBundleVersion":@"1"};
        assert([installed writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES]);
        NSArray *apps = LCOrbitUpdateEngine.installedApps;
        assert(apps.count == 1);
        assert([OrbitUniqueTarget(apps, @"test.app") isEqual:folder]);
        assert([LCOrbitUpdateBinding bindRepo:@"team/project" bundleID:@"test.app"]);
        NSString *ipa = [home stringByAppendingPathComponent:@"test.ipa"];
        LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:ipa];
        NSDictionary *package = @{@"CFBundleIdentifier":@"test.app", @"CFBundleVersion":@"2"};
        assert([writer addData:[NSPropertyListSerialization dataWithPropertyList:installed format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] name:@"Payload/Test.app/PlugIns/One.appex/Info.plist" mode:0600]);
        assert([writer addData:[NSPropertyListSerialization dataWithPropertyList:package format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] name:@"Payload/Test.app/Info.plist" mode:0600]);
        assert([writer finish]);
        assert([[LCOrbitUpdateEngine ipaInfoAtPath:ipa] isEqual:package]);
        NSDate *start = NSDate.date;
        assert(OrbitInstallVerified(package, package, @1, @2, start, start));
        assert(!OrbitInstallVerified(package, installed, @1, @2, start, start));
        assert(!LCOrbitGridVerified(YES, YES, YES, NO));
        NSDictionary *entry = @{@"bundleId":@"test.app", @"localVersion":@"1", @"latestVersion":@"2",
            @"downloadURL":[NSURL fileURLWithPath:ipa].absoluteString};
        for (NSNumber *valid in @[@NO, @YES]) {
            LCOrbitUpdateQueue *queue = [[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry,entry] installedApps:apps];
            LCOrbitUpdateProgress *meter = queue.progressByBundleID[@"test.app"];
            assert([meter advance:LCOrbitUpdateDownloading]);
            assert([meter advance:LCOrbitUpdateReady]);
            if (valid.boolValue) assert([meter advance:LCOrbitUpdateInstalling]);
            [queue finishCurrentWithSuccess:YES];
            assert(!queue.current && queue.cancelled != valid.boolValue);
            assert([queue.summary[@"succeeded"] boolValue] == valid.boolValue);
        }
        LCOrbitUpdateQueue *cancelled = [[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry] installedApps:apps];
        [cancelled cancel];
        assert(!cancelled.current && cancelled.cancelled);
        assert([files copyItemAtPath:folder toPath:[folder stringByAppendingString:@".app"] error:NULL]);
        apps = LCOrbitUpdateEngine.installedApps;
        assert(apps.count == 2 && !OrbitUniqueTarget(apps, @"test.app"));
        assert(![[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry] installedApps:apps].current);
        puts("Update tests PASS");
    }
}
