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
        // 单个取消：等待中/下载中可取消并计入 cancelledCount，安装中拒绝。
        {
            LCOrbitUpdateQueue *single = [[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry] installedApps:apps];
            assert(single.progressByBundleID[@"test.app"].showsMask);
            assert([single cancelBundle:@"test.app"]);
            assert(single.progressByBundleID[@"test.app"].stage == LCOrbitUpdateFailed);
            assert(!single.current);
            assert([single.summary[@"cancelledCount"] integerValue] == 1);
            assert([single.summary[@"failed"] integerValue] == 0);
            assert([single.summary[@"remaining"] integerValue] == 0);
            assert(![single cancelBundle:@"test.app"]);
        }
        {
            LCOrbitUpdateQueue *installing = [[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry] installedApps:apps];
            LCOrbitUpdateProgress *meter = installing.progressByBundleID[@"test.app"];
            assert([meter advance:LCOrbitUpdateDownloading]);
            assert([meter advance:LCOrbitUpdateReady]);
            assert([meter advance:LCOrbitUpdateInstalling]);
            assert([installing isInstallingBundle:@"test.app"]);
            assert(![installing cancelBundle:@"test.app"]);
            assert(installing.current != nil);
            assert([installing.summary[@"cancelledCount"] integerValue] == 0);
        }
        assert(LCOrbitUpdateEngine.checkScope == 2 && LCOrbitUpdateEngine.builtinSourceURLs.count == 5);
        NSMutableDictionary *merged = [NSMutableDictionary dictionary];
        dispatch_apply(80, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^(size_t index) {
            OrbitMergeUpdate(merged, @{@"bundleId":@"test.app", @"latestVersion":@(index).stringValue, @"kind":@0});
        });
        assert([merged[@"test.app"][@"latestVersion"] isEqual:@"79"]);
        [LCOrbitUpdateBinding unbindBundleID:@"test.app"];
        NSArray *uncertain = @[@{@"repo":@"team/other", @"score":@80, @"assetKindCode":@"ipa", @"downloadURL":@"https://example.org/test.ipa"}];
        assert(![LCOrbitUpdateBinding resolveItems:uncertain app:apps.firstObject complete:YES]);
        assert([LCOrbitUpdateBinding.candidates[@"test.app"][@"items"] isEqual:uncertain]);
        LCOrbitPreferences *prefs = LCOrbitStorage.preferences;
        [prefs setBool:NO forKey:@"LCFloatingMenu.builtinSourcesEnabled"];
        [prefs setInteger:0 forKey:@"LCFloatingMenu.updateCheckScope"];
        [prefs setInteger:0 forKey:@"LCFloatingMenu.updateCheckIntervalHours"];
        assert(![LCOrbitUpdateEngine checkLightWithCompletion:nil]);
        assert([files copyItemAtPath:ipa toPath:[home stringByAppendingPathComponent:@"Documents/Test.ipa"] error:NULL]);
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_semaphore_t paused = dispatch_semaphore_create(0);
        dispatch_semaphore_t resume = dispatch_semaphore_create(0);
        [LCOrbitUpdateEngine checkForced:YES gitHubToken:@"" progress:^(NSInteger count, NSInteger total, NSString *stage) {
            if ([stage isEqual:@"完成"]) {
                dispatch_semaphore_signal(paused);
                dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC));
            }
        } completion:^(NSDictionary *summary) { dispatch_semaphore_signal(done); }];
        assert(dispatch_semaphore_wait(paused, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)) == 0);
        __block BOOL busy = NO;
        [LCOrbitUpdateEngine checkForced:YES gitHubToken:@"" progress:nil completion:^(NSDictionary *summary) {
            busy = [summary[@"skipped"] isEqual:@"busy"];
        }];
        assert(busy);
        dispatch_semaphore_signal(resume);
        assert(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)) == 0);
        assert([LCOrbitUpdateEngine.updates[@"test.app"][@"downloadURL"] hasPrefix:@"file:"]);
        assert([UpdateRead(@"lastCheck") isKindOfClass:NSNumber.class]);
        [prefs setInteger:1 forKey:@"LCFloatingMenu.updateCheckIntervalHours"];
        assert(![LCOrbitUpdateEngine checkLightWithCompletion:nil]);
        UpdateWrite(@"lastCheck", @0);
        UpdateWrite(@"lastAttempt", @0);
        assert([LCOrbitUpdateEngine checkLightWithCompletion:^(NSDictionary *summary) { dispatch_semaphore_signal(done); }]);
        assert(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC)) == 0);
        assert([LCOrbitUpdateEngine.updates[@"test.app"][@"latestVersion"] isEqual:@"2"]);
        // 版本映射：源版本与已装 plist 不一致时，装完不该再提示（否则角标永不清）。
        {
            NSString *bid = @"test.app";
            NSString *src = @"1.98.16";
            NSDictionary *original = [UpdateRead(@"updates") copy];
            UpdateWrite(@"versionMap", @{bid: @{@"src": src, @"plist": @"1.0.0", @"build": @"1"}});
            NSMutableDictionary *fake = [original mutableCopy];
            NSMutableDictionary *fakeEntry = [fake[bid] mutableCopy];
            fakeEntry[@"latestVersion"] = src;
            fake[bid] = fakeEntry;
            UpdateWrite(@"updates", fake);
            [LCOrbitUpdateEngine revalidate];
            assert(!LCOrbitUpdateEngine.updates[bid]);
            // 源再升版照常提示。
            NSMutableDictionary *bumped = [original mutableCopy];
            NSMutableDictionary *bumpedEntry = [bumped[bid] mutableCopy];
            bumpedEntry[@"latestVersion"] = @"1.98.17";
            bumped[bid] = bumpedEntry;
            UpdateWrite(@"updates", bumped);
            [LCOrbitUpdateEngine revalidate];
            assert(LCOrbitUpdateEngine.updates[bid] != nil);
            // 清理，恢复后续断言依赖的状态。
            UpdateWrite(@"versionMap", @{});
            UpdateWrite(@"updates", original);
            [LCOrbitUpdateEngine revalidate];
        }
        [LCOrbitUpdateBinding setIgnoredVersion:@"2" bundleID:@"test.app"];
        assert(!LCOrbitUpdateEngine.updates.count);
        assert([files copyItemAtPath:folder toPath:[folder stringByAppendingString:@".app"] error:NULL]);
        apps = LCOrbitUpdateEngine.installedApps;
        assert(apps.count == 2 && !OrbitUniqueTarget(apps, @"test.app"));
        assert(![[LCOrbitUpdateQueue alloc] initWithUpdates:@[entry] installedApps:apps].current);
        puts("Update tests PASS");
    }
}
