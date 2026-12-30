#import "LCOrbitSettingsPolicy.h"

static NSString *OptionAt(NSArray<NSString *> *options, NSInteger index, NSInteger fallbackIndex) {
    if (index >= 0 && (NSUInteger)index < options.count) return options[(NSUInteger)index];
    return options[(NSUInteger)fallbackIndex];
}

NSArray<NSString *> *LCOrbitAppearanceModeOptions(void) {
    return @[@"跟随系统", @"日间", @"夜间"];
}

NSString *LCOrbitAppearanceModeLabel(NSInteger mode) {
    return OptionAt(LCOrbitAppearanceModeOptions(), mode, 0);
}

NSArray<NSString *> *LCOrbitInterfaceFormOptions(void) {
    return @[@"侧边栏", @"宠物"];
}

NSString *LCOrbitInterfaceFormLabel(BOOL petInBead) {
    return petInBead ? @"宠物" : @"侧边栏";
}

NSArray<NSString *> *LCOrbitMultitaskSwitchModeOptions(void) {
    return @[@"系统（LC）", @"微珠", @"自适应"];
}

NSString *LCOrbitMultitaskSwitchModeLabel(NSInteger index) {
    return OptionAt(LCOrbitMultitaskSwitchModeOptions(), index, 1);
}

NSArray<NSString *> *LCOrbitPresentationOptions(void) {
    return @[@"iPhone", @"iPad"];
}

NSString *LCOrbitPresentationLabel(NSInteger presentation) {
    return OptionAt(LCOrbitPresentationOptions(), presentation == 1 ? 1 : 0, 0);
}

NSArray<NSString *> *LCOrbitDockHandleOptions(void) {
    return @[@"胶囊", @"水滴", @"拉动水滴"];
}

NSInteger LCOrbitDockHandleIndex(NSInteger handleStyle, BOOL dropletPull) {
    if (dropletPull && handleStyle != 0) return 2;
    return handleStyle == 0 ? 0 : 1;
}

NSString *LCOrbitDockHandleLabel(NSInteger handleStyle, BOOL dropletPull) {
    return OptionAt(LCOrbitDockHandleOptions(), LCOrbitDockHandleIndex(handleStyle, dropletPull), 0);
}

void LCOrbitResolveDockHandleSelection(NSInteger selectedIndex,
                                       NSInteger *outHandleStyle,
                                       BOOL *outDropletPull) {
    NSInteger clamped = (selectedIndex >= 0 && selectedIndex <= 2) ? selectedIndex : 0;
    if (clamped == 0) {
        if (outHandleStyle) *outHandleStyle = 0;
        if (outDropletPull) *outDropletPull = NO;
    } else if (clamped == 1) {
        if (outHandleStyle) *outHandleStyle = 1;
        if (outDropletPull) *outDropletPull = NO;
    } else {
        if (outHandleStyle) *outHandleStyle = 1;
        if (outDropletPull) *outDropletPull = YES;
    }
}

NSArray<NSString *> *LCOrbitPopAnimationOptions(void) {
    return @[@"逐个", @"一起", @"关"];
}

NSString *LCOrbitPopAnimationLabel(NSInteger mode) {
    return OptionAt(LCOrbitPopAnimationOptions(), mode, 0);
}

NSArray<NSString *> *LCOrbitGlassMaterialOptions(void) {
    return @[@"标准玻璃", @"透明玻璃"];
}

NSString *LCOrbitGlassMaterialLabel(BOOL clearGlass) {
    return clearGlass ? @"透明玻璃" : @"标准玻璃";
}

NSArray<NSString *> *LCOrbitDockExpandFormOptions(void) {
    return @[@"微珠", @"宠物"];
}

NSString *LCOrbitDockExpandFormLabel(BOOL dockPetForm) {
    return dockPetForm ? @"宠物" : @"微珠";
}

NSArray<NSString *> *LCOrbitGuestDiagnosticsOptions(void) {
    return @[@"关闭", @"记录"];
}

NSString *LCOrbitGuestDiagnosticsLabel(BOOL enabled) {
    return enabled ? @"记录" : @"关闭";
}

NSArray<NSString *> *LCOrbitUpdateIntervalOptions(void) {
    return @[@"1 小时", @"3 小时", @"6 小时", @"12 小时", @"24 小时", @"手动"];
}

NSArray<NSNumber *> *LCOrbitUpdateIntervalHourValues(void) {
    return @[@1, @3, @6, @12, @24, @0];
}

NSInteger LCOrbitUpdateIntervalIndexForHours(NSInteger hours) {
    NSArray<NSNumber *> *values = LCOrbitUpdateIntervalHourValues();
    for (NSUInteger i = 0; i < values.count; i++) {
        if (values[i].integerValue == hours) return (NSInteger)i;
    }
    return 2; // Reason: default interval in LCUpdateChecker & prototype is 6 hours.
}

NSInteger LCOrbitUpdateIntervalHoursForIndex(NSInteger index) {
    NSArray<NSNumber *> *values = LCOrbitUpdateIntervalHourValues();
    if (index >= 0 && (NSUInteger)index < values.count) return values[(NSUInteger)index].integerValue;
    return 6;
}

NSString *LCOrbitUpdateIntervalLabelForHours(NSInteger hours) {
    return OptionAt(LCOrbitUpdateIntervalOptions(), LCOrbitUpdateIntervalIndexForHours(hours), 2);
}

NSArray<NSString *> *LCOrbitUpdateScopeOptions(void) {
    return @[@"已安装的源地址", @"全网 GitHub", @"源 + GitHub 双开"];
}

NSString *LCOrbitUpdateScopeLabel(NSInteger scope) {
    return OptionAt(LCOrbitUpdateScopeOptions(), scope, 2);
}

NSArray<NSString *> *LCOrbitBackupLocationOptions(void) {
    return @[@"本机", @"iCloud", @"外置"];
}

NSString *LCOrbitBackupLocationLabel(NSInteger location) {
    return OptionAt(LCOrbitBackupLocationOptions(), location, 0);
}

NSInteger LCOrbitClampPetSize(NSInteger value) {
    return MAX(24, MIN(120, value));
}

NSInteger LCOrbitClampPetDockedAlpha(NSInteger value) {
    return MAX(10, MIN(90, value));
}

NSInteger LCOrbitClampPetHideDelay(NSInteger value) {
    return value < 1 ? 0 : MIN(60, value);
}

NSInteger LCOrbitClampPetPeekInterval(NSInteger value) {
    return value < 1 ? 0 : MIN(30, value);
}

NSString *LCOrbitFormatPetSize(NSInteger value) {
    return [NSString stringWithFormat:@"%ld", (long)LCOrbitClampPetSize(value)];
}

NSString *LCOrbitFormatPetDockedAlpha(NSInteger value) {
    return [NSString stringWithFormat:@"%ld%%", (long)LCOrbitClampPetDockedAlpha(value)];
}

NSString *LCOrbitFormatPetHideDelay(NSInteger value) {
    NSInteger clamped = LCOrbitClampPetHideDelay(value);
    return clamped <= 0 ? @"不隐藏" : [NSString stringWithFormat:@"%ld 秒", (long)clamped];
}

NSString *LCOrbitFormatPetPeekInterval(NSInteger value) {
    NSInteger clamped = LCOrbitClampPetPeekInterval(value);
    return clamped <= 0 ? @"不探头" : [NSString stringWithFormat:@"%ld 秒", (long)clamped];
}

BOOL LCOrbitIsLCUCManagerLoaded(void) {
    return NSClassFromString(@"LCUCManager") != nil;
}

BOOL LCOrbitShouldPauseForLCUCCoexistence(BOOL lcucLoaded, BOOL takenOver) {
    return lcucLoaded && !takenOver;
}
