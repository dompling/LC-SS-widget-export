// LCFloatingMenu 1.0 | LC+SS Guest overlay and opt-in LC host UI overlay
// UIKit UI is rendered in the current Guest or developer-enabled LC host UI.
// The host can opt into LC's existing LiveProcess multitasking backend.
#import <UIKit/UIKit.h>
#import "../LCOrbit/Core/LCOrbitCore.h"
#import "../LCOrbit/Core/LCOrbitHost.h"
#import "../LCOrbit/Core/LCOrbitGitHub.h"
#import "../LCOrbit/Core/LCOrbitUpdateRelease.h"
#import "../LCOrbit/Core/LCOrbitStorage.h"
#import "../LCOrbit/Core/LCOrbitLog.h"
#import "../LCOrbit/Core/LCOrbitEventBus.h"
#import "../LCOrbit/Core/LCOrbitOverlayManager.h"
#import "../LCOrbit/Core/LCOrbitGuestService.h"
#import "../LCOrbit/Core/LCOrbitMultitask.h"
#import "../LCOrbit/Core/LCOrbitTaskSwitcher.h"
#import "../LCOrbit/Core/LCOrbitHostSettings.h"
#import "../LCOrbit/Core/LCOrbitPluginUpdater.h"
#import "../LCOrbit/Core/LCOrbitTweakAudit.h"
#import "../LCOrbit/Core/LCOrbitTweakSync.h"
#import "../LCOrbit/Core/LCOrbitSharedTweaksViewController.h"
#import "../LCOrbit/Core/LCOrbitLogViewer.h"
#import "../LCOrbit/Core/LCOrbitGuestUIKitDiagnostics.h"
#import "../LCOrbit/Core/LCOrbitSettingsPolicy.h"
#import "../LCOrbit/Core/LCOrbitSettingsViews.h"
#import "../LCOrbit/Core/LCOrbitPetSettingsVC.h"
#import "../LCOrbit/Core/LCOrbitPetGalleryVC.h"
#import "../LCOrbit/Core/LCOrbitPetBeadView.h"
#import "../LCOrbit/Core/LCOrbitMigration.h"
#import "../LCOrbit/Core/LCOrbitUpdateSettingsVC.h"
#import "../LCOrbit/Core/LCOrbitKeepAlive.h"
#import "../LCOrbit/Core/LCOrbitBackupCenterVC.h"
#import "../LCOrbit/Core/LCOrbitAppDetailVC.h"
#import "../LCOrbit/Core/LCOrbitUpdateEngine.h"
#import "../LCOrbit/Core/LCOrbitUpdateBadge.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

// Semantic version is maintained here; the exact source commit is embedded
// automatically by LCOrbit/Build/build.sh for reliable update comparison.
#define FM_MENU_VERSION @"1.0.52"
#ifndef FM_BUILD_COMMIT
#define FM_BUILD_COMMIT @"unknown"
#endif
static NSString *const FMRepositoryURL=@"https://github.com/dompling/LC-SS-widget-export";
static NSString *const FMUpdateAPI=@"https://api.github.com/repos/dompling/LC-SS-widget-export/releases/tags/fm-latest";
static NSString *const FMUpdateCacheVersion=@"LCFloatingMenu.updateIndicator.latestVersion";
static NSString *const FMUpdateCacheTime=@"LCFloatingMenu.updateIndicator.lastAttempt";
static NSString *const FMUpdateCacheSuccess=@"LCFloatingMenu.updateIndicator.lastSuccess";
static NSString *const FMUpdateCacheRelease=@"LCFloatingMenu.updateIndicator.release";
static NSString *const FMUpdateReleaseAvailable=@"LCFloatingMenuUpdateReleaseAvailable";
// Both the indicator and Settings use the same validated release metadata.
// fm-latest may contain only workflow metadata; its matching version tag
// holds the user-facing notes. A notes fetch failure still preserves a valid
// downloadable release and explicitly says notes are unavailable.
static NSUInteger FMUpdateRequestSequence=0;
static NSUInteger FMUpdateAcceptedSequence=0;
static void FMFetchUpdateRelease(NSTimeInterval timeout,void (^completion)(NSDictionary *,NSError *,NSUInteger)) {
    NSUInteger sequence=++FMUpdateRequestSequence;
    NSError *requestError=nil;
    NSURLRequest *request=[LCOrbitGitHub requestForURL:[NSURL URLWithString:FMUpdateAPI] timeout:timeout error:&requestError];
    if(!request) {completion(nil,requestError,sequence);return;}
    [LCOrbitGitHub performRequest:request completion:^(NSData *data,NSHTTPURLResponse *response,NSError *error) {
        if(error || response.statusCode!=200) {
            NSError *failure=error?:[NSError errorWithDomain:@"LCFloatingMenu.Update" code:response.statusCode
                userInfo:@{NSLocalizedDescriptionKey:[LCOrbitGitHub messageForStatusCode:response.statusCode]}];
            completion(nil,failure,sequence);return;
        }
        id json=data.length?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        NSError *metadataError=nil;
        NSDictionary *release=[LCOrbitUpdateRelease releaseFromJSON:json error:&metadataError];
        if(!release) {completion(nil,metadataError,sequence);return;}
        if(![release[@"notes"] isEqualToString:@"此版本未提供更新说明。"])
            {completion(release,nil,sequence);return;}
        NSString *version=release[@"version"];
        NSURL *notesURL=[NSURL URLWithString:[@"https://api.github.com/repos/dompling/LC-SS-widget-export/releases/tags/"
            stringByAppendingString:version]];
        NSURLRequest *notesRequest=[LCOrbitGitHub requestForURL:notesURL timeout:timeout error:nil];
        if(!notesRequest) {completion(release,nil,sequence);return;}
        [LCOrbitGitHub performRequest:notesRequest completion:^(NSData *notesData,NSHTTPURLResponse *notesResponse,NSError *notesError) {
            id detail=(!notesError && notesResponse.statusCode==200 && notesData.length)?
                [NSJSONSerialization JSONObjectWithData:notesData options:0 error:nil]:nil;
            if([detail isKindOfClass:NSDictionary.class] && [detail[@"tag_name"] isKindOfClass:NSString.class] &&
               [detail[@"tag_name"] isEqualToString:version]) {
                NSMutableDictionary *enriched=[release mutableCopy];
                enriched[@"notes"]=[LCOrbitUpdateRelease notesFromBody:detail[@"body"]];
                completion([enriched copy],nil,sequence);
            } else completion(release,nil,sequence);
        }];
    }];
}
// Cache updates run on the main queue. Version wins over request order;
// within a version, a newer request may accept a rebuilt artifact atomically.
// Matching artifacts can enrich missing notes without losing complete notes.
static NSDictionary *FMCacheUpdateRelease(NSDictionary *candidate,NSUInteger sequence) {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSDictionary *incoming=[LCOrbitUpdateRelease validatedRelease:candidate error:nil];
    NSDictionary *current=[LCOrbitUpdateRelease validatedRelease:[defaults objectForKey:FMUpdateCacheRelease] error:nil];
    if(!incoming) return current;
    NSDictionary *accepted=incoming;
    if(!current || [LCOrbitUpdateRelease isNewerRelease:incoming thanVersion:current[@"version"]]) {
        FMUpdateAcceptedSequence=sequence;
    } else if([LCOrbitUpdateRelease isNewerRelease:current thanVersion:incoming[@"version"]]) {
        accepted=current;
    } else {
        BOOL sameArtifact=[incoming[@"version"] isEqual:current[@"version"]] &&
            [incoming[@"commit"] isEqual:current[@"commit"]] &&
            [incoming[@"sha256"] isEqual:current[@"sha256"]] &&
            [incoming[@"downloadURL"] isEqual:current[@"downloadURL"]];
        if(sameArtifact) {
            if(![current[@"notes"] isEqualToString:@"此版本未提供更新说明。"])
                accepted=current;
            FMUpdateAcceptedSequence=MAX(FMUpdateAcceptedSequence,sequence);
        } else if(sequence>=FMUpdateAcceptedSequence) FMUpdateAcceptedSequence=sequence;
        else accepted=current;
    }
    [defaults setObject:accepted forKey:FMUpdateCacheRelease];
    [defaults setObject:accepted[@"version"] forKey:FMUpdateCacheVersion];
    [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:FMUpdateCacheSuccess];
    if(![accepted isEqual:current])
        [NSNotificationCenter.defaultCenter postNotificationName:FMUpdateReleaseAvailable object:nil];
    return accepted;
}
static NSTimeInterval const FMUpdateRefreshInterval=6*60*60;
static NSTimeInterval const FMUpdateRetryInterval=15*60;
static NSInteger FMVersionCompare(NSString *latest,NSString *installed) {
    NSArray *a=[latest componentsSeparatedByString:@"."],*b=[installed componentsSeparatedByString:@"."];
    if(a.count!=3 || b.count!=3) return NSNotFound;
    for(NSUInteger i=0;i<3;i++) {
        for(NSString *part in @[a[i],b[i]]) {
            if(!part.length || [part rangeOfCharacterFromSet:[NSCharacterSet.decimalDigitCharacterSet invertedSet]].location!=NSNotFound)
                return NSNotFound;
        }
        NSInteger x=[a[i] integerValue],y=[b[i] integerValue];
        if(x>y) return NSOrderedDescending;
        if(x<y) return NSOrderedAscending;
    }
    return NSOrderedSame;
}
static NSString *FMCommitSummary(void) {
    NSString *hash=FM_BUILD_COMMIT;
    if(hash.length!=40) return @"未标记构建";
    return [hash substringToIndex:7];
}
static inline CGFloat Clamp(CGFloat x, CGFloat a, CGFloat b) { return fmax(a,fmin(b,x)); }
static UIColor *RGBA(CGFloat r,CGFloat g,CGFloat b,CGFloat a) {
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}
// Reading a setting locks the config file and parses it twice (see LCOrbitStorage), and
// building the drawer or settings preview reads a few hundred of them. Between Begin and
// End one synchronous draw/input event reads one copy. Writes still go to the store.
@interface FMPreferenceSnapshot : LCOrbitPreferences
@property(nonatomic,copy) NSDictionary *values;
@end
@implementation FMPreferenceSnapshot
- (void)setObject:(id)value forKey:(NSString *)key {
    [super setObject:value forKey:key];
    if([LCOrbitStorage lastError]) return;
    NSMutableDictionary *next=[self.values mutableCopy];
    if(value) next[key]=value;else [next removeObjectForKey:key];
    self.values=next;
}
- (void)setObjectsFromDictionary:(NSDictionary<NSString *,id> *)objects {
    [super setObjectsFromDictionary:objects];
    if([LCOrbitStorage lastError] || !objects.count) return;
    NSMutableDictionary *next=[self.values mutableCopy] ?: [NSMutableDictionary dictionary];
    for(NSString *key in objects) {
        if(![key hasPrefix:@"LCFloatingMenu."] || [key isEqualToString:@"LCFloatingMenu.previousMultitaskMode"]) continue;
        id value=objects[key];
        if(value && value!=NSNull.null) next[key]=value;
        else [next removeObjectForKey:key];
    }
    self.values=next;
}
- (id)objectForKey:(NSString *)key {
    if(![key hasPrefix:@"LCFloatingMenu."] || [key isEqualToString:@"LCFloatingMenu.previousMultitaskMode"])
        return [super objectForKey:key];
    return self.values[key];
}
@end
static FMPreferenceSnapshot *FMSnapshot;
static NSUInteger FMSnapshotDepth;
static LCOrbitPreferences *HostDefaults(void) {
    if(FMSnapshot) return FMSnapshot;
    return [LCOrbitStorage preferences];
}
static void FMBeginPreferenceSnapshotUsingValues(NSDictionary *values) {
    if(FMSnapshotDepth++) return;
    FMSnapshot=[FMPreferenceSnapshot new];
    FMSnapshot.values=values?:[[LCOrbitStorage preferences] dictionaryRepresentation];
    [LCOrbitStorage beginReadSnapshot:FMSnapshot.values];
}
static void FMBeginPreferenceSnapshot(void) {
    FMBeginPreferenceSnapshotUsingValues(nil);
}
static void FMEndPreferenceSnapshot(void) {
    if(FMSnapshotDepth && !--FMSnapshotDepth) {
        [LCOrbitStorage endReadSnapshot];
        FMSnapshot=nil;
    }
}
static NSDictionary *GuestInfo(void) { return [LCOrbitHost guestInfo]; }
static BOOL FMHostUI(void) { return [LCOrbitHost isHostUI]; }
static NSString *GuestID(void) { return [LCOrbitHost guestIdentifier]; }
static NSString *FMAppKey(NSDictionary *app) { return app[@"identity"] ?: app[@"path"] ?: @""; }
static NSString *FMAppStatus(NSDictionary *app,BOOL current) {
    NSString *state=current?@"当前":app[@"status"];
    if(!state.length && [app[@"shared"] boolValue]) state=@"共享";
    return state;
}
static NSString *FMAppCaption(NSDictionary *app) {
    NSString *title=app[@"title"] ?: @"";
    NSString *state=FMAppStatus(app,[LCOrbitGuestService isCurrentGuest:app]);
    return state.length?[NSString stringWithFormat:@"%@ · %@",title,state]:title;
}
// What a row shows. The current app already wears a green light, so its title does not
// have to say so as well; anything else (shared, unavailable) still belongs on the row.
static NSString *FMAppRowTitle(NSDictionary *app) {
    if([LCOrbitGuestService isCurrentGuest:app]) return app[@"title"] ?: @"";
    return FMAppCaption(app);
}
static NSString *Pref(NSString *key) { return [LCOrbitStorage key:key forModule:@"LCFloatingMenu"]; }
// A drag produces dozens of values a second, and every write is a locked read-modify-write
// of the whole configuration document. Values therefore wait in this overlay while the finger
// moves (reads see them at once, so the preview follows), and land on disk once it lifts.
static NSMutableDictionary *FMStaged=nil;
static NSUInteger FMStagedRev=0;
static BOOL BoolPref(NSString *key,BOOL def) {
    id v=FMStaged[Pref(key)] ?: [HostDefaults() objectForKey:Pref(key)];
    return v?[v boolValue]:def;
}
// 0 关闭，0.5 是此前版本固定的手感，1 为两倍。旧版本只存开/关布尔，缺少
// hapticStrength 时回退读 haptic：关 → 0，开 → 0.5，于是升级后的默认手感不变。
static CGFloat HapticStrength(void) {
    id v=FMStaged[Pref(@"hapticStrength")] ?: [HostDefaults() objectForKey:Pref(@"hapticStrength")];
    if([v isKindOfClass:NSNumber.class]) return Clamp([v doubleValue],0,1);
    return BoolPref(@"haptic",YES)?.5:0;
}
// The row shows the raw percentage only; the midpoint is where the old fixed
// feel sat, so 50% always means "same as before" without extra words.
static NSString *FMHapticPercent(CGFloat value) {
    return [NSString stringWithFormat:@"%d%%",(int)lround(Clamp(value,0,1)*100)];
}
// Every tap-confirmation goes through here so one setting decides whether it
// happens and how strong it feels. iOS 13 gained an intensity argument; older
// systems keep their fixed weight, so callers pass a value that matches the
// style they picked. The slider's midpoint leaves that value untouched.
static void FMHaptic(UIImpactFeedbackStyle style,CGFloat intensity) {
    CGFloat strength=HapticStrength();
    if(strength<=0) return;
    CGFloat scaled=Clamp(intensity*strength/.5,0,1);
    UIImpactFeedbackGenerator *generator=[[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [generator prepare];
    if(@available(iOS 13.0,*)) [generator impactOccurredWithIntensity:scaled];
    else [generator impactOccurred];
}
static CGFloat FloatPref(NSString *key,CGFloat def) {
    id v=FMStaged[Pref(key)] ?: [HostDefaults() objectForKey:Pref(key)];
    return v?[v doubleValue]:def;
}
static NSString *StringPref(NSString *key,NSString *def) {
    id v=FMStaged[Pref(key)] ?: [HostDefaults() objectForKey:Pref(key)];
    return [v isKindOfClass:NSString.class]?v:def;
}
// Cache hot global-hook booleans in memory so UIWindow.layoutSubviews and
// orientation/idleTimer swizzles never touch LCOrbitStorage on every call.
static BOOL FMCachedGlobalHookPrefsLoaded=NO;
static BOOL FMCachedUnlockOrientation=YES;
static BOOL FMCachedLockBanRightLandscape=YES;
static BOOL FMCachedKeepScreenAwake=NO;
static void FMRefreshGlobalHookPrefCache(void) {
    FMCachedUnlockOrientation=BoolPref(@"unlockOrientation",YES);
    FMCachedLockBanRightLandscape=BoolPref(@"lockBanRightLandscape",YES);
    FMCachedKeepScreenAwake=BoolPref(@"keepScreenAwake",NO);
    FMCachedGlobalHookPrefsLoaded=YES;
}
static inline BOOL FMUnlockOrientationCached(void) {
    if(!FMCachedGlobalHookPrefsLoaded) FMRefreshGlobalHookPrefCache();
    return FMCachedUnlockOrientation;
}
static inline BOOL FMLockBanRightLandscapeCached(void) {
    if(!FMCachedGlobalHookPrefsLoaded) FMRefreshGlobalHookPrefCache();
    return FMCachedLockBanRightLandscape;
}
static inline BOOL FMKeepScreenAwakeCached(void) {
    if(!FMCachedGlobalHookPrefsLoaded) FMRefreshGlobalHookPrefCache();
    return FMCachedKeepScreenAwake;
}
static void FMUpdateGlobalHookPrefCacheForKey(NSString *key,id value) {
    NSString *name=[key hasPrefix:@"LCFloatingMenu."]?[key substringFromIndex:15]:key;
    if([name isEqualToString:@"unlockOrientation"]) FMCachedUnlockOrientation=value?[value boolValue]:YES;
    else if([name isEqualToString:@"lockBanRightLandscape"]) FMCachedLockBanRightLandscape=value?[value boolValue]:YES;
    else if([name isEqualToString:@"keepScreenAwake"]) FMCachedKeepScreenAwake=value?[value boolValue]:NO;
}
static void SetPref(NSString *key,id value) {
    [HostDefaults() setObject:value forKey:Pref(key)];
    NSError *error=[LCOrbitStorage lastError];
    if(error) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbitConfigurationWriteFailed"
            object:nil userInfo:@{@"error":error}];
        return;
    }
    FMUpdateGlobalHookPrefCacheForKey(key,value);
}
static void FMSetPrefs(NSDictionary<NSString *,id> *pairs) {
    if(!pairs.count) return;
    NSMutableDictionary<NSString *,id> *prefixed=[NSMutableDictionary dictionaryWithCapacity:pairs.count];
    for(NSString *key in pairs) prefixed[Pref(key)]=pairs[key];
    [HostDefaults() setObjectsFromDictionary:prefixed];
    NSError *error=[LCOrbitStorage lastError];
    if(error) {
        [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbitConfigurationWriteFailed"
            object:nil userInfo:@{@"error":error}];
        return;
    }
    for(NSString *key in pairs) FMUpdateGlobalHookPrefCacheForKey(key,pairs[key]==NSNull.null?nil:pairs[key]);
}
static void FMStagePreference(NSString *key,id value) {
    if(!key.length) return;
    if(!FMStaged) FMStaged=[NSMutableDictionary dictionary];
    FMStaged[Pref(key)]=value;
    FMStagedRev++;
    FMUpdateGlobalHookPrefCacheForKey(key,value);
}
static BOOL FMHasStagedPreferences(void) { return FMStaged.count>0; }
static void FMCommitStagedPreferences(void) {
    if(!FMStaged.count) return;
    NSDictionary *pending=[FMStaged copy];
    [FMStaged removeAllObjects];
    [HostDefaults() setObjectsFromDictionary:pending];
    FMStagedRev++;
    NSError *error=[LCOrbitStorage lastError];
    if(error) [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbitConfigurationWriteFailed"
        object:nil userInfo:@{@"error":error}];
    else {
        for(NSString *key in pending) FMUpdateGlobalHookPrefCacheForKey(key,pending[key]==NSNull.null?nil:pending[key]);
    }
}
static NSString *AppPref(void) {return [NSString stringWithFormat:@"appEnabled.%@", GuestID()];}
// Recency is independent of manual menu order and favorites. Store scoped
// identities so private/shared apps with identical filenames stay distinct.
static void FMRememberOpenedApp(NSDictionary *app) {
    if(![app isKindOfClass:NSDictionary.class] || [app[@"builtin"] boolValue]) return;
    NSString *key=FMAppKey(app);
    if(!key.length || [key isEqualToString:@"ui"] || [key isEqualToString:@"builtin/SideStore"]) return;
    // 始终记录最后活跃的应用标识，供“启动自动打开上次应用”功能使用
    SetPref(@"lastActiveAppKey",key);
    if(!BoolPref(@"recentAppsFirst",NO)) return;
    id stored=[HostDefaults() objectForKey:Pref(@"recentOpenedAppKeys")];
    NSArray *previous=[stored isKindOfClass:NSArray.class]?stored:@[];
    if([previous.firstObject isEqualToString:key]) return;
    NSMutableArray<NSString *> *recent=[NSMutableArray arrayWithObject:key];
    for(id item in previous) {
        if([item isKindOfClass:NSString.class] && ![item isEqualToString:key] && recent.count<40)
            [recent addObject:item];
    }
    SetPref(@"recentOpenedAppKeys",recent);
}


// File work stays off the UI thread. Launch waits for sharing so the next
// shared Guest sees the updated dylib rather than racing the copy.
static void FMSyncSharedTweaks(void (^completion)(void)) {
    if(!FMHostUI() || ![LCOrbitTweakSync automaticSyncEnabled]) {
        if(completion) completion();
        return;
    }
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{queue=dispatch_queue_create("LCOrbit.automatic-sharing",DISPATCH_QUEUE_SERIAL);});
    dispatch_async(queue,^{
        [LCOrbitTweakSync syncAutomaticallyIfNeeded];
        if(completion) dispatch_async(dispatch_get_main_queue(),completion);
    });
}

// Local diagnostics: bounded rotation, no app content, certificates or secrets.
static void FMLog(NSString *event, NSString *detail) {
    [LCOrbitLog appendEvent:event details:detail kind:@"runtime"];
}


// Public Guest APIs are implemented in LCOrbitGuestService for all future modules.
static NSArray<NSDictionary*> *InstalledApps(void) { return [LCOrbitGuestService installedApps]; }

// One drawer opening used to walk the inventory four to five times: the toggle,
// the active-app bookkeeping and every visibleApps caller each rescanned both
// roots, parsed LCAppInfo.plist plus Info.plist per app and canonicalised every
// folder. A snapshot holds a single opening to one scan. Writes invalidate it
// explicitly, so hidden/locked state never comes back stale.
static NSArray<NSDictionary*> *FMInstalledAppsSnapshot;
static CFTimeInterval FMInstalledAppsSnapshotAt;
static BOOL FMInstalledAppsSnapshotValid;
static void FMInvalidateInstalledApps(void) {
    FMInstalledAppsSnapshotValid=NO;
    FMInstalledAppsSnapshot=nil;
}
static NSArray<NSDictionary*> *InstalledAppsCached(void) {
    CFTimeInterval now=CACurrentMediaTime();
    if(FMInstalledAppsSnapshotValid && FMInstalledAppsSnapshot && now-FMInstalledAppsSnapshotAt<1.5)
        return FMInstalledAppsSnapshot;
    NSArray<NSDictionary*> *fresh=InstalledApps();
    FMInstalledAppsSnapshot=fresh?:@[];
    FMInstalledAppsSnapshotAt=now;
    FMInstalledAppsSnapshotValid=YES;
    return FMInstalledAppsSnapshot;
}

static BOOL FMSetAppHidden(NSDictionary *app, BOOL hidden) {
    NSString *folder=app[@"folder"];
    if(![folder isKindOfClass:NSString.class] || !folder.length) return NO;
    NSString *file=[folder stringByAppendingPathComponent:@"LCAppInfo.plist"];
    NSMutableDictionary *info=[NSMutableDictionary dictionaryWithContentsOfFile:file] ?: [NSMutableDictionary dictionary];
    info[@"isHidden"]=@(hidden);
    if(!hidden) {
        // 取消隐藏时连带解除锁定，恢复干净正常状态
        info[@"isLocked"]=@NO;
    } else {
        info[@"isLocked"]=@YES;
    }
    NSError *error=nil;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:info
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    BOOL ok=data && [data writeToFile:file options:NSDataWritingAtomic error:&error];
    if(ok) {
        FMInvalidateInstalledApps();
        FMLog(@"app-hide-toggle",[NSString stringWithFormat:@"app=%@ hidden=%d",FMAppKey(app),hidden]);
    }
    return ok;
}

// UIScreen describes the display's base appearance; a Guest's UIWindowScene
// can report its own forced Light/Dark appearance instead of the device choice.
// Read screen traits first so "Follow System" does not inherit Guest styling.
static __weak UIWindowScene *FMStyleScene;
static UIUserInterfaceStyle FMLastResolvedSystemStyle=UIUserInterfaceStyleLight;
static BOOL FMValidStyle(UIUserInterfaceStyle style) {
    return style==UIUserInterfaceStyleLight || style==UIUserInterfaceStyleDark;
}
static UIUserInterfaceStyle FMSystemAppearance(void) {
    UIUserInterfaceStyle style=UIScreen.mainScreen.traitCollection.userInterfaceStyle;
    if(!FMValidStyle(style)) {
        style=FMStyleScene.traitCollection.userInterfaceStyle;
        if(!FMValidStyle(style)) {
            for(UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if(![scene isKindOfClass:UIWindowScene.class] ||
                   scene.activationState!=UISceneActivationStateForegroundActive) continue;
                style=((UIWindowScene *)scene).traitCollection.userInterfaceStyle;
                if(FMValidStyle(style)) break;
            }
        }
    }
    // Retain the last resolved style during transient Unspecified traits.
    if(FMValidStyle(style)) FMLastResolvedSystemStyle=style;
    return FMLastResolvedSystemStyle;
}
static UIUserInterfaceStyle FMMenuAppearance(void) {
    NSInteger mode=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
    return mode==1?UIUserInterfaceStyleLight:mode==2?UIUserInterfaceStyleDark:FMSystemAppearance();
}
static UIUserInterfaceStyle FMMenuOverride(void) {
    // Even Follow System needs an explicit style: Unspecified inherits the
    // Guest's UIUserInterfaceStyle=Light / parent-window trait in some apps.
    // Override only our module view, never LCOrbit's shared UIWindow.
    return FMMenuAppearance();
}
static BOOL FMMenuDark(void) { return FMMenuAppearance()==UIUserInterfaceStyleDark; }
typedef NS_ENUM(NSUInteger, FMColorRole) {
    FMColorAccent, FMColorText, FMColorSecondary, FMColorBackground,
    FMColorSurface, FMColorGlass, FMColorRow, FMColorTool, FMColorBorder
};
static UIColor *FMFromHex(NSString *hex, unsigned fallback) {
    unsigned rgb=fallback;
    if([hex isKindOfClass:NSString.class] && hex.length==7 && [hex hasPrefix:@"#"]) {
        unsigned value=0;
        NSScanner *scanner=[NSScanner scannerWithString:[hex substringFromIndex:1]];
        if([scanner scanHexInt:&value] && scanner.isAtEnd) rgb=value;
    }
    return RGBA(((rgb>>16)&255)/255.,((rgb>>8)&255)/255.,(rgb&255)/255.,1);
}
static NSString *FMHex(UIColor *color) {
    CGFloat r=0,g=0,b=0,a=0;
    if(![color getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X",
        (unsigned)round(Clamp(r,0,1)*255),(unsigned)round(Clamp(g,0,1)*255),
        (unsigned)round(Clamp(b,0,1)*255)];
}
static UIColor *FMMix(UIColor *a,UIColor *b,CGFloat ratio) {
    CGFloat ar=0,ag=0,ab=0,alpha=0,br=0,bg=0,bb=0;
    [a getRed:&ar green:&ag blue:&ab alpha:&alpha];
    [b getRed:&br green:&bg blue:&bb alpha:&alpha];
    ratio=Clamp(ratio,0,1);
    return RGBA(ar+(br-ar)*ratio,ag+(bg-ag)*ratio,ab+(bb-ab)*ratio,1);
}
static UIColor *FMAccentFor(BOOL dark) {
    if(BoolPref(@"easterEggIOSTheme", NO)) {
        return FMFromHex(dark?@"#0A84FF":@"#007AFF", dark?0x0A84FF:0x007AFF);
    }
    return FMFromHex([HostDefaults() stringForKey:Pref(dark?@"accentDark":@"accentLight")],
                     dark?0x8AC9FF:0x245DAB);
}
static UIColor *FMThemeColor(FMColorRole role) {
    BOOL dark=FMMenuDark();
    if(BoolPref(@"easterEggIOSTheme", NO)) {
        switch(role) {
            case FMColorAccent:
                return FMFromHex(dark?@"#0A84FF":@"#007AFF", dark?0x0A84FF:0x007AFF);
            case FMColorText:
                return FMFromHex(dark?@"#FFFFFF":@"#000000", dark?0xFFFFFF:0x000000);
            case FMColorSecondary:
                return FMFromHex(@"#8E8E93", 0x8E8E93);
            case FMColorBackground:
                return FMFromHex(dark?@"#000000":@"#F2F2F7", dark?0x000000:0xF2F2F7);
            case FMColorSurface:
                return FMFromHex(dark?@"#1C1C1E":@"#FFFFFF", dark?0x1C1C1E:0xFFFFFF);
            case FMColorGlass:
                return FMFromHex(dark?@"#2C2C2E":@"#E5E5EA", dark?0x2C2C2E:0xE5E5EA);
            case FMColorRow:
                return FMFromHex(dark?@"#1C1C1E":@"#FFFFFF", dark?0x1C1C1E:0xFFFFFF);
            case FMColorTool:
                return FMFromHex(dark?@"#2C2C2E":@"#E5E5EA", dark?0x2C2C2E:0xE5E5EA);
            case FMColorBorder:
                return FMFromHex(dark?@"#38383A":@"#D1D1D6", dark?0x38383A:0xD1D1D6);
        }
    }
    UIColor *accent=FMAccentFor(dark);
    UIColor *surface=FMFromHex(nil,dark?0x1A2537:0xFFFFFF);
    switch(role) {
        case FMColorAccent: return accent;
        case FMColorText: return FMFromHex(nil,dark?0xF3F7FF:0x182638);
        case FMColorSecondary: return FMFromHex(nil,dark?0xC3CEDE:0x4B5B6C);
        case FMColorBackground: return FMMix(FMFromHex(nil,dark?0x0B1220:0xF7F9FD),accent,dark?.12:.085);
        case FMColorSurface: return FMMix(surface,accent,dark?.21:.075);
        case FMColorGlass: return FMMix(FMFromHex(nil,dark?0x22334A:0xF2F8FF),accent,.38);
        case FMColorRow: return FMMix(surface,accent,dark?.36:.18);
        case FMColorTool: return FMMix(surface,accent,dark?.43:.24);
        case FMColorBorder: return FMMix(FMFromHex(nil,dark?0x6B829A:0x97A8B8),accent,.36);
    }
    return surface;
}
static UIColor *FMAccent(void) { return FMThemeColor(FMColorAccent); }
static UIColor *FMSwitchGreen(void) {
    return [UIColor colorWithRed:52/255.0 green:199/255.0 blue:89/255.0 alpha:1.0];
}
// Recolor existing settings controls without replacing an active UIColorWell.
static NSArray<UIColor *> *FMSettingsPalette(void) {
    NSMutableArray *colors=[NSMutableArray array];
    for(NSUInteger role=FMColorAccent;role<=FMColorBorder;role++) [colors addObject:FMThemeColor(role)];
    for(NSNumber *alpha in @[@.20,@.25,@.35,@.50]) [colors addObject:[FMAccent() colorWithAlphaComponent:alpha.doubleValue]];
    return colors;
}
static UIColor *FMUpdatedSettingsColor(UIColor *color,NSArray *before,NSArray *after) {
    if(!color) return nil;
    NSUInteger index=[before indexOfObject:color];
    return index==NSNotFound?color:after[index];
}
static void FMRefreshSettingsColors(UIView *view,NSArray *before,NSArray *after) {
    if([view isKindOfClass:UIColorWell.class]) return;
    view.backgroundColor=FMUpdatedSettingsColor(view.backgroundColor,before,after);
    view.tintColor=FMUpdatedSettingsColor(view.tintColor,before,after);
    if(view.layer.borderColor) view.layer.borderColor=FMUpdatedSettingsColor(
        [UIColor colorWithCGColor:view.layer.borderColor],before,after).CGColor;
    if([view isKindOfClass:UILabel.class]) {
        UILabel *label=(UILabel *)view;
        label.textColor=FMUpdatedSettingsColor(label.textColor,before,after);
    }
    if([view isKindOfClass:UIButton.class]) {
        UIButton *button=(UIButton *)view;
        for(NSNumber *state in @[@(UIControlStateNormal),@(UIControlStateSelected)]) {
            UIColor *color=[button titleColorForState:state.unsignedIntegerValue];
            if(color) [button setTitleColor:FMUpdatedSettingsColor(color,before,after) forState:state.unsignedIntegerValue];
        }
    }
    if([view isKindOfClass:UISlider.class]) {view.tintColor=FMAccent();return;}
    if([view isKindOfClass:UISwitch.class]) {((UISwitch *)view).onTintColor=FMSwitchGreen();return;}
    for(UIView *child in view.subviews) FMRefreshSettingsColors(child,before,after);
}
static CGFloat FMOrbScale(void) {
    return Clamp(FloatPref(@"orbScale",Clamp(FloatPref(@"orbWidth",12)/12.,.70,1.90)),.70,1.90);
}
// The shape a drawer morph is built with, caught up with the staged values. Each key is
// asked for again only after one of them changes: the geometry reads several, and the store
// behind them is a file.
static NSArray<NSDictionary *> *FMOrbStyleOptions(void) {
    static NSArray *options;static dispatch_once_t once;
    dispatch_once(&once, ^{ options=@[
        // The first four shape the handle, with the wloc dock's ranges and steps.
        @{@"key":@"orbHandleReach",@"title":@"凸出宽度",@"min":@(14),@"max":@(34),@"default":@(22),@"unit":@"点",@"step":@(1)},
        @{@"key":@"orbDropletCurve",@"title":@"凹角弧度",@"min":@(0.4),@"max":@(2.0),@"default":@(1.0),@"unit":@"%",@"step":@(0.05)},
        @{@"key":@"orbDropletExtend",@"title":@"上下延长度",@"min":@(0.4),@"max":@(2.5),@"default":@(1.0),@"unit":@"%",@"step":@(0.05)},
        @{@"key":@"orbDropletBase",@"title":@"底座厚度",@"min":@(0),@"max":@(16),@"default":@(0),@"unit":@"点",@"step":@(1)},
        @{@"key":@"orbHandleLength",@"title":@"长度",@"min":@(56),@"max":@(140),@"default":@(80),@"unit":@"点",@"step":@(2)},
        @{@"key":@"orbCapsuleCorner",@"title":@"圆角",@"min":@(0.55),@"max":@(1),@"default":@(0.83),@"unit":@"%",@"step":@(0.01)},
        @{@"key":@"orbSoftness",@"title":@"柔和度",@"min":@(0.4),@"max":@(1.6),@"default":@(1),@"unit":@"%",@"step":@(0.05)},
        @{@"key":@"orbGlowLength",@"title":@"背景散光长度",@"min":@(0),@"max":@(100),@"default":@(56),@"unit":@"点",@"step":@(1)},
        @{@"key":@"orbGlowBrightness",@"title":@"背景散光亮度",@"min":@(0),@"max":@(0.35),@"default":@(0.16),@"unit":@"%",@"step":@(0.01)},
        @{@"key":@"orbSnapDuration",@"title":@"吸边动画时长",@"min":@(0.2),@"max":@(0.65),@"default":@(0.34),@"unit":@"秒",@"step":@(0.01)},
        @{@"key":@"orbSnapDamping",@"title":@"吸边回弹阻尼",@"min":@(0.65),@"max":@(1),@"default":@(0.78),@"unit":@"%",@"step":@(0.01)},
        // How long the bead rests before it fades, and how faint it gets (the dock's ranges).
        @{@"key":@"fadeDelay",@"title":@"停手多久后淡化",@"min":@(2),@"max":@(15),@"default":@(5),@"unit":@"秒",@"step":@(1)},
        @{@"key":@"fadedOpacity",@"title":@"淡化后的透明度",@"min":@(0.05),@"max":@(0.6),@"default":@(0.2),@"unit":@"%",@"step":@(0.05)},
    ]; });
    return options;
}
static NSArray<NSDictionary *> *FMMenuStyleOptions(void) {
    return @[
        @{@"key":@"menuExtension",@"title":@"上下延展长度",@"min":@12,@"max":@44,@"default":@28,@"unit":@"点",@"step":@1},
        @{@"key":@"menuCornerRadius",@"title":@"外框圆角半径",@"min":@8,@"max":@36,@"default":@26,@"unit":@"点",@"step":@1},
        @{@"key":@"menuCurveSoftness",@"title":@"凹角弧度",@"min":@.2,@"max":@.9,@"default":@.64,@"unit":@"%",@"step":@.01},
        @{@"key":@"menuCompactIconSize",@"title":@"图标模式图标大小",@"min":@28,@"max":@50,@"default":@46,@"unit":@"点",@"step":@1},
        @{@"key":@"menuListIconSize",@"title":@"列表模式图标大小",@"min":@24,@"max":@44,@"default":@36,@"unit":@"点",@"step":@1},
        @{@"key":@"adaptiveDockIconSize",@"title":@"自适应 Dock 图标大小",@"min":@24,@"max":@50,@"default":@36,@"unit":@"点",@"step":@1},
        // On top of whatever the head needs cleared, none of it by default; below zero it
        // lifts the whole block instead, as far as the top edge.
        @{@"key":@"menuTopPadding",@"title":@"上方留白",@"min":@(-16),@"max":@40,@"default":@0,@"unit":@"点",@"step":@1}
    ];
}
// The same lookup for the drawer's shape while a morph is being prepared: staged values win,
// and a box is rebuilt only when one of them changes.
static CGFloat FMMenuStyleValue(NSString *key) {
    for(NSDictionary *option in FMMenuStyleOptions()) if([option[@"key"] isEqualToString:key]) {
        CGFloat fallback=[option[@"default"] doubleValue],value=FloatPref(key,fallback);
        return Clamp(isfinite(value)?value:fallback,[option[@"min"] doubleValue],[option[@"max"] doubleValue]);
    }
    return 0;
}
static CGFloat FMOrbStyleValue(NSString *key) {
    for(NSDictionary *option in FMOrbStyleOptions()) if([option[@"key"] isEqualToString:key]) {
        CGFloat fallback=[option[@"default"] doubleValue];
        CGFloat value=FloatPref(key,fallback);
        return Clamp(isfinite(value)?value:fallback,[option[@"min"] doubleValue],[option[@"max"] doubleValue]);
    }
    return 0;
}
// 0 is the capsule, 1 the droplet.
static BOOL FMOrbHandleIsCapsule(void) {
    return !(FloatPref(@"orbHandleStyle",0)>=.5);
}
// The side silhouettes (the docked handle, the drawer) are members of one
// nine-segment family (M C L C L C L C Z), so any frame between two of them moves
// a handful of parameters instead of blending Bezier controls, which would bulge
// the shoulders. Values describe a right-hand dock; callers mirror the finished
// path for a left dock. A root flare with a negative vertical size is a convex
// corner of the body instead of a concave flare onto the wall.
typedef struct {
    CGFloat left,top,wall,bottom; // inner edge, top and bottom at the wall, docking wall
    CGFloat rx,ryt,ryb;           // root flares: horizontal size, vertical size of the top and the bottom one
    CGFloat a,b;                  // flare handle ratios (vertical / horizontal)
    CGFloat rdx,rdy,kx,ky;        // inner corners: radii and handle lengths
} FMNotchParams;
static inline CGFloat FMLerp(CGFloat from,CGFloat to,CGFloat t) { return from+(to-from)*t; }
static inline CGFloat FMSmooth(CGFloat x) { x=Clamp(x,0,1); return x*x*(3-2*x); }
static UIBezierPath *FMNotchFamilyPath(FMNotchParams p) {
    CGFloat x1=p.wall-p.rx,x2=p.left+p.rdx;
    CGFloat t0=p.top+p.ryt,b0=p.bottom-p.ryb;
    UIBezierPath *path=[UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(p.wall,p.top)];
    [path addCurveToPoint:CGPointMake(x1,t0)
            controlPoint1:CGPointMake(p.wall,p.top+p.ryt*p.a)
            controlPoint2:CGPointMake(x1+p.rx*p.b,t0)];
    [path addLineToPoint:CGPointMake(x2,t0)];
    [path addCurveToPoint:CGPointMake(p.left,t0+p.rdy)
            controlPoint1:CGPointMake(x2-p.kx,t0)
            controlPoint2:CGPointMake(p.left,t0+p.rdy-p.ky)];
    [path addLineToPoint:CGPointMake(p.left,b0-p.rdy)];
    [path addCurveToPoint:CGPointMake(x2,b0)
            controlPoint1:CGPointMake(p.left,b0-p.rdy+p.ky)
            controlPoint2:CGPointMake(x2-p.kx,b0)];
    [path addLineToPoint:CGPointMake(x1,b0)];
    [path addCurveToPoint:CGPointMake(p.wall,p.bottom)
            controlPoint1:CGPointMake(x1+p.rx*p.b,b0)
            controlPoint2:CGPointMake(p.wall,p.bottom-p.ryb*p.a)];
    [path closePath];
    return path;
}
// The drawer's head: an ordinary rounded corner against the wall, with only its foot
// flowing into the screen edge, or the sweep at both ends it used to have. Read as a
// number, because the geometry tests reach the settings through FloatPref alone.
static BOOL FMDrawerRoundedTop(void) { return FloatPref(@"roundedTop",1)>=.5; }
// The open drawer, exactly as FMSideNotchPath draws it.
static FMNotchParams FMDrawerNotchParams(CGFloat w,CGFloat h,BOOL compact) {
    CGFloat r=MIN(FMMenuStyleValue(@"menuExtension")*(compact?26./28:30./28),MIN(w*.48,h*.17));
    CGFloat radius=MIN(FMMenuStyleValue(@"menuCornerRadius")*(compact?1:30./26),MIN(w-r,h*.25));
    CGFloat softness=FMMenuStyleValue(@"menuCurveSoftness");
    // A root flare with a negative vertical size is a convex corner of the body instead of a
    // flare onto the wall, so the head becomes an ordinary corner by moving the wall's start
    // down by the corner's own height and taking the flare back up by the same amount.
    BOOL rounded=FMDrawerRoundedTop();
    FMNotchParams p={0,rounded?radius:0,w,h,r,rounded?-radius:r,r,softness,1,
                     radius,radius,radius,radius*(1-(1-softness)*1.25)};
    return p;
}
// The docked handle as the wloc dock draws it (its DockLayout.metrics(at: 0) with
// DockMetrics.clamped()), in screen points and measured from the docking wall.
// The capsule has four convex corners of one size; the droplet has concave
// flares onto the wall (a negative length is a convex corner, as in the capsule).
typedef struct {
    CGFloat reach,half;                                  // protrusion from the wall, half the body length
    CGFloat topLength,topDepth,bottomLength,bottomDepth; // wall corners: along the wall / out from it
    CGFloat cornerX,cornerY,cornerK;                     // outer corner radii and handle ratio
} FMHandleMetrics;
static FMHandleMetrics FMHandleMetricsFor(CGFloat reach,CGFloat length,CGFloat softness,BOOL capsule,CGFloat cornerScale) {
    CGFloat depth=MIN(.586*reach*softness,.8*reach),tail=.675*reach*softness;
    FMHandleMetrics m={reach,length/2,depth*(.675/.586),depth,tail,depth,.413*reach,.525*reach,.575};
    if(capsule) {
        // The outer corners are rounded blunt ellipses (wider than they are tall)
        // and the wall corners turn into the same shape.
        CGFloat cx=cornerScale*reach/2,cy=MIN(cx*.525/.413,length/2);
        m.topLength=m.bottomLength=-cy;
        m.topDepth=m.bottomDepth=cx;
        m.cornerX=cx;m.cornerY=cy;
    }
    m.reach=MAX(m.reach,4);
    m.half=MAX(m.half,8);
    m.cornerX=Clamp(m.cornerX,0,m.reach*.5);
    m.cornerY=Clamp(m.cornerY,0,m.half);
    // A wall corner's depth plus the outer corner's radius must fit in the reach.
    CGFloat room=MAX(m.reach-m.cornerX,0);
    if(m.topLength<0) m.topLength=-MIN(-m.topLength,m.half);
    if(m.bottomLength<0) m.bottomLength=-MIN(-m.bottomLength,m.half);
    m.topDepth=Clamp(m.topDepth,0,room);
    m.bottomDepth=Clamp(m.bottomDepth,0,room);
    return m;
}
// The handle's own frame: reach wide, and as tall as the body plus the longer
// wall flare on each side.
static CGSize FMHandleFrameSize(FMHandleMetrics m) {
    return CGSizeMake(m.reach,2*m.half+2*MAX(0,MAX(m.topLength,m.bottomLength)));
}
// The handle as family parameters. unit converts screen points into the
// coordinates of the path; left and top place the handle's frame. At rest the
// top and bottom wall corners are equally deep and of one kind (see
// FMHandleMetricsFor), so they share a depth and a handle ratio; only their
// lengths along the wall can differ.
static FMNotchParams FMHandleNotchParams(FMHandleMetrics m,CGFloat unit,CGFloat left,CGFloat top) {
    CGFloat mid=FMHandleFrameSize(m).height*.5,bodyTop=mid-m.half,bodyBottom=mid+m.half;
    CGFloat flare=m.topLength>=0?.725:m.cornerK;
    FMNotchParams p={left,top+(bodyTop-m.topLength)*unit,left+m.reach*unit,top+(bodyBottom+m.bottomLength)*unit,
        m.topDepth*unit,m.topLength*unit,m.bottomLength*unit,flare,flare,
        m.cornerX*unit,m.cornerY*unit,m.cornerK*m.cornerX*unit,m.cornerK*m.cornerY*unit};
    return p;
}
// The handle the settings describe, in screen points. The bead-size setting
// scales reach and length; the rest follows from them.
static FMHandleMetrics FMOrbHandleMetrics(BOOL capsule) {
    CGFloat scale=FMOrbScale();
    CGFloat reach=FMOrbStyleValue(@"orbHandleReach")*scale;
    CGFloat length=FMOrbStyleValue(@"orbHandleLength")*scale;
    CGFloat softness=FMOrbStyleValue(@"orbSoftness");
    CGFloat baseGap=!capsule ? FMOrbStyleValue(@"orbDropletBase")*scale : 0;
    CGFloat curveFactor=!capsule ? FMOrbStyleValue(@"orbDropletCurve") : 1.0;
    CGFloat extendFactor=!capsule ? FMOrbStyleValue(@"orbDropletExtend") : 1.0;
    if(curveFactor<=0.01) curveFactor=1.0;
    if(extendFactor<=0.01) extendFactor=1.0;
    if(baseGap <= 0.001 && fabs(curveFactor-1.0)<1e-6 && fabs(extendFactor-1.0)<1e-6) {
        return FMHandleMetricsFor(reach,length,softness,capsule,FMOrbStyleValue(@"orbCapsuleCorner"));
    }
    CGFloat totalReach=reach + baseGap;
    CGFloat depth=(baseGap + MIN(.586*reach*softness,.8*reach))*curveFactor;
    CGFloat tail=depth*(.675/.586)*extendFactor;
    // cornerX 与 cornerY 严格由微珠本体 reach 决定，保持外侧圆头尺寸固定
    CGFloat cornerX=.413*reach, cornerY=.525*reach;
    FMHandleMetrics m={totalReach,length/2,tail,depth,tail,depth,cornerX,cornerY,.575};
    if(capsule) {
        CGFloat cx=FMOrbStyleValue(@"orbCapsuleCorner")*reach/2, cy=MIN(cx*.525/.413,length/2);
        m.topLength=m.bottomLength=-cy;
        m.topDepth=m.bottomDepth=cx;
        m.cornerX=cx;m.cornerY=cy;
    }
    m.reach=MAX(m.reach,4);
    m.half=MAX(m.half,8);
    m.cornerX=Clamp(m.cornerX,0,m.reach*.5);
    m.cornerY=Clamp(m.cornerY,0,m.half);
    CGFloat room=MAX(m.reach-m.cornerX,0);
    if(m.topLength<0) m.topLength=-MIN(-m.topLength,m.half);
    if(m.bottomLength<0) m.bottomLength=-MIN(-m.bottomLength,m.half);
    m.topDepth=Clamp(m.topDepth,0,room);
    m.bottomDepth=Clamp(m.bottomDepth,0,room);
    return m;
}
// A mirrored, gently concave inner shoulder joins the side edge to the drawer.
// The glass and its shadow use exactly the same path.
static UIBezierPath *FMSideNotchPath(CGRect bounds, BOOL dockLeft, BOOL compact, BOOL collapsed) {
    CGFloat w=CGRectGetWidth(bounds),h=CGRectGetHeight(bounds);
    UIBezierPath *path;
    if(collapsed) {
        // The docked handle, in the style the settings choose: against the wall,
        // centered along the bounds.
        FMHandleMetrics handle=FMOrbHandleMetrics(FMOrbHandleIsCapsule());
        CGSize size=FMHandleFrameSize(handle);
        path=FMNotchFamilyPath(FMHandleNotchParams(handle,1,w-size.width,(h-size.height)*.5));
    } else {
        CGFloat r=MIN(FMMenuStyleValue(@"menuExtension")*(compact?26./28:30./28),MIN(w*.48,h*.17));
        path=[UIBezierPath bezierPath];
        CGFloat radius=MIN(FMMenuStyleValue(@"menuCornerRadius")*(compact?1:30./26),MIN(w-r,h*.25));
        CGFloat softness=FMMenuStyleValue(@"menuCurveSoftness");
        // Keep extension and the inward-facing corner radius independent. top is where the
        // wall begins and t0 the body's own top edge: a rounded head drops the one and lifts
        // the other, a swept head is the mirror of the foot. Same curve either way, and the
        // same one FMDrawerNotchParams describes.
        BOOL rounded=FMDrawerRoundedTop();
        CGFloat top=rounded?radius:0,t0=rounded?0:r;
        [path moveToPoint:CGPointMake(w,top)];
        [path addCurveToPoint:CGPointMake(w-r,t0)
                controlPoint1:CGPointMake(w,top+(t0-top)*softness)
                controlPoint2:CGPointMake(w,t0)];
        CGFloat inner=radius;
        [path addLineToPoint:CGPointMake(inner,t0)];
        [path addCurveToPoint:CGPointMake(0,t0+radius)
                controlPoint1:CGPointMake(0,t0)
                controlPoint2:CGPointMake(0,t0+radius*(1-softness)*1.25)];
        [path addLineToPoint:CGPointMake(0,h-r-radius)];
        [path addCurveToPoint:CGPointMake(inner,h-r)
                controlPoint1:CGPointMake(0,h-r-radius*(1-softness)*1.25)
                controlPoint2:CGPointMake(0,h-r)];
        [path addLineToPoint:CGPointMake(w-r,h-r)];
        [path addCurveToPoint:CGPointMake(w,h)
                controlPoint1:CGPointMake(w,h-r)
                controlPoint2:CGPointMake(w,h-r*softness)];
        [path closePath];
    }
    if(dockLeft) {
        CGAffineTransform flip=CGAffineTransformMake(-1,0,0,1,w,0);
        [path applyTransform:flip];
    }
    return path;
}
static void FMApplySideNotch(UIView *glass,CALayer *shadow,BOOL dockLeft,BOOL compact,BOOL collapsed) {
    UIBezierPath *outline=FMSideNotchPath(glass.bounds,dockLeft,compact,collapsed);
    CAShapeLayer *clip=[CAShapeLayer layer];
    clip.frame=glass.bounds;
    clip.path=outline.CGPath;
    // Rounded-rectangle clipping would cut off the reverse shoulders.
    glass.layer.cornerRadius=0;
    glass.layer.borderWidth=0;
    glass.layer.mask=clip;
    shadow.shadowPath=outline.CGPath;
    // Native glass shades a rectangular boundary. Trace only the custom
    // contour so the reverse shoulders retain a quiet glass-edge highlight.
    CAShapeLayer *rim=[CAShapeLayer layer];
    rim.frame=glass.bounds;
    rim.path=outline.CGPath;
    rim.fillColor=UIColor.clearColor.CGColor;
    // The docked handle is a small shape with nothing but its own outline to stand on,
    // and on a pale screen a fainter one than this disappears into the wallpaper.
    rim.strokeColor=[(collapsed && !FMMenuDark()?UIColor.blackColor:UIColor.whiteColor) colorWithAlphaComponent:
        collapsed?(FMMenuDark()?.42:.32):(FMMenuDark()?.32:.58)].CGColor;
    rim.lineWidth=collapsed?.7:.75;
    [glass.layer addSublayer:rim];
    if(!collapsed) {
        // A broad, low-opacity reflection gives the custom silhouette depth
        // without replacing the live system material with an opaque fill.
        CAGradientLayer *reflection=[CAGradientLayer layer];
        reflection.frame=glass.bounds;
        reflection.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.13].CGColor,
                            (id)[UIColor.whiteColor colorWithAlphaComponent:.025].CGColor,
                            (id)[UIColor.blackColor colorWithAlphaComponent:.08].CGColor,
                            (id)[UIColor.whiteColor colorWithAlphaComponent:.07].CGColor];
        reflection.locations=@[@0,@.24,@.72,@1];
        reflection.startPoint=CGPointMake(dockLeft?1:0,0);
        reflection.endPoint=CGPointMake(dockLeft?0:1,1);
        [glass.layer insertSublayer:reflection atIndex:1];
    }
}
// The raised capsule has its own rounded optical fill, without an inset
// stroke. Its broader edge backing remains visible above and below it.
static void FMLayoutOrbCapsule(UIView *glass, BOOL left) {
    CGFloat h=glass.bounds.size.height;
    CGFloat scale=FMOrbScale();
    CGFloat beadReach=FMOrbStyleValue(@"orbHandleReach")*scale;
    CGFloat baseGap=!FMOrbHandleIsCapsule() ? FMOrbStyleValue(@"orbDropletBase")*scale : 0;
    FMHandleMetrics pill=FMOrbHandleMetrics(YES);
    CGFloat body=FMHandleFrameSize(pill).height;
    CGFloat beadX=left ? baseGap : 0;
    CGFloat beadY=(h-body)*.5;
    CGFloat cornerScale=FMOrbStyleValue(@"orbCapsuleCorner");
    CGFloat radius=(beadReach*0.5)*cornerScale;
    for(CALayer *layer in glass.layer.sublayers) {
        if([layer.name isEqualToString:@"fm.orb.capsule"]) {
            layer.frame=CGRectMake(beadX,beadY,beadReach,body);
            layer.cornerRadius=0;
            CAShapeLayer *mask=(CAShapeLayer *)layer.mask;
            if(!mask) {mask=[CAShapeLayer layer];layer.mask=mask;}
            mask.frame=layer.bounds;
            UIBezierPath *fill=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,beadReach,body) cornerRadius:radius];
            mask.path=fill.CGPath;
        } else if([layer.name isEqualToString:@"fm.orb.surface"]) {
            layer.frame=glass.bounds;
        }
    }
}
static void FMAddOrbCapsule(UIView *glass,BOOL left) {
    CAGradientLayer *surface=[CAGradientLayer layer];
    surface.name=@"fm.orb.surface";
    surface.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.08].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.02].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.10].CGColor];
    surface.locations=@[@0,@.48,@1];
    surface.startPoint=CGPointMake(0,0);surface.endPoint=CGPointMake(1,1);
    [glass.layer addSublayer:surface];
    CAGradientLayer *capsule=[CAGradientLayer layer];
    capsule.name=@"fm.orb.capsule";
    capsule.colors=FMMenuDark()?@[(id)[UIColor.whiteColor colorWithAlphaComponent:.24].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.09].CGColor,
                     (id)[UIColor.whiteColor colorWithAlphaComponent:.18].CGColor]:
                   @[(id)[UIColor.blackColor colorWithAlphaComponent:.16].CGColor,
                     (id)[UIColor.blackColor colorWithAlphaComponent:.07].CGColor,
                     (id)[UIColor.blackColor colorWithAlphaComponent:.12].CGColor];
    capsule.locations=@[@0,@.52,@1];
    capsule.startPoint=CGPointMake(left?1:0,0);capsule.endPoint=CGPointMake(left?0:1,1);
    capsule.cornerCurve=kCACornerCurveCircular;
    [glass.layer addSublayer:capsule];
    FMLayoutOrbCapsule(glass,left);
}
// This backdrop extends beyond the handle but never expands its hit target.
// Faded ends and a soft horizontal falloff prevent a second visible frame.
static void FMLayoutOrbBackdrop(UIView *orb,BOOL left) {
    UIView *backdrop=[orb viewWithTag:9204];
    CGFloat w=16*FMOrbScale(),h=orb.bounds.size.height;
    CGFloat reach=FMOrbStyleValue(@"orbGlowLength")*FMOrbScale();
    backdrop.frame=CGRectMake(left?0:orb.bounds.size.width-w*.85,-reach,w*.85,h+reach*2);
    for(CALayer *layer in backdrop.layer.sublayers) {
        if([layer.name isEqualToString:@"fm.edge.light"]) {
            layer.frame=backdrop.bounds;
            ((CAGradientLayer *)layer).startPoint=CGPointMake(left?1:0,.5);
            ((CAGradientLayer *)layer).endPoint=CGPointMake(left?0:1,.5);
        }
    }
    backdrop.layer.mask.frame=backdrop.bounds;
    CGFloat fade=reach/MAX(1,backdrop.bounds.size.height);
    ((CAGradientLayer *)backdrop.layer.mask).locations=@[@0,@(fade),@(1-fade),@1];
}
static void FMAddOrbBackdrop(UIView *orb,BOOL left) {
    UIView *backdrop=[[UIView alloc] initWithFrame:CGRectZero];
    backdrop.tag=9204;backdrop.userInteractionEnabled=NO;
    CAGradientLayer *light=[CAGradientLayer layer];
    light.name=@"fm.edge.light";
    light.colors=@[(id)UIColor.clearColor.CGColor,
                   (id)[UIColor.whiteColor colorWithAlphaComponent:FMOrbStyleValue(@"orbGlowBrightness")].CGColor];
    light.startPoint=CGPointMake(left?1:0,.5);
    light.endPoint=CGPointMake(left?0:1,.5);
    [backdrop.layer addSublayer:light];
    CAGradientLayer *fade=[CAGradientLayer layer];
    fade.colors=@[(id)UIColor.clearColor.CGColor,(id)UIColor.blackColor.CGColor,
                  (id)UIColor.blackColor.CGColor,(id)UIColor.clearColor.CGColor];
    fade.locations=@[@0,@.25,@.75,@1];backdrop.layer.mask=fade;
    [orb insertSubview:backdrop atIndex:0];
    FMLayoutOrbBackdrop(orb,left);
}
// One outline for the bead's clip, rim and shadow, set without animation. The
// caller owns the Bezier wrapper for the whole call, so the borrowed CGPath
// cannot be freed before every layer has retained it.
static void FMApplyOrbOutline(UIButton *button,UIBezierPath *outline) {
    UIView *glass=[button viewWithTag:9202];
    CAShapeLayer *mask=(CAShapeLayer *)glass.layer.mask;
    if(![mask isKindOfClass:CAShapeLayer.class]) return;
    mask.frame=glass.bounds;
    mask.path=outline.CGPath;
    for(CALayer *layer in glass.layer.sublayers)
        if([layer.name isEqualToString:@"fm.orb.rim"] && [layer isKindOfClass:CAShapeLayer.class]) {
            layer.frame=glass.bounds;
            ((CAShapeLayer *)layer).path=outline.CGPath;
            break;
        }
    button.layer.shadowPath=outline.CGPath;
}
// The pulled contour uses the 1.0.13 Bezier head, neck and wall-root controls.
// Only the first 14 scaled points blend from the current resting handle. Two
// zero-length lines keep its path topology compatible with the resting outline.
static UIBezierPath *FMDropletPath(CGRect bounds,BOOL dockLeft,CGFloat pullDist,CGFloat maxPull) {
    CGFloat w=CGRectGetWidth(bounds),h=CGRectGetHeight(bounds);
    CGFloat pull=Clamp(pullDist,0,MAX(maxPull,0));
    if(pull<=.01) return FMSideNotchPath(bounds,dockLeft,YES,YES);
    FMHandleMetrics handle=FMOrbHandleMetrics(FMOrbHandleIsCapsule());
    CGSize size=FMHandleFrameSize(handle);
    FMNotchParams rest=FMHandleNotchParams(handle,1,w-size.width,(h-size.height)*.5);
    CGFloat x1=rest.wall-rest.rx,x2=rest.left+rest.rdx;
    CGFloat top=rest.top+rest.ryt,bottom=rest.bottom-rest.ryb;
    CGFloat t=Clamp(pull/MAX(maxPull,1),0,1),cy=h*.5,baseW=MAX(1,w-pull*.4);
    CGFloat r=MIN(h*.20,(baseW*.5+pull*.025)*Clamp(FloatPref(@"orbDropletSize",1),.65,1.25));
    CGFloat cx=r,k=r*.55228475;
    CGFloat rootTop=h*.5*t;
    CGFloat tipControlX=w-(w-cx)*.4*t;
    CGFloat neck=h*(.22-.07*t);
    CGFloat blend=FMSmooth(pull/MAX(14*FMOrbScale(),1));
    CGPoint (^mix)(CGPoint,CGPoint)=^CGPoint(CGPoint tab,CGPoint drop) {
        return CGPointMake(FMLerp(tab.x,drop.x,blend),FMLerp(tab.y,drop.y,blend));
    };
    UIBezierPath *path=[UIBezierPath bezierPath];
    [path moveToPoint:mix(CGPointMake(rest.wall,rest.top),CGPointMake(w,rootTop))];
    [path addCurveToPoint:mix(CGPointMake(x1,top),CGPointMake(cx,cy-r))
        controlPoint1:mix(CGPointMake(rest.wall,rest.top+rest.ryt*rest.a),CGPointMake(tipControlX,cy-neck*(1-t)))
        controlPoint2:mix(CGPointMake(x1+rest.rx*rest.b,top),CGPointMake(cx+r*.9,cy-r))];
    [path addLineToPoint:mix(CGPointMake(x2,top),CGPointMake(cx,cy-r))];
    [path addCurveToPoint:mix(CGPointMake(rest.left,top+rest.rdy),CGPointMake(0,cy))
        controlPoint1:mix(CGPointMake(x2-rest.kx,top),CGPointMake(cx-k,cy-r))
        controlPoint2:mix(CGPointMake(rest.left,top+rest.rdy-rest.ky),CGPointMake(0,cy-k))];
    [path addLineToPoint:mix(CGPointMake(rest.left,bottom-rest.rdy),CGPointMake(0,cy))];
    [path addCurveToPoint:mix(CGPointMake(x2,bottom),CGPointMake(cx,cy+r))
        controlPoint1:mix(CGPointMake(rest.left,bottom-rest.rdy+rest.ky),CGPointMake(0,cy+k))
        controlPoint2:mix(CGPointMake(x2-rest.kx,bottom),CGPointMake(cx-k,cy+r))];
    [path addLineToPoint:mix(CGPointMake(x1,bottom),CGPointMake(cx,cy+r))];
    [path addCurveToPoint:mix(CGPointMake(rest.wall,rest.bottom),CGPointMake(w,h-rootTop))
        controlPoint1:mix(CGPointMake(x1+rest.rx*rest.b,bottom),CGPointMake(cx+r*.9,cy+r))
        controlPoint2:mix(CGPointMake(rest.wall,rest.bottom-rest.ryb*rest.a),CGPointMake(tipControlX,cy+neck*(1-t)))];
    [path closePath];
    if(dockLeft) [path applyTransform:CGAffineTransformMake(-1,0,0,1,w,0)];
    return path;
}
// FMDrawerMotion:begin
// The drawer grows out of the docked handle as one continuous outline, a move
// between two members of the notch family (see FMNotchParams).
static FMNotchParams FMNotchLerp(FMNotchParams a,FMNotchParams b,CGFloat t) {
    FMNotchParams p={FMLerp(a.left,b.left,t),FMLerp(a.top,b.top,t),FMLerp(a.wall,b.wall,t),FMLerp(a.bottom,b.bottom,t),
        FMLerp(a.rx,b.rx,t),FMLerp(a.ryt,b.ryt,t),FMLerp(a.ryb,b.ryb,t),FMLerp(a.a,b.a,t),FMLerp(a.b,b.b,t),
        FMLerp(a.rdx,b.rdx,t),FMLerp(a.rdy,b.rdy,t),FMLerp(a.kx,b.kx,t),FMLerp(a.ky,b.ky,t)};
    return p;
}
// Width follows the finger one to one. Height starts later (t^1.3) so the first
// thing that appears is a round head. A capsule turns into the droplet within the
// first fifth of the way, as in the wloc dock, which is where the softness
// setting shows; from there both styles move alike. capsule and droplet are the
// two handles around one centre (pass the droplet twice for the droplet style).
static FMNotchParams FMNotchMorphParams(FMNotchParams capsule,FMNotchParams droplet,FMNotchParams drawer,CGFloat t) {
    t=Clamp(t,0,1);
    FMNotchParams bead=FMNotchLerp(droplet,capsule,1-FMSmooth(t/.2));
    CGFloat tw=t,th=pow(t,1.3);
    FMNotchParams p;
    p.left=FMLerp(bead.left,drawer.left,tw);
    p.top=FMLerp(bead.top,drawer.top,th);
    p.bottom=FMLerp(bead.bottom,drawer.bottom,th);
    p.wall=drawer.wall;
    p.rx=FMLerp(bead.rx,drawer.rx,tw);
    p.ryt=FMLerp(bead.ryt,drawer.ryt,th);
    p.ryb=FMLerp(bead.ryb,drawer.ryb,th);
    p.a=FMLerp(bead.a,drawer.a,t);
    p.b=FMLerp(bead.b,drawer.b,t);
    // A corner can neither pass the start of the root flare nor leave the
    // straight side shorter than zero. Its radii grow from the handle's to the
    // drawer's over the first 40% of the way.
    CGFloat reach=(p.wall-p.rx)-p.left;
    CGFloat room=((p.bottom-p.ryb)-(p.top+p.ryt))*.5;
    CGFloat grow=FMSmooth(t/.4);
    p.rdx=MAX(0,MIN(FMLerp(bead.rdx,drawer.rdx,grow),reach));
    p.rdy=MAX(0,MIN(FMLerp(bead.rdy,drawer.rdy,grow),room));
    CGFloat blend=FMSmooth(t/.5);
    p.kx=p.rdx*FMLerp(bead.kx/MAX(bead.rdx,1e-6),drawer.kx/MAX(drawer.rdx,1e-6),blend);
    p.ky=p.rdy*FMLerp(bead.ky/MAX(bead.rdy,1e-6),drawer.ky/MAX(drawer.rdy,1e-6),blend);
    return p;
}
// The silhouette at progress t, in the drawer's own coordinates. drawer comes
// from FMDrawerNotchParams for these same bounds (callers keep it for the whole
// transition so a frame never reads preferences). Progress 1 is the regular
// drawer outline so the last frame matches a normal build exactly.
static UIBezierPath *FMDrawerMorphPath(CGRect bounds,FMNotchParams capsule,FMNotchParams droplet,FMNotchParams drawer,BOOL dockLeft,BOOL compact,CGFloat t) {
    if(t>=1) return FMSideNotchPath(bounds,dockLeft,compact,NO);
    UIBezierPath *path=FMNotchFamilyPath(FMNotchMorphParams(capsule,droplet,drawer,t));
    if(dockLeft) [path applyTransform:CGAffineTransformMake(-1,0,0,1,CGRectGetWidth(bounds),0)];
    return path;
}
// Both handle styles laid out around one centre in the drawer's own coordinates, as a
// capsule turns into the droplet on its way out. unit converts screen points into
// those coordinates, pw and ph are the drawer's size, centre is where the bead sits
// along it. The centre is held where the taller of the two frames (the droplet's)
// still fits inside the drawer; shift is how far it had to move. NO when a handle
// cannot fit in the drawer at all. For the droplet style bead and dropletBead are
// the same.
static BOOL FMPlaceHandles(FMHandleMetrics capsule,FMHandleMetrics droplet,BOOL capsuleStyle,CGFloat unit,CGFloat pw,CGFloat ph,
                           CGFloat centre,FMNotchParams *bead,FMNotchParams *dropletBead,CGFloat *shift) {
    CGFloat capsuleHeight=FMHandleFrameSize(capsule).height*unit,dropletHeight=FMHandleFrameSize(droplet).height*unit;
    CGFloat tallest=MAX(capsuleHeight,dropletHeight);
    if(droplet.reach*unit>=pw || tallest>ph) return NO;
    CGFloat held=Clamp(centre,tallest*.5,ph-tallest*.5);
    *dropletBead=FMHandleNotchParams(droplet,unit,pw-droplet.reach*unit,held-dropletHeight*.5);
    *bead=capsuleStyle?FMHandleNotchParams(capsule,unit,pw-capsule.reach*unit,held-capsuleHeight*.5):*dropletBead;
    *shift=centre-held;
    return YES;
}
// Pull needed to commit opening: about a third of the travel, kept within a
// range a thumb can judge. scale follows the bead size setting.
static CGFloat FMDrawerCommitDistance(CGFloat travel,CGFloat scale) {
    return Clamp(travel*.35,28*scale,72*scale);
}
// What a drag that began on the bead is, from how far the finger has gone inward
// (toward the screen) and along the edge since it began: neither until it has gone a few
// points one way, so a vertical slide that merely drifts inward never starts building the
// drawer, and a pull that wobbles sideways never moves the bead.
enum { FMBeadPanUnclear,FMBeadPanPull,FMBeadPanMove };
static int FMBeadPanIntent(CGFloat inward,CGFloat vertical) {
    if(vertical>=8 && vertical>inward*1.2) return FMBeadPanMove;
    if(inward>=6 && inward>vertical) return FMBeadPanPull;
    return FMBeadPanUnclear;
}
// How far the bead must be pulled to count as opening when no drawer follows the
// finger (Reduce Motion). scale follows the bead size setting.
static CGFloat FMQuietPullDistance(CGFloat scale) {
    return 40*scale;
}
// Release after pulling the bead: far enough, flicked inward without drifting
// sideways, or barely moved at all (a tap that slipped into a pan).
static BOOL FMDrawerShouldOpenAfterPull(CGFloat pull,CGFloat commit,CGFloat inwardVelocity,CGFloat vertical,CGFloat total) {
    return pull>=commit || (inwardVelocity>180 && vertical<60) || total<6;
}
// Release after dragging the open drawer toward its edge. A fast flick
// decides alone; otherwise the progress it would reach in 0.12 s must fall
// below 0.62. progress is 1 when fully open, travel in screen points.
static BOOL FMDrawerShouldCloseAfterDrag(CGFloat progress,CGFloat outwardVelocity,CGFloat travel) {
    if(outwardVelocity>450) return YES;
    if(outwardVelocity<-450) return NO;
    return progress-outwardVelocity*.12/MAX(travel,1)<.62;
}
// Spring advanced by exactly dt seconds. It is the closed form, so the result
// does not depend on the frame rate. omega is the natural frequency in rad/s
// (2*pi/response); zeta is the damping ratio: 1 never overshoots, below 1 it
// overshoots by exp(-pi*zeta/sqrt(1-zeta^2)) (about 5.4% at .68) and rings down.
static void FMSpringStep(CGFloat *x,CGFloat *v,CGFloat target,CGFloat omega,CGFloat zeta,CGFloat dt) {
    CGFloat u=*x-target;
    if(zeta>=.999) {
        CGFloat c=*v+omega*u,decay=exp(-omega*dt);
        *x=target+(u+c*dt)*decay;
        *v=(*v-omega*c*dt)*decay;
        return;
    }
    CGFloat damping=zeta*omega,ringing=omega*sqrt(1-zeta*zeta);
    CGFloat decay=exp(-damping*dt),cosine=cos(ringing*dt),sine=sin(ringing*dt);
    CGFloat b=(*v+damping*u)/ringing;
    *x=target+decay*(u*cosine+b*sine);
    *v=decay*((*v)*cosine-(u*omega*omega+damping*(*v))/ringing*sine);
}
// Elastic resistance past a limit: it starts at slope one, so the finger and the
// drawer move together at first, and it never exceeds limit.
static CGFloat FMRubberBand(CGFloat over,CGFloat limit) {
    over=MAX(0,over);
    limit=MAX(limit,1e-6);
    return limit*(1-1/(1+over/limit));
}
// Progress as a finger drags it: beyond fully open the drawer stretches against
// rising resistance, up to about 6%, and springs back when released.
static CGFloat FMRubberProgress(CGFloat progress) {
    return progress<=1?progress:1+FMRubberBand(progress-1,.06);
}
// Pop-in of the drawer contents, after the wloc dock: the index-th of count
// elements (0 is the lowest one) starts this many seconds after the shell is
// wide enough. Neighbours are .05 s apart, squeezed so a long list still
// finishes its stagger within a third of a second.
static CGFloat FMPopDelay(NSUInteger index,NSUInteger count) {
    CGFloat step=MIN(.05,.3/MAX(1.,(CGFloat)count-1));
    return .02+(CGFloat)index*step;
}
// The pop-in setting: 0 one element after another (the dock's), 1 all together, 2 off.
static int FMPopMode(void) {
    CGFloat value=FloatPref(@"popAnimation",0);
    return !(value>=.5)?0:(value<1.5?1:2);
}
// Seconds before the index-th of count elements starts popping in under that
// setting, or a negative number when nothing should animate.
static CGFloat FMPopStart(int mode,NSUInteger index,NSUInteger count) {
    if(mode==2) return -1;
    return mode==1?FMPopDelay(0,1):FMPopDelay(index,count);
}
// A SwiftUI-style spring (response in seconds, damping fraction) as the
// mass-one stiffness and damping coefficient CASpringAnimation takes.
static CGFloat FMSpringStiffness(CGFloat response) {
    CGFloat omega=2*M_PI/MAX(response,1e-3);
    return omega*omega;
}
static CGFloat FMSpringDamping(CGFloat response,CGFloat fraction) {
    return 2*fraction*sqrt(FMSpringStiffness(response));
}
// Long-press scrub, after the wloc dock. The row under the finger, given every
// row's top and bottom in order; between rows the current one stays.
static NSInteger FMScrubIndexAtY(CGFloat y,const CGFloat *tops,const CGFloat *bottoms,NSUInteger count,NSInteger current) {
    NSUInteger low=0,high=count;
    while(low<high) {
        NSUInteger mid=low+(high-low)/2;
        if(bottoms[mid]<=y) low=mid+1;
        else high=mid;
    }
    if(low<count && y>=tops[low]) return (NSInteger)low;
    return current;
}
// The lens follows the finger but stays between the first and last row centers.
static CGFloat FMScrubLensCenter(CGFloat y,CGFloat first,CGFloat last) {
    return Clamp(y,first,MAX(first,last));
}
// Dragging this far past either side of the drawer turns letting go into a cancel.
static BOOL FMScrubIsOutside(CGFloat x,CGFloat width) {
    return x<-44 || x>width+44;
}
// Sliding toward the top or bottom edge of a long list scrolls it that way, so every app
// can be reached without letting go: nothing until the finger is within 44 pt of the edge,
// then faster the nearer it gets, 560 pt/s at the edge itself and up to one and a half
// times that beyond it. Negative scrolls toward the top. It only counts when the finger
// has gone 12 pt toward that edge from where it first pressed (startY), so resting on a
// row that happens to sit near an edge never scrolls the list.
static CGFloat FMScrubScrollSpeed(CGFloat y,CGFloat top,CGFloat bottom,CGFloat startY) {
    const CGFloat zone=44,fastest=560,push=12;
    CGFloat above=startY-y>=push?Clamp((zone-(y-top))/zone,0,1.5):0;
    CGFloat below=y-startY>=push?Clamp((zone-(bottom-y))/zone,0,1.5):0;
    return fastest*(below-above);
}
// FMDrawerMotion:end
// The drawer and settings preview apply the same outline in a disabled-actions transaction.
static void FMSetDrawerOutline(UIView *glass,CALayer *shadow,UIBezierPath *outline) {
    CAShapeLayer *clip=(CAShapeLayer *)glass.layer.mask;
    if([clip isKindOfClass:CAShapeLayer.class]) clip.path=outline.CGPath;
    for(CALayer *layer in glass.layer.sublayers)
        if([layer isKindOfClass:CAShapeLayer.class] && [layer.name isEqualToString:@"fm.panel.rim"])
            ((CAShapeLayer *)layer).path=outline.CGPath;
    shadow.shadowPath=outline.CGPath;
}

@interface FMAppRowsStack : UIStackView
@property(nonatomic,readonly) NSUInteger layoutGeneration;
@end
@implementation FMAppRowsStack
- (void)layoutSubviews {
    [super layoutSubviews];
    _layoutGeneration++;
}
@end

static BOOL FMClearGlassEnabled(void) {
    if(@available(iOS 26.0,*)) return BoolPref(@"clearGlass",NO);
    return NO;
}
static CGFloat FMGlassTintStrength(void) {
    if(BoolPref(@"easterEggIOSTheme", NO)) return .16;
    return Clamp(.16+FloatPref(@"glassTint",0),0,.40);
}
// Clear keeps the full system glass visible. The accent supplies the selected
// theme's identity without placing an opaque sheet below the material.
static CGFloat FMClearGlassTintStrength(void) {
    if(BoolPref(@"easterEggIOSTheme", NO)) return .18;
    return Clamp(.18+FloatPref(@"glassTint",0)*.65,.18,.29);
}
static CGFloat FMReadableRowAlpha(void) {
    if(UIAccessibilityIsReduceTransparencyEnabled()) return .94;
    if(UIAccessibilityDarkerSystemColorsEnabled()) return FMClearGlassEnabled()?.72:.90;
    return FMClearGlassEnabled()?(FMMenuDark()?.55:.52):.84;
}
// The line down the middle of the handle, at rest. Its colour is the view's own fill, so
// the red it turns while an update waits works the same on both styles.
// The glow line colour: defaults to clean bright blue (#3899FF), or user custom color from orbGlowColor.
static UIColor *FMOrbLineColor(void) {
    NSString *hex=StringPref(@"orbGlowColor",@"#3899FF");
    return FMFromHex(hex, 0x3899FF);
}
// Applies the one colour the line is allowed to have. With the glow setting on, the bar is
// solid and a soft halo bleeds out of it; with it off, the bar keeps its colour and the halo
// goes away entirely. Nothing here depends on light or dark mode: the line is blue at rest and
// red while an update waits, in both.
static void FMApplyOrbLineTint(UIView *line,UIColor *color) {
    BOOL glow=BoolPref(@"glowLine",YES);
    line.backgroundColor=color;
    line.layer.shadowColor=color.CGColor;
    line.layer.shadowOffset=CGSizeZero;
    line.layer.shadowOpacity=glow?.55:0;
    line.layer.shadowRadius=glow?MAX(4,CGRectGetWidth(line.bounds)*.9):0;
    for(CALayer *layer in line.layer.sublayers) {
        if([layer.name isEqualToString:@"fm.orb.line.spread"]) {
            layer.backgroundColor=color.CGColor;
            layer.shadowColor=color.CGColor;
            layer.shadowOffset=CGSizeZero;
            layer.shadowOpacity=glow?.55:0;
            layer.shadowRadius=glow?MAX(8,CGRectGetWidth(line.bounds)*2.6):0;
        } else if([layer.name isEqualToString:@"fm.orb.line.lit"] && [layer isKindOfClass:CAGradientLayer.class]) {
            CAGradientLayer *lit=(CAGradientLayer *)layer;
            lit.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.85].CGColor,
                         (id)[color colorWithAlphaComponent:.55].CGColor,
                         (id)[color colorWithAlphaComponent:.90].CGColor];
        }
    }
}
static void FMApplyOrbLineRest(UIView *line) {
    FMApplyOrbLineTint(line,FMOrbLineColor());
}
static void FMApplyOrbLineAnimation(UIView *line, BOOL redBreathing, BOOL blueBreathing) {
    if(!line) return;
    [line.layer removeAnimationForKey:@"fm.update.red-breath"];
    if(redBreathing) {
        FMApplyOrbLineTint(line,[UIColor colorWithRed:1 green:.17 blue:.23 alpha:1]);
    } else if(blueBreathing) {
        FMApplyOrbLineTint(line,FMOrbLineColor());
    } else {
        FMApplyOrbLineRest(line);
    }
    line.alpha = 1;
    if((redBreathing || blueBreathing) && !UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue=@.38;
        pulse.toValue=@1;
        pulse.duration=1.15;
        pulse.autoreverses=YES;
        pulse.repeatCount=HUGE_VALF;
        pulse.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [line.layer addAnimation:pulse forKey:@"fm.update.red-breath"];
    }
}
// Separator color that adapts smoothly between light and dark modes with clear contrast.
static UIColor *FMSeparatorColor(void) {
    BOOL dark=FMMenuDark();
    return dark ? [UIColor.whiteColor colorWithAlphaComponent:.20] :
                  [UIColor.blackColor colorWithAlphaComponent:.18];
}
// Separator with centered highlight and tapering soft ends in both light and dark modes.
static UIView *FMMakeGlowSeparator(CGRect frame) {
    UIView *sep=[[UIView alloc] initWithFrame:frame];
    sep.userInteractionEnabled=NO;
    sep.backgroundColor=UIColor.clearColor;
    CAGradientLayer *grad=[CAGradientLayer layer];
    grad.frame=sep.bounds;
    grad.startPoint=CGPointMake(0,0.5);
    grad.endPoint=CGPointMake(1,0.5);
    BOOL dark=FMMenuDark();
    UIColor *centerGlow=dark ? [UIColor colorWithWhite:1.0 alpha:0.95] : [UIColor colorWithWhite:1.0 alpha:0.92];
    UIColor *midTone=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:dark?0.42:0.32];
    UIColor *edge=[UIColor colorWithWhite:dark?1.0:0.0 alpha:0.0];
    grad.colors=@[(id)edge.CGColor, (id)midTone.CGColor, (id)centerGlow.CGColor, (id)midTone.CGColor, (id)edge.CGColor];
    grad.locations=@[@0.0, @0.22, @0.5, @0.78, @1.0];
    [sep.layer addSublayer:grad];
    return sep;
}
// The author's line is a thin hairline. The other is the one from the reference render: a
// bar about a fifth of the handle wide and a third of its body tall, lit from the top and
// carrying a halo. bounds is the handle's frame, flares and all; the bar is measured
// against the straight body so a droplet's neck does not stretch it.
static UIView *FMOrbLine(CGRect bounds, BOOL docksLeft) {
    BOOL glow=BoolPref(@"glowLine",YES);
    CGFloat scale=FMOrbScale(),height=CGRectGetHeight(bounds);
    FMHandleMetrics handle=FMOrbHandleMetrics(FMOrbHandleIsCapsule());
    CGFloat body=2*handle.half;
    CGFloat beadReach=FMOrbStyleValue(@"orbHandleReach")*scale;
    CGFloat baseGap=!FMOrbHandleIsCapsule() ? FMOrbStyleValue(@"orbDropletBase")*scale : 0;
    CGFloat w=glow?MAX(3.8*scale,beadReach*.23):3*scale;
    CGFloat h=glow?MIN(body*.33,height*.44):MIN(18*scale,height*.30);
    UIView *line=[[UIView alloc] initWithFrame:CGRectMake(0,0,w,h)];
    CGFloat centerX=docksLeft ? (baseGap + beadReach*.5) : (beadReach*.5);
    line.center=CGPointMake(centerX,height*.5);
    line.layer.cornerRadius=w*.5;
    line.layer.cornerCurve=kCACornerCurveCircular;
    line.layer.borderWidth=glow?.5:.4;
    line.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:glow?.55:.4].CGColor;
    line.userInteractionEnabled=NO;
    line.accessibilityIdentifier=@"fm.orb.update-indicator";
    if(glow) {
        // Soft halo: a wide, heavily blurred copy of the bar sitting behind it, plus a
        // smaller one hugging the edge. Both are ordinary CALayer shadows on sublayers, so
        // the glow survives the parent mask that clips the handle's own shadow.
        CALayer *spread=[CALayer layer];
        spread.name=@"fm.orb.line.spread";
        spread.frame=line.bounds;
        spread.cornerRadius=w*.5;
        spread.cornerCurve=kCACornerCurveCircular;
        spread.backgroundColor=UIColor.clearColor.CGColor;
        [line.layer insertSublayer:spread atIndex:0];
        // Top-lit gradient inside the bar for depth.
        CAGradientLayer *lit=[CAGradientLayer layer];
        lit.name=@"fm.orb.line.lit";
        lit.frame=line.bounds;
        lit.cornerRadius=w*.5;
        lit.cornerCurve=kCACornerCurveCircular;
        lit.masksToBounds=YES;
        UIColor *accent=FMOrbLineColor();
        lit.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.85].CGColor,
                     (id)[accent colorWithAlphaComponent:.55].CGColor,
                     (id)[accent colorWithAlphaComponent:.90].CGColor];
        lit.locations=@[@0,@.45,@1];
        [line.layer addSublayer:lit];
    }
    FMApplyOrbLineRest(line);
    return line;
}
static void FMSwizzle(Class cls, SEL orig, SEL swiz) {
    Method origMethod = class_getInstanceMethod(cls, orig);
    Method swizMethod = class_getInstanceMethod(cls, swiz);
    if(!origMethod || !swizMethod) return;
    if(class_addMethod(cls, orig, method_getImplementation(swizMethod), method_getTypeEncoding(swizMethod))) {
        class_replaceMethod(cls, swiz, method_getImplementation(origMethod), method_getTypeEncoding(origMethod));
    } else {
        method_exchangeImplementations(origMethod, swizMethod);
    }
}

static BOOL FMShouldEnforceScreenAwake(void) {
    if(!FMKeepScreenAwakeCached()) return NO;
    if(UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    if(@available(iOS 13.0, *)) {
        for(UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if([s isKindOfClass:UIWindowScene.class] &&
               s.activationState == UISceneActivationStateForegroundActive) {
                return YES;
            }
        }
        return NO;
    }
    return YES;
}

@interface UIApplication (FMScreenAwakeGuard)
- (void)fm_setIdleTimerDisabled:(BOOL)disabled;
@end

@implementation UIApplication (FMScreenAwakeGuard)
- (void)fm_setIdleTimerDisabled:(BOOL)disabled {
    if(FMShouldEnforceScreenAwake()) {
        [self fm_setIdleTimerDisabled:YES];
        return;
    }
    [self fm_setIdleTimerDisabled:disabled];
}
@end

static void FMEnsureWindowOrientationLayout(void);

static UIInterfaceOrientationMask FMCurrentSupportedOrientations(UIViewController *vc) {
    if(!FMUnlockOrientationCached()) {
        return UIInterfaceOrientationMaskPortrait;
    }
    if(FMLockBanRightLandscapeCached()) {
        // 默认锁定禁止右横屏（仅左横屏与竖屏）
        return (UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscapeRight);
    }
    // 关闭锁定禁止右横屏后，支持左横屏、右横屏与竖屏
    return (UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskLandscapeRight | UIInterfaceOrientationMaskLandscapeLeft);
}

@interface UIViewController (FMOrientationUnlock)
- (UIInterfaceOrientationMask)fm_supportedInterfaceOrientations;
- (UIInterfaceOrientationMask)fm___supportedInterfaceOrientations;
- (UIInterfaceOrientationMask)fm__supportedInterfaceOrientations;
- (UIInterfaceOrientation)fm_preferredInterfaceOrientationForPresentation;
- (BOOL)fm_shouldAutorotate;
- (BOOL)fm_shouldAutorotateToInterfaceOrientation:(NSInteger)orientation;
- (void)fm_viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator;
@end

@implementation UIViewController (FMOrientationUnlock)
- (UIInterfaceOrientationMask)fm_supportedInterfaceOrientations {
    return FMCurrentSupportedOrientations(self);
}
- (UIInterfaceOrientationMask)fm___supportedInterfaceOrientations {
    return FMCurrentSupportedOrientations(self);
}
- (UIInterfaceOrientationMask)fm__supportedInterfaceOrientations {
    return FMCurrentSupportedOrientations(self);
}
- (UIInterfaceOrientation)fm_preferredInterfaceOrientationForPresentation {
    if(FMUnlockOrientationCached()) {
        UIDeviceOrientation dev = UIDevice.currentDevice.orientation;
        if(dev == UIDeviceOrientationLandscapeLeft) {
            return UIInterfaceOrientationLandscapeRight;
        }
        if(!FMLockBanRightLandscapeCached() && dev == UIDeviceOrientationLandscapeRight) {
            return UIInterfaceOrientationLandscapeLeft;
        }
        return UIInterfaceOrientationPortrait;
    }
    return [self fm_preferredInterfaceOrientationForPresentation];
}
- (BOOL)fm_shouldAutorotate {
    if(FMUnlockOrientationCached()) {
        return YES;
    }
    return [self fm_shouldAutorotate];
}
- (BOOL)fm_shouldAutorotateToInterfaceOrientation:(NSInteger)orientation {
    if(FMUnlockOrientationCached()) {
        if(orientation == UIInterfaceOrientationPortrait || orientation == UIInterfaceOrientationLandscapeRight) {
            return YES;
        }
        if(!FMLockBanRightLandscapeCached() && orientation == UIInterfaceOrientationLandscapeLeft) {
            return YES;
        }
        return NO;
    }
    return [self fm_shouldAutorotateToInterfaceOrientation:orientation];
}
- (void)fm_viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [self fm_viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    if(FMUnlockOrientationCached()) {
        if(coordinator) {
            [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> _Nonnull context) {
                FMEnsureWindowOrientationLayout();
            } completion:^(id<UIViewControllerTransitionCoordinatorContext> _Nonnull context) {
                FMEnsureWindowOrientationLayout();
            }];
        } else {
            FMEnsureWindowOrientationLayout();
        }
    }
}
@end

static UIInterfaceOrientationMask FMHooked_appDelegate_supportedInterfaceOrientations(id self, SEL _cmd, UIApplication *application, UIWindow *window) {
    if(FMUnlockOrientationCached()) {
        return FMCurrentSupportedOrientations(nil);
    }
    SEL origSel = NSSelectorFromString(@"fm_orig_supportedInterfaceOrientationsForWindow:");
    if([self respondsToSelector:origSel]) {
        return ((UIInterfaceOrientationMask(*)(id, SEL, id, id))objc_msgSend)(self, origSel, application, window);
    }
    return UIInterfaceOrientationMaskPortrait;
}

static void FMHookAppDelegate(id<UIApplicationDelegate> delegate) {
    if(!delegate) return;
    Class cls = [delegate class];
    SEL sel = @selector(application:supportedInterfaceOrientationsForWindow:);
    SEL origSel = NSSelectorFromString(@"fm_orig_supportedInterfaceOrientationsForWindow:");
    if([cls instancesRespondToSelector:origSel]) return;
    Method origMethod = class_getInstanceMethod(cls, sel);
    if(origMethod) {
        IMP replacement=(IMP)FMHooked_appDelegate_supportedInterfaceOrientations;
        const char *types=method_getTypeEncoding(origMethod);
        if(method_getImplementation(origMethod)==replacement ||
           !class_addMethod(cls, origSel, method_getImplementation(origMethod), types)) return;
        if(!class_addMethod(cls, sel, replacement, types))
            class_replaceMethod(cls, sel, replacement, types);
    } else {
        class_addMethod(cls, sel, (IMP)FMHooked_appDelegate_supportedInterfaceOrientations, "Q@:@@");
    }
}

@interface UIApplication (FMOrientationUnlock)
- (void)fm_setDelegate:(id<UIApplicationDelegate>)delegate;
- (UIInterfaceOrientationMask)fm_supportedInterfaceOrientationsForWindow:(UIWindow *)window;
@end

@implementation UIApplication (FMOrientationUnlock)
- (void)fm_setDelegate:(id<UIApplicationDelegate>)delegate {
    if(delegate) FMHookAppDelegate(delegate);
    [self fm_setDelegate:delegate];
}
- (UIInterfaceOrientationMask)fm_supportedInterfaceOrientationsForWindow:(UIWindow *)window {
    if(FMUnlockOrientationCached()) {
        return FMCurrentSupportedOrientations(nil);
    }
    return [self fm_supportedInterfaceOrientationsForWindow:window];
}
@end

static void FMEnsureWindowOrientationLayout(void) {
    if(!FMUnlockOrientationCached()) return;
    static BOOL isEnsuring = NO;
    if(isEnsuring) return;
    isEnsuring = YES;
    
    @try {
        UIScreen *screen = UIScreen.mainScreen;
        if(!screen) { isEnsuring = NO; return; }
        CGSize screenSize = screen.bounds.size;
        CGFloat portraitW = MIN(screenSize.width, screenSize.height);
        CGFloat portraitH = MAX(screenSize.width, screenSize.height);
        
        BOOL isLandscape = NO;
        BOOL allowRightLandscape = !FMLockBanRightLandscapeCached();
        if(@available(iOS 13.0, *)) {
            for(UIScene *s in UIApplication.sharedApplication.connectedScenes) {
                if([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) {
                    UIInterfaceOrientation orient = ((UIWindowScene *)s).interfaceOrientation;
                    if(orient == UIInterfaceOrientationLandscapeRight || (allowRightLandscape && orient == UIInterfaceOrientationLandscapeLeft)) {
                        isLandscape = YES;
                        break;
                    }
                }
            }
        }
        if(!isLandscape) {
            UIDeviceOrientation dev = UIDevice.currentDevice.orientation;
            if(dev == UIDeviceOrientationLandscapeLeft || (allowRightLandscape && dev == UIDeviceOrientationLandscapeRight)) {
                isLandscape = YES;
            }
        }
        
        // 关键防护：竖屏状态下（包括应用启动）绝对不干涉 Window 布局，直接返回，杜绝死循环
        if(!isLandscape) {
            isEnsuring = NO;
            return;
        }
        
        CGRect targetBounds = CGRectMake(0, 0, portraitH, portraitW);
        CGFloat targetW = targetBounds.size.width;
        CGFloat targetH = targetBounds.size.height;
        
        NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
        if(@available(iOS 13.0, *)) {
            for(UIScene *s in UIApplication.sharedApplication.connectedScenes) {
                if([s isKindOfClass:UIWindowScene.class]) {
                    [windows addObjectsFromArray:((UIWindowScene *)s).windows];
                }
            }
        }
        if(windows.count == 0) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
#pragma clang diagnostic pop
        }
        
        for(UIWindow *w in windows) {
            if(w.windowLevel >= UIWindowLevelAlert) continue;
            if([w isKindOfClass:NSClassFromString(@"LCOrbitOverlayWindow")]) continue;
            if(fabs(w.bounds.size.width - targetW) > 1.0 || fabs(w.bounds.size.height - targetH) > 1.0) {
                w.frame = targetBounds;
                w.bounds = targetBounds;
                UIViewController *root = w.rootViewController;
                if(root && root.isViewLoaded) {
                    if([root isKindOfClass:NSClassFromString(@"LCOrbitOverlayController")]) continue;
                    if([root isKindOfClass:NSClassFromString(@"FMSettingsRootController")]) continue;
                    root.view.frame = targetBounds;
                    root.view.bounds = targetBounds;
                    [root.view setNeedsLayout];
                }
            }
        }
    } @catch(NSException *e) {
    }
    
    isEnsuring = NO;
}

@interface UIWindow (FMOrientationLayout)
- (void)fm_layoutSubviews;
@end

@implementation UIWindow (FMOrientationLayout)
static char FMLastWindowLayoutStateKey;
- (void)fm_layoutSubviews {
    [self fm_layoutSubviews];
    if(!FMUnlockOrientationCached() || self.windowLevel >= UIWindowLevelAlert) return;
    if([self isKindOfClass:NSClassFromString(@"LCOrbitOverlayWindow")]) return;
    
    UIInterfaceOrientation orient = UIInterfaceOrientationUnknown;
    BOOL isLandscape = NO;
    BOOL allowRightLandscape = !FMLockBanRightLandscapeCached();
    if(@available(iOS 13.0, *)) {
        UIWindowScene *scene = self.windowScene;
        if(scene) {
            orient = scene.interfaceOrientation;
            if(orient == UIInterfaceOrientationLandscapeRight || (allowRightLandscape && orient == UIInterfaceOrientationLandscapeLeft)) {
                isLandscape = YES;
            }
        }
    }
    if(!isLandscape) {
        UIDeviceOrientation dev = UIDevice.currentDevice.orientation;
        if(dev == UIDeviceOrientationLandscapeLeft || (allowRightLandscape && dev == UIDeviceOrientationLandscapeRight)) {
            isLandscape = YES;
            orient = (dev == UIDeviceOrientationLandscapeLeft) ? UIInterfaceOrientationLandscapeRight : UIInterfaceOrientationLandscapeLeft;
        }
    }
    if(!isLandscape) return; // 竖屏下完全不触发重排

    CGSize sz = self.bounds.size;
    typedef struct { CGFloat w, h; NSInteger o; } FMLayoutState;
    NSValue *prevVal = objc_getAssociatedObject(self, &FMLastWindowLayoutStateKey);
    FMLayoutState prev = {0, 0, -1};
    if(prevVal) [prevVal getValue:&prev];
    if(fabs(prev.w - sz.width) <= 0.5 && fabs(prev.h - sz.height) <= 0.5 && prev.o == (NSInteger)orient) {
        return;
    }
    FMLayoutState cur = {sz.width, sz.height, (NSInteger)orient};
    objc_setAssociatedObject(self, &FMLastWindowLayoutStateKey, [NSValue valueWithBytes:&cur objCType:@encode(FMLayoutState)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    FMEnsureWindowOrientationLayout();
}
@end

static void FMInstallOrientationHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [[UIDevice currentDevice] beginGeneratingDeviceOrientationNotifications];
        
        FMSwizzle(UIViewController.class, @selector(supportedInterfaceOrientations), @selector(fm_supportedInterfaceOrientations));
        SEL dunder = NSSelectorFromString(@"__supportedInterfaceOrientations");
        if(class_getInstanceMethod(UIViewController.class, dunder)) {
            FMSwizzle(UIViewController.class, dunder, @selector(fm___supportedInterfaceOrientations));
        }
        SEL single = NSSelectorFromString(@"_supportedInterfaceOrientations");
        if(class_getInstanceMethod(UIViewController.class, single)) {
            FMSwizzle(UIViewController.class, single, @selector(fm__supportedInterfaceOrientations));
        }
        FMSwizzle(UIViewController.class, @selector(preferredInterfaceOrientationForPresentation), @selector(fm_preferredInterfaceOrientationForPresentation));
        FMSwizzle(UIViewController.class, @selector(shouldAutorotate), @selector(fm_shouldAutorotate));
        SEL shouldTo = NSSelectorFromString(@"shouldAutorotateToInterfaceOrientation:");
        if(class_getInstanceMethod(UIViewController.class, shouldTo)) {
            FMSwizzle(UIViewController.class, shouldTo, @selector(fm_shouldAutorotateToInterfaceOrientation:));
        }
        FMSwizzle(UIViewController.class, @selector(viewWillTransitionToSize:withTransitionCoordinator:), @selector(fm_viewWillTransitionToSize:withTransitionCoordinator:));
        
        FMSwizzle(UIWindow.class, @selector(layoutSubviews), @selector(fm_layoutSubviews));
        
        FMSwizzle(UIApplication.class, @selector(setDelegate:), @selector(fm_setDelegate:));
        FMSwizzle(UIApplication.class, @selector(supportedInterfaceOrientationsForWindow:), @selector(fm_supportedInterfaceOrientationsForWindow:));
        FMSwizzle(UIApplication.class, @selector(setIdleTimerDisabled:), @selector(fm_setIdleTimerDisabled:));
        if(UIApplication.sharedApplication.delegate) {
            FMHookAppDelegate(UIApplication.sharedApplication.delegate);
        }
        
        [NSNotificationCenter.defaultCenter addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            FMEnsureWindowOrientationLayout();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                FMEnsureWindowOrientationLayout();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            FMEnsureWindowOrientationLayout();
        }];
    });
}

static void FMApplyNavigationTheme(UINavigationController *nav) {
    if(!nav) return;
    UINavigationBarAppearance *appearance=[UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    BOOL iosTheme = BoolPref(@"easterEggIOSTheme", NO);
    UIColor *navBg = iosTheme ? FMThemeColor(FMColorBackground) : [FMThemeColor(FMColorSurface) colorWithAlphaComponent:.96];
    appearance.backgroundColor=navBg;
    if(iosTheme) {
        appearance.shadowColor=[UIColor clearColor];
    }
    appearance.titleTextAttributes=@{
        NSForegroundColorAttributeName:FMThemeColor(FMColorText),
        NSFontAttributeName:[UIFont systemFontOfSize:17 weight:UIFontWeightBold]
    };
    appearance.largeTitleTextAttributes=@{
        NSForegroundColorAttributeName:FMThemeColor(FMColorText),
        NSFontAttributeName:[UIFont systemFontOfSize:34 weight:UIFontWeightBold]
    };
    nav.navigationBar.standardAppearance=appearance;
    nav.navigationBar.scrollEdgeAppearance=appearance;
    nav.navigationBar.compactAppearance=appearance;
    nav.navigationBar.tintColor=FMAccent();
}
static UIView *FMGlassContent(UIView *surface) {
    for(UIView *child in surface.subviews)
        if([child isKindOfClass:UIVisualEffectView.class])
            return ((UIVisualEffectView *)child).contentView;
    return surface;
}
// LiveContainer exports the full-size icon (often 1024x1024) into LCAppIconLight.png.
// A drawer row is at most ~50pt, so decoding the original costs megabytes of backing
// store per app and blows up the moment a device has more apps than the cache holds.
static size_t FMImageCost(UIImage *image) {
    if(![image isKindOfClass:UIImage.class]) return 0;
    CGImageRef cg=image.CGImage;
    if(!cg) return (size_t)MAX(1,image.size.width*image.size.height*4);
    return (size_t)CGImageGetBytesPerRow(cg)*(size_t)CGImageGetHeight(cg);
}
static UIImage *FMResampleIcon(UIImage *image, CGFloat pixels) {
    if(!image || pixels<=0) return image;
    CGImageRef cg=image.CGImage;
    if(!cg) return image;
    CGFloat widest=MAX((CGFloat)CGImageGetWidth(cg),(CGFloat)CGImageGetHeight(cg));
    if(widest<=pixels*1.05) return image;
    CGFloat ratio=pixels/widest;
    CGSize target=CGSizeMake(MAX(1,floor(CGImageGetWidth(cg)*ratio)),
                             MAX(1,floor(CGImageGetHeight(cg)*ratio)));
    UIGraphicsImageRendererFormat *format=UIGraphicsImageRendererFormat.defaultFormat;
    format.scale=1; format.opaque=NO;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        [image drawInRect:CGRectMake(0,0,target.width,target.height)];
    }];
}
// pixels is the on-screen edge already multiplied by the screen scale.
static UIImage *FMGuestIconSized(NSDictionary *app, CGFloat pixels) {
    NSString *folder=app[@"folder"];
    if(![folder isKindOfClass:NSString.class] || !folder.length) return nil;
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        cache=[NSCache new];
        cache.countLimit=400;
        cache.totalCostLimit=32*1024*1024;
    });
    // Bucket to 4px steps so the handful of real row sizes share one entry.
    NSInteger edge=(NSInteger)MIN(1024.0,MAX(24.0,round(pixels/4.0)*4.0));
    NSString *cacheKey=[NSString stringWithFormat:@"%@#%ld",folder,(long)edge];
    id saved=[cache objectForKey:cacheKey];
    if(saved) return saved==NSNull.null?nil:saved;
    NSDictionary *info=[NSDictionary dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"Info.plist"]];
    if(![info isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *icons=info[@"CFBundleIcons"];
    if(![icons isKindOfClass:NSDictionary.class]) icons=info[@"CFBundleIcons~ipad"];
    NSDictionary *primary=[icons isKindOfClass:NSDictionary.class]?icons[@"CFBundlePrimaryIcon"]:nil;
    NSMutableArray<NSString*> *names=[NSMutableArray array];
    if([primary[@"CFBundleIconName"] isKindOfClass:NSString.class])
        [names addObject:primary[@"CFBundleIconName"]];
    NSArray *files=primary[@"CFBundleIconFiles"];
    if([files isKindOfClass:NSArray.class]) {
        for(id name in [files reverseObjectEnumerator])
            if([name isKindOfClass:NSString.class]) [names addObject:name];
    }
    for(id name in @[info[@"CFBundleIconFile"]?:@"", @"AppIcon60x60",@"AppIcon",@"Icon"])
        if([name isKindOfClass:NSString.class] && [name length]) [names addObject:name];
    // LC already exports the real rendered icon to these cache files.
    // This is the exact same source LCAppInfo.iconIsDarkIcon: displays in LC.
    UIImage *result=[UIImage imageWithContentsOfFile:
        [folder stringByAppendingPathComponent:@"LCAppIconLight.png"]];
    if(!result) result=[UIImage imageWithContentsOfFile:
        [folder stringByAppendingPathComponent:@"LCAppIconDark.png"]];
    NSBundle *bundle=[NSBundle bundleWithPath:folder];
    NSFileManager *fm=NSFileManager.defaultManager;
    for(NSString *name in result?@[]:names) {
        if(![name isKindOfClass:NSString.class] || !name.length) continue;
        @try {
            result=[UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil];
            if(result) break;
        } @catch(NSException *ex) {}
        NSString *base=name.stringByDeletingPathExtension;
        NSArray<NSString*> *variants=@[name,[base stringByAppendingString:@"@3x.png"],
            [base stringByAppendingString:@"@2x.png"],[base stringByAppendingString:@".png"],
            [base stringByAppendingString:@".jpg"]];
        for(NSString *variant in variants) {
            NSString *full=[folder stringByAppendingPathComponent:variant];
            if([fm fileExistsAtPath:full]) {
                result=[UIImage imageWithContentsOfFile:full];
                if(result) break;
            }
        }
        if(result) break;
    }
    if(result) result=FMResampleIcon(result,(CGFloat)edge);
    if(result) [cache setObject:result forKey:cacheKey cost:FMImageCost(result)];
    else [cache setObject:NSNull.null forKey:cacheKey cost:0];
    return result;
}

@interface FMHitButton : UIButton
@property(nonatomic,weak) LCOrbitPetBeadView *pet;
@property(nonatomic,assign) BOOL docksLeft;
@end
@implementation FMHitButton
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    if(self.pet && !CGRectIsEmpty(self.pet.petHitRect)) return CGRectContainsPoint(self.pet.petHitRect,p);
    // The bead is flush against a screen edge: symmetric insets waste half
    // the extra width offscreen. Keep >=44pt on the *inside* of that edge.
    CGFloat width=MAX(44.,CGRectGetWidth(self.bounds));
    CGFloat height=MAX(44.,CGRectGetHeight(self.bounds)+20.);
    CGFloat x=self.docksLeft?0:CGRectGetWidth(self.bounds)-width;
    CGRect hit=CGRectMake(x,(CGRectGetHeight(self.bounds)-height)*.5,width,height);
    return CGRectContainsPoint(hit,p);
}
@end

// 关闭按钮：视觉图标尺寸不变，仅向左下扩大点击热区（贴右上角的 xmark 更容易命中）。
@interface FMCloseHitButton : UIButton
@end
@implementation FMCloseHitButton
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    CGRect hit=CGRectInset(self.bounds,-8,-8);
    return CGRectContainsPoint(hit,p);
}
@end

@interface FMGroupedRowControl : UIControl
@property(nonatomic,strong) UIColor *idleBackgroundColor;
@end

@implementation FMGroupedRowControl
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if(!self.userInteractionEnabled) return;
    if(highlighted) {
        BOOL dark = FMMenuDark();
        self.backgroundColor = dark ? [UIColor colorWithWhite:1.0 alpha:0.12] : [UIColor colorWithWhite:0.0 alpha:0.08];
    } else {
        self.backgroundColor = self.idleBackgroundColor ?: [UIColor clearColor];
    }
}
@end

static UIView *FMCreateGroupedCard(NSArray<UIView *> *rows, CGFloat indent) {
    if(!rows.count) return nil;
    UIView *card=[UIView new];
    card.translatesAutoresizingMaskIntoConstraints=NO;
    card.backgroundColor=FMThemeColor(FMColorSurface);
    card.layer.cornerRadius=12;
    card.layer.masksToBounds=YES;
    card.clipsToBounds=YES;
    
    UIStackView *stack=[UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    stack.axis=UILayoutConstraintAxisVertical;
    stack.alignment=UIStackViewAlignmentFill;
    stack.spacing=0;
    [card addSubview:stack];
    
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor]
    ]];
    
    BOOL dark=FMMenuDark();
    UIColor *sepColor=dark ? [UIColor colorWithWhite:1.0 alpha:0.12] : [UIColor colorWithWhite:0.0 alpha:0.09];
    
    for(NSUInteger i=0; i<rows.count; i++) {
        UIView *row=rows[i];
        if([row isKindOfClass:[FMGroupedRowControl class]]) {
            ((FMGroupedRowControl *)row).idleBackgroundColor=[UIColor clearColor];
        }
        row.backgroundColor=[UIColor clearColor];
        row.layer.cornerRadius=0;
        [stack addArrangedSubview:row];
        
        if(i < rows.count - 1) {
            UIView *sepContainer=[UIView new];
            sepContainer.translatesAutoresizingMaskIntoConstraints=NO;
            sepContainer.backgroundColor=[UIColor clearColor];
            [sepContainer.heightAnchor constraintEqualToConstant:1.0 / [UIScreen mainScreen].scale].active=YES;
            
            UIView *sepLine=[UIView new];
            sepLine.translatesAutoresizingMaskIntoConstraints=NO;
            sepLine.backgroundColor=sepColor;
            [sepContainer addSubview:sepLine];
            
            [NSLayoutConstraint activateConstraints:@[
                [sepLine.topAnchor constraintEqualToAnchor:sepContainer.topAnchor],
                [sepLine.bottomAnchor constraintEqualToAnchor:sepContainer.bottomAnchor],
                [sepLine.leadingAnchor constraintEqualToAnchor:sepContainer.leadingAnchor constant:indent],
                [sepLine.trailingAnchor constraintEqualToAnchor:sepContainer.trailingAnchor constant:-16]
            ]];
            [stack addArrangedSubview:sepContainer];
        }
    }
    return card;
}

static LCOrbitSettingsTheme *FMCurrentSettingsTheme(void) {
    LCOrbitSettingsTheme *theme=[LCOrbitSettingsTheme new];
    theme.background=FMThemeColor(FMColorBackground);
    theme.surface=FMThemeColor(FMColorSurface);
    theme.muted=FMThemeColor(FMColorTool);
    theme.text=FMThemeColor(FMColorText);
    theme.secondary=FMThemeColor(FMColorSecondary);
    theme.border=FMThemeColor(FMColorBorder);
    theme.accent=FMAccent();
    theme.switchGreen=FMSwitchGreen();
    theme.dark=FMMenuDark();
    return theme;
}

static UIControl *FMSettingsNavigationRow(NSString *name,NSString *subtitle,NSString *symbol,UIColor *badgeColor,id target,SEL action) {
    return [LCOrbitSettingsViews rowWithTitle:name
                                        value:subtitle
                                       symbol:symbol
                                   badgeColor:badgeColor
                                  destructive:NO
                                  showChevron:(action!=NULL)
                                        theme:FMCurrentSettingsTheme()
                                       target:target
                                       action:action];
}

static UIControl *FMSettingsNavigationRowCustom(NSString *name,NSString *subtitle,NSString *symbol,UIColor *badgeColor,BOOL subtle,id target,SEL action) {
    return FMSettingsNavigationRow(name,subtitle,symbol,badgeColor,target,action);
}

@interface FMSettingsRootController : UIViewController <UIDocumentPickerDelegate>
@property(nonatomic,strong) UIScrollView *contentScroll;
@property(nonatomic,weak) UILabel *updateStatusLabel;
@property(nonatomic,assign) BOOL checkingUpdate;
@property(nonatomic,assign) BOOL requestedAutomaticUpdate;
@property(nonatomic,strong) UIAlertController *updateDownloadAlert;
@property(nonatomic,strong) NSMutableSet<NSString *> *automaticallyOfferedVersions;
@property(nonatomic,strong) id updateReleaseObserver;
@property(nonatomic,strong) id updateActivationObserver;
@property(nonatomic,assign) BOOL isImportingConfig;
@property(nonatomic,assign) NSInteger easterEggTapCount;
@property(nonatomic,assign) NSTimeInterval lastEasterEggTapTime;
- (void)tryAutomaticUpdatePrompt;
- (void)rebuild;
@end
@interface FMSettingsSectionController : UIViewController
@property(nonatomic,copy) NSString *sectionKey;
@property(nonatomic,assign) NSUInteger githubGeneration;
@property(nonatomic,assign) BOOL checkingGitHub;
@property(nonatomic,copy) NSString *githubResult;
@property(nonatomic,strong) UIScrollView *contentScroll;
- (instancetype)initWithSection:(NSString *)key;
- (void)rebuild;
@end
// The sidebar page: the bead, the drawer and the pop-in, with a preview.
@interface FMDockSettingsController : UIViewController
- (void)rebuild;
// Fires after any sidebar preference changes so the live bead and drawer pick it up
// without forcing the user to close and reopen the settings page.
@property(nonatomic,copy) void (^dockSettingsChanged)(void);
- (void)commitStagedSlider;
@end

static id FMOrientationObserver=nil;
static id FMLayoutChangeObserver=nil;
static id FMScreenAwakeActiveObserver=nil;
static id FMScreenAwakeBackgroundObserver=nil;
static id FMScreenAwakeResignObserver=nil;
static id FMUpdateLifecycleObserver=nil;
static id FMUpdateBackgroundObserver=nil;

// One element of the drawer popping in like the wloc dock icons: it starts
// small, transparent and pushed toward the wall, then springs into place
// (response .42 s, damping .62, about 8% overshoot). The spring and its slight
// overshoot are what make the stagger feel smooth and alive; flattening it into
// a plain ease reads stiff. The model layer already holds the final state; the
// backwards fill keeps the first frame in place while the delay runs.
static void FMPopInLayer(CALayer *layer,CGFloat hidden,CFTimeInterval delay) {
    CGFloat stiffness=FMSpringStiffness(.42),damping=FMSpringDamping(.42,.62);
    NSArray<NSArray *> *specs=@[@[@"opacity",@0,@1],@[@"transform.scale",@.6,@1],
                                @[@"transform.translation.x",@(hidden),@0]];
    NSMutableArray<CAAnimation *> *parts=[NSMutableArray array];
    CFTimeInterval length=0;
    for(NSArray *spec in specs) {
        CASpringAnimation *spring=[CASpringAnimation animationWithKeyPath:spec[0]];
        spring.mass=1;spring.stiffness=stiffness;spring.damping=damping;spring.initialVelocity=0;
        spring.fromValue=spec[1];spring.toValue=spec[2];
        spring.duration=spring.settlingDuration;
        length=MAX(length,spring.duration);
        [parts addObject:spring];
    }
    CAAnimationGroup *group=[CAAnimationGroup animation];
    group.animations=parts;
    group.duration=length;
    group.beginTime=[layer convertTime:CACurrentMediaTime() fromLayer:nil]+delay;
    group.fillMode=kCAFillModeBackwards;
    [layer addAnimation:group forKey:@"fm.pop.in"];
}
// A divider only fades in, after everything else has popped.
static void FMPopInDivider(CALayer *layer,CFTimeInterval delay) {
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=@0;fade.toValue=@1;
    fade.duration=.4;
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    fade.beginTime=[layer convertTime:CACurrentMediaTime() fromLayer:nil]+delay;
    fade.fillMode=kCAFillModeBackwards;
    [layer addAnimation:fade forKey:@"fm.pop.in"];
}
// Pulling back: quick and without a bounce, so nothing hangs outside a shell
// that has already shrunk away. The layer stays hidden until the drawer goes.
static void FMPopOutLayer(CALayer *layer,CGFloat hidden,BOOL fadeOnly) {
    CGFloat shown=layer.presentationLayer?layer.presentationLayer.opacity:layer.opacity;
    [layer removeAnimationForKey:@"fm.pop.in"];
    NSArray<NSArray *> *specs=fadeOnly?@[@[@"opacity",@(shown),@0]]:
        @[@[@"opacity",@(shown),@0],@[@"transform.scale",@1,@.6],@[@"transform.translation.x",@0,@(hidden)]];
    NSMutableArray<CAAnimation *> *parts=[NSMutableArray array];
    for(NSArray *spec in specs) {
        CABasicAnimation *move=[CABasicAnimation animationWithKeyPath:spec[0]];
        move.fromValue=spec[1];move.toValue=spec[2];
        move.duration=.14;
        move.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        [parts addObject:move];
    }
    CAAnimationGroup *group=[CAAnimationGroup animation];
    group.animations=parts;
    group.duration=.14;
    group.fillMode=kCAFillModeForwards;
    group.removedOnCompletion=NO;
    [layer addAnimation:group forKey:@"fm.pop.out"];
}
// Plays the drawer contents in or out. Each item is @{view,row,gap}: lowest row first and,
// within a row, the one nearest the wall first, one after another or all at once as the
// pop-in setting says. Dividers only fade, after the rest. With the setting off nothing
// animates. The real drawer and the settings preview both go through here.
static void FMPopItems(NSArray<NSDictionary *> *items,NSArray<UIView *> *dividers,BOOL left,BOOL reveal) {
    NSArray<NSDictionary *> *ordered=[items sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult lowerFirst=[b[@"row"] compare:a[@"row"]];
        return lowerFirst!=NSOrderedSame?lowerFirst:[a[@"gap"] compare:b[@"gap"]];
    }];
    CGFloat toWall=left?-1:1;
    NSUInteger count=ordered.count;
    int mode=FMPopMode();
    for(NSUInteger index=0;index<count;index++) {
        UIView *view=ordered[index][@"view"];
        CGFloat hidden=toWall*(MIN(CGRectGetHeight(view.bounds),56)+16);
        if(mode==2) {
            [view.layer removeAnimationForKey:@"fm.pop.in"];
            [view.layer removeAnimationForKey:@"fm.pop.out"];
            continue;
        }
        if(reveal) {
            [view.layer removeAnimationForKey:@"fm.pop.out"];
            CGFloat start=FMPopStart(mode,index,count);
            if(start>=0) FMPopInLayer(view.layer,hidden,start);
        } else if(mode!=2) FMPopOutLayer(view.layer,hidden,NO);
    }
    for(UIView *divider in dividers) {
        if(mode==2) {
            [divider.layer removeAnimationForKey:@"fm.pop.in"];
            [divider.layer removeAnimationForKey:@"fm.pop.out"];
            continue;
        }
        if(reveal) {
            [divider.layer removeAnimationForKey:@"fm.pop.out"];
            CGFloat start=FMPopStart(mode,count,count+1);
            if(start>=0) FMPopInDivider(divider.layer,start);
        } else if(mode!=2) FMPopOutLayer(divider.layer,0,YES);
    }
}

@interface FMManager : NSObject <UIScrollViewDelegate,UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UIView *overlayView;
@property(nonatomic,strong) LCOrbitContext *orbitContext;
@property(nonatomic,strong) UIButton *orb;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,assign) CGFloat panelContentScale;
@property(nonatomic,assign) CGFloat panelFooterHeight;
@property(nonatomic,assign) BOOL panelShowsHeader;
@property(nonatomic,weak) UIColorWell *lightColorWell;
@property(nonatomic,weak) UIColorWell *darkColorWell;
@property(nonatomic,strong) UIView *dismissLayer;
@property(nonatomic,strong) NSMutableArray<UIView*> *manageRows;
@property(nonatomic,weak) UIScrollView *settingsScroll;
@property(nonatomic,weak) UIScrollView *appsScroll;
@property(nonatomic,weak) UIView *appsHeaderGlass;
@property(nonatomic,copy) NSArray<UIView *> *appsHeaderTiles;
@property(nonatomic,assign) BOOL appsScrollRestorePending;
@property(nonatomic,assign) BOOL appsRefreshScheduled;
@property(nonatomic,assign) BOOL inventoryRefreshPending;
@property(nonatomic,assign) NSUInteger morphGeneration;
@property(nonatomic,assign) NSUInteger launchGeneration;
@property(nonatomic,assign) BOOL launchPending;
@property(nonatomic,assign) BOOL launchMultitaskMode;
@property(nonatomic,assign) BOOL launchSystemMenuMode;
@property(nonatomic,strong) UIView *settingsScreen;
@property(nonatomic,assign) BOOL settingsDockRedrawScheduled;
@property(nonatomic,strong) UIWindow *settingsWindow;
@property(nonatomic,strong) UIView *orbPreviewHost;
@property(nonatomic,weak) UIView *dimensionsPreview;
@property(nonatomic,strong) UINavigationController *settingsNavigation;
@property(nonatomic,strong) CAEmitterLayer *snowEmitterLayer;
@property(nonatomic,weak) UIWindow *previousKeyWindow;
@property(nonatomic,assign) UIUserInterfaceStyle lastSystemStyle;
@property(nonatomic,assign) UIUserInterfaceStyle lastMenuStyle;
@property(nonatomic,weak) UIWindowScene *appearanceScene;
@property(nonatomic,strong) id appearanceRegistration;
@property(nonatomic,assign) BOOL appearanceRefreshPending;
@property(nonatomic,assign) BOOL appearancePollScheduled;
@property(nonatomic,assign) NSUInteger appearancePollGeneration;
@property(nonatomic,assign) CGFloat settingsScrollOffset;
@property(nonatomic,assign) CGFloat appsScrollOffset;
@property(nonatomic,assign) CGFloat orbY;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) BOOL isOpen;
@property(nonatomic,strong) NSTimer *orbFadeTimer;
@property(nonatomic,assign) BOOL orbFaded;
@property(nonatomic,assign) CGFloat orbNormalAlpha;
@property(nonatomic,strong) id screenTouchObserver;
@property(nonatomic,weak) UIView *orbUpdateLine;
@property(nonatomic,assign) BOOL orbUpdateAvailable;
@property(nonatomic,weak) LCOrbitPetBeadView *beadPet;
@property(nonatomic,weak) UIWindow *petOverviewWindow;
@property(nonatomic,weak) LCOrbitPetBeadView *drawerPet;
@property(nonatomic,assign) BOOL orbUpdateChecking;
@property(nonatomic,strong) NSTimer *orbUpdateTimer;
@property(nonatomic,copy) NSString *page;
@property(nonatomic,strong) NSArray<NSDictionary*> *apps;
// visibleApps sorts a copy on every call and one drawer build calls it seven
// times. Remember the last result until the inventory or the order changes.
+ (instancetype)shared;
- (void)installIfPossible;
- (void)checkOrbUpdateIfNeeded;
- (void)syncAutomaticUpdateTimer;
- (void)applyOrbUpdateIndicator;
- (void)draw;
- (void)refreshSystemAppearance;
- (void)scheduleAppearanceCheck;
- (void)cancelAppearanceCheck;
- (void)cancelDropletInteraction;
- (void)detachFromScene;
- (void)observeAppearanceInScene:(UIWindowScene *)scene;
- (void)queueAppearanceRefresh;
- (void)refreshUI;
- (void)refreshAppsContent;
- (void)requestAppsRefresh;
- (void)refreshInventoryInBackground;
- (BOOL)usesAdaptiveDrawer;
- (BOOL)presentAdaptiveDrawer;
- (void)persistAppsScroll;
- (void)loadAppsScroll;
- (void)rememberCurrentApp;
- (NSArray<NSDictionary *> *)orderedAppsForMenu;
- (void)closeSettings;
- (void)populateSettingsCategory:(NSString *)category stack:(UIStackView *)stack;
- (void)compatibilityPage:(UIStackView *)stack;
- (void)openAppDetail:(UIControl *)row;
- (void)updateSettingsContent;
- (void)appendResetStyleRow:(UIStackView *)stack;
- (void)launchApp:(NSDictionary *)app;
- (void)switchToApp:(NSDictionary *)app;
- (void)invalidatePendingLaunch;
- (void)showMessage:(NSString *)title details:(NSString *)detail;
- (void)showMultitaskMenuExpanded:(BOOL)expanded;
- (void)openSettingsInScene:(UIWindowScene *)scene;
- (void)syncScreenAwakeState;
- (void)checkAutoLaunchLastAppIfNeeded;
- (UIView *)switchRowWithTitle:(NSString *)title key:(NSString *)key defaultValue:(BOOL)def tag:(NSInteger)tag;
- (void)settingHapticSlider:(UIStackView *)s;
- (void)hapticSliderReleased:(UISlider *)slider;
- (void)updateEasterEggSnowEffect;
- (void)stopEasterEggSnowEffect;
- (void)triggerEasterEggConfetti;
@end

// LCFloatingMenu 品牌徽标：紫色圆底 + 白色闪电，尺寸由 diameter 决定。
// 用于 App 图标右下角的 JIT 需求角标（与锁定/隐藏徽标同尺寸）。
static UIImage *FMLogoBadgeImage(CGFloat diameter) {
    if(diameter<=0) return nil;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(diameter,diameter)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c=context.CGContext;
        CGContextSetFillColorWithColor(c,[UIColor colorWithRed:130/255.0 green:82/255.0 blue:190/255.0 alpha:1.0].CGColor);
        CGContextFillEllipseInRect(c,CGRectMake(0,0,diameter,diameter));
        UIImageSymbolConfiguration *conf=[UIImageSymbolConfiguration
            configurationWithPointSize:round(diameter*.52) weight:UIImageSymbolWeightBold];
        UIImage *bolt=[UIImage systemImageNamed:@"bolt.fill" withConfiguration:conf];
        bolt=[bolt imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        if(!bolt) return;
        CGSize size=bolt.size;
        [bolt drawInRect:CGRectMake((diameter-size.width)*.5,(diameter-size.height)*.5,size.width,size.height)];
    }];
}

@implementation FMManager {
    CGPoint _panStartPoint;
    CGPoint _panOriginalCenter;
    CGRect _panOriginalOrbFrame;
    BOOL _panUsesDroplet;
    BOOL _dropletPanelPrepared;
    BOOL _drawerSlideActive;
    CGPoint _drawerSlideRestCenter;
    BOOL _panOriginalLeft;
    CGFloat _panMaxInwardDist;
    CGFloat _panMaxVerticalDist;
    BOOL _panIsRepositioning;
    BOOL _panRepositionStyled;
    BOOL _panIsInwardPull;
    BOOL _isPanning;
    NSTimeInterval _lastWakeAt;
    NSUInteger _petHoldGeneration;
    NSDictionary *_panPreferences;
    __weak UIButton *_panOrb;
    CADisplayLink *_dropletPullLink;
    CGFloat _dropletPullTarget,_dropletOffsetTarget,_dropletPullShown,_dropletOffsetShown;
    BOOL _dropletReleasePending;
    NSUInteger _dropletReleaseFrames;
    // Bead <-> drawer morph. Progress 0 is the docked bead, 1 the open drawer;
    // a finger or a spring moves it, and every transition goes through it.
    FMNotchParams _morphBead,_morphDroplet,_morphDrawer;
    CGPoint _morphRestCenter,_morphShift;
    CGFloat _morphProgress,_morphVelocity,_morphTarget,_morphTravel,_morphCommit;
    // Outline rate limiting: when the last exact outline was made, the progress it was made
    // at, how much overshoot the transform already carries, and the tick itself.
    CFTimeInterval _morphFrameAt,_morphFrameTick;
    CGFloat _morphShownT;
    CGFloat _morphBeadAlpha,_morphShadow,_morphElapsed,_panelDragStart;
    CGFloat _morphScale,_morphOmega,_morphZeta;
    CFTimeInterval _morphTick;
    CADisplayLink *_morphLink;
    BOOL _morphCompact,_morphActive,_morphDragging,_morphOpening,_morphFromBead;
    BOOL _drawDeferred,_panUsesMorph,_panelDragLive;
    BOOL _popRevealed,_popStarted;
    // Long-press scrub: a glass lens over the app list.
    UIView *_scrubLens,*_scrubLabel;
    NSArray<UIView *> *_scrubRows;
    NSArray<UIControl *> *_scrubControls;
    NSData *_scrubEdges; // Sorted row tops, followed by row bottoms, in stack coordinates.
    __weak FMAppRowsStack *_scrubStack;
    NSUInteger _scrubLayoutGeneration;
    CGRect _scrubViewport;
    CGFloat _scrubFirstMid,_scrubLastMid,_scrubHalf,_scrubStartY;
    CGPoint _scrubPoint;
    CADisplayLink *_scrubLink;
    CFTimeInterval _scrubScrollTick;
    NSInteger _scrubIndex;
    BOOL _scrubActive,_scrubCancelling;
    BOOL _hiddenAppsExpanded;
}
+ (instancetype)shared {
    static FMManager *m;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        m=[FMManager new];
        for(NSString *name in @[UIWindowDidBecomeVisibleNotification,UIWindowDidBecomeHiddenNotification])
            [NSNotificationCenter.defaultCenter addObserver:m selector:@selector(petOverviewChanged:) name:name object:nil];
    });
    return m;
}
- (UIWindowScene *)foregroundScene {
    if(@available(iOS 13.0,*)) {
        for(UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if([s isKindOfClass:UIWindowScene.class] &&
               s.activationState==UISceneActivationStateForegroundActive)
                return (UIWindowScene*)s;
        }
    }
    return nil;
}
- (void)installIfPossible {
    UIWindowScene *scene=[self foregroundScene];
    if(!scene || (!GuestInfo() && !FMHostUI())) return;
    // During scene transitions UIKit can briefly report invalid geometry.
    // Never feed NaN, infinite, or zero dimensions into a CALayer.
    CGRect sceneBounds=scene.coordinateSpace.bounds;
    if(!isfinite(sceneBounds.origin.x) || !isfinite(sceneBounds.origin.y) ||
       !isfinite(sceneBounds.size.width) || !isfinite(sceneBounds.size.height) ||
       sceneBounds.size.width<=0 || sceneBounds.size.height<=0) return;
    SEL sideSel=NSSelectorFromString(@"isSideStore");
    SEL procSel=NSSelectorFromString(@"isLiveProcess");
    if(![NSUserDefaults respondsToSelector:sideSel] || ![NSUserDefaults respondsToSelector:procSel]) return;
    if(((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,sideSel) ||
       ((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,procSel)) return;
    if(self.window && self.window.windowScene != scene) [self detachFromScene];
    FMStyleScene=scene;
    [self observeAppearanceInScene:scene];
    if(self.window) {
        CGRect nextFrame=scene.coordinateSpace.bounds;
        if(!CGRectEqualToRect(self.window.frame,nextFrame)) {
            [self.orbitContext.overlays updateFrame];
            if(self.settingsWindow) {
                self.settingsWindow.frame=nextFrame;
                [self updateSettingsContent];
            } else [self draw];
        }
        [self refreshSystemAppearance];
        [self scheduleAppearanceCheck];
        [self checkOrbUpdateIfNeeded];
        return;
    }
    self.overlayView=[self.orbitContext.overlays mountModule:@"FloatingMenu" inScene:scene];
    if(!self.overlayView) return;
    self.window=self.orbitContext.overlays.window;
    self.lastSystemStyle=FMSystemAppearance();
    self.lastMenuStyle=FMMenuAppearance();
    // Never style Core's shared UIWindow: each module owns only its own layer.
    self.overlayView.overrideUserInterfaceStyle=FMMenuOverride();
    self.orbY=Clamp(FloatPref(@"orbY",.50),.10,.90);
    self.left=BoolPref(@"onLeft",NO);
    self.page=@"apps";
    self.apps=InstalledAppsCached();
    [self rememberCurrentApp];
    if(!self.screenTouchObserver) {
        __weak typeof(self) weakSelf=self;
        self.screenTouchObserver=[NSNotificationCenter.defaultCenter addObserverForName:@"LCOrbitScreenTouchedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            [weakSelf wakeOrb];
        }];
    }
    if(!FMOrientationObserver) {
        __weak typeof(self) weakSelf=self;
        FMOrientationObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            [weakSelf handleOrientationOrLayoutChange];
        }];
    }
    if(!FMLayoutChangeObserver) {
        __weak typeof(self) weakSelf=self;
        FMLayoutChangeObserver=[NSNotificationCenter.defaultCenter addObserverForName:@"LCOrbitOverlayLayoutDidChangeNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            [weakSelf handleOrientationOrLayoutChange];
        }];
    }
    if(!FMScreenAwakeActiveObserver) {
        __weak typeof(self) weakSelf=self;
        FMScreenAwakeActiveObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            FMRefreshGlobalHookPrefCache();
            [weakSelf syncScreenAwakeState];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.25*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                [weakSelf syncScreenAwakeState];
            });
        }];
    }
    if(!FMScreenAwakeBackgroundObserver) {
        FMScreenAwakeBackgroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            UIApplication.sharedApplication.idleTimerDisabled=NO;
        }];
    }
    if(!FMScreenAwakeResignObserver) {
        FMScreenAwakeResignObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            UIApplication.sharedApplication.idleTimerDisabled=NO;
        }];
    }
    if(!FMUpdateLifecycleObserver) {
        LCOrbitRestorePetStorageAccess();
        __weak typeof(self) weakSelf=self;
        FMUpdateLifecycleObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            FMManager *manager=weakSelf;if(!manager) return;
            // 宿主真正进入前台才装角标宿主并跑自动检测；后台不初始化。
            if(LCOrbitModulesEnabled() && BoolPref(@"petInBead",NO)) {
                LCOrbitRestorePetStorageAccess();
                [LCOrbitPetRuntime.sharedRuntime notifyParametersChanged];
            }
            if(FMHostUI() && UIApplication.sharedApplication.applicationState==UIApplicationStateActive) LCOrbitStartUpdateHost();
            [manager checkOrbUpdateIfNeeded];
        }];
    }
    if(!FMUpdateBackgroundObserver) {
        FMUpdateBackgroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * _Nonnull note) {
            if(!FMHostUI() || !LCOrbitModulesEnabled() || !BoolPref(@"autoCheckUpdate",YES) ||
               [LCOrbitUpdateEngine autoCheckIntervalHours]<=0) return;
            // 进后台：申请一小段执行窗口跑一次轻量检测
            __block UIBackgroundTaskIdentifier task=UIBackgroundTaskInvalid;
            task=[UIApplication.sharedApplication beginBackgroundTaskWithName:@"LCOrbitUpdateLight"
                expirationHandler:^{
                FMLog(@"update-background-expired",nil);
                if(task!=UIBackgroundTaskInvalid) {
                    [UIApplication.sharedApplication endBackgroundTask:task];
                    task=UIBackgroundTaskInvalid;
                }
            }];
            void (^finish)(void)=^{
                if(task!=UIBackgroundTaskInvalid) {
                    [UIApplication.sharedApplication endBackgroundTask:task];
                    task=UIBackgroundTaskInvalid;
                }
            };
            if(task!=UIBackgroundTaskInvalid && ![LCOrbitUpdateEngine checkLightWithCompletion:^(NSDictionary *summary) {
                dispatch_async(dispatch_get_main_queue(),finish);
            }]) finish();
        }];
    }
    [self syncScreenAwakeState];
    FMLog(@"overlay-ready",[NSString stringWithFormat:@"available=%lu context=%@",
        (unsigned long)self.apps.count,FMHostUI()?@"lc-host":@"guest"]);
    [self draw];
    [self scheduleAppearanceCheck];
    [self checkOrbUpdateIfNeeded];
    // 冷启动时 DidBecomeActive 可能已经错过，这里补一次角标宿主安装。
    if(FMHostUI() && UIApplication.sharedApplication.applicationState==UIApplicationStateActive)
        LCOrbitStartUpdateHost();
    if(FMHostUI()) {
        [self checkAutoLaunchLastAppIfNeeded];
    }
}
- (void)syncScreenAwakeState {
    BOOL shouldDisable=FMShouldEnforceScreenAwake();
    dispatch_async(dispatch_get_main_queue(), ^{
        if(UIApplication.sharedApplication.isIdleTimerDisabled!=shouldDisable) {
            UIApplication.sharedApplication.idleTimerDisabled=shouldDisable;
        }
    });
}
- (void)handleOrientationOrLayoutChange {
    if(_isPanning) return;
    [self refreshLayoutForOrientation];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(self->_isPanning) return;
        [self refreshLayoutForOrientation];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(self->_isPanning) return;
        [self refreshLayoutForOrientation];
    });
}
- (void)refreshLayoutForOrientation {
    if(_isPanning || !self.window) return;
    UIWindowScene *scene=self.window.windowScene?:[self foregroundScene];
    if(!scene) return;
    CGRect sceneBounds=scene.coordinateSpace.bounds;
    if(!isfinite(sceneBounds.size.width) || !isfinite(sceneBounds.size.height) ||
       sceneBounds.size.width<=0 || sceneBounds.size.height<=0) return;
    [self.orbitContext.overlays updateFrame];
    if(self.settingsWindow) {
        self.settingsWindow.frame=sceneBounds;
        [self updateSettingsContent];
    } else {
        [self draw];
    }
}
- (CGFloat)orbWidth { return FMHandleFrameSize(FMOrbHandleMetrics(FMOrbHandleIsCapsule())).width; }
- (CGFloat)orbHeight { return FMHandleFrameSize(FMOrbHandleMetrics(FMOrbHandleIsCapsule())).height; }
static CGFloat FMPetCenterY(UIView *host, CGFloat size, CGFloat requested) {
    CGFloat top=CGRectGetMinY(host.bounds)+host.safeAreaInsets.top+size*.5+6;
    CGFloat bottom=CGRectGetMaxY(host.bounds)-host.safeAreaInsets.bottom-size*.5-6;
    return Clamp(requested,top,MAX(top,bottom));
}

static CGFloat FMPetCenterX(UIView *host, LCOrbitPetPosition position, BOOL onLeft, CGFloat size) {
    return CGRectGetMinX(host.bounds)+LCOrbitPetCenterX(position,onLeft,CGRectGetWidth(host.bounds),size);
}

static void FMConnectPetMotion(LCOrbitPetBeadView *pet,UIView *body) {
    if(pet.usesThemeMotion) {
        pet.autoresizingMask=UIViewAutoresizingNone;
        return;
    }
    __weak UIView *weakBody=body;
    __weak LCOrbitPetBeadView *weakPet=pet;
    pet.onDockStateChanged=^(LCOrbitPetPosition position,CGFloat alpha,BOOL cancelledPeek) {
        UIView *orb=weakBody;
        LCOrbitPetBeadView *sprite=weakPet;
        UIView *host=orb.superview;
        if(!host || sprite.superview!=orb) return;
        if(sprite.dragging) {
            sprite.alpha=1;
            return;
        }
        CGFloat size=orb.bounds.size.width;
        CGFloat targetX=FMPetCenterX(host,position,sprite.onLeft,size);
        CGFloat targetY=FMPetCenterY(host,size,orb.center.y);
        orb.transform=CGAffineTransformIdentity;
        void (^move)(void)=^{
            orb.center=CGPointMake(targetX,targetY);
            sprite.alpha=alpha;
        };
        UIViewAnimationOptions options=UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction;
        if(position==LCOrbitPetPositionDocked) {
            [UIView animateWithDuration:cancelledPeek?.35:.45 delay:0
                options:options|UIViewAnimationOptionCurveEaseInOut animations:move completion:nil];
        } else {
            [UIView animateWithDuration:position==LCOrbitPetPositionPeeking?.45:.35 delay:0
                usingSpringWithDamping:.8 initialSpringVelocity:.6
                options:options|UIViewAnimationOptionCurveEaseOut animations:move completion:nil];
        }
    };
}

- (CGRect)orbFrame {
    CGRect b=self.window.bounds;
    // 宠物形态：悬浮对象就是宠物本身，尺寸取「宠物大小」设置（24–120），
    // 而不是侧边栏胶囊的宽高，对齐 LCUpdateChecker 的桌面宠物尺寸逻辑。
    BOOL petForm=LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead;
    CGFloat w=petForm?(CGFloat)LCOrbitClampPetSize((NSInteger)lround(FloatPref(@"petSize",85))):self.orbWidth;
    CGFloat h=petForm?w:self.orbHeight;
    if(petForm) {
        UIView *host=self.overlayView;
        CGFloat centerX=FMPetCenterX(host,LCOrbitPetPositionVisible,self.left,w);
        CGFloat centerY=CGRectGetMinY(host.bounds)+CGRectGetHeight(host.bounds)*self.orbY;
        return CGRectMake(centerX-w*.5,FMPetCenterY(host,h,centerY)-h*.5,w,h);
    }
    CGFloat x=self.left?0:b.size.width-w;
    CGFloat top=MAX(25,self.window.safeAreaInsets.top+6);
    CGFloat bottom=MAX(24,self.window.safeAreaInsets.bottom+8);
    CGFloat latest=b.size.height-h-bottom;
    CGFloat y=latest<top?MAX(0,(b.size.height-h)*.5):Clamp(b.size.height*self.orbY-h*.5,top,latest);
    return CGRectMake(x,y,w,h);
}
// One native glass shell owns the foreground via contentView. Rows and tools
// use ordinary fills, avoiding nested refraction behind small text and symbols.
- (UIView *)glass:(CGRect)frame radius:(CGFloat)radius strong:(BOOL)strong {
    UIView *surface=[[UIView alloc] initWithFrame:frame];
    // A Guest can force Light globally. Pin the glass subtree's UIKit traits
    // to our selected theme instead of trusting the parent window or scene.
    surface.overrideUserInterfaceStyle=FMMenuOverride();
    surface.backgroundColor=UIColor.clearColor;
    surface.layer.cornerRadius=radius;
    surface.clipsToBounds=YES;
    UIVisualEffect *effect=nil;
    BOOL nativeGlass=NO;
    BOOL clear=FMClearGlassEnabled();
    if(@available(iOS 26.0,*)) {
        // Resolve native UIKit glass at runtime: macOS 15 GitHub runners ship
        // an older iOS SDK without UIGlassEffect declarations. This retains
        // native glass on iOS 26+ without requiring its compile-time headers.
        Class glassClass=NSClassFromString(@"UIGlassEffect");
        SEL factory=NSSelectorFromString(@"effectWithStyle:");
        if(glassClass && [glassClass respondsToSelector:factory]) {
            // UIGlassEffectStyleRegular=0, UIGlassEffectStyleClear=1.
            NSInteger style=clear?1:0;
            id glassEffect=((id(*)(id,SEL,NSInteger))objc_msgSend)(glassClass,factory,style);
            if([glassEffect isKindOfClass:UIVisualEffect.class]) {
                SEL setInteractive=NSSelectorFromString(@"setInteractive:");
                if([glassEffect respondsToSelector:setInteractive])
                    ((void(*)(id,SEL,BOOL))objc_msgSend)(glassEffect,setInteractive,!strong);
                SEL setTint=NSSelectorFromString(@"setTintColor:");
                if([glassEffect respondsToSelector:setTint]) {
                    BOOL easterEgg=BoolPref(@"easterEggIOSTheme",NO);
                    UIColor *tintBase=(clear && !easterEgg)?FMAccent():FMThemeColor(FMColorGlass);
                    CGFloat strength=(clear && !easterEgg)?FMClearGlassTintStrength():FMGlassTintStrength();
                    UIColor *tint=[tintBase colorWithAlphaComponent:strength];
                    ((void(*)(id,SEL,id))objc_msgSend)(glassEffect,setTint,tint);
                }
                effect=(UIVisualEffect *)glassEffect;
                nativeGlass=YES;
            }
        }
    }
    if(!effect) {
        BOOL dark=FMMenuDark();
        UIBlurEffectStyle style=strong?
            (dark?UIBlurEffectStyleSystemMaterialDark:UIBlurEffectStyleSystemMaterialLight):
            (dark?UIBlurEffectStyleSystemThinMaterialDark:UIBlurEffectStyleSystemThinMaterialLight);
        effect=[UIBlurEffect effectWithStyle:style];
    }
    if(nativeGlass && clear && UIAccessibilityIsReduceTransparencyEnabled()) {
        // Accessibility is the only case for a whole-surface backing.
        // The normal Clear path must not sample a mostly opaque flat panel.
        UIView *backing=[[UIView alloc] initWithFrame:surface.bounds];
        backing.backgroundColor=[FMThemeColor(FMColorSurface) colorWithAlphaComponent:.94];
        backing.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        backing.userInteractionEnabled=NO;
        [surface addSubview:backing];
    }
    UIVisualEffectView *material=[[UIVisualEffectView alloc] initWithEffect:effect];
    material.overrideUserInterfaceStyle=FMMenuOverride();
    material.frame=surface.bounds;
    material.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    material.userInteractionEnabled=YES;
    [surface addSubview:material];
    if(nativeGlass && !strong && FMMenuDark()) {
        // iOS 26+ glass adapts optically to the background even when the
        // effect view has a Dark trait. In a forced-Light Guest its thin bead
        // consequently becomes nearly white while the expanded menu is dark.
        // Tint only the collapsed bead's glass content, keeping real system
        // refraction underneath and preserving both expanded and Light modes.
        UIView *nightBacking=[[UIView alloc] initWithFrame:material.contentView.bounds];
        nightBacking.tag=9217; // Runtime contrast regression identifier.
        nightBacking.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        nightBacking.backgroundColor=[FMThemeColor(FMColorBackground) colorWithAlphaComponent:.68];
        nightBacking.userInteractionEnabled=NO;
        [material.contentView addSubview:nightBacking];
    }
    // Regular glass adapts to the sampled background on iOS 26+.
    // A dark drawer over a light host/guest used the same weak backing as
    // daytime, so the light application could visibly wash through it.
    // Keep daytime and the explicit Clear setting's lighter treatment intact.
    //
    // 精简模式保持原样：窄抽屉里那层不透明的夜间底把磨砂压成了实心色块，
    // 拖拽时尤其明显。这一档只做宿主界面原有的轻微底衬。
    BOOL compactDrawer=BoolPref(@"compactMode",NO);
    BOOL wantsBacking=strong && (FMHostUI() || (nativeGlass && FMMenuDark() && !compactDrawer));
    if(wantsBacking) {
        UIView *backing=[[UIView alloc] initWithFrame:material.contentView.bounds];
        backing.tag=9231; // Material backing, not content: the drawer morph leaves it alone.
        backing.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        BOOL night=FMMenuDark() && !compactDrawer;
        UIColor *base=night?FMThemeColor(FMColorBackground):FMThemeColor(FMColorSurface);
        CGFloat opacity=night?(clear?.56:.74):(clear?.42:.26);
        backing.backgroundColor=[base colorWithAlphaComponent:opacity];
        backing.userInteractionEnabled=NO;
        [material.contentView addSubview:backing];
    }
    if(!nativeGlass) {
        // Only older iOS receives the limited compatibility approximation.
        UIView *scrim=[[UIView alloc] initWithFrame:surface.bounds];
        scrim.tag=9231;
        scrim.backgroundColor=[FMThemeColor(FMColorGlass) colorWithAlphaComponent:
            strong?(FMMenuDark()?.25:.34):.10];
        scrim.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        scrim.userInteractionEnabled=NO;
        [material.contentView addSubview:scrim];
        surface.layer.borderWidth=.6;
        surface.layer.borderColor=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.32].CGColor;
    }
    return surface;
}
- (void)captureAppsScroll {
    if(!self.appsScroll || self.appsScrollRestorePending) return;
    CGFloat y=self.appsScroll.contentOffset.y;
    if(isfinite(y)) self.appsScrollOffset=MAX(0,y);
}
- (void)persistAppsScroll {
    if(BoolPref(@"recentAppsFirst",NO)) return; // Opening resets to top; do not overwrite saved OFF-mode position.
    [self captureAppsScroll];
    CGFloat y=self.appsScrollOffset;
    if(!isfinite(y)) return;
    // The LCOrbit JSON settings live under LC_HOME_PATH and can be read by the
    // next Guest process. Persist only at gesture/transition boundaries.
    id old=[HostDefaults() objectForKey:Pref(@"appsScrollOffset")];
    if(![old isKindOfClass:NSNumber.class] || fabs([old doubleValue]-y)>.5) {
        SetPref(@"appsScrollOffset",@(y));
        FMLog(@"apps-scroll-saved",[NSString stringWithFormat:@"offset=%.1f",y]);
    }
}
- (void)loadAppsScroll {
    if(BoolPref(@"recentAppsFirst",NO)) {
        self.appsScrollOffset=0;
        FMLog(@"apps-scroll-reset",@"recent-apps-first");
        return;
    }
    id saved=[HostDefaults() objectForKey:Pref(@"appsScrollOffset")];
    if([saved isKindOfClass:NSNumber.class] && isfinite([saved doubleValue])) {
        self.appsScrollOffset=MAX(0,[saved doubleValue]);
        FMLog(@"apps-scroll-loaded",[NSString stringWithFormat:@"offset=%.1f",self.appsScrollOffset]);
    }
}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if(scrollView!=self.appsScroll || self.appsScrollRestorePending) return;
    CGFloat y=scrollView.contentOffset.y;
    if(isfinite(y)) self.appsScrollOffset=MAX(0,y);
}
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if(scrollView==self.appsScroll && !decelerate) [self persistAppsScroll];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if(scrollView==self.appsScroll) [self persistAppsScroll];
}
- (void)removePanel {
    [self stopDropletPull];
    _dropletPanelPrepared=NO;
    // Closing a running task refreshes this panel. Both the compact icon list
    // and the normal app rows must retain their shared scroll position.
    [self captureAppsScroll];
    // Whatever was animating this panel ends with it.
    [self endDrawerMorph];
    [self endScrubAnimated:NO];
    _drawDeferred=NO;
    self.morphGeneration++;
    self.appsHeaderGlass=nil;
    self.appsHeaderTiles=nil;
    self.appsScroll=nil;
    self.appsScrollRestorePending=NO;
    _hiddenAppsExpanded=NO;
    [self.panel removeFromSuperview]; self.panel=nil;
    [self.dismissLayer removeFromSuperview]; self.dismissLayer=nil;
}
- (LCOrbitPetBeadView *)addPetToBead:(UIView *)bead left:(BOOL)left {
    if(!LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) return nil;
    LCOrbitPetBeadView *pet=[[LCOrbitPetBeadView alloc] initWithFrame:bead.bounds placement:LCOrbitPetPlacementBead];
    pet.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    pet.onLeft=left;
    pet.selfUpdateAvailable=self.orbUpdateAvailable;
    [bead addSubview:pet];
    return pet;
}
- (void)applyOrbUpdateIndicator {
    self.beadPet.selfUpdateAvailable=self.orbUpdateAvailable;
    self.drawerPet.selfUpdateAvailable=self.orbUpdateAvailable;
    UIView *line=self.orbUpdateLine;
    if(!line) return;
    BOOL redEnabled=BoolPref(@"autoCheckUpdate",YES) && BoolPref(@"redBreathingLight",YES);
    BOOL blueEnabled=BoolPref(@"blueBreathingLight",NO);
    BOOL redPulse = redEnabled && self.orbUpdateAvailable;
    BOOL bluePulse = blueEnabled && !redPulse;

    [line.layer removeAnimationForKey:@"fm.update.red-breath"];
    if(redPulse) {
        [self cancelOrbFade];
        self.orbFaded=NO;
        if(self.orb && !self.isOpen) self.orb.alpha=1;
        FMApplyOrbLineAnimation(line, YES, NO);
    } else if(bluePulse) {
        if(self.orbFaded) {
            FMApplyOrbLineRest(line);
            line.alpha=1;
        } else {
            FMApplyOrbLineAnimation(line, NO, YES);
            if(!self.isOpen && BoolPref(@"idleFade",YES)) [self scheduleOrbFade];
        }
    } else {
        FMApplyOrbLineRest(line);
        line.alpha=1;
        if(!self.isOpen && BoolPref(@"idleFade",YES)) [self scheduleOrbFade];
    }
}
/// 检测间隔（小时），0 = 手动。跟 LCOrbitUpdateSettingsVC 写的是同一个键。
static NSInteger FMUpdateIntervalHours(void) {
    id v=[HostDefaults() objectForKey:Pref(@"updateCheckIntervalHours")];
    return [v respondsToSelector:@selector(integerValue)]?[v integerValue]:6;
}
- (void)syncAutomaticUpdateTimer {
    if(!BoolPref(@"autoCheckUpdate",YES) || FMUpdateIntervalHours()<=0) {
        [self.orbUpdateTimer invalidate];
        self.orbUpdateTimer=nil;
        return;
    }
    NSTimeInterval interval=MIN(FMUpdateRetryInterval,(NSTimeInterval)FMUpdateIntervalHours()*3600);
    if(self.orbUpdateTimer && fabs(self.orbUpdateTimer.timeInterval-interval)<1) return;
    [self.orbUpdateTimer invalidate];
    self.orbUpdateTimer=nil;
    __weak typeof(self) weakSelf=self;
    self.orbUpdateTimer=[NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkOrbUpdateIfNeeded];
    }];
}
- (void)checkOrbUpdateIfNeeded {
    [self syncAutomaticUpdateTimer];
    if(!BoolPref(@"autoCheckUpdate",YES)) {
        if(self.orbUpdateAvailable) {
            self.orbUpdateAvailable=NO;
            [self applyOrbUpdateIndicator];
        }
        return;
    }
    if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    if(FMHostUI() && FMUpdateIntervalHours()>0)
        [LCOrbitUpdateEngine checkIfDueWithTrigger:@"foreground" progress:nil completion:nil];
    if(self.orbUpdateChecking || !self.window) return;
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSString *saved=[defaults stringForKey:FMUpdateCacheVersion];
    BOOL wasAvailable=FMVersionCompare(saved?:@"",FM_MENU_VERSION)==NSOrderedDescending;
    if(self.orbUpdateAvailable!=wasAvailable) {
        self.orbUpdateAvailable=wasAvailable;
        [self applyOrbUpdateIndicator];
    }
    // 自动检测间隔跟设置页「检测间隔」同一个键（小时，0=手动）。
    NSInteger intervalHours=FMUpdateIntervalHours();
    if(intervalHours<=0) return;
    NSTimeInterval interval=(NSTimeInterval)intervalHours*3600;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    NSTimeInterval last=[defaults doubleForKey:FMUpdateCacheTime];
    NSTimeInterval success=[defaults doubleForKey:FMUpdateCacheSuccess];
    if(last>0 && now>=last && now-last<(success>=last?interval:MIN(interval,FMUpdateRetryInterval))) return;
    self.orbUpdateChecking=YES;
    [defaults setDouble:now forKey:FMUpdateCacheTime];
    __weak typeof(self) weakSelf=self;
    FMFetchUpdateRelease(12,^(NSDictionary *release,NSError *error,NSUInteger sequence) {
        dispatch_async(dispatch_get_main_queue(), ^{
            FMManager *owner=weakSelf;
            owner.orbUpdateChecking=NO;
            if(!BoolPref(@"autoCheckUpdate",YES)) return;
            if(!release) return; // failures never clear a known update
            NSDictionary *accepted=FMCacheUpdateRelease(release,sequence);
            if(!owner) return;
            BOOL available=[LCOrbitUpdateRelease isNewerRelease:accepted thanVersion:FM_MENU_VERSION];
            if(owner.orbUpdateAvailable!=available) {
                owner.orbUpdateAvailable=available;
                [owner applyOrbUpdateIndicator];
            }
        });
    });
}

- (void)scheduleOrbFade {
    [self.orbFadeTimer invalidate];
    FMBeginPreferenceSnapshot();
    @try {
        // 宠物形态的透明度/靠边隐藏由宠物状态机负责，不套用微珠的自动淡化。
        if(LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) return;
        BOOL redEnabled=BoolPref(@"autoCheckUpdate",YES) && BoolPref(@"redBreathingLight",YES);
        BOOL redPulse=redEnabled && self.orbUpdateAvailable;
        if(!BoolPref(@"idleFade",YES) || redPulse) return;
        if(self.isOpen || !self.orb) return;
        __weak typeof(self) weakSelf=self;
        self.orbFadeTimer=[NSTimer scheduledTimerWithTimeInterval:FMOrbStyleValue(@"fadeDelay") repeats:NO block:^(NSTimer * _Nonnull timer) {
            [weakSelf fadeOrb];
        }];
    } @finally {
        FMEndPreferenceSnapshot();
    }
}
- (void)cancelOrbFade {
    [self.orbFadeTimer invalidate];
    self.orbFadeTimer=nil;
}
- (void)fadeOrb {
    if(LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) return;
    BOOL redEnabled=BoolPref(@"autoCheckUpdate",YES) && BoolPref(@"redBreathingLight",YES);
    BOOL redPulse=redEnabled && self.orbUpdateAvailable;
    if(_morphActive || self.isOpen || !self.orb || self.orbFaded || redPulse) return;
    self.orbFaded=YES;
    if(self.orbUpdateLine) {
        [self.orbUpdateLine.layer removeAnimationForKey:@"fm.update.red-breath"];
        FMApplyOrbLineRest(self.orbUpdateLine);
        self.orbUpdateLine.alpha=1;
    }
    [UIView animateWithDuration:0.45 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{
        self.orb.alpha=FMOrbStyleValue(@"fadedOpacity");
    } completion:nil];
}
- (void)wakeOrb {
    if(!self.orb || self.isOpen || _morphActive || self.beadPet) return;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    BOOL wasFaded = self.orbFaded || self.orb.alpha < (self.orbNormalAlpha?:0.72) - 0.05;
    if(!wasFaded && now-_lastWakeAt<0.35 && now>=_lastWakeAt) return;
    _lastWakeAt=now;
    FMBeginPreferenceSnapshot();
    @try {
        [self cancelOrbFade];
        if(wasFaded) {
            self.orbFaded=NO;
            [UIView animateWithDuration:0.20 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction animations:^{
                self.orb.alpha=self.orbNormalAlpha?:0.72;
            } completion:nil];
            [self applyOrbUpdateIndicator];
        }
        if(BoolPref(@"idleFade",YES)) {
            [self scheduleOrbFade];
        }
    } @finally {
        FMEndPreferenceSnapshot();
    }
}

- (void)petOverviewChanged:(NSNotification *)notification {
    UIWindow *overview=notification.object;
    if(![overview.accessibilityIdentifier isEqual:@"orbit.task.overview"] ||
       overview.windowScene!=self.window.windowScene) return;
    if([notification.name isEqual:UIWindowDidBecomeVisibleNotification]) self.petOverviewWindow=overview;
    else if(self.petOverviewWindow==overview) self.petOverviewWindow=nil;
    [self syncPetMenu];
}
- (void)syncPetMenu {
    if(!self.beadPet) return;
    BOOL presented=self.isOpen || self.petOverviewWindow!=nil;
    self.orb.userInteractionEnabled=!presented;
    self.orb.accessibilityElementsHidden=presented;
    self.beadPet.menuPresented=presented;
}
- (void)drawOrb {
    if(_isPanning || _morphActive) return;
    [self cancelOrbFade];
    if(self.beadPet && self.orb && self.orb.superview==self.overlayView &&
       LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) {
        self.beadPet.onLeft=self.left;
        [self syncPetMenu];
        [self applyOrbUpdateIndicator];
        return;
    }
    for(UIView *sub in [self.overlayView.subviews copy]) {
        if([sub isKindOfClass:[FMHitButton class]] || sub.tag==9200 || sub==self.orb) {
            [sub removeFromSuperview];
        }
    }
    self.orb=nil;
    // 宠物形态（侧边栏选「宠物」）走 LCUpdateChecker 的桌面宠物逻辑：
    // 宠物本身就是那个悬浮对象，不画胶囊外壳/侧栏把手/边线。
    BOOL petForm=LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead;
    CGRect f=[self orbFrame];
    FMHitButton *button=[FMHitButton buttonWithType:UIButtonTypeCustom];
    button.tag=9200;
    button.docksLeft=self.left;
    button.frame=f;
    UIView *bead=nil;
    if(petForm) {
        button.backgroundColor=UIColor.clearColor;
        button.layer.shadowOpacity=0;
        button.clipsToBounds=NO;
        LCOrbitPetBeadView *pet=[[LCOrbitPetBeadView alloc] initWithFrame:button.bounds
                                                                placement:LCOrbitPetPlacementBead];
        pet.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        pet.onLeft=self.left;
        pet.selfUpdateAvailable=self.orbUpdateAvailable;
        FMConnectPetMotion(pet,button);
        button.pet=pet;
        [button addSubview:pet];
        self.beadPet=pet;
        self.orbUpdateLine=nil;
    } else {
    button.layer.shadowColor=FMAccent().CGColor;
    button.layer.shadowOpacity=.24;button.layer.shadowRadius=6;
    button.layer.shadowOffset=CGSizeMake(0,1);
    FMAddOrbBackdrop(button,self.left);
    bead=[self glass:button.bounds radius:f.size.width*.5 strong:NO];
    FMApplySideNotch(bead,button.layer,self.left,YES,YES);
    FMAddOrbCapsule(bead,self.left);
    for(CALayer *layer in bead.layer.sublayers)
        if([layer isKindOfClass:CAShapeLayer.class]) layer.name=@"fm.orb.rim";
    bead.userInteractionEnabled=NO;
    bead.tag=9202;
    [button addSubview:bead];
    self.beadPet=[self addPetToBead:bead left:self.left];
    self.beadPet.hidden=self.isOpen;
    UIView *orbLine=FMOrbLine(button.bounds, self.left);
    [bead addSubview:orbLine];
    self.orbUpdateLine=orbLine;
    }
    BOOL redEnabled=BoolPref(@"autoCheckUpdate",YES) && BoolPref(@"redBreathingLight",YES);
    BOOL blueEnabled=BoolPref(@"blueBreathingLight",NO);
    BOOL redPulse = redEnabled && self.orbUpdateAvailable;
    BOOL bluePulse = blueEnabled && !redPulse;
    UIView *line=self.orbUpdateLine;
    if((redPulse || bluePulse) && line) {
        FMApplyOrbLineAnimation(line, redPulse, bluePulse);
    }
    CGFloat alpha=BoolPref([@"override." stringByAppendingString:GuestID()],NO)?
        FloatPref([@"appAlpha." stringByAppendingString:GuestID()],FloatPref(@"idleAlpha",.72)):
        FloatPref(@"idleAlpha",.72);
    // 宠物形态的透明度由宠物自己的「靠边后透明度」状态机控制，外壳不参与淡化。
    self.orbNormalAlpha=petForm?1.0:Clamp(alpha,.25,1);
    self.orbFaded=NO;
    button.alpha=self.isOpen && !petForm?0:(redPulse?1:self.orbNormalAlpha);
    button.userInteractionEnabled=!self.isOpen;
    button.accessibilityElementsHidden=self.isOpen;
    button.accessibilityLabel=petForm?@"LC 桌面宠物":@"LC 悬浮菜单";
    button.accessibilityHint=petForm?@"轻触展开菜单，拖动移动，贴边时按住探头，长按进入微珠设置":@"轻触展开，拖动移动，长按进入菜单设置";
    button.accessibilityTraits=UIAccessibilityTraitButton;
    if(!petForm) [button addTarget:self action:@selector(wakeOrb) forControlEvents:UIControlEventTouchDown];
    if(petForm) {
        [button addTarget:self action:@selector(tapPet:event:) forControlEvents:UIControlEventTouchUpInside];
    } else if(BoolPref([@"override." stringByAppendingString:GuestID()],NO) &&
       BoolPref([@"doubleTap." stringByAppendingString:GuestID()],NO)) {
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle)];
        tap.numberOfTapsRequired=2;[button addGestureRecognizer:tap];
    } else [button addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(hold:)];
    hold.minimumPressDuration=.55;
    if(petForm) {
        hold.delegate=self;
        hold.minimumPressDuration=.22;
        hold.allowableMovement=12;
        if(@available(iOS 13.4,*)) {
            [button addGestureRecognizer:[[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(hoverPet:)]];
        }
    }
    [button addGestureRecognizer:hold];
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
    pan.delaysTouchesBegan = NO;
    pan.delaysTouchesEnded = NO;
    pan.cancelsTouchesInView = YES;
    [button addGestureRecognizer:pan];
    [self.overlayView addSubview:button];
    self.orb=button;
    [self syncPetMenu];
    [self applyOrbUpdateIndicator];
}
- (void)tapPet:(UIButton *)sender event:(UIEvent *)event {
    if(sender!=self.orb || !self.beadPet || self.beadPet.dragging || _morphActive) return;
    UITouch *touch=[event touchesForView:sender].anyObject;
    CGPoint point=touch?[touch locationInView:sender]:CGPointMake(CGRectGetMidX(sender.bounds),CGRectGetMidY(sender.bounds));
    if([self.beadPet activatePetAtPoint:point]) [self toggle];
}
- (void)hoverPet:(UIHoverGestureRecognizer *)gesture API_AVAILABLE(ios(13.4)) {
    if(gesture.view!=self.orb || gesture.state==UIGestureRecognizerStateChanged) return;
    [self.beadPet setPeekHeld:gesture.state==UIGestureRecognizerStateBegan];
}
- (void)hold:(UILongPressGestureRecognizer *)gesture {
    if(gesture.view==self.orb && self.beadPet.usesThemeMotion) {
        if(gesture.state==UIGestureRecognizerStateBegan) {
            [self.beadPet setPeekHeld:YES];
            NSUInteger generation=++_petHoldGeneration;
            __weak typeof(self) weakSelf=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.33*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                __strong typeof(weakSelf) self=weakSelf;
                if(!self || generation!=self->_petHoldGeneration || gesture.view!=self.orb ||
                   !self.orb.window || self.beadPet.dragging || self.beadPet.menuPresented ||
                   (gesture.state!=UIGestureRecognizerStateBegan && gesture.state!=UIGestureRecognizerStateChanged)) return;
                [self.beadPet setPeekHeld:NO];
                FMHaptic(UIImpactFeedbackStyleMedium,.55);
                [self openSettings];
            });
        } else if(gesture.state!=UIGestureRecognizerStateChanged) {
            _petHoldGeneration++;
            [self.beadPet setPeekHeld:NO];
        }
        return;
    }
    if(gesture.state!=UIGestureRecognizerStateBegan) return;
    FMHaptic(UIImpactFeedbackStyleMedium,.55);
    FMLog(@"settings-gesture",@"orb-long-press");
    [self openSettings];
}
- (void)holdPanel:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state!=UIGestureRecognizerStateBegan) return;
    FMHaptic(UIImpactFeedbackStyleMedium,.55);
    FMLog(@"settings-gesture",@"panel-long-press");
    [self openSettings];
}
- (void)draw {
    FMBeginPreferenceSnapshot();
    @try {
    if(!self.window) return;
    // A scene detached mid-flight leaves a morph with no drawer to animate.
    if(_morphActive && !self.panel) [self endDrawerMorph];
    // A drag or settle owns the bead and the drawer; redraw when it is done.
    if(_morphActive) { _drawDeferred=YES; return; }
    if(_isPanning) return;
    if(self.settingsWindow) { [self updateSettingsContent]; return; }
    BOOL visible=[LCOrbitMultitask shouldShowFloatingMenu];
    [self.orbitContext.overlays setModule:@"FloatingMenu" visible:visible];
    if(!visible) {
        self.isOpen=NO;
        [self removePanel];
        [self.orb removeFromSuperview];self.orb=nil;
        return;
    }
    if(self.isOpen && [self.page isEqualToString:@"apps"] && [self usesAdaptiveDrawer]) {
        [self presentAdaptiveDrawer];
        return;
    }
    [self removePanel];
    [self drawOrb];
    if(self.isOpen) {
        [self buildPanel];
        // A transient scene with no panel space must keep a usable edge tab.
        if(!self.panel) {
            self.isOpen=NO;
            [self drawOrb];
        }
        [self.overlayView bringSubviewToFront:self.orb];
    }
    } @finally { FMEndPreferenceSnapshot(); }
}

static CGFloat FMDropletPullDistance(CGFloat inward,CGFloat scale) {
    CGFloat pull=MAX(0,inward);
    if(pull>28) pull=28+(pull-28)/(1+(pull-28)/48);
    return MIN(pull,52*scale);
}
- (void)stopDropletPull {
    [_dropletPullLink invalidate];
    _dropletPullLink=nil;
    _dropletReleasePending=NO;_dropletReleaseFrames=0;
    if(!_isPanning) _panPreferences=nil;
}
- (void)cancelDropletInteraction {
    if(!_dropletPullLink && !_dropletReleasePending) return;
    _isPanning=NO;
    [self restoreDropletToOriginalAnimated:NO];
    _panOrb=nil;
}
// Raw touch callbacks only save the latest position after the first frame.
// Rebuilding native-glass masks more often than the display cannot show more motion.
- (void)updateDropletPull:(CGFloat)pull offsetY:(CGFloat)offsetY {
    _dropletPullTarget=pull;_dropletOffsetTarget=offsetY;
    if(_dropletPullLink) return;
    [self applyDropletPull:pull offsetY:offsetY];
    _dropletPullShown=pull;_dropletOffsetShown=offsetY;
    if(pull<=0) return;
    _dropletPullLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(dropletPullFrame:)];
    [_dropletPullLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)dropletPullFrame:(CADisplayLink *)link {
    if(link && link!=_dropletPullLink) return;
    if(self.orb!=_panOrb || !self.window || self.settingsWindow || self.isOpen ||
       (!_isPanning && !_dropletReleasePending)) {
        [self stopDropletPull];
        return;
    }
    FMBeginPreferenceSnapshotUsingValues(_panPreferences);
    @try {
        if(_dropletPullTarget!=_dropletPullShown || _dropletOffsetTarget!=_dropletOffsetShown) {
            [self applyDropletPull:_dropletPullTarget offsetY:_dropletOffsetTarget];
            _dropletPullShown=_dropletPullTarget;_dropletOffsetShown=_dropletOffsetTarget;
        }
        // The first tick follows the final path's commit; one displayed frame
        // separates it from the next tick's menu build, including Began -> Ended flicks.
        if(_dropletReleasePending && ++_dropletReleaseFrames>=2) {
            [self stopDropletPull];
            [self openDrawerFromDroplet];
        }
    } @finally { FMEndPreferenceSnapshot(); }
}
// The 1.0.13 pull stretches just the handle; the drawer waits for release.
- (void)applyDropletPull:(CGFloat)pull offsetY:(CGFloat)offsetY {
    CGRect frame=_panOriginalOrbFrame;
    frame.size.width+=pull*.4;
    frame.origin.x=_panOriginalLeft?0:CGRectGetWidth(self.window.bounds)-frame.size.width;
    frame.origin.y+=offsetY;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.orb.frame=frame;
    UIView *glass=[self.orb viewWithTag:9202];
    glass.frame=self.orb.bounds;
    UIBezierPath *path=FMDropletPath(self.orb.bounds,_panOriginalLeft,pull,52*FMOrbScale());
    FMApplyOrbOutline(self.orb,path);
    FMLayoutOrbCapsule(glass,self.left);
    // The rounded head, rather than the original docked capsule, supplies the fill while pulled.
    for(CALayer *layer in glass.layer.sublayers)
        if([layer.name isEqualToString:@"fm.orb.capsule"]) layer.opacity=1-Clamp(pull/(14*FMOrbScale()),0,1);
    self.orbUpdateLine.hidden=pull>.01; // nil-safe: nil 消息发送不出事
    FMLayoutOrbBackdrop(self.orb,self.left);
    [self.orb viewWithTag:9204].alpha=1-Clamp(pull/(52*FMOrbScale())*1.6,0,1);
    [CATransaction commit];
}
- (void)restoreDropletToOriginalAnimated:(BOOL)animated {
    [self stopDropletPull];
    if(_dropletPanelPrepared) [self removePanel];
    if(!self.orb) return;
    UIButton *dragged=self.orb;
    UIView *glass=[dragged viewWithTag:9202];
    CGRect target=_panOriginalOrbFrame;
    UIBezierPath *path=FMDropletPath((CGRect){CGPointZero,target.size},_panOriginalLeft,0,52*FMOrbScale());
    BOOL animate=animated && FMPopMode()!=2 && !UIAccessibilityIsReduceMotionEnabled();
    // Read the presentation paths before installing the final model geometry.
    NSMutableArray<NSArray *> *paths=[NSMutableArray array];
    CAShapeLayer *mask=(CAShapeLayer *)glass.layer.mask;
    if([mask isKindOfClass:CAShapeLayer.class]) [paths addObject:@[mask,@"path"]];
    for(CALayer *layer in glass.layer.sublayers)
        if([layer.name isEqualToString:@"fm.orb.rim"] && [layer isKindOfClass:CAShapeLayer.class])
            [paths addObject:@[layer,@"path"]];
    [paths addObject:@[dragged.layer,@"shadowPath"]];
    for(NSArray *entry in paths) {
        CALayer *layer=entry[0];NSString *key=entry[1];
        id from=[layer.presentationLayer?:layer valueForKey:key];
        [layer removeAnimationForKey:@"fm.droplet.return"];
        if(animate && from) {
            CABasicAnimation *animation=[CABasicAnimation animationWithKeyPath:key];
            animation.fromValue=from;animation.toValue=(__bridge id)path.CGPath;
            animation.duration=.26;
            animation.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [layer addAnimation:animation forKey:@"fm.droplet.return"];
        }
    }
    void (^restore)(void)=^{
        dragged.frame=target;
        [self applyDropletPull:0 offsetY:0];
    };
    if(animate) [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.75 initialSpringVelocity:.4
        options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
        animations:restore completion:^(BOOL finished) {
            if(finished && self.orb==dragged) [self scheduleOrbFade];
        }];
    else {restore();[self scheduleOrbFade];}
}

/// 宠物形态的拖拽动作，照 LCUpdateChecker 的 dragFloat: 逐项搬：
/// 拖起放大 1.14 并按速度倾斜，松手按甩动方向预测落边、弹簧吸附到边缘，
/// 位置写回 onLeft/orbY。
- (void)panPet:(UIPanGestureRecognizer *)g {
    UIButton *v=self.orb;
    UIView *w=self.overlayView;
    if(!v || !w) return;
    if(g.state==UIGestureRecognizerStateBegan) {
        [self cancelOrbFade];
        self.orbFaded=NO;
        _isPanning=YES;
        _panStartPoint=v.layer.presentationLayer ? v.layer.presentationLayer.position : v.center;
        _panOrb=v;
        [v.layer removeAllAnimations];
        v.center=_panStartPoint;
        self.beadPet.dragging=YES;
        [self.beadPet.layer removeAnimationForKey:@"opacity"];
        [UIView animateWithDuration:0.18 animations:^{
            v.alpha=1;
            v.transform=CGAffineTransformMakeScale(1.14,1.14);
        }];
    } else if(g.state==UIGestureRecognizerStateChanged) {
        CGPoint t=[g translationInView:self.overlayView];
        // LCUC：起始中心 + 总位移直接跟手，不做增量累积。
        CGFloat x=Clamp(_panStartPoint.x+t.x,CGRectGetMinX(w.bounds)+10,CGRectGetMaxX(w.bounds)-10);
        CGFloat y=Clamp(_panStartPoint.y+t.y,CGRectGetMinY(w.bounds)+50,CGRectGetMaxY(w.bounds)-50);
        v.center=CGPointMake(x,y);
        CGFloat tilt=Clamp([g velocityInView:w].x/2600.0,-0.22,0.22);
        v.transform=CGAffineTransformRotate(CGAffineTransformMakeScale(1.14,1.14),tilt);
    } else if(g.state==UIGestureRecognizerStateEnded ||
              g.state==UIGestureRecognizerStateCancelled ||
              g.state==UIGestureRecognizerStateFailed) {
        _isPanning=NO;
        CGPoint vel=[g velocityInView:w];
        // 按甩动方向预测落边（LCUC 的 projected = center.x + vel.x*0.18）
        CGFloat projected=v.center.x+vel.x*0.18;
        self.left=projected<CGRectGetMidX(w.bounds);
        ((FMHitButton *)v).docksLeft=self.left;
        self.beadPet.onLeft=self.left;
        self.beadPet.dragging=NO;
        CGFloat sz=v.bounds.size.width;
        CGFloat targetX=FMPetCenterX(w,LCOrbitPetPositionVisible,self.left,sz);
        CGFloat targetY=FMPetCenterY(w,sz,v.center.y);
        CGFloat dist=MAX(fabs(targetX-v.center.x),1);
        CGFloat springVel=MIN(MAX(fabs(vel.x)/dist,0),2);
        CGPoint target=CGPointMake(targetX,targetY);
        self.orbY=Clamp((targetY-CGRectGetMinY(w.bounds))/w.bounds.size.height,.1,.9);
        FMSetPrefs(@{@"onLeft":@(self.left), @"orbY":@(self.orbY)});
        [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.75
            initialSpringVelocity:springVel
            options:UIViewAnimationOptionCurveEaseOut|UIViewAnimationOptionBeginFromCurrentState
            animations:^{
                v.center=target; v.transform=CGAffineTransformIdentity; v.alpha=1;
            } completion:^(BOOL fin){ [self scheduleOrbFade]; }];
    }
}

- (void)pan:(UIPanGestureRecognizer *)g {
    if(self.beadPet.usesThemeMotion && g.view==self.orb) {
        if(g.state==UIGestureRecognizerStateBegan) _petHoldGeneration++;
        _isPanning=g.state==UIGestureRecognizerStateBegan || g.state==UIGestureRecognizerStateChanged;
        [self.beadPet handlePetPan:g];
        if(!_isPanning && self.overlayView.bounds.size.height>0) {
            self.left=self.beadPet.onLeft;
            ((FMHitButton *)self.orb).docksLeft=self.left;
            self.orbY=Clamp((self.orb.center.y-CGRectGetMinY(self.overlayView.bounds))/self.overlayView.bounds.size.height,.1,.9);
            FMSetPrefs(@{@"onLeft":@(self.left), @"orbY":@(self.orbY)});
        }
        return;
    }
    if(LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) { [self panPet:g]; return; }
    self.beadPet.dragging=g.state==UIGestureRecognizerStateBegan || g.state==UIGestureRecognizerStateChanged;
    // A gesture uses one configuration copy; raw touch events must not parse
    // the configuration file. Other UI events still take their own snapshots.
    if(g.state==UIGestureRecognizerStateBegan) _panPreferences=nil;
    FMBeginPreferenceSnapshotUsingValues(_panPreferences);
    @try {
    CGPoint p=[g locationInView:self.overlayView];
    if(g.state!=UIGestureRecognizerStateBegan && self.orb!=_panOrb) {
        _isPanning=NO;
        [self stopDropletPull];
        return;
    }
    if(g.state==UIGestureRecognizerStateBegan) {
        if(_dropletReleasePending) [self restoreDropletToOriginalAnimated:NO];
        [self stopDropletPull];
        // Grabbing the bead again while a let-go pull is still springing back
        // lets that finish at once, so this drag starts from the docked bead.
        if(_morphActive) [self completeDrawerMorphNow];
        _isPanning=YES;
        _panOrb=self.orb;
        _panPreferences=FMSnapshot.values;
        // With Reduce Motion nothing follows the finger: a long enough pull
        // opens the drawer once it is let go.
        BOOL capsule=FMOrbHandleIsCapsule();
        BOOL adaptive=[self usesAdaptiveDrawer];
        BOOL petForm=LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead;
        _panUsesDroplet=!petForm && !adaptive && !capsule && BoolPref(@"orbDropletPull",NO) && !UIAccessibilityIsReduceMotionEnabled();
        _panUsesMorph=!petForm && !adaptive && capsule && !UIAccessibilityIsReduceMotionEnabled();
        [self.orb.layer removeAllAnimations];
        UIView *glass=[self.orb viewWithTag:9202];
        [glass.layer.mask removeAnimationForKey:@"fm.droplet.return"];
        for(CALayer *layer in glass.layer.sublayers) [layer removeAnimationForKey:@"fm.droplet.return"];
        CGPoint translation=[g translationInView:self.overlayView];
        _panStartPoint=CGPointMake(p.x-translation.x,p.y-translation.y);
        _panOriginalCenter=self.orb.center;
        _panOriginalOrbFrame=self.orb.frame;
        _panOriginalLeft=self.left;
        _panMaxInwardDist=0;
        _panMaxVerticalDist=0;
        _panIsRepositioning=NO;
        _panRepositionStyled=NO;
        _panIsInwardPull=NO;
        [self cancelOrbFade];
        self.orbFaded=NO;
        self.orb.alpha=1;
    }
    if(g.state==UIGestureRecognizerStateBegan || g.state==UIGestureRecognizerStateChanged) {
        _isPanning=YES;
        [self cancelOrbFade];
        self.orbFaded=NO;
        self.orb.alpha=1;
        
        CGFloat inwardDist = _panOriginalLeft ? (p.x - _panStartPoint.x) : (_panStartPoint.x - p.x);
        CGFloat verticalDist = fabs(p.y - _panStartPoint.y);
        if(inwardDist > _panMaxInwardDist) _panMaxInwardDist = inwardDist;
        if(verticalDist > _panMaxVerticalDist) _panMaxVerticalDist = verticalDist;
        
        // 模式判定（将向内拉出与沿边缘上下滑动明确分离）：
        if(!_panIsRepositioning && !_panIsInwardPull) {
            int intent=FMBeadPanIntent(inwardDist,verticalDist);
            // The reposition branch below owns the compact moving capsule.
            if(intent==FMBeadPanMove) _panIsRepositioning = YES;
            else if(intent==FMBeadPanPull) _panIsInwardPull = YES;
        }
        
        // 在向内拉出过程中，若用户大幅垂直滑动，平滑切换为换位
        if(_panIsInwardPull && !_panIsRepositioning) {
            if(verticalDist > 38.0 && verticalDist > inwardDist * 1.4) {
                _panIsRepositioning = YES;
                _panIsInwardPull = NO;
            }
        }
        
        if(_panIsRepositioning) {
            // === 换位模式：自由平移，毫秒级跟手 ===
            CGFloat w=self.window.bounds.size.width,h=self.window.bounds.size.height;
            BOOL petForm=LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead;
            // Off the wall the handle is a free pill: the capsule outline, in either style.
            FMHandleMetrics pill=FMOrbHandleMetrics(YES);
            CGFloat orbW=petForm?(CGFloat)LCOrbitClampPetSize((NSInteger)lround(FloatPref(@"petSize",85))):FMHandleFrameSize(pill).width;
            CGFloat orbH=petForm?orbW:FMHandleFrameSize(pill).height;
            UIEdgeInsets safe=self.window.safeAreaInsets;
            CGFloat minX=orbW*.5,maxX=MAX(minX,w-orbW*.5);
            CGFloat minY=MAX(60,safe.top+6)+orbH/2;
            CGFloat maxY=MAX(minY,h-MAX(36,safe.bottom+8)-orbH/2);
            if(!_panRepositionStyled) {
                [self stopDropletPull];
                if(_dropletPanelPrepared) [self removePanel];
                // A pull that turned into a slide drops the drawer it had started.
                if(_morphActive) [self abortDrawerMorph];
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                self.orb.bounds=CGRectMake(0,0,orbW,orbH);
                [self.orb viewWithTag:9204].alpha=0;
                if(!petForm) {
                    UIView *bead=[self.orb viewWithTag:9202];
                    bead.frame=self.orb.bounds;
                    FMApplyOrbOutline(self.orb,FMNotchFamilyPath(FMHandleNotchParams(pill,1,0,0)));
                    // Keep the raised fill aligned with the pill.
                    FMLayoutOrbCapsule(bead, self.left);
                    for(CALayer *layer in bead.layer.sublayers)
                        if([layer.name isEqualToString:@"fm.orb.capsule"]) layer.opacity=1;
                    self.orbUpdateLine.hidden=NO;
                    CGFloat scale=FMOrbScale();
                    CGFloat beadReach=FMOrbStyleValue(@"orbHandleReach")*scale;
                    CGFloat baseGap=!FMOrbHandleIsCapsule() ? FMOrbStyleValue(@"orbDropletBase")*scale : 0;
                    CGFloat centerX=self.left ? (baseGap + beadReach*.5) : (beadReach*.5);
                    self.orbUpdateLine.center=CGPointMake(centerX,orbH*.5);
                    [self.orb viewWithTag:9204].alpha=0;
                }
                [CATransaction commit];
                _panRepositionStyled=YES;
            }
            self.orb.center=CGPointMake(Clamp(p.x,minX,maxX),Clamp(p.y,minY,maxY));
            
        } else if(_panUsesDroplet) {
            CGFloat pull=FMDropletPullDistance(inwardDist,FMOrbScale());
            if(_panIsInwardPull || _dropletPullLink)
                [self updateDropletPull:pull offsetY:(p.y-_panStartPoint.y)*.14];
            // No haptic while the pull crosses the trigger distance: the drawer has not
            // opened yet, and buzzing here as well as on release reads as two taps.
        } else if(_panUsesMorph && (_morphActive || (_panIsInwardPull && [self beginDrawerDragFromBead]))) {
            // === 抽屉从微珠里长出来，内侧边与手指一比一 ===
            [self applyMorphProgress:FMRubberProgress(inwardDist/_morphTravel)];
        } else if(_panUsesMorph && !_panIsInwardPull) {
            // Not pulling inward yet: the bead stays exactly where it is.
        } else {
            // No drawer follows the finger (Reduce Motion, or none could be built):
            // the pull is judged when the finger lifts.
            _panUsesMorph=NO;
        }
    } else if(g.state==UIGestureRecognizerStateEnded) {
        _isPanning=NO;
        CGPoint v = CGPointZero;
        @try {
            v = [g velocityInView:self.overlayView];
        } @catch(id e) {}
        CGFloat inwardV = _panOriginalLeft ? v.x : -v.x;
        CGFloat finalVerticalDist = fabs(p.y - _panStartPoint.y);
        CGFloat finalTotalDist = hypot(p.x - _panStartPoint.x, p.y - _panStartPoint.y);
        
        if(_panIsRepositioning) {
            // === 移动位置模式：吸附最近边缘并持久化 ===
            self.left=self.orb.center.x<self.window.bounds.size.width*.5;
            ((FMHitButton *)self.orb).docksLeft=self.left;
            self.orbY=Clamp(self.orb.center.y/self.window.bounds.size.height,.1,.9);
            FMSetPrefs(@{@"onLeft":@(self.left), @"orbY":@(self.orbY)});
            if(UIAccessibilityIsReduceMotionEnabled()) {
                [self drawOrb];
            } else {
                UIButton *dragged=self.orb;
                CGPoint destination=CGPointMake(CGRectGetMidX([self orbFrame]),
                                                CGRectGetMidY([self orbFrame]));
                [UIView animateWithDuration:FMOrbStyleValue(@"orbSnapDuration") delay:0 usingSpringWithDamping:FMOrbStyleValue(@"orbSnapDamping")
                    initialSpringVelocity:.25 options:UIViewAnimationOptionBeginFromCurrentState
                    animations:^{dragged.center=destination;}
                    completion:^(BOOL finished){
                        if(!finished || self.orb!=dragged) return;
                        UIView *capsule=[dragged snapshotViewAfterScreenUpdates:NO];
                        capsule.frame=dragged.frame;capsule.userInteractionEnabled=NO;
                        [self.overlayView addSubview:capsule];
                        [self drawOrb];
                        UIButton *docked=self.orb;
                        CGFloat alpha=docked.alpha;docked.alpha=0;
                        [UIView animateWithDuration:FMOrbStyleValue(@"orbSnapDuration")*.8
                            delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction
                            animations:^{capsule.alpha=0;docked.alpha=alpha;}
                            completion:^(BOOL done){[capsule removeFromSuperview];}];
                    }];
            }
        } else if(_panUsesDroplet) {
            CGFloat inward=_panOriginalLeft?p.x-_panStartPoint.x:_panStartPoint.x-p.x;
            CGFloat pull=FMDropletPullDistance(inward,FMOrbScale());
            BOOL tap=finalTotalDist<6 && _panMaxInwardDist<6 && _panMaxVerticalDist<6;
            BOOL open=pull>=36*FMOrbScale() || (inwardV>180 && inward>0 && finalVerticalDist<60) || tap;
            if(open) {
                if(pull>0 && !tap) {
                    [self updateDropletPull:pull offsetY:(p.y-_panStartPoint.y)*.14];
                    // Always flush the precise release endpoint, even if input
                    // arrived between display ticks or omitted Changed entirely.
                    [self applyDropletPull:pull offsetY:_dropletOffsetTarget];
                    _dropletPullShown=pull;_dropletOffsetShown=_dropletOffsetTarget;
                    _dropletReleasePending=YES;_dropletReleaseFrames=0;
                } else [self openDrawerFromDroplet];
            } else [self restoreDropletToOriginalAnimated:YES];
        } else if(_morphActive && _morphDragging) {
            // === 抽屉跟手松开：拉得够远、或甩得够快就展开，否则收回 ===
            CGFloat pulled=_panOriginalLeft?(p.x-_panStartPoint.x):(_panStartPoint.x-p.x);
            // The drawer only follows a pull of several points, so letting go near where the finger
            // started means it was pulled back: that closes it, it is not a tap.
            BOOL open=FMDrawerShouldOpenAfterPull(pulled,_morphCommit,inwardV,finalVerticalDist,CGFLOAT_MAX);
            if(open) [self commitDrawerOpen];
            [self settleDrawerMorphOpen:open velocity:inwardV/_morphTravel];
        } else {
            // === 没有抽屉跟手（减少动态效果，或抽屉造不出来）：按松手时的拉动距离判断 ===
            CGFloat pulled=_panOriginalLeft?(p.x-_panStartPoint.x):(_panStartPoint.x-p.x);
            if(FMDrawerShouldOpenAfterPull(pulled,FMQuietPullDistance(FMOrbScale()),inwardV,finalVerticalDist,finalTotalDist)) {
                if(!self.isOpen) {
                    if(_dropletPanelPrepared) [self openDrawerFromDroplet];
                    else [self toggle];
                }
            } else {
                if(_dropletPanelPrepared) [self removePanel];
                // 微珠没有动过，只恢复自动淡化
                [self scheduleOrbFade];
            }
        }
    } else if(g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        _isPanning=NO;
        if(_panIsRepositioning) [self drawOrb];
        else if(_panUsesDroplet) [self restoreDropletToOriginalAnimated:NO];
        else if(_morphActive && _morphDragging) [self settleDrawerMorphOpen:NO velocity:0];
        else {
            if(_dropletPanelPrepared) [self removePanel];
            [self scheduleOrbFade];
        }
    }
    } @finally {
        _panPreferences=(_isPanning || _dropletReleasePending)?FMSnapshot.values:nil;
        FMEndPreferenceSnapshot();
    }
}
- (void)announceDrawerState {
    FMLog(self.isOpen?@"menu-open":@"menu-close",nil);
    [self.orbitContext.events publish:@"orbit.floatingMenu.visibility"
                          payload:@{@"open":@(self.isOpen),@"guestID":GuestID()}];
    FMHaptic(UIImpactFeedbackStyleRigid,.45);
}
// A pull that was let go far enough: the state flips now, the spring finishes.
// The fading bead must not be grabbable again while the drawer comes out (the
// gesture that pulled it has already ended, so this cannot cancel it).
- (void)commitDrawerOpen {
    self.isOpen=YES;
    self.orb.userInteractionEnabled=NO;
    [self announceDrawerState];
}
- (void)commitDrawerClose {
    [self persistAppsScroll];
    self.isOpen=NO;
    [self announceDrawerState];
    self.orbFaded=NO;
    [self scheduleOrbFade];
}
- (void)toggle {
    FMBeginPreferenceSnapshot();
    @try {
    // A drag or settle already owns the drawer; its release decides the state.
    if(_morphActive) return;
    [self stopDropletPull];
    [self endScrubAnimated:NO];
    BOOL opening=!self.isOpen;
    if(opening && [self usesAdaptiveDrawer]) {
        [self cancelOrbFade];
        // The adaptive switcher bypasses announceDrawerState. Confirm only a
        // successful user opening, never a redraw or a failed presentation.
        if([self presentAdaptiveDrawer]) FMHaptic(UIImpactFeedbackStyleRigid,.45);
        return;
    }
    if(opening) {
        [self cancelOrbFade];
        [self loadAppsScroll];
    } else {
        [self persistAppsScroll];
    }
    self.isOpen=opening; self.page=@"apps";
    if(self.isOpen) {
        self.apps=InstalledAppsCached();
        [self rememberCurrentApp];
    }
    [self announceDrawerState];
    if(!opening) {
        self.orbFaded=NO;
        if(!self.beadPet) self.orb.alpha=self.orbNormalAlpha?:0.72;
        [self scheduleOrbFade];
    }
    if(opening) {
        [self draw];
        if(self.panel && self.orb) [self morphDrawerOpen:YES];
    } else if(self.panel && self.orb) {
        [self morphDrawerOpen:NO];
    } else [self draw];
    } @finally { FMEndPreferenceSnapshot(); }
}

// ---------------------------------------------------------------------------
// Bead <-> drawer morph. The drawer is one glass shell whose outline grows out
// of the docked bead. A finger sets the progress directly while dragging; a
// critically damped spring finishes it after release or a tap. With Reduce
// Motion the drawer simply appears and disappears.

// Reads the resting geometry of the freshly built drawer and the docked bead.
// The drawer is slid toward the screen edge by the gap between the two walls
// (landscape safe area) and along its height so the bead lies inside it.
- (BOOL)prepareDrawerMorph {
    UIView *panel=self.panel,*glass=[panel viewWithTag:9230],*orb=self.orb;
    CAShapeLayer *clip=(CAShapeLayer *)glass.layer.mask;
    if(!panel || !orb || !self.window || ![clip isKindOfClass:CAShapeLayer.class]) return NO;
    CGFloat scale=panel.transform.a;
    if(!isfinite(scale) || scale<=0) return NO;
    CGFloat unit=1/scale;
    CGRect rest=panel.frame,bead=orb.frame;
    CGFloat pw=CGRectGetWidth(glass.bounds),ph=CGRectGetHeight(glass.bounds);
    CGFloat dx=self.left?CGRectGetMinX(bead)-CGRectGetMinX(rest):CGRectGetMaxX(bead)-CGRectGetMaxX(rest);
    CGFloat shift=0;
    if(!FMPlaceHandles(FMOrbHandleMetrics(YES),FMOrbHandleMetrics(NO),FMOrbHandleIsCapsule(),unit,pw,ph,
                       (CGRectGetMidY(bead)-CGRectGetMinY(rest))*unit,&_morphBead,&_morphDroplet,&shift)) return NO;
    _morphScale=scale;
    _morphRestCenter=panel.center;
    _morphShift=CGPointMake(dx,shift*scale);
    _morphCompact=BoolPref(@"compactMode",NO);
    // Read the style once per transition; the preference store is a file.
    _morphDrawer=FMDrawerNotchParams(pw,ph,_morphCompact);
    _morphShadow=panel.layer.shadowOpacity;
    // The inner edge moves linearly between these two screen positions, so a
    // finger that travels this far has taken the drawer from bead to fully open.
    _morphTravel=MAX(1,self.left?CGRectGetMaxX(rest)-CGRectGetMaxX(bead):CGRectGetMinX(bead)-CGRectGetMinX(rest));
    // A large bead on a narrow drawer must still be able to reach the commit line.
    _morphCommit=MIN(FMDrawerCommitDistance(_morphTravel,FMOrbScale()),_morphTravel*.8);
    _morphBeadAlpha=self.orbUpdateAvailable?1:(self.orbNormalAlpha?:.72);
    _morphFrameAt=0;
    _morphShownT=-1;
    // One outline rebuild per display frame is all a drag can show; faster input than the
    // screen would only be thrown away.
    CGFloat maximum=UIScreen.mainScreen.maximumFramesPerSecond;
    _morphFrameTick=maximum>90?1./maximum+.0005:1./60.+.0005;
    return YES;
}
// One frame of the morph. Everything that changes with progress is set here,
// so a drag, a settle and the first and last frames cannot disagree.
- (void)applyMorphProgress:(CGFloat)progress {
    UIView *panel=self.panel,*glass=[panel viewWithTag:9230];
    CAShapeLayer *clip=(CAShapeLayer *)glass.layer.mask;
    if(!panel || ![clip isKindOfClass:CAShapeLayer.class]) return;
    // The outline stops at fully open; progress beyond 1 (a spring overshooting
    // or a finger pulling past the end) shows as a stretch toward the screen.
    CGFloat raw=MAX(progress,0),t=MIN(raw,1),stretch=Clamp(raw-1,0,.08);
    _morphProgress=raw;
    // The two expensive parts of a frame are the outline geometry and the pop-in bookkeeping,
    // and a drag delivers both far faster than the screen can show them. Both are therefore
    // rated at the display rate: an interior frame keeps the outline it already has and only
    // moves it, the first frame and the last one are always exact.
    BOOL ends=(t<=0||t>=1),fresh=NO;
    BOOL changed=t!=_morphShownT || !clip.path;
    if(changed && (ends || !clip.path || _morphShownT<=1e-4)) {
        fresh=YES;
    } else if(changed && CACurrentMediaTime()-_morphFrameAt>=_morphFrameTick) {
        fresh=YES;
    }
    if(fresh) {
        _morphFrameAt=CACurrentMediaTime();
        // Hold the Bezier wrapper for the whole frame: its CGPath is borrowed.
        __attribute__((objc_precise_lifetime)) UIBezierPath *outline=
            FMDrawerMorphPath(glass.bounds,_morphBead,_morphDroplet,_morphDrawer,self.left,_morphCompact,t);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        FMSetDrawerOutline(glass,panel.layer,outline);
        [CATransaction commit];
        // The outline matches this progress exactly, so the transform only carries overshoot.
        _morphShownT=t;
    }
    // A frame that was skipped is caught up by scaling the drawer the last exact frame was
    // measured for. Between those two the shapes differ by a few points, which reads as the
    // same shape moving rather than as a jump.
    CGFloat along=_morphShownT>1e-4?t/_morphShownT:1,owed=stretch;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    // Stretch about the docking wall: scaling about the center moves the wall
    // too, so the center slides back by half the added width.
    panel.transform=CGAffineTransformMakeScale(_morphScale*(along+owed),_morphScale);
    CGFloat slide=(self.left?1:-1)*owed*CGRectGetWidth(glass.bounds)*_morphScale*.5;
    panel.center=CGPointMake(_morphRestCenter.x+_morphShift.x*(1-t)+slide,_morphRestCenter.y+_morphShift.y*(1-t));
    [CATransaction commit];
    // The bead fades out above the glass that replaces it; the panel itself
    // stays opaque, since alpha below one on an ancestor of a visual effect
    // view can flatten the material. The contents stay hidden until the shell
    // is half open, then pop in one after another; they go out together once
    // it falls back below the lower line.
    BOOL reveal=_popRevealed?t>=.42:t>=.5,flipped=reveal!=_popRevealed;
    _popRevealed=reveal;
    if(reveal) _popStarted=YES;
    if(flipped) {
        for(UIView *child in FMGlassContent(glass).subviews)
            if(child.tag!=9217 && child.tag!=9231) child.alpha=_popStarted?1:0;
        [self popContent:reveal];
    }
    [panel viewWithTag:9204].alpha=FMSmooth((t-.1)/.5);
    self.dismissLayer.alpha=FMSmooth(t);
    if(!self.beadPet) self.orb.alpha=_morphBeadAlpha*(1-FMSmooth(t/.3));
    if(self.drawerPet) {
        CGFloat amount=FMSmooth(t/.3);
        self.drawerPet.alpha=amount;
        self.drawerPet.hidden=amount==0;
        CGPoint start=[self.orb convertPoint:CGPointMake(CGRectGetMidX(self.orb.bounds),CGRectGetMidY(self.orb.bounds)) toView:panel];
        CGFloat travel=FMSmooth(t);
        self.drawerPet.center=CGPointMake(start.x+(CGRectGetMidX(panel.bounds)-start.x)*travel,start.y*(1-travel));
    }
}
// The drawer contents come in one after another, like the wloc dock icons:
// the lowest first (within a row, the one nearest the wall first), then upward,
// the dividers last. Only rows in view take part. Going out is all at once. The pop-in
// setting can make them come all at once instead, or not animate at all.
- (void)popContent:(BOOL)reveal {
    UIView *glass=[self.panel viewWithTag:9230],*content=FMGlassContent(glass);
    if(!glass || content==glass) return;
    [glass layoutIfNeeded];
    CGFloat wall=self.left?0:CGRectGetWidth(glass.bounds);
    NSMutableArray<NSDictionary *> *items=[NSMutableArray array];
    NSMutableArray<UIView *> *dividers=[NSMutableArray array];
    void (^add)(UIView *)=^(UIView *view) {
        CGRect frame=[view convertRect:view.bounds toView:glass];
        [items addObject:@{@"view":view,@"row":@(lround(CGRectGetMidY(frame)/8)),
                           @"gap":@(fabs(CGRectGetMidX(frame)-wall))}];
    };
    for(UIView *view in self.appsHeaderTiles) {
        if([view isKindOfClass:UIControl.class]) add(view); else [dividers addObject:view];
    }
    for(UIView *view in [content viewWithTag:9232].subviews) {
        if([view isKindOfClass:UIControl.class]) add(view); else [dividers addObject:view];
    }
    UIScrollView *scroll=self.appsScroll;
    CGRect window=scroll?[scroll convertRect:scroll.bounds toView:glass]:CGRectZero;
    for(UIView *view in scroll.subviews) {
        if(![view isKindOfClass:UIStackView.class]) continue;
        for(UIView *row in ((UIStackView *)view).arrangedSubviews)
            if(CGRectIntersectsRect([row convertRect:row.bounds toView:glass],window)) add(row);
        break;
    }
    // With the pop-in off the contents leave with the shell instead of waiting for it to shrink around them.
    if(!reveal && FMPopMode()==2) _popStarted=NO;
    FMPopItems(items,dividers,self.left,reveal);
}
// Prepare the release-only drawer during the pull, without showing or enabling it.
- (void)prepareDropletDrawer {
    if(self.panel || self.settingsWindow || !self.orb) return;
    self.page=@"apps";
    [self loadAppsScroll];
    self.apps=InstalledAppsCached();
    [self buildPanel];
    if(!self.panel) return;
    _dropletPanelPrepared=YES;
    self.panel.hidden=YES;self.dismissLayer.hidden=YES;
    self.panel.userInteractionEnabled=NO;self.dismissLayer.userInteractionEnabled=NO;
    [self.panel layoutIfNeeded];
    [self.appsScroll layoutIfNeeded];
    [self.overlayView bringSubviewToFront:self.orb];
}
- (void)openDrawerFromDroplet {
    if(!_dropletPanelPrepared) [self prepareDropletDrawer];
    if(!_dropletPanelPrepared) {
        [self restoreDropletToOriginalAnimated:NO];
        if(!self.isOpen) [self toggle];
        return;
    }
    _dropletPanelPrepared=NO;
    self.orb.alpha=0;
    if(_panUsesDroplet) [self applyDropletPull:0 offsetY:0];
    [self rememberCurrentApp];
    [self commitDrawerOpen];
    [self slideDropletDrawerOpen];
}
// Builds the drawer behind the bead the moment the pull starts. NO means the
// drawer cannot be shown (no room, a settings window): the droplet carries on.
- (BOOL)beginDrawerDragFromBead {
    if(FMPopMode()==2 || self.isOpen || self.settingsWindow || !self.orb) return NO;
    [self cancelOrbFade];
    self.page=@"apps";
    [self loadAppsScroll];
    self.apps=InstalledAppsCached();
    [self rememberCurrentApp];
    [self buildPanel];
    if(![self prepareDrawerMorph]) {
        [self removePanel];
        return NO;
    }
    _morphActive=YES;_morphDragging=YES;_morphOpening=YES;_morphFromBead=YES;
    _morphBeadAlpha=1;
    _popRevealed=NO;_popStarted=NO;
    [self.orb.layer removeAnimationForKey:@"opacity"];
    self.panel.userInteractionEnabled=NO;
    self.dismissLayer.userInteractionEnabled=NO;
    [self.overlayView bringSubviewToFront:self.orb];
    [self applyMorphProgress:0];
    return YES;
}
// Hides or restores the drawer contents without touching the material backing,
// so the shell can land first and the items pop in afterwards. The panel is
// passed explicitly: during a slide the manager may already hold a newer one.
- (void)setDrawerContentsHidden:(BOOL)hidden inPanel:(UIView *)panel {
    UIView *content=FMGlassContent([panel viewWithTag:9230]);
    for(UIView *child in content.subviews)
        if(child.tag!=9217 && child.tag!=9231) child.alpha=hidden?0:1;
}
// Water handles use the 1.0.13 entrance: the complete drawer slides in as one
// piece, with its final outline already in place, and the items come in on the
// same beat rather than after it. Hiding them until the shell landed left the
// user looking at an empty drawer that filled up afterwards, which reads as two
// separate events instead of one motion.
- (void)slideDropletDrawerOpen {
    UIView *drawer=self.panel;
    if(!drawer) return;
    int popMode=FMPopMode();
    BOOL instant=popMode==2 || UIAccessibilityIsReduceMotionEnabled();
    _morphActive=YES;_morphDragging=NO;_morphOpening=YES;_morphFromBead=NO;
    _morphTarget=1;
    _drawerSlideActive=YES;
    _drawerSlideRestCenter=drawer.center;
    _popRevealed=YES;_popStarted=YES;
    [self setDrawerContentsHidden:NO inPanel:drawer];
    drawer.hidden=NO;self.dismissLayer.hidden=NO;
    drawer.userInteractionEnabled=NO;self.dismissLayer.userInteractionEnabled=NO;
    if(!self.beadPet) self.orb.alpha=0;
    self.orb.userInteractionEnabled=NO;
    if(instant) {
        self.dismissLayer.alpha=1;
        [self finishDrawerMorph];
        return;
    }
    CGPoint destination=drawer.center;
    CGFloat travel=CGRectGetWidth(drawer.frame)+
        (self.left?self.window.safeAreaInsets.left:self.window.safeAreaInsets.right)+1;
    drawer.center=CGPointMake(destination.x+(self.left?-travel:travel),destination.y);
    self.dismissLayer.alpha=0;
    NSUInteger generation=++self.morphGeneration;
    // The items ride along with the shell: the stagger starts on this frame while
    // the drawer is still travelling, so the content arrives with it.
    [self popContent:YES];
    [UIView animateWithDuration:.36 delay:0 usingSpringWithDamping:.86
        initialSpringVelocity:.3 options:UIViewAnimationOptionBeginFromCurrentState
        animations:^{
            drawer.center=destination;
            self.dismissLayer.alpha=1;
        } completion:^(BOOL finished) {
            if(self.panel==drawer && generation==self.morphGeneration && self->_drawerSlideActive)
                [self finishDrawerMorph];
        }];
}
// Plays the open or close transition of a drawer that is already built.
- (void)morphDrawerOpen:(BOOL)open {
    if(open && !FMOrbHandleIsCapsule()) {
        [self slideDropletDrawerOpen];
        return;
    }
    if(FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled()) {
        if(!open) [self draw];
        return;
    }
    // A shell that is already on screen but cannot morph would otherwise open
    // with no animation at all, making all three pop-in settings look alike.
    if(![self prepareDrawerMorph]) {
        if(!open) { [self draw]; return; }
        // Land the drawer in its final state, then let the items pop in from it.
        _morphOpening=YES;_morphTarget=1;_morphFromBead=NO;_morphActive=NO;
        _popRevealed=YES;_popStarted=YES;
        [self popContent:YES];
        [self finishDrawerMorph];
        return;
    }
    _morphFromBead=NO;
    // Opening starts with the contents hidden; closing starts with them out.
    _popRevealed=!open;_popStarted=!open;
    [self.overlayView bringSubviewToFront:self.orb];
    [self applyMorphProgress:open?0:1];
    [self settleDrawerMorphOpen:open velocity:0];
}
// Hands the progress to the spring. velocity is in progress per second.
- (void)settleDrawerMorphOpen:(BOOL)open velocity:(CGFloat)velocity {
    _morphActive=YES;
    _morphDragging=NO;
    _morphOpening=open;
    _morphTarget=open?1:0;
    _morphVelocity=Clamp(velocity,-24,24);
    if(FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled()) {
        _morphVelocity=0;
        [self applyMorphProgress:_morphTarget];
        [self finishDrawerMorph];
        return;
    }
    // Opening is the dock's springy one (response .46 s, damping .68); closing is
    // firmer (.40 s, .82) so it does not hang around after the bead is back.
    _morphOmega=2*M_PI/(open?.46:.40);
    _morphZeta=open?.68:.82;
    _morphTick=0;
    _morphElapsed=0;
    _panelDragLive=NO;
    self.panel.userInteractionEnabled=NO;
    self.dismissLayer.userInteractionEnabled=NO;
    if(!_morphLink) {
        _morphLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(morphFrame:)];
        [_morphLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}
- (void)morphFrame:(CADisplayLink *)link {
    if(!self.panel) { [self endDrawerMorph]; return; }
    CFTimeInterval dt=_morphTick>0?MIN(link.timestamp-_morphTick,1/20.):1/60.;
    _morphTick=link.timestamp;
    _morphElapsed+=dt;
    CGFloat x=_morphProgress,v=_morphVelocity;
    FMSpringStep(&x,&v,_morphTarget,_morphOmega,_morphZeta,dt);
    _morphVelocity=v;
    // Opening is done when the bounce has died down to about a point; closing is
    // done the moment the shell reaches the bead (it cannot go further in).
    BOOL arrived=_morphTarget>.5?(fabs(x-1)<.004 && fabs(v)<.15):x<=.0015;
    arrived=arrived || _morphElapsed>1.2;
    [self applyMorphProgress:arrived?_morphTarget:x];
    if(arrived) [self finishDrawerMorph];
}
- (void)endDrawerMorph {
    [_morphLink invalidate];
    _morphLink=nil;
    _morphActive=NO;_morphDragging=NO;_panelDragLive=NO;
    _drawerSlideActive=NO;
}
// The spring has arrived. Open: hand the drawer back to the user. Closed: a
// pull that was let go early never moved the bead, so only the drawer goes;
// a close from the open drawer rebuilds the docked bead.
- (void)finishDrawerMorph {
    BOOL open=_morphOpening,fromBead=_morphFromBead;
    [self endDrawerMorph];
    if(open) {
        self.panel.userInteractionEnabled=YES;
        self.dismissLayer.userInteractionEnabled=YES;
        self.orb.userInteractionEnabled=NO;
        self.orb.accessibilityElementsHidden=YES;
        if(_drawDeferred) { _drawDeferred=NO; [self draw]; }
    } else if(fromBead && !self.isOpen) {
        BOOL redraw=_drawDeferred;
        [self removePanel];
        if(redraw) { [self draw]; return; }
        self.orbFaded=NO;
        self.orb.alpha=1;
        [self scheduleOrbFade];
    } else {
        _drawDeferred=NO;
        [self draw];
    }
}
// Skips the rest of a settle: used when a new gesture arrives mid-flight.
- (void)completeDrawerMorphNow {
    if(!_morphActive) return;
    if(_morphDragging) { [self abortDrawerMorph]; return; }
    // A redraw asked for meanwhile would replace the bead being grabbed.
    _drawDeferred=NO;
    if(_drawerSlideActive) {
        self.morphGeneration++;
        [self setDrawerContentsHidden:NO inPanel:self.panel];
        _popRevealed=YES;_popStarted=YES;
        [self.panel.layer removeAllAnimations];
        self.panel.center=_drawerSlideRestCenter;
        [self.dismissLayer.layer removeAllAnimations];
        self.dismissLayer.alpha=1;
        [self finishDrawerMorph];
        return;
    }
    [self applyMorphProgress:_morphTarget];
    [self finishDrawerMorph];
}
// Drops a drawer that was growing out of the bead without any ceremony.
- (void)abortDrawerMorph {
    if(!_morphActive) return;
    [self removePanel];
    self.orbFaded=NO;
    self.orb.alpha=1;
}
// Dragging the open drawer toward its docking edge shrinks it back into the
// bead under the finger, and a flick or a long enough drag closes it.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return self.beadPet && gesture.view==self.orb && other.view==self.orb &&
        [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if(self.beadPet && gestureRecognizer.view==self.orb) return !_isPanning && !_morphActive;
    if([gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class]) {
        // A long press over an app row belongs to the scrub lens (but not on a
        // close badge); anywhere else it still opens settings.
        CGPoint point=[gestureRecognizer locationInView:self.appsScroll];
        BOOL overRow=[self scrubRowIndexAtPoint:point]!=NSNotFound;
        if(gestureRecognizer.view!=self.appsScroll) return !overRow;
        UIView *hit=[self.appsScroll hitTest:point withEvent:nil];
        BOOL isInteractiveButton=[hit isKindOfClass:UIButton.class] || [hit isKindOfClass:UIControl.class] || hit.tag==9233;
        return self.isOpen && !_morphActive && overRow && !isInteractiveButton;
    }
    if(![gestureRecognizer isKindOfClass:UIPanGestureRecognizer.class]) return YES;
    if(!self.isOpen || _morphActive || FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled()) return NO;
    CGPoint move=[(UIPanGestureRecognizer *)gestureRecognizer translationInView:self.overlayView];
    // Only a deliberate horizontal drag toward the edge belongs to the drawer;
    // everything else stays with the list and its buttons.
    return fabs(move.x)>fabs(move.y)*1.2 && (self.left?move.x<0:move.x>0);
}
- (void)panelPan:(UIPanGestureRecognizer *)g {
    CGPoint p=[g locationInView:self.overlayView];
    if(g.state==UIGestureRecognizerStateBegan) {
        _panelDragStart=p.x;
        _panelDragLive=!_morphActive && self.isOpen && [self prepareDrawerMorph];
        if(!_panelDragLive) return;
        [self cancelOrbFade];
        _morphActive=YES;_morphDragging=YES;_morphOpening=NO;_morphFromBead=NO;
        _morphProgress=1;
        _popRevealed=YES;_popStarted=YES;
        [self.orb.layer removeAnimationForKey:@"opacity"];
        self.dismissLayer.userInteractionEnabled=NO;
        [self.overlayView bringSubviewToFront:self.orb];
        [self applyMorphProgress:1];
        return;
    }
    if(!_panelDragLive) return;
    CGFloat outward=self.left?_panelDragStart-p.x:p.x-_panelDragStart;
    if(g.state==UIGestureRecognizerStateChanged) {
        [self applyMorphProgress:FMRubberProgress(1-outward/_morphTravel)];
    } else if(g.state==UIGestureRecognizerStateEnded) {
        CGPoint v=[g velocityInView:self.overlayView];
        CGFloat outwardV=self.left?-v.x:v.x;
        BOOL close=FMDrawerShouldCloseAfterDrag(_morphProgress,outwardV,_morphTravel);
        if(close) [self commitDrawerClose];
        [self settleDrawerMorphOpen:!close velocity:-outwardV/_morphTravel];
    } else if(g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        [self settleDrawerMorphOpen:YES velocity:0];
    }
}
// ---------------------------------------------------------------------------
// Long-press scrub, after the wloc dock: hold an app for 0.28 s and a glass lens
// appears under it; slide up and down and the lens follows, the app under it
// grows and ticks, and letting go switches to it. Dragging far past either side
// of the drawer turns letting go into a cancel.

- (UIControl *)switchControlIn:(UIView *)view {
    if([view isKindOfClass:UIControl.class] &&
       [[(UIControl *)view actionsForTarget:self forControlEvent:UIControlEventTouchUpInside]
            containsObject:NSStringFromSelector(@selector(switchFromRow:))]) return (UIControl *)view;
    for(UIView *child in view.subviews) {
        UIControl *found=[self switchControlIn:child];
        if(found) return found;
    }
    return nil;
}
// The app rows of the open list, top to bottom, and the control that switches to each.
- (NSArray<UIView *> *)scrubRowsWithControls:(NSArray<UIControl *> **)controls {
    NSMutableArray<UIView *> *rows=[NSMutableArray array];
    NSMutableArray<UIControl *> *found=[NSMutableArray array];
    for(UIView *view in self.appsScroll.subviews) {
        if(![view isKindOfClass:UIStackView.class]) continue;
        for(UIView *row in ((UIStackView *)view).arrangedSubviews) {
            UIControl *control=[self switchControlIn:row];
            if(!control) continue;
            [rows addObject:row];
            [found addObject:control];
        }
        break;
    }
    if(controls) *controls=found;
    return rows;
}
// point is in the scroll view's own coordinates.
- (NSUInteger)scrubRowIndexAtPoint:(CGPoint)point {
    return [self scrubRowIndexAtPoint:point rows:[self scrubRowsWithControls:nil]];
}
- (NSUInteger)scrubRowIndexAtPoint:(CGPoint)point rows:(NSArray<UIView *> *)rows {
    for(NSUInteger index=0;index<rows.count;index++)
        if(CGRectContainsPoint([rows[index] convertRect:rows[index].bounds toView:self.appsScroll],point)) return index;
    return NSNotFound;
}
// The lens: a soft light pill with a bright edge fading downward, like the dock's.
- (UIView *)scrubLensWithFrame:(CGRect)frame {
    CGFloat radius=frame.size.height*.34;
    UIView *lens=[[UIView alloc] initWithFrame:frame];
    lens.userInteractionEnabled=NO;
    lens.backgroundColor=[UIColor.whiteColor colorWithAlphaComponent:FMMenuDark()?.16:.26];
    lens.layer.cornerRadius=radius;
    lens.layer.cornerCurve=kCACornerCurveContinuous;
    lens.layer.shadowColor=UIColor.blackColor.CGColor;
    lens.layer.shadowOpacity=.18;
    lens.layer.shadowRadius=8;
    lens.layer.shadowOffset=CGSizeMake(0,2);
    CAGradientLayer *edge=[CAGradientLayer layer];
    edge.frame=lens.bounds;
    edge.colors=@[(id)[UIColor.whiteColor colorWithAlphaComponent:.9].CGColor,
                  (id)[UIColor.whiteColor colorWithAlphaComponent:.2].CGColor];
    CAShapeLayer *ring=[CAShapeLayer layer];
    ring.frame=lens.bounds;
    ring.path=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(lens.bounds,.45,.45) cornerRadius:radius].CGPath;
    ring.fillColor=UIColor.clearColor.CGColor;
    ring.strokeColor=UIColor.blackColor.CGColor;
    ring.lineWidth=.9;
    edge.mask=ring;
    [lens.layer addSublayer:edge];
    return lens;
}
// The app's name floats beside the lens, on the side away from the wall. The
// standard list already shows names, so only the icon-only list needs it.
- (void)updateScrubLabel {
    [_scrubLabel removeFromSuperview];
    _scrubLabel=nil;
    if(!BoolPref(@"compactMode",NO) || !_scrubLens || _scrubCancelling ||
       _scrubIndex<0 || _scrubIndex>=(NSInteger)_scrubControls.count) return;
    NSDictionary *app=objc_getAssociatedObject(_scrubControls[_scrubIndex],@selector(switchFromRow:));
    UILabel *text=[self label:FMAppRowTitle(app) size:13 weight:UIFontWeightSemibold];
    text.numberOfLines=1;
    CGFloat width=MIN(190,[text sizeThatFits:CGSizeMake(190,30)].width)+24;
    UIView *holder=[[UIView alloc] initWithFrame:CGRectMake(0,0,width,30)];
    holder.userInteractionEnabled=NO;
    holder.layer.shadowColor=UIColor.blackColor.CGColor;
    holder.layer.shadowOpacity=.15;
    holder.layer.shadowRadius=6;
    holder.layer.shadowOffset=CGSizeMake(0,2);
    UIView *capsule=[self glass:holder.bounds radius:15 strong:NO];
    [holder addSubview:capsule];
    text.frame=CGRectMake(12,0,width-24,30);
    [FMGlassContent(capsule) addSubview:text];
    CGRect panel=self.panel.frame;
    CGFloat x=self.left?CGRectGetMaxX(panel)+8:CGRectGetMinX(panel)-8-width;
    CGPoint center=[_scrubLens.superview convertPoint:_scrubLens.center toView:self.overlayView];
    holder.frame=CGRectMake(x,center.y-15,width,30);
    [self.overlayView addSubview:holder];
    _scrubLabel=holder;
}
// The app under the lens grows; the one it left settles back.
- (void)scrubFocus:(NSInteger)index previous:(NSInteger)previous {
    BOOL calm=UIAccessibilityIsReduceMotionEnabled();
    NSInteger affected[]={previous,index};
    for(NSUInteger i=0;i<2;i++) {
        NSInteger row=affected[i];
        if(row<0 || row>=(NSInteger)_scrubRows.count) continue;
        UIView *icon=[_scrubRows[row] viewWithTag:9233];
        CGAffineTransform want=(NSInteger)row==index?CGAffineTransformMakeScale(1.16,1.16):CGAffineTransformIdentity;
        if(!icon || CGAffineTransformEqualToTransform(icon.transform,want)) continue;
        if(calm) icon.transform=want;
        else [UIView animateWithDuration:.4 delay:0 usingSpringWithDamping:.7 initialSpringVelocity:0
                options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
                animations:^{ icon.transform=want; } completion:nil];
    }
    [self updateScrubLabel];
}
- (void)beginScrub:(UILongPressGestureRecognizer *)g {
    UIView *glass=[self.panel viewWithTag:9230],*content=FMGlassContent(glass);
    NSArray<UIControl *> *controls=nil;
    NSArray<UIView *> *rows=[self scrubRowsWithControls:&controls];
    NSUInteger found=[self scrubRowIndexAtPoint:[g locationInView:self.appsScroll] rows:rows];
    if(!glass || content==glass || found==NSNotFound || !self.isOpen || _morphActive) return;
    [glass layoutIfNeeded];
    _scrubRows=rows;_scrubControls=controls;
    _scrubStack=(FMAppRowsStack *)rows[found].superview;
    _scrubEdges=nil;
    _scrubViewport=[self.appsScroll convertRect:self.appsScroll.bounds toView:glass];
    _scrubIndex=(NSInteger)found;
    _scrubCancelling=NO;_scrubActive=YES;
    _scrubPoint=[g locationInView:glass];
    _scrubStartY=_scrubPoint.y;
    CGRect box=CGRectInset([rows[found] convertRect:rows[found].bounds toView:glass],-3,-3);
    _scrubHalf=box.size.height*.5;
    [self scrubMeasure];
    UIView *lens=[self scrubLensWithFrame:box];
    lens.center=CGPointMake(CGRectGetMidX(box),FMScrubLensCenter(_scrubPoint.y,_scrubFirstMid,_scrubLastMid));
    // Icon-only rows are clear, so the lens goes under them like the dock's;
    // the standard rows are cards, so there it goes over them.
    if(BoolPref(@"compactMode",NO)) [content insertSubview:lens belowSubview:self.appsScroll];
    else [content insertSubview:lens aboveSubview:self.appsScroll];
    _scrubLens=lens;
    lens.alpha=0;
    if(UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:.15 animations:^{ lens.alpha=1; }];
    } else {
        lens.transform=CGAffineTransformMakeScale(.7,.7);
        [UIView animateWithDuration:.5 delay:0 usingSpringWithDamping:.72 initialSpringVelocity:0
            options:UIViewAnimationOptionAllowUserInteraction
            animations:^{ lens.alpha=1;lens.transform=CGAffineTransformIdentity; } completion:nil];
    }
    [self scrubFocus:_scrubIndex previous:-1];
    FMHaptic(UIImpactFeedbackStyleSoft,.45);
}
// Scroll offsets change the viewport, while row edges stay in stack coordinates.
- (void)scrubMeasure {
    FMAppRowsStack *stack=_scrubStack;
    UIView *glass=[self.panel viewWithTag:9230];
    NSUInteger count=_scrubRows.count;
    if(!stack || !glass || !count) return;
    if(!_scrubEdges || stack.layoutGeneration!=_scrubLayoutGeneration) {
        NSMutableData *edges=[NSMutableData dataWithLength:2*count*sizeof(CGFloat)];
        CGFloat *values=edges.mutableBytes;
        for(NSUInteger i=0;i<count;i++) {
            CGRect frame=_scrubRows[i].frame;
            values[i]=CGRectGetMinY(frame);
            values[count+i]=CGRectGetMaxY(frame);
        }
        _scrubEdges=edges;
        _scrubLayoutGeneration=stack.layoutGeneration;
    }
    UIScrollView *scroll=self.appsScroll;
    _scrubViewport=[scroll convertRect:scroll.bounds toView:glass];
    CGRect visible=[scroll convertRect:scroll.bounds toView:stack];
    const CGFloat *tops=_scrubEdges.bytes,*bottoms=tops+count;
    NSUInteger low=0,high=count;
    while(low<high) {
        NSUInteger mid=low+(high-low)/2;
        if(bottoms[mid]<=CGRectGetMinY(visible)) low=mid+1; else high=mid;
    }
    NSUInteger first=low;
    high=count;
    while(low<high) {
        NSUInteger mid=low+(high-low)/2;
        if(tops[mid]<CGRectGetMaxY(visible)) low=mid+1; else high=mid;
    }
    _scrubFirstMid=CGRectGetMinY(_scrubViewport)+_scrubHalf;
    _scrubLastMid=CGRectGetMaxY(_scrubViewport)-_scrubHalf;
    if(first<low) {
        NSUInteger last=low-1;
        CGPoint a=[stack convertPoint:CGPointMake(0,(tops[first]+bottoms[first])*.5) toView:glass];
        CGPoint b=[stack convertPoint:CGPointMake(0,(tops[last]+bottoms[last])*.5) toView:glass];
        _scrubFirstMid=MAX(_scrubFirstMid,a.y);
        _scrubLastMid=MIN(_scrubLastMid,b.y);
    }
}
- (NSInteger)scrubIndexAtLensY:(CGFloat)y {
    if(!_scrubEdges || !_scrubStack || y<CGRectGetMinY(_scrubViewport) || y>=CGRectGetMaxY(_scrubViewport)) return _scrubIndex;
    UIView *glass=[self.panel viewWithTag:9230];
    CGFloat local=[_scrubStack convertPoint:CGPointMake(0,y) fromView:glass].y;
    const CGFloat *tops=_scrubEdges.bytes;
    return FMScrubIndexAtY(local,tops,tops+_scrubRows.count,_scrubRows.count,_scrubIndex);
}
// Puts the focus and the lens where the finger is, and on whichever row is now under the
// lens when the list has moved beneath a finger that stayed put.
- (void)refreshScrub {
    UIView *glass=[self.panel viewWithTag:9230];
    if(!glass || !_scrubLens) return;
    [self scrubMeasure];
    CGPoint point=_scrubPoint;
    CGFloat lensY=FMScrubLensCenter(point.y,_scrubFirstMid,_scrubLastMid);
    NSInteger index=[self scrubIndexAtLensY:lensY];
    BOOL outside=FMScrubIsOutside(point.x,CGRectGetWidth(glass.bounds));
    NSInteger previous=_scrubIndex;
    BOOL moved=index!=previous,flipped=outside!=_scrubCancelling;
    _scrubIndex=index;
    _scrubCancelling=outside;
    if(moved) {
        // A lighter tick than the open/close confirmation so a scrub reads as texture.
        FMHaptic(UIImpactFeedbackStyleLight,.22);
        [self scrubFocus:index previous:previous];
    } else if(flipped) [self updateScrubLabel];
    // The lens follows the finger on a short spring; leaving the drawer shrinks and dims it.
    UIView *lens=_scrubLens;
    if(fabs(lens.center.y-lensY)<.01 && !flipped) return;
    CGPoint center=CGPointMake(lens.center.x,lensY);
    CGAffineTransform shape=outside?CGAffineTransformMakeScale(.85,.85):CGAffineTransformIdentity;
    CGFloat alpha=outside?.45:1;
    void (^follow)(void)=^{
        lens.center=center;lens.transform=shape;lens.alpha=alpha;
        if(self->_scrubLabel) {
            CGPoint inOverlay=[lens.superview convertPoint:center toView:self.overlayView];
            self->_scrubLabel.center=CGPointMake(self->_scrubLabel.center.x,inOverlay.y);
        }
    };
    if(UIAccessibilityIsReduceMotionEnabled()) follow();
    else [UIView animateWithDuration:.25 delay:0 usingSpringWithDamping:.8 initialSpringVelocity:0
            options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
            animations:follow completion:nil];
}
- (void)moveScrub:(UILongPressGestureRecognizer *)g {
    UIView *glass=[self.panel viewWithTag:9230];
    if(!glass || !_scrubLens) return;
    _scrubPoint=[g locationInView:glass];
    [self refreshScrub];
    [self updateScrubAutoScroll];
}
// The list's scrollable range, as content offsets.
- (void)scrubScrollRangeLow:(CGFloat *)low high:(CGFloat *)high {
    UIScrollView *scroll=self.appsScroll;
    *low=-scroll.adjustedContentInset.top;
    *high=MAX(*low,scroll.contentSize.height-scroll.bounds.size.height+scroll.adjustedContentInset.bottom);
}
// How fast the finger is asking the list to scroll right now: zero unless it is pushing
// toward an end that can still move.
- (CGFloat)scrubAutoScrollSpeed {
    UIScrollView *scroll=self.appsScroll;
    if(!_scrubActive || !scroll) return 0;
    CGFloat speed=FMScrubScrollSpeed(_scrubPoint.y,CGRectGetMinY(_scrubViewport),CGRectGetMaxY(_scrubViewport),_scrubStartY);
    CGFloat low,high,offset=scroll.contentOffset.y;
    [self scrubScrollRangeLow:&low high:&high];
    return (speed<0 && offset>low+.01) || (speed>0 && offset<high-.01)?speed:0;
}
// A finger pushing toward the top or bottom of the list keeps scrolling it, one frame at
// a time, for as long as it stays there (or until the end of the list).
- (void)updateScrubAutoScroll {
    if([self scrubAutoScrollSpeed]==0) {
        [_scrubLink invalidate];
        _scrubLink=nil;
        return;
    }
    if(_scrubLink) return;
    _scrubScrollTick=0;
    _scrubLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(scrubScrollFrame:)];
    [_scrubLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)scrubScrollFrame:(CADisplayLink *)link {
    UIScrollView *scroll=self.appsScroll;
    // The list went away under the finger (the scene detached): nothing left to scroll.
    if(!scroll || !_scrubLens) { [self endScrubAnimated:NO]; return; }
    CGFloat speed=[self scrubAutoScrollSpeed];
    CFTimeInterval dt=_scrubScrollTick>0?MIN(link.timestamp-_scrubScrollTick,1/20.):1/60.;
    _scrubScrollTick=link.timestamp;
    if(speed==0) { [self updateScrubAutoScroll]; return; }
    CGFloat low,high;
    [self scrubScrollRangeLow:&low high:&high];
    scroll.contentOffset=CGPointMake(scroll.contentOffset.x,Clamp(scroll.contentOffset.y+speed*dt,low,high));
    [self refreshScrub];
}

- (void)endScrubAnimated:(BOOL)animated {
    if(!_scrubActive && !_scrubLens && !_scrubLabel) return;
    UIView *lens=_scrubLens,*label=_scrubLabel;
    NSArray<UIView *> *rows=_scrubRows;
    _scrubActive=NO;_scrubCancelling=NO;
    _scrubLens=nil;_scrubLabel=nil;_scrubRows=nil;_scrubControls=nil;_scrubEdges=nil;_scrubStack=nil;
    [_scrubLink invalidate];
    _scrubLink=nil;
    void (^settle)(void)=^{
        for(UIView *row in rows) [row viewWithTag:9233].transform=CGAffineTransformIdentity;
    };
    if(animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:.4 delay:0 usingSpringWithDamping:.7 initialSpringVelocity:0
            options:UIViewAnimationOptionBeginFromCurrentState animations:settle completion:nil];
        [UIView animateWithDuration:.16 delay:0
            options:UIViewAnimationOptionCurveEaseOut|UIViewAnimationOptionBeginFromCurrentState
            animations:^{ lens.alpha=0;label.alpha=0; }
            completion:^(BOOL finished) { [lens removeFromSuperview];[label removeFromSuperview]; }];
    } else {
        settle();
        [lens removeFromSuperview];
        [label removeFromSuperview];
    }
}
// Letting go on an app switches to it, exactly as tapping it would; letting go
// after dragging off the side, or on the app already running, does nothing.
- (void)finishScrub:(BOOL)commit {
    if(!_scrubActive) return;
    UIControl *target=nil;
    if(commit && !_scrubCancelling && _scrubIndex>=0 && _scrubIndex<(NSInteger)_scrubControls.count)
        target=_scrubControls[_scrubIndex];
    [self endScrubAnimated:YES];
    if(target.enabled) [target sendActionsForControlEvents:UIControlEventTouchUpInside];
}
- (void)scrubPress:(UILongPressGestureRecognizer *)g {
    if(g.state==UIGestureRecognizerStateBegan) [self beginScrub:g];
    else if(!_scrubActive) return;
    else if(g.state==UIGestureRecognizerStateChanged) [self moveScrub:g];
    else if(g.state==UIGestureRecognizerStateEnded) [self finishScrub:YES];
    else if(g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) [self finishScrub:NO];
}
- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight {
    UILabel *l=[UILabel new]; l.text=text; l.font=[UIFont systemFontOfSize:size weight:weight];
    l.textColor=FMThemeColor(FMColorText); l.numberOfLines=0; return l;
}
- (UIView *)rowForTitle:(NSString *)title icon:(NSString *)icon height:(CGFloat)height action:(SEL)action {
    UIControl *row=[[UIControl alloc] initWithFrame:CGRectMake(0,0,278,height)];
    row.backgroundColor=FMThemeColor(FMColorSurface);
    row.layer.cornerRadius=MIN(18,height*.38);
    row.layer.borderWidth=.4;
    row.layer.borderColor=FMThemeColor(FMColorBorder).CGColor;
    UIImageView *symbol=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:icon withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium]]];
    symbol.tintColor=FMAccent();
    symbol.contentMode=UIViewContentModeScaleAspectFit;
    symbol.frame=CGRectMake(13,(height-22)/2,22,22);
    [row addSubview:symbol];
    UILabel *name=[self label:title size:14 weight:UIFontWeightMedium];
    name.frame=CGRectMake(47,0,225,height);
    [row addSubview:name];
    if(action) [row addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return row;
}
// The icon plate is a continuous rounded rect with clipsToBounds (that clip is what
// trims the system icon's 1px highlight ring), so a status badge parked flush in the
// bottom-right corner gets its outer sliver shaved off by the corner arc. Nudge the
// badge inside the arc instead of shrinking it: a circular badge of diameter `side`
// stays clear once its centre sits r*(1-1/sqrt2) further in along both edges, where
// r = size*.225 is the plate's corner radius.
static CGFloat FMBadgeCornerInset(CGFloat size,CGFloat side) {
    CGFloat r=size*.225;
    CGFloat needed=MAX(0,(r-side*.5))*(1.0-1.0/M_SQRT2);
    return MAX(0.5,needed+0.5);
}
// A restrained emerald status light, not a large success badge.
// The outer halo breathes subtly; the solid center always stays readable.
static UIView *FMRunningBreathingLight(CGFloat size) {
    UIView *light=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
    light.userInteractionEnabled=NO;
    light.accessibilityIdentifier=@"fm.running.breathing-light";
    UIView *halo=[[UIView alloc] initWithFrame:CGRectInset(light.bounds,1,1)];
    halo.layer.cornerRadius=CGRectGetWidth(halo.bounds)*.5;
    halo.backgroundColor=[UIColor colorWithRed:.16 green:.79 blue:.41 alpha:.28];
    [light addSubview:halo];
    CGFloat coreSize=MAX(5,MIN(7,size*.50));
    UIView *core=[[UIView alloc] initWithFrame:CGRectMake((size-coreSize)*.5,(size-coreSize)*.5,coreSize,coreSize)];
    core.backgroundColor=[UIColor colorWithRed:.19 green:.88 blue:.47 alpha:1];
    core.layer.cornerRadius=coreSize*.5;
    core.layer.shadowColor=core.backgroundColor.CGColor;
    core.layer.shadowRadius=2;
    core.layer.shadowOpacity=.30;
    core.layer.shadowOffset=CGSizeZero;
    [light addSubview:core];
    if(!UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *breath=[CABasicAnimation animationWithKeyPath:@"opacity"];
        breath.fromValue=@.18;breath.toValue=@.78;
        breath.duration=1.85;breath.autoreverses=YES;breath.repeatCount=HUGE_VALF;
        breath.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [halo.layer addAnimation:breath forKey:@"fm.running.breath"];
    }
    return light;
}
static void FMDrawAppIcon(UIView *box,NSDictionary *app,CGFloat size,BOOL current) {
    box.layer.cornerRadius=size*.225;
    if (@available(iOS 13.0, *)) {
        box.layer.cornerCurve=kCACornerCurveContinuous;
    }
    box.clipsToBounds=YES;
    box.layer.masksToBounds=YES;
    box.backgroundColor=UIColor.clearColor;
    UIImage *real=FMGuestIconSized(app,(size+3)*MAX(1.0,UIScreen.mainScreen.scale));
    if(real) {
        // 彻底消除四角白边：系统 IconServices 生成的图标图片外圈自带 1px 高光描边与四角抗锯齿高亮杂色，
        // 将图片略微外扩 1.5pt（3x 屏幕约 4.5 物理像素），由 box 的超椭圆连续曲率统一进行严格 masksToBounds 裁切，
        // 物理级将原图外圈的所有系统高光描边和白角推出视界外，彻底消除白边！
        CGFloat bleed=1.5;
        UIImageView *iv=[[UIImageView alloc] initWithFrame:CGRectMake(-bleed,-bleed,size+bleed*2,size+bleed*2)];
        iv.image=[real imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        iv.contentMode=UIViewContentModeScaleAspectFill;
        iv.userInteractionEnabled=NO;
        iv.clipsToBounds=YES;
        [box addSubview:iv];
    } else {
        box.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:.50];
        UIImageView *fallback=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"app.fill"]];
        fallback.tintColor=FMAccent();fallback.contentMode=UIViewContentModeScaleAspectFit;
        fallback.frame=CGRectInset(box.bounds,size*.26,size*.26);
        fallback.userInteractionEnabled=NO;
        [box addSubview:fallback];
    }
    BOOL blocked=![app[@"launchable"] boolValue] && ![app[@"builtin"] boolValue];
    BOOL hidden=[app[@"hidden"] boolValue];
    BOOL locked=[app[@"locked"] boolValue];
    if(current) {
        CGFloat side=MIN(13,MAX(10,size*.30));
        CGFloat inset=FMBadgeCornerInset(size,side);
        UIView *light=FMRunningBreathingLight(side);
        light.frame=CGRectMake(size-side-inset,size-side-inset,side,side);
        light.userInteractionEnabled=NO;
        [box addSubview:light];
    } else if(hidden) {
        // App 被隐藏时：整体覆盖一层加重的暗色半透明蒙版
        UIView *darkMask=[[UIView alloc] initWithFrame:box.bounds];
        darkMask.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        darkMask.backgroundColor=[UIColor colorWithWhite:0.0 alpha:0.70];
        darkMask.userInteractionEnabled=NO;
        [box addSubview:darkMask];

        // 原生 lock.circle.fill 红底白锁角标。位置需内缩到圆角弧内，否则右下角被裁。
        CGFloat side=MIN(16,MAX(14,size*.34));
        CGFloat inset=FMBadgeCornerInset(size,side);
        UIImageView *mark=[[UIImageView alloc] initWithFrame:CGRectMake(size-side-inset,size-side-inset,side,side)];
        mark.contentMode=UIViewContentModeScaleAspectFit;
        mark.userInteractionEnabled=NO;

        UIImageSymbolConfiguration *sym=[UIImageSymbolConfiguration configurationWithPointSize:side*0.95 weight:UIImageSymbolWeightSemibold];
        if(@available(iOS 15.0, *)) {
            sym=[sym configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithPaletteColors:@[UIColor.whiteColor, UIColor.systemRedColor]]];
            mark.image=[UIImage systemImageNamed:@"lock.circle.fill" withConfiguration:sym];
        } else {
            mark.tintColor=UIColor.systemRedColor;
            mark.image=[[UIImage systemImageNamed:@"lock.circle.fill" withConfiguration:sym] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        [box addSubview:mark];
    } else if(locked) {
        // 单独在 LiveContainer 设置锁定：原生 lock.circle.fill 暖橙黄底白锁角标（与红底白锁同尺寸）
        CGFloat side=MIN(16,MAX(14,size*.34));
        CGFloat inset=FMBadgeCornerInset(size,side);
        UIImageView *mark=[[UIImageView alloc] initWithFrame:CGRectMake(size-side-inset,size-side-inset,side,side)];
        mark.contentMode=UIViewContentModeScaleAspectFit;
        mark.userInteractionEnabled=NO;

        UIColor *warmYellow=[UIColor colorWithRed:226.0/255.0 green:154.0/255.0 blue:46.0/255.0 alpha:1.0];
        UIImageSymbolConfiguration *sym=[UIImageSymbolConfiguration configurationWithPointSize:side*0.95 weight:UIImageSymbolWeightSemibold];
        if(@available(iOS 15.0, *)) {
            sym=[sym configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithPaletteColors:@[UIColor.whiteColor, warmYellow]]];
            mark.image=[UIImage systemImageNamed:@"lock.circle.fill" withConfiguration:sym];
        } else {
            mark.tintColor=warmYellow;
            mark.image=[[UIImage systemImageNamed:@"lock.circle.fill" withConfiguration:sym] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
        [box addSubview:mark];
    } else if(blocked) {
        // JIT 需求角标：改用 LCFloatingMenu 紫色圆形闪电徽标（fm.logo），
        // 尺寸与左侧锁定/隐藏徽标完全一致，替换原来的灰色感叹号。
        // 该徽标是近方形自绘图形，四角都是实的，更需要避开圆角裁切。
        CGFloat side=MIN(16,MAX(14,size*.34));
        CGFloat inset=FMBadgeCornerInset(size,side);
        UIImageView *mark=[[UIImageView alloc] initWithFrame:CGRectMake(size-side-inset,size-side-inset,side,side)];
        mark.contentMode=UIViewContentModeScaleAspectFit;
        mark.image=FMLogoBadgeImage(side);
        mark.userInteractionEnabled=NO;
        [box addSubview:mark];
    }

}

- (UIView *)iconViewForApp:(NSDictionary*)app size:(CGFloat)size {
    UIButton *box=[UIButton buttonWithType:UIButtonTypeCustom];
    box.frame=CGRectMake(0,0,size,size);
    box.tag=9233; // The long-press scrub enlarges the icon under its lens.
    BOOL current=[LCOrbitGuestService isCurrentGuest:app];
    FMDrawAppIcon(box,app,size,current);
    objc_setAssociatedObject(box,@selector(switchFromRow:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [box addTarget:self action:@selector(switchFromRow:) forControlEvents:UIControlEventTouchUpInside];

    if(![app[@"builtin"] boolValue] && !current) {
        UILongPressGestureRecognizer *hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(appIconHold:)];
        hold.minimumPressDuration=0.45;
        objc_setAssociatedObject(hold,@selector(appIconHold:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [box addGestureRecognizer:hold];
    }
    return box;
}
- (void)toggleAppHide:(NSDictionary *)app {
    if(!app || [app[@"builtin"] boolValue] || [LCOrbitGuestService isCurrentGuest:app]) return;
    BOOL current=[app[@"hidden"] boolValue];
    BOOL target=!current;
    if(FMSetAppHidden(app, target)) {
        if(HapticStrength()>0) {
            if(@available(iOS 13.0, *)) {
                [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
            }
        }
        self.apps=InstalledAppsCached();
        [self draw];
    }
}
- (void)appIconHold:(UILongPressGestureRecognizer *)g {
    if(g.state==UIGestureRecognizerStateBegan) {
        NSDictionary *app=objc_getAssociatedObject(g, @selector(appIconHold:));
        [self toggleAppHide:app];
    }
}
- (CGFloat)taskCloseSize {
    return 48/MAX(.50,self.panelContentScale?:1);
}
- (CGFloat)appRowHeight {
    return MAX(56,[self taskCloseSize]);
}
- (UIView *)appRow:(NSDictionary *)app {
    // Standard mode extends the drawer without changing its optical material.
    CGFloat height=[self appRowHeight];
    UIControl *row=[[UIControl alloc] initWithFrame:CGRectMake(0,0,216,height)];
    row.backgroundColor=UIColor.clearColor;
    row.layer.cornerRadius=17;
    // Localized contrast only under list text, not behind the entire glass.
    row.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:
        FMHostUI()?(FMClearGlassEnabled()?.79:.88):FMReadableRowAlpha()];
    CGFloat iconSize=FMMenuStyleValue(@"menuListIconSize");
    UIView *icon=[self iconViewForApp:app size:iconSize];
    icon.frame=CGRectMake(12,(height-iconSize)*.5,iconSize,iconSize);
    [row addSubview:icon];
        UILabel *title=[self label:FMAppRowTitle(app) size:13 weight:UIFontWeightSemibold];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    title.numberOfLines=1;
    title.lineBreakMode=NSLineBreakByTruncatingTail;
    [row addSubview:title];
    BOOL current=[LCOrbitGuestService isCurrentGuest:app];
    BOOL running=[LCOrbitMultitask isRunningGuest:app];
    UIImageView *arrow=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"chevron.right"]];
    arrow.translatesAutoresizingMaskIntoConstraints=NO;
    arrow.tintColor=FMThemeColor(FMColorText);
    arrow.contentMode=UIViewContentModeScaleAspectFit;
    arrow.hidden=running || current;
    [row addSubview:arrow];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:arrow.leadingAnchor constant:-4],
        [arrow.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [arrow.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-4],
        [arrow.widthAnchor constraintEqualToConstant:18],
        [arrow.heightAnchor constraintEqualToConstant:18]
    ]];
    row.accessibilityLabel=FMAppCaption(app);
    row.accessibilityTraits=UIAccessibilityTraitButton;
    row.enabled=!current;
    objc_setAssociatedObject(row,@selector(switchFromRow:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [row addTarget:self action:@selector(switchFromRow:)
        forControlEvents:UIControlEventTouchUpInside];
    if(!running) return row;
    // Sibling controls keep close taps independent of the row's switch action.
    UIView *container=[[UIView alloc] initWithFrame:row.frame];
    CGFloat closeSize=[self taskCloseSize];
    row.frame=CGRectMake(0,0,container.bounds.size.width-closeSize-4,height);
    row.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [container addSubview:row];
    UIButton *close=[FMCloseHitButton buttonWithType:UIButtonTypeCustom];
    close.frame=CGRectMake(container.bounds.size.width-closeSize,(height-closeSize)*.5,
                           closeSize,closeSize);
    close.autoresizingMask=UIViewAutoresizingFlexibleLeftMargin;
    UIImageSymbolConfiguration *symbol=[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:symbol] forState:UIControlStateNormal];
    close.tintColor=UIColor.systemRedColor;
    close.accessibilityLabel=[@"关闭 " stringByAppendingString:FMAppCaption(app)];
    objc_setAssociatedObject(close,@selector(closeTaskFromButton:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [close addTarget:self action:@selector(closeTaskFromButton:) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:close];
    return container;
}
- (UIStackView *)stack { return [self stackOfClass:UIStackView.class]; }
- (UIStackView *)stackOfClass:(Class)stackClass {
    UIStackView *s=[stackClass new]; s.axis=UILayoutConstraintAxisVertical;
    s.spacing=9; s.alignment=UIStackViewAlignmentFill; s.distribution=UIStackViewDistributionFill;
    s.translatesAutoresizingMaskIntoConstraints=NO;
    return s;
}
- (void)spacer:(UIStackView *)stack size:(CGFloat)height {
    UIView *spacer=[UIView new];[spacer.heightAnchor constraintEqualToConstant:height].active=YES;
    [stack addArrangedSubview:spacer];
}
- (void)addRow:(UIView *)row height:(CGFloat)height to:(UIStackView *)stack {
    [row.heightAnchor constraintEqualToConstant:height].active=YES;
    [stack addArrangedSubview:row];
}
// Where the drawer's content starts, measured from the top of its glass. A head that
// sweeps onto the wall has to clear the sweep; a rounded one only has to clear its own
// corner, and that corner hugs the top edge closely enough that a row's far end meets it
// below four points at the widest settings. 上方留白 is added to whichever it is.
- (CGFloat)menuHeadroom:(BOOL)compact {
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(compact?22./28:1);
    CGFloat base=FMDrawerRoundedTop()?(compact?6:8):(compact?shoulder+8:shoulder+6);
    // A negative setting lifts the whole block; it can reach the top edge but not pass it.
    return MAX(0,base+FMMenuStyleValue(@"menuTopPadding"));
}
// The strip of favorites and the row below it, from that same start.
- (CGFloat)menuHeaderDepth { return 58; }
- (void)buildPanel {
    CGRect bounds=self.window.bounds;
    CGFloat safeTop=MAX(38,self.window.safeAreaInsets.top+6);
    CGFloat safeBottom=MAX(26,self.window.safeAreaInsets.bottom+10);
    BOOL hostUI=FMHostUI();
    // UIKit's home-indicator inset does not reserve LC's floating tab bar.
    if(hostUI) safeBottom=MAX(safeBottom,100);
    CGFloat available=bounds.size.height-safeTop-safeBottom;
    // Split-view transitions may temporarily leave no room for a valid panel.
    if(!isfinite(available) || available<96 || bounds.size.width<90) return;
    BOOL small=[self.page isEqualToString:@"apps"];
    BOOL compact=BoolPref(@"compactMode",NO);
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(compact?22./28:1);
    // Compact drawer is 76pt before scaling; only the icon column scrolls.
    // Keep the 63pt logical row hit region even when users choose 50% visual scale.
    UIEdgeInsets safe=self.window.safeAreaInsets;
    CGFloat usableWidth=bounds.size.width-safe.left-safe.right;
    CGFloat pw=MIN(small?(compact?76:240):346,usableWidth-24);
    if(pw<=0) return;
    // A real side drawer: apps and actions share one continuous vertical
    // capsule. Heights depend on the number of visible guests and footer keys.
    NSUInteger appCount=[self visibleApps].count;
    // Nothing pinned (or everything pinned): no strip, and no band reserved for one.
    BOOL showsFavorites=small && !compact && [self pinnedApps].count>0;
    // Compact drawer has exactly one footer control: LC home.
    NSUInteger compactActions=1+([LCOrbitMultitask isPiPActive]?1:0);
    CGFloat actualScale=small?MIN(Clamp(FloatPref(@"panelScale",1.0),.50,1.20),
                                   (usableWidth-20)/pw):1;
    if(!isfinite(actualScale) || actualScale<.50) return;
    CGFloat footerHeight=0,top=0,bottom=0;
    BOOL fits=NO;
    // Fit complete controls before choosing panel height. A short scene trades
    // the favorites strip and padding for a usable list, never overlapping it.
    for(NSUInteger attempt=0;attempt<12;attempt++) {
        self.panelContentScale=actualScale;
        BOOL tight=available/actualScale<360;
        self.panelShowsHeader=showsFavorites && !tight;
        footerHeight=compact?(tight?MAX(50,44/actualScale)*compactActions+4:10+compactActions*63+3):
                              (small?44:(tight?MAX(60,44/actualScale)+8:74));
        CGFloat headroom=[self menuHeadroom:compact];
        top=headroom+(self.panelShowsHeader?[self menuHeaderDepth]:0);
        bottom=footerHeight+6+shoulder;
        CGFloat rowHeight=compact?63:[self appRowHeight];
        if(!small || (top+bottom+rowHeight)*actualScale<=available) { fits=YES;break; }
        if(actualScale<=.50) break;
        actualScale=MAX(.50,actualScale*.95);
    }
    if(!fits) return;
    self.panelFooterHeight=footerHeight;
    CGFloat target=small?(compact?MIN(566,top+bottom+MAX(1,MIN(appCount,5))*65+18):
        top+bottom+MAX(1,MIN(appCount,5))*([self appRowHeight]+4)):610;
    if(small) target=MAX(target,top+bottom+(compact?63:[self appRowHeight]));
    if([self.page isEqualToString:@"manage"]) target=620;
    if([self.page isEqualToString:@"diy"]) target=675;
    CGFloat ph=MIN(available/actualScale,target);
    if(!isfinite(ph) || ph<=0 || !isfinite(pw) || pw<=0) return;
    if(hostUI && small) {
        FMLog(@"panel-layout",[NSString stringWithFormat:@"context=lc-host mode=%@ size=%.0fx%.0f safeBottom=%.0f actions=%lu apps=%lu",
            compact?@"compact":@"normal",pw,ph,safeBottom,
            (unsigned long)(compact?compactActions:2),(unsigned long)appCount]);
    }
    CGFloat visualW=pw*actualScale, visualH=ph*actualScale;
    CGFloat edgeInset=(self.left?safe.left:safe.right)+(small?0:10);
    CGFloat centerX=self.left?(edgeInset+visualW*.5):(bounds.size.width-edgeInset-visualW*.5);
    CGFloat topY=small?Clamp(CGRectGetMidY(self.orb.frame)-visualH*.48,
                          safeTop,bounds.size.height-safeBottom-visualH)
                   :safeTop+(available-visualH)*.5;
    CGFloat centerY=topY+visualH*.5;
    UIControl *under=[[UIControl alloc] initWithFrame:bounds];
    under.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.06];
    [under addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [self.overlayView addSubview:under];
    self.dismissLayer=under;
    UIView *shadow=[[UIView alloc] initWithFrame:CGRectMake(0,0,pw,ph)];
    shadow.center=CGPointMake(centerX,centerY);
    if(small) {
        // Long-press anywhere on the drawer to enter menu settings, without
        // replacing normal taps on apps, task-close badges, or the footer.
        UILongPressGestureRecognizer *settingsHold=
            [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                          action:@selector(holdPanel:)];
        settingsHold.minimumPressDuration=.65;
        settingsHold.delegate=self; // yields to the scrub lens over the app rows
        [shadow addGestureRecognizer:settingsHold];
        shadow.accessibilityHint=@"长按打开微珠菜单设置";
        // Dragging the drawer toward its docking edge closes it with the finger.
        UIPanGestureRecognizer *edgePan=[[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                                action:@selector(panelPan:)];
        edgePan.delegate=self;
        [shadow addGestureRecognizer:edgePan];
    }
    BOOL night=FMMenuDark();
    UIColor *shadowTint=UIColor.blackColor;
    shadow.layer.shadowColor=shadowTint.CGColor;
    shadow.layer.shadowOpacity=small?(night?.30:.18):.18;
    shadow.layer.shadowRadius=small?18:22;
    shadow.layer.shadowOffset=CGSizeMake(0,3);
    // Both layouts share the same inward-curved side-notch silhouette.
    CGFloat radius=small?(compact?MIN(25,pw*.33):29):32;
    UIView *glass=[self glass:shadow.bounds radius:radius strong:YES];
    glass.tag=9230; // The drawer morph reshapes this view's clip, rim and shadow.
    if(small) {
        FMAddOrbBackdrop(shadow,self.left);
        FMApplySideNotch(glass,shadow.layer,self.left,compact,NO);
        for(CALayer *layer in glass.layer.sublayers)
            if([layer isKindOfClass:CAShapeLayer.class]) layer.name=@"fm.panel.rim";
    }
    [shadow addSubview:glass];
    // The native material supplies depth; the shared notch adds only its rim.
    UIScrollView *scroll=[[UIScrollView alloc] initWithFrame:CGRectInset(glass.bounds,14,14)];
    scroll.showsVerticalScrollIndicator=NO;
    scroll.alwaysBounceVertical=NO;
    scroll.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    scroll.contentInset=UIEdgeInsetsMake(0,0,4,0);
    [FMGlassContent(glass) addSubview:scroll];
    if(small) {
        // Only the central application list scrolls; header and footer never move.
        if(self.panelShowsHeader) [self buildAppHeader:glass];
        scroll.frame=CGRectMake(compact?3:12,top,pw-(compact?6:24),
                                ph-top-bottom);
        scroll.clipsToBounds=YES;
        [self buildAppFooter:glass];
    }
    UIStackView *stack=small?[self stackOfClass:FMAppRowsStack.class]:[self stack];
    stack.spacing=small?(compact?3:4):10;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor]
    ]];
    if(small) {
        self.appsScroll=scroll;
        scroll.delegate=self;
        // Hold an app for a moment and a glass lens slides over the list (after
        // the wloc dock): slide to pick, let go to switch. Moving before the
        // delay is a scroll or a tap, as before.
        UILongPressGestureRecognizer *scrubPress=[[UILongPressGestureRecognizer alloc]
            initWithTarget:self action:@selector(scrubPress:)];
        scrubPress.minimumPressDuration=.28;
        scrubPress.allowableMovement=10;
        scrubPress.delegate=self;
        [scroll addGestureRecognizer:scrubPress];
        self.appsScrollRestorePending=YES;
        [self appPage:stack];
        CGFloat offset=self.appsScrollOffset;
        dispatch_async(dispatch_get_main_queue(), ^{
            if(self.appsScroll!=scroll || !scroll.superview) return;
            [scroll.superview layoutIfNeeded];
            [scroll layoutIfNeeded];
            CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height+
                                  scroll.adjustedContentInset.bottom);
            [scroll setContentOffset:CGPointMake(0,MIN(MAX(0,offset),maxY)) animated:NO];
            self.appsScrollRestorePending=NO;
        });
    } else {
        self.settingsScroll=scroll;
        [self settingsPage:stack];
        CGFloat offset=self.settingsScrollOffset;
        dispatch_async(dispatch_get_main_queue(), ^{
            if(self.settingsScroll != scroll || !scroll.superview) return;
            [scroll layoutIfNeeded];
            CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height);
            [scroll setContentOffset:CGPointMake(0,MIN(offset,maxY)) animated:NO];
        });
    }
    [self.overlayView addSubview:shadow];
    self.panel=shadow;
    if(small && !self.beadPet && LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetOnDrawer) {
        CGFloat side=MIN(pw,[LCOrbitPetBeadView preferredCapSideForCurrentPetSize]);
        LCOrbitPetBeadView *cap=[[LCOrbitPetBeadView alloc] initWithFrame:CGRectMake((pw-side)/2,-side/2,side,side)
                                                                placement:LCOrbitPetPlacementDrawerCap];
        cap.onLeft=self.left;
        cap.selfUpdateAvailable=self.orbUpdateAvailable;
        [shadow addSubview:cap];
        self.drawerPet=cap;
    }
    // Never reposition the bead when opening a compact drawer.
    // drawOrb uses the saved orbY/onLeft values on both open and close;
    // mutating its center here caused the handle to jump every time.
    shadow.alpha=1;
    shadow.transform=CGAffineTransformMakeScale(actualScale,actualScale);
}
- (void)header:(UIStackView *)stack title:(NSString *)title sub:(NSString *)sub {
    UILabel *a=[self label:title size:22 weight:UIFontWeightBold]; [stack addArrangedSubview:a];
    UILabel *b=[self label:sub size:12 weight:UIFontWeightRegular]; b.textColor=FMThemeColor(FMColorSecondary);
    [stack addArrangedSubview:b]; [self spacer:stack size:8];
}
- (NSArray<NSDictionary*> *)visibleApps {
    // Visibility is not launch eligibility. Keep the current app and blocked
    // entries; controls and the guest service independently guard execution.
    NSMutableArray *found=[self.apps mutableCopy] ?: [NSMutableArray array];
    NSArray *order=[HostDefaults() arrayForKey:Pref(@"menuOrder")];
    if([order isKindOfClass:NSArray.class] && order.count) {
        // indexOfObject: inside the comparator is a linear scan on an NSArray of
        // strings; a 50-app drawer then pays O(n log n * n) string comparisons.
        // Build the first-occurrence table once instead.
        NSMutableDictionary<NSString*,NSNumber*> *rank=[NSMutableDictionary dictionaryWithCapacity:order.count];
        for(NSUInteger i=0;i<order.count;i++) {
            id key=order[i];
            if([key isKindOfClass:NSString.class] && !rank[key]) rank[key]=@(i);
        }
        [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
            BOOL hiddenA=[a[@"hidden"] boolValue];
            BOOL hiddenB=[b[@"hidden"] boolValue];
            if(hiddenA!=hiddenB) return hiddenA?NSOrderedDescending:NSOrderedAscending;
            NSNumber *ar=rank[a[@"identity"] ?: a[@"path"] ?: @""];
            NSNumber *br=rank[b[@"identity"] ?: b[@"path"] ?: @""];
            // Read pre-fix preferences without merging new private/shared keys.
            if(!ar && a[@"path"]) ar=rank[a[@"path"]];
            if(!br && b[@"path"]) br=rank[b[@"path"]];
            NSUInteger ai=ar?ar.unsignedIntegerValue:NSNotFound;
            NSUInteger bi=br?br.unsignedIntegerValue:NSNotFound;
            if(ai!=bi) return ai<bi?NSOrderedAscending:NSOrderedDescending;
            return [a[@"title"] localizedStandardCompare:b[@"title"]];
        }];
    } else {
        [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
            BOOL hiddenA=[a[@"hidden"] boolValue];
            BOOL hiddenB=[b[@"hidden"] boolValue];
            if(hiddenA!=hiddenB) return hiddenA?NSOrderedDescending:NSOrderedAscending;
            return [a[@"title"] localizedStandardCompare:b[@"title"]];
        }];
    }
    return found;
}
// 记录当前活跃页面状态：若处于子 App 则记录该 App；若处于 LiveContainer 主页则记录 @"ui"
- (void)rememberCurrentApp {
    if(FMHostUI()) {
        if([LCOrbitMultitask isEnabled]) {
            id activeWin=[LCOrbitMultitask activeWindow];
            if(!activeWin) {
                // 无活跃子窗口时分两种情况，必须区分：
                // 1) 用户主动关闭了 App（走 forgetWindow，窗口从 TaskWindows 移除），
                //    此时应记录主页 —— 否则「关掉 App 回主页再杀后台」重进会错误拉起旧 App。
                // 2) 系统在后台回收子 App 窗口（只走 didHideWindow，窗口对象仍存活），
                //    此时不能覆盖原值 —— 否则「系统自动杀进程后」会丢记录只进主页。
                if([LCOrbitMultitask windows].count==0) SetPref(@"lastActiveAppKey",@"ui");
                return;
            }
            for(NSDictionary *app in (self.apps.count?self.apps:InstalledAppsCached())) {
                if([LCOrbitMultitask isCurrentGuest:app]) {
                    FMRememberOpenedApp(app);
                    return;
                }
            }
            SetPref(@"lastActiveAppKey",@"ui");
            return;
        } else {
            // 经典模式下的宿主环境即为 LiveContainer 主页
            SetPref(@"lastActiveAppKey",@"ui");
            return;
        }
    }
    // 处于子 App 内部环境
    for(NSDictionary *app in (self.apps.count?self.apps:InstalledAppsCached())) {
        if([LCOrbitGuestService isCurrentGuest:app]) {
            FMRememberOpenedApp(app);
            break;
        }
    }
}
- (NSArray<NSDictionary *> *)orderedAppsForMenu {
    NSArray<NSDictionary *> *apps=[self visibleApps];
    if(!BoolPref(@"recentAppsFirst",NO) || apps.count<2) return apps;
    id preference=[HostDefaults() objectForKey:Pref(@"recentOpenedAppKeys")];
    NSArray *recent=[preference isKindOfClass:NSArray.class]?preference:@[];
    NSMutableArray<NSDictionary *> *sorted=[apps mutableCopy];
    // The comparator used to call isCurrentGuest: twice per comparison (each one
    // realpaths two folders) plus two linear scans. Resolve all three keys once.
    NSMutableSet<NSValue *> *current=[[NSMutableSet alloc] initWithCapacity:apps.count];
    NSMutableDictionary<NSString *,NSNumber *> *recentRank=[NSMutableDictionary dictionaryWithCapacity:recent.count];
    NSMutableDictionary<NSValue *,NSNumber *> *manualRank=[NSMutableDictionary dictionaryWithCapacity:apps.count];
    for(NSUInteger i=0;i<apps.count;i++) {
        NSDictionary *app=apps[i];
        if([LCOrbitGuestService isCurrentGuest:app])
            [current addObject:[NSValue valueWithPointer:(__bridge const void *)app]];
        NSString *key=FMAppKey(app);
        if(key && !recentRank[key]) {
            NSUInteger recentIndex=[recent indexOfObject:key];
            if(recentIndex!=NSNotFound) recentRank[key]=@(recentIndex);
        }
        manualRank[[NSValue valueWithPointer:(__bridge const void *)app]]=@(i);
    }
    [sorted sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        BOOL hiddenA=[a[@"hidden"] boolValue];
        BOOL hiddenB=[b[@"hidden"] boolValue];
        if(hiddenA!=hiddenB) return hiddenA?NSOrderedDescending:NSOrderedAscending;
        BOOL currentA=[current containsObject:[NSValue valueWithPointer:(__bridge const void *)a]];
        BOOL currentB=[current containsObject:[NSValue valueWithPointer:(__bridge const void *)b]];
        if(currentA!=currentB) return currentA?NSOrderedAscending:NSOrderedDescending;
        NSNumber *ra=recentRank[FMAppKey(a)]?:nil, *rb=recentRank[FMAppKey(b)]?:nil;
        NSUInteger indexA=ra?ra.unsignedIntegerValue:NSNotFound;
        NSUInteger indexB=rb?rb.unsignedIntegerValue:NSNotFound;
        if(indexA!=indexB) return indexA<indexB?NSOrderedAscending:NSOrderedDescending;
        NSNumber *ma=manualRank[[NSValue valueWithPointer:(__bridge const void *)a]];
        NSNumber *mb=manualRank[[NSValue valueWithPointer:(__bridge const void *)b]];
        NSUInteger manualA=ma?ma.unsignedIntegerValue:NSNotFound;
        NSUInteger manualB=mb?mb.unsignedIntegerValue:NSNotFound;
        return manualA<manualB?NSOrderedAscending:manualA>manualB?NSOrderedDescending:NSOrderedSame;
    }];
    return sorted;
}
- (NSArray<NSString*> *)favorites {
    NSArray *v=[HostDefaults() arrayForKey:Pref(@"favoritePaths")];
    return [v isKindOfClass:NSArray.class]?v:@[];
}
- (NSArray<NSString*> *)unavailableFavorites {
    // Guest inventories can be partial. Expose absent identities for explicit
    // removal without assuming that a missing entry has been uninstalled.
    NSMutableArray *missing=[NSMutableArray array];
    NSArray *apps=[self visibleApps];
    for(NSString *key in [self favorites]) {
        BOOL found=NO;
        for(NSDictionary *app in apps)
            if([key isEqualToString:FMAppKey(app)] || [key isEqualToString:app[@"path"]]) {
                found=YES;break;
            }
        if(!found) [missing addObject:key];
    }
    return missing;
}
- (void)appPage:(UIStackView *)stack {
    NSArray<NSDictionary*> *apps=[self orderedAppsForMenu];
    NSMutableArray<NSDictionary *> *normalApps=[NSMutableArray array];
    NSMutableArray<NSDictionary *> *hiddenApps=[NSMutableArray array];
    for(NSDictionary *app in apps) {
        if([app[@"hidden"] boolValue]) [hiddenApps addObject:app];
        else [normalApps addObject:app];
    }
    NSArray<NSDictionary *> *displayApps = apps;
    if(hiddenApps.count > 1 && !_hiddenAppsExpanded) {
        displayApps = normalApps;
    }

    if(BoolPref(@"compactMode",NO)) {
        if(hiddenApps.count >= 2 && _hiddenAppsExpanded) {
            [self addRow:[self compactHiddenCollapseBarWithCount:hiddenApps.count] height:22 to:stack];
        }
        for(NSDictionary *app in displayApps) {
            // Preserve the 63pt full-width hit area, independent of the
            // smaller 46pt icon and its painted backing.
            UIControl *row=[[UIControl alloc] initWithFrame:CGRectMake(0,0,88,63)];
            row.backgroundColor=UIColor.clearColor;
            // The 63pt row stays clickable, but its painted backing is inset
            // around the app icon so compact/single-task tiles feel lighter. The plate
            // used to be drawn in the LC host only; it is what gives an icon its seat on
            // the glass, so it is a setting now and a Guest gets one too.
            if(FMHostUI() && BoolPref(@"iconFrame",NO)) {
                UIView *backing=[UIView new];
                backing.translatesAutoresizingMaskIntoConstraints=NO;
                backing.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:
                    FMClearGlassEnabled()?.64:.74];
                backing.layer.cornerRadius=14;
                backing.userInteractionEnabled=NO;
                [row addSubview:backing];
                [NSLayoutConstraint activateConstraints:@[
                    [backing.centerXAnchor constraintEqualToAnchor:row.centerXAnchor],
                    [backing.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
                    [backing.widthAnchor constraintEqualToConstant:54],
                    [backing.heightAnchor constraintEqualToConstant:54]
                ]];
            }
            row.accessibilityLabel=FMAppCaption(app);
            row.accessibilityTraits=UIAccessibilityTraitButton;
            row.enabled=![LCOrbitGuestService isCurrentGuest:app];
            CGFloat iconSize=FMMenuStyleValue(@"menuCompactIconSize");
            UIView *icon=[self iconViewForApp:app size:iconSize];
            icon.translatesAutoresizingMaskIntoConstraints=NO;
            [row addSubview:icon];
            [NSLayoutConstraint activateConstraints:@[
                [icon.centerXAnchor constraintEqualToAnchor:row.centerXAnchor],
                [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
                [icon.widthAnchor constraintEqualToConstant:iconSize],
                [icon.heightAnchor constraintEqualToConstant:iconSize]
            ]];
            objc_setAssociatedObject(row,@selector(switchFromRow:),
                                     app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [row addTarget:self action:@selector(switchFromRow:)
                forControlEvents:UIControlEventTouchUpInside];
            if([LCOrbitMultitask isRunningGuest:app]) {
                CGFloat closeSize=MIN(32,24/MAX(.70,self.panelContentScale?:1));
                UIView *container=[[UIView alloc] initWithFrame:CGRectMake(0,0,70,63)];
                // A bounded corner target preserves the icon's center for
                // switching and keeps running/nonrunning rows equally tall.
                row.translatesAutoresizingMaskIntoConstraints=NO;
                [container addSubview:row];
                [NSLayoutConstraint activateConstraints:@[
                    [row.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
                    [row.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
                    [row.topAnchor constraintEqualToAnchor:container.topAnchor],
                    [row.heightAnchor constraintEqualToConstant:63]
                ]];
                UIButton *close=[FMCloseHitButton buttonWithType:UIButtonTypeCustom];
                close.translatesAutoresizingMaskIntoConstraints=NO;
                close.contentHorizontalAlignment=UIControlContentHorizontalAlignmentRight;
                close.contentVerticalAlignment=UIControlContentVerticalAlignmentTop;
                UIImageSymbolConfiguration *symbol=[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
                [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:symbol] forState:UIControlStateNormal];
                close.tintColor=UIColor.systemRedColor;
                close.accessibilityLabel=[@"关闭 " stringByAppendingString:FMAppCaption(app)];
                objc_setAssociatedObject(close,@selector(closeTaskFromButton:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [close addTarget:self action:@selector(closeTaskFromButton:) forControlEvents:UIControlEventTouchUpInside];
                [container addSubview:close];
                [NSLayoutConstraint activateConstraints:@[
                    [close.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-2],
                    [close.topAnchor constraintEqualToAnchor:container.topAnchor],
                    [close.widthAnchor constraintEqualToConstant:closeSize],
                    [close.heightAnchor constraintEqualToConstant:closeSize]
                ]];
                [self addRow:container height:63 to:stack];
            } else [self addRow:row height:63 to:stack];
        }
        if(hiddenApps.count >= 2 && !_hiddenAppsExpanded) {
            CGFloat iconSize=FMMenuStyleValue(@"menuCompactIconSize");
            CGFloat totalHeight=(hiddenApps.count - 1) * 14.0 + iconSize;
            UIView *deck=[self compactHiddenAppsStackView:hiddenApps];
            [self addRow:deck height:totalHeight to:stack];
        }
    } else {
        if(hiddenApps.count >= 2 && _hiddenAppsExpanded) {
            [self addRow:[self standardHiddenCollapseBarWithCount:hiddenApps.count] height:26 to:stack];
        }
        for(NSDictionary *app in displayApps) {
            [self addRow:[self appRow:app] height:[self appRowHeight] to:stack];
        }
        if(hiddenApps.count >= 2 && !_hiddenAppsExpanded) {
            CGFloat rowHeight=[self appRowHeight];
            CGFloat totalHeight=(hiddenApps.count - 1) * 22.0 + rowHeight;
            UIView *deck=[self standardHiddenAppsStackView:hiddenApps];
            [self addRow:deck height:totalHeight to:stack];
        }
    }
    if(!apps.count) {
        UILabel *empty=[self label:@"暂无应用" size:13 weight:UIFontWeightMedium];
        empty.textAlignment=NSTextAlignmentCenter;
        empty.textColor=FMClearGlassEnabled()?FMThemeColor(FMColorText):FMThemeColor(FMColorSecondary);
        [self addRow:empty height:BoolPref(@"compactMode",NO)?68:[self appRowHeight] to:stack];
    }
}
- (void)buildAppHeader:(UIView *)glass {
    for(UIView *tile in self.appsHeaderTiles) [tile removeFromSuperview];
    self.appsHeaderGlass=glass;
    NSMutableArray<UIView *> *tiles=[NSMutableArray array];
    CGFloat w=glass.bounds.size.width, inner=w-24;
    // Favorites show icons only; app names remain available to VoiceOver.
    NSArray<NSDictionary *> *pinned=[self pinnedApps];
    BOOL compact=BoolPref(@"compactMode",NO);
    CGFloat gap=4,cell=(inner-gap*3)/4;
    // Fewer than four sit in the middle instead of leaving the whole gap at one end.
    CGFloat left=12+(inner-(cell*pinned.count+gap*(pinned.count?pinned.count-1:0)))*.5;
    for(NSUInteger i=0;i<pinned.count;i++) {
        NSDictionary *app=pinned[i];
        UIControl *tile=[[UIControl alloc] initWithFrame:
            CGRectMake(left+i*(cell+gap),[self menuHeadroom:compact]+2,cell,compact?48:40)];
        tile.backgroundColor=UIColor.clearColor;
        CGFloat iconSize=compact?40:32;
        UIView *icon=[self iconViewForApp:app size:iconSize];
        icon.frame=CGRectMake((cell-iconSize)*.5,4,iconSize,iconSize);
        icon.userInteractionEnabled=NO;
        [tile addSubview:icon];
        objc_setAssociatedObject(tile,@selector(switchFromRow:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [tile addTarget:self action:@selector(switchFromRow:) forControlEvents:UIControlEventTouchUpInside];
                tile.accessibilityLabel=FMAppCaption(app);
        tile.accessibilityTraits=UIAccessibilityTraitButton;
        tile.enabled=![LCOrbitGuestService isCurrentGuest:app];
        [FMGlassContent(glass) addSubview:tile];
        [tiles addObject:tile];
    }
    if(tiles.count) {
        CGFloat y=CGRectGetMaxY(tiles.lastObject.frame)+8;
        UIView *separator=FMMakeGlowSeparator(CGRectMake(12,y,inner,1.0));
        [FMGlassContent(glass) addSubview:separator];
        [tiles addObject:separator];
    }
    self.appsHeaderTiles=tiles;
}

- (void)toggleHiddenAppsExpansion {
    _hiddenAppsExpanded = !_hiddenAppsExpanded;
    FMHaptic(UIImpactFeedbackStyleLight,.40);
    [UIView transitionWithView:self.appsScroll duration:0.32 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
        [self refreshAppsContent];
    } completion:nil];
}

- (UIView *)compactHiddenAppsStackView:(NSArray<NSDictionary *> *)hiddenApps {
    CGFloat iconSize=FMMenuStyleValue(@"menuCompactIconSize");
    CGFloat step=14.0;
    CGFloat totalHeight=(hiddenApps.count - 1) * step + iconSize;
    UIControl *stackControl=[UIControl new];
    stackControl.translatesAutoresizingMaskIntoConstraints=NO;
    stackControl.backgroundColor=UIColor.clearColor;

    for(NSInteger i=0; i<hiddenApps.count; i++) {
        NSDictionary *app=hiddenApps[i];
        UIView *icon=[self iconViewForApp:app size:iconSize];
        icon.translatesAutoresizingMaskIntoConstraints=NO;
        icon.userInteractionEnabled=NO;
        [stackControl addSubview:icon];

        [NSLayoutConstraint activateConstraints:@[
            [icon.centerXAnchor constraintEqualToAnchor:stackControl.centerXAnchor],
            [icon.topAnchor constraintEqualToAnchor:stackControl.topAnchor constant:i * step],
            [icon.widthAnchor constraintEqualToConstant:iconSize],
            [icon.heightAnchor constraintEqualToConstant:iconSize]
        ]];
    }
    [stackControl addTarget:self action:@selector(toggleHiddenAppsExpansion) forControlEvents:UIControlEventTouchUpInside];
    return stackControl;
}

- (UIView *)compactHiddenCollapseBarWithCount:(NSUInteger)count {
    UIControl *bar=[UIControl new];
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    bar.backgroundColor=UIColor.clearColor;
    UIImageView *chevron=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"chevron.compact.up"]];
    chevron.translatesAutoresizingMaskIntoConstraints=NO;
    chevron.tintColor=FMThemeColor(FMColorSecondary);
    chevron.contentMode=UIViewContentModeScaleAspectFit;
    chevron.userInteractionEnabled=NO;
    [bar addSubview:chevron];
    [NSLayoutConstraint activateConstraints:@[
        [chevron.centerXAnchor constraintEqualToAnchor:bar.centerXAnchor],
        [chevron.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [chevron.widthAnchor constraintEqualToConstant:24],
        [chevron.heightAnchor constraintEqualToConstant:20]
    ]];
    [bar addTarget:self action:@selector(toggleHiddenAppsExpansion) forControlEvents:UIControlEventTouchUpInside];
    return bar;
}

- (UIView *)standardHiddenAppsStackView:(NSArray<NSDictionary *> *)hiddenApps {
    CGFloat rowHeight=[self appRowHeight];
    CGFloat step=22.0;
    CGFloat totalHeight=(hiddenApps.count - 1) * step + rowHeight;
    UIControl *stackControl=[UIControl new];
    stackControl.translatesAutoresizingMaskIntoConstraints=NO;
    stackControl.backgroundColor=UIColor.clearColor;

    for(NSInteger i=0; i<hiddenApps.count; i++) {
        NSDictionary *app=hiddenApps[i];
        UIView *card=[self appRow:app];
        card.translatesAutoresizingMaskIntoConstraints=NO;
        card.userInteractionEnabled=NO;
        card.layer.borderWidth=0.5;
        card.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:
                                FMMenuDark()?.20:.35].CGColor;
        [stackControl addSubview:card];

        [NSLayoutConstraint activateConstraints:@[
            [card.leadingAnchor constraintEqualToAnchor:stackControl.leadingAnchor],
            [card.trailingAnchor constraintEqualToAnchor:stackControl.trailingAnchor],
            [card.topAnchor constraintEqualToAnchor:stackControl.topAnchor constant:i * step],
            [card.heightAnchor constraintEqualToConstant:rowHeight]
        ]];
    }
    [stackControl addTarget:self action:@selector(toggleHiddenAppsExpansion) forControlEvents:UIControlEventTouchUpInside];
    return stackControl;
}

- (UIView *)standardHiddenCollapseBarWithCount:(NSUInteger)count {
    UIControl *bar=[UIControl new];
    bar.translatesAutoresizingMaskIntoConstraints=NO;
    bar.backgroundColor=UIColor.clearColor;

    UILabel *title=[self label:[NSString stringWithFormat:@"已隐藏应用 (%lu)", (unsigned long)count] size:11 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    title.textColor=FMThemeColor(FMColorSecondary);
    title.userInteractionEnabled=NO;
    [bar addSubview:title];

    UIImageView *chevron=[[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"chevron.up"]];
    chevron.translatesAutoresizingMaskIntoConstraints=NO;
    chevron.tintColor=FMThemeColor(FMColorSecondary);
    chevron.contentMode=UIViewContentModeScaleAspectFit;
    chevron.userInteractionEnabled=NO;
    [bar addSubview:chevron];

    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:14],
        [title.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [chevron.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-14],
        [chevron.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [chevron.widthAnchor constraintEqualToConstant:16],
        [chevron.heightAnchor constraintEqualToConstant:16]
    ]];

    [bar addTarget:self action:@selector(toggleHiddenAppsExpansion) forControlEvents:UIControlEventTouchUpInside];
    return bar;
}

// The apps pinned as favorites, in the order they were pinned, at most four. Empty when
// every app is pinned: the strip is a shortcut into a longer list, and repeating the whole
// list above the rows would only say the same thing twice.
- (NSArray<NSDictionary *> *)pinnedApps {
    NSArray<NSDictionary *> *apps=[self visibleApps];
    NSMutableArray<NSDictionary *> *pinned=[NSMutableArray array];
    for(NSString *key in [self favorites]) for(NSDictionary *item in apps)
        if(([key isEqualToString:FMAppKey(item)] || [key isEqualToString:item[@"path"]]) && pinned.count<4) {
            [pinned addObject:item];
            break;
        }
    return pinned.count<apps.count?pinned:@[];
}
- (void)buildAppFooter:(UIView *)glass {
    BOOL compact=BoolPref(@"compactMode",NO);
    NSMutableArray<NSArray*> *items=[NSMutableArray array];
    if(compact) {
        [items addObject:@[@"house.fill",NSStringFromSelector(@selector(compactReturnHome)),@"返回首页"]];
        // AVKit's PiP close affordance varies across iOS versions. Give the
        // compact drawer an explicit stop control only while PiP is active.
        if([LCOrbitMultitask isPiPActive])
            [items addObject:@[@"pip.exit",NSStringFromSelector(@selector(closePictureInPicture)),@"关闭画中画"]];
    } else {
        if([LCOrbitMultitask isEnabled]) {
            [items addObject:@[@"house.fill",NSStringFromSelector(@selector(goHome)),@"返回 LC，保留运行任务"]];
            [items addObject:@[@"xmark.circle",NSStringFromSelector(@selector(closeMultitaskGuest)),@"关闭当前任务"]];
            if([LCOrbitMultitask isPiPActive])
                [items addObject:@[@"pip.exit",NSStringFromSelector(@selector(closePictureInPicture)),@"关闭画中画"]];
        }
        if(!FMHostUI()) {
            if(BoolPref(@"showRestart",YES))
                [items addObject:@[@"arrow.clockwise",NSStringFromSelector(@selector(restart)),@"重新启动"]];
            [items addObject:@[@"house.fill",NSStringFromSelector(@selector(goHome)),@"返回 LiveContainer"]];
        }
        [items addObjectsFromArray:@[
            @[@"gearshape.fill",NSStringFromSelector(@selector(openSettings)),@"设置"],
            @[self.left?@"chevron.compact.left":@"chevron.compact.right",NSStringFromSelector(@selector(toggle)),@"收起菜单"]
        ]];
    }
    CGFloat w=glass.bounds.size.width;
    CGFloat height=self.panelFooterHeight;
    UIView *footer=[[UIView alloc] initWithFrame:CGRectMake(compact?3:12,
                       glass.bounds.size.height-height-6-(compact?22:28),w-(compact?6:24),height)];
    footer.backgroundColor=UIColor.clearColor;
    footer.tag=9232; // The drawer pop-in animates its buttons one by one.
    [FMGlassContent(glass) addSubview:footer];
    if(compact) {
        // Keep one continuous drawer shell rather than nesting another
        // pill-shaped control panel inside it.
        UIView *separator=FMMakeGlowSeparator(CGRectMake(13,0,footer.bounds.size.width-26,1.0));
        [footer addSubview:separator];
    }
    CGFloat slot=compact?(height-4)/MAX(1,items.count):footer.bounds.size.width/items.count;
    for(NSUInteger i=0;i<items.count;i++) {
        NSArray *spec=items[i];
        CGRect hit=compact?
            CGRectMake(0,4+i*slot,footer.bounds.size.width,slot):
            CGRectMake(i*slot,0,slot,height);
        UIControl *button=[[UIControl alloc] initWithFrame:hit];
        button.backgroundColor=UIColor.clearColor;
        button.accessibilityLabel=spec[2];
        button.accessibilityTraits=UIAccessibilityTraitButton;
        button.accessibilityHint=@"轻触执行";
        CGFloat tileSize=compact?50:36;
        UIView *tile=[[UIView alloc] initWithFrame:
            CGRectMake((hit.size.width-tileSize)*.5,(hit.size.height-tileSize)*.5,
                       tileSize,tileSize)];
        if(!compact) {
            button.frame=CGRectOffset(tile.frame,hit.origin.x,hit.origin.y);
            tile.frame=button.bounds;
        }
        tile.layer.cornerRadius=tileSize*.26;
        tile.layer.cornerCurve=kCACornerCurveContinuous;
        tile.backgroundColor=compact?[UIColor.whiteColor colorWithAlphaComponent:FMMenuDark()?.10:.18]:FMClearGlassEnabled()?
            [FMThemeColor(FMColorTool) colorWithAlphaComponent:
                 UIAccessibilityIsReduceTransparencyEnabled()?.94:.48]:
            FMThemeColor(FMColorTool);
        tile.userInteractionEnabled=NO;
        tile.layer.borderWidth=.8;
        tile.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:
                                  FMMenuDark()?.55:.28].CGColor;
        // The exact same optical tile size/radius rhythm as the Guest icons.
        tile.layer.shadowColor=UIColor.blackColor.CGColor;
        tile.layer.shadowOpacity=FMMenuDark()?.20:.09;
        tile.layer.shadowRadius=3;
        [button addSubview:tile];
        UIImageSymbolConfiguration *conf=[UIImageSymbolConfiguration
           configurationWithPointSize:compact?23:22 weight:UIImageSymbolWeightSemibold];
        UIImageView *glyph=[[UIImageView alloc] initWithImage:
                                     [UIImage systemImageNamed:spec[0] withConfiguration:conf]];
        glyph.frame=CGRectInset(tile.bounds,compact?12:7,compact?12:7);
        glyph.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        glyph.contentMode=UIViewContentModeScaleAspectFit;
        BOOL easterEgg=BoolPref(@"easterEggIOSTheme",NO);
        glyph.tintColor=compact?FMThemeColor(FMColorText):(FMClearGlassEnabled()||easterEgg)?FMThemeColor(FMColorText):FMAccent();
        glyph.userInteractionEnabled=NO;
        [tile addSubview:glyph];
        [button addTarget:self action:NSSelectorFromString(spec[1])
                    forControlEvents:UIControlEventTouchUpInside];
        if([spec[0] isEqualToString:@"house.fill"]) {
            UILongPressGestureRecognizer *homeHold=[[UILongPressGestureRecognizer alloc]
                initWithTarget:self action:@selector(holdHomeButton:)];
            homeHold.minimumPressDuration=0.38;
            [button addGestureRecognizer:homeHold];
        }
        [footer addSubview:button];
    }
}
- (void)refreshUI {
    if(self.settingsWindow) [self updateSettingsContent];
    else [self draw];
}
- (void)refreshInventoryInBackground {
    if(self.inventoryRefreshPending || !self.window) return;
    self.inventoryRefreshPending=YES;
    UIWindow *window=self.window;
    NSArray *previousApps=self.apps;
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSArray *apps=nil;
        [LCOrbitStorage beginReadSnapshot:nil];
        @try { apps=InstalledApps(); }
        @finally { [LCOrbitStorage endReadSnapshot]; }
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) manager=weakSelf;
            if(!manager) return;
            manager.inventoryRefreshPending=NO;
            if(manager.window!=window || manager.apps!=previousApps) return;
            manager.apps=apps?:@[];
            if(manager.isOpen && manager.panel) [manager requestAppsRefresh];
        });
    });
}
// A task closing changes only the running badges/actions, not the drawer's
// glass, layout, handle, or scroll view. Update those rows in-place instead
// of tearing down the entire overlay (which caused a visible glass flash).
- (void)refreshAppsContent {
    FMBeginPreferenceSnapshot();
    @try {
    if(!self.isOpen || !self.panel || !self.appsScroll ||
       ![self.page isEqualToString:@"apps"]) return;
    UIScrollView *scroll=self.appsScroll;
    UIStackView *stack=nil;
    for(UIView *view in scroll.subviews)
        if([view isKindOfClass:UIStackView.class]) {stack=(UIStackView *)view;break;}
    if(!stack) { [self draw];return; }
    [self endScrubAnimated:NO]; // its rows are about to be replaced
    [self captureAppsScroll];
    CGFloat saved=self.appsScrollOffset;
    self.appsScrollRestorePending=YES;
    for(UIView *row in [stack.arrangedSubviews copy]) {
        [stack removeArrangedSubview:row];
        [row removeFromSuperview];
    }
    [self appPage:stack];
    if(self.appsHeaderGlass) [self buildAppHeader:self.appsHeaderGlass];
    [scroll layoutIfNeeded];
    CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height+
                          scroll.adjustedContentInset.bottom);
    [scroll setContentOffset:CGPointMake(0,MIN(MAX(0,saved),maxY)) animated:NO];
    self.appsScrollRestorePending=NO;
    } @finally { FMEndPreferenceSnapshot(); }
}
- (void)requestAppsRefresh {
    // didActivateWindow and forgetWindow may notify during one close. Merge
    // their updates into a single frame, preserving the native glass shell.
    if(self.appsRefreshScheduled) return;
    self.appsRefreshScheduled=YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.appsRefreshScheduled=NO;
        if(self.isOpen && self.panel && self.appsScroll &&
           [LCOrbitMultitask shouldShowFloatingMenu]) [self refreshAppsContent];
        else if(![LCOrbitMultitask shouldShowFloatingMenu]) [self draw];
    });
}
- (void)holdHomeButton:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state!=UIGestureRecognizerStateBegan) return;
    FMHaptic(UIImpactFeedbackStyleLight,.40);
    FMLog(@"settings-gesture",@"home-button-long-press");
    [self openSettings];
}
- (void)openSettings {
    [self openSettingsInScene:self.window.windowScene?:[self foregroundScene]];
}
- (void)openSettingsInScene:(UIWindowScene *)scene {
    if(self.settingsWindow || !scene) return;
    if(!self.orbitContext) self.orbitContext=[LCOrbitCore sharedCore].context;
    // The Guest is still running, but its window must not receive any taps
    // while native navigation is open. This is a separate opaque UIWindow.
    [self persistAppsScroll];
    self.page=@"settings";
    self.isOpen=NO;
    [self removePanel];
    [self.orb removeFromSuperview];self.orb=nil;
    self.previousKeyWindow=nil;
    for(UIWindow *candidate in scene.windows) {
        if(candidate.isKeyWindow && candidate!=self.window) {
            self.previousKeyWindow=candidate;
            break;
        }
    }
    [self.orbitContext.overlays setModule:@"FloatingMenu" visible:NO];
    UIWindow *settings=[[UIWindow alloc] initWithWindowScene:scene];
    settings.frame=scene.coordinateSpace.bounds;
    settings.windowLevel=UIWindowLevelNormal+90;
    settings.backgroundColor=FMThemeColor(FMColorBackground);
    settings.overrideUserInterfaceStyle=FMMenuOverride();
    FMSettingsRootController *home=[FMSettingsRootController new];
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:home];
    nav.navigationBar.prefersLargeTitles=YES;
    FMApplyNavigationTheme(nav);
    home.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"chevron.left"] style:UIBarButtonItemStylePlain
        target:self action:@selector(closeSettings)];
    home.navigationItem.leftBarButtonItem.accessibilityLabel=@"返回";
    settings.rootViewController=nav;
    self.settingsNavigation=nav;
    self.settingsWindow=settings;
    [settings makeKeyAndVisible];
    self.orbPreviewHost=[[UIView alloc] initWithFrame:settings.bounds];
    self.orbPreviewHost.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.orbPreviewHost.userInteractionEnabled=NO;
    self.orbPreviewHost.accessibilityElementsHidden=YES;
    [settings addSubview:self.orbPreviewHost];
    [self refreshOrbPreview];
    [self updateEasterEggSnowEffect];
    FMLog(@"settings-open",@"navigation-window");
}
- (void)closeSettings {
    if(!self.settingsWindow) return;
    [self stopEasterEggSnowEffect];
    UIWindow *prior=self.previousKeyWindow;
    UIWindow *old=self.settingsWindow;
    UIWindowScene *scene=old.windowScene;
    [self.orbPreviewHost removeFromSuperview];self.orbPreviewHost=nil;self.dimensionsPreview=nil;
    self.settingsWindow=nil;
    self.settingsNavigation=nil;
    self.previousKeyWindow=nil;
    old.hidden=YES;
    old.rootViewController=nil;
    BOOL visible=[LCOrbitMultitask shouldShowFloatingMenu];
    [self.orbitContext.overlays setModule:@"FloatingMenu" visible:visible];
    if(prior && prior!=old && !prior.hidden) [prior makeKeyWindow];
    else {
        // Try to return keyboard status to a normal Guest window.
        for(UIWindow *candidate in scene.windows) {
            if(candidate!=self.window && candidate!=old && !candidate.hidden &&
               candidate.windowLevel<UIWindowLevelAlert) {
                [candidate makeKeyWindow]; break;
            }
        }
    }
    self.page=@"apps";
    self.isOpen=visible;
    self.apps=InstalledAppsCached();
    if(visible) { [self rememberCurrentApp]; [self loadAppsScroll]; }
    FMLog(@"settings-close",FMHostUI()?@"lc-host-foreground":@"guest-foreground");
    [self draw];
}
- (UIView *)orbPreviewWithFrame:(CGRect)frame left:(BOOL)left {
    CGFloat w=frame.size.width,h=frame.size.height;
    UIView *body=[[UIView alloc] initWithFrame:frame];
    body.tag=9211;body.userInteractionEnabled=NO;
    if(LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead) {
        // 宠物形态的预览：只画宠物本身，没有胶囊外壳。
        LCOrbitPetBeadView *pet=[[LCOrbitPetBeadView alloc] initWithFrame:body.bounds
                                                                placement:LCOrbitPetPlacementBead];
        pet.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        pet.onLeft=left;
        pet.selfUpdateAvailable=self.orbUpdateAvailable;
        FMConnectPetMotion(pet,body);
        [body addSubview:pet];
        return body;
    }
    FMAddOrbBackdrop(body,left);
    UIView *glass=[self glass:body.bounds radius:w*.5 strong:NO];
    // The same accent shadow the real bead casts (the outline sets the shadow path).
    body.layer.shadowColor=FMAccent().CGColor;
    body.layer.shadowOpacity=.24;body.layer.shadowRadius=6;
    body.layer.shadowOffset=CGSizeMake(0,1);
    FMApplySideNotch(glass,body.layer,left,YES,YES);
    FMAddOrbCapsule(glass,left);
    [self addPetToBead:glass left:left];
    [body addSubview:glass];
    UIView *line=FMOrbLine(body.bounds, left);
    [glass addSubview:line];
    BOOL redEnabled=BoolPref(@"autoCheckUpdate",YES) && BoolPref(@"redBreathingLight",YES);
    BOOL blueEnabled=BoolPref(@"blueBreathingLight",NO);
    BOOL redPulse = redEnabled && self.orbUpdateAvailable;
    BOOL bluePulse = blueEnabled && !redPulse;
    if(redPulse || bluePulse) {
        FMApplyOrbLineAnimation(line, redPulse, bluePulse);
    }
    CGFloat alpha=BoolPref([@"override." stringByAppendingString:GuestID()],NO)?
        FloatPref([@"appAlpha." stringByAppendingString:GuestID()],FloatPref(@"idleAlpha",.72)):
        FloatPref(@"idleAlpha",.72);
    body.alpha=Clamp(alpha,.25,1);
    return body;
}
- (void)refreshOrbPreview {
    UIView *host=self.orbPreviewHost;if(!host) return;
    host.hidden=self.dimensionsPreview!=nil;
    if(host.hidden) return;
    if(self.settingsWindow) host.frame=self.settingsWindow.bounds;
    for(UIView *view in [host.subviews copy]) [view removeFromSuperview];
    BOOL petForm=LCOrbitPetRuntime.sharedRuntime.shouldDisplayPetInBead;
    CGFloat w=petForm?(CGFloat)LCOrbitClampPetSize((NSInteger)lround(FloatPref(@"petSize",85))):self.orbWidth;
    CGFloat h=petForm?w:self.orbHeight;
    CGFloat position=Clamp(FloatPref(@"orbY",self.orbY>0?self.orbY:.5),.1,.9);
    CGFloat y=Clamp(host.bounds.size.height*position-h*.5,0,MAX(0,host.bounds.size.height-h));
    BOOL left=BoolPref(@"onLeft",self.left);
    CGFloat originX=petForm?FMPetCenterX(host,LCOrbitPetPositionVisible,left,w)-w*.5:
        (left?0:host.bounds.size.width-w);
    if(petForm) y=FMPetCenterY(host,h,CGRectGetMinY(host.bounds)+host.bounds.size.height*position)-h*.5;
    [host addSubview:[self orbPreviewWithFrame:CGRectMake(originX,y,w,h) left:left]];
}
- (void)updateSettingsContent {
    [self refreshOrbPreview];
    [self updateEasterEggSnowEffect];
    self.settingsWindow.backgroundColor=FMThemeColor(FMColorBackground);
    FMApplyNavigationTheme(self.settingsNavigation);
    // Refresh all loaded pages so Back never reveals the previous palette.
    for(UIViewController *controller in self.settingsNavigation.viewControllers) {
        if(!controller.isViewLoaded) continue;
        controller.view.backgroundColor=FMThemeColor(FMColorBackground);
        if([controller isKindOfClass:FMSettingsSectionController.class])
            [(FMSettingsSectionController*)controller rebuild];
        else if([controller isKindOfClass:FMSettingsRootController.class])
            [(FMSettingsRootController*)controller rebuild];
        else if([controller isKindOfClass:FMDockSettingsController.class])
            [(FMDockSettingsController*)controller rebuild];
        else if([controller conformsToProtocol:@protocol(LCOrbitThemedPage)])
            [(id<LCOrbitThemedPage>)controller updateSettingsTheme:FMCurrentSettingsTheme()];
        else if([controller isKindOfClass:LCOrbitSharedTweaksViewController.class])
            [(LCOrbitSharedTweaksViewController*)controller
                updateBackground:FMThemeColor(FMColorBackground)
                surface:FMThemeColor(FMColorSurface)
                text:FMThemeColor(FMColorText)
                secondary:FMThemeColor(FMColorSecondary)
                accent:FMAccent()];
    }
}
- (UIViewController *)topSettingsPresenter {
    return self.settingsNavigation.topViewController ?: self.settingsWindow.rootViewController;
}
- (void)pickAppearanceMode {
    NSInteger current=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
    if(current<0 || current>2) current=0;
    __weak typeof(self) weakSelf=self;
    [LCOrbitValuePickerSheet presentFrom:[self topSettingsPresenter]
                                   title:@"外观模式"
                                 options:LCOrbitAppearanceModeOptions()
                           selectedIndex:current
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        [weakSelf applyAppearanceModeIndex:index];
    }];
}
- (void)applyAppearanceModeIndex:(NSInteger)mode {
    if(mode<0 || mode>2) return;
    SetPref(@"appearanceMode",@(mode));
    dispatch_async(dispatch_get_main_queue(), ^{
        UIUserInterfaceStyle style=FMMenuOverride();
        self.overlayView.overrideUserInterfaceStyle=style;
        if(self.settingsWindow) self.settingsWindow.overrideUserInterfaceStyle=style;
        [self draw];
        [self updateSettingsContent];
    });
}
- (void)pickMultitaskSwitchMode {
    if(!FMHostUI() || ![LCOrbitMultitask isEnabled]) return;
    NSInteger current=[LCOrbitMultitask usesAdaptiveSwitcher]?2:([LCOrbitMultitask usesSystemMenu]?0:1);
    __weak typeof(self) weakSelf=self;
    [LCOrbitValuePickerSheet presentFrom:[self topSettingsPresenter]
                                   title:@"切换模式"
                                 options:LCOrbitMultitaskSwitchModeOptions()
                           selectedIndex:current
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        [weakSelf applyMultitaskModeIndex:index];
    }];
}
- (void)applyMultitaskModeIndex:(NSInteger)index {
    NSError *error=nil;
    BOOL saved=(index==2)?[LCOrbitMultitask setUseAdaptiveSwitcher:YES error:&error]:
        [LCOrbitMultitask setUseSystemMenu:(index==0) error:&error];
    if(!saved) {
        [self showMessage:@"无法切换多任务菜单" details:error.localizedDescription?:@"当前 LC 不支持此功能。"];
    } else {
        FMLog(@"multitask-mode",index==2?@"adaptive":(index==1?@"bead-fullscreen":@"lc-system"));
    }
    [self refreshUI];
}
- (void)pickMultitaskPresentation {
    if(!FMHostUI()) return;
    NSInteger current=[LCOrbitMultitask taskSwitcherPresentation];
    __weak typeof(self) weakSelf=self;
    [LCOrbitValuePickerSheet presentFrom:[self topSettingsPresenter]
                                   title:@"呈现方式"
                                 options:LCOrbitPresentationOptions()
                           selectedIndex:current
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        [weakSelf applyMultitaskPresentationIndex:index];
    }];
}
- (void)applyMultitaskPresentationIndex:(NSInteger)index {
    NSError *error=nil;
    NSInteger presentation=(index==1)?1:0;
    if(![LCOrbitMultitask setTaskSwitcherPresentation:presentation error:&error]) {
        [self showMessage:@"无法切换任务呈现方式" details:error.localizedDescription?:@"当前 LC 宿主暂不支持此模式。"];
    } else {
        FMLog(@"multitask-presentation",presentation==1?@"ipad":@"iphone");
    }
    [self refreshUI];
}
- (void)pickGuestUIKitDiagnostics {
    NSInteger current=[LCOrbitGuestUIKitDiagnostics isEnabled]?1:0;
    __weak typeof(self) weakSelf=self;
    [LCOrbitValuePickerSheet presentFrom:[self topSettingsPresenter]
                                   title:@"Guest UIKit 诊断"
                                 options:LCOrbitGuestDiagnosticsOptions()
                           selectedIndex:current
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        UISegmentedControl *proxy=[[UISegmentedControl alloc] initWithItems:@[@"关闭",@"记录"]];
        proxy.selectedSegmentIndex=(index==1)?1:0;
        [weakSelf guestUIKitDiagnosticsChanged:proxy];
        [weakSelf updateSettingsContent];
    }];
}
- (UIView *)groupedSliderRowWithTitle:(NSString *)title
                            valueText:(NSString *)valueText
                                  min:(float)min
                                  max:(float)max
                                value:(float)value
                                  tag:(NSInteger)tag
                           continuous:(BOOL)continuous
                        releaseAction:(SEL)releaseAction {
    return [LCOrbitSettingsViews sliderRowWithTitle:title
                                          valueText:valueText
                                                min:min
                                                max:max
                                              value:value
                                                tag:tag
                                         continuous:continuous
                                              theme:FMCurrentSettingsTheme()
                                             target:self
                                       changeAction:@selector(sliderChanged:)
                                      releaseAction:releaseAction];
}
- (void)populateSettingsCategory:(NSString *)category stack:(UIStackView *)s {
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();
    if([category isEqualToString:@"theme"] || [category isEqualToString:@"appearance"]) {
        NSInteger mode=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
        UIControl *modeRow=[LCOrbitSettingsViews rowWithTitle:@"外观模式"
                                                        value:LCOrbitAppearanceModeLabel(mode)
                                                       symbol:nil badgeColor:nil
                                                  destructive:NO showChevron:YES theme:theme
                                                       target:self action:@selector(pickAppearanceMode)];
        UIView *modeCard=FMCreateGroupedCard(@[modeRow],16);
        if(modeCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"外观" card:modeCard theme:theme]];

        UIView *lightRow=[self themeColorRowViewWithTitle:@"日间主题色" dark:NO];
        UIView *darkRow=[self themeColorRowViewWithTitle:@"夜间主题色" dark:YES];
        UIView *colorCard=FMCreateGroupedCard(@[lightRow,darkRow],16);
        if(colorCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"显示" card:colorCard theme:theme]];
    } else if([category isEqualToString:@"color"]) {
        UIView *lightCard=FMCreateGroupedCard(@[[self themeColorRowViewWithTitle:@"日间主题色" dark:NO]],16);
        if(lightCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"日间" card:lightCard theme:theme]];
        UIView *darkCard=FMCreateGroupedCard(@[[self themeColorRowViewWithTitle:@"夜间主题色" dark:YES]],16);
        if(darkCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"夜间" card:darkCard theme:theme]];
    } else if([category isEqualToString:@"multitask"] || [category isEqualToString:@"behavior"]) {
        UIView *enableCard=FMCreateGroupedCard(@[
            [self switchRowWithTitle:@"开启多任务" key:@"fullscreenMultitask" defaultValue:NO tag:19],
            [self switchRowWithTitle:@"后台保活" key:@"multitaskKeepAlive" defaultValue:NO tag:28]
        ],16);
        if(enableCard) [s addArrangedSubview:enableCard];

        NSInteger modeIdx=[LCOrbitMultitask usesAdaptiveSwitcher]?2:([LCOrbitMultitask usesSystemMenu]?0:1);
        UIControl *modeRow=[LCOrbitSettingsViews rowWithTitle:@"切换模式"
                                                        value:LCOrbitMultitaskSwitchModeLabel(modeIdx)
                                                       symbol:nil badgeColor:nil
                                                  destructive:NO showChevron:YES theme:theme
                                                       target:self action:@selector(pickMultitaskSwitchMode)];
        modeRow.enabled=FMHostUI() && [LCOrbitMultitask isEnabled];

        NSInteger presIdx=[LCOrbitMultitask taskSwitcherPresentation];
        UIControl *presRow=[LCOrbitSettingsViews rowWithTitle:@"呈现方式"
                                                        value:LCOrbitPresentationLabel(presIdx)
                                                       symbol:nil badgeColor:nil
                                                  destructive:NO showChevron:YES theme:theme
                                                       target:self action:@selector(pickMultitaskPresentation)];
        presRow.enabled=FMHostUI();
        UIView *modeCard=FMCreateGroupedCard(@[modeRow,presRow],16);
        if(modeCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"切换模式" card:modeCard theme:theme]];

        UIView *previewOnly=[self switchRowWithTitle:@"仅当前任务显示实时画面" key:@"adaptiveActivePreviewOnly" defaultValue:NO tag:27];
        CGFloat gapVal=round(Clamp(FloatPref(@"adaptiveDockBottomGap",4),0,80));
        UIView *gapRow=[self groupedSliderRowWithTitle:@"Dock 位置"
                                             valueText:[NSString stringWithFormat:@"%.0f",gapVal]
                                                   min:0 max:80 value:gapVal tag:112
                                            continuous:NO releaseAction:NULL];
        UIView *dockCard=FMCreateGroupedCard(@[previewOnly,gapRow],16);
        if(dockCard) [s addArrangedSubview:dockCard];
    } else if([category isEqualToString:@"screen"]) {
        UIView *sw1=[self switchRowWithTitle:@"左横屏自适应" key:@"unlockOrientation" defaultValue:YES tag:22];
        UIView *sw2=[self switchRowWithTitle:@"锁定禁右横屏" key:@"lockBanRightLandscape" defaultValue:YES tag:24];
        UIView *sw3=[self switchRowWithTitle:@"保持屏幕常亮" key:@"keepScreenAwake" defaultValue:NO tag:23];
        UIView *rotCard=FMCreateGroupedCard(@[sw1,sw2,sw3],16);
        if(rotCard) [s addArrangedSubview:rotCard];
        [self settingHapticSlider:s];
    } else if([category isEqualToString:@"appswitch"]) {
        UIView *sw4=[self switchRowWithTitle:@"最近打开的 App 置顶" key:@"recentAppsFirst" defaultValue:NO tag:20];
        UIView *sw7=[self switchRowWithTitle:@"启动上次选择的页面" key:@"autoLaunchLastApp" defaultValue:NO tag:26];
        UIView *sw5=[self switchRowWithTitle:@"切换前二次确认" key:@"confirm" defaultValue:YES tag:2];
        UIView *sw6=[self switchRowWithTitle:@"显示重启按钮" key:@"showRestart" defaultValue:YES tag:3];
        UIView *appCard=FMCreateGroupedCard(@[sw4,sw7,sw5,sw6],16);
        if(appCard) [s addArrangedSubview:appCard];
    } else if([category isEqualToString:@"compatibility"]) {
        [self compatibilityPage:s];
    } else if([category isEqualToString:@"apps"]) {
        // 应用管理页只放应用列表（右上角图标进更新设置），按原型对齐：
        // 兼容性分段已在 App 详情页，perAppPage 的独立设置也在详情页。
        [self managePage:s];
    } else {
        UIControl *runLogs=[LCOrbitSettingsViews rowWithTitle:@"微珠运行日志"
                                                        value:nil
                                                       symbol:@"doc.text.magnifyingglass"
                                                   badgeColor:[UIColor colorWithRed:175/255.0 green:82/255.0 blue:222/255.0 alpha:1]
                                                  destructive:NO showChevron:YES theme:theme
                                                       target:self action:@selector(openMenuLogs)];
        UIControl *tweakLogs=[LCOrbitSettingsViews rowWithTitle:@"Tweak 加载日志"
                                                          value:nil
                                                         symbol:@"externaldrive.badge.checkmark"
                                                     badgeColor:[UIColor colorWithRed:88/255.0 green:86/255.0 blue:214/255.0 alpha:1]
                                                    destructive:NO showChevron:YES theme:theme
                                                         target:self action:@selector(openTweakLogs)];
        // Guest UIKit 诊断入口（原应用兼容性页折叠后唯一需要的全局项）保留在诊断日志页；
        // 每个 App 的兼容性启动方式已经在 App 详情页里，应用管理页按原型只放应用列表。
        UIControl *guestDiag=[LCOrbitSettingsViews rowWithTitle:@"Guest UIKit 诊断"
                                                           value:LCOrbitGuestDiagnosticsLabel([LCOrbitGuestUIKitDiagnostics isEnabled])
                                                          symbol:nil badgeColor:nil
                                                     destructive:NO showChevron:YES theme:theme
                                                          target:self action:@selector(pickGuestUIKitDiagnostics)];
        UIView *logCard=FMCreateGroupedCard(@[runLogs,tweakLogs,guestDiag],58);
        if(logCard) [s addArrangedSubview:logCard];
    }
}
- (void)observeAppearanceInScene:(UIWindowScene *)scene {
    if(self.appearanceScene==scene) return;
    if(@available(iOS 17.0,*)) {
        if(self.appearanceScene && self.appearanceRegistration)
            [self.appearanceScene unregisterForTraitChanges:self.appearanceRegistration];
        __weak typeof(self) weakSelf=self;
        self.appearanceRegistration=[scene registerForTraitChanges:@[UITraitUserInterfaceStyle.class]
            withHandler:^(id<UITraitEnvironment> environment, UITraitCollection *previous) {
                [weakSelf queueAppearanceRefresh];
            }];
    }
    self.appearanceScene=scene;
    // A new scene may have the same system style but a different inherited UI.
    self.lastSystemStyle=UIUserInterfaceStyleUnspecified;
    self.lastMenuStyle=UIUserInterfaceStyleUnspecified;
}
- (void)queueAppearanceRefresh {
    if(self.appearanceRefreshPending) return;
    self.appearanceRefreshPending=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) manager=weakSelf;
        if(!manager) return;
        manager.appearanceRefreshPending=NO;
        [manager refreshSystemAppearance];
    });
}
- (void)refreshSystemAppearance {
    if(!self.window) return;
    FMBeginPreferenceSnapshot();
    @try {
        FMStyleScene=self.window.windowScene;
        UIUserInterfaceStyle style=FMSystemAppearance();
        UIUserInterfaceStyle renderedStyle=FMMenuAppearance();
        UIUserInterfaceStyle override=FMMenuOverride();
        BOOL changed=style!=self.lastSystemStyle || renderedStyle!=self.lastMenuStyle ||
            self.overlayView.overrideUserInterfaceStyle!=override;
        self.lastSystemStyle=style;
        self.lastMenuStyle=renderedStyle;
        // Never allow the Guest's inherited scene trait to recolor the module.
        // Follow System is also pinned explicitly and refreshed on appearance changes.
        self.overlayView.overrideUserInterfaceStyle=override;
        if(self.settingsWindow) {
            changed=changed || self.settingsWindow.overrideUserInterfaceStyle!=override;
            self.settingsWindow.overrideUserInterfaceStyle=override;
        }
        if(!changed) return;
        if(self.settingsWindow) [self updateSettingsContent];
        else [self draw];
        FMLog(@"system-appearance",[NSString stringWithFormat:@"screen=%ld scene=%ld menu=%ld mode=%ld",
            (long)UIScreen.mainScreen.traitCollection.userInterfaceStyle,
            (long)self.window.windowScene.traitCollection.userInterfaceStyle,
            (long)renderedStyle,(long)[HostDefaults() integerForKey:Pref(@"appearanceMode")]]);
    } @finally {
        FMEndPreferenceSnapshot();
    }
}
- (void)cancelAppearanceCheck {
    self.appearancePollGeneration++;
    self.appearancePollScheduled=NO;
    [self rememberCurrentApp];
}
- (void)scheduleAppearanceCheck {
    if(self.appearancePollScheduled || !self.window || !self.orbitContext ||
       UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    self.appearancePollScheduled=YES;
    NSUInteger generation=self.appearancePollGeneration;
    UIWindow *expectedWindow=self.window;
    int64_t intervalSeconds=5;
    if(@available(iOS 17.0,*)) intervalSeconds=10;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(intervalSeconds*NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        typeof(self) manager=weakSelf;
        // Old jobs must never revive a new poll loop after disable or Scene replacement.
        if(!manager || manager.appearancePollGeneration!=generation ||
           manager.window!=expectedWindow || !manager.orbitContext) return;
        manager.appearancePollScheduled=NO;
        if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
        [manager refreshSystemAppearance];
        [manager scheduleAppearanceCheck];
    });
}
- (void)detachFromScene {
    _isPanning=NO;
    [self stopDropletPull];
    _panOrb=nil;
    [self.orbUpdateTimer invalidate];
    self.orbUpdateTimer=nil;
    self.orbUpdateLine=nil;
    [self invalidatePendingLaunch];
    [self cancelAppearanceCheck];
    if(@available(iOS 17.0,*)) {
        if(self.appearanceScene && self.appearanceRegistration)
            [self.appearanceScene unregisterForTraitChanges:self.appearanceRegistration];
    }
    self.appearanceRegistration=nil;
    self.appearanceScene=nil;
    FMStyleScene=nil;
    UIWindow *settings=self.settingsWindow;
    UIWindow *prior=self.previousKeyWindow;
    BOOL restoreKey=settings.isKeyWindow && prior && !prior.hidden &&
        prior.windowScene==settings.windowScene &&
        settings.windowScene.activationState==UISceneActivationStateForegroundActive;
    [self.orbPreviewHost removeFromSuperview];self.orbPreviewHost=nil;self.dimensionsPreview=nil;
    self.settingsWindow=nil;
    self.settingsNavigation=nil;
    self.settingsScreen=nil;
    self.settingsScroll=nil;
    // The next scene/process may create a new manager instance.
    if(self.appsScroll) [self persistAppsScroll];
    self.appsScroll=nil;
    self.appsScrollRestorePending=NO;
    self.previousKeyWindow=nil;
    settings.hidden=YES;
    settings.rootViewController=nil;
    if(restoreKey) [prior makeKeyWindow];
    [self.orbitContext.overlays unmountModule:@"FloatingMenu"];
    self.overlayView=nil;
    self.petOverviewWindow=nil;
    self.window=nil;
    self.orb=nil;
    self.panel=nil;
    self.dismissLayer=nil;
    self.isOpen=NO;
}
- (void)openDIY { [self openSettings]; }
- (void)openPerApp { [self openSettings]; }
- (void)openManage { [self openSettings]; }
- (void)backToSettings { [self openSettings]; }
- (void)backToApps { [self closeSettings]; }
- (UIView *)switchRowWithTitle:(NSString *)title key:(NSString *)key defaultValue:(BOOL)def tag:(NSInteger)tag {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:52].active=YES;
    UILabel *l=[self label:title size:15 weight:UIFontWeightMedium];
    l.translatesAutoresizingMaskIntoConstraints=NO;
    l.adjustsFontSizeToFitWidth=YES;
    l.minimumScaleFactor=.79;
    [row addSubview:l];
    UISwitch *sw=[UISwitch new]; sw.on=BoolPref(key,def); sw.tag=tag;
    if(tag==19) sw.enabled=FMHostUI() && [[LCOrbitCore sharedCore] isModuleEnabled:@"FloatingMenu"];
    if(tag==28) {
        sw.enabled=[LCOrbitMultitask isManagingWindows];
        sw.accessibilityHint=@"切换到其他应用时尽量保留微珠管理的任务，系统仍可能回收进程";
    }
    sw.translatesAutoresizingMaskIntoConstraints=NO;
    sw.onTintColor=FMSwitchGreen();
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];
    [NSLayoutConstraint activateConstraints:@[
        [l.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [l.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-10],
        [l.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [sw.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [sw.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    return row;
}
- (void)settingSwitch:(UIStackView*)s title:(NSString*)title key:(NSString*)key defaultValue:(BOOL)def tag:(NSInteger)tag {
    UIView *row=[self switchRowWithTitle:title key:key defaultValue:def tag:tag];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
// A switch can only say off or on. The slider keeps that off position at its left
// end, puts the old fixed feel in the middle and lets the right end reach twice
// the intensity. Only the release writes, so dragging does not hammer the config
// file, and the touch that lands the value previews the new strength.
- (void)settingHapticSlider:(UIStackView*)s {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:66].active=YES;
    UILabel *title=[self label:@"触觉反馈" size:15 weight:UIFontWeightMedium];
    title.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:title];
    UILabel *pct=[self label:@"" size:14 weight:UIFontWeightRegular];
    pct.tag=1113;
    pct.textAlignment=NSTextAlignmentRight;
    pct.textColor=FMThemeColor(FMColorSecondary);
    pct.translatesAutoresizingMaskIntoConstraints=NO;
    [pct setContentHuggingPriority:1000 forAxis:UILayoutConstraintAxisHorizontal];
    [pct setContentCompressionResistancePriority:1000 forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:pct];
    UISlider *slider=[UISlider new];
    slider.minimumValue=0;slider.maximumValue=1;
    slider.value=HapticStrength();slider.tag=113;
    slider.continuous=YES;
    slider.tintColor=FMAccent();
    slider.accessibilityLabel=@"触觉反馈强度";
    slider.translatesAutoresizingMaskIntoConstraints=NO;
    [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [slider addTarget:self action:@selector(hapticSliderReleased:)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    [row addSubview:slider];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [title.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
        [pct.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [pct.firstBaselineAnchor constraintEqualToAnchor:title.firstBaselineAnchor],
        [pct.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8],
        [slider.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [slider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
        [slider.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6]
    ]];
    pct.text=FMHapticPercent(slider.value);
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
- (void)settingSlider:(UIStackView*)s title:(NSString*)title key:(NSString*)key min:(float)min max:(float)max def:(float)def tag:(NSInteger)tag {
    CGFloat current=FloatPref(key,def);
    NSString *text=(max<=1.01)?[NSString stringWithFormat:@"%ld%%",lround(current*100)]:[NSString stringWithFormat:@"%.0f",current];
    UIView *row=[self groupedSliderRowWithTitle:title valueText:text min:min max:max value:current tag:tag continuous:(tag!=112) releaseAction:NULL];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [s addArrangedSubview:card];
}
- (void)note:(NSString *)text in:(UIStackView *)stack {
    (void)text; (void)stack;
}
- (void)section:(NSString *)title sub:(NSString *)sub in:(UIStackView *)stack {
    (void)sub;
    if(!title.length) return;
    UILabel *heading=[self label:title size:13 weight:UIFontWeightSemibold];
    heading.textColor=FMThemeColor(FMColorSecondary);
    [stack addArrangedSubview:heading];
}
- (void)settingsPage:(UIStackView*)s {
    [self section:@"显示布局" sub:nil in:s];
    [self addRow:FMSettingsNavigationRow(@"侧边栏",@"微珠形态、展开栏布局、透明度与回弹动画",nil,nil,self,@selector(openDock)) height:60 to:s];
    [self spacer:s size:8];
    [self section:@"基础交互" sub:nil in:s];
    [self settingSwitch:s title:@"最近打开的 App 置顶"
                 key:@"recentAppsFirst" defaultValue:NO tag:20];
    [self settingHapticSlider:s];
    [self settingSwitch:s title:@"切换前二次确认" key:@"confirm" defaultValue:YES tag:2];
    [self spacer:s size:10];
    [self diyPage:s];
    [self spacer:s size:10];
    [self managePage:s];
    [self spacer:s size:10];
    [self perAppPage:s];
    [self spacer:s size:10];
    [self section:@"诊断" sub:nil in:s];
    [self addRow:[self rowForTitle:@"导出诊断日志" icon:@"square.and.arrow.up" height:44 action:@selector(exportLogs)] height:44 to:s];
    [self addRow:[self rowForTitle:@"清空日志" icon:@"trash" height:44 action:@selector(clearLogs)] height:44 to:s];
}
static UIImage *FMCreateConfettiImage(UIColor *color, CGSize size) {
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:2.0];
    [color setFill];
    [path fill];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

typedef NS_ENUM(NSInteger, FMSnowflakeStyle) {
    FMSnowflakeStyleDendritic = 0, // 经典多分支六角雪花
    FMSnowflakeStyleStellar   = 1, // 尖锐六芒星冰晶
    FMSnowflakeStyleSparkle   = 2, // 四角十字闪烁星芒
    FMSnowflakeStyleSoftDot   = 3  // 柔光微粒雪球
};

static UIImage *FMCreateWinterSnowImage(FMSnowflakeStyle style) {
    if(style == FMSnowflakeStyleDendritic) {
        CGSize size = CGSizeMake(44, 44);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGContextSetStrokeColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGContextSetLineWidth(ctx, 1.2);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGPoint center = CGPointMake(22, 22);
        CGFloat radius = 19;
        for(int i = 0; i < 6; i++) {
            CGFloat angle = i * M_PI / 3.0;
            CGFloat cosA = cos(angle), sinA = sin(angle);
            CGFloat endX = center.x + radius * cosA;
            CGFloat endY = center.y + radius * sinA;
            CGContextMoveToPoint(ctx, center.x, center.y);
            CGContextAddLineToPoint(ctx, endX, endY);
            
            // 外分支
            CGFloat d1 = 12.5;
            CGFloat bx1 = center.x + d1 * cosA, by1 = center.y + d1 * sinA;
            CGFloat a1_1 = angle + M_PI / 3.6, a1_2 = angle - M_PI / 3.6;
            CGFloat l1 = 5.5;
            CGContextMoveToPoint(ctx, bx1, by1);
            CGContextAddLineToPoint(ctx, bx1 + l1 * cos(a1_1), by1 + l1 * sin(a1_1));
            CGContextMoveToPoint(ctx, bx1, by1);
            CGContextAddLineToPoint(ctx, bx1 + l1 * cos(a1_2), by1 + l1 * sin(a1_2));
            
            // 内分支
            CGFloat d2 = 7.0;
            CGFloat bx2 = center.x + d2 * cosA, by2 = center.y + d2 * sinA;
            CGFloat l2 = 3.8;
            CGContextMoveToPoint(ctx, bx2, by2);
            CGContextAddLineToPoint(ctx, bx2 + l2 * cos(a1_1), by2 + l2 * sin(a1_1));
            CGContextMoveToPoint(ctx, bx2, by2);
            CGContextAddLineToPoint(ctx, bx2 + l2 * cos(a1_2), by2 + l2 * sin(a1_2));
        }
        CGContextStrokePath(ctx);
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return img;
    } else if(style == FMSnowflakeStyleStellar) {
        CGSize size = CGSizeMake(40, 40);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGContextSetStrokeColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGContextSetLineWidth(ctx, 1.1);
        CGContextSetLineCap(ctx, kCGLineCapRound);
        CGPoint center = CGPointMake(20, 20);
        for(int i = 0; i < 6; i++) {
            CGFloat angle = i * M_PI / 3.0;
            CGContextMoveToPoint(ctx, center.x, center.y);
            CGContextAddLineToPoint(ctx, center.x + 18 * cos(angle), center.y + 18 * sin(angle));
            
            CGFloat d = 10.0;
            CGFloat bx = center.x + d * cos(angle), by = center.y + d * sin(angle);
            CGFloat a1 = angle + M_PI / 3.0, a2 = angle - M_PI / 3.0;
            CGFloat l = 4.0;
            CGContextMoveToPoint(ctx, bx, by);
            CGContextAddLineToPoint(ctx, bx + l * cos(a1), by + l * sin(a1));
            CGContextMoveToPoint(ctx, bx, by);
            CGContextAddLineToPoint(ctx, bx + l * cos(a2), by + l * sin(a2));
        }
        CGContextStrokePath(ctx);
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return img;
    } else if(style == FMSnowflakeStyleSparkle) {
        CGSize size = CGSizeMake(32, 32);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGPoint center = CGPointMake(16, 16);
        UIBezierPath *star = [UIBezierPath bezierPath];
        [star moveToPoint:CGPointMake(center.x, center.y - 14)];
        [star addQuadCurveToPoint:CGPointMake(center.x + 14, center.y) controlPoint:CGPointMake(center.x + 2, center.y - 2)];
        [star addQuadCurveToPoint:CGPointMake(center.x, center.y + 14) controlPoint:CGPointMake(center.x + 2, center.y + 2)];
        [star addQuadCurveToPoint:CGPointMake(center.x - 14, center.y) controlPoint:CGPointMake(center.x - 2, center.y + 2)];
        [star addQuadCurveToPoint:CGPointMake(center.x, center.y - 14) controlPoint:CGPointMake(center.x - 2, center.y - 2)];
        [star closePath];
        [star fill];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return img;
    } else { // SoftDot
        CGSize size = CGSizeMake(20, 20);
        UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGPoint center = CGPointMake(10, 10);
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        CGFloat locations[] = {0.0, 0.40, 1.0};
        NSArray *colorsArr = @[
            (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.60].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
        ];
        CGGradientRef gradient = CGGradientCreateWithColors(colorSpace, (__bridge CFArrayRef)colorsArr, locations);
        CGContextDrawRadialGradient(ctx, gradient, center, 0, center, 9, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(colorSpace);
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return img;
    }
}

- (void)triggerEasterEggConfetti {
    UIWindow *window = self.settingsWindow;
    if(!window) return;
    CAEmitterLayer *confetti = [CAEmitterLayer layer];
    confetti.emitterPosition = CGPointMake(window.bounds.size.width * 0.5, -20);
    confetti.emitterShape = kCAEmitterLayerLine;
    confetti.emitterSize = CGSizeMake(window.bounds.size.width, 1);
    NSArray<UIColor *> *colors = @[
        [UIColor colorWithRed:255/255.0 green:45/255.0 blue:85/255.0 alpha:1.0],
        [UIColor colorWithRed:175/255.0 green:82/255.0 blue:222/255.0 alpha:1.0],
        [UIColor colorWithRed:10/255.0 green:132/255.0 blue:255/255.0 alpha:1.0],
        [UIColor colorWithRed:255/255.0 green:204/255.0 blue:0/255.0 alpha:1.0],
        [UIColor colorWithRed:52/255.0 green:199/255.0 blue:89/255.0 alpha:1.0],
        [UIColor colorWithRed:255/255.0 green:149/255.0 blue:0/255.0 alpha:1.0],
        [UIColor colorWithRed:88/255.0 green:86/255.0 blue:214/255.0 alpha:1.0]
    ];
    NSMutableArray<CAEmitterCell *> *cells = [NSMutableArray array];
    for(UIColor *color in colors) {
        CAEmitterCell *cell = [CAEmitterCell emitterCell];
        cell.contents = (__bridge id)FMCreateConfettiImage(color, CGSizeMake(12, 6)).CGImage;
        cell.birthRate = 20;
        cell.lifetime = 4.5;
        cell.lifetimeRange = 1.0;
        cell.velocity = 220;
        cell.velocityRange = 80;
        cell.yAcceleration = 260;
        cell.emissionLongitude = (CGFloat)M_PI_2;
        cell.emissionRange = (CGFloat)M_PI_4;
        cell.spin = 3.5;
        cell.spinRange = 6.0;
        cell.scale = 0.85;
        cell.scaleRange = 0.35;
        [cells addObject:cell];
    }
    confetti.emitterCells = cells;
    confetti.zPosition = 1000;
    [window.layer addSublayer:confetti];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        confetti.birthRate = 0;
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [confetti removeFromSuperlayer];
    });
}

- (void)updateEasterEggSnowEffect {
    BOOL enabled = BoolPref(@"easterEggIOSTheme", NO) && self.settingsWindow != nil;
    if(!enabled) {
        [self stopEasterEggSnowEffect];
        return;
    }
    BOOL dark = FMMenuDark();
    // 柔和灵动半透明，绝不遮挡文字，呈现自然通透空气感
    CGFloat alpha = dark ? 0.60 : 0.45;
    
    // 梦幻冬日彩虹调色板 (Rainbow / Multicolor)
    UIColor *cPink   = [UIColor colorWithRed:255/255.0 green:85/255.0  blue:155/255.0 alpha:alpha];
    UIColor *cViolet = [UIColor colorWithRed:180/255.0 green:90/255.0  blue:245/255.0 alpha:alpha];
    UIColor *cBlue   = [UIColor colorWithRed:75/255.0  green:185/255.0 blue:255/255.0 alpha:alpha];
    UIColor *cGold   = [UIColor colorWithRed:255/255.0 green:205/255.0 blue:40/255.0  alpha:alpha];
    UIColor *cMint   = [UIColor colorWithRed:60/255.0  green:220/255.0 blue:140/255.0 alpha:alpha];
    UIColor *cCyan   = [UIColor colorWithRed:30/255.0  green:215/255.0 blue:235/255.0 alpha:alpha];
    UIColor *cWhite  = [UIColor colorWithWhite:1.0 alpha:dark ? 0.75 : 0.55];
    
    NSArray<UIColor *> *allColors = @[cPink, cViolet, cBlue, cGold, cMint, cCyan, cWhite];

    if(!self.snowEmitterLayer && self.settingsWindow) {
        CAEmitterLayer *snow = [CAEmitterLayer layer];
        // 关键：将时间轴向前预热 3.5 秒，让粒子在图层刚展示的第 0 毫秒就已经铺满整个屏幕上方与空中，进门即见漫天飘雪，无需等待下落
        snow.beginTime = CACurrentMediaTime() - 3.5;
        CGRect b = self.settingsWindow.bounds;
        snow.emitterPosition = CGPointMake(b.size.width * 0.5, -20);
        snow.emitterShape = kCAEmitterLayerLine;
        snow.emitterSize = CGSizeMake(b.size.width * 1.35, 1);
        
        CGImageRef dendImg  = FMCreateWinterSnowImage(FMSnowflakeStyleDendritic).CGImage;
        CGImageRef starImg  = FMCreateWinterSnowImage(FMSnowflakeStyleStellar).CGImage;
        CGImageRef sparkImg = FMCreateWinterSnowImage(FMSnowflakeStyleSparkle).CGImage;
        CGImageRef dotImg   = FMCreateWinterSnowImage(FMSnowflakeStyleSoftDot).CGImage;
        
        NSMutableArray<CAEmitterCell *> *cells = [NSMutableArray array];
        
        // 1. 小巧精致多枝雪花 (Dendritic - 细微精巧六角冰花，直径约 12~18pt)
        NSArray<UIColor *> *dendColors = @[cPink, cBlue, cViolet, cWhite];
        for(NSUInteger i = 0; i < dendColors.count; i++) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)dendImg;
            cell.color = dendColors[i].CGColor;
            cell.birthRate = 0.8;
            cell.lifetime = 14.0;
            cell.velocity = 38 + i * 5;
            cell.velocityRange = 16;
            cell.yAcceleration = 13;
            cell.xAcceleration = ((i % 2 == 0) ? 1 : -1) * 2.5;
            cell.emissionLongitude = (CGFloat)M_PI_2;
            cell.emissionRange = (CGFloat)(M_PI / 9.0);
            cell.spin = 0.5 + i * 0.2;
            cell.spinRange = 1.0;
            cell.scale = 0.32;
            cell.scaleRange = 0.08; // 0.24 ~ 0.40 精巧细致，绝不巨大
            [cells addObject:cell];
        }
        
        // 2. 六角晶体雪花 (Stellar Crystals - 直径约 10~15pt)
        NSArray<UIColor *> *starColors = @[cGold, cCyan, cMint, cPink];
        for(NSUInteger i = 0; i < starColors.count; i++) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)starImg;
            cell.color = starColors[i].CGColor;
            cell.birthRate = 1.0;
            cell.lifetime = 13.0;
            cell.velocity = 44 + i * 5;
            cell.velocityRange = 18;
            cell.yAcceleration = 15;
            cell.xAcceleration = ((i % 2 == 0) ? -1 : 1) * 3.0;
            cell.emissionLongitude = (CGFloat)M_PI_2;
            cell.emissionRange = (CGFloat)(M_PI / 8.0);
            cell.spin = 0.7 + i * 0.2;
            cell.spinRange = 1.2;
            cell.scale = 0.28;
            cell.scaleRange = 0.07; // 0.21 ~ 0.35
            [cells addObject:cell];
        }
        
        // 3. 四角闪烁星芒 (Sparkle Stars ✨ - 直径约 8~12pt，轻盈闪动)
        NSArray<UIColor *> *sparkColors = @[cGold, cWhite, cBlue, cViolet];
        for(NSUInteger i = 0; i < sparkColors.count; i++) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)sparkImg;
            cell.color = sparkColors[i].CGColor;
            cell.birthRate = 1.2;
            cell.lifetime = 12.0;
            cell.velocity = 40 + i * 6;
            cell.velocityRange = 20;
            cell.yAcceleration = 14;
            cell.xAcceleration = ((i % 2 == 0) ? 1 : -1) * 2.5;
            cell.emissionLongitude = (CGFloat)M_PI_2;
            cell.emissionRange = (CGFloat)(M_PI / 7.0);
            cell.spin = 1.0;
            cell.spinRange = 1.8;
            cell.scale = 0.22;
            cell.scaleRange = 0.06; // 0.16 ~ 0.28 璀璨灵动
            [cells addObject:cell];
        }
        
        // 4. 柔光雪尘点 (Soft Glowing Snow Dots ⚪ - 直径约 4~8pt)
        NSArray<UIColor *> *dotColors = @[cWhite, cPink, cBlue];
        for(NSUInteger i = 0; i < dotColors.count; i++) {
            CAEmitterCell *cell = [CAEmitterCell emitterCell];
            cell.contents = (__bridge id)dotImg;
            cell.color = dotColors[i].CGColor;
            cell.birthRate = 2.2;
            cell.lifetime = 11.0;
            cell.velocity = 30 + i * 5;
            cell.velocityRange = 15;
            cell.yAcceleration = 11;
            cell.xAcceleration = ((i % 2 == 0) ? -1 : 1) * 2.0;
            cell.emissionLongitude = (CGFloat)M_PI_2;
            cell.emissionRange = (CGFloat)(M_PI / 6.0);
            cell.scale = 0.25;
            cell.scaleRange = 0.10; // 柔和微尘
            [cells addObject:cell];
        }
        
        snow.emitterCells = cells;
        snow.zPosition = 998;
        [self.settingsWindow.layer addSublayer:snow];
        self.snowEmitterLayer = snow;
    } else if(self.snowEmitterLayer && self.settingsWindow) {
        CGRect b = self.settingsWindow.bounds;
        self.snowEmitterLayer.emitterPosition = CGPointMake(b.size.width * 0.5, -20);
        self.snowEmitterLayer.emitterSize = CGSizeMake(b.size.width * 1.35, 1);
        for(NSUInteger i = 0; i < self.snowEmitterLayer.emitterCells.count; i++) {
            UIColor *c = allColors[i % allColors.count];
            self.snowEmitterLayer.emitterCells[i].color = c.CGColor;
        }
    }
}

- (void)stopEasterEggSnowEffect {
    if(self.snowEmitterLayer) {
        [self.snowEmitterLayer removeFromSuperlayer];
        self.snowEmitterLayer = nil;
    }
}

- (void)appearanceModeSegmentChanged:(UISegmentedControl *)control {
    NSInteger mode=control.selectedSegmentIndex;
    if(mode<0 || mode>2) return;
    SetPref(@"appearanceMode",@(mode));
    dispatch_async(dispatch_get_main_queue(), ^{
        UIUserInterfaceStyle style=FMMenuOverride();
        self.overlayView.overrideUserInterfaceStyle=style;
        if(self.settingsWindow) self.settingsWindow.overrideUserInterfaceStyle=style;
        [self draw];
        [self updateSettingsContent];
    });
}
- (void)appearanceModeControl:(UIStackView *)stack {
    NSInteger selected=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
    UIControl *row=[LCOrbitSettingsViews rowWithTitle:@"外观模式"
                                                value:LCOrbitAppearanceModeLabel(selected)
                                               symbol:nil badgeColor:nil
                                          destructive:NO showChevron:YES
                                                theme:FMCurrentSettingsTheme()
                                               target:self action:@selector(pickAppearanceMode)];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [stack addArrangedSubview:card];
}
- (void)themeColorChanged:(UIColorWell *)well {
    BOOL dark=well.tag==201;
    NSString *hex=FMHex(well.selectedColor);
    if(!hex) return;
    NSArray *before=FMSettingsPalette();
    SetPref(dark?@"accentDark":@"accentLight",hex);
    if(self.settingsWindow) {
        NSArray *after=FMSettingsPalette();
        self.settingsWindow.backgroundColor=FMThemeColor(FMColorBackground);
        FMApplyNavigationTheme(self.settingsNavigation);
        for(UIViewController *controller in self.settingsNavigation.viewControllers) {
            if(!controller.isViewLoaded) continue;
            if([controller conformsToProtocol:@protocol(LCOrbitThemedPage)])
                [(id<LCOrbitThemedPage>)controller updateSettingsTheme:FMCurrentSettingsTheme()];
            else FMRefreshSettingsColors(controller.view,before,after);
        }
        [self refreshOrbPreview];
    } else [self draw];
    FMLog(@"theme-color",[NSString stringWithFormat:@"%@=%@",dark?@"dark":@"light",hex]);
}
- (UIView *)themeColorRowViewWithTitle:(NSString *)title dark:(BOOL)dark {
    UIView *row=[UIView new];
    row.translatesAutoresizingMaskIntoConstraints=NO;
    [row.heightAnchor constraintEqualToConstant:56].active=YES;
    UILabel *label=[self label:title size:15 weight:UIFontWeightMedium];
    label.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:label];
    UIColorWell *well=[UIColorWell new];
    well.translatesAutoresizingMaskIntoConstraints=NO;
    well.title=title;
    well.tag=dark?201:200;
    well.supportsAlpha=NO;
    well.selectedColor=FMAccentFor(dark);
    [well addTarget:self action:@selector(themeColorChanged:)
      forControlEvents:UIControlEventValueChanged];
    [row addSubview:well];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
        [label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [well.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
        [well.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [well.widthAnchor constraintEqualToConstant:36],
        [well.heightAnchor constraintEqualToConstant:36],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:well.leadingAnchor constant:-8]
    ]];
    if(dark) self.darkColorWell=well; else self.lightColorWell=well;
    return row;
}
- (void)customThemeColorRow:(UIStackView *)stack title:(NSString *)title dark:(BOOL)dark {
    UIView *card=FMCreateGroupedCard(@[[self themeColorRowViewWithTitle:title dark:dark]],16);
    if(card) [stack addArrangedSubview:card];
}
- (void)diyPage:(UIStackView*)s {
    UIView *card=FMCreateGroupedCard(@[
        [self themeColorRowViewWithTitle:@"日间主题色" dark:NO],
        [self themeColorRowViewWithTitle:@"夜间主题色" dark:YES]
    ],16);
    if(card) [s addArrangedSubview:card];
}
- (void)openDock {
    FMDockSettingsController *controller=[FMDockSettingsController new];
    __weak typeof(self) weakSelf=self;
    controller.dockSettingsChanged=^{
        // The settings page keeps a window of its own, so the bead behind it is
        // redrawn on the next close. Rebuild it now anyway so reopening shows the
        // new shape, size and colours instead of the ones from before the edit.
        // One redraw per burst, not one per control event.
        FMManager *manager=weakSelf;
        if(!manager || manager.settingsDockRedrawScheduled) return;
        manager.settingsDockRedrawScheduled=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            manager.settingsDockRedrawScheduled=NO;
            [manager drawOrb];
            [manager applyOrbUpdateIndicator];
            [manager refreshOrbPreview];
        });
    };
    [self.settingsNavigation pushViewController:controller animated:YES];
}
// Everything the sidebar page edits, back to its default.
- (void)resetDockSettings {
    for(NSDictionary *option in FMOrbStyleOptions()) SetPref(option[@"key"],option[@"default"]);
    for(NSDictionary *option in FMMenuStyleOptions()) SetPref(option[@"key"],option[@"default"]);
    SetPref(@"orbHandleStyle",@0);SetPref(@"orbScale",@(1.0));
    SetPref(@"orbDropletPull",@NO);
    SetPref(@"idleAlpha",@(.72));SetPref(@"idleFade",@YES);
    SetPref(@"compactMode",@NO);SetPref(@"panelScale",@(1.0));
    SetPref(@"popAnimation",@0);SetPref(@"iconFrame",@NO);SetPref(@"glowLine",@YES);
    SetPref(@"redBreathingLight",@YES);SetPref(@"blueBreathingLight",@NO);
    SetPref(@"orbGlowColor",@"#3899FF");
    SetPref(@"roundedTop",@YES);SetPref(@"previewFollowsMode",@YES);
    SetPref(@"glassTint",@(0));SetPref(@"clearGlass",@NO);
    SetPref(@"dockPetForm",@NO);
}

- (void)pinApp:(UIControl *)button {
    NSDictionary *app=objc_getAssociatedObject(button,@selector(pinApp:));
    NSString *path=FMAppKey(app);
    if(!path.length) return;
    NSMutableArray *pins=[[self favorites] mutableCopy];
    if([pins containsObject:path] || [pins containsObject:app[@"path"]]) {
        [pins removeObject:path];[pins removeObject:app[@"path"]];
    }
    else {
        if(pins.count>=4) {
            [self showMessage:@"常用应用已满" details:@"最多固定 4 个应用，请先取消一个固定项。"];
            return;
        }
        [pins addObject:path];
    }
    SetPref(@"favoritePaths",pins);
    [self refreshUI];
}
- (void)removeFavorite:(UIControl *)button {
    NSString *key=objc_getAssociatedObject(button,@selector(removeFavorite:));
    if(!key.length) return;
    NSMutableArray *pins=[[self favorites] mutableCopy];
    if(![pins containsObject:key]) return;
    [pins removeObject:key];
    SetPref(@"favoritePaths",pins);
    [self refreshUI];
}
- (void)promoteApp:(UIControl *)button {
    NSDictionary *app=objc_getAssociatedObject(button,@selector(promoteApp:));
    NSArray *items=[self visibleApps];
    NSMutableArray *order=[NSMutableArray array];
    for(NSDictionary *item in items) [order addObject:FMAppKey(item)];
    NSUInteger index=[order indexOfObject:FMAppKey(app)];
    if(index!=NSNotFound && index>0) {
        [order exchangeObjectAtIndex:index withObjectAtIndex:index-1];
        SetPref(@"menuOrder",order);
    }
    [self draw];
}
- (void)sortDrag:(UILongPressGestureRecognizer *)gesture {
    if(!self.manageRows.count) return;
    UIView *sourceRow=gesture.view;
    NSDictionary *app=objc_getAssociatedObject(sourceRow,@selector(sortDrag:));
    if(!app || ![sourceRow.superview isKindOfClass:UIStackView.class]) return;
    UIStackView *group=(UIStackView *)sourceRow.superview;
    NSMutableDictionary *state=objc_getAssociatedObject(gesture,@selector(sortDrag:));
    CGPoint finger=[gesture locationInView:group];
    if(gesture.state==UIGestureRecognizerStateBegan) {
        [group layoutIfNeeded];
        NSUInteger original=[group.arrangedSubviews indexOfObjectIdenticalTo:sourceRow];
        if(original==NSNotFound) return;
        UIView *lifted=[sourceRow snapshotViewAfterScreenUpdates:NO];
        if(!lifted) {
            // Detached/transitioning UIKit views can return nil here. Draw
            // the row into an image so the drag still has a lifted surface.
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc]
                initWithSize:sourceRow.bounds.size];
            UIImage *snapshot=[renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
                [sourceRow.layer renderInContext:context.CGContext];
            }];
            lifted=[[UIImageView alloc] initWithImage:snapshot];
        }
        lifted.frame=sourceRow.frame;
        lifted.userInteractionEnabled=NO;
        lifted.layer.cornerRadius=13;
        lifted.layer.masksToBounds=NO;
        lifted.layer.shadowColor=UIColor.blackColor.CGColor;
        lifted.layer.shadowOpacity=.20;
        lifted.layer.shadowRadius=11;
        lifted.layer.shadowOffset=CGSizeMake(0,5);
        // Keep the original arranged row in the stack as a real 68pt slot.
        // Only its contents are hidden: moving that slot makes neighbors
        // animate away and leaves a clearly visible destination vacancy.
        for(UIView *child in sourceRow.subviews) child.alpha=0;
        sourceRow.backgroundColor=[FMAccent() colorWithAlphaComponent:.095];
        sourceRow.layer.cornerRadius=12;
        sourceRow.layer.borderWidth=.9;
        sourceRow.layer.borderColor=[FMAccent() colorWithAlphaComponent:.36].CGColor;
        [group addSubview:lifted];
        [group bringSubviewToFront:lifted];
        NSArray<UIView *> *rows=[group.arrangedSubviews copy];
        NSMutableArray<NSNumber *> *midYs=[NSMutableArray arrayWithCapacity:rows.count];
        for(UIView *row in rows) [midYs addObject:@(CGRectGetMidY(row.frame))];
        CGFloat slotStep=rows.count>1 ? fabs(midYs[1].doubleValue-midYs[0].doubleValue) : CGRectGetHeight(sourceRow.frame)+group.spacing;
        state=[@{@"group":group,@"lifted":lifted,@"rows":rows,@"midYs":midYs,@"slotStep":@(slotStep),
                 @"startY":@(finger.y),@"centerY":@(CGRectGetMidY(sourceRow.frame)),
                 @"original":@(original),@"index":@(original)} mutableCopy];
        objc_setAssociatedObject(gesture,@selector(sortDrag:),state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        FMHaptic(UIImpactFeedbackStyleLight,.40);
        FMLog(@"menu-reorder-start",FMAppKey(app));
    } else if(gesture.state==UIGestureRecognizerStateChanged && state) {
        UIView *lifted=state[@"lifted"];
        CGFloat y=[state[@"centerY"] doubleValue]+finger.y-[state[@"startY"] doubleValue];
        lifted.center=CGPointMake(CGRectGetMidX(sourceRow.frame),y);
        // Compute insertion against cached slot midpoints and animate siblings
        // with transforms so dragging never triggers Auto Layout solves per swap.
        NSArray<UIView *> *rows=state[@"rows"];
        NSArray<NSNumber *> *midYs=state[@"midYs"];
        NSUInteger original=[state[@"original"] unsignedIntegerValue];
        CGFloat slotStep=[state[@"slotStep"] doubleValue];
        NSUInteger destination=0;
        for(NSUInteger i=0;i<rows.count;i++) {
            if(i==original) continue;
            if(y>midYs[i].doubleValue) destination++;
        }
        if(destination!=[state[@"index"] unsignedIntegerValue]) {
            state[@"index"]=@(destination);
            [UIView animateWithDuration:.20 delay:0
                options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionCurveEaseInOut
                animations:^{
                    for(NSUInteger i=0;i<rows.count;i++) {
                        CGFloat shift=0;
                        if(i==original) shift=((CGFloat)destination-(CGFloat)original)*slotStep;
                        else if(destination>original && i>original && i<=destination) shift=-slotStep;
                        else if(destination<original && i>=destination && i<original) shift=slotStep;
                        rows[i].transform=shift!=0?CGAffineTransformMakeTranslation(0,shift):CGAffineTransformIdentity;
                    }
                }
                completion:nil];
            // A subtle tick signals the slot has moved, not every frame.
            FMHaptic(UIImpactFeedbackStyleLight,.22);
        }
    } else if(gesture.state==UIGestureRecognizerStateEnded ||
              gesture.state==UIGestureRecognizerStateCancelled ||
              gesture.state==UIGestureRecognizerStateFailed) {
        BOOL cancelled=gesture.state!=UIGestureRecognizerStateEnded;
        NSArray *items=[self visibleApps];
        NSUInteger from=[items indexOfObject:app];
        NSUInteger destination=from;
        if(state) {
            NSArray<UIView *> *rows=state[@"rows"];
            NSUInteger original=[state[@"original"] unsignedIntegerValue];
            NSUInteger index=[state[@"index"] unsignedIntegerValue];
            destination=cancelled?original:index;
            for(UIView *row in rows) row.transform=CGAffineTransformIdentity;
            if(!cancelled && destination!=original && destination<group.arrangedSubviews.count) {
                [group insertArrangedSubview:sourceRow atIndex:destination];
            }
            [group layoutIfNeeded];
        } else if(!cancelled) {
            // Also support interruption/recovery if a recognizer has no
            // matching Began callback; never leave the app unmovable.
            UIView *surface=self.settingsNavigation.topViewController.view ?: self.panel;
            if(!surface) return;
            CGPoint location=[gesture locationInView:surface];
            NSUInteger insertion=0;
            for(NSUInteger i=0;i<self.manageRows.count;i++) {
                if(i==from) continue;
                UIView *row=self.manageRows[i];
                CGRect rect=[row convertRect:row.bounds toView:surface];
                if(location.y>CGRectGetMidY(rect)) insertion=i+1;
            }
            destination=insertion>from?insertion-1:insertion;
        }
        if(!cancelled && from!=NSNotFound && destination!=NSNotFound &&
           destination<items.count && from!=destination) {
            NSMutableArray *order=[NSMutableArray arrayWithCapacity:items.count];
            for(NSDictionary *item in items) [order addObject:FMAppKey(item)];
            NSString *moving=order[from];
            [order removeObjectAtIndex:from];
            [order insertObject:moving atIndex:destination];
            SetPref(@"menuOrder",order);
            FMLog(@"menu-reordered",@"animated-slot");
        }
        if(state) {
            UIView *lifted=state[@"lifted"];
            objc_setAssociatedObject(gesture,@selector(sortDrag:),nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [group layoutIfNeeded];
            [UIView animateWithDuration:.22 delay:0
                options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionCurveEaseOut
                animations:^{
                    lifted.frame=sourceRow.frame;
                    lifted.alpha=.93;
                } completion:^(BOOL finished) {
                    [lifted removeFromSuperview];
                    for(UIView *child in sourceRow.subviews) child.alpha=1;
                    sourceRow.backgroundColor=UIColor.clearColor;
                    sourceRow.layer.borderWidth=0;
                    sourceRow.layer.borderColor=nil;
                    sourceRow.layer.cornerRadius=0;
                    [self refreshUI];
                }];
        } else if(!cancelled) [self refreshUI];
    }
}
- (void)managePage:(UIStackView*)stack {
    NSArray<NSDictionary*> *apps=[self visibleApps];
    NSArray<NSString *> *pins=[self favorites];
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();
    self.manageRows=[NSMutableArray arrayWithCapacity:apps.count];
    UIStackView *group=[UIStackView new];
    group.axis=UILayoutConstraintAxisVertical;
    group.alignment=UIStackViewAlignmentFill;
    group.distribution=UIStackViewDistributionFill;
    group.spacing=0;
    group.backgroundColor=FMThemeColor(FMColorSurface);
    group.layer.cornerRadius=12;
    // Don't clip a lifted row during the full-row drag gesture.
    group.clipsToBounds=NO;
    [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"应用"
                                                              card:group
                                                             theme:theme]];
    for(NSUInteger i=0;i<apps.count;i++) {
        NSDictionary *app=apps[i];
        // One plain row per app: icon, name, and at most two small right-hand
        // captions. Everything that used to live inline (favorite toggle,
        // auto-PiP switch, compatibility segments) is on the App detail page.
        UIControl *row=[UIControl new];
        row.backgroundColor=UIColor.clearColor;
        [row.heightAnchor constraintEqualToConstant:56].active=YES;
        // 重写这一页时漏掉过这一行：行没进栈，应用列表整页是空的，点不进详情页。
        [group addArrangedSubview:row];
        UIView *iconView=[self iconViewForApp:app size:42];
        // The reusable icon is a button wired to switchFromRow: (and carries a
        // long-press hide recognizer); in this list the whole row opens the
        // detail page instead, so the icon keeps only its artwork.
        iconView.userInteractionEnabled=NO;
        UIView *icon=iconView;
        if([icon isKindOfClass:UIControl.class])
            [(UIControl *)icon removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
        for(UIGestureRecognizer *recognizer in icon.gestureRecognizers)
            [icon removeGestureRecognizer:recognizer];
        icon.translatesAutoresizingMaskIntoConstraints=NO;
        [row addSubview:icon];
        UILabel *name=[self label:FMAppRowTitle(app) size:15 weight:UIFontWeightMedium];
        name.translatesAutoresizingMaskIntoConstraints=NO;
        name.numberOfLines=1;
        name.lineBreakMode=NSLineBreakByTruncatingTail;
        [row addSubview:name];
        UIImageSymbolConfiguration *chevCfg=[UIImageSymbolConfiguration
            configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
        UIImageView *chevron=[[UIImageView alloc]
            initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg]];
        chevron.translatesAutoresizingMaskIntoConstraints=NO;
        chevron.userInteractionEnabled=NO;
        chevron.contentMode=UIViewContentModeScaleAspectFit;
        chevron.tintColor=[theme.secondary colorWithAlphaComponent:.7];
        [row addSubview:chevron];
        // Right-hand captions, rightmost first: 自动画中画 then 收藏 (accent).
        UIView *trailing=chevron;
        CGFloat gap=8;
        BOOL autoPiP=[LCOrbitMultitask automaticPiPEnabledForGuest:app];
        if(autoPiP) {
            UILabel *pipLabel=[self label:@"自动画中画" size:13 weight:UIFontWeightRegular];
            pipLabel.translatesAutoresizingMaskIntoConstraints=NO;
            pipLabel.numberOfLines=1;
            pipLabel.textColor=theme.secondary;
            [pipLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                       forAxis:UILayoutConstraintAxisHorizontal];
            [row addSubview:pipLabel];
            [NSLayoutConstraint activateConstraints:@[
                [pipLabel.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-gap],
                [pipLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
            trailing=pipLabel;
        }
        BOOL favored=[pins containsObject:FMAppKey(app)] || [pins containsObject:app[@"path"]];
        if(favored) {
            UILabel *favLabel=[self label:@"收藏" size:13 weight:UIFontWeightRegular];
            favLabel.translatesAutoresizingMaskIntoConstraints=NO;
            favLabel.numberOfLines=1;
            favLabel.textColor=theme.accent;
            [favLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                       forAxis:UILayoutConstraintAxisHorizontal];
            [row addSubview:favLabel];
            [NSLayoutConstraint activateConstraints:@[
                [favLabel.trailingAnchor constraintEqualToAnchor:trailing.leadingAnchor constant:-gap],
                [favLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
            ]];
            trailing=favLabel;
        }
        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:42],
            [icon.heightAnchor constraintEqualToConstant:42],
            [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [name.trailingAnchor constraintLessThanOrEqualToAnchor:trailing.leadingAnchor constant:-gap],
            [chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
            [chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [chevron.widthAnchor constraintEqualToConstant:9],
            [chevron.heightAnchor constraintEqualToConstant:14]
        ]];
        NSString *title=app[@"title"]?:app[@"path"]?:@"App";
        row.accessibilityLabel=title;
        row.accessibilityTraits=UIAccessibilityTraitButton;
        row.accessibilityIdentifier=[@"fm.manage.row." stringByAppendingString:FMAppKey(app)];
        objc_setAssociatedObject(row,@selector(openAppDetail:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [row addTarget:self action:@selector(openAppDetail:) forControlEvents:UIControlEventTouchUpInside];
        // Long-press still reorders the list (the prototype shows no drag
        // handle, but the ordering is a real feature), and it has to win the
        // touch before the row's tap-to-open.
        UILongPressGestureRecognizer *drag=[[UILongPressGestureRecognizer alloc]
            initWithTarget:self action:@selector(sortDrag:)];
        drag.minimumPressDuration=.35;
        drag.cancelsTouchesInView=YES;
        [row addGestureRecognizer:drag];
        objc_setAssociatedObject(row,@selector(sortDrag:),app,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if(i+1<apps.count) {
            UIView *divider=[UIView new];
            divider.translatesAutoresizingMaskIntoConstraints=NO;
            divider.backgroundColor=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.38];
            [row addSubview:divider];
            [NSLayoutConstraint activateConstraints:@[
                [divider.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
                [divider.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
                [divider.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
                [divider.heightAnchor constraintEqualToConstant:.5]
            ]];
        }
        [self.manageRows addObject:row];
    }
    if(!apps.count) {
        UILabel *empty=[self label:@"暂无可管理的应用" size:14 weight:UIFontWeightRegular];
        empty.textColor=FMThemeColor(FMColorSecondary);
        empty.textAlignment=NSTextAlignmentCenter;
        [self addRow:empty height:64 to:group];
    }
    NSArray<NSString *> *missing=[self unavailableFavorites];
    if(missing.count) {
        NSMutableArray<UIView *> *missingRows=[NSMutableArray arrayWithCapacity:missing.count];
        for(NSString *key in missing) {
            UIControl *row=[LCOrbitSettingsViews rowWithTitle:key
                                                        value:nil
                                                       symbol:@"star.slash.fill"
                                                   badgeColor:[UIColor colorWithRed:142/255.0 green:142/255.0 blue:147/255.0 alpha:1]
                                                  destructive:NO showChevron:NO theme:theme
                                                       target:self action:@selector(removeFavorite:)];
            row.accessibilityLabel=[@"取消收藏 " stringByAppendingString:key];
            objc_setAssociatedObject(row,@selector(removeFavorite:),key,OBJC_ASSOCIATION_COPY_NONATOMIC);
            [missingRows addObject:row];
        }
        UIView *missingCard=FMCreateGroupedCard(missingRows,58);
        if(missingCard) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"未显示的收藏" card:missingCard theme:theme]];
    }
}

- (void)openAppDetail:(UIControl *)row {
    NSDictionary *app=objc_getAssociatedObject(row,@selector(openAppDetail:));
    if(!app) return;
    LCOrbitAppDetailVC *detail=[[LCOrbitAppDetailVC alloc] initWithApp:app
                                                                  theme:FMCurrentSettingsTheme()];
    UIView *icon=[[UIView alloc] initWithFrame:CGRectMake(0,0,42,42)];
    FMDrawAppIcon(icon,app,42,[LCOrbitGuestService isCurrentGuest:app]);
    [NSLayoutConstraint activateConstraints:@[
        [icon.widthAnchor constraintEqualToConstant:42],
        [icon.heightAnchor constraintEqualToConstant:42]
    ]];
    detail.appIconView=icon;
    __weak typeof(self) weakSelf=self;
    detail.onAppChanged=^{
        [weakSelf updateSettingsContent];
    };
    [self.settingsNavigation pushViewController:detail animated:YES];
}

- (void)openCompatibility {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"compatibility"];
    [self.settingsNavigation pushViewController:detail animated:YES];
}
- (void)compatibilityPage:(UIStackView *)stack {
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();
    UIControl *diagRow=[LCOrbitSettingsViews rowWithTitle:@"Guest UIKit 诊断"
                                                    value:LCOrbitGuestDiagnosticsLabel([LCOrbitGuestUIKitDiagnostics isEnabled])
                                                   symbol:nil badgeColor:nil
                                              destructive:NO showChevron:YES theme:theme
                                                   target:self action:@selector(pickGuestUIKitDiagnostics)];
    UIView *diagCard=FMCreateGroupedCard(@[diagRow],16);
    if(diagCard) [stack addArrangedSubview:diagCard];

    // Settings is a one-off screen, not the drawer's hot path; keep the
    // uncached scan so the switches never render a stale inventory.
    NSArray<NSDictionary *> *apps=InstalledApps();
    NSMutableArray<UIView *> *rows=[NSMutableArray arrayWithCapacity:MAX(1,apps.count)];
    for(NSDictionary *app in apps) {
        // LC's scene bundleId is the relative installation path, not CFBundleIdentifier.
        NSString *bundle=app[@"path"];
        NSString *title=app[@"title"]?:bundle?:@"App";
        UIView *row=[UIView new];
        UIView *icon=[self iconViewForApp:app size:42];
        icon.translatesAutoresizingMaskIntoConstraints=NO;
        icon.userInteractionEnabled=NO;
        [row addSubview:icon];
        UILabel *name=[self label:title size:15 weight:UIFontWeightMedium];
        name.translatesAutoresizingMaskIntoConstraints=NO;
        name.numberOfLines=1;
        name.lineBreakMode=NSLineBreakByTruncatingTail;
        [row addSubview:name];
        UISegmentedControl *mode=[[UISegmentedControl alloc] initWithItems:@[@"默认",@"UIKit",@"物理"]];
        mode.translatesAutoresizingMaskIntoConstraints=NO;
        mode.selectedSegmentIndex=[LCOrbitMultitask topInsetModeForBundle:bundle];
        mode.enabled=bundle.length>0;
        mode.accessibilityLabel=[title stringByAppendingString:@"，顶部安全区模式"];
        [mode setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        objc_setAssociatedObject(mode,@selector(guestTopInsetModeChanged:),bundle,OBJC_ASSOCIATION_COPY_NONATOMIC);
        [mode addTarget:self action:@selector(guestTopInsetModeChanged:) forControlEvents:UIControlEventValueChanged];
        [row addSubview:mode];
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintEqualToConstant:68],
            [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:15],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:42],
            [icon.heightAnchor constraintEqualToConstant:42],
            [name.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [name.trailingAnchor constraintLessThanOrEqualToAnchor:mode.leadingAnchor constant:-8],
            [mode.widthAnchor constraintEqualToConstant:174],
            [mode.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
            [mode.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
        [rows addObject:row];
    }
    if(!rows.count) {
        UIControl *emptyRow=[LCOrbitSettingsViews rowWithTitle:@"暂无已安装的应用"
                                                         value:nil symbol:nil badgeColor:nil
                                                   destructive:NO showChevron:NO theme:theme
                                                        target:nil action:NULL];
        [rows addObject:emptyRow];
    }
    UIView *card=FMCreateGroupedCard(rows,apps.count?68:16);
    if(card) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"应用兼容性" card:card theme:theme]];
}
- (void)guestUIKitDiagnosticsChanged:(UISegmentedControl *)control {
    [LCOrbitGuestUIKitDiagnostics setEnabled:control.selectedSegmentIndex==1];
    control.selectedSegmentIndex=[LCOrbitGuestUIKitDiagnostics isEnabled]?1:0;
}
- (void)guestTopInsetModeChanged:(UISegmentedControl *)control {
    NSString *bundle=objc_getAssociatedObject(control,@selector(guestTopInsetModeChanged:));
    if(bundle.length) [LCOrbitMultitask setTopInsetMode:control.selectedSegmentIndex forBundle:bundle];
}

- (void)perAppPage:(UIStackView*)s {
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();
    UIView *overrideCard=FMCreateGroupedCard(@[
        [self switchRowWithTitle:@"启用独立设置" key:[@"override." stringByAppendingString:GuestID()] defaultValue:NO tag:7]
    ],16);
    if(overrideCard) {
        [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:FMHostUI()?@"LC 主界面独立设置":@"当前 App 独立设置"
                                                              card:overrideCard theme:theme]];
    }

    CGFloat alphaVal=Clamp(FloatPref([@"appAlpha." stringByAppendingString:GuestID()],FloatPref(@"idleAlpha",.72)),.20,1.0);
    UIView *alphaRow=[self groupedSliderRowWithTitle:@"微珠透明度"
                                           valueText:[NSString stringWithFormat:@"%ld%%",lround(alphaVal*100)]
                                                 min:.20 max:1.0 value:alphaVal tag:12
                                          continuous:YES releaseAction:NULL];
    UIView *doubleTapRow=[self switchRowWithTitle:@"双击展开（游戏防误触）"
                                              key:[@"doubleTap." stringByAppendingString:GuestID()]
                                     defaultValue:NO tag:8];
    UIView *appearanceCard=FMCreateGroupedCard(@[alphaRow,doubleTapRow],16);
    if(appearanceCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"外观与位置" card:appearanceCard theme:theme]];

    UIView *confirmCard=FMCreateGroupedCard(@[
        [self switchRowWithTitle:@"当前 App 切换前确认" key:AppPref() defaultValue:BoolPref(@"confirm",YES) tag:4]
    ],16);
    if(confirmCard) [s addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"单任务切换行为" card:confirmCard theme:theme]];
}
- (void)automaticPiPChanged:(UISwitch *)control {
    NSDictionary *app=objc_getAssociatedObject(control,@selector(automaticPiPChanged:));
    NSError *error=nil;
    if(!app || ![LCOrbitMultitask setAutomaticPiPEnabled:control.isOn forGuest:app error:&error]) {
        control.on=app?[LCOrbitMultitask automaticPiPEnabledForGuest:app]:NO;
        [self showMessage:@"设置未保存" details:error.localizedDescription?:@"无法设置此 App 的自动画中画。"];
    }
}
- (void)multitaskModeChanged:(UISegmentedControl *)control {
    NSError *error=nil;
    BOOL saved=control.selectedSegmentIndex==2?[LCOrbitMultitask setUseAdaptiveSwitcher:YES error:&error]:
        [LCOrbitMultitask setUseSystemMenu:control.selectedSegmentIndex==0 error:&error];
    if(!saved) {
        control.selectedSegmentIndex=[LCOrbitMultitask usesAdaptiveSwitcher]?2:([LCOrbitMultitask usesSystemMenu]?0:1);
        [self showMessage:@"无法切换多任务菜单" details:error.localizedDescription?:@"当前 LC 不支持此功能。"];
    } else {
        FMLog(@"multitask-mode",control.selectedSegmentIndex==2?@"adaptive":(control.selectedSegmentIndex==1?@"bead-fullscreen":@"lc-system"));
        [self refreshUI];
    }
}
- (void)multitaskPresentationChanged:(UISegmentedControl *)control {
    NSError *error=nil;NSInteger presentation=control.selectedSegmentIndex==1?1:0;
    if(![LCOrbitMultitask setTaskSwitcherPresentation:presentation error:&error]) {
        control.selectedSegmentIndex=[LCOrbitMultitask taskSwitcherPresentation];
        [self showMessage:@"无法切换任务呈现方式" details:error.localizedDescription?:@"当前 LC 宿主暂不支持此模式。"];
    } else {
        FMLog(@"multitask-presentation",presentation==1?@"ipad":@"iphone");
        [self refreshUI];
    }
}
- (void)switchChanged:(UISwitch*)sw {
    if(sw.tag==19) {
        NSError *error=nil;
        if(![LCOrbitMultitask setEnabled:sw.isOn error:&error]) {
            sw.on=[LCOrbitMultitask isEnabled];
            [self showMessage:@"无法调整多任务" details:error.localizedDescription];
        }
        [self refreshUI];return;
    }
    NSString *key=nil;
    switch(sw.tag) {
        case 1:key=@"haptic";break;
        case 2:key=@"confirm";break;
        case 3:key=@"showRestart";break;
        case 7:key=[@"override." stringByAppendingString:GuestID()];break;
        case 8:key=[@"doubleTap." stringByAppendingString:GuestID()];break;
        case 20:key=@"recentAppsFirst";break;
        case 22:key=@"unlockOrientation";break;
        case 23:key=@"keepScreenAwake";break;
        case 24:key=@"lockBanRightLandscape";break;
        case 25:key=@"autoCheckUpdate";break;
        case 26:key=@"autoLaunchLastApp";break;
        case 27:key=@"adaptiveActivePreviewOnly";break;
        case 28:key=@"multitaskKeepAlive";break;
        case 4:key=AppPref();break;
        default:return;
    }
    SetPref(key,@(sw.isOn));
    if(sw.tag==25) {
        [self syncAutomaticUpdateTimer];
        if(sw.isOn) {
            [self checkOrbUpdateIfNeeded];
        } else {
            self.orbUpdateAvailable=NO;
            [self applyOrbUpdateIndicator];
        }
        [self refreshOrbPreview];
        FMLog(@"auto-check-update",sw.isOn?@"on":@"off");
    }
    if(sw.tag==24) {
        FMLog(@"lock-ban-right-landscape",sw.isOn?@"on":@"off");
    }
    if(sw.tag==26) {
        FMLog(@"auto-launch-last-app",sw.isOn?@"on":@"off");
    }
    if(sw.tag==27) {
        FMLog(@"adaptive-active-preview-only",sw.isOn?@"on":@"off");
    }
    if(sw.tag==28) {
        // 「后台保活」开关：同时管多任务窗口保活和音频保活（防系统回收）。
        [LCOrbitKeepAlive sync];
        FMLog(@"keep-alive",sw.isOn?@"on":@"off");
    }
    if(sw.tag==23) {
        [self syncScreenAwakeState];
        FMLog(@"keep-screen-awake",sw.isOn?@"on":@"off");
    }
    if(sw.tag==20) {
        if(sw.isOn) { self.appsScrollOffset=0; [self rememberCurrentApp]; }
        FMLog(@"recent-apps-first",sw.isOn?@"on":@"off");
    }
    if(sw.tag==3||sw.tag==7||sw.tag==8) [self draw];
}
// The per-app bead opacity slider.
- (void)sliderChanged:(UISlider*)slider {
    if(slider.tag==113) {
        // Follow the thumb so the percent tracks it, but leave the write to release.
        CGFloat strength=round(Clamp(slider.value,0,1)*20)/20; // 5% steps keep the middle a real midpoint
        ((UILabel *)[slider.superview viewWithTag:1113]).text=FMHapticPercent(strength);
        return;
    }
    if(slider.tag==112) {
        CGFloat bottomGap=round(Clamp(slider.value,0,80));
        slider.value=bottomGap;
        ((UILabel *)[slider.superview viewWithTag:LCOrbitSettingsSliderValueTag]).text=
            [NSString stringWithFormat:@"%.0f",bottomGap];
        SetPref(@"adaptiveDockBottomGap",@(bottomGap));
        FMLog(@"adaptive-dock-position",[NSString stringWithFormat:@"bottom-gap=%.0f",bottomGap]);
        return;
    }
    if(slider.tag!=12) return;
    ((UILabel *)[slider.superview viewWithTag:LCOrbitSettingsSliderValueTag]).text=
        [NSString stringWithFormat:@"%ld%%",lround(slider.value*100)];
    SetPref([@"appAlpha." stringByAppendingString:GuestID()],@(slider.value));
    [self refreshOrbPreview];
    CGFloat alpha=BoolPref([@"override." stringByAppendingString:GuestID()],NO)?
        FloatPref([@"appAlpha." stringByAppendingString:GuestID()],FloatPref(@"idleAlpha",.72)):
        FloatPref(@"idleAlpha",.72);
    self.orb.alpha=alpha;
}
// Settle the haptic strength slider: snap to the 5% grid, store it, preview it.
- (void)hapticSliderReleased:(UISlider*)slider {
    CGFloat strength=round(Clamp(slider.value,0,1)*20)/20;
    slider.value=strength;
    ((UILabel *)[slider.superview viewWithTag:1113]).text=FMHapticPercent(strength);
    FMStagePreference(@"hapticStrength",@(strength));
    // The boolean is what older builds read. Keep it in step with the slider.
    SetPref(@"haptic",@(strength>0));
    FMCommitStagedPreferences();
    FMHaptic(UIImpactFeedbackStyleLight,.40);
}
- (void)openMenuLogs {
    if(!self.settingsNavigation) return;
    [self.settingsNavigation pushViewController:[[LCOrbitLogViewer alloc] initWithTweakAudit:NO] animated:YES];
}
- (void)openTweakLogs {
    if(!self.settingsNavigation) return;
    [self.settingsNavigation pushViewController:[[LCOrbitLogViewer alloc] initWithTweakAudit:YES] animated:YES];
}
- (void)exportLogs {
    FMLog(@"diagnostics-export",@"user-requested");
    NSData *content=[LCOrbitLog dataForKind:@"runtime"];
    NSString *out=[NSTemporaryDirectory() stringByAppendingPathComponent:@"LCOrbit-Runtime.json"];
    if(![content writeToFile:out atomically:YES]) {
        [self showMessage:@"导出失败" details:@"无法准备诊断文件"];
        return;
    }
    UIViewController *presenter=self.settingsNavigation.topViewController ?: self.window.rootViewController;
    if(presenter.presentedViewController) return;
    UIActivityViewController *share=[[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:out]] applicationActivities:nil];
    UIPopoverPresentationController *popover=share.popoverPresentationController;
    if(popover) {
        popover.sourceView=presenter.view;
        popover.sourceRect=CGRectMake(CGRectGetMidX(presenter.view.bounds), 80, 1, 1);
    }
    [presenter presentViewController:share animated:YES completion:nil];
}
- (void)clearLogs {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"清空诊断日志？"
        message:@"只会清除悬浮菜单日志，不影响 App 或设置。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [LCOrbitLog clearKind:@"runtime"];
    }]];
    UIViewController *presenter=self.settingsNavigation.topViewController ?: self.window.rootViewController;
    if(!presenter.presentedViewController)
        [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)appendResetStyleRow:(UIStackView *)stack {
    [self appendResetRow:stack title:@"恢复默认设置" action:@selector(resetStyle)];
}
- (void)appendResetRow:(UIStackView *)stack title:(NSString *)title action:(SEL)action {
    UIControl *row=[LCOrbitSettingsViews rowWithTitle:title
                                                value:nil
                                               symbol:nil
                                           badgeColor:nil
                                          destructive:YES
                                          showChevron:NO
                                                theme:FMCurrentSettingsTheme()
                                               target:self
                                               action:action];
    UIView *card=FMCreateGroupedCard(@[row],16);
    if(card) [stack addArrangedSubview:card];
}
- (void)resetStyle {
    UIViewController *top=self.settingsNavigation.topViewController?:self.settingsWindow.rootViewController;
    if(top.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"恢复所有默认设置？"
        message:@"悬浮微珠、展开栏布局、透明度、主题配色及基础交互等所有设置都会恢复为初始默认值。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf performResetAllSettings];
    }]];
    if(top) {
        [top presentViewController:alert animated:YES completion:nil];
    } else {
        [self performResetAllSettings];
    }
}
- (void)performResetAllSettings {
    [self resetDockSettings];
    SetPref(@"petInBead",@NO);
    SetPref(@"showRestart",@YES);
    SetPref(@"haptic",@YES);
    FMStagePreference(@"hapticStrength",@(.5));
    FMCommitStagedPreferences();
    SetPref(@"recentAppsFirst",@NO);
    SetPref(@"appearanceMode",@(0));
    SetPref(@"unlockOrientation",@YES);
    SetPref(@"lockBanRightLandscape",@YES);
    for(NSString *key in @[@"accentLight",@"accentDark",@"theme",@"preferDarkIcons",@"orbWidth",@"easterEggIOSTheme"]) {
        [HostDefaults() removeObjectForKey:Pref(key)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        UIUserInterfaceStyle skin=FMMenuOverride();
        self.overlayView.overrideUserInterfaceStyle=skin;
        if(self.settingsWindow) self.settingsWindow.overrideUserInterfaceStyle=skin;
        [self refreshUI];
    });
}
- (void)invalidatePendingLaunch {
    self.launchGeneration++;
    self.launchPending=NO;
}
- (void)launchApp:(NSDictionary *)app {
    NSUUID *dockToken=[LCOrbitTaskSwitcher dockLaunchTokenForApp:app];
    UIWindowScene *scene=self.settingsWindow.windowScene?:self.window.windowScene;
    LCOrbitContext *context=self.orbitContext;
    if(self.launchPending || !context || !scene ||
       ![[LCOrbitCore sharedCore] isModuleEnabled:@"FloatingMenu"] ||
       scene.activationState!=UISceneActivationStateForegroundActive ||
       UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
        return;
    }
    // Reserve before sharing (and before publishing events that may reenter).
    // A mode change must cancel this request rather than choose a new backend.
    NSUInteger generation=++self.launchGeneration;
    self.launchPending=YES;
    BOOL multitask=[LCOrbitMultitask isEnabled],systemMenu=[LCOrbitMultitask usesSystemMenu];
    self.launchMultitaskMode=multitask;
    self.launchSystemMenuMode=systemMenu;
    BOOL hostUI=FMHostUI();
    NSString *guestID=[GuestID() copy]?:@"";
    NSDictionary *target=[app copy];
    // Persist before launch: classic switching may destroy this Guest process.
    [self persistAppsScroll];
    FMLog(@"switch-request",FMAppKey(target));
    [context.events publish:@"orbit.guest.switchRequested"
        payload:@{@"target":FMAppKey(target),@"guestID":guestID}];
    __weak typeof(self) weakSelf=self;
    FMSyncSharedTweaks(^{
        typeof(self) manager=weakSelf;
        if(!manager || manager.launchGeneration!=generation || !manager.launchPending) {
            [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
            return;
        }
        UIWindowScene *currentScene=manager.settingsWindow.windowScene?:manager.window.windowScene;
        if(manager.orbitContext!=context || currentScene!=scene ||
           scene.activationState!=UISceneActivationStateForegroundActive ||
           UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
           ![[LCOrbitCore sharedCore] isModuleEnabled:@"FloatingMenu"] ||
           [LCOrbitMultitask isEnabled]!=multitask || [LCOrbitMultitask usesSystemMenu]!=systemMenu ||
           FMHostUI()!=hostUI || ![(GuestID()?:@"") isEqualToString:guestID]) {
            [manager invalidatePendingLaunch];
            [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
            FMLog(@"switch-cancelled",@"launch-context-changed");
            return;
        }
        NSError *error=nil;
        [LCOrbitTaskSwitcher beginDockLaunch:dockToken];
        BOOL accepted=[LCOrbitGuestService launchGuest:target error:&error];
        if(manager.launchGeneration!=generation) {
            [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
            return;
        }
        manager.launchPending=NO;
        if(!accepted) {
            [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
            FMLog(@"switch-rejected",error.localizedDescription);
            [manager showMessage:@"暂不可切换" details:error.localizedDescription];
            return;
        }
        FMRememberOpenedApp(target);
        FMLog(@"switch-accepted",multitask?@"host-multitask":@"classic");
        manager.isOpen=NO;[manager draw];
    });
}
- (void)showMultitaskMenuExpanded:(BOOL)expanded {
    FMBeginPreferenceSnapshot();
    @try {
    if(![LCOrbitMultitask isEnabled]) return;
    [self installIfPossible];
    if(!self.window || self.settingsWindow) return;
    if([LCOrbitMultitask usesSystemMenu]) { [self draw];return; }
    self.apps=InstalledAppsCached();self.page=@"apps";
    [self rememberCurrentApp];
    if(expanded && [self usesAdaptiveDrawer]) { [self presentAdaptiveDrawer];return; }
    if(expanded && !self.isOpen) {
        [self loadAppsScroll];
        self.isOpen=YES;
    }
    if(self.isOpen && self.appsScroll && self.panel) [self requestAppsRefresh];
    else [self draw];
    } @finally { FMEndPreferenceSnapshot(); }
}
- (void)launchPath:(NSString *)path uuid:(NSString *)uuid {
    [self persistAppsScroll];
    FMLog(@"switch-request",[path isEqualToString:@"ui"]?@"return-home":@"new-guest");
    if([path isEqualToString:@"ui"]) {
        sHasAttemptedAutoLaunch=YES;
    }
    if(![path isEqualToString:@"ui"] &&
       ![LCOrbitGuestService isEligibleGuestPath:path uuid:uuid]) {
        FMLog(@"switch-rejected",@"guest-ineligible");
        [self showMessage:@"不可安全切换" details:@"目标 App 不存在、已锁定、需要 JIT，或补丁需要在 LC 中重新签名。请先返回 LC 启动。"];
        return;
    }
    [self.orbitContext.events publish:@"orbit.guest.switchRequested"
                          payload:@{@"target":path,@"guestID":GuestID()}];
    NSError *error=nil;
    // The service revalidates eligibility before invoking LC's launcher.
    if(![LCOrbitGuestService launchGuestPath:path uuid:uuid error:&error]) {
        FMLog(@"switch-rejected",error.domain?:@"unknown");
        NSString *title=error.code==LCOrbitGuestErrorIneligible?@"不可安全切换":@"切换失败";
        [self showMessage:title details:error.localizedDescription?:@"启动失败"];
        return;
    }
    if(![path isEqualToString:@"ui"]) for(NSDictionary *app in self.apps) {
        if([app[@"path"] isEqualToString:path] && [app[@"uuid"] isEqualToString:uuid]) {
            FMRememberOpenedApp(app);break;
        }
    }
    FMLog(@"switch-accepted",@"LCOrbitGuestService");
}
// 标记本次冷启动是否已尝试过自动启动，防止在运行中因切前台或返回首页而死循环拉起
static BOOL sHasAttemptedAutoLaunch=NO;

- (void)checkAutoLaunchLastAppIfNeeded {
    // 仅在 LiveContainer 宿主前台界面有效，Guest App 内部不触发
    if(!FMHostUI()) return;
    // 检查用户是否开启了“启动自动打开上次应用”
    if(!BoolPref(@"autoLaunchLastApp",NO)) return;
    // 单次进程生命周期内只触发一次
    if(sHasAttemptedAutoLaunch) return;
    sHasAttemptedAutoLaunch=YES;

    NSString *lastAppKey=StringPref(@"lastActiveAppKey",nil);
    if(!lastAppKey.length || [lastAppKey isEqualToString:@"ui"] || [lastAppKey isEqualToString:@"builtin/SideStore"]) {
        FMLog(@"auto-launch-skip",@"last-page-was-home");
        return;
    }

    __weak typeof(self) weakSelf=self;
    // 延迟 0.35 秒，等待 LiveContainer 宿主界面与 Scene 彻底完成前台就绪
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        typeof(self) manager=weakSelf;
        if(!manager) return;
        // 若已不再处于宿主 UI，或正在拉起/处于设置页面，则安全取消
        if(!FMHostUI() || manager.launchPending || manager.settingsWindow) return;

        NSArray<NSDictionary *> *allApps=InstalledAppsCached();
        NSDictionary *target=nil;
        for(NSDictionary *app in allApps) {
            if([FMAppKey(app) isEqualToString:lastAppKey] || [app[@"identity"] isEqualToString:lastAppKey]) {
                target=app;
                break;
            }
        }

        if(!target) {
            FMLog(@"auto-launch-skip",@"app-not-found-or-deleted");
            return;
        }

        // 安全检查：如果该 App 已被隐藏、锁定、不可启动或需要 JIT 等，则留在首页
        if(![target[@"launchable"] boolValue] || [target[@"locked"] boolValue] || [target[@"hidden"] boolValue]) {
            FMLog(@"auto-launch-blocked",target[@"status"]?:@"not-launchable");
            return;
        }

        [manager installIfPossible];
        FMLog(@"auto-launch-exec",FMAppKey(target));
        [manager launchApp:target];
    });
}

- (void)showMessage:(NSString *)title details:(NSString *)detail {
    FMLog(@"ui-warning",title);
    UIViewController *presenter=self.settingsNavigation.topViewController ?: self.window.rootViewController;
    if(!presenter.presentedViewController) {
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:detail preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [presenter presentViewController:alert animated:YES completion:nil];
    }
}
- (void)confirmTitle:(NSString*)title action:(void(^)(void))action {
    [self confirmTitle:title action:action cancellation:nil];
}
- (void)confirmTitle:(NSString *)title action:(void (^)(void))action cancellation:(void (^)(void))cancel {
    BOOL independent=BoolPref([@"override." stringByAppendingString:GuestID()],NO);
    BOOL confirm=independent?BoolPref(AppPref(),BoolPref(@"confirm",YES)):BoolPref(@"confirm",YES);
    if(!confirm) {action();return;}
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title
        message:([LCOrbitMultitask isEnabled] && ![title containsString:@"SideStore"])?
            @"将打开或切回目标任务，其他任务继续保留。":@"经典单任务切换会结束当前 App 的内存状态；请先保存进度。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){if(cancel)cancel();}]];
    [alert addAction:[UIAlertAction actionWithTitle:@"继续" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){action();}]];
    UIViewController *presenter=self.window.rootViewController;
    if(presenter&&!presenter.presentedViewController)
        [presenter presentViewController:alert animated:YES completion:nil];
    else if(cancel)cancel();
}
- (void)openBuiltinSideStore {
    [self persistAppsScroll];
    NSError *error=nil;
    if(![LCOrbitGuestService launchBuiltInSideStoreWithError:&error]) {
        FMLog(@"sidestore-failed",error.domain?:@"unknown");
        NSString *title=error.code==LCOrbitGuestErrorSideStoreMissing?@"SideStore 不可用":@"切换失败";
        [self showMessage:title details:error.localizedDescription?:@"SideStore 启动失败"];
        return;
    }
    FMLog(@"sidestore-launch",@"one-shot builtinSideStore selected token");
}
- (void)compactReturnHome {
    // Compact mode has one explicit Home action. Never treat it as a
    // collapse-only control or ask for the standard-mode confirmation.
    [self persistAppsScroll];
    FMLog(@"compact-home",FMHostUI()?@"host":@"guest");
    SetPref(@"lastActiveAppKey",@"ui");
    sHasAttemptedAutoLaunch=YES;
    if([LCOrbitMultitask isEnabled]) {
        [LCOrbitMultitask showHome];
        self.isOpen=NO;
        [self draw];
        return;
    }
    if(FMHostUI()) {
        // The host already displays LC's home; dismiss the drawer.
        if(self.isOpen) [self toggle];
        return;
    }
    [self launchPath:@"ui" uuid:nil];
}
- (BOOL)usesAdaptiveDrawer {
    return [LCOrbitMultitask isEnabled] && [LCOrbitMultitask usesAdaptiveSwitcher] && ![LCOrbitMultitask usesNativeTaskWindows];
}
- (BOOL)presentAdaptiveDrawer {
    if(![self usesAdaptiveDrawer] || self.settingsWindow || !self.window) return NO;
    UIWindowScene *scene=self.window.windowScene ?: [LCOrbitHost activeScene];
    [self persistAppsScroll];
    self.page=@"apps";self.isOpen=NO;
    [self removePanel];[self drawOrb];
    [self rememberCurrentApp];
    NSArray *apps=[self orderedAppsForMenu];
    BOOL compact=BoolPref(@"compactMode",NO);
    // Adaptive Dock is a different surface from the legacy drawer. Its icon
    // size follows the dedicated slider, regardless of compact/list mode.
    CGFloat iconSize=FMMenuStyleValue(@"adaptiveDockIconSize");
    UIColor *iconFrameColor=compact&&BoolPref(@"iconFrame",NO)?
        [FMThemeColor(FMColorRow) colorWithAlphaComponent:FMClearGlassEnabled()?.64:.74]:nil;
    __weak typeof(self) weakSelf=self;
    NSError *error=nil;
    BOOL presented=[LCOrbitTaskSwitcher presentInScene:scene apps:apps dockIconSize:iconSize iconProvider:^UIView *(NSDictionary *app,CGFloat size,BOOL current) {
        UIView *tile=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
        UIView *icon=tile;
        if(iconFrameColor) {
            tile.backgroundColor=iconFrameColor;
            tile.layer.cornerRadius=size*.26;
            tile.layer.cornerCurve=kCACornerCurveContinuous;
            icon=[[UIView alloc] initWithFrame:CGRectInset(tile.bounds,3,3)];
            [tile addSubview:icon];
        }
        FMDrawAppIcon(icon,app,CGRectGetWidth(icon.bounds),current);
        if([app[@"shared"] boolValue]) {
            CGFloat side=MIN(14,floor(CGRectGetWidth(icon.bounds)*.42));
            UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration configurationWithPointSize:side*.52 weight:UIImageSymbolWeightBold];
            UIImageView *badge=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrowshape.turn.up.left.fill" withConfiguration:configuration]];
            badge.frame=CGRectMake(0,0,side,side);
            badge.layer.cornerRadius=side/2;
            badge.backgroundColor=[UIColor colorNamed:@"BadgeColor"]?:UIColor.systemOrangeColor;
            badge.tintColor=UIColor.whiteColor;
            badge.contentMode=UIViewContentModeCenter;
            [icon addSubview:badge];
        }
        tile.accessibilityValue=FMAppStatus(app,current);
        return tile;
    } launchHandler:^(NSDictionary *app){
        [weakSelf switchToApp:app];
    } error:&error];
    if(!presented) {
        [self showMessage:@"无法打开任务切换" details:error.localizedDescription?:@"请稍后重试。"];
        return NO;
    }
    [self refreshInventoryInBackground];
    return YES;
}
- (void)goHome {
    SetPref(@"lastActiveAppKey",@"ui");
    sHasAttemptedAutoLaunch=YES;
    if([LCOrbitMultitask isEnabled]) {
        [LCOrbitMultitask showHome];self.isOpen=NO;[self draw];
        return;
    }
    if(FMHostUI()) {
        [self toggle];
        return;
    }
    [self confirmTitle:@"返回 LiveContainer？" action:^{
        [self launchPath:@"ui" uuid:nil];
    }];
}
- (void)closeApp:(NSDictionary *)app sender:(UIControl *)sender collapse:(BOOL)collapse {
    NSDictionary *target=[app copy];
    if(!target || ![LCOrbitMultitask isRunningGuest:target]) {
        FMLog(@"task-close-rejected",@"not-running-or-stale");
        [self showMessage:@"任务未运行" details:@"应用已退出或运行状态已变化，没有关闭其他任务。"];
        return;
    }
    [self persistAppsScroll];
    NSError *error=nil;
    if(![LCOrbitMultitask closeGuest:target error:&error]) {
        FMLog(@"task-close-rejected",error.localizedDescription?:@"unknown");
        [self showMessage:@"关闭任务失败" details:error.localizedDescription?:@"请稍后重试。"];
        return;
    }
    sender.enabled=NO;
    FMLog(@"task-close-requested",FMAppKey(target));
    if(collapse) { self.isOpen=NO;[self draw]; }
}
- (void)closeTaskFromButton:(UIControl *)sender {
    NSDictionary *app=objc_getAssociatedObject(sender,@selector(closeTaskFromButton:));
    [self closeApp:app sender:sender collapse:NO];
}
- (void)closePictureInPicture {
    NSError *error=nil;
    if(![LCOrbitMultitask stopPiPIfActive:&error]) {
        FMLog(@"pip-close-rejected",error.localizedDescription?:@"not-active");
        [self showMessage:@"关闭画中画失败" details:error.localizedDescription?:@"画中画可能已经结束。"];
        return;
    }
    FMLog(@"pip-close-requested",nil);
    self.isOpen=NO;
    [self draw];
}
- (void)closeMultitaskGuest {
    if([LCOrbitMultitask usesNativeTaskWindows]) {
        NSString *sceneIdentifier=self.window.windowScene.session.persistentIdentifier;
        for(NSDictionary *task in [LCOrbitMultitask runningTasks]) {
            if(!sceneIdentifier || ![task[@"sceneIdentifier"] isEqual:sceneIdentifier]) continue;
            NSError *error=nil;
            if([LCOrbitMultitask closeTask:task error:&error]) {self.isOpen=NO;[self draw];}
            else [self showMessage:@"关闭任务失败" details:error.localizedDescription];
            return;
        }
        [self showMessage:@"没有当前任务" details:@"当前窗口没有正在运行的 App。"];return;
    }
    for(NSDictionary *app in self.apps)
        if([LCOrbitMultitask isCurrentGuest:app]) {
            [self closeApp:app sender:nil collapse:YES];return;
        }
    [self showMessage:@"没有当前任务" details:@"先从微珠打开或切回一个 App。"];
}
- (void)restart {
    if(FMHostUI()) return;
    for(NSDictionary *app in self.apps) {
        if([LCOrbitGuestService isCurrentGuest:app]) {
            NSDictionary *target=app;
            [self confirmTitle:@"重新启动当前 App？" action:^{
                [self launchApp:target];
            }];
            return;
        }
    }
}
- (void)switchFromRow:(UIControl *)sender {
    NSDictionary *app=objc_getAssociatedObject(sender,@selector(switchFromRow:));
    [self switchToApp:app];
}
- (void)switchToApp:(NSDictionary *)app {
    if(!app)return;
    NSUUID *dockToken=[LCOrbitTaskSwitcher dockLaunchTokenForApp:app];
    if([LCOrbitGuestService isCurrentGuest:app]) {
        [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
        return;
    }
    if(![app[@"builtin"] boolValue] && ![app[@"launchable"] boolValue]) {
        [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
        NSString *detail=app[@"status"] ?: @"请从 LC 启动。";
        if([app[@"hidden"] boolValue]) {
            detail=@"App 已隐藏无法开启，请解除隐藏状态或去 LiveContainer 验证启用";
        } else if([app[@"locked"] boolValue]) {
            detail=@"App 已上锁，请在 LiveContainer 解除锁定状态";
        } else if([detail isEqualToString:@"需要 JIT"]) {
            detail=@"已开启 JIT，请在 LiveContainer 主页启用";
        }
        [self showMessage:@"暂不可切换" details:detail];
        return;
    }
    // Multitasking keeps other tasks alive, so switching between apps is
    // an immediate operation. The confirmation preference applies only to
    // classic single-task switching, where the current guest may be terminated.
    if([LCOrbitMultitask isEnabled]) {
        [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
        if([app[@"builtin"] boolValue]) [self openBuiltinSideStore];
        else [self launchApp:app];
        return;
    }
    // There is nothing to confirm on the first launch from the LiveContainer
    // host. Confirmation is only meaningful when this process is hosting a
    // currently running Guest that a classic single-task switch will replace.
    if(!GuestInfo()) {
        [LCOrbitTaskSwitcher cancelDockLaunch:dockToken];
        if([app[@"builtin"] boolValue]) [self openBuiltinSideStore];
        else [self launchApp:app];
        return;
    }
    if([app[@"builtin"] boolValue]) {
        [self confirmTitle:@"切换到 SideStore？" action:^{ [self openBuiltinSideStore]; }];
        return;
    }
    [self confirmTitle:[NSString stringWithFormat:@"切换到 %@？",app[@"title"]] action:^{
        [self launchApp:app];
    } cancellation:^{[LCOrbitTaskSwitcher cancelDockLaunch:dockToken];}];
}
@end

// Inset-grouped iOS settings home, separate from the in-Guest switcher.
@implementation FMSettingsRootController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"设置";
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeAlways;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    UIScrollView *scroll=[UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.backgroundColor=UIColor.clearColor;
    scroll.alwaysBounceVertical=YES;
    scroll.showsVerticalScrollIndicator=YES;
    [self.view addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.contentScroll=scroll;
    __weak typeof(self) weakSelf=self;
    self.updateReleaseObserver=[NSNotificationCenter.defaultCenter addObserverForName:FMUpdateReleaseAvailable
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [weakSelf tryAutomaticUpdatePrompt];
        }];
    self.updateActivationObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [weakSelf tryAutomaticUpdatePrompt];
        }];
    [self rebuild];
}
- (UIControl *)navigationRow:(NSString *)name subtitle:(NSString *)subtitle
                     symbol:(NSString *)symbol badgeColor:(UIColor *)badgeColor action:(SEL)action {
    UIControl *row=FMSettingsNavigationRow(name,subtitle,symbol,badgeColor,self,action);
    if(action==@selector(checkForUpdates)) self.updateStatusLabel=(UILabel *)[row viewWithTag:9235];
    return row;
}
- (UIControl *)navigationRowSubtle:(NSString *)name subtitle:(NSString *)subtitle
                           symbol:(NSString *)symbol badgeColor:(UIColor *)badgeColor action:(SEL)action {
    UIControl *row=FMSettingsNavigationRowCustom(name,subtitle,symbol,badgeColor,YES,self,action);
    if(action==@selector(checkForUpdates)) self.updateStatusLabel=(UILabel *)[row viewWithTag:9235];
    return row;
}
- (void)openRepository {
    NSURL *url=[NSURL URLWithString:FMRepositoryURL];
    if(url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
- (void)dealloc {
    if(self.updateReleaseObserver) [NSNotificationCenter.defaultCenter removeObserver:self.updateReleaseObserver];
    if(self.updateActivationObserver) [NSNotificationCenter.defaultCenter removeObserver:self.updateActivationObserver];
}
- (BOOL)isSettingsRootVisible {
    return self.isViewLoaded && self.view.window && !self.view.window.hidden &&
        self.navigationController.topViewController==self && !self.isBeingDismissed &&
        !self.navigationController.isBeingDismissed &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        (!self.view.window.windowScene ||
         self.view.window.windowScene.activationState==UISceneActivationStateForegroundActive);
}
- (UIViewController *)visibleSelfUpdatePresenter {
    if([self isSettingsRootVisible]) return self;
    UIViewController *top=self.navigationController.topViewController;
    if([top isKindOfClass:LCOrbitUpdateSettingsVC.class] && top.isViewLoaded &&
       top.view.window && !top.view.window.hidden && !top.isBeingDismissed &&
       !self.navigationController.isBeingDismissed &&
       UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
       (!top.view.window.windowScene ||
        top.view.window.windowScene.activationState==UISceneActivationStateForegroundActive)) {
        return top;
    }
    return nil;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self tryAutomaticUpdatePrompt];
}
- (void)versionRowTapped:(id)sender {
    NSTimeInterval now=[NSDate timeIntervalSinceReferenceDate];
    if(now - self.lastEasterEggTapTime > 1.2) {
        self.easterEggTapCount=0;
    }
    self.lastEasterEggTapTime=now;
    self.easterEggTapCount++;
    if(self.easterEggTapCount >= 5) {
        self.easterEggTapCount=0;
        [self toggleEasterEggIOSTheme];
    }
}
- (void)handleEasterEggPress:(UILongPressGestureRecognizer *)gesture {
    if(gesture.state == UIGestureRecognizerStateBegan) {
        self.easterEggTapCount=0;
        [self toggleEasterEggIOSTheme];
    }
}
- (void)toggleEasterEggIOSTheme {
    BOOL current=BoolPref(@"easterEggIOSTheme", NO);
    BOOL newState=!current;
    SetPref(@"easterEggIOSTheme", @(newState));
    
    if(HapticStrength()>0) {
        if(@available(iOS 10.0, *)) {
            UINotificationFeedbackGenerator *feedback=[UINotificationFeedbackGenerator new];
            [feedback prepare];
            [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
        }
    }
    
    [[FMManager shared] refreshUI];
    [[FMManager shared] updateEasterEggSnowEffect];
    [self rebuild];
    
    if(newState) {
        [[FMManager shared] triggerEasterEggConfetti];
    }
    
    NSString *msg=newState ? @"已启用 iOS 原生风格主题，并开启动态屏保。\n\n一缕烟花，赠君欢喜；\n一场飞雪，为君而来。" : @"已恢复用户自定义主题配色！";
    [self presentAlertTitle:newState ? @"彩蛋已开启 🎉" : @"彩蛋已关闭" message:msg];
}
- (void)presentAlertTitle:(NSString *)title message:(NSString *)message {
    if(![self isSettingsRootVisible]) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)backupConfigToiCloud {
    if(self.presentedViewController) return;
    NSDictionary *prefs=[[LCOrbitStorage preferences] dictionaryRepresentation];
    NSMutableDictionary *doc=[NSMutableDictionary dictionary];
    doc[@"name"]=@"LCFloatingMenu";
    doc[@"version"]=FM_MENU_VERSION;
    doc[@"exportTime"]=[NSDateFormatter localizedStringFromDate:[NSDate date]
                                                    dateStyle:NSDateFormatterMediumStyle
                                                    timeStyle:NSDateFormatterMediumStyle];
    doc[@"preferences"]=prefs?:@{};

    NSError *error=nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:doc
        options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:&error];
    if(!data || error) {
        [self presentAlertTitle:@"备份失败" message:error.localizedDescription?:@"JSON 序列化失败。"];
        return;
    }
    NSString *tempDir=NSTemporaryDirectory();
    NSString *file=[tempDir stringByAppendingPathComponent:@"LCFloatingMenu.json"];
    if(![data writeToFile:file options:NSDataWritingAtomic error:&error]) {
        [self presentAlertTitle:@"备份失败" message:error.localizedDescription?:@"写入临时文件失败。"];
        return;
    }
    self.isImportingConfig=NO;
    [[FMManager shared] stopEasterEggSnowEffect];
    NSURL *fileURL=[NSURL fileURLWithPath:file];
    UIDocumentPickerViewController *picker=nil;
    if(@available(iOS 14.0, *)) {
        picker=[[UIDocumentPickerViewController alloc] initForExportingURLs:@[fileURL] asCopy:YES];
    } else {
        picker=[[UIDocumentPickerViewController alloc] initWithURL:fileURL inMode:UIDocumentPickerModeExportToService];
    }
    picker.delegate=self;
    picker.modalPresentationStyle=UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)restoreConfigFromiCloud {
    if(self.presentedViewController) return;
    self.isImportingConfig=YES;
    [[FMManager shared] stopEasterEggSnowEffect];
    UIDocumentPickerViewController *picker=nil;
    if(@available(iOS 14.0, *)) {
        id jsonType=[NSClassFromString(@"UTType") performSelector:@selector(typeWithIdentifier:) withObject:@"public.json"];
        if(jsonType) {
            picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[jsonType] asCopy:YES];
        } else {
            picker=[[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json"] inMode:UIDocumentPickerModeImport];
        }
    } else {
        picker=[[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json"] inMode:UIDocumentPickerModeImport];
    }
    picker.delegate=self;
    picker.modalPresentationStyle=UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [[FMManager shared] updateEasterEggSnowEffect];
    if(!self.isImportingConfig) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [self presentAlertTitle:@"备份完成" message:@"配置已成功导出并保存到云端文件（覆盖为最新备份）。"];
        });
        return;
    }
    self.isImportingConfig=NO;
    NSURL *url=urls.firstObject;
    if(!url) return;
    BOOL security=[url startAccessingSecurityScopedResource];
    NSError *readError=nil;
    NSData *data=[NSData dataWithContentsOfURL:url options:0 error:&readError];
    if(security) [url stopAccessingSecurityScopedResource];

    if(!data || readError) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [self presentAlertTitle:@"恢复失败" message:readError.localizedDescription?:@"无法读取所选备份文件。"];
        });
        return;
    }

    NSError *jsonError=nil;
    id parsed=[NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if(![parsed isKindOfClass:NSDictionary.class] || jsonError) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [self presentAlertTitle:@"恢复失败" message:@"备份文件内容损坏或不是有效的 JSON 配置。"];
        });
        return;
    }

    NSDictionary *doc=(NSDictionary *)parsed;
    NSDictionary *prefs=[doc[@"preferences"] isKindOfClass:NSDictionary.class]?doc[@"preferences"]:doc;
    BOOL hasValidKey=NO;
    for(id k in prefs) {
        if([k isKindOfClass:NSString.class] &&
           ([(NSString *)k hasPrefix:@"LCFloatingMenu."] || [(NSString *)k hasPrefix:@"LCOrbit."])) {
            hasValidKey=YES;break;
        }
    }
    if(!hasValidKey) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [self presentAlertTitle:@"恢复失败" message:@"备份文件中未发现有效的 LCFloatingMenu 配置项。"];
        });
        return;
    }

    LCOrbitPreferences *storage=[LCOrbitStorage preferences];
    NSUInteger importedCount=0;
    for(id key in prefs) {
        if(![key isKindOfClass:NSString.class]) continue;
        id val=prefs[key];
        [storage setObject:val forKey:(NSString *)key];
        importedCount++;
    }
    [storage synchronize];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIUserInterfaceStyle skin=FMMenuOverride();
        FMManager *mgr=[FMManager shared];
        mgr.overlayView.overrideUserInterfaceStyle=skin;
        if(mgr.settingsWindow) mgr.settingsWindow.overrideUserInterfaceStyle=skin;
        [mgr refreshUI];
        [self rebuild];
        [self presentAlertTitle:@"配置恢复成功"
            message:[NSString stringWithFormat:@"已成功从云端备份恢复 %lu 项自定义设置，并已即时生效！",(unsigned long)importedCount]];
    });
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    if(url) [self documentPicker:controller didPickDocumentsAtURLs:@[url]];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    self.isImportingConfig=NO;
    [[FMManager shared] updateEasterEggSnowEffect];
}
- (void)presentUpdateResult:(NSString *)title message:(NSString *)message showRepository:(BOOL)showRepository {
    UIViewController *presenter=[self visibleSelfUpdatePresenter];
    if(!presenter || presenter.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    if(showRepository) [alert addAction:[UIAlertAction actionWithTitle:@"查看 GitHub"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self openRepository];
        }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)afterUpdatePrompt:(UIAlertController *)prompt perform:(dispatch_block_t)completion {
    if(prompt.presentingViewController) {
        id<UIViewControllerTransitionCoordinator> transition=prompt.transitionCoordinator;
        if(prompt.isBeingDismissed && transition) {
            [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                completion();
            }];
        } else [prompt dismissViewControllerAnimated:YES completion:completion];
    } else completion();
}
// This is reached ONLY from the signed-and-verified update success callback.
// Keep a short, cancellable window for reading the success message before
// using LC's normal process relaunch path. The new dylib loads on cold start.
- (void)offerRestartAfterVerifiedUpdate {
    UIViewController *presenter=[self visibleSelfUpdatePresenter];
    if(!FMHostUI() || !presenter || presenter.presentedViewController) {
        [self presentUpdateResult:@"更新已完成"
            message:@"插件已安装并签名。请退出并重新打开 LC 以加载新版本；运行中的 Guest 也需重启。"
            showRepository:NO];
        return;
    }
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"更新成功"
        message:@"插件已安装并自动签名，约 3 秒后将自动重启 LC。\n运行中的 Guest 需要重新打开才能加载新版插件。"
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf=self;
    __weak UIViewController *weakPresenter=presenter;
    __weak UIAlertController *weakAlert=alert;
    __block BOOL completed=NO;
    void (^restartNow)(void)=^{
        typeof(self) owner=weakSelf;
        if(!owner || !FMHostUI()) return;
        NSError *restartError=nil;
        if(![LCOrbitPluginUpdater restartHostAfterSignedUpdate:&restartError]) {
            [owner presentUpdateResult:@"请手动重启 LC"
                message:restartError.localizedDescription?:@"自动重启未能启动。插件已签名，请手动关闭并重新打开 LC。"
                showRepository:NO];
        }
    };
    [alert addAction:[UIAlertAction actionWithTitle:@"稍后重启"
        style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
            completed=YES;
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"立即重启"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if(completed) return;
            completed=YES;
            [weakSelf afterUpdatePrompt:weakAlert perform:restartNow];
        }]];
    [presenter presentViewController:alert animated:YES completion:^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            typeof(self) owner=weakSelf;
            if(completed || !owner || !FMHostUI() ||
               UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
               weakPresenter.presentedViewController!=weakAlert) return;
            completed=YES;
            [owner afterUpdatePrompt:weakAlert perform:restartNow];
        });
    }];
}
- (void)downloadUpdateRelease:(NSDictionary *)candidate prompt:(UIAlertController *)prompt {
    UIViewController *presenter=[self visibleSelfUpdatePresenter];
    if(self.checkingUpdate || !FMHostUI() || !presenter) return;
    NSDictionary *release=[LCOrbitUpdateRelease validatedRelease:candidate error:nil];
    if(!release || ![LCOrbitUpdateRelease isNewerRelease:release thanVersion:FM_MENU_VERSION]) return;
    self.checkingUpdate=YES;
    self.updateStatusLabel.text=@"正在连接 GitHub…";
    __weak typeof(self) weakSelf=self;
    __weak UIViewController *weakPresenter=presenter;
    [self afterUpdatePrompt:prompt perform:^{
        typeof(self) owner=weakSelf;
        UIViewController *hostPresenter=weakPresenter ?: [owner visibleSelfUpdatePresenter];
        if(!owner || !hostPresenter) { owner.checkingUpdate=NO; return; }
        UIAlertController *progressAlert=[UIAlertController alertControllerWithTitle:@"下载插件"
            message:@"正在连接 GitHub…" preferredStyle:UIAlertControllerStyleAlert];
        owner.updateDownloadAlert=progressAlert;
        [hostPresenter presentViewController:progressAlert animated:YES completion:nil];
        [LCOrbitGitHub downloadReleaseAsset:[NSURL URLWithString:release[@"downloadURL"]]
            progress:^(int64_t received,int64_t expected) {
                dispatch_async(dispatch_get_main_queue(),^{
                    typeof(self) current=weakSelf;
                    if(!current.checkingUpdate || current.updateDownloadAlert!=progressAlert) return;
                    NSString *size=[NSByteCountFormatter stringFromByteCount:received countStyle:NSByteCountFormatterCountStyleFile];
                    NSString *message=expected>0?[NSString stringWithFormat:@"正在下载 %.0f%%\n%@ / %@",
                        MIN(100.,100.*received/expected),size,
                        [NSByteCountFormatter stringFromByteCount:expected countStyle:NSByteCountFormatterCountStyleFile]]:
                        [NSString stringWithFormat:@"正在下载\n已下载 %@",size];
                    progressAlert.message=message;
                    current.updateStatusLabel.text=message;
                });
            } completion:^(NSData *binary,NSHTTPURLResponse *response,NSError *error) {
                dispatch_async(dispatch_get_main_queue(),^{
                    if(!error && weakSelf.updateDownloadAlert==progressAlert) {
                        progressAlert.message=@"下载完成，正在校验并自动签名…";
                        weakSelf.updateStatusLabel.text=progressAlert.message;
                    }
                });
                void (^finished)(BOOL,NSError *)=^(BOOL success,NSError *installError) {
                    dispatch_async(dispatch_get_main_queue(),^{
                        typeof(self) current=weakSelf;
                        if(!current) return;
                        current.checkingUpdate=NO;
                        current.updateStatusLabel.text=@"检查微珠最新发布版";
                        [current afterUpdatePrompt:progressAlert perform:^{
                            weakSelf.updateDownloadAlert=nil;
                            if(success) [weakSelf offerRestartAfterVerifiedUpdate];
                            else [weakSelf presentUpdateResult:@"更新未完成"
                                message:installError.localizedDescription?:error.localizedDescription?:@"下载或签名失败，请检查证书和插件目录。"
                                showRepository:YES];
                        }];
                    });
                };
                if(!error && response.statusCode==200 && binary.length>0 && FMHostUI())
                    [LCOrbitPluginUpdater installDownloadedPluginAndSign:binary expectedSHA256:release[@"sha256"] completion:finished];
                else finished(NO,error?:[NSError errorWithDomain:@"LCOrbit.PluginUpdate" code:19
                    userInfo:@{NSLocalizedDescriptionKey:@"下载无效或当前不在 LC 主界面，未替换插件。"}]);
            }];
    }];
}
- (void)offerUpdateRelease:(NSDictionary *)release automatic:(BOOL)automatic {
    UIViewController *presenter=automatic?([self isSettingsRootVisible]?self:nil):[self visibleSelfUpdatePresenter];
    if(!FMHostUI() || !presenter || presenter.presentedViewController || self.checkingUpdate) return;
    if(automatic && !BoolPref(@"autoCheckUpdate",YES)) return;
    NSString *version=release[@"version"];
    if(automatic) {
        if(!self.automaticallyOfferedVersions) self.automaticallyOfferedVersions=[NSMutableSet set];
        if([self.automaticallyOfferedVersions containsObject:version]) return;
        [self.automaticallyOfferedVersions addObject:version];
    }
    NSString *message=[NSString stringWithFormat:@"%@\n\n下载后将校验、替换并自动签名微珠插件；若签名失败则恢复旧插件。签名成功后会提示并在约 3 秒后自动重启 LC，可选择稍后重启。",release[@"notes"]];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"发现微珠新版本 v%@",version]
        message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf=self;
    __weak UIAlertController *weakAlert=alert;
    __block BOOL handled=NO;
    [alert addAction:[UIAlertAction actionWithTitle:@"跳过此版本" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        if(handled) return;handled=YES;
        typeof(self) owner=weakSelf;
        if(!owner || !FMHostUI()) return;
        SetPref(@"skippedUpdateVersion",version);
        NSError *saveError=[LCOrbitStorage lastError];
        if(saveError || ![[HostDefaults() objectForKey:Pref(@"skippedUpdateVersion")] isEqual:version])
            [owner afterUpdatePrompt:weakAlert perform:^{
                [weakSelf presentUpdateResult:@"跳过未保存" message:@"无法保存跳过设置，请检查 LCOrbit 配置目录后重试。下次进入设置仍可能提示此版本。" showRepository:NO];
            }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"下载更新" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if(handled) return;handled=YES;
        [weakSelf downloadUpdateRelease:release prompt:weakAlert];
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)tryAutomaticUpdatePrompt {
    if(!BoolPref(@"autoCheckUpdate",YES)) return;
    if(!FMHostUI() || ![self isSettingsRootVisible] || self.presentedViewController || self.checkingUpdate) return;
    NSDictionary *release=[LCOrbitUpdateRelease validatedRelease:
        [NSUserDefaults.standardUserDefaults objectForKey:FMUpdateCacheRelease] error:nil];
    if(release) {
        id skipped=[HostDefaults() objectForKey:Pref(@"skippedUpdateVersion")];
        if([LCOrbitUpdateRelease shouldOfferRelease:release installedVersion:FM_MENU_VERSION
            skippedVersion:[skipped isKindOfClass:NSString.class]?skipped:nil])
            [self offerUpdateRelease:release automatic:YES];
        return;
    }
    if(self.requestedAutomaticUpdate) return;
    self.requestedAutomaticUpdate=YES;
    self.checkingUpdate=YES;
    __weak typeof(self) weakSelf=self;
    FMFetchUpdateRelease(15,^(NSDictionary *fetched,NSError *error,NSUInteger sequence) {
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) owner=weakSelf;
            // Cache even if Settings was closed; only a currently visible
            // root may offer it. Keep the checking guard during notification.
            if(fetched && BoolPref(@"autoCheckUpdate",YES)) FMCacheUpdateRelease(fetched,sequence);
            owner.checkingUpdate=NO;
            [owner tryAutomaticUpdatePrompt];
        });
    });
}
- (void)checkForUpdates {
    if(self.checkingUpdate) return;
    self.checkingUpdate=YES;
    self.updateStatusLabel.text=@"正在检查最新发布版…";
    __weak typeof(self) weakSelf=self;
    FMFetchUpdateRelease(15,^(NSDictionary *release,NSError *error,NSUInteger sequence) {
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) owner=weakSelf;
            NSDictionary *accepted=release?FMCacheUpdateRelease(release,sequence):nil;
            owner.checkingUpdate=NO;
            owner.updateStatusLabel.text=@"检查微珠最新发布版";
            if(!owner || ![owner visibleSelfUpdatePresenter]) return;
            if(!accepted) {
                [owner presentUpdateResult:@"检查更新失败" message:error.localizedDescription?:@"无法获取 GitHub 最新发布信息。" showRepository:YES];
            } else if(![LCOrbitUpdateRelease isNewerRelease:accepted thanVersion:FM_MENU_VERSION]) {
                [owner presentUpdateResult:@"已是最新版本" message:[NSString stringWithFormat:@"当前 v%@，最新 v%@。",FM_MENU_VERSION,accepted[@"version"]] showRepository:NO];
            } else if(!FMHostUI()) {
                [owner presentUpdateResult:@"发现新版本" message:@"请返回 LC 主界面，在微珠设置中心安装更新。" showRepository:YES];
            } else [owner offerUpdateRelease:accepted automatic:NO];
        });
    });
}
- (void)openThemeSettings {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"theme"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openThemeColors {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"color"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)pickInterfaceForm {
    BOOL petMode=BoolPref(@"petInBead",NO);
    __weak typeof(self) weakSelf=self;
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:@"侧边栏"
                                 options:LCOrbitInterfaceFormOptions()
                           selectedIndex:petMode?1:0
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        SetPref(@"petInBead",@(index==1));
        [[FMManager shared] refreshUI];
        [weakSelf rebuild];
    }];
}
- (void)openDockFromRoot {
    [[FMManager shared] openDock];
}
- (void)openPetSettings {
    LCOrbitPetSettingsVC *pet=[[LCOrbitPetSettingsVC alloc] initWithTheme:FMCurrentSettingsTheme()];
    __weak typeof(self) weakSelf=self;
    pet.onPetSettingsChanged=^{
        // 跟侧边栏页一样：滑杆一改就重画悬浮的宠物（大小/透明度/靠边隐藏/探头），
        // 不然设置页开着的时候背后的宠物一直是旧尺寸。合并成一次派发，不跟着控件事件刷。
        FMManager *manager=[FMManager shared];
        if(!manager || manager.settingsDockRedrawScheduled) return;
        manager.settingsDockRedrawScheduled=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.12*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            manager.settingsDockRedrawScheduled=NO;
            [manager drawOrb];
            [manager applyOrbUpdateIndicator];
            [manager refreshOrbPreview];
            [LCOrbitPetRuntime.sharedRuntime notifyParametersChanged];
            [weakSelf rebuild];
        });
    };
    [self.navigationController pushViewController:pet animated:YES];
}
- (void)openMultitaskSettings {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"multitask"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openScreenSettings {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"screen"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openAppSwitchSettings {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"appswitch"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openApps {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"apps"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openGitHub {
    if(!FMHostUI()) return;
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"github"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openDiagnostics {
    FMSettingsSectionController *detail=[[FMSettingsSectionController alloc] initWithSection:@"diagnostics"];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)openBackupCenter {
    LCOrbitBackupCenterVC *backup=[[LCOrbitBackupCenterVC alloc] initWithTheme:FMCurrentSettingsTheme()];
    [self.navigationController pushViewController:backup animated:YES];
}
- (void)openUpdateSettings {
    LCOrbitUpdateSettingsVC *upd=[[LCOrbitUpdateSettingsVC alloc] initWithTheme:FMCurrentSettingsTheme()];
    __weak typeof(self) weakSelf=self;
    upd.onAutoCheckChanged=^(BOOL enabled) {
        FMManager *mgr=[FMManager shared];
        [mgr syncAutomaticUpdateTimer];
        if(enabled) [mgr checkOrbUpdateIfNeeded];
        else {
            mgr.orbUpdateAvailable=NO;
            [mgr applyOrbUpdateIndicator];
        }
        [mgr refreshOrbPreview];
        [weakSelf rebuild];
    };
    upd.onCheckSelfUpdate=^(UIViewController *presenter) {
        (void)presenter;
        [weakSelf checkForUpdates];
    };
    [self.navigationController pushViewController:upd animated:YES];
}
- (void)confirmTakeOverLCUC {
    if(self.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"接管 LCUpdateChecker？"
        message:@"将由微珠接管宠物、备份与更新检测模块，原重复画面不再同时自启。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"接管" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        SetPref(@"lcucTakenOver",@YES);
        if(FMHostUI()) LCOrbitStartUpdateHost();
        [weakSelf rebuild];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)openSharedTweaks {
    if(!FMHostUI()) return;
    LCOrbitSharedTweaksViewController *manager=
        [[LCOrbitSharedTweaksViewController alloc]
            initWithBackground:FMThemeColor(FMColorBackground)
            surface:FMThemeColor(FMColorSurface)
            text:FMThemeColor(FMColorText)
            secondary:FMThemeColor(FMColorSecondary)
            accent:FMAccent()];
    [self.navigationController pushViewController:manager animated:YES];
}
- (void)rebuild {
    if(!self.isViewLoaded || !self.contentScroll) return;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    UIScrollView *scroll=self.contentScroll;
    CGFloat oldOffset=scroll.contentOffset.y;
    for(UIView *view in [scroll.subviews copy])
        if([view isKindOfClass:UIStackView.class]) [view removeFromSuperview];
    UIStackView *stack=[UIStackView new];
    stack.axis=UILayoutConstraintAxisVertical;
    stack.alignment=UIStackViewAlignmentFill;
    stack.spacing=20;
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-36],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    FMManager *manager=[FMManager shared];
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();

    if(LCOrbitShouldPauseForLCUCCoexistence(LCOrbitIsLCUCManagerLoaded(), BoolPref(@"lcucTakenOver",NO))) {
        UIControl *coexistRow=[LCOrbitSettingsViews rowWithTitle:@"检测到 LCUpdateChecker，已暂停重复功能"
                                                           value:@"接管"
                                                          symbol:@"exclamationmark.triangle.fill"
                                                      badgeColor:[UIColor colorWithRed:1 green:149/255.0 blue:0 alpha:1]
                                                     destructive:NO showChevron:YES theme:theme
                                                          target:self action:@selector(confirmTakeOverLCUC)];
        UIView *coexistCard=FMCreateGroupedCard(@[coexistRow],58);
        if(coexistCard) [stack addArrangedSubview:coexistCard];
    }

    // 1. 界面设置
    NSInteger appearanceMode=[HostDefaults() integerForKey:Pref(@"appearanceMode")];
    BOOL petMode=BoolPref(@"petInBead",NO);
    UIControl *themeRow=[self navigationRow:@"主题设置"
                                   subtitle:LCOrbitAppearanceModeLabel(appearanceMode)
                                     symbol:@"sun.max.fill"
                                 badgeColor:[UIColor colorWithRed:142/255.0 green:142/255.0 blue:147/255.0 alpha:1]
                                     action:@selector(openThemeSettings)];
    UIControl *formRow=[self navigationRow:@"侧边栏"
                                  subtitle:LCOrbitInterfaceFormLabel(petMode)
                                    symbol:@"sidebar.left"
                                badgeColor:[UIColor colorWithRed:94/255.0 green:92/255.0 blue:230/255.0 alpha:1]
                                    action:@selector(pickInterfaceForm)];
    UIControl *formTargetRow=nil;
    if(!petMode) {
        formTargetRow=[self navigationRow:@"微珠形态"
                                 subtitle:nil
                                   symbol:@"capsule.portrait.fill"
                               badgeColor:[UIColor colorWithRed:94/255.0 green:92/255.0 blue:230/255.0 alpha:1]
                                   action:@selector(openDockFromRoot)];
    } else {
        NSString *petName=StringPref(@"petSelectedName",@"");
        formTargetRow=[self navigationRow:@"宠物"
                                 subtitle:(petName.length?petName:nil)
                                   symbol:@"pawprint.fill"
                               badgeColor:[UIColor colorWithRed:1 green:149/255.0 blue:0 alpha:1]
                                   action:@selector(openPetSettings)];
    }
    // 主题色收进「主题设置」子页，根页不再单独一行
    UIView *interfaceCard=FMCreateGroupedCard(@[themeRow,formRow,formTargetRow],58);
    if(interfaceCard) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"界面设置" card:interfaceCard theme:theme]];

    // 2. 通用设置
    UIControl *multitaskRow=[self navigationRow:@"多任务"
                                       subtitle:([LCOrbitMultitask isEnabled]?@"开":@"关")
                                         symbol:@"square.on.square"
                                     badgeColor:[UIColor colorWithRed:0 green:122/255.0 blue:1 alpha:1]
                                         action:@selector(openMultitaskSettings)];
    UIControl *screenRow=[self navigationRow:@"屏幕"
                                    subtitle:nil
                                      symbol:@"iphone"
                                  badgeColor:[UIColor colorWithRed:1 green:149/255.0 blue:0 alpha:1]
                                      action:@selector(openScreenSettings)];
    UIControl *appSwitchRow=[self navigationRow:@"应用切换"
                                       subtitle:nil
                                         symbol:@"square.grid.2x2.fill"
                                     badgeColor:[UIColor colorWithRed:0 green:199/255.0 blue:190/255.0 alpha:1]
                                         action:@selector(openAppSwitchSettings)];
    UIView *generalCard=FMCreateGroupedCard(@[multitaskRow,screenRow,appSwitchRow],58);
    if(generalCard) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"通用设置" card:generalCard theme:theme]];

    // 3. 管理与支持
    UIControl *apps=[self navigationRow:@"应用管理" subtitle:nil
                                 symbol:@"square.stack.3d.up.fill"
                             badgeColor:[UIColor colorWithRed:0 green:122/255.0 blue:1 alpha:1]
                                 action:@selector(openApps)];
    // 应用兼容性并入「应用管理」子页，根页不再单独一行
    UIControl *shared=nil;
    if(FMHostUI()) {
        shared=[self navigationRow:@"插件管理" subtitle:nil
                            symbol:@"puzzlepiece.extension.fill"
                        badgeColor:[UIColor colorWithRed:88/255.0 green:86/255.0 blue:214/255.0 alpha:1]
                            action:@selector(openSharedTweaks)];
    }
    UIControl *logs=[self navigationRow:@"诊断日志" subtitle:nil
                                 symbol:@"waveform.path.ecg.rectangle.fill"
                             badgeColor:[UIColor colorWithRed:175/255.0 green:82/255.0 blue:222/255.0 alpha:1]
                                 action:@selector(openDiagnostics)];
    UIControl *backup=[self navigationRow:@"备份管理" subtitle:nil
                                   symbol:@"icloud.and.arrow.up.fill"
                               badgeColor:[UIColor colorWithRed:90/255.0 green:200/255.0 blue:250/255.0 alpha:1]
                                   action:@selector(openBackupCenter)];
    NSMutableArray<UIView *> *mgmtRows=[NSMutableArray array];
    if(apps) [mgmtRows addObject:apps];
    if(shared) [mgmtRows addObject:shared];
    if(logs) [mgmtRows addObject:logs];
    if(backup) [mgmtRows addObject:backup];
    UIView *mgmtCard=FMCreateGroupedCard(mgmtRows,58);
    if(mgmtCard) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"管理与支持" card:mgmtCard theme:theme]];

    // 4. 配置与更新
    NSString *version=[NSString stringWithFormat:@"v%@",FM_MENU_VERSION];
    UIControl *versionRow=[self navigationRow:@"当前版本" subtitle:version
                                       symbol:@"info.circle.fill"
                                   badgeColor:[UIColor colorWithRed:142/255.0 green:142/255.0 blue:147/255.0 alpha:1]
                                       action:NULL];
    versionRow.userInteractionEnabled=YES;
    [versionRow addTarget:self action:@selector(versionRowTapped:) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *press=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleEasterEggPress:)];
    press.minimumPressDuration=0.55;
    [versionRow addGestureRecognizer:press];

    // 检测插件更新：黑色循环箭头样式，放在当前版本下面，不带右侧值
    UIControl *updateRow=[self navigationRow:@"检测插件更新"
                                    subtitle:nil
                                      symbol:@"arrow.triangle.2.circlepath"
                                  badgeColor:[UIColor colorWithRed:52/255.0 green:199/255.0 blue:89/255.0 alpha:1]
                                      action:@selector(checkForUpdates)];
    UIControl *access=nil;
    if(FMHostUI()) {
        BOOL hasToken=[LCOrbitGitHub hasTokenWithError:nil];
        access=[self navigationRow:@"GitHub 访问"
                          subtitle:(hasToken?@"已配置":@"未配置")
                            symbol:@"key.fill"
                        badgeColor:[UIColor colorWithRed:88/255.0 green:86/255.0 blue:214/255.0 alpha:1]
                            action:@selector(openGitHub)];
    }
    UIControl *repository=[self navigationRow:@"GitHub 仓库"
                                     subtitle:nil
                                       symbol:@"link.circle.fill"
                                   badgeColor:[UIColor colorWithRed:0 green:122/255.0 blue:1 alpha:1]
                                       action:@selector(openRepository)];
    NSMutableArray<UIView *> *configRows=[NSMutableArray array];
    if(versionRow) [configRows addObject:versionRow];
    if(updateRow) [configRows addObject:updateRow];
    if(access) [configRows addObject:access];
    if(repository) [configRows addObject:repository];
    UIView *configCard=FMCreateGroupedCard(configRows,58);
    if(configCard) [stack addArrangedSubview:[LCOrbitSettingsViews groupWithTitle:@"配置与更新" card:configCard theme:theme]];

    // 底部：恢复默认设置
    [manager appendResetStyleRow:stack];

    dispatch_async(dispatch_get_main_queue(), ^{
        if(self.contentScroll!=scroll || !scroll.window) return;
        [scroll layoutIfNeeded];
        CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height);
        [scroll setContentOffset:CGPointMake(0,MIN(oldOffset,maxY)) animated:NO];
    });
}
@end

@implementation FMSettingsSectionController
- (instancetype)initWithSection:(NSString *)key {
    if((self=[super initWithNibName:nil bundle:nil])) _sectionKey=[key copy];
    return self;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 从子页返回时刷新副标题（如「音频保活」的已开启/未开启）。
    [self rebuild];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    if(@available(iOS 11.0, *)) {
        self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    }
    NSDictionary *titles=@{@"theme":@"主题设置",@"color":@"主题色",
                           @"multitask":@"多任务",@"screen":@"屏幕",@"appswitch":@"应用切换",
                           @"appearance":@"主题设置",@"behavior":@"多任务",
                           @"apps":@"应用管理",@"compatibility":@"应用兼容性",@"diagnostics":@"诊断日志",@"github":@"GitHub 访问"};
    self.title=titles[self.sectionKey]?:@"设置";
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    UIScrollView *scroll=[UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.backgroundColor=UIColor.clearColor;
    scroll.alwaysBounceVertical=YES;
    scroll.showsVerticalScrollIndicator=YES;
    [self.view addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.contentScroll=scroll;
    if([self.sectionKey isEqualToString:@"apps"] && LCOrbitModulesEnabled()) {
        // 右上角图标进「更新设置」页（无标题）
        UIImageSymbolConfiguration *cfg=[UIImageSymbolConfiguration
            configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold];
        UIImage *icon=[UIImage systemImageNamed:@"arrow.triangle.2.circlepath" withConfiguration:cfg];
        UIBarButtonItem *btn=[[UIBarButtonItem alloc] initWithImage:icon
                                                              style:UIBarButtonItemStylePlain
                                                             target:self
                                                             action:@selector(openUpdateSettingsFromApps)];
        btn.accessibilityLabel=@"更新设置";
        self.navigationItem.rightBarButtonItem=btn;
    }
    [self rebuild];
}
- (void)openUpdateSettingsFromApps {
    LCOrbitUpdateSettingsVC *upd=[[LCOrbitUpdateSettingsVC alloc] initWithTheme:FMCurrentSettingsTheme()];
    upd.onAutoCheckChanged=^(BOOL enabled) {
        FMManager *mgr=[FMManager shared];
        [mgr syncAutomaticUpdateTimer];
        if(enabled) [mgr checkOrbUpdateIfNeeded];
        else {
            mgr.orbUpdateAvailable=NO;
            [mgr applyOrbUpdateIndicator];
        }
        [mgr refreshOrbPreview];
    };
    [self.navigationController pushViewController:upd animated:YES];
}
- (BOOL)isGitHubPageVisible {
    return FMHostUI() && [self.sectionKey isEqualToString:@"github"] && self.isViewLoaded &&
        self.view.window && self.navigationController.topViewController==self &&
        !self.isBeingDismissed && !self.navigationController.isBeingDismissed;
}
- (void)invalidateGitHubVerification {
    self.githubGeneration++;
    self.checkingGitHub=NO;
    self.githubResult=nil;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if([self.sectionKey isEqualToString:@"github"] &&
       (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed ||
        self.navigationController.topViewController!=self)) [self invalidateGitHubVerification];
}
- (void)showGitHubMessage:(NSString *)message {
    if(![self isGitHubPageVisible] || self.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"GitHub 访问"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)populateGitHub:(UIStackView *)stack {
    if(!FMHostUI()) return;
    FMManager *manager=[FMManager shared];
    LCOrbitSettingsTheme *theme=FMCurrentSettingsTheme();
    NSError *accountError=nil,*tokenError=nil;
    NSString *account=[LCOrbitGitHub accountWithError:&accountError];
    BOOL hasToken=[LCOrbitGitHub hasTokenWithError:&tokenError];

    UIControl *accountRow=[LCOrbitSettingsViews rowWithTitle:@"账号"
                                                       value:(account.length?account:@"未配置")
                                                      symbol:nil badgeColor:nil
                                                 destructive:NO showChevron:NO theme:theme
                                                      target:nil action:NULL];
    UIControl *tokenRow=[LCOrbitSettingsViews rowWithTitle:@"Token"
                                                     value:(hasToken?@"已保存":@"未配置")
                                                    symbol:nil badgeColor:nil
                                               destructive:NO showChevron:NO theme:theme
                                                    target:nil action:NULL];
    UIView *statusCard=FMCreateGroupedCard(@[accountRow,tokenRow],16);
    if(statusCard) [stack addArrangedSubview:statusCard];

    UIControl *editRow=[LCOrbitSettingsViews rowWithTitle:@"编辑账号与 Token"
                                                    value:nil symbol:nil badgeColor:nil
                                              destructive:NO showChevron:YES theme:theme
                                                   target:self action:@selector(editGitHubCredentials)];
    UIControl *verifyRow=[LCOrbitSettingsViews rowWithTitle:(self.checkingGitHub?@"正在验证连接…":@"验证连接")
                                                      value:nil symbol:nil badgeColor:nil
                                                destructive:NO showChevron:YES theme:theme
                                                     target:self action:@selector(verifyGitHubConnection)];
    verifyRow.enabled=!self.checkingGitHub;
    UIControl *clearRow=[LCOrbitSettingsViews rowWithTitle:@"清除凭据"
                                                     value:nil symbol:nil badgeColor:nil
                                               destructive:YES showChevron:YES theme:theme
                                                    target:self action:@selector(clearGitHubCredentials)];
    UIView *actionCard=FMCreateGroupedCard(@[editRow,verifyRow,clearRow],16);
    if(actionCard) [stack addArrangedSubview:actionCard];

    NSString *statusLine=nil;
    if(accountError || tokenError) statusLine=@"无法读取钥匙串配置，请重新配置或清除后重试。";
    else if(self.githubResult.length) statusLine=self.githubResult;
    if(statusLine.length) {
        UILabel *result=[manager label:statusLine size:13 weight:UIFontWeightRegular];
        result.textColor=FMThemeColor(FMColorSecondary);
        [stack addArrangedSubview:result];
    }
}
- (void)editGitHubCredentials {
    if(![self isGitHubPageVisible] || self.presentedViewController) return;
    NSError *error=nil;
    NSString *account=[LCOrbitGitHub accountWithError:&error];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"GitHub 访问配置"
        message:@"账号可以留空。Token 留空会保留已保存的 Token。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder=@"GitHub 账号（可选）";field.text=account?:@"";
        field.autocapitalizationType=UITextAutocapitalizationTypeNone;
        field.autocorrectionType=UITextAutocorrectionTypeNo;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder=@"Token（留空保留原值）";field.secureTextEntry=YES;
        field.autocapitalizationType=UITextAutocapitalizationTypeNone;
        field.autocorrectionType=UITextAutocorrectionTypeNo;
        field.spellCheckingType=UITextSpellCheckingTypeNo;
        field.textContentType=UITextContentTypePassword;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    __weak UIAlertController *weakAlert=alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        typeof(self) owner=weakSelf;UIAlertController *editor=weakAlert;
        if(![owner isGitHubPageVisible] || !editor) return;
        NSError *saveError=nil;
        BOOL saved=[LCOrbitGitHub saveAccount:editor.textFields[0].text?:@""
            token:editor.textFields[1].text?:@"" error:&saveError];
        editor.textFields[1].text=@"";
        if(saved) { [owner invalidateGitHubVerification];[owner rebuild]; }
        else {
            owner.githubResult=saveError.localizedDescription?:@"保存失败，原配置仍保留。请检查钥匙串权限后重试。";
            [owner rebuild];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)clearGitHubCredentials {
    if(![self isGitHubPageVisible] || self.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"清除 GitHub 凭据？"
        message:@"将删除已保存的账号与 Token，之后检查更新会使用匿名访问。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        typeof(self) owner=weakSelf;
        if(![owner isGitHubPageVisible]) return;
        NSError *error=nil;
        if([LCOrbitGitHub clearCredentialsWithError:&error]) {
            [owner invalidateGitHubVerification];[owner rebuild];
        } else {
            owner.githubResult=error.localizedDescription?:@"清除失败，原配置仍保留。请检查钥匙串权限后重试。";
            [owner rebuild];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)verifyGitHubConnection {
    if(![self isGitHubPageVisible] || self.checkingGitHub || self.presentedViewController) return;
    NSError *error=nil;
    NSString *account=[LCOrbitGitHub accountWithError:&error];
    if(error) { [self showGitHubMessage:error.localizedDescription];return; }
    BOOL hasToken=[LCOrbitGitHub hasTokenWithError:&error];
    if(error || !hasToken) {
        [self showGitHubMessage:error.localizedDescription?:@"请先配置 Token，再验证连接。"];
        return;
    }
    NSMutableURLRequest *request=[LCOrbitGitHub requestForURL:[NSURL URLWithString:@"https://api.github.com/user"]
        timeout:15 error:&error];
    if(!request) { [self showGitHubMessage:error.localizedDescription?:@"无法读取 GitHub 配置，请重新设置后重试。"];return; }
    self.checkingGitHub=YES;self.githubResult=nil;
    NSUInteger generation=++self.githubGeneration;
    [self rebuild];
    __weak typeof(self) weakSelf=self;
    [LCOrbitGitHub performRequest:request completion:^(NSData *data,NSHTTPURLResponse *response,NSError *failure) {
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) owner=weakSelf;
            if(!owner || owner.githubGeneration!=generation) return;
            owner.checkingGitHub=NO;
            if(![owner isGitHubPageVisible]) return;
            NSString *message=nil;
            if(failure) message=@"连接 GitHub 失败，请检查网络后重试。";
            else if(response.statusCode!=200) message=[LCOrbitGitHub messageForStatusCode:response.statusCode];
            else {
                id json=data.length?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
                id login=[json isKindOfClass:NSDictionary.class]?json[@"login"]:nil;
                if(![login isKindOfClass:NSString.class] || ![login length] || [login length]>100)
                    message=@"GitHub 返回的账号信息不完整，请稍后重试。";
                else if(account.length && [account caseInsensitiveCompare:login]!=NSOrderedSame)
                    message=@"Token 对应的账号与已配置账号不一致，请检查账号或 Token。";
                else message=[NSString stringWithFormat:@"连接成功，当前账号：%@",login];
            }
            owner.githubResult=message;[owner rebuild];
            // Editing or clearing while verification finishes must not
            // interrupt that alert; the current result remains on the page.
            if(!owner.presentedViewController) [owner showGitHubMessage:message];
        });
    }];
}
- (void)rebuild {
    if(!self.isViewLoaded || !self.contentScroll) return;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    UIScrollView *scroll=self.contentScroll;
    CGFloat offset=scroll.contentOffset.y;
    for(UIView *child in [scroll.subviews copy])
        if([child isKindOfClass:UIStackView.class]) [child removeFromSuperview];
    UIStackView *stack=[UIStackView new];
    stack.axis=UILayoutConstraintAxisVertical;
    stack.alignment=UIStackViewAlignmentFill;
    stack.spacing=20;
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-36],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    if([self.sectionKey isEqualToString:@"github"]) [self populateGitHub:stack];
    else [[FMManager shared] populateSettingsCategory:self.sectionKey stack:stack];
    dispatch_async(dispatch_get_main_queue(), ^{
        if(self.contentScroll!=scroll || !scroll.window) return;
        [scroll layoutIfNeeded];
        CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height);
        [scroll setContentOffset:CGPointMake(0,MIN(offset,maxY)) animated:NO];
    });
}
@end

// ---------------------------------------------------------------------------
// The sidebar settings page, after the wloc dock's: a preview card stays pinned
// on top and the options below it come in groups, one open at a time.

typedef NS_ENUM(NSInteger, FMDockGroup) {
    FMDockGroupPosition,FMDockGroupHandle,FMDockGroupOpacity,FMDockGroupTray,FMDockGroupCount
};
// When a row shows inside its open group.
typedef NS_ENUM(NSInteger, FMDockWhen) {
    FMDockWhenAlways,FMDockWhenCapsule,FMDockWhenDroplet,FMDockWhenFade,FMDockWhenCompact,FMDockWhenList,FMDockWhenAdaptive
};

@interface FMDockSlider : UISlider
@property(nonatomic,copy) NSDictionary *option;
@property(nonatomic,weak) UILabel *valueLabel;
@end
@implementation FMDockSlider
@end
@interface FMDockSwitch : UISwitch
@property(nonatomic,copy) NSString *key;
@end
@implementation FMDockSwitch
@end
@interface FMDockSegments : UISegmentedControl
@property(nonatomic,copy) NSString *key;
@end
@implementation FMDockSegments
@end

// The settings this page adds to the two option tables, in the same form.
static NSArray<NSDictionary *> *FMDockExtraOptions(void) {
    return @[
        @{@"key":@"orbScale",@"title":@"微珠缩放",@"min":@.7,@"max":@1.9,@"default":@1,@"unit":@"%",@"step":@.05},
        @{@"key":@"idleAlpha",@"title":@"平时的透明度",@"min":@.25,@"max":@1,@"default":@.72,@"unit":@"%",@"step":@.05},
        @{@"key":@"panelScale",@"title":@"弹出菜单缩放",@"min":@.5,@"max":@1.2,@"default":@1,@"unit":@"%",@"step":@.05},
        @{@"key":@"glassTint",@"title":@"玻璃主题着色增强",@"min":@0,@"max":@.15,@"default":@0,@"unit":@"%",@"step":@.01}
    ];
}
// One setting by key, optionally under another title.
static NSDictionary *FMDockOption(NSString *key,NSString *title) {
    NSArray<NSArray<NSDictionary *> *> *tables=@[FMOrbStyleOptions(),FMMenuStyleOptions(),FMDockExtraOptions()];
    for(NSArray<NSDictionary *> *table in tables) for(NSDictionary *option in table) if([option[@"key"] isEqualToString:key]) {
        if(!title) return option;
        NSMutableDictionary *renamed=[option mutableCopy];
        renamed[@"title"]=title;
        return renamed;
    }
    return nil;
}
static CGFloat FMDockStoredValue(NSDictionary *option) {
    // The bead size may still come from the old width setting; show what is in use.
    if([option[@"key"] isEqualToString:@"orbScale"]) return FMOrbScale();
    CGFloat fallback=[option[@"default"] doubleValue],value=FloatPref(option[@"key"],fallback);
    return Clamp(isfinite(value)?value:fallback,[option[@"min"] doubleValue],[option[@"max"] doubleValue]);
}
// "22 pt", "83%", "5 秒" (two decimals when the step is finer than a second).
static NSString *FMDockValueText(NSDictionary *option,CGFloat value) {
    NSString *unit=option[@"unit"];
    if([unit isEqualToString:@"%"]) return [NSString stringWithFormat:@"%ld%%",lround(value*100)];
    if([unit isEqualToString:@"秒"])
        return [option[@"step"] doubleValue]<1?[NSString stringWithFormat:@"%.2f 秒",value]:[NSString stringWithFormat:@"%ld 秒",lround(value)];
    return [NSString stringWithFormat:@"%ld pt",lround(value)];
}
static UILabel *FMDockLabelWithWeight(NSString *text,CGFloat size,UIFontWeight weight,UIColor *color) {
    UILabel *label=[UILabel new];
    label.text=text;
    label.font=[UIFont systemFontOfSize:size weight:weight];
    label.textColor=color;
    label.numberOfLines=0;
    return label;
}
static UILabel *FMDockLabel(NSString *text,CGFloat size,UIColor *color) {
    return FMDockLabelWithWeight(text,size,UIFontWeightRegular,color);
}
static CGFloat FMDockCardRadius(void) {
    return 12;
}
// One row of a group: the content inset like a list row, a hairline above it and at
// least minHeight tall. A row is only ever in the stack while it is on show (closing a
// group takes it out), so its own height can be stated outright.
static UIView *FMDockRow(UIView *content,CGFloat padding,BOOL separator,CGFloat minHeight) {
    UIView *row=[UIView new];
    content.translatesAutoresizingMaskIntoConstraints=NO;
    [row addSubview:content];
    // The content decides the height; the minimum wins for a short one.
    NSLayoutConstraint *natural=[row.heightAnchor constraintEqualToAnchor:content.heightAnchor constant:2*padding];
    natural.priority=250;
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
        [content.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-20],
        [content.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [content.topAnchor constraintGreaterThanOrEqualToAnchor:row.topAnchor constant:padding],
        [content.bottomAnchor constraintLessThanOrEqualToAnchor:row.bottomAnchor constant:-padding],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:minHeight],
        natural
    ]];
    if(separator) {
        UIView *line=[UIView new];
        line.translatesAutoresizingMaskIntoConstraints=NO;
        line.backgroundColor=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.38];
        line.userInteractionEnabled=NO;
        [row addSubview:line];
        [NSLayoutConstraint activateConstraints:@[
            [line.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
            [line.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-20],
            [line.topAnchor constraintEqualToAnchor:row.topAnchor],
            [line.heightAnchor constraintEqualToConstant:1/UIScreen.mainScreen.scale]
        ]];
    }
    return row;
}
// A group's rounded container: the same glass the drawer is made of, so the page has the
// material rather than a painted copy of it. The rows sit above the glass instead of inside
// its content view, because their height is what gives the card its own, and a view the
// effect positions by itself cannot carry that.
static UIView *FMDockCard(UIStackView *rows) {
    UIView *card=[UIView new];
    card.translatesAutoresizingMaskIntoConstraints=NO;
    card.backgroundColor=FMThemeColor(FMColorSurface);
    card.layer.cornerRadius=FMDockCardRadius();
    card.layer.cornerCurve=kCACornerCurveContinuous;
    card.clipsToBounds=YES;
    card.layer.masksToBounds=YES;
    rows.translatesAutoresizingMaskIntoConstraints=NO;
    [card addSubview:rows];
    [NSLayoutConstraint activateConstraints:@[
        [rows.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [rows.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [rows.topAnchor constraintEqualToAnchor:card.topAnchor],
        [rows.bottomAnchor constraintEqualToAnchor:card.bottomAnchor]
    ]];
    return card;
}

// The card pinned at the top of the page: the drawer and its bead as the settings
// would draw them, on the dock's own pastel gradient. It is built like the real
// thing (glass shell clipped to the same morph outline, same contents), moves with
// the same springs and pops its contents in the way the setting says. Tapping it
// opens and closes it.
@interface FMDockPreviewView : UIView
@property(nonatomic,weak) NSLayoutConstraint *heightConstraint;
@property(nonatomic,assign) CGFloat maxHeight;
@property(nonatomic,copy) void (^onToggle)(BOOL open);
@property(nonatomic,readonly) BOOL isOpen;
- (void)reload;
- (void)setOpen:(BOOL)open animated:(BOOL)animated;
- (void)replay;
@end
@implementation FMDockPreviewView {
    UIView *_scene,*_drawer,*_glass,*_content,*_bead,*_edge;
    NSArray<NSDictionary *> *_popItems;
    NSArray<UIView *> *_popDividers;
    FMNotchParams _beadParams,_dropletParams,_drawerParams;
    NSArray<NSDictionary *> *_favorites;
    BOOL _dirty,_placed,_left,_compact,_open,_revealed,_started,_faded,_rebuildScheduled,_slideActive;
    NSUInteger _slideGeneration;
    CGFloat _pw,_ph,_actual,_fit,_closedHeight,_openHeight,_beadW,_beadH,_shadow,_builtWidth,_listTop,_headroom;
    CGFloat _idleAlpha,_fadedAlpha;
    CGFloat _progress,_velocity,_omega,_zeta,_outlineProgress;
    CFTimeInterval _tick,_elapsed,_builtAt;
    CADisplayLink *_link;
    NSTimer *_fadeTimer;
}
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if(!(self=[super initWithFrame:frame])) return nil;
    CAGradientLayer *gradient=(CAGradientLayer *)self.layer;
    [self applyScene];
    gradient.startPoint=CGPointMake(0,0);
    gradient.endPoint=CGPointMake(1,1);
    gradient.cornerRadius=22;
    gradient.cornerCurve=kCACornerCurveContinuous;
    self.clipsToBounds=YES;
    self.isAccessibilityElement=YES;
    self.accessibilityLabel=@"侧边栏预览";
    self.accessibilityHint=@"轻点展开或收起";
    self.accessibilityTraits=UIAccessibilityTraitButton;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
    return self;
}
// The card stands in for the screen behind the dock, so following the chosen appearance
// shows the glass over something like what it will really sit on. The dock's own settings
// page keeps its light wash whatever the mode, which is why this is a setting.
- (void)applyScene {
    BOOL night=BoolPref(@"previewFollowsMode",YES) && FMMenuDark();
    ((CAGradientLayer *)self.layer).colors=night?
        @[(id)RGBA(.17,.20,.25,1).CGColor,(id)RGBA(.06,.08,.12,1).CGColor]:
        @[(id)RGBA(.74,.86,.78,1).CGColor,(id)RGBA(.62,.78,.92,1).CGColor];
}
- (BOOL)isOpen { return _open; }
- (void)setMaxHeight:(CGFloat)maxHeight {
    _maxHeight=maxHeight;
    [self reload];
}
- (void)dealloc {
    [_link invalidate];
    [_fadeTimer invalidate];
}
- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if(newWindow) return;
    [self stopLink];
    [_fadeTimer invalidate];
    _fadeTimer=nil;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if(!self.window) return;
    // A spring stopped by leaving the window must not leave the card half open.
    if(!_link && fabs(_progress-(_open?1:0))>.001 && _glass) {
        _velocity=0;
        [self applyProgress:_open?1:0];
    }
    [self scheduleFade];
}
// The drawer's size from the current settings, exactly as the real drawer lays out
// three apps, and how tall the card is closed and open.
- (void)measure {
    FMBeginPreferenceSnapshot();
    FMManager *manager=[FMManager shared];
    _left=BoolPref(@"onLeft",manager.left);
    _compact=BoolPref(@"compactMode",NO);
    _actual=Clamp(FloatPref(@"panelScale",1.0),.50,1.20);
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(_compact?22./28:1);
    CGFloat headroom=[manager menuHeadroom:_compact];
    CGFloat rowHeight=_compact?63:MAX(56,48/MAX(.50,_actual));
    CGFloat footer=_compact?76:44;
    _pw=_compact?76:240;
    NSArray<NSDictionary *> *pinned=[manager pinnedApps];
    if(!pinned.count) {
        NSArray<NSDictionary *> *allApps=[manager orderedAppsForMenu];
        if(allApps.count) pinned=[allApps subarrayWithRange:NSMakeRange(0,MIN(allApps.count,4))];
    }
    _favorites=_compact?@[]:pinned;
    _headroom=headroom;
    _listTop=headroom+(_compact?0:[manager menuHeaderDepth]);
    _ph=_listTop+(footer+6+shoulder)+(_compact?3*65+18:3*(rowHeight+4));
    _closedHeight=MAX([manager orbHeight]+100,190);
    // A short window cannot spare that much: the card gives way before the options do.
    if(_maxHeight>0) _closedHeight=MIN(_closedHeight,MAX(_maxHeight,[manager orbHeight]+24));
    CGFloat opened=MIN(_ph*_actual+24,420);
    if(_maxHeight>0) opened=MIN(opened,MAX(_maxHeight,_closedHeight));
    _openHeight=opened;
    // Read once here: every frame of a spring needs them.
    _idleAlpha=Clamp(FloatPref(@"idleAlpha",.72),.25,1);
    _fadedAlpha=FMOrbStyleValue(@"fadedOpacity");
    FMEndPreferenceSnapshot();
}
- (void)syncHeight {
    CGFloat height=_closedHeight+(_openHeight-_closedHeight)*Clamp(_progress,-.03,1.1);
    NSLayoutConstraint *constraint=self.heightConstraint;
    if(constraint && fabs(constraint.constant-height)>.01) constraint.constant=height;
}
// Settings changed: measure again now (the card's height follows) and redraw at the
// next layout, however many changes arrive before it.
- (void)reload {
    if(_slideActive) {
        _slideActive=NO;_slideGeneration++;
        [_drawer.layer removeAllAnimations];
    }
    [self applyScene];
    [self measure];
    [self syncHeight];
    _dirty=YES;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width=CGRectGetWidth(self.bounds);
    if(width<1) return;
    // A drag moves a slider many times a second: the picture is rebuilt at most about twenty
    // times a second, and the last value always gets its turn.
    BOOL due=CACurrentMediaTime()-_builtAt>=.05;
    BOOL rebuild=!_scene || fabs(width-_builtWidth)>.5 || (_dirty && due);
    // Nothing in the card may ride on an animation that happens to be running around it
    // (the page's groups unfolding lays this view out too).
    [UIView performWithoutAnimation:^{
        if(rebuild) {
            if(self->_pw<=0) [self measure];
            self->_dirty=NO;
            self->_builtWidth=width;
            [self build];
        } else if(self->_dirty) [self rebuildSoon];
        [self placeScene];
    }];
}
- (void)rebuildSoon {
    if(_rebuildScheduled) return;
    _rebuildScheduled=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.05*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        typeof(self) strongSelf=weakSelf;
        if(!strongSelf) return;
        strongSelf->_rebuildScheduled=NO;
        [strongSelf setNeedsLayout];
    });
}
- (UIView *)iconForSlot:(NSUInteger)slot size:(CGFloat)size apps:(NSArray<NSDictionary *> *)apps {
    if(slot<apps.count) return [[FMManager shared] iconViewForApp:apps[slot] size:size];
    UIView *box=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
    box.layer.cornerRadius=size*.225;
    if (@available(iOS 13.0, *)) {
        box.layer.cornerCurve=kCACornerCurveContinuous;
    }
    box.clipsToBounds=YES;
    box.layer.masksToBounds=YES;
    box.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:.50];
    UIImageView *glyph=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"app.fill"]];
    glyph.tintColor=FMAccent();
    glyph.contentMode=UIViewContentModeScaleAspectFit;
    glyph.frame=CGRectInset(box.bounds,size*.26,size*.26);
    [box addSubview:glyph];
    return box;
}
// A footer button as the drawer draws it, without the action.
- (UIView *)footerTile:(NSString *)symbol compact:(BOOL)compact size:(CGFloat)size {
    BOOL dark=FMMenuDark();
    UIView *tile=[[UIView alloc] initWithFrame:CGRectMake(0,0,size,size)];
    tile.layer.cornerRadius=size*.26;
    tile.layer.cornerCurve=kCACornerCurveContinuous;
    tile.backgroundColor=compact?[UIColor.whiteColor colorWithAlphaComponent:dark?.10:.18]:FMClearGlassEnabled()?
        [FMThemeColor(FMColorTool) colorWithAlphaComponent:UIAccessibilityIsReduceTransparencyEnabled()?.94:.48]:
        FMThemeColor(FMColorTool);
    tile.layer.borderWidth=.8;
    tile.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:dark?.55:.28].CGColor;
    tile.layer.shadowColor=UIColor.blackColor.CGColor;
    tile.layer.shadowOpacity=dark?.20:.09;
    tile.layer.shadowRadius=3;
    UIImageSymbolConfiguration *configuration=[UIImageSymbolConfiguration
        configurationWithPointSize:compact?23:22 weight:UIImageSymbolWeightSemibold];
    UIImageView *glyph=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:configuration]];
    glyph.frame=CGRectInset(tile.bounds,compact?12:7,compact?12:7);
    glyph.contentMode=UIViewContentModeScaleAspectFit;
    BOOL easterEgg=BoolPref(@"easterEggIOSTheme",NO);
    glyph.tintColor=compact?FMThemeColor(FMColorText):(FMClearGlassEnabled()||easterEgg)?FMThemeColor(FMColorText):FMAccent();
    [tile addSubview:glyph];
    return tile;
}
// Three apps (a strip of favorites on top in the list layout), the footer buttons and
// the dividers, at the positions buildPanel and its helpers give them.
- (void)buildContents {
    FMManager *manager=[FMManager shared];
    NSArray<NSDictionary *> *apps=[manager orderedAppsForMenu];
    _content=[[UIView alloc] initWithFrame:_glass.bounds];
    [FMGlassContent(_glass) addSubview:_content];
    NSMutableArray<UIView *> *items=[NSMutableArray array],*dividers=[NSMutableArray array];
    CGFloat pw=_pw,ph=_ph,hairline=1/UIScreen.mainScreen.scale;
    CGFloat shoulder=FMMenuStyleValue(@"menuExtension")*(_compact?22./28:1);
    UIColor *rule=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.55];
    BOOL dark=FMMenuDark();
    if(_compact) {
        CGFloat top=_listTop,size=FMMenuStyleValue(@"menuCompactIconSize"),width=pw-6;
        for(NSUInteger index=0;index<3;index++) {
            UIView *row=[[UIView alloc] initWithFrame:CGRectMake(3,top+index*66,width,63)];
            if(FMHostUI() && BoolPref(@"iconFrame",NO)) {
                CGFloat backingSize=round(size+8);
                UIView *backing=[[UIView alloc] initWithFrame:CGRectMake((width-backingSize)*.5,(63-backingSize)*.5,backingSize,backingSize)];
                backing.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:FMClearGlassEnabled()?.64:.74];
                backing.layer.cornerRadius=round(backingSize*0.26);
                backing.layer.cornerCurve=kCACornerCurveContinuous;
                [row addSubview:backing];
            }
            UIView *icon=[self iconForSlot:index size:size apps:apps];
            icon.center=CGPointMake(width*.5,63*.5);
            [row addSubview:icon];
            [_content addSubview:row];
            [items addObject:row];
        }
        UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(3,ph-76-6-22,width,76)];
        [_content addSubview:bar];
        UIView *divider=FMMakeGlowSeparator(CGRectMake(13,0,width-26,1.0));
        [bar addSubview:divider];
        [dividers addObject:divider];
        UIView *home=[self footerTile:@"house.fill" compact:YES size:50];
        home.center=CGPointMake(width*.5,4+(76-4)*.5);
        [bar addSubview:home];
        [items addObject:home];
    } else {
        CGFloat inner=pw-24,gap=4,cell=(inner-gap*3)/4;
        NSUInteger pins=_favorites.count?_favorites.count:4;
        CGFloat strip=12+(inner-(cell*pins+gap*(pins?pins-1:0)))*.5;
        for(NSUInteger index=0;index<pins;index++) {
            UIView *tile=[[UIView alloc] initWithFrame:CGRectMake(strip+index*(cell+gap),_headroom+2,cell,40)];
            UIView *icon=[self iconForSlot:index size:32 apps:_favorites.count?_favorites:apps];
            icon.frame=CGRectMake((cell-32)*.5,4,32,32);
            [tile addSubview:icon];
            [_content addSubview:tile];
            [items addObject:tile];
        }
        UIView *divider=FMMakeGlowSeparator(CGRectMake(12,_headroom+50,inner,1.0));
        [_content addSubview:divider];
        [dividers addObject:divider];
        CGFloat top=_listTop,rowHeight=MAX(56,48/MAX(.50,_actual)),size=FMMenuStyleValue(@"menuListIconSize");
        for(NSUInteger index=0;index<3;index++) {
            UIView *row=[[UIView alloc] initWithFrame:CGRectMake(12,top+index*(rowHeight+4),inner,rowHeight)];
            row.backgroundColor=[FMThemeColor(FMColorRow) colorWithAlphaComponent:
                FMHostUI()?(FMClearGlassEnabled()?.79:.88):FMReadableRowAlpha()];
            row.layer.cornerRadius=17;
            UIView *icon=[self iconForSlot:index size:size apps:apps];
            icon.frame=CGRectMake(12,(rowHeight-size)*.5,size,size);
            [row addSubview:icon];
            NSString *name=index<apps.count?FMAppCaption(apps[index]):[NSString stringWithFormat:@"应用 %lu",(unsigned long)index+1];
            UILabel *title=[manager label:name size:13 weight:UIFontWeightSemibold];
            title.numberOfLines=1;
            title.lineBreakMode=NSLineBreakByTruncatingTail;
            title.frame=CGRectMake(12+size+8,0,inner-12-size-8-26,rowHeight);
            [row addSubview:title];
            UIImageView *arrow=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
            arrow.tintColor=FMThemeColor(FMColorText);
            arrow.contentMode=UIViewContentModeScaleAspectFit;
            arrow.frame=CGRectMake(inner-4-18,(rowHeight-18)*.5,18,18);
            [row addSubview:arrow];
            [_content addSubview:row];
            [items addObject:row];
        }
        UIView *bar=[[UIView alloc] initWithFrame:CGRectMake(12,ph-44-6-28,inner,44)];
        [_content addSubview:bar];
        NSArray<NSString *> *glyphs=@[@"house.fill",@"gearshape.fill",_left?@"chevron.compact.left":@"chevron.compact.right"];
        CGFloat slot=inner/glyphs.count;
        for(NSUInteger index=0;index<glyphs.count;index++) {
            UIView *tile=[self footerTile:glyphs[index] compact:NO size:36];
            tile.frame=CGRectMake(index*slot+(slot-36)*.5,(44-36)*.5,36,36);
            [bar addSubview:tile];
            [items addObject:tile];
        }
    }
    // The pop-in order: lowest row first, and within a row the one nearest the wall.
    NSMutableArray<NSDictionary *> *entries=[NSMutableArray array];
    CGFloat wall=_left?0:pw;
    for(UIView *view in items) {
        CGRect frame=[view convertRect:view.bounds toView:_content];
        [entries addObject:@{@"view":view,@"row":@(lround(CGRectGetMidY(frame)/8)),
                             @"gap":@(fabs(CGRectGetMidX(frame)-wall))}];
    }
    _popItems=entries;
    _popDividers=dividers;
}
// The whole picture again: the drawer as a real glass shell, then the docked bead over
// it, both at real size inside a scene that is scaled to fit the card.
- (void)build {
    FMBeginPreferenceSnapshot();
    FMManager *manager=[FMManager shared];
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    [_scene removeFromSuperview];
    _scene=[UIView new];
    _scene.userInteractionEnabled=NO;
    [self addSubview:_scene];
    _fit=Clamp(MIN((_openHeight-24)/MAX(1,_ph*_actual),(CGRectGetWidth(self.bounds)-16)/MAX(1,_pw*_actual)),.3,1);
    _drawer=[[UIView alloc] initWithFrame:CGRectMake(0,0,_pw,_ph)];
    _shadow=FMMenuDark()?.30:.18;
    _drawer.layer.shadowColor=UIColor.blackColor.CGColor;
    _drawer.layer.shadowRadius=18;
    _drawer.layer.shadowOffset=CGSizeMake(0,3);
    FMAddOrbBackdrop(_drawer,_left);
    _edge=[_drawer viewWithTag:9204];
    _glass=[manager glass:_drawer.bounds radius:_compact?MIN(25,_pw*.33):29 strong:YES];
    FMApplySideNotch(_glass,_drawer.layer,_left,_compact,NO);
    for(CALayer *layer in _glass.layer.sublayers)
        if([layer isKindOfClass:CAShapeLayer.class]) layer.name=@"fm.panel.rim";
    [_drawer addSubview:_glass];
    [_scene addSubview:_drawer];
    [self buildContents];
    _beadW=[manager orbWidth];
    _beadH=[manager orbHeight];
    _bead=[manager orbPreviewWithFrame:CGRectMake(0,0,_beadW,_beadH) left:_left];
    [_scene addSubview:_bead];
    CGFloat shift=0;
    _outlineProgress=-1;
    _placed=FMPlaceHandles(FMOrbHandleMetrics(YES),FMOrbHandleMetrics(NO),FMOrbHandleIsCapsule(),1/_actual,_pw,_ph,
                           _ph*.5,&_beadParams,&_dropletParams,&shift);
    _drawerParams=FMDrawerNotchParams(_pw,_ph,_compact);
    _faded=NO;
    // A rebuild mid-way keeps what is on show; it must not pop the contents in again.
    _revealed=_started=_progress>=.5;
    [self applyProgress:_progress];
    [self scheduleFade];
    _builtAt=CACurrentMediaTime();
    FMEndPreferenceSnapshot();
}
- (void)placeScene {
    if(!_scene) return;
    CGFloat width=CGRectGetWidth(self.bounds),height=CGRectGetHeight(self.bounds);
    CGFloat sceneWidth=width/_fit,sceneHeight=height/_fit;
    _scene.transform=CGAffineTransformIdentity;
    _scene.bounds=CGRectMake(0,0,sceneWidth,sceneHeight);
    _scene.center=CGPointMake(width*.5,height*.5);
    _scene.transform=CGAffineTransformMakeScale(_fit,_fit);
    // Past fully open the drawer stretches toward the screen about its wall.
    CGFloat stretch=Clamp(MAX(_progress,0)-1,0,.08),visible=_pw*_actual;
    _drawer.transform=CGAffineTransformMakeScale(_actual*(1+stretch),_actual);
    CGFloat rest=_left?visible*.5:sceneWidth-visible*.5;
    if(!_slideActive)
        _drawer.center=CGPointMake(rest+(_left?1:-1)*stretch*visible*.5,sceneHeight*.5);
    _bead.frame=CGRectMake(_left?0:sceneWidth-_beadW,(sceneHeight-_beadH)*.5,_beadW,_beadH);
}
- (CGFloat)restAlpha { return _faded?_fadedAlpha:_idleAlpha; }
// One frame at progress 0 (the docked bead) to 1 (the open drawer), as the real drawer's
// applyMorphProgress: draws it.
- (void)applyProgress:(CGFloat)progress {
    _progress=progress;
    if(!_link) [self syncHeight];
    if(!_glass) return;
    CGFloat raw=MAX(progress,0),t=MIN(raw,1);
    CGFloat outlineProgress=_placed?t:0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if(_outlineProgress!=outlineProgress) {
        UIBezierPath *outline=_placed?
            FMDrawerMorphPath(_glass.bounds,_beadParams,_dropletParams,_drawerParams,_left,_compact,t):
            FMSideNotchPath(_glass.bounds,_left,_compact,NO);
        FMSetDrawerOutline(_glass,_drawer.layer,outline);
        _outlineProgress=outlineProgress;
    }
    _drawer.layer.shadowOpacity=_shadow*FMSmooth(t/.5);
    [CATransaction commit];
    BOOL reveal=_revealed?t>=.42:t>=.5,flipped=reveal!=_revealed,still=UIAccessibilityIsReduceMotionEnabled();
    _revealed=reveal;
    if(reveal) _started=YES;
    if(flipped) {
        // With the pop-in off, or no motion wanted, the contents leave with the shell instead of waiting for it to shrink around them.
        if(!reveal && (FMPopMode()==2 || still)) _started=NO;
        if(!still) FMPopItems(_popItems,_popDividers,_left,reveal);
    }
    // Closed, nothing of the contents may remain, whatever became of their animations.
    if(raw<=.001) _started=NO;
    _content.alpha=_started?1:0;
    _edge.alpha=FMSmooth((t-.1)/.5);
    // At rest the bead is all there is: a shell clipped to its outline would show through
    // when the bead fades. Without room for the morph the two cross-fade instead.
    _drawer.hidden=raw<=.001;
    _drawer.alpha=_placed?1:FMSmooth(t);
    _bead.alpha=[self restAlpha]*(1-FMSmooth(t/.3));
    if(_scene && !_dirty && fabs(CGRectGetWidth(self.bounds)-_builtWidth)<=.5) {
        [UIView performWithoutAnimation:^{ [self placeScene]; }];
    } else {
        [self setNeedsLayout];
    }
}
- (void)stopLink {
    [_link invalidate];
    _link=nil;
}
- (void)setOpen:(BOOL)open animated:(BOOL)animated {
    _slideGeneration++;
    if(_slideActive) {
        _slideActive=NO;
        [_drawer.layer removeAllAnimations];
    }
    [self wake];
    _open=open;
    CGFloat target=open?1:0;
    if(open && !FMOrbHandleIsCapsule()) {
        [self stopLink];
        _velocity=0;_revealed=YES;_started=YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        for(NSDictionary *entry in _popItems) {
            CALayer *layer=((UIView *)entry[@"view"]).layer;
            [layer removeAnimationForKey:@"fm.pop.in"];
            [layer removeAnimationForKey:@"fm.pop.out"];
            layer.opacity=1;layer.transform=CATransform3DIdentity;
        }
        for(UIView *divider in _popDividers) {
            [divider.layer removeAnimationForKey:@"fm.pop.in"];
            [divider.layer removeAnimationForKey:@"fm.pop.out"];
            divider.layer.opacity=1;divider.layer.transform=CATransform3DIdentity;
        }
        [CATransaction commit];
        [self applyProgress:1];
        [self layoutIfNeeded];
        if(!animated || FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled() || !self.window) return;
        UIView *drawer=_drawer;
        CGPoint destination=drawer.center;
        CGFloat travel=CGRectGetWidth(drawer.frame)+1;
        drawer.center=CGPointMake(destination.x+(_left?-travel:travel),destination.y);
        _slideActive=YES;
        NSUInteger generation=_slideGeneration;
        [UIView animateWithDuration:.36 delay:0 usingSpringWithDamping:.86
            initialSpringVelocity:.3 options:UIViewAnimationOptionBeginFromCurrentState
            animations:^{drawer.center=destination;}
            completion:^(BOOL finished) {
                if(self->_drawer==drawer && generation==self->_slideGeneration) {
                    self->_slideActive=NO;
                    [self setNeedsLayout];
                }
            }];
        return;
    }
    if(!animated || FMPopMode()==2 || UIAccessibilityIsReduceMotionEnabled() || !self.window) {
        [self stopLink];
        _velocity=0;
        [self applyProgress:target];
        if(!open) [self scheduleFade];
        return;
    }
    [_bead.layer removeAnimationForKey:@"opacity"];
    // The dock's springs: opening bounces, closing is firmer so it does not hang around.
    _omega=2*M_PI/(open?.46:.40);
    _zeta=open?.68:.82;
    _tick=0;
    _elapsed=0;
    CGFloat targetHeight=_closedHeight+(_openHeight-_closedHeight)*target;
    if(self.heightConstraint && fabs(self.heightConstraint.constant-targetHeight)>.5) {
        self.heightConstraint.constant=targetHeight;
        [UIView animateWithDuration:open?.46:.40 delay:0 usingSpringWithDamping:open?.68:.82
            initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
            animations:^{ [self.superview layoutIfNeeded]; } completion:nil];
    }
    if(_link) return;
    _link=[CADisplayLink displayLinkWithTarget:self selector:@selector(springFrame:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)springFrame:(CADisplayLink *)link {
    CFTimeInterval dt=_tick>0?MIN(link.timestamp-_tick,1/20.):1/60.;
    _tick=link.timestamp;
    _elapsed+=dt;
    CGFloat target=_open?1:0,x=_progress,v=_velocity;
    FMSpringStep(&x,&v,target,_omega,_zeta,dt);
    _velocity=v;
    BOOL arrived=(fabs(x-target)<.004 && fabs(v)<.15) || _elapsed>1.2;
    if(!arrived) {
        [self applyProgress:x];
        return;
    }
    _velocity=0;
    [self stopLink];
    [self applyProgress:target];
    if(!_open) [self scheduleFade];
}
- (void)tapped {
    BOOL open=!_open;
    [self setOpen:open animated:YES];
    if(self.onToggle) self.onToggle(open);
}
// Closes without ceremony, then opens with the animation: to show what a setting does.
- (void)replay {
    [self setOpen:NO animated:NO];
    [self setOpen:YES animated:YES];
    if(self.onToggle) self.onToggle(YES);
}
// Left alone the bead fades after the set time to the set opacity, and a touch brings it
// back, like the real one.
- (void)scheduleFade {
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    if(!BoolPref(@"idleFade",YES) || _open || !self.window) return;
    __weak typeof(self) weakSelf=self;
    _fadeTimer=[NSTimer scheduledTimerWithTimeInterval:FMOrbStyleValue(@"fadeDelay") repeats:NO block:^(NSTimer *timer) {
        [weakSelf fade];
    }];
}
- (void)fade {
    if(_open || _link || _faded) return;
    _faded=YES;
    [UIView animateWithDuration:.45 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction
        animations:^{ self->_bead.alpha=[self restAlpha]; } completion:nil];
}
- (void)wake {
    [_fadeTimer invalidate];
    _fadeTimer=nil;
    if(!_faded) return;
    _faded=NO;
    CGFloat t=Clamp(_progress,0,1);
    [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionCurveEaseInOut|UIViewAnimationOptionAllowUserInteraction
        animations:^{ self->_bead.alpha=[self restAlpha]*(1-FMSmooth(t/.3)); } completion:nil];
}
@end

@interface FMDockSettingsController ()
@property(nonatomic,strong) FMDockPreviewView *preview;
@property(nonatomic,strong) UISegmentedControl *stateControl;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) NSLayoutConstraint *previewHeight;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *bodyRows;
@property(nonatomic,strong) NSMutableArray<UIStackView *> *groupStacks;
@property(nonatomic,strong) NSMutableArray<UIImageView *> *chevrons;
@property(nonatomic,strong) NSMutableArray<UIControl *> *headers;
@property(nonatomic,weak) CAGradientLayer *backdrop;
@property(nonatomic,assign) NSInteger openGroup;
@end

@implementation FMDockSettingsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"侧边栏";
    self.navigationItem.largeTitleDisplayMode=UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    self.bodyRows=[NSMutableArray array];
    self.groupStacks=[NSMutableArray array];
    self.chevrons=[NSMutableArray array];
    self.headers=[NSMutableArray array];
    // Default closed to avoid visual clutter until the user chooses a group.
    self.openGroup=-1;
    FMDockPreviewView *preview=[FMDockPreviewView new];
    preview.translatesAutoresizingMaskIntoConstraints=NO;
    self.previewHeight=[preview.heightAnchor constraintEqualToConstant:190];
    preview.heightConstraint=self.previewHeight;
    __weak typeof(self) weakSelf=self;
    preview.onToggle=^(BOOL open) {
        weakSelf.stateControl.selectedSegmentIndex=open?1:0;
    };
    UISegmentedControl *state=[[UISegmentedControl alloc] initWithItems:@[@"收起",@"展开"]];
    state.translatesAutoresizingMaskIntoConstraints=NO;
    state.selectedSegmentIndex=0;
    state.accessibilityLabel=@"预览状态";
    [state addTarget:self action:@selector(previewStateChanged:) forControlEvents:UIControlEventValueChanged];
    UIScrollView *scroll=[UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.alwaysBounceVertical=YES;
    scroll.backgroundColor=UIColor.clearColor;
    [self.view addSubview:scroll];
    [self.view addSubview:preview];
    [self.view addSubview:state];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [preview.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [preview.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [preview.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        self.previewHeight,
        [state.topAnchor constraintEqualToAnchor:preview.bottomAnchor constant:10],
        [state.leadingAnchor constraintEqualToAnchor:preview.leadingAnchor],
        [state.trailingAnchor constraintEqualToAnchor:preview.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:state.bottomAnchor constant:6],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.preview=preview;
    self.stateControl=state;
    self.scroll=scroll;
    [self rebuild];
}
// The card may take about half of the room, so the options stay in reach on a small phone.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self applyBackdrop];
    BOOL wide=CGRectGetWidth(self.view.bounds)>CGRectGetHeight(self.view.bounds);
    CGFloat cap=Clamp(self.view.safeAreaLayoutGuide.layoutFrame.size.height*(wide?.45:.55),120,420);
    if(fabs(self.preview.maxHeight-cap)>.5) self.preview.maxHeight=cap;
}
// Glass has to have something behind it, and a page painted one flat colour gives it
// nothing: a gentle wash of the theme is enough for the cards to read as the material
// rather than as a drawing of it.
- (void)applyBackdrop {
    if(self.backdrop) {
        [self.backdrop removeFromSuperlayer];
        self.backdrop=nil;
    }
}
// The page shows the bead itself, so the one floating over the settings steps aside.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    FMManager *manager=[FMManager shared];
    manager.dimensionsPreview=self.preview;
    manager.orbPreviewHost.hidden=YES;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // A slider can still have its last value staged when the settings page
    // closes. Commit it now so the next adaptive Dock reads the chosen size.
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(commitStagedSlider) object:nil];
    [self commitStagedSlider];
    FMManager *manager=[FMManager shared];
    if(manager.dimensionsPreview!=self.preview) return;
    manager.dimensionsPreview=nil;
    manager.orbPreviewHost.hidden=NO;
    [manager refreshOrbPreview];
}
- (void)rebuild {
    if(!self.isViewLoaded) return;
    self.view.backgroundColor=FMThemeColor(FMColorBackground);
    [self applyBackdrop];
    UIScrollView *scroll=self.scroll;
    CGFloat offset=scroll.contentOffset.y;
    [self.stack removeFromSuperview];
    [self.bodyRows removeAllObjects];
    [self.groupStacks removeAllObjects];
    [self.chevrons removeAllObjects];
    [self.headers removeAllObjects];
    UIStackView *stack=[UIStackView new];
    stack.axis=UILayoutConstraintAxisVertical;
    stack.spacing=20;
    stack.translatesAutoresizingMaskIntoConstraints=NO;
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:24],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]
    ]];
    self.stack=stack;
    FMBeginPreferenceSnapshot();
    for(NSInteger group=0;group<FMDockGroupCount;group++) [self addGroup:(FMDockGroup)group];
    [self addResetCard];
    FMEndPreferenceSnapshot();
    [self applyVisibilityAnimated:NO];
    [self.preview reload];
    dispatch_async(dispatch_get_main_queue(), ^{
        if(self.scroll!=scroll || !scroll.window) return;
        [scroll layoutIfNeeded];
        CGFloat maxY=MAX(0,scroll.contentSize.height-scroll.bounds.size.height);
        [scroll setContentOffset:CGPointMake(0,MIN(offset,maxY)) animated:NO];
    });
}

// ---- rows
- (UIControl *)headerForGroup:(FMDockGroup)group {
    NSArray<NSString *> *titles=@[@"回弹",@"微珠",@"透明度",@"展开栏"];
    NSArray<NSString *> *symbols=@[@"arrow.left.and.right",@"capsule.portrait",@"circle.lefthalf.filled",@"square.grid.2x2"];
    UIControl *row=[UIControl new];
    row.tag=group;
    UIImageSymbolConfiguration *regular=[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    UIImageSymbolConfiguration *small=[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold];
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbols[group] withConfiguration:regular]];
    icon.tintColor=FMThemeColor(FMColorText);
    icon.contentMode=UIViewContentModeScaleAspectFit;
    UILabel *title=FMDockLabelWithWeight(titles[group],16,UIFontWeightSemibold,FMThemeColor(FMColorText));
    UIImageView *chevron=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:small]];
    chevron.tintColor=FMThemeColor(FMColorSecondary);
    for(UIView *view in @[icon,title,chevron]) {
        view.translatesAutoresizingMaskIntoConstraints=NO;
        view.userInteractionEnabled=NO;
        [row addSubview:view];
    }
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
        [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:26],
        [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [title.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:chevron.leadingAnchor constant:-8],
        [chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-20],
        [chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    row.accessibilityLabel=titles[group];
    row.accessibilityTraits=UIAccessibilityTraitButton;
    [row addTarget:self action:@selector(headerTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.chevrons addObject:chevron];
    [self.headers addObject:row];
    return row;
}
- (UIView *)sliderRow:(NSDictionary *)option {
    UILabel *title=FMDockLabelWithWeight(option[@"title"],14.5,UIFontWeightMedium,FMThemeColor(FMColorText));
    UILabel *value=FMDockLabelWithWeight(nil,13,UIFontWeightMedium,FMThemeColor(FMColorSecondary));
    value.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    value.textAlignment=NSTextAlignmentRight;
    [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [value setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[title,value]];
    line.axis=UILayoutConstraintAxisHorizontal;
    line.spacing=12;
    FMDockSlider *slider=[FMDockSlider new];
    [slider addTarget:self action:@selector(commitStagedSlider)
     forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    slider.option=option;
    slider.valueLabel=value;
    slider.minimumValue=[option[@"min"] floatValue];
    slider.maximumValue=[option[@"max"] floatValue];
    CGFloat current=FMDockStoredValue(option);
    slider.value=current;
    slider.tintColor=FMAccent();
    value.text=FMDockValueText(option,current);
    slider.accessibilityLabel=option[@"title"];
    slider.accessibilityValue=value.text;
    [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *column=[[UIStackView alloc] initWithArrangedSubviews:@[line,slider]];
    column.axis=UILayoutConstraintAxisVertical;
    column.spacing=6;
    return FMDockRow(column,11,YES,0);
}
- (UIView *)switchRow:(NSString *)title key:(NSString *)key defaultValue:(BOOL)defaultValue {
    UILabel *label=FMDockLabelWithWeight(title,14.5,UIFontWeightMedium,FMThemeColor(FMColorText));
    FMDockSwitch *toggle=[FMDockSwitch new];
    toggle.key=key;
    toggle.on=BoolPref(key,defaultValue);
    toggle.onTintColor=FMSwitchGreen();
    toggle.accessibilityLabel=title;
    [toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [toggle addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[label,toggle]];
    line.axis=UILayoutConstraintAxisHorizontal;
    line.alignment=UIStackViewAlignmentCenter;
    line.spacing=12;
    return FMDockRow(line,10,YES,52);
}
- (UIView *)colorRow:(NSString *)title key:(NSString *)key defaultHex:(NSString *)defaultHex {
    UILabel *label=FMDockLabelWithWeight(title,14.5,UIFontWeightMedium,FMThemeColor(FMColorText));
    UIColorWell *well=[UIColorWell new];
    well.title=title;
    well.supportsAlpha=NO;
    NSString *hex=StringPref(key,defaultHex);
    well.selectedColor=FMFromHex(hex,0x3899FF);
    objc_setAssociatedObject(well,"FMColorKey",key,OBJC_ASSOCIATION_COPY_NONATOMIC);
    [well addTarget:self action:@selector(colorWellChanged:) forControlEvents:UIControlEventValueChanged];
    [well setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *line=[[UIStackView alloc] initWithArrangedSubviews:@[label,well]];
    line.axis=UILayoutConstraintAxisHorizontal;
    line.alignment=UIStackViewAlignmentCenter;
    line.spacing=12;
    return FMDockRow(line,10,YES,52);
}
- (void)colorWellChanged:(UIColorWell *)well {
    NSString *key=objc_getAssociatedObject(well,"FMColorKey");
    if(!key) return;
    NSString *hex=FMHex(well.selectedColor);
    if(hex) SetPref(key,hex);
    [self.preview reload];
    if(self.dockSettingsChanged) self.dockSettingsChanged();
}
// A value row that opens a bottom picker sheet and writes the chosen option index.
- (UIView *)valueRow:(NSString *)title items:(NSArray<NSString *> *)items key:(NSString *)key selected:(NSInteger)selected {
    NSInteger clamped=(selected>=0 && (NSUInteger)selected<items.count)?selected:0;
    UIControl *row=[LCOrbitSettingsViews rowWithTitle:title
                                                value:items[(NSUInteger)clamped]
                                               symbol:nil badgeColor:nil
                                          destructive:NO showChevron:YES
                                                theme:FMCurrentSettingsTheme()
                                               target:self action:@selector(valueRowTapped:)];
    row.backgroundColor=UIColor.clearColor;
    if([row isKindOfClass:LCOrbitSettingsRowControl.class])
        ((LCOrbitSettingsRowControl *)row).idleBackgroundColor=UIColor.clearColor;
    objc_setAssociatedObject(row,"FMDockValueKey",key,OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(row,"FMDockValueTitle",title,OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(row,"FMDockValueItems",items,OBJC_ASSOCIATION_COPY_NONATOMIC);

    UIView *line=[UIView new];
    line.translatesAutoresizingMaskIntoConstraints=NO;
    line.backgroundColor=[FMThemeColor(FMColorBorder) colorWithAlphaComponent:.38];
    line.userInteractionEnabled=NO;
    [row addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
        [line.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:20],
        [line.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-20],
        [line.topAnchor constraintEqualToAnchor:row.topAnchor],
        [line.heightAnchor constraintEqualToConstant:1/UIScreen.mainScreen.scale]
    ]];
    return row;
}
- (NSInteger)currentIndexForDockValueKey:(NSString *)key {
    if([key isEqualToString:@"orbHandleCombined"]) {
        return LCOrbitDockHandleIndex(FMOrbHandleIsCapsule()?0:1, BoolPref(@"orbDropletPull",NO));
    }
    if([key isEqualToString:@"popAnimation"]) return FMPopMode();
    if([key isEqualToString:@"clearGlass"]) return BoolPref(@"clearGlass",NO)?1:0;
    return [HostDefaults() integerForKey:Pref(key)];
}
- (void)valueRowTapped:(UIControl *)row {
    NSString *key=objc_getAssociatedObject(row,"FMDockValueKey");
    NSString *title=objc_getAssociatedObject(row,"FMDockValueTitle");
    NSArray<NSString *> *items=objc_getAssociatedObject(row,"FMDockValueItems");
    if(!key || !items.count) return;
    NSInteger current=[self currentIndexForDockValueKey:key];
    __weak typeof(self) weakSelf=self;
    __weak UIControl *weakRow=row;
    [LCOrbitValuePickerSheet presentFrom:self
                                   title:title?:@""
                                 options:items
                           selectedIndex:current
                                   theme:FMCurrentSettingsTheme()
                                onSelect:^(NSInteger index) {
        typeof(self) strongSelf=weakSelf;
        if(!strongSelf) return;
        UILabel *valLabel=(UILabel *)[weakRow viewWithTag:LCOrbitSettingsValueLabelTag];
        if(index>=0 && (NSUInteger)index<items.count) {
            valLabel.text=items[(NSUInteger)index];
            valLabel.hidden=NO;
            weakRow.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",title,items[(NSUInteger)index]];
        }
        FMDockSegments *proxy=[[FMDockSegments alloc] initWithItems:items];
        proxy.key=key;
        proxy.selectedSegmentIndex=index;
        [strongSelf segmentChanged:proxy];
    }];
}
// Rows are recorded in the order they are written and go into their group's stack only
// while that group is open (see applyVisibilityAnimated:).
- (void)add:(UIView *)row to:(UIStackView *)rows group:(FMDockGroup)group when:(FMDockWhen)when {
    [self.bodyRows addObject:@{@"view":row,@"stack":rows,@"group":@(group),@"when":@(when)}];
}
- (void)addSlider:(NSDictionary *)option to:(UIStackView *)rows group:(FMDockGroup)group when:(FMDockWhen)when {
    [self add:[self sliderRow:option] to:rows group:group when:when];
}

// ---- groups
- (void)addGroup:(FMDockGroup)group {
    UIStackView *rows=[UIStackView new];
    rows.axis=UILayoutConstraintAxisVertical;
    [rows addArrangedSubview:[self headerForGroup:group]];
    [self.groupStacks addObject:rows];
    switch(group) {
        case FMDockGroupPosition: [self addPositionRows:rows]; break;
        case FMDockGroupHandle: [self addHandleRows:rows]; break;
        case FMDockGroupOpacity: [self addOpacityRows:rows]; break;
        default: [self addTrayRows:rows]; break;
    }
    [self.stack addArrangedSubview:FMDockCard(rows)];
}
- (void)addPositionRows:(UIStackView *)rows {
    FMDockGroup group=FMDockGroupPosition;
    [self addSlider:FMDockOption(@"orbSnapDuration",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbSnapDamping",nil) to:rows group:group when:FMDockWhenAlways];
}
- (UIView *)handleCombinedRow {
    NSInteger selected=LCOrbitDockHandleIndex(FMOrbHandleIsCapsule()?0:1, BoolPref(@"orbDropletPull",NO));
    return [self valueRow:@"把手样式" items:LCOrbitDockHandleOptions() key:@"orbHandleCombined" selected:selected];
}
- (void)addHandleRows:(UIStackView *)rows {
    FMDockGroup group=FMDockGroupHandle;
    [self add:[self handleCombinedRow] to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbHandleReach",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbDropletCurve",nil) to:rows group:group when:FMDockWhenDroplet];
    [self addSlider:FMDockOption(@"orbDropletExtend",nil) to:rows group:group when:FMDockWhenDroplet];
    [self addSlider:FMDockOption(@"orbDropletBase",nil) to:rows group:group when:FMDockWhenDroplet];
    [self addSlider:FMDockOption(@"orbHandleLength",nil) to:rows group:group when:FMDockWhenAlways];
    // Only the capsule has a corner setting.
    [self addSlider:FMDockOption(@"orbCapsuleCorner",nil) to:rows group:group when:FMDockWhenCapsule];
    [self addSlider:FMDockOption(@"orbSoftness",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbScale",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbGlowLength",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"orbGlowBrightness",nil) to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"发光呼吸灯" key:@"glowLine" defaultValue:YES] to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"红色呼吸灯" key:@"redBreathingLight" defaultValue:YES] to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"装饰呼吸灯" key:@"blueBreathingLight" defaultValue:NO] to:rows group:group when:FMDockWhenAlways];
    [self add:[self colorRow:@"呼吸灯颜色" key:@"orbGlowColor" defaultHex:@"#3899FF"] to:rows group:group when:FMDockWhenAlways];
}
- (void)addOpacityRows:(UIStackView *)rows {
    FMDockGroup group=FMDockGroupOpacity;
    [self addSlider:FMDockOption(@"idleAlpha",nil) to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"停手后自动淡化" key:@"idleFade" defaultValue:YES] to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"fadeDelay",nil) to:rows group:group when:FMDockWhenFade];
    [self addSlider:FMDockOption(@"fadedOpacity",nil) to:rows group:group when:FMDockWhenFade];
}
- (void)addTrayRows:(UIStackView *)rows {
    FMDockGroup group=FMDockGroupTray;
    [self add:[self valueRow:@"展开形态" items:LCOrbitDockExpandFormOptions() key:@"dockPetForm" selected:BoolPref(@"dockPetForm",NO)?1:0]
           to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"精简模式（单列图标）" key:@"compactMode" defaultValue:NO] to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"图标玻璃底座" key:@"iconFrame" defaultValue:NO] to:rows group:group when:FMDockWhenCompact];
    [self add:[self switchRow:@"上方常规圆角" key:@"roundedTop" defaultValue:YES] to:rows group:group when:FMDockWhenAlways];
    [self add:[self switchRow:@"预览底色跟随深浅" key:@"previewFollowsMode" defaultValue:YES] to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"panelScale",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"menuTopPadding",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"menuExtension",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"menuCornerRadius",nil) to:rows group:group when:FMDockWhenAlways];
    [self addSlider:FMDockOption(@"menuCurveSoftness",nil) to:rows group:group when:FMDockWhenAlways];
    // The two layouts each keep their own icon size; only the one in use shows.
    [self addSlider:FMDockOption(@"menuCompactIconSize",@"图标大小") to:rows group:group when:FMDockWhenCompact];
    [self addSlider:FMDockOption(@"menuListIconSize",@"图标大小") to:rows group:group when:FMDockWhenList];
    [self addSlider:FMDockOption(@"adaptiveDockIconSize",@"Dock 图标大小") to:rows group:group when:FMDockWhenAdaptive];
    [self add:[self valueRow:@"弹出动画" items:LCOrbitPopAnimationOptions() key:@"popAnimation" selected:FMPopMode()]
           to:rows group:group when:FMDockWhenAlways];
    if(@available(iOS 26.0,*)) {
        [self add:[self valueRow:@"材质" items:LCOrbitGlassMaterialOptions() key:@"clearGlass" selected:BoolPref(@"clearGlass",NO)?1:0]
               to:rows group:group when:FMDockWhenAlways];
    }
    [self addSlider:FMDockOption(@"glassTint",nil) to:rows group:group when:FMDockWhenAlways];
}
- (void)addResetCard {
    UIControl *button=[UIControl new];
    UIImageSymbolConfiguration *regular=[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.counterclockwise" withConfiguration:regular]];
    icon.tintColor=UIColor.systemRedColor;
    icon.contentMode=UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints=NO;
    icon.userInteractionEnabled=NO;
    [button addSubview:icon];

    UILabel *label=FMDockLabelWithWeight(@"恢复默认",16,UIFontWeightSemibold,UIColor.systemRedColor);
    label.translatesAutoresizingMaskIntoConstraints=NO;
    label.userInteractionEnabled=NO;
    [button addSubview:label];

    [NSLayoutConstraint activateConstraints:@[
        [button.heightAnchor constraintEqualToConstant:52],
        [icon.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:20],
        [icon.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:26],
        [label.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [label.trailingAnchor constraintLessThanOrEqualToAnchor:button.trailingAnchor constant:-20],
        [label.centerYAnchor constraintEqualToAnchor:button.centerYAnchor]
    ]];
    button.accessibilityLabel=@"恢复默认";
    button.accessibilityTraits=UIAccessibilityTraitButton;
    [button addTarget:self action:@selector(confirmReset) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *rows=[UIStackView new];
    rows.axis=UILayoutConstraintAxisVertical;
    [rows addArrangedSubview:button];
    [self.stack addArrangedSubview:FMDockCard(rows)];
}

// ---- what shows
- (BOOL)whenHolds:(FMDockWhen)when {
    switch(when) {
        case FMDockWhenCapsule: return FMOrbHandleIsCapsule();
        case FMDockWhenDroplet: return !FMOrbHandleIsCapsule();
        case FMDockWhenFade: return BoolPref(@"idleFade",YES);
        case FMDockWhenCompact: return ![LCOrbitMultitask usesAdaptiveSwitcher] && BoolPref(@"compactMode",NO);
        case FMDockWhenList: return ![LCOrbitMultitask usesAdaptiveSwitcher] && !BoolPref(@"compactMode",NO);
        case FMDockWhenAdaptive: return [LCOrbitMultitask usesAdaptiveSwitcher];
        default: return YES;
    }
}
// Puts the rows of the open group that apply into their card, takes every other row out,
// and turns the chevrons. Rows are added and removed rather than hidden: hiding the same
// arranged subview twice leaves a stack view holding it at no height for good.
- (void)applyVisibilityAnimated:(BOOL)animated {
    void (^apply)(void)=^{
        FMBeginPreferenceSnapshot();
        for(UIStackView *rows in self.groupStacks)
            while(rows.arrangedSubviews.count>1) [rows.arrangedSubviews.lastObject removeFromSuperview];
        for(NSDictionary *entry in self.bodyRows) {
            if([entry[@"group"] integerValue]!=self.openGroup) continue;
            if(![self whenHolds:(FMDockWhen)[entry[@"when"] integerValue]]) continue;
            UIStackView *rows=entry[@"stack"];
            UIView *row=entry[@"view"];
            row.alpha=1;
            [rows addArrangedSubview:row];
        }
        FMEndPreferenceSnapshot();
        for(NSUInteger index=0;index<self.chevrons.count;index++) {
            BOOL open=(NSInteger)index==self.openGroup;
            self.chevrons[index].transform=open?CGAffineTransformMakeRotation(M_PI_2):CGAffineTransformIdentity;
            self.headers[index].accessibilityValue=open?@"已展开":@"已收起";
        }
        if(animated) [self.view layoutIfNeeded];
    };
    if(!animated) {
        apply();
        return;
    }
    [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.9 initialSpringVelocity:0
        options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction
        animations:apply completion:nil];
}

// ---- actions
// Opening a group shows the state it is about: the tray group the open drawer, the rest the docked bead.
- (void)headerTapped:(UIControl *)header {
    NSInteger group=header.tag;
    BOOL opening=self.openGroup!=group;
    self.openGroup=opening?group:-1;
    [self applyVisibilityAnimated:YES];
    if(!opening) return;
    BOOL wantsOpen=group==FMDockGroupTray;
    [self.preview setOpen:wantsOpen animated:YES];
    self.stateControl.selectedSegmentIndex=wantsOpen?1:0;
}
- (void)previewStateChanged:(UISegmentedControl *)control {
    [self.preview setOpen:control.selectedSegmentIndex==1 animated:YES];
}
- (void)sliderChanged:(FMDockSlider *)slider {
    NSDictionary *option=slider.option;
    CGFloat step=[option[@"step"] doubleValue],value=slider.value;
    if(step>0) value=round(value/step)*step;
    value=Clamp(value,[option[@"min"] doubleValue],[option[@"max"] doubleValue]);
    slider.value=value;
    slider.valueLabel.text=FMDockValueText(option,value);
    slider.accessibilityValue=slider.valueLabel.text;
    // The preview is what has to follow the finger, and it throttles its own rebuilds. The
    // bead and the rest of the page wait for the drag to end.
    FMStagePreference(option[@"key"],@(value));
    [self.preview reload];
    [self scheduleSliderCommit];
}
// The finger has stopped: the value reaches the configuration file and the bead is redrawn.
- (void)scheduleSliderCommit {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(commitStagedSlider) object:nil];
    [self performSelector:@selector(commitStagedSlider) withObject:nil afterDelay:.18];
}
- (void)commitStagedSlider {
    if(!FMHasStagedPreferences()) return;
    FMCommitStagedPreferences();
    if(self.dockSettingsChanged) self.dockSettingsChanged();
}
- (void)switchChanged:(FMDockSwitch *)toggle {
    SetPref(toggle.key,@(toggle.isOn));
    if([toggle.key isEqualToString:@"compactMode"]) FMLog(@"display-mode",toggle.isOn?@"icons":@"list");
    // The fade settings and the icon size follow these switches.
    [self applyVisibilityAnimated:YES];
    [self.preview reload];
    if(self.dockSettingsChanged) self.dockSettingsChanged();
}
- (void)segmentChanged:(FMDockSegments *)control {
    if([control.key isEqualToString:@"orbHandleCombined"]) {
        NSInteger style=0; BOOL pull=NO;
        LCOrbitResolveDockHandleSelection(control.selectedSegmentIndex,&style,&pull);
        SetPref(@"orbHandleStyle",@(style));
        SetPref(@"orbDropletPull",@(pull));
        [self applyVisibilityAnimated:YES];
        [self.preview reload];
        if(self.dockSettingsChanged) self.dockSettingsChanged();
        return;
    }
    if([control.key isEqualToString:@"clearGlass"]) {
        SetPref(@"clearGlass",@(control.selectedSegmentIndex==1));
    } else {
        SetPref(control.key,@(control.selectedSegmentIndex));
    }
    if([control.key isEqualToString:@"orbHandleStyle"]) {
        [self applyVisibilityAnimated:YES];
    }
    [self.preview reload];
    if(self.dockSettingsChanged) self.dockSettingsChanged();
    // Show what the pop-in setting does.
    if([control.key isEqualToString:@"popAnimation"]) {
        [self.preview replay];
        self.stateControl.selectedSegmentIndex=1;
    }
}
- (void)confirmReset {
    if(self.presentedViewController) return;
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"恢复侧边栏的默认设置？"
        message:@"微珠、展开菜单、透明度和弹出动画都会回到默认，主题配色和其他设置不受影响。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[FMManager shared] resetDockSettings];
        [weakSelf rebuild];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

// The old standalone entrypoint is now one Orbit module. Core owns lifecycle notifications.
@interface LCFloatingMenuModule : NSObject <LCOrbitModule>
@property(nonatomic,strong) id launchFailureObserver;
@property(nonatomic,strong) id taskMenuObserver;
@property(nonatomic,strong) id configurationObserver;
@property(nonatomic,strong) id configurationFailureObserver;
@end
@implementation LCFloatingMenuModule
- (NSString *)moduleIdentifier { return @"FloatingMenu"; }
- (void)orbitDidStartWithContext:(LCOrbitContext *)context {
    [[FMManager shared] invalidatePendingLaunch];
    [FMManager shared].orbitContext=context;
    // 后台音频保活：宿主与每个 Guest 进程各播各的（进程分开，宿主的保活管不到 Guest）。
    // 与 multitaskKeepAlive（切后台隐藏多任务窗口）是两回事，互不影响。
    [LCOrbitKeepAlive start];
    BOOL hostUI=FMHostUI();
    if(hostUI) {
        if([LCOrbitMultitask isEnabled]) {
            NSError *error=nil;
            if(![LCOrbitMultitask setEnabled:YES error:&error]) {
                [LCOrbitMultitask setEnabled:NO error:nil];
                FMLog(@"multitask-unavailable",error.localizedDescription);
            }
        }
        __weak FMManager *manager=[FMManager shared];
        self.launchFailureObserver=[NSNotificationCenter.defaultCenter addObserverForName:LCOrbitMultitaskLaunchFailedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSError *error=note.userInfo[@"error"];
                FMLog(@"multitask-launch-failed",error.localizedDescription);
                [manager showMessage:@"多任务启动失败" details:error.localizedDescription?:@"请从 LC 检查应用。"];
            }];
        self.taskMenuObserver=[NSNotificationCenter.defaultCenter addObserverForName:LCOrbitMultitaskMenuRequestedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                [manager showMultitaskMenuExpanded:[note.userInfo[@"expanded"] boolValue]];
            }];
        self.configurationObserver=[NSNotificationCenter.defaultCenter addObserverForName:LCOrbitMultitaskConfigurationChangedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if(manager.launchPending &&
                   (manager.launchMultitaskMode!=[LCOrbitMultitask isEnabled] ||
                    manager.launchSystemMenuMode!=[LCOrbitMultitask usesSystemMenu] ||
                    ![[LCOrbitCore sharedCore] isModuleEnabled:@"FloatingMenu"]))
                    [manager invalidatePendingLaunch];
                if(manager.isOpen && !manager.settingsWindow &&
                   [LCOrbitMultitask shouldShowFloatingMenu]) [manager requestAppsRefresh];
                else [manager refreshUI];
            }];
        self.configurationFailureObserver=[NSNotificationCenter.defaultCenter addObserverForName:@"LCOrbitConfigurationWriteFailed"
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSError *error=note.userInfo[@"error"];
                FMLog(@"configuration-save-failed",error.localizedDescription);
                [manager showMessage:@"配置未保存" details:error.localizedDescription?:@"请检查 LCOrbit/config.json。"];
            }];
        FMSyncSharedTweaks(nil);
    }
    FMLog(@"dylib-loaded",hostUI?@"orbit-module context=lc-host":@"orbit-module");
    if(hostUI) FMLog(@"host-ready",@"JSON configuration and logs in Documents/LCOrbit");
    // Let the rest of TweakLoader complete before auditing loaded images.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.0*NSEC_PER_SEC)),
                   dispatch_get_main_queue(),^{
        [LCOrbitTweakAudit captureSnapshot];
    });
    [[FMManager shared] installIfPossible];
    [[FMManager shared] checkOrbUpdateIfNeeded];
    if(hostUI) {
        [[FMManager shared] checkAutoLaunchLastAppIfNeeded];
    } else {
        [[FMManager shared] rememberCurrentApp];
    }
}
- (void)orbitDidReceiveLifecycleEvent:(NSString *)event scene:(UIWindowScene *)scene {
    FMManager *manager=[FMManager shared];
    if([event isEqualToString:UIApplicationDidEnterBackgroundNotification] ||
       [event isEqualToString:UIApplicationWillResignActiveNotification] ||
       [event isEqualToString:UISceneWillDeactivateNotification]) {
        UIApplication.sharedApplication.idleTimerDisabled=NO;
        if(!scene || scene==manager.window.windowScene || scene==manager.settingsWindow.windowScene) {
            [manager cancelDropletInteraction];
            [manager invalidatePendingLaunch];
            if(manager.appsScroll) [manager persistAppsScroll];
            [manager cancelAppearanceCheck];
        }
        return;
    }
    if([event isEqualToString:UISceneDidDisconnectNotification]) {
        if(scene && (scene==manager.window.windowScene || scene==manager.settingsWindow.windowScene))
            [manager detachFromScene];
        return;
    }
    if([event isEqualToString:UIApplicationDidReceiveMemoryWarningNotification]) return;
    if(FMHostUI() && ([event isEqualToString:UIApplicationDidBecomeActiveNotification] ||
                    [event isEqualToString:@"orbit.retry"])) {
        NSError *error=nil;
        if(![LCOrbitStorage reloadWithError:&error]) FMLog(@"configuration-invalid",error.localizedDescription);
        if([LCOrbitMultitask isEnabled]) {
            NSError *hooksError=nil;
            if(![LCOrbitMultitask installHooksWithError:&hooksError]) FMLog(@"multitask-unavailable",hooksError.localizedDescription);
        }
        [LCOrbitMultitask refreshPresentation];
        [manager refreshUI];
        FMSyncSharedTweaks(nil);
    }
    [manager installIfPossible];
}
- (void)orbitWillStop {
    if(self.configurationFailureObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.configurationFailureObserver];
        self.configurationFailureObserver=nil;
    }
    if(self.configurationObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.configurationObserver];
        self.configurationObserver=nil;
    }
    if(self.taskMenuObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.taskMenuObserver];
        self.taskMenuObserver=nil;
    }
    if(self.launchFailureObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.launchFailureObserver];
        self.launchFailureObserver=nil;
    }
    FMManager *manager=[FMManager shared];
    if(FMHostUI()) {
        // Core has already persisted module=off. Restore native presentation
        // without erasing the user's saved multitask/menu preferences.
        [LCOrbitMultitask refreshPresentation];
        [LCOrbitMultitask forgetWindow:nil];
    }
    [manager detachFromScene];
    manager.orbitContext=nil;
}
@end
void LCFloatingMenuRegisterWithOrbit(LCOrbitCore *core) {
    FMInstallOrientationHooks();
    [core registerModule:[LCFloatingMenuModule new]];
    [LCOrbitHostSettings installWithOpenSettings:^(UIWindowScene *scene) { [[FMManager shared] openSettingsInScene:scene]; }];
}
