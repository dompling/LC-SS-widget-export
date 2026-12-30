#import "LCOrbitUpdateNotify.h"
#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitLog.h"
#import "LCOrbitHost.h"
#import <UserNotifications/UserNotifications.h>

static NSString *const kNotifiedVersionsKey = @"notifiedVersions";
static NSString *const kNotifyEnabledKey = @"LCFloatingMenu.updateNotifyEnabled";
static NSMutableSet *pending;

@interface LCOrbitUpdateNotify () <UNUserNotificationCenterDelegate>
@end

@implementation LCOrbitUpdateNotify (Presentation)
+ (void)prepareForegroundNotifications {
    if (![LCOrbitHost isHostUI]) return;
    static LCOrbitUpdateNotify *presenter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ presenter = [LCOrbitUpdateNotify new]; });
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    if (!center.delegate) center.delegate = presenter;
    else if (center.delegate != presenter)
        [LCOrbitLog appendEvent:@"update-notify" details:@"existing-host-delegate" kind:@"runtime"];
}
@end

@implementation LCOrbitUpdateNotify

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))completionHandler {
    NSString *identifier = notification.request.identifier;
    if (![identifier hasPrefix:@"LCOrbit.test."] && ![identifier hasPrefix:@"LCOrbit.update."]) {
        completionHandler(UNNotificationPresentationOptionNone);
        return;
    }
    if (@available(iOS 14.0, *)) {
        completionHandler(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList |
                          UNNotificationPresentationOptionSound);
    } else {
        completionHandler(UNNotificationPresentationOptionAlert | UNNotificationPresentationOptionSound);
    }
    [LCOrbitLog appendEvent:@"update-notify" details:@"foreground-presentation-requested" kind:@"runtime"];
}

+ (BOOL)notifyEnabled {
    id v = [[LCOrbitStorage preferences] objectForKey:kNotifyEnabledKey];
    return v ? [v boolValue] : YES;
}

+ (NSDictionary *)notifiedVersions {
    return UpdateDict(UpdateRead(kNotifiedVersionsKey));
}

+ (void)notifyNewUpdatesFrom:(NSDictionary<NSString *, NSDictionary *> *)previous
                          to:(NSDictionary<NSString *, NSDictionary *> *)current {
    if (!current.count) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self notifyNewUpdatesFrom:previous to:current]; });
        return;
    }
    if (!LCOrbitModulesEnabled() || ![self notifyEnabled]) {
        [LCOrbitLog appendEvent:@"update-notify" details:@"disabled" kind:@"runtime"];
        return;
    }
    NSMutableArray<NSDictionary *> *fresh = [NSMutableArray array];
    NSMutableSet *keys = [NSMutableSet set];
    @synchronized (self) {
        if (!pending) pending = [NSMutableSet set];
        NSDictionary *notified = self.notifiedVersions;
        for (NSString *bid in current) {
            NSDictionary *up = UpdateDict(current[bid]);
            NSString *latest = OrbitSearchSafeString(up[@"latestVersion"]);
            NSString *key = [NSString stringWithFormat:@"%@:%@", bid, latest];
            if (!latest.length || [notified[bid] isEqual:latest] || [pending containsObject:key]) continue;
            [keys addObject:key];
            [fresh addObject:up];
        }
        [pending unionSet:keys];
    }
    if (!fresh.count) {
        [LCOrbitLog appendEvent:@"update-notify" details:@"already-notified-or-pending" kind:@"runtime"];
        return;
    }
    [self prepareForegroundNotifications];
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    void (^endTask)(void) = ^{
        if (task == UIBackgroundTaskInvalid) return;
        [UIApplication.sharedApplication endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    };
    task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"LCOrbitUpdateNotify" expirationHandler:endTask];
    void (^finish)(BOOL) = ^(BOOL sent) {
        dispatch_async(dispatch_get_main_queue(), endTask);
        @synchronized (self) {
            [pending minusSet:keys];
            if (!sent) return;
            NSMutableDictionary *versions = [self.notifiedVersions mutableCopy];
            NSDictionary *active = LCOrbitUpdateEngine.updates;
            for (NSDictionary *up in fresh) {
                NSString *bid = up[@"bundleId"];
                if ([active[bid][@"latestVersion"] isEqual:up[@"latestVersion"]])
                    versions[bid] = up[@"latestVersion"];
            }
            UpdateWrite(kNotifiedVersionsKey, versions);
        }
    };

    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    void (^schedule)(void) = ^{
        if (![self notifyEnabled] || !LCOrbitModulesEnabled()) { finish(NO); return; }
        NSDictionary *active = LCOrbitUpdateEngine.updates;
        for (NSDictionary *up in fresh.copy) {
            if (![active[up[@"bundleId"]][@"latestVersion"] isEqual:up[@"latestVersion"]])
                [fresh removeObject:up];
        }
        if (!fresh.count) { finish(NO); return; }
        UNMutableNotificationContent *content = [UNMutableNotificationContent new];
        content.title = @"有应用可以更新";
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        for (NSDictionary *up in fresh) {
            NSString *name = OrbitSearchSafeString(up[@"appName"]) ?: @"";
            NSString *from = OrbitSearchSafeString(up[@"localVersion"]) ?: @"";
            NSString *to = OrbitSearchSafeString(up[@"latestVersion"]) ?: @"";
            [lines addObject:[NSString stringWithFormat:@"%@ %@→%@", name, from, to]];
        }
        content.body = [lines componentsJoinedByString:@"\n"];
        content.sound = UNNotificationSound.defaultSound;

        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        for (NSDictionary *up in fresh) {
            NSString *bid = OrbitSearchSafeString(up[@"bundleId"]) ?: @"";
            NSString *ver = OrbitSearchSafeString(up[@"latestVersion"]) ?: @"";
            if (bid.length) [parts addObject:[NSString stringWithFormat:@"%@:%@", bid, ver]];
        }
        [parts sortUsingSelector:@selector(compare:)];
        NSString *ident = [@"LCOrbit.update." stringByAppendingString:[parts componentsJoinedByString:@","]];
        UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:ident
                                                                             content:content
                                                                             trigger:nil];
        [center addNotificationRequest:request withCompletionHandler:^(NSError *error) {
            [LCOrbitLog appendEvent:@"update-notify" details:error.localizedDescription ?: @"request-accepted" kind:@"runtime"];
            finish(!error);
        }];
    };

    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        UNAuthorizationStatus status = settings.authorizationStatus;
        if (status == UNAuthorizationStatusAuthorized ||
            status == UNAuthorizationStatusProvisional ||
            status == UNAuthorizationStatusEphemeral) {
            schedule();
            return;
        }
        if (status == UNAuthorizationStatusDenied) {
            [LCOrbitLog appendEvent:@"update-notify" details:@"permission-denied" kind:@"runtime"];
            finish(NO);
            return;
        }
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert |
                                                  UNAuthorizationOptionBadge |
                                                  UNAuthorizationOptionSound)
                              completionHandler:^(BOOL granted, NSError *error) {
            if (granted) schedule(); else finish(NO);
        }];
    }];
}

@end
