#import "LCOrbitUpdateNotify.h"
#import "LCOrbitUpdateEngineInternal.h"
#import <UserNotifications/UserNotifications.h>

static NSString *const kNotifiedVersionsKey = @"notifiedVersions";
static NSString *const kNotifyEnabledKey = @"LCFloatingMenu.updateNotifyEnabled";

@implementation LCOrbitUpdateNotify

+ (BOOL)notifyEnabled {
    id v = [[LCOrbitStorage preferences] objectForKey:kNotifyEnabledKey];
    return v ? [v boolValue] : YES;
}

+ (NSDictionary *)notifiedVersions {
    return UpdateDict(UpdateRead(kNotifiedVersionsKey));
}

+ (void)setNotifiedVersion:(NSString *)version forBundle:(NSString *)bid {
    if (!bid.length || !version.length) return;
    NSMutableDictionary *next = [self.notifiedVersions mutableCopy];
    next[bid] = version;
    UpdateWrite(kNotifiedVersionsKey, next);
}

+ (void)notifyNewUpdatesFrom:(NSDictionary<NSString *, NSDictionary *> *)previous
                          to:(NSDictionary<NSString *, NSDictionary *> *)current {
    if (!LCOrbitModulesEnabled() || ![self notifyEnabled]) return;
    NSDictionary *notified = self.notifiedVersions;
    NSMutableArray<NSDictionary *> *fresh = [NSMutableArray array];
    for (NSString *bid in current) {
        NSDictionary *up = UpdateDict(current[bid]);
        NSString *latest = OrbitSearchSafeString(up[@"latestVersion"]);
        if (!latest.length) continue;
        NSDictionary *old = UpdateDict(previous[bid]);
        NSString *oldLatest = OrbitSearchSafeString(old[@"latestVersion"]);
        BOOL isNew = !old || ![oldLatest isEqualToString:latest];
        BOOL neverNotified = ![OrbitSearchSafeString(notified[bid]) isEqualToString:latest];
        if (isNew || neverNotified) [fresh addObject:up];
    }
    if (!fresh.count) return;

    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    void (^schedule)(void) = ^{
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
            if (error) return;
            for (NSDictionary *up in fresh)
                [self setNotifiedVersion:OrbitSearchSafeString(up[@"latestVersion"])
                               forBundle:OrbitSearchSafeString(up[@"bundleId"])];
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
        if (status == UNAuthorizationStatusDenied) return;
        [center requestAuthorizationWithOptions:(UNAuthorizationOptionAlert |
                                                  UNAuthorizationOptionBadge |
                                                  UNAuthorizationOptionSound)
                              completionHandler:^(BOOL granted, NSError *error) {
            if (granted) schedule();
        }];
    }];
}

@end
