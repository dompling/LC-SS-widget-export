#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitAppearanceModeOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitAppearanceModeLabel(NSInteger mode);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitInterfaceFormOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitInterfaceFormLabel(BOOL petInBead);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitMultitaskSwitchModeOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitMultitaskSwitchModeLabel(NSInteger index);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitPresentationOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitPresentationLabel(NSInteger presentation);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitDockHandleOptions(void);
FOUNDATION_EXPORT NSInteger LCOrbitDockHandleIndex(NSInteger handleStyle, BOOL dropletPull);
FOUNDATION_EXPORT NSString *LCOrbitDockHandleLabel(NSInteger handleStyle, BOOL dropletPull);
FOUNDATION_EXPORT void LCOrbitResolveDockHandleSelection(NSInteger selectedIndex,
                                                         NSInteger *outHandleStyle,
                                                         BOOL *outDropletPull);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitPopAnimationOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitPopAnimationLabel(NSInteger mode);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitGlassMaterialOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitGlassMaterialLabel(BOOL clearGlass);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitDockExpandFormOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitDockExpandFormLabel(BOOL dockPetForm);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitGuestDiagnosticsOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitGuestDiagnosticsLabel(BOOL enabled);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitUpdateIntervalOptions(void);
FOUNDATION_EXPORT NSArray<NSNumber *> *LCOrbitUpdateIntervalHourValues(void);
FOUNDATION_EXPORT NSInteger LCOrbitUpdateIntervalIndexForHours(NSInteger hours);
FOUNDATION_EXPORT NSInteger LCOrbitUpdateIntervalHoursForIndex(NSInteger index);
FOUNDATION_EXPORT NSString *LCOrbitUpdateIntervalLabelForHours(NSInteger hours);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitUpdateScopeOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitUpdateScopeLabel(NSInteger scope);

FOUNDATION_EXPORT NSArray<NSString *> *LCOrbitBackupLocationOptions(void);
FOUNDATION_EXPORT NSString *LCOrbitBackupLocationLabel(NSInteger location);

FOUNDATION_EXPORT NSInteger LCOrbitClampPetSize(NSInteger value);
FOUNDATION_EXPORT NSInteger LCOrbitClampPetDockedAlpha(NSInteger value);
FOUNDATION_EXPORT NSInteger LCOrbitClampPetHideDelay(NSInteger value);
FOUNDATION_EXPORT NSInteger LCOrbitClampPetPeekInterval(NSInteger value);
FOUNDATION_EXPORT NSString *LCOrbitFormatPetSize(NSInteger value);
FOUNDATION_EXPORT NSString *LCOrbitFormatPetDockedAlpha(NSInteger value);
FOUNDATION_EXPORT NSString *LCOrbitFormatPetHideDelay(NSInteger value);
FOUNDATION_EXPORT NSString *LCOrbitFormatPetPeekInterval(NSInteger value);

FOUNDATION_EXPORT BOOL LCOrbitIsLCUCManagerLoaded(void);
FOUNDATION_EXPORT BOOL LCOrbitShouldPauseForLCUCCoexistence(BOOL lcucLoaded, BOOL takenOver);

NS_ASSUME_NONNULL_END
