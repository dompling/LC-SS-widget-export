#import "LCOrbitUpdateNotify.h"
#import "LCOrbitUpdateEngineInternal.h"
#import <UserNotifications/UserNotifications.h>

static NSString *const kNotifiedVersionsKey = @"notifiedVersions";
static NSString *const kNotifyEnabledKey = @"LCFloatingMenu.updateNotifyEnabled";
static NSMutableSet *pending;

@implementation LCOrbitUpdateNotify

+ (BOOL)notifyEnabled {
    id v = [[LCOrbitStorage preferences] objectForKey:kNotifyEnabledKey];
    return v ? [v boolValue] : YES;
}

+ (NSDictionary *)notifiedVersions {
    return UpdateDict(UpdateRead(kNotifiedVersionsKey));
}

+ (void)notifyNewUpdatesFrom:(NSDictionary<NSString *, NSDictionary *> *)previous
                          to:(NSDictionary<NSString *, NSDictionary *> *)current {
    if (!LCOrbitModulesEnabled() || ![self notifyEnabled]) return;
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
    if (!fresh.count) return;
    void (^finish)(BOOL) = ^(BOOL sent) {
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
        if (status == UNAuthorizationStatusDenied) { finish(NO); return; }
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert |
                                                  UNAuthorizationOptionBadge |
                                                  UNAuthorizationOptionSound)
                              completionHandler:^(BOOL granted, NSError *error) {
            if (granted) schedule(); else finish(NO);
        }];
    }];
}

@end
