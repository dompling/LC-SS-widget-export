#import <Foundation/Foundation.h>
#import "../Core/LCOrbitSettingsPolicy.h"

static NSUInteger Assertions = 0;
static NSUInteger Failures = 0;

#define EXPECT(cond, msg) do { \
    Assertions++; \
    if (!(cond)) { \
        Failures++; \
        fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, (msg)); \
    } \
} while (0)

int main(void) {
    @autoreleasepool {
        // 1. Expected use cases across all converted value-row options
        NSArray<NSString *> *appear = LCOrbitAppearanceModeOptions();
        EXPECT(appear.count == 3, "appearance mode has 3 options");
        EXPECT([LCOrbitAppearanceModeLabel(0) isEqualToString:@"跟随系统"], "appearance 0 is system");
        EXPECT([LCOrbitAppearanceModeLabel(1) isEqualToString:@"日间"], "appearance 1 is day");
        EXPECT([LCOrbitAppearanceModeLabel(2) isEqualToString:@"夜间"], "appearance 2 is night");

        NSArray<NSString *> *forms = LCOrbitInterfaceFormOptions();
        EXPECT(forms.count == 2, "interface form has 2 options");
        EXPECT([LCOrbitInterfaceFormLabel(NO) isEqualToString:@"侧边栏"], "default form is sidebar");
        EXPECT([LCOrbitInterfaceFormLabel(YES) isEqualToString:@"宠物"], "petInBead form is pet");

        EXPECT(LCOrbitMultitaskSwitchModeOptions().count == 3, "multitask mode has 3 options");
        EXPECT([LCOrbitMultitaskSwitchModeLabel(0) isEqualToString:@"系统（LC）"], "mode 0 is system LC");
        EXPECT([LCOrbitMultitaskSwitchModeLabel(1) isEqualToString:@"微珠"], "mode 1 is bead");
        EXPECT([LCOrbitMultitaskSwitchModeLabel(2) isEqualToString:@"自适应"], "mode 2 is adaptive");

        EXPECT(LCOrbitPresentationOptions().count == 2, "presentation has 2 options");
        EXPECT([LCOrbitPresentationLabel(0) isEqualToString:@"iPhone"], "presentation 0 is iPhone");
        EXPECT([LCOrbitPresentationLabel(1) isEqualToString:@"iPad"], "presentation 1 is iPad");

        EXPECT(LCOrbitDockHandleOptions().count == 3, "dock handle has 3 options");
        EXPECT(LCOrbitDockHandleIndex(0, NO) == 0, "capsule index is 0");
        EXPECT(LCOrbitDockHandleIndex(1, NO) == 1, "droplet index is 1");
        EXPECT(LCOrbitDockHandleIndex(1, YES) == 2, "pull droplet index is 2");
        // Edge case: legacy pull=YES on capsule style=0 stays capsule
        EXPECT(LCOrbitDockHandleIndex(0, YES) == 0, "capsule ignores legacy pull flag");

        NSInteger style = -1; BOOL pull = YES;
        LCOrbitResolveDockHandleSelection(0, &style, &pull);
        EXPECT(style == 0 && !pull, "selection 0 resolves to capsule without pull");
        LCOrbitResolveDockHandleSelection(1, &style, &pull);
        EXPECT(style == 1 && !pull, "selection 1 resolves to droplet without pull");
        LCOrbitResolveDockHandleSelection(2, &style, &pull);
        EXPECT(style == 1 && pull, "selection 2 resolves to droplet with pull");

        EXPECT(LCOrbitPopAnimationOptions().count == 3, "pop animation has 3 options");
        EXPECT([LCOrbitPopAnimationLabel(0) isEqualToString:@"逐个"], "pop 0");
        EXPECT([LCOrbitPopAnimationLabel(1) isEqualToString:@"一起"], "pop 1");
        EXPECT([LCOrbitPopAnimationLabel(2) isEqualToString:@"关"], "pop 2");

        EXPECT([LCOrbitGlassMaterialLabel(NO) isEqualToString:@"标准玻璃"], "standard glass");
        EXPECT([LCOrbitGlassMaterialLabel(YES) isEqualToString:@"透明玻璃"], "clear glass");

        EXPECT([LCOrbitGuestDiagnosticsLabel(NO) isEqualToString:@"关闭"], "diag off");
        EXPECT([LCOrbitGuestDiagnosticsLabel(YES) isEqualToString:@"记录"], "diag on");

        // Update intervals & scopes & backup locations
        EXPECT(LCOrbitUpdateIntervalIndexForHours(1) == 0, "1h index");
        EXPECT(LCOrbitUpdateIntervalIndexForHours(6) == 2, "6h default index");
        EXPECT(LCOrbitUpdateIntervalIndexForHours(0) == 5, "manual 0h index");
        EXPECT(LCOrbitUpdateIntervalHoursForIndex(5) == 0, "manual index maps to 0h");
        EXPECT([LCOrbitUpdateIntervalLabelForHours(0) isEqualToString:@"手动"], "manual label");
        EXPECT([LCOrbitUpdateScopeLabel(2) isEqualToString:@"源 + GitHub 双开"], "default dual scope");
        EXPECT([LCOrbitBackupLocationLabel(0) isEqualToString:@"本机"], "default local backup");
        EXPECT([LCOrbitBackupLocationLabel(1) isEqualToString:@"iCloud"], "iCloud backup");
        EXPECT([LCOrbitBackupLocationLabel(2) isEqualToString:@"外置"], "external backup");

        // 2. Pet parameter defaults, boundaries & edge cases
        EXPECT([LCOrbitFormatPetSize(85) isEqualToString:@"85"], "default pet size 85");
        EXPECT([LCOrbitFormatPetDockedAlpha(20) isEqualToString:@"20%"], "default pet alpha 20%");
        EXPECT([LCOrbitFormatPetHideDelay(10) isEqualToString:@"10 秒"], "default pet hide 10s");
        EXPECT([LCOrbitFormatPetPeekInterval(5) isEqualToString:@"5 秒"], "default pet peek 5s");
        EXPECT([LCOrbitFormatPetHideDelay(0) isEqualToString:@"不隐藏"], "0 hide delay disables hiding");
        EXPECT([LCOrbitFormatPetPeekInterval(0) isEqualToString:@"不探头"], "0 peek disables peeking");

        // 3. Failure / out-of-range inputs fall back safely
        EXPECT([LCOrbitAppearanceModeLabel(-5) isEqualToString:@"跟随系统"], "negative appearance fallback");
        EXPECT([LCOrbitAppearanceModeLabel(99) isEqualToString:@"跟随系统"], "overflow appearance fallback");
        LCOrbitResolveDockHandleSelection(42, &style, &pull);
        EXPECT(style == 0 && !pull, "invalid handle selection falls back to capsule");
        EXPECT(LCOrbitUpdateIntervalIndexForHours(999) == 2, "invalid hours falls back to 6h index");
        EXPECT(LCOrbitUpdateIntervalHoursForIndex(-1) == 6, "negative interval index falls back to 6h");
        EXPECT(LCOrbitClampPetSize(2) == 24 && LCOrbitClampPetSize(999) == 120, "pet size clamped 24..120");
        EXPECT(LCOrbitClampPetDockedAlpha(0) == 10 && LCOrbitClampPetDockedAlpha(100) == 90, "pet alpha clamped 10..90");
        EXPECT(LCOrbitClampPetHideDelay(-4) == 0 && LCOrbitClampPetHideDelay(120) == 60, "pet hide clamped 0..60");
        EXPECT(LCOrbitClampPetPeekInterval(-1) == 0 && LCOrbitClampPetPeekInterval(99) == 30, "pet peek clamped 0..30");

        // 4. Coexistence policy (never auto-takeover)
        EXPECT(!LCOrbitIsLCUCManagerLoaded(), "LCUCManager not loaded in standalone test binary");
        EXPECT(LCOrbitShouldPauseForLCUCCoexistence(YES, NO), "pauses when LCUCManager is loaded and not taken over");
        EXPECT(!LCOrbitShouldPauseForLCUCCoexistence(YES, YES), "resumes after explicit user takeover");
        EXPECT(!LCOrbitShouldPauseForLCUCCoexistence(NO, NO), "does not pause when LCUCManager is absent");

        printf("Settings Center reorg policy & contracts: %lu assertions, %lu failures\n",
               (unsigned long)Assertions, (unsigned long)Failures);
        return Failures ? 1 : 0;
    }
}
