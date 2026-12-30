#import <UIKit/UIKit.h>

FOUNDATION_EXPORT void LCOrbitStartUpdateHost(void);
FOUNDATION_EXPORT NSNotificationName const LCOrbitUpdateAvailabilityDidChange;
FOUNDATION_EXPORT BOOL LCOrbitHasAppUpdates(void);
FOUNDATION_EXPORT void LCOrbitRefreshUpdateBadges(void);
FOUNDATION_EXPORT void LCOrbitShowUpdate(UIViewController *presenter, NSString *bundleID);
FOUNDATION_EXPORT BOOL LCOrbitIsAppsBar(UINavigationBar *bar);
