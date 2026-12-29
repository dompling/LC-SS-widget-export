#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitStorage.h"

static inline BOOL LCOrbitModulesEnabled(void) {
    return !LCOrbitIsLCUCManagerLoaded() ||
        [[LCOrbitStorage preferences] boolForKey:@"LCFloatingMenu.lcucTakenOver"];
}
