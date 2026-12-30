#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <float.h>
#import "LCOrbit/Core/LCOrbitCore.h"
#import "LCOrbit/Core/LCOrbitStorage.h"
#import "LCOrbit/Core/LCOrbitUpdateBadge.h"
#import "LCOrbit/Core/LCOrbitUpdateSettingsVC.h"
#import "LCOrbit/Core/LCOrbitUpdateEngine.h"
#import "LCOrbit/Core/LCOrbitUpdateInstall.h"
#import "LCOrbit/Core/LCOrbitBackupZip.h"
#import "LCOrbit/Core/LCOrbitPetBeadView.h"
#import "LCOrbit/Core/LCOrbitAppDetailVC.h"
#import "LCOrbit/Core/LCOrbitGuestService.h"
#import "LCOrbit/Core/LCOrbitMultitask.h"
#import "LCOrbit/Core/LCOrbitTaskSwitcher.h"
#import "LCOrbit/Core/LCOrbitHost.h"
#import "LCOrbit/Core/LCOrbitGitHub.h"
#import "LCOrbit/Core/LCOrbitPluginUpdater.h"
#import "LCOrbit/Core/LCOrbitTweakCenter.h"
#import "LCOrbit/Core/LCOrbitTweakCenterViews.h"
#import "LCOrbit/Core/LCOrbitSharedTweaksViewController.h"
#import "LCOrbit/Core/LCOrbitTweakSync.h"
#import "LCOrbit/SDK/LCOrbitModule.h"

// Only host/task/presentation boundaries are fixtures; layout and menu actions
// below execute the real LCFloatingMenu and Core linked into this simulator app.
@interface FMManager : NSObject
+ (instancetype)shared;
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UIView *overlayView;
@property(nonatomic,strong) LCOrbitContext *orbitContext;
@property(nonatomic,strong) UIButton *orb;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIView *orbPreviewHost;
@property(nonatomic,strong) UIView *dimensionsPreview;
@property(nonatomic,strong) UIWindow *settingsWindow;
@property(nonatomic,strong) UINavigationController *settingsNavigation;
@property(nonatomic,strong) NSArray *apps;
@property(nonatomic,copy) NSString *page;
@property(nonatomic,assign) CGFloat orbY;
@property(nonatomic,assign) BOOL left;
@property(nonatomic,assign) BOOL isOpen;
@property(nonatomic,weak) UIScrollView *appsScroll;
@property(nonatomic,assign) CGFloat appsScrollOffset;
- (NSArray<NSDictionary *> *)orderedAppsForMenu;
- (void)rememberCurrentApp;
- (void)loadAppsScroll;
- (void)persistAppsScroll;
- (void)draw;
- (void)drawOrb;
- (void)hold:(UILongPressGestureRecognizer *)gesture;
- (void)managePage:(UIStackView *)stack;
- (void)toggle;
- (void)completeDrawerMorphNow;
- (void)buildPanel;
- (void)scrubMeasure;
- (NSInteger)scrubIndexAtLensY:(CGFloat)y;
- (void)applyMorphProgress:(CGFloat)progress;
- (void)morphFrame:(CADisplayLink *)link;
- (void)morphDrawerOpen:(BOOL)open;
- (void)refreshSystemAppearance;
- (void)refreshAppsContent;
- (void)populateSettingsCategory:(NSString *)category stack:(UIStackView *)stack;
- (void)multitaskModeChanged:(UISegmentedControl *)control;
- (void)multitaskPresentationChanged:(UISegmentedControl *)control;
- (void)closeTaskFromButton:(UIControl *)sender;
- (void)closeMultitaskGuest;
- (void)automaticPiPChanged:(UISwitch *)control;
- (void)sortDrag:(UILongPressGestureRecognizer *)gesture;
- (void)pan:(UIPanGestureRecognizer *)gesture;
- (void)sliderChanged:(UISlider *)slider;
- (void)refreshOrbPreview;
- (void)themeColorChanged:(UIColorWell *)well;
- (void)resetDockSettings;
- (void)detachFromScene;
@end
@interface FMSettingsRootController : UIViewController
- (void)tryAutomaticUpdatePrompt;
- (void)checkForUpdates;
- (void)offerRestartAfterVerifiedUpdate;
- (void)rebuild;
@end
@interface FMSettingsSectionController : UIViewController
- (instancetype)initWithSection:(NSString *)key;
- (void)editGitHubCredentials;
- (void)verifyGitHubConnection;
- (void)clearGitHubCredentials;
- (void)rebuild;
@end
// The sidebar settings page; its controls are driven through the same actions a finger would.
@interface FMDockSettingsController : UIViewController
- (void)rebuild;
- (void)sliderChanged:(UISlider *)slider;
- (void)switchChanged:(UISwitch *)toggle;
- (void)segmentChanged:(UISegmentedControl *)control;
- (void)headerTapped:(UIControl *)header;
@end
@interface FMDockPreviewView : UIView
- (void)reload;
- (void)setOpen:(BOOL)open animated:(BOOL)animated;
@end
static FMManager *LifecycleFixtureManager;
@interface FMManager (DropletLifecycleFixture)
+ (instancetype)fixtureLifecycleShared;
@end
@implementation FMManager (DropletLifecycleFixture)
+ (instancetype)fixtureLifecycleShared { return LifecycleFixtureManager; }
@end
@interface NSUserDefaults (DrawerFixture) @end
@implementation NSUserDefaults (DrawerFixture)
+ (BOOL)isLiveProcess { return YES; } // Suppress injection bootstrap only.
@end
@interface LCOrbitTweakSync (PerPluginFixtureAPI)
+ (BOOL)automaticSyncEnabledForPlugin:(NSString *)name;
+ (BOOL)setAutomaticSyncEnabled:(BOOL)enabled forPlugin:(NSString *)name error:(NSError **)error;
@end
static NSArray *FixtureApps;
static BOOL FixtureCurrent, FixtureRunning=YES, FixtureHost=YES;
static CGFloat FixtureWidth=667;
static NSUInteger CloseCount, PositionWrites;
static NSUInteger PreferenceReads;
static NSUInteger InstalledAppScans,MainThreadAppScans,DrawerBuilds,DropletOutlineUpdates;
static NSUInteger AdaptivePresentations;
static NSUInteger AdaptiveOpenHaptics;
static CGFloat AdaptiveHapticIntensity;
static BOOL RejectAdaptiveEntry;
@interface UIImpactFeedbackGenerator (AdaptiveOpenHapticFixture)
- (void)fixtureAdaptiveImpactOccurredWithIntensity:(CGFloat)intensity;
@end
@implementation UIImpactFeedbackGenerator (AdaptiveOpenHapticFixture)
- (void)fixtureAdaptiveImpactOccurredWithIntensity:(CGFloat)intensity {
    AdaptiveOpenHaptics++;
    AdaptiveHapticIntensity=intensity;
}
@end
static NSArray *AdaptiveApps;
static void (^AdaptiveLaunch)(NSDictionary *);
static LCOrbitTaskDockIconProvider AdaptiveIconProvider;
static CGFloat AdaptiveIconSize;
@interface LCOrbitTaskSwitcher (DrawerEntryFixture)
+ (BOOL)fixturePresentInScene:(UIWindowScene *)scene apps:(NSArray *)apps dockIconSize:(CGFloat)size iconProvider:(LCOrbitTaskDockIconProvider)provider launchHandler:(void (^)(NSDictionary *))handler error:(NSError **)error;
@end
@implementation LCOrbitTaskSwitcher (DrawerEntryFixture)
+ (BOOL)fixturePresentInScene:(UIWindowScene *)scene apps:(NSArray *)apps dockIconSize:(CGFloat)size iconProvider:(LCOrbitTaskDockIconProvider)provider launchHandler:(void (^)(NSDictionary *))handler error:(NSError **)error {
    AdaptivePresentations++;
    if(RejectAdaptiveEntry) {
        if(error) *error=[NSError errorWithDomain:@"DrawerAdaptiveFixture" code:20
            userInfo:@{NSLocalizedDescriptionKey:@"Synthetic adaptive switcher failure"}];
        return NO;
    }
    AdaptiveApps=[apps copy];
    AdaptiveIconSize=size;
    AdaptiveIconProvider=[provider copy];
    AdaptiveLaunch=[handler copy];
    return YES;
}
@end
static NSMutableDictionary *AutoPiPStates;
static NSDictionary *LastAutoPiPTarget;
static BOOL RejectAutoPiP;
static BOOL RejectPresentation;
static UIAlertController *CapturedAlert;
static NSUInteger UpdatePromptPresentations,DownloadResumes,UpdateInstalls,UpdateRestartAttempts;
static BOOL RejectUpdateSkipSave;
static NSURLRequest *DownloadRequest;
static void (^DownloadCompletion)(NSData *,NSURLResponse *,NSError *);
static void (^DownloadProgress)(int64_t,int64_t);
static NSString *InstalledUpdateDigest;
static NSMutableDictionary *PluginAutoStates;
static NSString *LastPluginAutoName;
static NSUInteger PluginAutoSyncCalls,PluginAutoWrites;
static BOOL RejectPluginAutoSave;
@interface LCOrbitTweakSync (PluginManagementFixture) @end
@implementation LCOrbitTweakSync (PluginManagementFixture)
+ (NSArray *)fixturePluginInventory {
    return @[@{@"name":@"Local-A.dylib",@"private":@YES,@"shared":@YES,@"loaded":@YES,@"matches":@YES,@"canShare":@YES,@"canUnshare":@YES},
        @{@"name":@"Shared-Only.dylib",@"private":@NO,@"shared":@YES,@"loaded":@NO,@"canShare":@NO,@"canUnshare":@YES}];
}
+ (BOOL)fixtureAutomaticSyncEnabledForPlugin:(NSString *)name { return [PluginAutoStates[name] boolValue]; }
+ (BOOL)fixtureSetAutomaticSyncEnabled:(BOOL)enabled forPlugin:(NSString *)name error:(NSError **)error {
    PluginAutoWrites++;
    if(RejectPluginAutoSave) {
        if(error) *error=[NSError errorWithDomain:@"DrawerFixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Fixture plugin write rejected"}];
        return NO;
    }
    PluginAutoStates[name]=@(enabled);LastPluginAutoName=[name copy];return YES;
}
+ (NSString *)fixtureSyncAutomaticallyIfNeeded {
    @synchronized(self) { PluginAutoSyncCalls++; }
    return @"Fixture plugin synced";
}
@end
@interface LCOrbitTweakCenter (PluginManagementFixture) @end
@implementation LCOrbitTweakCenter (PluginManagementFixture)
+ (NSDictionary *)fixturePluginInfo:(NSString *)name shared:(BOOL)shared {
    BOOL exists=shared || [name isEqualToString:@"Local-A.dylib"];
    return @{@"exists":@(exists),@"enabled":@YES,@"size":@1234,@"date":NSDate.distantPast,@"path":@"/fixture/plugin.dylib"};
}
@end
static NSString *GitHubAccount;
static BOOL GitHubHasToken;
static NSUInteger GitHubCredentialReads,GitHubRequests,GitHubSaves,GitHubClears;
static BOOL GitHubSavedEmptyToken;
static NSString *GitHubRequestedURL;
static NSMutableArray *GitHubCompletions;
@interface LCOrbitGitHub (DrawerDownloadFixture)
+ (void)fixtureDownloadReleaseAsset:(NSURL *)url progress:(void (^)(int64_t,int64_t))progress
                       completion:(void (^)(NSData *,NSHTTPURLResponse *,NSError *))completion;
@end
@implementation LCOrbitGitHub (DrawerDownloadFixture)
+ (void)fixtureDownloadReleaseAsset:(NSURL *)url progress:(void (^)(int64_t,int64_t))progress
                       completion:(void (^)(NSData *,NSHTTPURLResponse *,NSError *))completion {
    DownloadResumes++;
    DownloadRequest=[NSURLRequest requestWithURL:url];
    DownloadProgress=[progress copy];DownloadCompletion=(id)[completion copy];
}
@end
@interface LCOrbitPluginUpdater (DrawerUpdateFixture) @end
@implementation LCOrbitPluginUpdater (DrawerUpdateFixture)
+ (BOOL)fixtureInstallDownloadedPlugin:(NSData *)binary expectedSHA256:(NSString *)digest error:(NSError **)error {
    UpdateInstalls++;InstalledUpdateDigest=digest;return YES;
}
+ (void)fixtureInstallDownloadedPluginAndSign:(NSData *)binary expectedSHA256:(NSString *)digest
                                   completion:(void (^)(BOOL,NSError *))completion {
    UpdateInstalls++;InstalledUpdateDigest=digest;
    if(completion) completion(YES,nil);
}
+ (BOOL)fixtureRestartHostAfterSignedUpdate:(NSError **)error {
    UpdateRestartAttempts++;
    return YES;
}
@end
@interface LCOrbitStorage (DrawerUpdateFixture) @end
@implementation LCOrbitStorage (DrawerUpdateFixture)
+ (NSError *)fixtureLastError {
    if(RejectUpdateSkipSave) return [NSError errorWithDomain:@"DrawerFixture" code:1
        userInfo:@{NSLocalizedDescriptionKey:@"Fixture skip write failed"}];
    return [self fixtureLastError];
}
@end
@interface LCOrbitGitHub (DrawerFixture) @end
@implementation LCOrbitGitHub (DrawerFixture)
+ (NSString *)fixtureAccountWithError:(NSError **)error { GitHubCredentialReads++;return GitHubAccount; }
+ (BOOL)fixtureHasTokenWithError:(NSError **)error { GitHubCredentialReads++;return GitHubHasToken; }
+ (BOOL)fixtureSaveAccount:(NSString *)account token:(NSString *)token error:(NSError **)error {
    GitHubSaves++;GitHubAccount=[account copy];GitHubSavedEmptyToken=token.length==0;
    if(token.length) GitHubHasToken=YES;return YES;
}
+ (BOOL)fixtureClearCredentialsWithError:(NSError **)error {
    GitHubClears++;GitHubAccount=nil;GitHubHasToken=NO;return YES;
}
+ (NSMutableURLRequest *)fixtureRequestForURL:(NSURL *)url timeout:(NSTimeInterval)timeout error:(NSError **)error {
    GitHubRequestedURL=url.absoluteString;return [NSMutableURLRequest requestWithURL:url];
}
+ (void)fixturePerformRequest:(NSURLRequest *)request completion:(void (^)(NSData *,NSHTTPURLResponse *,NSError *))completion {
    GitHubRequests++;[GitHubCompletions addObject:[completion copy]];
}
@end
static NSMutableArray *Results;
static NSMutableArray *Managers;
static NSString *EvidencePath;
static void SwapClass(Class c,SEL a,SEL b) { method_exchangeImplementations(class_getClassMethod(c,a),class_getClassMethod(c,b)); }
static void SwapInstance(Class c,SEL a,SEL b) { method_exchangeImplementations(class_getInstanceMethod(c,a),class_getInstanceMethod(c,b)); }
@interface LCOrbitGuestService (DrawerFixture) @end
@implementation LCOrbitGuestService (DrawerFixture)
+ (NSArray *)fixtureApps { if(NSThread.isMainThread){InstalledAppScans++;MainThreadAppScans++;}return FixtureApps; }
+ (BOOL)fixtureCurrent:(NSDictionary *)app { return FixtureCurrent && [app[@"identity"] isEqual:FixtureApps.firstObject[@"identity"]]; }
@end
@interface LCOrbitMultitask (DrawerFixture) @end
@implementation LCOrbitMultitask (DrawerFixture)
+ (BOOL)fixtureRunning:(NSDictionary *)app { return FixtureRunning && [app[@"identity"] isEqual:FixtureApps.firstObject[@"identity"]]; }
+ (BOOL)fixtureEnabled { return YES; }
+ (BOOL)fixtureSetTaskSwitcherPresentation:(NSInteger)presentation error:(NSError **)error {
    if(RejectPresentation) {
        if(error)*error=[NSError errorWithDomain:@"DrawerFixture" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Presentation write rejected"}];
        return NO;
    }
    [[LCOrbitStorage preferences] setInteger:presentation forKey:@"LCFloatingMenu.taskSwitcherPresentation"];return YES;
}
+ (BOOL)fixtureCurrent:(NSDictionary *)app { return FixtureCurrent && [app[@"identity"] isEqual:FixtureApps.firstObject[@"identity"]]; }
+ (BOOL)fixtureClose:(NSDictionary *)app error:(NSError **)error { CloseCount++;return YES; }
+ (BOOL)fixtureAutoPiP:(NSDictionary *)app { return [AutoPiPStates[app[@"identity"]] boolValue]; }
+ (BOOL)fixtureSetAutoPiP:(BOOL)enabled forGuest:(NSDictionary *)app error:(NSError **)error {
    if(RejectAutoPiP) {
        if(error) *error=[NSError errorWithDomain:@"DrawerFixture" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"Fixture configuration write rejected"}];
        return NO;
    }
    LastAutoPiPTarget=app;AutoPiPStates[app[@"identity"]]=@(enabled);return YES;
}
@end
@interface LCOrbitHost (DrawerFixture) @end
@implementation LCOrbitHost (DrawerFixture)
+ (BOOL)fixtureHost { return FixtureHost; }
@end
@interface LCOrbitPreferences (DrawerFixture) @end
@implementation LCOrbitPreferences (DrawerFixture)
- (id)fixtureObjectForKey:(NSString *)key {
    PreferenceReads++;
    return [self fixtureObjectForKey:key];
}
- (NSDictionary *)fixtureDictionaryRepresentation {
    PreferenceReads++;
    return [self fixtureDictionaryRepresentation];
}
- (void)fixtureSetObject:(id)object forKey:(NSString *)key {
    if([@[@"LCFloatingMenu.orbY",@"LCFloatingMenu.onLeft"] containsObject:key]) PositionWrites++;
    if(RejectUpdateSkipSave && [key isEqualToString:@"LCFloatingMenu.skippedUpdateVersion"]) return;
    [self fixtureSetObject:object forKey:key];
}
@end
@interface FMManager (DrawerBuildFixture) @end
@implementation FMManager (DrawerBuildFixture)
- (void)fixtureBuildPanel { DrawerBuilds++;[self fixtureBuildPanel]; }
- (void)fixtureApplyDropletPull:(CGFloat)pull offsetY:(CGFloat)offsetY {
    DropletOutlineUpdates++;[self fixtureApplyDropletPull:pull offsetY:offsetY];
}
@end
@interface UIViewController (DrawerFixture) @end
@implementation UIViewController (DrawerFixture)
- (void)fixturePresent:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if([controller isKindOfClass:UIAlertController.class]) {
        CapturedAlert=(UIAlertController *)controller;
        for(UIAlertAction *action in CapturedAlert.actions) if([action.title isEqualToString:@"下载更新"]) UpdatePromptPresentations++;
        if(completion) completion();return;
    }
    [self fixturePresent:controller animated:animated completion:completion];
}
@end
@interface GeometryWindow : UIWindow
@property(nonatomic,assign) CGSize fixtureSize;
@property(nonatomic,assign) UIEdgeInsets fixtureInsets;
@end
@implementation GeometryWindow
- (CGRect)bounds { return (CGRect){CGPointZero,self.fixtureSize}; }
- (UIEdgeInsets)safeAreaInsets { return self.fixtureInsets; }
@end
@interface FixturePan : UIPanGestureRecognizer
@property(nonatomic,assign) UIGestureRecognizerState fixtureState;
@property(nonatomic,assign) CGPoint fixturePoint;
@property(nonatomic,assign) CGPoint fixtureTranslation;
@property(nonatomic,assign) CGPoint fixtureVelocity;
@end
@implementation FixturePan
- (UIGestureRecognizerState)state { return self.fixtureState; }
- (CGPoint)locationInView:(UIView *)view { return self.fixturePoint; }
- (CGPoint)translationInView:(UIView *)view { return self.fixtureTranslation; }
- (CGPoint)velocityInView:(UIView *)view { return self.fixtureVelocity; }
@end
@interface FixtureLongPress : UILongPressGestureRecognizer
@property(nonatomic,assign) UIGestureRecognizerState fixtureState;
@property(nonatomic,assign) CGPoint fixturePoint;
@end
@implementation FixtureLongPress
- (UIGestureRecognizerState)state { return self.fixtureState; }
- (CGPoint)locationInView:(UIView *)view { return self.fixturePoint; }
@end
static NSArray<UIView *> *Views(UIView *root) {
    NSMutableArray *found=[NSMutableArray array];if(root)[found addObject:root];
    for(UIView *v in root.subviews) [found addObjectsFromArray:Views(v)];return found;
}
static NSArray<UIControl *> *Actions(FMManager *m,NSString *action) {
    NSMutableArray *found=[NSMutableArray array];
    for(UIView *v in Views(m.panel)) if([v isKindOfClass:UIControl.class] && [[(UIControl *)v actionsForTarget:m forControlEvent:UIControlEventTouchUpInside] containsObject:action]) [found addObject:v];
    return found;
}
static void Check(NSString *name,BOOL passed,id details) {
    [Results addObject:@{@"name":name,@"passed":@(passed),@"details":details?:@{}}];
    NSLog(@"%@ %@ %@",passed?@"PASS":@"FAIL",name,details?:@"");
}
static void InvokeAlertAction(UIAlertController *alert,NSString *title) {
    for(UIAlertAction *action in alert.actions) if([action.title isEqualToString:title]) {
        void (^handler)(UIAlertAction *)=[action valueForKey:@"handler"];
        if(handler) handler(action);return;
    }
}
static void CompleteGitHub(NSString *login,NSInteger status) {
    if(!GitHubCompletions.count) return;
    void (^completion)(NSData *,NSHTTPURLResponse *,NSError *)=GitHubCompletions.firstObject;
    [GitHubCompletions removeObjectAtIndex:0];
    NSData *data=[NSJSONSerialization dataWithJSONObject:login?@{@"login":login}:@{} options:0 error:nil];
    NSHTTPURLResponse *response=[[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://api.github.com/user"]
        statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:@{}];
    completion(data,response,nil);
}
static NSDictionary *UpdateRelease(NSString *version) {
    return @{@"version":version,@"commit":@"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        @"downloadURL":@"https://github.com/dompling/LC-SS-widget-export/releases/download/fm-latest/LCFloatingMenu.dylib",
        @"sha256":@"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        @"notes":@"更新说明：改善设置中的更新提醒。"};
}
static void AttemptAutomaticUpdate(FMSettingsRootController *root) {
    if([root respondsToSelector:@selector(tryAutomaticUpdatePrompt)]) [root tryAutomaticUpdatePrompt];
}
static void NotifyUpdate(NSDictionary *release) {
    [NSUserDefaults.standardUserDefaults setObject:release forKey:@"LCFloatingMenu.updateIndicator.release"];
    [NSNotificationCenter.defaultCenter postNotificationName:@"LCFloatingMenuUpdateReleaseAvailable" object:nil];
}
static void CompleteUpdateJSON(NSDictionary *json) {
    if(!GitHubCompletions.count) return;
    void (^completion)(NSData *,NSHTTPURLResponse *,NSError *)=GitHubCompletions.lastObject;
    [GitHubCompletions removeLastObject];
    completion([NSJSONSerialization dataWithJSONObject:json options:0 error:nil],
        [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://api.github.com/repos/dompling/LC-SS-widget-export/releases/tags/fm-latest"]
        statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{}],nil);
}
static void CompleteUpdateRequest(NSString *version) {
    NSDictionary *release=UpdateRelease(version);
    NSString *body=[NSString stringWithFormat:@"FM_VERSION=%@\nFM_COMMIT=%@\n\n%@",version,release[@"commit"],release[@"notes"]];
    NSDictionary *json=@{@"body":body,@"assets":@[@{@"name":@"LCFloatingMenu.dylib",@"digest":release[@"sha256"],
        @"browser_download_url":release[@"downloadURL"]}]};
    CompleteUpdateJSON(json);
}
static void SetUpdateRoot(UINavigationController *nav,UIViewController *root,UIWindow *window) {
    [nav setViewControllers:@[root] animated:NO];
    [root loadViewIfNeeded];[window layoutIfNeeded];[nav.view layoutIfNeeded];[root.view layoutIfNeeded];
}
static void RunPluginManagementTests(void) {
    PluginAutoStates=[NSMutableDictionary dictionary];PluginAutoSyncCalls=0;PluginAutoWrites=0;
    UIColor *background=UIColor.systemBackgroundColor,*surface=UIColor.secondarySystemGroupedBackgroundColor;
    LCOrbitSharedTweaksViewController *manager=[[LCOrbitSharedTweaksViewController alloc]
        initWithBackground:background surface:surface text:UIColor.labelColor secondary:UIColor.secondaryLabelColor accent:UIColor.systemBlueColor];
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:manager];
    UIWindow *window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.rootViewController=nav;window.hidden=NO;[window layoutIfNeeded];[manager loadViewIfNeeded];
    UITableView *inventory=[manager valueForKey:@"table"];
    id<UITableViewDataSource> listData=inventory.dataSource;
    UITableViewCell *assignment=[listData tableView:inventory cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    Check(@"plugin-manager-global-auto-switch-removed",[listData tableView:inventory numberOfRowsInSection:0]==1 &&
          ![assignment.accessoryView isKindOfClass:UISwitch.class] && [assignment.textLabel.text isEqual:@"按 App 分配插件"],nil);
    UIViewController *details=[LCOrbitTweakCenterViews pluginDetailsForName:@"Local-A.dylib"
        background:background surface:surface text:UIColor.labelColor secondary:UIColor.secondaryLabelColor accent:UIColor.systemBlueColor];
    SetUpdateRoot(nav,details,window);
    UITableView *table=[details valueForKey:@"table"];
    id<UITableViewDataSource> data=table.dataSource;
    BOOL backupsRemoved=details.navigationItem.rightBarButtonItems.count==0;
    for(NSInteger section=0;section<[data numberOfSectionsInTableView:table];section++) {
        NSString *heading=[data tableView:table titleForHeaderInSection:section];
        backupsRemoved &= ![heading containsString:@"备份"];
        for(NSInteger row=0;row<[data tableView:table numberOfRowsInSection:section];row++) {
            UITableViewCell *cell=[data tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];
            backupsRemoved &= ![cell.textLabel.text containsString:@"备份"] && ![cell.textLabel.text containsString:@"恢复"];
        }
    }
    Check(@"plugin-detail-backup-restore-clear-ui-removed",backupsRemoved,nil);
    UITableViewCell *autoCell=[data tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    UISwitch *toggle=[autoCell.accessoryView isKindOfClass:UISwitch.class]?(UISwitch *)autoCell.accessoryView:nil;
    Check(@"plugin-detail-local-auto-sharing-switch",toggle && toggle.enabled && !toggle.on &&
          [autoCell.textLabel.text containsString:@"自动共享"],nil);
    UIViewController *shared=[LCOrbitTweakCenterViews pluginDetailsForName:@"Shared-Only.dylib"
        background:background surface:surface text:UIColor.labelColor secondary:UIColor.secondaryLabelColor accent:UIColor.systemBlueColor];
    [shared loadViewIfNeeded];UITableView *sharedTable=[shared valueForKey:@"table"];
    UITableViewCell *sharedAuto=[sharedTable.dataSource tableView:sharedTable cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    UISwitch *sharedToggle=[sharedAuto.accessoryView isKindOfClass:UISwitch.class]?(UISwitch *)sharedAuto.accessoryView:nil;
    Check(@"plugin-detail-shared-only-cannot-enable-auto-sharing",sharedToggle && !sharedToggle.enabled && !sharedToggle.on,nil);
    SEL changed=NSSelectorFromString(@"automaticSyncChanged:");
    if([details respondsToSelector:changed]) {
        RejectPluginAutoSave=YES;toggle.on=YES;CapturedAlert=nil;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        Check(@"plugin-detail-auto-save-failure-rolls-back",!toggle.on && [CapturedAlert.title isEqual:@"配置未保存"],nil);
        RejectPluginAutoSave=NO;CapturedAlert=nil;toggle.on=YES;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        NSUInteger writes=PluginAutoWrites;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        Check(@"plugin-detail-auto-toggle-targets-one-plugin-and-debounces",[LastPluginAutoName isEqual:@"Local-A.dylib"] &&
              [PluginAutoStates[@"Local-A.dylib"] boolValue] && ![PluginAutoStates[@"Shared-Only.dylib"] boolValue] && PluginAutoWrites==writes,nil);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,.2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            Check(@"plugin-detail-enabling-immediately-syncs",PluginAutoSyncCalls==1,nil);
            UITableViewCell *refreshed=[data tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
            UISwitch *active=(UISwitch *)refreshed.accessoryView;
            active.on=NO;CapturedAlert=nil;[active sendActionsForControlEvents:UIControlEventValueChanged];
            Check(@"plugin-detail-disabling-keeps-shared-copy-without-sync",![PluginAutoStates[@"Local-A.dylib"] boolValue] && PluginAutoSyncCalls==1 &&
                  [[LCOrbitTweakCenter pluginInfo:@"Local-A.dylib" shared:YES][@"exists"] boolValue],nil);
            FixtureHost=NO;NSUInteger guestWrites=PluginAutoWrites;active.on=YES;
            [active sendActionsForControlEvents:UIControlEventValueChanged];
            Check(@"plugin-detail-guest-cannot-change-auto-sharing",PluginAutoWrites==guestWrites && !active.on,nil);
            FixtureHost=YES;window.hidden=YES;window.rootViewController=nil;
        });
    } else {window.hidden=YES;window.rootViewController=nil;}
}
static void RunUpdatePromptTests(void) {
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    [prefs setObject:nil forKey:@"LCFloatingMenu.skippedUpdateVersion"];
    [NSUserDefaults.standardUserDefaults setObject:UpdateRelease(@"9.0.8") forKey:@"LCFloatingMenu.updateIndicator.release"];
    CapturedAlert=nil;UpdatePromptPresentations=0;GitHubCompletions=[NSMutableArray array];
    FMSettingsRootController *root=[FMSettingsRootController new];
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:root];
    UIWindow *window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.rootViewController=nav;window.hidden=NO;[window layoutIfNeeded];[root loadViewIfNeeded];
    AttemptAutomaticUpdate(root);
    NSArray *buttons=[CapturedAlert.actions valueForKey:@"title"];
    Check(@"update-auto-prompt-has-notes-and-two-actions",[CapturedAlert.title containsString:@"9.0.8"] &&
          [CapturedAlert.message containsString:@"改善设置中的更新提醒"] &&
          [buttons isEqual:@[@"跳过此版本",@"下载更新"]],nil);
    NSUInteger offered=UpdatePromptPresentations;
    AttemptAutomaticUpdate(root);NotifyUpdate(UpdateRelease(@"9.0.8"));
    Check(@"update-auto-same-version-once-per-controller",offered==1 && UpdatePromptPresentations==offered,nil);
    InvokeAlertAction(CapturedAlert,@"跳过此版本");
    Check(@"update-skip-persists-exact-version",[[prefs objectForKey:@"LCFloatingMenu.skippedUpdateVersion"] isEqual:@"9.0.8"],nil);
    CapturedAlert=nil;
    FMSettingsRootController *reopened=[FMSettingsRootController new];
    SetUpdateRoot(nav,reopened,window);AttemptAutomaticUpdate(reopened);
    Check(@"update-skipped-version-suppressed-after-reopen",!CapturedAlert,nil);
    [reopened checkForUpdates];CompleteUpdateRequest(@"9.0.8");
    dispatch_async(dispatch_get_main_queue(),^{
        Check(@"update-manual-check-ignores-skipped-version",[CapturedAlert.title containsString:@"9.0.8"] &&
              [[CapturedAlert.actions valueForKey:@"title"] containsObject:@"下载更新"],
              @{@"hasWindow":@(reopened.view.window!=nil),@"isTop":@(nav.topViewController==reopened),
                @"hidden":@(window.hidden),@"checking":[reopened valueForKey:@"checkingUpdate"],
                @"pendingRequests":@(GitHubCompletions.count),@"title":CapturedAlert.title?:@""});
        CapturedAlert=nil;NotifyUpdate(UpdateRelease(@"9.0.9"));AttemptAutomaticUpdate(reopened);
        Check(@"update-new-version-still-offered",[CapturedAlert.title containsString:@"9.0.9"],nil);
        RejectUpdateSkipSave=YES;InvokeAlertAction(CapturedAlert,@"跳过此版本");RejectUpdateSkipSave=NO;
        Check(@"update-failed-skip-reports-error",[CapturedAlert.title isEqual:@"跳过未保存"],nil);
        Check(@"update-failed-skip-not-persisted",[[prefs objectForKey:@"LCFloatingMenu.skippedUpdateVersion"] isEqual:@"9.0.8"],nil);
        CapturedAlert=nil;
        UIViewController *child=[UIViewController new];[nav pushViewController:child animated:NO];
        NotifyUpdate(UpdateRelease(@"9.0.10"));AttemptAutomaticUpdate(reopened);
        Check(@"update-notification-does-not-interrupt-child-page",!CapturedAlert,nil);
        [nav popViewControllerAnimated:NO];[window layoutIfNeeded];[nav.view layoutIfNeeded];AttemptAutomaticUpdate(reopened);
        Check(@"update-return-to-root-offers-late-version",[CapturedAlert.title containsString:@"9.0.10"],nil);
        CapturedAlert=nil;window.hidden=YES;
        NotifyUpdate(UpdateRelease(@"9.0.11"));AttemptAutomaticUpdate(reopened);
        Check(@"update-hidden-window-does-not-prompt",!CapturedAlert,nil);
        window.hidden=NO;
        FixtureHost=NO;AttemptAutomaticUpdate(reopened);
        Check(@"update-guest-does-not-auto-prompt",!CapturedAlert,nil);
        FixtureHost=YES;
        AttemptAutomaticUpdate(reopened);UIAlertController *downloadAlert=CapturedAlert;
        NSUInteger downloadsBefore=DownloadResumes;
        InvokeAlertAction(downloadAlert,@"下载更新");InvokeAlertAction(downloadAlert,@"下载更新");
        Check(@"update-download-action-starts-once-without-second-confirmation",DownloadResumes==downloadsBefore+1 &&
              [DownloadRequest.URL.absoluteString isEqual:UpdateRelease(@"9.0.11")[@"downloadURL"]] &&
              ![DownloadRequest valueForHTTPHeaderField:@"Authorization"],nil);
        UIAlertController *progressAlert=[reopened respondsToSelector:NSSelectorFromString(@"updateDownloadAlert")]?
            [reopened valueForKey:@"updateDownloadAlert"]:nil;
        Check(@"update-download-displays-progress-alert",[progressAlert.title isEqual:@"下载插件"],nil);
        if(DownloadProgress) DownloadProgress(512*1024,1024*1024);
        dispatch_async(dispatch_get_main_queue(),^{
        Check(@"update-download-displays-percentage-and-size",[progressAlert.message containsString:@"50%"] &&
              [progressAlert.message containsString:@"/"],progressAlert.message);
        if(DownloadProgress) DownloadProgress(768*1024,NSURLResponseUnknownLength);
        dispatch_async(dispatch_get_main_queue(),^{
        Check(@"update-download-unknown-total-displays-received-size",[progressAlert.message containsString:@"已下载"] &&
              ![progressAlert.message containsString:@"%"],progressAlert.message);
        CapturedAlert=nil;
        if(DownloadCompletion) {
            void (^completion)(NSData *,NSURLResponse *,NSError *)=DownloadCompletion;DownloadCompletion=nil;
            completion([@"fixture-binary" dataUsingEncoding:NSUTF8StringEncoding],
                [[NSHTTPURLResponse alloc] initWithURL:DownloadRequest.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{}],nil);
        }
        dispatch_async(dispatch_get_main_queue(),^{
            Check(@"update-download-uses-signed-digest-install-boundary",UpdateInstalls==1 &&
                  [InstalledUpdateDigest isEqual:UpdateRelease(@"9.0.11")[@"sha256"]],nil);
            Check(@"update-download-clears-progress-before-result",[reopened valueForKey:@"updateDownloadAlert"]==nil &&
                  ![[reopened valueForKey:@"checkingUpdate"] boolValue] &&
                  [CapturedAlert.title isEqual:@"更新成功"] && [CapturedAlert.message containsString:@"自动重启"],CapturedAlert.title);
            Check(@"update-install-offers-cancellable-auto-restart",
                  [[CapturedAlert.actions valueForKey:@"title"] isEqual:@[@"稍后重启",@"立即重启"]] &&
                  UpdateRestartAttempts==0,nil);
            InvokeAlertAction(CapturedAlert,@"稍后重启");
            Check(@"update-user-can-defer-restart",UpdateRestartAttempts==0,nil);
            CapturedAlert=nil;
            [reopened offerRestartAfterVerifiedUpdate];
            InvokeAlertAction(CapturedAlert,@"立即重启");
            Check(@"update-restart-now-uses-verified-host-launcher-once",UpdateRestartAttempts==1,nil);
            CapturedAlert=nil;
            // No metadata: fetch once, leave the root before completion. The
            // late result is cacheable but cannot take over a child page.
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"LCFloatingMenu.updateIndicator.release"];
            NSUInteger before=GitHubRequests;
            FMSettingsRootController *late=[FMSettingsRootController new];
            SetUpdateRoot(nav,late,window);CapturedAlert=nil;
            AttemptAutomaticUpdate(late);AttemptAutomaticUpdate(late);
            Check(@"update-missing-metadata-fetches-once-per-controller",GitHubRequests==before+1,nil);
            [nav pushViewController:[UIViewController new] animated:NO];CompleteUpdateRequest(@"9.0.12");
            dispatch_async(dispatch_get_main_queue(),^{
                NSDictionary *cached=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                Check(@"update-late-response-caches-without-presenting",!CapturedAlert && [cached[@"version"] isEqual:@"9.0.12"],nil);
                [NSUserDefaults.standardUserDefaults removeObjectForKey:@"LCFloatingMenu.updateIndicator.release"];
                FMSettingsRootController *notesRoot=[FMSettingsRootController new];
                SetUpdateRoot(nav,notesRoot,window);AttemptAutomaticUpdate(notesRoot);
                NSDictionary *metadata=UpdateRelease(@"9.0.13");
                CompleteUpdateJSON(@{@"body":[NSString stringWithFormat:@"FM_VERSION=9.0.13\nFM_COMMIT=%@\nFM_TAG=fm-latest",metadata[@"commit"]],
                    @"assets":@[@{@"name":@"LCFloatingMenu.dylib",@"digest":metadata[@"sha256"],@"browser_download_url":metadata[@"downloadURL"]}]});
                dispatch_async(dispatch_get_main_queue(),^{
                    Check(@"update-metadata-only-fetches-version-tag-notes",[GitHubRequestedURL hasSuffix:@"/releases/tags/9.0.13"] && GitHubCompletions.count>0,nil);
                    CompleteUpdateJSON(@{@"tag_name":@"9.0.13",@"body":@"# 独立版本说明\n这里是正式更新说明。"});
                    dispatch_async(dispatch_get_main_queue(),^{
                        NSDictionary *enriched=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                        Check(@"update-version-tag-enriches-prompt-and-cache",[CapturedAlert.message containsString:@"正式更新说明"] &&
                              [enriched[@"notes"] containsString:@"正式更新说明"],nil);
                        // Two real checks finish out of order: the older
                        // result must not rewind cache or visible prompts.
                        [notesRoot checkForUpdates];
                        FMSettingsRootController *fast=[FMSettingsRootController new];
                        SetUpdateRoot(nav,fast,window);[fast checkForUpdates];
                        CapturedAlert=nil;CompleteUpdateRequest(@"9.0.21");CompleteUpdateRequest(@"9.0.20");
                        dispatch_async(dispatch_get_main_queue(),^{
                            NSDictionary *newest=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                            Check(@"update-out-of-order-release-never-rewinds-cache-or-prompt",[newest[@"version"] isEqual:@"9.0.21"] &&
                                  ![CapturedAlert.title containsString:@"9.0.20"],nil);
                            // Same artifact with complete cached notes must
                            // survive a later metadata-only fallback result.
                            [fast checkForUpdates];
                            NSDictionary *same=UpdateRelease(@"9.0.21");
                            NSDictionary *(^metadataOnly)(NSString *)=^NSDictionary *(NSString *commit) {
                                return @{@"body":[NSString stringWithFormat:@"FM_VERSION=9.0.21\nFM_COMMIT=%@",commit],
                                    @"assets":@[@{@"name":@"LCFloatingMenu.dylib",@"digest":same[@"sha256"],@"browser_download_url":same[@"downloadURL"]}]};
                            };
                            CompleteUpdateJSON(metadataOnly(same[@"commit"]));
                            CompleteUpdateJSON(@{@"tag_name":@"wrong-version",@"body":@"不应使用的说明"});
                            dispatch_async(dispatch_get_main_queue(),^{
                                NSDictionary *preserved=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                                Check(@"update-same-artifact-notes-never-downgrade-to-fallback",[preserved[@"notes"] containsString:@"改善设置中的更新提醒"],nil);
                                // Even equal versions can refer to distinct
                                // artifacts. Keep the first accepted artifact;
                                // never pair its binary with another's notes.
                                [notesRoot checkForUpdates];[fast checkForUpdates];
                                NSString *newCommit=@"cccccccccccccccccccccccccccccccccccccccc";
                                NSString *newBody=[NSString stringWithFormat:@"FM_VERSION=9.0.22\nFM_COMMIT=%@\n新构建对应说明",newCommit];
                                NSDictionary *asset=@{@"name":@"LCFloatingMenu.dylib",@"digest":same[@"sha256"],@"browser_download_url":same[@"downloadURL"]};
                                CompleteUpdateJSON(@{@"body":newBody,@"assets":@[asset]});
                                NSString *oldBody=[NSString stringWithFormat:@"FM_VERSION=9.0.22\nFM_COMMIT=%@",same[@"commit"]];
                                CompleteUpdateJSON(@{@"body":oldBody,@"assets":@[asset]});
                                CompleteUpdateJSON(@{@"tag_name":@"9.0.22",@"body":@"旧构建迟到的说明"});
                                dispatch_async(dispatch_get_main_queue(),^{
                                    NSDictionary *artifact=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                                    Check(@"update-same-version-artifact-keeps-matched-notes",[artifact[@"commit"] isEqual:newCommit] &&
                                          [artifact[@"notes"] containsString:@"新构建对应说明"] && ![artifact[@"notes"] containsString:@"旧构建"],nil);
                                    [fast checkForUpdates];
                                    NSString *rebuilt=@"dddddddddddddddddddddddddddddddddddddddd";
                                    NSString *rebuiltDigest=@"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
                                    CompleteUpdateJSON(@{@"body":[NSString stringWithFormat:@"FM_VERSION=9.0.22\nFM_COMMIT=%@\n同版本重新构建说明",rebuilt],
                                        @"assets":@[@{@"name":@"LCFloatingMenu.dylib",@"digest":rebuiltDigest,@"browser_download_url":same[@"downloadURL"]}]});
                                    dispatch_async(dispatch_get_main_queue(),^{
                                        NSDictionary *latestArtifact=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"LCFloatingMenu.updateIndicator.release"];
                                        Check(@"update-new-check-can-accept-same-version-rebuild",[latestArtifact[@"commit"] isEqual:rebuilt] &&
                                              [latestArtifact[@"sha256"] isEqual:rebuiltDigest] && [latestArtifact[@"notes"] containsString:@"重新构建"],nil);
                                        window.hidden=YES;window.rootViewController=nil;
                                        [prefs setObject:nil forKey:@"LCFloatingMenu.skippedUpdateVersion"];
                                        RunPluginManagementTests();
                                    });
                                });
                            });
                        });
                    });
                });
            });
        });
        });
        });
    });
}
static CGRect Frame(UIView *v,FMManager *m) { return [v convertRect:v.bounds toView:m.overlayView]; }
static FMManager *Manager(BOOL compact,CGFloat scale,CGFloat height,UIEdgeInsets insets,BOOL left,BOOL opened,NSString *page) {
    LCOrbitPreferences *p=[LCOrbitStorage preferences];
    [p setObject:@(compact) forKey:@"LCFloatingMenu.compactMode"];
    [p setObject:@(scale) forKey:@"LCFloatingMenu.panelScale"];
    GeometryWindow *window=[[GeometryWindow alloc] initWithFrame:CGRectMake(0,0,FixtureWidth,height)];window.fixtureSize=CGSizeMake(FixtureWidth,height);window.fixtureInsets=insets;
    window.rootViewController=[UIViewController new];window.rootViewController.view.frame=window.bounds;
    FMManager *m=[FMManager new];m.window=window;m.overlayView=[[UIView alloc] initWithFrame:window.bounds];
    [window.rootViewController.view addSubview:m.overlayView];m.orbitContext=[LCOrbitContext new];m.orbY=.5;m.left=left;m.isOpen=opened;m.page=page;m.apps=FixtureApps;
    [m draw];[m.overlayView layoutIfNeeded];[m.panel layoutIfNeeded];[m.appsScroll layoutIfNeeded];[Managers addObject:m];return m;
}
static void Snapshot(FMManager *m,NSString *name) {
    UIGraphicsImageRenderer *r=[[UIGraphicsImageRenderer alloc] initWithSize:m.overlayView.bounds.size];
    UIImage *image=[r imageWithActions:^(UIGraphicsImageRendererContext *context){
        [[UIColor colorWithWhite:.16 alpha:1] setFill];UIRectFill(m.overlayView.bounds);
        [m.overlayView.layer renderInContext:context.CGContext];
    }];[UIImagePNGRepresentation(image) writeToFile:[EvidencePath stringByAppendingPathComponent:[name stringByAppendingString:@".png"]] atomically:YES];
}
// The sidebar page's controls are found by what they edit.
static NSString *DockKey(UIView *view) {
    if([view respondsToSelector:NSSelectorFromString(@"option")]) return [[view valueForKey:@"option"] objectForKey:@"key"];
    if([view respondsToSelector:NSSelectorFromString(@"key")]) return [view valueForKey:@"key"];
    return nil;
}
static UIView *DockControl(UIView *root,NSString *className,NSString *key) {
    for(UIView *view in Views(root)) if([view isKindOfClass:NSClassFromString(className)] && [DockKey(view) isEqual:key]) return view;
    return nil;
}
// The page hides a row by hiding the row, not the control inside it.
static BOOL ShownIn(UIView *view,UIView *root) {
    for(UIView *walk=view;walk && walk!=root;walk=walk.superview) if(walk.hidden || walk.alpha<.01) return NO;
    return YES;
}
static NSArray<NSString *> *ShownKeys(UIView *root,NSString *className) {
    NSMutableArray<NSString *> *keys=[NSMutableArray array];
    for(UIView *view in Views(root)) if([view isKindOfClass:NSClassFromString(className)] && ShownIn(view,root)) [keys addObject:DockKey(view)];
    return keys;
}
// The preview redraws at most every 50 ms and always ends on the last value; let it catch up.
static void Settle(UIView *view) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.12]];
    [view layoutIfNeeded];
}
static FMDockSettingsController *PresentDockPage(FMManager *manager,CGSize size) {
    GeometryWindow *window=[[GeometryWindow alloc] initWithFrame:(CGRect){CGPointZero,size}];
    window.fixtureSize=size;window.fixtureInsets=UIEdgeInsetsMake(0,0,21,0);
    UINavigationController *nav=[[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    window.rootViewController=nav;manager.settingsNavigation=nav;manager.settingsWindow=window;
    UIView *edge=[[UIView alloc] initWithFrame:window.bounds];[window addSubview:edge];manager.orbPreviewHost=edge;
    window.hidden=NO;
    FMDockSettingsController *page=[FMDockSettingsController new];
    [nav pushViewController:page animated:NO];
    [window layoutIfNeeded];[page.view layoutIfNeeded];[page.view layoutIfNeeded];
    return page;
}
static void RunShapePageTests(void) {
    FMManager *manager=[FMManager shared];
    UIWindow *oldWindow=manager.settingsWindow;
    UINavigationController *oldNavigation=manager.settingsNavigation;
    UIView *oldOrbHost=manager.orbPreviewHost,*oldDimensions=manager.dimensionsPreview;
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    id oldSide=[prefs objectForKey:@"LCFloatingMenu.onLeft"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.onLeft"];
    for(NSValue *size in @[[NSValue valueWithCGSize:CGSizeMake(320,320)],
                          [NSValue valueWithCGSize:CGSizeMake(375,667)],
                          [NSValue valueWithCGSize:CGSizeMake(844,390)]]) {
        CGSize bounds=size.CGSizeValue;
        FMDockSettingsController *page=PresentDockPage(manager,bounds);
        UIWindow *window=manager.settingsWindow;UIView *edge=manager.orbPreviewHost;
        UIView *preview=[page valueForKey:@"preview"];
        UISegmentedControl *state=[page valueForKey:@"stateControl"];
        UIScrollView *scroll=[page valueForKey:@"scroll"];
        CGRect fixed=preview.frame;
        Check([NSString stringWithFormat:@"dock-page-pinned-%@",size],preview.superview==page.view && manager.dimensionsPreview==preview && edge.hidden && CGRectGetMinY(scroll.frame)>=CGRectGetMaxY(state.frame)-.5 && scroll.bounds.size.height>40,@{@"preview":NSStringFromCGRect(preview.frame),@"scroll":NSStringFromCGRect(scroll.frame)});
        [scroll setContentOffset:CGPointMake(0,MAX(0,scroll.contentSize.height-scroll.bounds.size.height)) animated:NO];
        [page.view layoutIfNeeded];
        UIView *bead=[preview viewWithTag:9211];
        CGRect beadInCard=[bead.superview convertRect:bead.frame toView:preview];
        Check([NSString stringWithFormat:@"dock-preview-stays-on-scroll-%@",size],CGRectEqualToRect(fixed,preview.frame) && bead!=nil,nil);
        Check([NSString stringWithFormat:@"dock-preview-bead-on-the-saved-side-%@",size],bead && CGRectGetMinX(beadInCard)<.5 && CGRectGetHeight(preview.frame)<=420,NSStringFromCGRect(beadInCard));
        [manager.settingsNavigation popViewControllerAnimated:NO];[window layoutIfNeeded];
        Check([NSString stringWithFormat:@"dock-page-restores-edge-preview-%@",size],manager.dimensionsPreview==nil && !edge.hidden && [prefs boolForKey:@"LCFloatingMenu.onLeft"],nil);
        window.hidden=YES;window.rootViewController=nil;
    }
    [prefs setObject:oldSide forKey:@"LCFloatingMenu.onLeft"];
    manager.settingsWindow=oldWindow;manager.settingsNavigation=oldNavigation;
    manager.orbPreviewHost=oldOrbHost;manager.dimensionsPreview=oldDimensions;
}
// The water-only transition must move a complete drawer, with no item pop-in.
static BOOL WaterLifecycleChecksDone;
static BOOL DrawerSlideActive(FMManager *menu) {
    if(!class_getInstanceVariable(FMManager.class,"_drawerSlideActive")) return NO;
    return [[menu valueForKey:@"drawerSlideActive"] boolValue];
}
static UIView *DrawerContent(UIView *glass) {
    for(UIView *child in glass.subviews)
        if([child isKindOfClass:UIVisualEffectView.class]) return ((UIVisualEffectView *)child).contentView;
    return glass;
}
static BOOL HasItemAnimation(UIView *root) {
    for(UIView *view in Views(root))
        for(NSString *key in view.layer.animationKeys)
            if([key hasPrefix:@"fm.pop."]) return YES;
    return NO;
}
static NSArray<NSNumber *> *PopAnimationStarts(UIView *root) {
    NSMutableArray<NSNumber *> *starts=[NSMutableArray array];
    for(UIView *view in Views(root)) {
        CAAnimation *animation=[view.layer animationForKey:@"fm.pop.in"];
        if(animation) [starts addObject:@(animation.beginTime)];
    }
    return starts;
}
static CGFloat PopStartSpread(UIView *root) {
    NSArray<NSNumber *> *starts=PopAnimationStarts(root);
    if(starts.count<2) return -1;
    return [[starts valueForKeyPath:@"@max.self"] doubleValue]-
           [[starts valueForKeyPath:@"@min.self"] doubleValue];
}
// Observe the actual start instant. On slow simulator pull-to-open, the
// together-mode animation can already have completed before the polling test
// inspects layer.animationKeys; this probe does not alter production timing.
static __weak FMManager *WaterPopProbeMenu;
static NSUInteger WaterPopProbeCalls,WaterPopProbeCount;
static CGFloat WaterPopProbeSpread=-1;
@interface FMManager (WaterPopProbe)
- (void)fixtureCapturePopContent:(BOOL)reveal;
@end
@implementation FMManager (WaterPopProbe)
- (void)fixtureCapturePopContent:(BOOL)reveal {
    [self fixtureCapturePopContent:reveal];
    if(!reveal) return;
    WaterPopProbeCalls++;
    WaterPopProbeMenu=self;
    WaterPopProbeCount=PopAnimationStarts(self.panel).count;
    WaterPopProbeSpread=PopStartSpread(self.panel);
}
@end
// Wait for a committed pull to cross the display boundary, not a fixed animation delay.
static BOOL WaitForDrawerOpen(FMManager *menu) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:.3];
    while(!menu.isOpen && deadline.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    return menu.isOpen;
}
static void CheckScrubCache(void) {
    FMManager *menu=[FMManager new];
    UIView *glass=[[UIView alloc] initWithFrame:CGRectMake(0,0,200,120)];
    glass.tag=9230;
    menu.panel=glass;
    UIScrollView *scroll=[[UIScrollView alloc] initWithFrame:glass.bounds];
    [glass addSubview:scroll]; menu.appsScroll=scroll;
    UIStackView *stack=[[NSClassFromString(@"FMAppRowsStack") alloc] initWithFrame:CGRectMake(0,0,200,300)];
    stack.axis=UILayoutConstraintAxisVertical;
    stack.distribution=UIStackViewDistributionFillEqually;
    [scroll addSubview:stack]; scroll.contentSize=stack.bounds.size;
    for(NSUInteger index=0;index<6;index++) [stack addArrangedSubview:[UIView new]];
    [stack layoutIfNeeded];
    [menu setValue:stack forKey:@"scrubStack"];
    [menu setValue:stack.arrangedSubviews forKey:@"scrubRows"];
    [menu scrubMeasure];
    NSData *edges=[menu valueForKey:@"scrubEdges"];
    Check(@"scrub-cache-initial-hit",[menu scrubIndexAtLensY:25]==0,nil);
    scroll.contentOffset=CGPointMake(0,100);
    [menu scrubMeasure];
    Check(@"scrub-cache-scroll-reuses-edges-and-updates-hit",edges==[menu valueForKey:@"scrubEdges"] && [menu scrubIndexAtLensY:25]==2,nil);
    stack.frame=CGRectMake(0,0,200,360);
    [stack setNeedsLayout];[stack layoutIfNeeded];[menu scrubMeasure];
    Check(@"scrub-cache-relayout-refreshes-edges",edges!=[menu valueForKey:@"scrubEdges"] && [menu scrubIndexAtLensY:15]==1,nil);
}
static void RunDropletReleaseTests(void) {
    CheckScrubCache();
    WaterLifecycleChecksDone=NO;
    Method originalPop=class_getInstanceMethod(FMManager.class,@selector(popContent:));
    Method fixturePop=class_getInstanceMethod(FMManager.class,@selector(fixtureCapturePopContent:));
    Check(@"water-popup-start-probe-available",originalPop!=NULL && fixturePop!=NULL,nil);
    if(originalPop && fixturePop) method_exchangeImplementations(originalPop,fixturePop);
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    NSArray *keys=@[@"orbHandleStyle",@"orbDropletPull",@"popAnimation"];
    NSMutableDictionary *saved=[NSMutableDictionary dictionary];
    for(NSString *key in keys) saved[key]=[prefs objectForKey:[@"LCFloatingMenu." stringByAppendingString:key]]?:NSNull.null;
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbHandleStyle"];
    for(NSNumber *pullMode in @[@NO,@YES]) for(NSNumber *pop in @[@0,@1,@2])
    for(NSNumber *left in @[@NO,@YES]) for(NSNumber *compact in @[@NO,@YES]) for(NSNumber *tap in @[@NO,@YES]) {
        [prefs setObject:pullMode forKey:@"LCFloatingMenu.orbDropletPull"];
        [prefs setObject:pop forKey:@"LCFloatingMenu.popAnimation"];
        FMManager *menu=Manager(compact.boolValue,compact.boolValue?.75:1.2,667,UIEdgeInsetsMake(0,24,21,24),left.boolValue,NO,@"apps");
        CGRect rest=menu.orb.frame;CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        NSString *suffix=[NSString stringWithFormat:@"%@-%@-%@-%@-%@",pullMode,pop,left,compact,tap];
        CGPathRef contour=NULL;
        NSUInteger scans=0,builds=0;
        if(tap.boolValue) [menu toggle];
        else {
            FixturePan *pan=[FixturePan new];pan.fixtureState=UIGestureRecognizerStateBegan;pan.fixturePoint=start;[menu pan:pan];
            scans=InstalledAppScans;builds=DrawerBuilds;
            pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixturePoint=CGPointMake(start.x+sign*20,start.y);[menu pan:pan];
            Check([@"water-tracking-does-not-prepare-drawer-" stringByAppendingString:suffix],!menu.panel && !menu.isOpen && InstalledAppScans==scans && DrawerBuilds==builds,nil);
            Check([@"water-pull-only-stretches-in-pull-mode-" stringByAppendingString:suffix],pullMode.boolValue?menu.orb.frame.size.width>rest.size.width+7:CGRectEqualToRect(rest,menu.orb.frame),nil);
            pan.fixturePoint=CGPointMake(start.x+sign*90,start.y+8);[menu pan:pan];
            Check([@"water-long-tracking-does-not-build-drawer-" stringByAppendingString:suffix],!menu.panel && InstalledAppScans==scans && DrawerBuilds==builds,nil);
            pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];
            Check([@"water-release-opens-after-display-boundary-" stringByAppendingString:suffix],WaitForDrawerOpen(menu),nil);
            Check([@"water-release-reuses-inventory-and-builds-once-" stringByAppendingString:suffix],InstalledAppScans==scans && DrawerBuilds==builds+1,
                  @{@"scans":@(InstalledAppScans-scans),@"builds":@(DrawerBuilds-builds)});

        }
        UIView *glass=[menu.panel viewWithTag:9230];CAShapeLayer *mask=(CAShapeLayer *)glass.layer.mask;
        Check([@"water-opens-with-complete-outline-" stringByAppendingString:suffix],menu.isOpen && !menu.panel.hidden && mask.path && CGPathGetPathBoundingBox(mask.path).size.width>=glass.bounds.size.width*.99,nil);
        if(mask.path) contour=CGPathCreateCopy(mask.path);
        Check([@"water-opens-with-content-visible-" stringByAppendingString:suffix],DrawerContent(glass).alpha>.99 && menu.orb.alpha<.01,nil);
        CGFloat duringSlideSpread=WaterPopProbeMenu==menu?WaterPopProbeSpread:PopStartSpread(menu.panel);
        NSUInteger duringSlideCount=WaterPopProbeMenu==menu?WaterPopProbeCount:PopAnimationStarts(menu.panel).count;
        NSUInteger popCallsAtSlide=WaterPopProbeCalls;
        Check([@"water-pop-starts-with-glass-slide-" stringByAppendingString:suffix],pop.intValue==2?!HasItemAnimation(menu.panel):
              DrawerSlideActive(menu) && duringSlideCount>=2 &&
              (pop.intValue==0?duringSlideSpread>.035 && duringSlideSpread<.35:
               duringSlideSpread>=0 && duringSlideSpread<.035),
              @{@"spread":@(duringSlideSpread),@"items":@(duringSlideCount)});
        Check([@"water-animation-mode-keeps-slide-only-" stringByAppendingString:suffix],pop.intValue==2?!DrawerSlideActive(menu):DrawerSlideActive(menu),nil);
        Check([@"water-slide-blocks-panel-interaction-" stringByAppendingString:suffix],pop.intValue==2?menu.panel.userInteractionEnabled:!menu.panel.userInteractionEnabled,nil);
        if(!pullMode.boolValue && pop.intValue==0 && !left.boolValue && !compact.boolValue && tap.boolValue) Snapshot(menu,@"water-slide-start");
        [menu completeDrawerMorphNow];
        CGFloat popSpread=PopStartSpread(menu.panel);
        Check([@"water-pop-is-not-restarted-after-slide-" stringByAppendingString:suffix],WaterPopProbeCalls==popCallsAtSlide &&
              (pop.intValue==2?!HasItemAnimation(menu.panel):
               WaterPopProbeMenu==menu && duringSlideCount>=2 &&
               (popSpread<0 || fabs(popSpread-duringSlideSpread)<.01)),
              @{@"during":@(duringSlideSpread),@"after":@(popSpread)});
        Check([@"water-opening-finishes-usable-" stringByAppendingString:suffix],!DrawerSlideActive(menu) && ![[menu valueForKey:@"morphActive"] boolValue] && menu.panel.userInteractionEnabled && !menu.orb.userInteractionEnabled && menu.orb.accessibilityElementsHidden,nil);
        Check([@"water-release-restores-hidden-bead-" stringByAppendingString:suffix],CGRectEqualToRect(rest,menu.orb.frame),nil);
        if(contour) {
            mask=(CAShapeLayer *)[menu.panel viewWithTag:9230].layer.mask;
            Check([@"water-finishes-at-unchanged-outline-" stringByAppendingString:suffix],CGPathEqualToPath(contour,mask.path),nil);CGPathRelease(contour);
        }
        [menu toggle];[menu completeDrawerMorphNow];
        Check([@"water-close-restores-usable-bead-" stringByAppendingString:suffix],!menu.panel && !menu.isOpen && menu.orb.userInteractionEnabled && !menu.orb.accessibilityElementsHidden,nil);
    }
    // A legacy pull flag on a capsule cannot opt that style into the water transition.
    [prefs setObject:@0 forKey:@"LCFloatingMenu.orbHandleStyle"];
    for(NSNumber *legacy in @[@NO,@YES]) for(NSNumber *left in @[@NO,@YES]) {
        [prefs setObject:legacy forKey:@"LCFloatingMenu.orbDropletPull"];
        [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
        FMManager *capsule=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        NSString *suffix=[NSString stringWithFormat:@"%@-%@",legacy,left];
        FixturePan *pan=[FixturePan new];CGPoint start=capsule.orb.center;CGFloat sign=left.boolValue?1:-1;
        pan.fixtureState=UIGestureRecognizerStateBegan;pan.fixturePoint=start;[capsule pan:pan];
        pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixturePoint=CGPointMake(start.x+sign*30,start.y);[capsule pan:pan];
        Check([@"capsule-pull-keeps-following-finger-" stringByAppendingString:suffix],capsule.panel && !capsule.panel.hidden && [[capsule valueForKey:@"morphDragging"] boolValue] && !DrawerSlideActive(capsule),nil);
        pan.fixtureState=UIGestureRecognizerStateCancelled;[capsule pan:pan];[capsule completeDrawerMorphNow];
        Check([@"capsule-cancel-restores-bead-" stringByAppendingString:suffix],!capsule.panel && !capsule.isOpen && CGPointEqualToPoint(start,capsule.orb.center),nil);
        [capsule toggle];
        CAShapeLayer *mask=(CAShapeLayer *)[capsule.panel viewWithTag:9230].layer.mask;
        Check([@"capsule-tap-keeps-bead-morph-" stringByAppendingString:suffix],[[capsule valueForKey:@"morphActive"] boolValue] && !DrawerSlideActive(capsule) && mask.path && CGPathGetPathBoundingBox(mask.path).size.width<[capsule.panel viewWithTag:9230].bounds.size.width*.5,nil);
        [capsule applyMorphProgress:1];
        CFTimeInterval endpoint=[[capsule valueForKey:@"morphFrameAt"] doubleValue];
        [capsule applyMorphProgress:1.06];
        Check([@"overshoot-reuses-endpoint-outline-" stringByAppendingString:suffix],
              endpoint==[[capsule valueForKey:@"morphFrameAt"] doubleValue] &&
              [[capsule valueForKey:@"morphProgress"] doubleValue]>1,nil);
        [capsule completeDrawerMorphNow];[capsule toggle];[capsule completeDrawerMorphNow];
    }
    // Neither a short pull nor a cancellation should leak the prepared water drawer.
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbHandleStyle"];
    for(NSNumber *pullMode in @[@NO,@YES]) for(NSNumber *cancel in @[@NO,@YES]) {
        [prefs setObject:pullMode forKey:@"LCFloatingMenu.orbDropletPull"];
        [prefs setObject:@2 forKey:@"LCFloatingMenu.popAnimation"];
        FMManager *water=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
        CGRect rest=water.orb.frame;FixturePan *pan=[FixturePan new];CGPoint start=water.orb.center;
        pan.fixtureState=UIGestureRecognizerStateBegan;pan.fixturePoint=start;[water pan:pan];
        pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixturePoint=CGPointMake(start.x-20,start.y);[water pan:pan];
        pan.fixtureState=cancel.boolValue?UIGestureRecognizerStateCancelled:UIGestureRecognizerStateEnded;[water pan:pan];
        Check([NSString stringWithFormat:@"water-short-or-cancelled-pull-restores-bead-%@-%@",pullMode,cancel],!water.panel && !water.isOpen && CGRectEqualToRect(rest,water.orb.frame),nil);
    }
    // The preview uses the same water-only opening, including repeated toggles.
    for(NSNumber *style in @[@0,@1]) {
        [prefs setObject:style forKey:@"LCFloatingMenu.orbHandleStyle"];
        [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
        UIWindow *window=[[UIWindow alloc] initWithFrame:CGRectMake(0,0,375,400)];
        UIWindow *previousKey=UIApplication.sharedApplication.keyWindow;
        // UIKit animations on detached/hidden windows can skip completion.
        // Use the same visible-window lifecycle as the actual settings page.
        [window makeKeyAndVisible];
        FMDockPreviewView *preview=[[NSClassFromString(@"FMDockPreviewView") alloc] initWithFrame:window.bounds];
        [window addSubview:preview];[preview reload];[preview layoutIfNeeded];
        [preview setOpen:NO animated:NO];[preview setOpen:YES animated:YES];
        BOOL slide=class_getInstanceVariable(preview.class,"_slideActive") && [[preview valueForKey:@"slideActive"] boolValue];
        Check([NSString stringWithFormat:@"preview-only-water-uses-slide-%@",style],style.intValue==1?slide:!slide,nil);
        if(style.intValue==1) {
            // Main 1.0.45 keeps the preview's water contents attached to the
            // glass throughout the slide. Do not reintroduce the older second
            // stage of icon animation in this branch.
            UIView *content=[preview valueForKey:@"content"];
            Check(@"water-preview-main-glass-and-items-travel-together",
                  content.alpha>.99 && [[preview valueForKey:@"slideActive"] boolValue] &&
                  !HasItemAnimation(preview),nil);
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.50]];
            Check(@"water-preview-main-glass-landed-without-second-stage",
                  ![[preview valueForKey:@"slideActive"] boolValue] && !HasItemAnimation(preview),nil);
            Check(@"water-preview-does-not-run-morph-link",[preview valueForKey:@"link"]==nil,nil);
            [preview setOpen:NO animated:NO];[preview setOpen:YES animated:YES];
            [preview setOpen:NO animated:NO];
            Check(@"water-preview-fast-reversal-stays-closed",
                  [[preview valueForKey:@"progress"] doubleValue]<.001 &&
                  ![[preview valueForKey:@"slideActive"] boolValue],nil);
        }
        [preview setOpen:NO animated:NO];[preview removeFromSuperview];
        window.hidden=YES;
        [previousKey makeKeyWindow];
    }
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbHandleStyle"];
    [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
    [prefs setObject:@NO forKey:@"LCFloatingMenu.orbDropletPull"];
    FMManager *natural=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
    [natural.window makeKeyAndVisible];
    [natural toggle];
    FMManager *deferred=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
    [deferred toggle];UIView *originalDeferred=deferred.panel;[deferred draw];
    FMManager *stale=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),YES,NO,@"apps");
    [stale toggle];[stale completeDrawerMorphNow];[stale toggle];[stale completeDrawerMorphNow];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,.55*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        Check(@"water-natural-completion-enables-panel",natural.isOpen && natural.panel.userInteractionEnabled && !DrawerSlideActive(natural) && natural.orb.accessibilityElementsHidden,nil);
        Check(@"water-completion-applies-deferred-redraw",deferred.isOpen && deferred.panel && deferred.panel!=originalDeferred && deferred.panel.userInteractionEnabled && !DrawerSlideActive(deferred),nil);
        Check(@"water-stale-opening-completion-cannot-reopen-closed-menu",!stale.isOpen && !stale.panel && ![[stale valueForKey:@"morphActive"] boolValue] && stale.orb.userInteractionEnabled,nil);
        [natural toggle];[natural completeDrawerMorphNow];natural.window.hidden=YES;
        [deferred toggle];[deferred completeDrawerMorphNow];
        WaterLifecycleChecksDone=YES;
    });
    for(NSString *key in keys) {
        id value=saved[key];[prefs setObject:value==NSNull.null?nil:value forKey:[@"LCFloatingMenu." stringByAppendingString:key]];
    }
    if(originalPop && fixturePop) method_exchangeImplementations(originalPop,fixturePop);
}
static void RunDropletDragTests(void) {
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    NSArray *keys=@[@"orbHandleStyle",@"orbDropletPull",@"popAnimation",@"onLeft",@"orbY"];
    NSMutableDictionary *saved=[NSMutableDictionary dictionary];
    for(NSString *key in keys) saved[key]=[prefs objectForKey:[@"LCFloatingMenu." stringByAppendingString:key]]?:NSNull.null;
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbHandleStyle"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.orbDropletPull"];
    [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
    for(NSNumber *left in @[@NO,@YES]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        FixturePan *pan=[FixturePan new];CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        pan.fixtureState=UIGestureRecognizerStateBegan;pan.fixturePoint=start;[menu pan:pan];
        NSUInteger scans=InstalledAppScans,builds=DrawerBuilds;
        for(NSNumber *distance in @[@12,@20,@30,@60,@90]) {
            PreferenceReads=0;
            pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixturePoint=CGPointMake(start.x+sign*distance.doubleValue,start.y);[menu pan:pan];
            NSString *suffix=[NSString stringWithFormat:@"%@-%@",left,distance];
            Check([@"droplet-tracking-never-scans-inventory-" stringByAppendingString:suffix],InstalledAppScans==scans,nil);
            Check([@"droplet-tracking-never-builds-panel-" stringByAppendingString:suffix],DrawerBuilds==builds && !menu.panel,nil);
            Check([@"droplet-tracking-uses-gesture-preferences-" stringByAppendingString:suffix],PreferenceReads==0,@(PreferenceReads));
        }
        pan.fixtureState=UIGestureRecognizerStateCancelled;[menu pan:pan];
    }
    for(NSNumber *left in @[@NO,@YES]) for(NSNumber *translation in @[@30,@70]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        [menu.window makeKeyAndVisible];
        CGRect rest=menu.orb.frame;CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        FixturePan *pan=[FixturePan new];pan.fixtureState=UIGestureRecognizerStateBegan;
        pan.fixtureTranslation=CGPointMake(sign*translation.doubleValue,0);
        pan.fixtureVelocity=CGPointMake(sign*900,0);
        pan.fixturePoint=CGPointMake(start.x+pan.fixtureTranslation.x,start.y);
        NSUInteger scans=InstalledAppScans,builds=DrawerBuilds;
        [menu pan:pan];
        NSString *suffix=[NSString stringWithFormat:@"%@-%@",left,translation];
        Check([@"fast-began-renders-existing-translation-" stringByAppendingString:suffix],menu.orb.frame.size.width>rest.size.width+7 && menu.orb.alpha>.99 && !menu.isOpen,nil);
        Check([@"fast-began-does-no-inventory-or-panel-work-" stringByAppendingString:suffix],InstalledAppScans==scans && DrawerBuilds==builds && !menu.panel,nil);
        if(!left.boolValue && translation.intValue==70) Snapshot(menu,@"fast-droplet-began");
        pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];
        Check([@"fast-release-preserves-drop-until-display-" stringByAppendingString:suffix],!menu.isOpen && !menu.panel && menu.orb.alpha>.99 && menu.orb.frame.size.width>rest.size.width+7,nil);
        Check([@"fast-release-opens-after-drop-frame-" stringByAppendingString:suffix],WaitForDrawerOpen(menu),nil);
        Check([@"fast-release-overlaps-water-slide-and-content-" stringByAppendingString:suffix],DrawerSlideActive(menu) &&
              (PopAnimationStarts(menu.panel).count>=2 || (WaterPopProbeMenu==menu && WaterPopProbeCount>=2)),nil);
        [menu completeDrawerMorphNow];[menu toggle];[menu completeDrawerMorphNow];menu.window.hidden=YES;
    }
    // Flood the gesture on one run-loop turn: only an actual display frame may rebuild.
    for(NSNumber *left in @[@NO,@YES]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        CGFloat originalWidth=menu.orb.frame.size.width;CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        FixturePan *pan=[FixturePan new];pan.fixtureState=UIGestureRecognizerStateBegan;
        pan.fixtureTranslation=CGPointMake(sign*30,0);pan.fixturePoint=CGPointMake(start.x+sign*30,start.y);[menu pan:pan];
        NSUInteger updates=DropletOutlineUpdates;
        for(NSUInteger i=1;i<=100;i++) {
            pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixturePoint=CGPointMake(start.x+sign*(30+i*.6),start.y);[menu pan:pan];
        }
        Check([NSString stringWithFormat:@"droplet-flood-coalesces-outline-work-%@",left],DropletOutlineUpdates-updates<=1,@(DropletOutlineUpdates-updates));
        pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];
        Check([NSString stringWithFormat:@"droplet-release-flushes-exact-final-outline-%@",left],fabs(menu.orb.frame.size.width-(originalWidth+52*.4))<1e-6,nil);
        Check([NSString stringWithFormat:@"droplet-flood-release-keeps-outline-visible-%@",left],!menu.isOpen && menu.orb.alpha>.99,nil);
        Check([NSString stringWithFormat:@"droplet-flood-release-opens-%@",left],WaitForDrawerOpen(menu),nil);
        [menu completeDrawerMorphNow];[menu toggle];[menu completeDrawerMorphNow];
    }
    for(NSNumber *left in @[@NO,@YES]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        CGRect rest=menu.orb.frame;CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        FixturePan *pan=[FixturePan new];pan.fixtureState=UIGestureRecognizerStateBegan;
        pan.fixtureTranslation=CGPointMake(sign*70,0);pan.fixturePoint=CGPointMake(start.x+sign*70,start.y);[menu pan:pan];
        pan.fixtureState=UIGestureRecognizerStateChanged;pan.fixtureTranslation=CGPointMake(sign*5,0);pan.fixturePoint=CGPointMake(start.x+sign*5,start.y);[menu pan:pan];
        pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
        Check([NSString stringWithFormat:@"droplet-fast-reversal-cancels-instead-of-tapping-%@",left],!menu.isOpen && !menu.panel && CGRectEqualToRect(rest,menu.orb.frame),nil);
    }
    // Route all three real module deactivation events to an isolated host manager.
    // Draining the run loop afterward stands in for the paused display link resuming.
    for(NSString *event in @[UIApplicationDidEnterBackgroundNotification,UIApplicationWillResignActiveNotification,UISceneWillDeactivateNotification])
    for(NSNumber *release in @[@NO,@YES]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
        CGRect rest=menu.orb.frame;CGPoint start=menu.orb.center;
        FixturePan *pan=[FixturePan new];pan.fixtureState=UIGestureRecognizerStateBegan;
        pan.fixtureTranslation=CGPointMake(-70,0);pan.fixtureVelocity=CGPointMake(-900,0);
        pan.fixturePoint=CGPointMake(start.x-70,start.y);[menu pan:pan];
        if(release.boolValue) {pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];}
        Check([NSString stringWithFormat:@"droplet-lifecycle-fixture-starts-with-visible-pull-%@-%@",event,release],!menu.isOpen && menu.orb.frame.size.width>rest.size.width+7 && menu.orb.alpha>.99,nil);
        LifecycleFixtureManager=menu;
        SwapClass(FMManager.class,@selector(shared),@selector(fixtureLifecycleShared));
        @try {
            id<LCOrbitModule> module=[NSClassFromString(@"LCFloatingMenuModule") new];
            [module orbitDidReceiveLifecycleEvent:event scene:nil];
        } @finally {
            SwapClass(FMManager.class,@selector(shared),@selector(fixtureLifecycleShared));
            LifecycleFixtureManager=nil;
        }
        Check([NSString stringWithFormat:@"droplet-deactivation-restores-resting-bead-%@-%@",event,release],!menu.isOpen && !menu.panel && CGRectEqualToRect(rest,menu.orb.frame) && menu.orb.alpha>.99,nil);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.08]];
        Check([NSString stringWithFormat:@"droplet-deactivation-cancels-opening-on-resume-%@-%@",event,release],!menu.isOpen && !menu.panel && CGRectEqualToRect(rest,menu.orb.frame),nil);
    }
    // A later owner must invalidate an opening that is waiting to show the pulled bead.
    for(NSString *action in @[@"cancel",@"reposition",@"toggle",@"detach",@"redraw"]) {
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
        CGPoint start=menu.orb.center;FixturePan *pan=[FixturePan new];
        pan.fixtureState=UIGestureRecognizerStateBegan;pan.fixtureTranslation=CGPointMake(-70,0);
        pan.fixtureVelocity=CGPointMake(-900,0);pan.fixturePoint=CGPointMake(start.x-70,start.y);[menu pan:pan];
        pan.fixtureState=UIGestureRecognizerStateEnded;[menu pan:pan];
        UIView *ownerPanel=nil;UIButton *ownerBead=nil;CGPoint ownerCenter=CGPointZero;
        NSUInteger ownerScans=InstalledAppScans,ownerBuilds=DrawerBuilds;
        if([action isEqual:@"toggle"]) {
            [menu toggle];ownerPanel=menu.panel;ownerBead=menu.orb;ownerScans=InstalledAppScans;ownerBuilds=DrawerBuilds;
        } else if([action isEqual:@"detach"]) [menu detachFromScene];
        else if([action isEqual:@"redraw"]) { [menu draw];ownerBead=menu.orb;ownerCenter=menu.orb.center; }
        else {
            FixturePan *next=[FixturePan new];next.fixtureState=UIGestureRecognizerStateBegan;next.fixturePoint=start;[menu pan:next];
            if([action isEqual:@"reposition"]) {
                next.fixtureState=UIGestureRecognizerStateChanged;next.fixturePoint=CGPointMake(start.x,start.y+80);[menu pan:next];
                next.fixtureState=UIGestureRecognizerStateEnded;[menu pan:next];
            } else {next.fixtureState=UIGestureRecognizerStateCancelled;[menu pan:next];}
            ownerBead=menu.orb;ownerCenter=menu.orb.center;
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.08]];
        if([action isEqual:@"toggle"]) {
            Check(@"superseding-click-owns-fast-pull-menu",menu.isOpen && menu.panel==ownerPanel && menu.orb==ownerBead && InstalledAppScans==ownerScans && DrawerBuilds==ownerBuilds,nil);
            [menu completeDrawerMorphNow];[menu toggle];[menu completeDrawerMorphNow];
        } else if([action isEqual:@"detach"]) Check(@"detached-scene-cancels-fast-pull-callback",!menu.window && !menu.orb && !menu.panel && !menu.isOpen,nil);
        else {
            Check([@"new-owner-cancels-fast-pull-opening-" stringByAppendingString:action],!menu.isOpen && !menu.panel && menu.orb==ownerBead,nil);
            if(![action isEqual:@"reposition"]) Check([@"stale-fast-pull-cannot-move-new-bead-" stringByAppendingString:action],CGPointEqualToPoint(ownerCenter,menu.orb.center),nil);
        }
    }
    for(NSString *key in keys) {id value=saved[key];[prefs setObject:value==NSNull.null?nil:value forKey:[@"LCFloatingMenu." stringByAppendingString:key]];}
}
static void RunDrawerPerformanceTests(void) {
    FixtureHost=NO;
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    // A gesture can persist recency/position while drawing from a snapshot.
    // Its subsequent reads must see the saved value, including removals.
    [prefs setObject:@22 forKey:@"LCFloatingMenu.orbHandleReach"];
    LCOrbitPreferences *snapshot=[NSClassFromString(@"FMPreferenceSnapshot") new];
    [snapshot setValue:[prefs dictionaryRepresentation] forKey:@"values"];
    [snapshot setObject:@31 forKey:@"LCFloatingMenu.orbHandleReach"];
    Check(@"drawer-snapshot-sees-own-write",[snapshot doubleForKey:@"LCFloatingMenu.orbHandleReach"]==31,nil);
    [snapshot removeObjectForKey:@"LCFloatingMenu.orbHandleReach"];
    Check(@"drawer-snapshot-sees-own-removal",[snapshot objectForKey:@"LCFloatingMenu.orbHandleReach"]==nil,nil);
    [prefs setObject:@NO forKey:@"LCFloatingMenu.haptic"];
    [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbHandleStyle"];
    for(NSNumber *legacy in @[@NO,@YES]) for(NSNumber *left in @[@NO,@YES]) {
        [prefs setObject:legacy forKey:@"LCFloatingMenu.orbDropletPull"];
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),left.boolValue,NO,@"apps");
        FixturePan *pan=[FixturePan new];
        CGPoint start=menu.orb.center;CGFloat sign=left.boolValue?1:-1;
        pan.fixturePoint=start;pan.fixtureState=UIGestureRecognizerStateBegan;[menu pan:pan];
        PreferenceReads=0;CFTimeInterval at=CACurrentMediaTime();
        pan.fixturePoint=CGPointMake(start.x+sign*20,start.y);pan.fixtureState=UIGestureRecognizerStateChanged;[menu pan:pan];
        NSDictionary *cost=@{@"reads":@(PreferenceReads),@"milliseconds":@((CACurrentMediaTime()-at)*1000)};
        NSString *suffix=[NSString stringWithFormat:@"%@-%@",legacy,left];
        Check([@"drawer-first-input-bounded-reads-" stringByAppendingString:suffix],PreferenceReads<=10,cost);
        Check([@"drawer-pull-preserves-mode-" stringByAppendingString:suffix],!menu.panel && !menu.isOpen,nil);
        PreferenceReads=0;
        pan.fixturePoint=CGPointMake(start.x+sign*24,start.y);[menu pan:pan];
        Check([@"drawer-next-input-bounded-reads-" stringByAppendingString:suffix],PreferenceReads<=3,@(PreferenceReads));
        pan.fixtureState=UIGestureRecognizerStateCancelled;[menu pan:pan];[menu completeDrawerMorphNow];
        Check([@"drawer-cancel-restores-bead-" stringByAppendingString:suffix],!menu.isOpen && !menu.panel && CGPointEqualToPoint(start,menu.orb.center),nil);
        // A new event must see settings saved after the previous snapshot ended.
        [prefs removeObjectForKey:@"LCFloatingMenu.recentOpenedAppKeys"];
        [prefs setObject:@YES forKey:@"LCFloatingMenu.recentAppsFirst"];
        FixtureCurrent=YES;
        PreferenceReads=0;at=CACurrentMediaTime();[menu toggle];
        cost=@{@"reads":@(PreferenceReads),@"milliseconds":@((CACurrentMediaTime()-at)*1000)};
        Check([@"drawer-tap-bounded-reads-" stringByAppendingString:suffix],PreferenceReads<=10,cost);
        [menu completeDrawerMorphNow];
        Check([@"drawer-tap-opens-" stringByAppendingString:suffix],menu.isOpen && menu.panel && menu.panel.userInteractionEnabled,nil);
        Check([@"drawer-open-keeps-recency-write-" stringByAppendingString:suffix],[[prefs arrayForKey:@"LCFloatingMenu.recentOpenedAppKeys"].firstObject isEqual:FixtureApps.firstObject[@"identity"]],nil);
        FixtureCurrent=NO;[prefs setObject:@NO forKey:@"LCFloatingMenu.recentAppsFirst"];
        [menu toggle];[menu completeDrawerMorphNow];
        Check([@"drawer-tap-closes-" stringByAppendingString:suffix],!menu.isOpen && !menu.panel,nil);
    }
    RunDropletDragTests();
    RunDropletReleaseTests();
    // Include natural UIView completions in the report without measuring device frame rate.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,.65*NSEC_PER_SEC),dispatch_get_main_queue(),^{
    NSUInteger failures=0;for(NSDictionary *r in Results) if(![r[@"passed"] boolValue]) failures++;
    NSDictionary *report=@{@"kind":@"production-uikit-drawer-read-budget",@"runtime":UIDevice.currentDevice.systemVersion,@"count":@(Results.count),@"failures":@(failures),@"results":Results,
        @"limitation":@"Real UIKit and configuration storage; synthetic guest inventory. Timings are diagnostic, not device frame-rate guarantees."};
    [[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[EvidencePath stringByAppendingPathComponent:@"result.json"] atomically:YES];
    });
}
// Regression for the optimized drawer: the initial frame must hide its items,
// otherwise all pop modes look identical despite their CA animations.
static void RunDrawerPopAndResetRegression(void) {
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    NSArray<NSString *> *keys=@[@"popAnimation",@"orbHandleStyle",@"taskSwitcherMode",@"fullscreenMultitask"];
    NSMutableDictionary *saved=[NSMutableDictionary dictionary];
    for(NSString *key in keys) saved[key]=[prefs objectForKey:[@"LCFloatingMenu." stringByAppendingString:key]]?:NSNull.null;
    [prefs setObject:@0 forKey:@"LCFloatingMenu.orbHandleStyle"];
    [prefs setObject:@1 forKey:@"LCFloatingMenu.taskSwitcherMode"];
    for(NSNumber *mode in @[@0,@1,@2]) {
        [prefs setObject:mode forKey:@"LCFloatingMenu.popAnimation"];
        FMManager *menu=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
        [menu toggle];
        UIView *glass=[menu.panel viewWithTag:9230];
        UIView *content=glass?DrawerContent(glass):nil;
        NSUInteger hidden=0;
        for(UIView *child in content.subviews)
            if(child.tag!=9217 && child.tag!=9231 && child.alpha<.01) hidden++;
        if(mode.intValue!=2) {
            Check([NSString stringWithFormat:@"pop-mode-%@-main-initial-setup",mode],menu.panel && !HasItemAnimation(menu.panel),@{@"hidden":@(hidden)});
            [menu applyMorphProgress:.45];
            Check([NSString stringWithFormat:@"pop-mode-%@-has-not-started-before-v38-halfway",mode],!HasItemAnimation(menu.panel),nil);
            [menu applyMorphProgress:.58];
            Check([NSString stringWithFormat:@"pop-mode-%@-overlaps-expanding-glass",mode],HasItemAnimation(menu.panel),nil);
            NSArray<NSNumber *> *starts=PopAnimationStarts(menu.panel);
            CFTimeInterval difference=PopStartSpread(menu.panel);
            BOOL varied=mode.intValue==0?difference>.045:difference<.035;
            Check([NSString stringWithFormat:@"pop-mode-%@-uses-distinct-timing",mode],starts.count>=2 && varied,
                  @{@"items":@(starts.count),@"spread":@(difference)});
        } else {
            Check(@"pop-off-immediately-shows-complete-content",menu.panel && hidden==0 && !HasItemAnimation(menu.panel) &&
                  ![[menu valueForKey:@"morphActive"] boolValue],@{@"hidden":@(hidden)});
        }
        [menu completeDrawerMorphNow];[menu toggle];[menu completeDrawerMorphNow];
    }
    [prefs setObject:@2 forKey:@"LCFloatingMenu.taskSwitcherMode"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.fullscreenMultitask"];
    FMManager *host=Manager(NO,1,667,UIEdgeInsetsMake(0,0,21,0),NO,NO,@"apps");
    [host resetDockSettings];
    Check(@"style-reset-preserves-multitask-mode-and-enable",[prefs integerForKey:@"LCFloatingMenu.taskSwitcherMode"]==2 &&
          [prefs boolForKey:@"LCFloatingMenu.fullscreenMultitask"],nil);
    host.settingsWindow=host.window;
    FixtureHost=NO;
    UIStackView *retained=[UIStackView new];
    [host populateSettingsCategory:@"behavior" stack:retained];
    UISegmentedControl *retainedMode=nil;
    for(UIView *view in Views(retained)) if([view isKindOfClass:UISegmentedControl.class] &&
        [view.accessibilityLabel isEqualToString:@"多任务切换菜单"]) retainedMode=(UISegmentedControl *)view;
    Check(@"reset-redraw-keeps-host-multitask-controls-visible-but-locked",retainedMode && !retainedMode.enabled,nil);
    UIStackView *guest=[UIStackView new];
    [host populateSettingsCategory:@"behavior" stack:guest];
    BOOL guestHasControls=NO;
    for(UIView *view in Views(guest)) if([view.accessibilityLabel isEqualToString:@"多任务切换菜单"]) guestHasControls=YES;
    Check(@"main-145-guest-multitask-section-visible-but-disabled",guestHasControls && retainedMode && !retainedMode.enabled,nil);
    FixtureHost=YES;
    for(NSString *key in keys) {
        id previous=saved[key];[prefs setObject:previous==NSNull.null?nil:previous forKey:[@"LCFloatingMenu." stringByAppendingString:key]];
    }
}
static void RunTests(void) {
    RunDrawerPopAndResetRegression();
    RunDropletDragTests();
    RunDropletReleaseTests();
    // Broad tests mutate global task/preferences fixtures and window visibility. Finish
    // the standalone popup lifecycle checks before handing those fixtures over.
    NSDate *popupDeadline=[NSDate dateWithTimeIntervalSinceNow:1];
    while(!WaterLifecycleChecksDone && popupDeadline.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
    Check(@"water-lifecycle-checks-finish-before-global-fixture-mutations",WaterLifecycleChecksDone,nil);
    UIEdgeInsets ordinary=UIEdgeInsetsMake(0,0,21,0);
    LCOrbitPreferences *prefs=[LCOrbitStorage preferences];
    // A Guest's forced appearance must never override the menu's selection.
    id savedAppearance=[prefs objectForKey:@"LCFloatingMenu.appearanceMode"];
    [prefs setObject:@2 forKey:@"LCFloatingMenu.appearanceMode"];
    FMManager *forcedNight=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    forcedNight.window.overrideUserInterfaceStyle=UIUserInterfaceStyleLight;
    [forcedNight refreshSystemAppearance];
    UIView *nightGlass=[forcedNight.orb viewWithTag:9202];
    UIVisualEffectView *nightMaterial=nil;
    for(UIView *child in nightGlass.subviews)
        if([child isKindOfClass:UIVisualEffectView.class]) nightMaterial=(UIVisualEffectView *)child;
    Check(@"guest-forced-light-preserves-menu-dark",
          forcedNight.overlayView.overrideUserInterfaceStyle==UIUserInterfaceStyleDark &&
          nightGlass.overrideUserInterfaceStyle==UIUserInterfaceStyleDark &&
          nightMaterial.overrideUserInterfaceStyle==UIUserInterfaceStyleDark,
          @{@"overlay":@(forcedNight.overlayView.overrideUserInterfaceStyle),
            @"glass":@(nightGlass.overrideUserInterfaceStyle),
            @"material":@(nightMaterial.overrideUserInterfaceStyle)});
    [prefs setObject:@1 forKey:@"LCFloatingMenu.appearanceMode"];
    FMManager *forcedDay=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    forcedDay.window.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    [forcedDay refreshSystemAppearance];
    UIView *dayGlass=[forcedDay.orb viewWithTag:9202];
    Check(@"guest-forced-dark-preserves-menu-light",
          forcedDay.overlayView.overrideUserInterfaceStyle==UIUserInterfaceStyleLight &&
          dayGlass.overrideUserInterfaceStyle==UIUserInterfaceStyleLight,nil);
    [prefs setObject:@0 forKey:@"LCFloatingMenu.appearanceMode"];
    [forcedNight refreshSystemAppearance];
    UIUserInterfaceStyle screenStyle=UIScreen.mainScreen.traitCollection.userInterfaceStyle;
    if(screenStyle==UIUserInterfaceStyleLight || screenStyle==UIUserInterfaceStyleDark)
        Check(@"follow-system-does-not-inherit-guest-light",
              forcedNight.overlayView.overrideUserInterfaceStyle==screenStyle &&
              [forcedNight.orb viewWithTag:9202].overrideUserInterfaceStyle==screenStyle,
              @{@"screen":@(screenStyle),@"guest":@(forcedNight.window.overrideUserInterfaceStyle)});
    if(savedAppearance) [prefs setObject:savedAppearance forKey:@"LCFloatingMenu.appearanceMode"];
    else [prefs removeObjectForKey:@"LCFloatingMenu.appearanceMode"];
    [prefs setObject:@NO forKey:@"LCFloatingMenu.recentAppsFirst"];
    // Test actual UIKit hit-testing, not just the visible 16pt bead frame.
    // Old symmetric -14pt expansion left only ~30pt reachable on the screen.
    for(NSNumber *left in @[@NO,@YES]) for(NSNumber *scale in @[@.70,@1,@1.9]) {
        [prefs setObject:scale forKey:@"LCFloatingMenu.orbScale"];
        FMManager *handle=Manager(NO,1,667,ordinary,left.boolValue,NO,@"apps");
        CGRect frame=Frame(handle.orb,handle);
        CGFloat edge=left.boolValue?CGRectGetMinX(frame):CGRectGetMaxX(frame);
        CGFloat cy=CGRectGetMidY(frame);
        CGFloat sign=left.boolValue?1:-1;
        CGPoint inside=CGPointMake(edge+sign*42,cy);
        CGPoint outside=CGPointMake(edge+sign*46,cy);
        UIView *hit=[handle.overlayView hitTest:inside withEvent:nil];
        UIView *miss=[handle.overlayView hitTest:outside withEvent:nil];
        BOOL works=hit==handle.orb && miss!=handle.orb;
        Check([NSString stringWithFormat:@"bead-inward-hit-%@-%.0f",
               left.boolValue?@"left":@"right",scale.doubleValue*100],works,
              @{ @"frame":NSStringFromCGRect(frame),@"inside":NSStringFromCGPoint(inside),
                 @"outside":NSStringFromCGPoint(outside),@"hit":@(hit==handle.orb),
                 @"outsideMiss":@(miss!=handle.orb)});
    }
    [prefs setObject:@1 forKey:@"LCFloatingMenu.orbScale"];
    FMManager *proportion=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    Check(@"bead-default-style-proportion",fabs(proportion.orb.bounds.size.width-22)<.01 &&
          fabs(proportion.orb.bounds.size.height-80)<.01,NSStringFromCGRect(proportion.orb.bounds));
    Snapshot(proportion,@"collapsed-bead");
    for(NSNumber *compact in @[@NO,@YES]) for(NSNumber *height in @[@320,@375]) {
        FMManager *m=Manager(compact.boolValue,1,height.doubleValue,ordinary,NO,YES,@"apps");
        CGRect list=Frame(m.appsScroll,m);CGFloat headerEnd=CGRectGetMinY(list),footerStart=CGFLOAT_MAX;
        for(UIControl *control in Actions(m,@"switchFromRow:")) if(![control isDescendantOfView:m.appsScroll]) headerEnd=MAX(headerEnd,CGRectGetMaxY(Frame(control,m)));
        for(NSString *selector in @[@"compactReturnHome",@"goHome",@"closeMultitaskGuest",@"openSettings"]) for(UIControl *control in Actions(m,selector)) footerStart=MIN(footerStart,CGRectGetMinY(Frame(control.superview,m)));
        BOOL good=m.panel && list.size.height>=44-.01 && headerEnd<=CGRectGetMinY(list)+.01 && CGRectGetMaxY(list)<=footerStart+.01;
        NSString *name=[NSString stringWithFormat:@"short-%@-%@",compact.boolValue?@"compact":@"normal",height];
        Check(name,good,@{@"list":NSStringFromCGRect(list),@"headerEnd":@(headerEnd),@"footerStart":@(footerStart)});Snapshot(m,name);
    }
    for(NSNumber *compact in @[@NO,@YES]) for(NSNumber *scale in @[@.50,@.75,@1,@1.2]) {
        FMManager *m=Manager(compact.boolValue,scale.doubleValue,667,ordinary,NO,YES,@"apps");
        NSArray *close=Actions(m,@"closeTaskFromButton:");BOOL good=close.count>0,distinct=YES;NSMutableArray *frames=[NSMutableArray array];
        for(UIControl *c in close) {
            CGRect f=Frame(c,m);[frames addObject:NSStringFromCGRect(f)];
            CGFloat minimum=compact.boolValue?(scale.doubleValue<.75?16:24):48;
            good &= f.size.width>=minimum-.01 && f.size.height>=minimum-.01;
            UIControl *switcher=nil;for(UIControl *s in Actions(m,@"switchFromRow:")) if(s.superview==c.superview) switcher=s;
            if(!switcher) { distinct=NO;continue; }
            CGRect sf=Frame(switcher,m);BOOL found=NO;
            if(compact.boolValue) {
                UIView *hit=[m.overlayView hitTest:CGPointMake(CGRectGetMidX(sf),CGRectGetMidY(sf)) withEvent:nil];
                found=(hit==switcher || [hit isDescendantOfView:switcher]) &&
                    CGRectGetMidX(f)>CGRectGetMidX(sf) && CGRectGetMidY(f)<CGRectGetMidY(sf) &&
                    fabs(c.superview.bounds.size.height-63)<.01;
            } else for(CGFloat x=CGRectGetMinX(sf)+24;x<=CGRectGetMaxX(sf)-24;x+=2) {
                CGRect candidate=CGRectMake(x-24,CGRectGetMidY(sf)-24,48,48);
                CGPoint center=CGPointMake(x,CGRectGetMidY(sf));UIView *hit=[m.overlayView hitTest:center withEvent:nil];
                if(!CGRectIntersectsRect(candidate,f) && (hit==switcher || [hit isDescendantOfView:switcher])) { found=YES;break; }
            }
            distinct &= found;
        }
        NSString *name=[NSString stringWithFormat:@"targets-%@-%.0f",compact.boolValue?@"compact":@"normal",scale.doubleValue*100];
        Check(name,good && distinct,@{@"closeFrames":frames,@"switchCenterAccessible":@(distinct)});Snapshot(m,name);
    }
    for(NSNumber *scale in @[@.50,@.75,@1,@1.2]) {
        FMManager *m=Manager(NO,scale.doubleValue,667,ordinary,NO,YES,@"apps");
        NSMutableArray<UIControl *> *buttons=[NSMutableArray array];
        for(NSString *action in @[@"goHome",@"closeMultitaskGuest",@"openSettings",@"toggle"])
            [buttons addObjectsFromArray:Actions(m,action)];
        BOOL centersWork=buttons.count==4,blankIsInactive=YES;
        for(UIControl *button in buttons) {
            UIView *tile=button.subviews.firstObject;
            if(!tile) {centersWork=NO;continue;}
            CGRect visible=Frame(tile,m);
            CGPoint center=CGPointMake(CGRectGetMidX(visible),CGRectGetMidY(visible));
            UIView *hit=[m.overlayView hitTest:center withEvent:nil];
            centersWork &= hit==button || [hit isDescendantOfView:button];
            CGPoint outside[]={CGPointMake(CGRectGetMinX(visible)-1,center.y),
                               CGPointMake(CGRectGetMaxX(visible)+1,center.y),
                               CGPointMake(center.x,CGRectGetMinY(visible)-1),
                               CGPointMake(center.x,CGRectGetMaxY(visible)+1)};
            for(NSUInteger i=0;i<4;i++) {
                hit=[m.overlayView hitTest:outside[i] withEvent:nil];
                for(UIControl *candidate in buttons)
                    blankIsInactive &= hit!=candidate && ![hit isDescendantOfView:candidate];
            }
        }
        Check([NSString stringWithFormat:@"normal-footer-icon-only-%.0f",scale.doubleValue*100],
              centersWork && blankIsInactive,@{@"iconCentersWork":@(centersWork),@"surroundingBlankInactive":@(blankIsInactive)});
        Check([NSString stringWithFormat:@"manual-pip-button-removed-%.0f",scale.doubleValue*100],
              Actions(m,@"toggleMultitaskPiP").count==0,nil);
    }
    for(NSNumber *left in @[@NO,@YES]) {
        UIEdgeInsets insets=UIEdgeInsetsMake(0,59,21,35);FMManager *m=Manager(NO,1,375,insets,left.boolValue,NO,@"apps");
        CGRect orb=Frame(m.orb,m);BOOL safe=left.boolValue?fabs(CGRectGetMinX(orb))<.01:fabs(CGRectGetMaxX(orb)-667)<.01;
        Check([NSString stringWithFormat:@"horizontal-edge-attached-handle-%@",left],safe,NSStringFromCGRect(orb));
        m.isOpen=YES;[m draw];[m.overlayView layoutIfNeeded];safe=YES;
        for(UIControl *c in Actions(m,@"switchFromRow:")) {CGRect f=Frame(c,m);safe &= CGRectGetMinX(f)>=insets.left-.01 && CGRectGetMaxX(f)<=667-insets.right+.01;}
        Check([NSString stringWithFormat:@"horizontal-safe-content-%@",left],safe,NSStringFromCGRect(m.panel.frame));Snapshot(m,[NSString stringWithFormat:@"safe-%@",left]);
    }
    // The strip is drawn for pinned favorites only, so pin the one the checks below look for.
    id savedPins=[prefs objectForKey:@"LCFloatingMenu.favoritePaths"];
    [prefs setObject:@[FixtureApps.firstObject[@"identity"]] forKey:@"LCFloatingMenu.favoritePaths"];
    FixtureCurrent=YES;FMManager *header=Manager(NO,1,667,ordinary,NO,YES,@"apps");UIControl *tile=nil;
    for(UIControl *c in Actions(header,@"switchFromRow:")) if(![c isDescendantOfView:header.appsScroll]) {tile=c;break;}
    BOOL disabled=tile && !tile.enabled;Snapshot(header,@"current-running-close");FixtureCurrent=NO;[header refreshAppsContent];BOOL enabled=NO;
    for(UIControl *c in Actions(header,@"switchFromRow:")) if(![c isDescendantOfView:header.appsScroll]) {enabled=c.enabled;break;}
    Check(@"header-refresh-current-state",disabled && enabled,@{@"disabledBefore":@(disabled),@"enabledAfter":@(enabled)});
    NSUInteger headerCount=0;for(UIControl *c in Actions(header,@"switchFromRow:")) if(![c isDescendantOfView:header.appsScroll]) headerCount++;
    for(NSUInteger i=0;i<3;i++) [header refreshAppsContent];
    NSUInteger refreshedCount=0;for(UIControl *c in Actions(header,@"switchFromRow:")) if(![c isDescendantOfView:header.appsScroll]) refreshedCount++;
    Check(@"header-refresh-does-not-duplicate",headerCount>0 && refreshedCount==headerCount,@{@"before":@(headerCount),@"after":@(refreshedCount)});
    // With nothing pinned the strip would only repeat the rows under it, so it is not drawn
    // and the band it used to occupy is not reserved either.
    [prefs removeObjectForKey:@"LCFloatingMenu.favoritePaths"];
    FMManager *bare=Manager(NO,1,667,ordinary,NO,YES,@"apps");
    NSUInteger bareTiles=0;
    for(UIControl *control in Actions(bare,@"switchFromRow:")) if(![control isDescendantOfView:bare.appsScroll]) bareTiles++;
    Check(@"no-favorites-no-strip",bareTiles==0 && bare.appsScroll.bounds.size.height>0 &&
          CGRectGetHeight(bare.panel.bounds)<CGRectGetHeight(header.panel.bounds),
          @{@"tiles":@(bareTiles),@"bare":NSStringFromCGRect(bare.panel.bounds),@"withStrip":NSStringFromCGRect(header.panel.bounds)});
    // Two apps, both pinned: the strip would be the whole list over again (the case from
    // the device screenshot), so it stays away as well.
    NSArray *everyApp=FixtureApps;
    FixtureApps=@[everyApp[0],everyApp[1]];
    [prefs setObject:@[everyApp[0][@"identity"],everyApp[1][@"identity"]] forKey:@"LCFloatingMenu.favoritePaths"];
    FMManager *twins=Manager(NO,1,667,ordinary,NO,YES,@"apps");
    NSUInteger twinTiles=0;
    for(UIControl *control in Actions(twins,@"switchFromRow:")) if(![control isDescendantOfView:twins.appsScroll]) twinTiles++;
    Check(@"all-apps-pinned-no-strip",twinTiles==0,@(twinTiles));
    Snapshot(twins,@"two-apps-no-duplicate-strip");
    FixtureApps=everyApp;
    [prefs setObject:savedPins forKey:@"LCFloatingMenu.favoritePaths"];
    for(NSNumber *compact in @[@NO,@YES]) {
        FixtureRunning=YES;FMManager *closing=Manager(compact.boolValue,1,667,ordinary,NO,YES,@"apps");
        UIControl *close=Actions(closing,@"closeTaskFromButton:").firstObject;
        CapturedAlert=nil;CloseCount=0;[closing closeTaskFromButton:close];
        Check(compact.boolValue?@"compact-close-immediate":@"normal-close-immediate",!CapturedAlert && CloseCount==1 && !close.enabled,@{@"alert":@(CapturedAlert!=nil),@"closeCalls":@(CloseCount)});
    }
    FixtureRunning=YES;FMManager *closing=Manager(YES,1,667,ordinary,NO,YES,@"apps");
    UIControl *close=Actions(closing,@"closeTaskFromButton:").firstObject;
    CapturedAlert=nil;CloseCount=0;FixtureRunning=NO;[closing closeTaskFromButton:close];
    Check(@"close-rejects-stale-target",CloseCount==0 && close.enabled,@{@"closeCalls":@(CloseCount)});FixtureRunning=YES;
    FixtureCurrent=YES;closing=Manager(NO,1,667,ordinary,NO,YES,@"apps");
    CapturedAlert=nil;CloseCount=0;[closing closeMultitaskGuest];
    Check(@"footer-close-immediate",!CapturedAlert && CloseCount==1 && !closing.isOpen,@{@"closeCalls":@(CloseCount),@"alert":@(CapturedAlert!=nil)});FixtureCurrent=NO;
    // Water pulls track only the bead; inventory and drawer construction wait for release.
    id savedPull=[prefs objectForKey:@"LCFloatingMenu.orbDropletPull"];
    id savedPullStyle=[prefs objectForKey:@"LCFloatingMenu.orbHandleStyle"];
    id savedPullPop=[prefs objectForKey:@"LCFloatingMenu.popAnimation"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.orbDropletPull"];
    for(NSNumber *left in @[@NO,@YES]) for(NSNumber *shape in @[@1]) {
        [prefs setObject:shape forKey:@"LCFloatingMenu.orbHandleStyle"];
        [prefs setObject:@2 forKey:@"LCFloatingMenu.popAnimation"];
        FMManager *drop=Manager(NO,1,667,ordinary,left.boolValue,NO,@"apps");
        CGRect original=drop.orb.frame;NSUInteger writes=PositionWrites;
        FixturePan *pull=[FixturePan new];CGFloat sign=left.boolValue?1:-1;
        pull.fixturePoint=CGPointMake(CGRectGetMidX(original),CGRectGetMidY(original));
        CGPoint start=pull.fixturePoint;pull.fixtureState=UIGestureRecognizerStateBegan;[drop pan:pull];
        pull.fixturePoint=CGPointMake(start.x+sign*20,start.y);pull.fixtureState=UIGestureRecognizerStateChanged;[drop pan:pull];
        NSString *suffix=[NSString stringWithFormat:@"%@-%@",left,shape];
        Check([@"droplet-enabled-pull-stretches-bead-" stringByAppendingString:suffix],drop.orb.bounds.size.width>original.size.width+7 && !drop.panel,nil);
        Snapshot(drop,[@"droplet-pull-" stringByAppendingString:suffix]);
        pull.fixtureState=UIGestureRecognizerStateCancelled;[drop pan:pull];
        Check([@"droplet-cancel-restores-bead-" stringByAppendingString:suffix],CGRectEqualToRect(drop.orb.frame,original) && !drop.isOpen && !drop.panel && writes==PositionWrites,nil);
        pull.fixtureState=UIGestureRecognizerStateBegan;pull.fixturePoint=start;[drop pan:pull];
        pull.fixtureState=UIGestureRecognizerStateChanged;pull.fixturePoint=CGPointMake(start.x+sign*20,start.y);[drop pan:pull];
        pull.fixtureState=UIGestureRecognizerStateEnded;[drop pan:pull];
        Check([@"droplet-short-pull-pop-off-restores-immediately-" stringByAppendingString:suffix],!drop.isOpen && CGRectEqualToRect(drop.orb.frame,original),nil);
        pull.fixtureState=UIGestureRecognizerStateBegan;pull.fixturePoint=start;[drop pan:pull];
        pull.fixtureState=UIGestureRecognizerStateChanged;pull.fixturePoint=CGPointMake(start.x+sign*70,start.y);[drop pan:pull];
        Check([@"droplet-long-pull-waits-for-release-" stringByAppendingString:suffix],!drop.isOpen && !drop.panel,nil);
        pull.fixtureState=UIGestureRecognizerStateEnded;[drop pan:pull];
        Check([@"droplet-long-release-opens-menu-" stringByAppendingString:suffix],WaitForDrawerOpen(drop) && drop.panel,nil);
    }
    FMManager *turn=Manager(NO,1,667,ordinary,YES,NO,@"apps");CGRect turnRest=turn.orb.frame;
    NSUInteger turnWrites=PositionWrites;
    FixturePan *turnPull=[FixturePan new];turnPull.fixturePoint=CGPointMake(10,330);turnPull.fixtureState=UIGestureRecognizerStateBegan;[turn pan:turnPull];
    turnPull.fixturePoint=CGPointMake(30,330);turnPull.fixtureState=UIGestureRecognizerStateChanged;[turn pan:turnPull];
    turnPull.fixturePoint=CGPointMake(30,410);[turn pan:turnPull];
    BOOL fillVisible=NO;
    for(CALayer *layer in [turn.orb viewWithTag:9202].layer.sublayers)
        if([layer.name isEqualToString:@"fm.orb.capsule"]) fillVisible=layer.opacity>.99;
    Check(@"droplet-vertical-turn-restores-moving-capsule",!turn.panel && fillVisible && turn.orb.center.y>CGRectGetMidY(turnRest)+40,nil);
    turnPull.fixtureState=UIGestureRecognizerStateCancelled;[turn pan:turnPull];
    Check(@"droplet-vertical-turn-cancel-preserves-saved-position",PositionWrites==turnWrites && CGRectEqualToRect(turn.orb.frame,turnRest),nil);
    [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
    FMManager *rebound=Manager(NO,1,667,ordinary,YES,NO,@"apps");
    CGRect reboundRest=rebound.orb.frame;
    FixturePan *shortPull=[FixturePan new];shortPull.fixturePoint=CGPointMake(10,330);shortPull.fixtureState=UIGestureRecognizerStateBegan;[rebound pan:shortPull];
    shortPull.fixturePoint=CGPointMake(30,330);shortPull.fixtureState=UIGestureRecognizerStateChanged;[rebound pan:shortPull];
    shortPull.fixtureState=UIGestureRecognizerStateEnded;[rebound pan:shortPull];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,.6*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        Check(@"droplet-short-release-spring-restores-resting-frame",!rebound.isOpen && !rebound.panel && CGRectEqualToRect(rebound.orb.frame,reboundRest),nil);
    });
    [prefs setObject:nil forKey:@"LCFloatingMenu.orbDropletPull"];
    [prefs setObject:@0 forKey:@"LCFloatingMenu.popAnimation"];
    FMManager *modern=Manager(NO,1,667,ordinary,YES,NO,@"apps");
    FixturePan *modernPull=[FixturePan new];modernPull.fixturePoint=CGPointMake(10,330);modernPull.fixtureState=UIGestureRecognizerStateBegan;[modern pan:modernPull];
    modernPull.fixturePoint=CGPointMake(40,330);modernPull.fixtureState=UIGestureRecognizerStateChanged;[modern pan:modernPull];
    Check(@"water-without-pull-mode-waits-for-release",!modern.panel && ![[modern valueForKey:@"morphDragging"] boolValue],nil);
    modernPull.fixtureState=UIGestureRecognizerStateCancelled;[modern pan:modernPull];
    [prefs setObject:savedPull forKey:@"LCFloatingMenu.orbDropletPull"];
    [prefs setObject:savedPullStyle forKey:@"LCFloatingMenu.orbHandleStyle"];
    [prefs setObject:savedPullPop forKey:@"LCFloatingMenu.popAnimation"];
    FMManager *pan=Manager(NO,1,667,ordinary,NO,NO,@"apps");CGRect saved=pan.orb.frame;PositionWrites=0;
    FixturePan *g=[FixturePan new];g.fixturePoint=CGPointMake(150,180);g.fixtureState=UIGestureRecognizerStateBegan;[pan pan:g];
    g.fixtureState=UIGestureRecognizerStateChanged;g.fixturePoint=CGPointMake(150,210);[pan pan:g];
    UIView *orbGlass=[pan.orb viewWithTag:9202];
    CAShapeLayer *neutralMask=(CAShapeLayer *)orbGlass.layer.mask;
    CGPathRef neutralPath=CGPathCreateCopy(neutralMask.path);
    CGFloat orbW=CGRectGetWidth(orbGlass.bounds),orbH=CGRectGetHeight(orbGlass.bounds);
    BOOL roundedTop=CGPathContainsPoint(neutralPath,NULL,CGPointMake(orbW*.5,.10),NO) &&
                    !CGPathContainsPoint(neutralPath,NULL,CGPointMake(orbW*.05,.10),NO);
    BOOL roundedBottom=CGPathContainsPoint(neutralPath,NULL,CGPointMake(orbW*.5,orbH-.10),NO) &&
                       !CGPathContainsPoint(neutralPath,NULL,CGPointMake(orbW*.95,orbH-.10),NO);
    Check(@"drag-capsule-not-trapezoid",roundedTop && roundedBottom,nil);
    g.fixtureState=UIGestureRecognizerStateChanged;g.fixturePoint=CGPointMake(520,210);[pan pan:g];
    Check(@"drag-crosses-screen-without-flip",CGPathEqualToPath(neutralPath,neutralMask.path) &&
          !pan.left,nil);
    CGPathRelease(neutralPath);
    NSUInteger cancelWrites=PositionWrites;g.fixtureState=UIGestureRecognizerStateCancelled;[pan pan:g];
    Check(@"cancelled-pan-does-not-save-position",PositionWrites==cancelWrites,nil);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,.6*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        Check(@"cancelled-pan-restores-position",CGRectEqualToRect(saved,pan.orb.frame),@{@"saved":NSStringFromCGRect(saved),@"actual":NSStringFromCGRect(pan.orb.frame),@"positionWrites":@(PositionWrites)});
    });
    LCOrbitPreferences *p=[LCOrbitStorage preferences];[p setObject:@YES forKey:@"LCFloatingMenu.roundOrb"];[p setObject:@YES forKey:@"LCFloatingMenu.autoFade"];
    FMManager *legacy=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    Check(@"legacy-round-orb-ignored",legacy.orb.bounds.size.height>legacy.orb.bounds.size.width*2,NSStringFromCGRect(legacy.orb.frame));
    for(NSString *page in @[@"settings",@"diy",@"manage"]) {
        FMManager *m=Manager(NO,1,667,ordinary,NO,YES,page);BOOL removed=YES;
        for(UIView *v in Views(m.panel)) if([v isKindOfClass:UILabel.class]) {NSString *t=((UILabel *)v).text;removed &= ![t containsString:@"圆形微珠"] && ![t containsString:@"闲置贴边待命"];}
        Check([@"removed-controls-" stringByAppendingString:page],removed,nil);Snapshot(m,[@"settings-" stringByAppendingString:page]);
    }
    for(NSString *category in @[@"appearance",@"behavior"]) {
        FMManager *m=Manager(NO,1,667,ordinary,NO,NO,@"apps");
        UIStackView *stack=[[UIStackView alloc] initWithFrame:CGRectMake(20,20,400,620)];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;
        [m.overlayView addSubview:stack];[m populateSettingsCategory:category stack:stack];[stack layoutIfNeeded];
        BOOL removed=YES;for(UIView *v in Views(stack)) if([v isKindOfClass:UILabel.class]) {NSString *t=((UILabel *)v).text;removed &= ![t containsString:@"圆形微珠"] && ![t containsString:@"闲置贴边待命"];}
        Check([@"removed-native-category-" stringByAppendingString:category],removed,nil);Snapshot(m,[@"settings-native-" stringByAppendingString:category]);
    }
    FMManager *style=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    // The sidebar page as it opens on a phone: the handle group, with the capsule docked in the preview.
    id savedSide=[prefs objectForKey:@"LCFloatingMenu.onLeft"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.onLeft"];
    FMManager *dockManager=[FMManager shared];
    UIWindow *dockOldWindow=dockManager.settingsWindow;UINavigationController *dockOldNavigation=dockManager.settingsNavigation;
    UIView *dockOldHost=dockManager.orbPreviewHost,*dockOldPreview=dockManager.dimensionsPreview;
    FMDockSettingsController *dock=PresentDockPage(dockManager,CGSizeMake(375,667));
    UIView *dockPreview=[dock valueForKey:@"preview"];
    UISegmentedControl *dockState=[dock valueForKey:@"stateControl"];
    NSArray<NSString *> *handleKeys=@[@"orbHandleReach",@"orbHandleLength",@"orbCapsuleCorner",@"orbSoftness",@"orbScale",@"orbGlowLength",@"orbGlowBrightness"];
    Check(@"dock-page-opens-on-the-handle-group",[ShownKeys(dock.view,@"FMDockSlider") isEqual:handleKeys],ShownKeys(dock.view,@"FMDockSlider"));
    UISegmentedControl *handleStyle=(UISegmentedControl *)DockControl(dock.view,@"FMDockSegments",@"orbHandleStyle");
    Check(@"dock-style-picker-defaults-to-the-capsule",handleStyle && handleStyle.numberOfSegments==2 && handleStyle.selectedSegmentIndex==0,nil);
    handleStyle.selectedSegmentIndex=1;[dock segmentChanged:handleStyle];
    NSArray<NSString *> *dropletKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"dock-droplet-style-hides-the-corner-slider",dropletKeys.count==6 && ![dropletKeys containsObject:@"orbCapsuleCorner"],dropletKeys);
    handleStyle.selectedSegmentIndex=0;[dock segmentChanged:handleStyle];
    UISlider *reach=(UISlider *)DockControl(dock.view,@"FMDockSlider",@"orbHandleReach");
    Check(@"dock-slider-moves-in-the-dock-steps",reach && reach.minimumValue==14 && reach.maximumValue==34 && reach.value==22,nil);
    reach.value=31.4;[dock sliderChanged:reach];Settle(dock.view);
    Check(@"dock-slider-applies-and-persists",[prefs doubleForKey:@"LCFloatingMenu.orbHandleReach"]==31 && reach.value==31 && fabs([dockPreview viewWithTag:9211].bounds.size.width-31)<.01,@([prefs doubleForKey:@"LCFloatingMenu.orbHandleReach"]));
    UISwitch *pullSwitch=(UISwitch *)DockControl(dock.view,@"FMDockSwitch",@"orbDropletPull");
    if(!pullSwitch) {
        for(UIView *view in Views(dock.view)) if([view isKindOfClass:UIControl.class] && view.tag==1 &&
            [[(UIControl *)view actionsForTarget:dock forControlEvent:UIControlEventTouchUpInside] containsObject:@"headerTapped:"])
            { [dock headerTapped:(UIControl *)view];break; }
        pullSwitch=(UISwitch *)DockControl(dock.view,@"FMDockSwitch",@"orbDropletPull");
    }
    [dock.view layoutIfNeeded];
    UIScrollView *pullScroll=[dock valueForKey:@"scroll"];
    if(pullSwitch) [pullScroll scrollRectToVisible:[pullSwitch convertRect:pullSwitch.bounds toView:pullScroll] animated:NO];
    UIGraphicsImageRenderer *pullRenderer=[[UIGraphicsImageRenderer alloc] initWithSize:dock.view.bounds.size];
    UIImage *pullSettings=[pullRenderer imageWithActions:^(UIGraphicsImageRendererContext *context){[dock.view.layer renderInContext:context.CGContext];}];
    [UIImagePNGRepresentation(pullSettings) writeToFile:[EvidencePath stringByAppendingPathComponent:@"droplet-setting-switch.png"] atomically:YES];
    Check(@"droplet-setting-uses-existing-switch-and-defaults-off",pullSwitch && !pullSwitch.on,nil);
    pullSwitch.on=YES;[dock switchChanged:pullSwitch];
    Check(@"droplet-setting-persists-enabled",pullSwitch && [prefs boolForKey:@"LCFloatingMenu.orbDropletPull"],nil);
    pullSwitch.on=NO;[dock switchChanged:pullSwitch];
    Check(@"droplet-setting-persists-disabled",pullSwitch && ![prefs boolForKey:@"LCFloatingMenu.orbDropletPull"],nil);
    UIControl *trayHeader=nil;
    for(UIView *view in Views(dock.view)) if([view isKindOfClass:UIControl.class] && view.tag==3 &&
        [[(UIControl *)view actionsForTarget:dock forControlEvent:UIControlEventTouchUpInside] containsObject:@"headerTapped:"]) trayHeader=(UIControl *)view;
    [trayHeader sendActionsForControlEvents:UIControlEventTouchUpInside];[dock.view layoutIfNeeded];
    Check(@"dock-tray-group-opens-the-preview",trayHeader && [[dockPreview valueForKey:@"isOpen"] boolValue] && dockState.selectedSegmentIndex==1,nil);
    Check(@"dock-opening-a-group-closes-the-other",![ShownKeys(dock.view,@"FMDockSegments") containsObject:@"orbHandleStyle"] && [ShownKeys(dock.view,@"FMDockSegments") containsObject:@"popAnimation"],ShownKeys(dock.view,@"FMDockSegments"));
    UISegmentedControl *popChoice=(UISegmentedControl *)DockControl(dock.view,@"FMDockSegments",@"popAnimation");
    Check(@"dock-pop-in-choice-defaults-to-one-by-one",popChoice && popChoice.numberOfSegments==3 && popChoice.selectedSegmentIndex==0,nil);
    popChoice.selectedSegmentIndex=2;[dock segmentChanged:popChoice];
    Check(@"dock-pop-in-choice-persists",[prefs doubleForKey:@"LCFloatingMenu.popAnimation"]==2,nil);
    Check(@"dock-pop-off-preview-finishes-without-spring",[dockPreview valueForKey:@"link"]==nil &&
          fabs([[dockPreview valueForKey:@"progress"] doubleValue]-1)<.001,nil);
    for(NSNumber *left in @[@NO,@YES]) {
        FMManager *menu=Manager(NO,1,667,ordinary,left.boolValue,YES,@"apps");
        [menu morphDrawerOpen:YES];
        Check([NSString stringWithFormat:@"dock-pop-off-menu-without-spring-%@",left],menu.panel &&
              ![[menu valueForKey:@"morphActive"] boolValue] && [menu valueForKey:@"morphLink"]==nil,nil);
        menu.isOpen=NO;[menu morphDrawerOpen:NO];
        Check([NSString stringWithFormat:@"dock-pop-off-menu-closes-immediately-%@",left],menu.panel==nil,nil);
    }
    UISwitch *compactSwitch=(UISwitch *)DockControl(dock.view,@"FMDockSwitch",@"compactMode");
    compactSwitch.on=YES;[dock switchChanged:compactSwitch];[dock.view layoutIfNeeded];
    NSArray<NSString *> *compactKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"dock-compact-mode-shows-its-own-icon-size",[compactKeys containsObject:@"menuCompactIconSize"] && ![compactKeys containsObject:@"menuListIconSize"] && [prefs boolForKey:@"LCFloatingMenu.compactMode"],compactKeys);
    compactSwitch.on=NO;[dock switchChanged:compactSwitch];
    NSArray<NSString *> *listKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"dock-list-mode-shows-its-own-icon-size",[listKeys containsObject:@"menuListIconSize"] && ![listKeys containsObject:@"menuCompactIconSize"],listKeys);
    id previousTaskMode=[prefs objectForKey:@"LCFloatingMenu.taskSwitcherMode"];
    [prefs setObject:@2 forKey:@"LCFloatingMenu.taskSwitcherMode"];
    ((void(*)(id,SEL,BOOL))objc_msgSend)(dock,NSSelectorFromString(@"applyVisibilityAnimated:"),NO);
    NSArray<NSString *> *adaptiveDockKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"adaptive-dock-shows-independent-icon-slider",[adaptiveDockKeys containsObject:@"adaptiveDockIconSize"] &&
          ![adaptiveDockKeys containsObject:@"menuListIconSize"] && ![adaptiveDockKeys containsObject:@"menuCompactIconSize"],adaptiveDockKeys);
    UISlider *dockIconSlider=(UISlider *)DockControl(dock.view,@"FMDockSlider",@"adaptiveDockIconSize");
    if(dockIconSlider) {
        dockIconSlider.value=47;
        [dock sliderChanged:(id)dockIconSlider];
        // Persist the staged drag value before reading preference storage.
        ((void(*)(id,SEL))objc_msgSend)(dock,NSSelectorFromString(@"commitStagedSlider"));
        Settle(dock.view);
    }
    Check(@"adaptive-dock-icon-slider-persists",dockIconSlider && [prefs doubleForKey:@"LCFloatingMenu.adaptiveDockIconSize"]==47,nil);
    [prefs setObject:previousTaskMode forKey:@"LCFloatingMenu.taskSwitcherMode"];
    ((void(*)(id,SEL,BOOL))objc_msgSend)(dock,NSSelectorFromString(@"applyVisibilityAnimated:"),NO);
    // Fade: the two fade sliders follow the switch.
    UIControl *opacityHeader=nil;
    for(UIView *view in Views(dock.view)) if([view isKindOfClass:UIControl.class] && view.tag==2 &&
        [[(UIControl *)view actionsForTarget:dock forControlEvent:UIControlEventTouchUpInside] containsObject:@"headerTapped:"]) opacityHeader=(UIControl *)view;
    [opacityHeader sendActionsForControlEvents:UIControlEventTouchUpInside];[dock.view layoutIfNeeded];
    NSArray<NSString *> *fadeKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"dock-fade-sliders-show-while-fading-is-on",[fadeKeys containsObject:@"fadeDelay"] && [fadeKeys containsObject:@"fadedOpacity"] && [fadeKeys containsObject:@"idleAlpha"],fadeKeys);
    UISwitch *fadeSwitch=(UISwitch *)DockControl(dock.view,@"FMDockSwitch",@"idleFade");
    fadeSwitch.on=NO;[dock switchChanged:fadeSwitch];
    NSArray<NSString *> *steadyKeys=ShownKeys(dock.view,@"FMDockSlider");
    Check(@"dock-fade-sliders-hide-when-fading-is-off",![steadyKeys containsObject:@"fadeDelay"] && ![steadyKeys containsObject:@"fadedOpacity"] && [steadyKeys containsObject:@"idleAlpha"],steadyKeys);
    [prefs setObject:@YES forKey:@"LCFloatingMenu.orbDropletPull"];
    // Reset puts every one of the page's settings back.
    [prefs setObject:@44 forKey:@"LCFloatingMenu.menuExtension"];
    [style resetDockSettings];
    Check(@"droplet-reset-restores-disabled-default",![prefs boolForKey:@"LCFloatingMenu.orbDropletPull"],nil);
    Check(@"dock-reset-restores-every-default",[prefs doubleForKey:@"LCFloatingMenu.orbHandleReach"]==22 && [prefs doubleForKey:@"LCFloatingMenu.popAnimation"]==0 &&
          [prefs doubleForKey:@"LCFloatingMenu.menuExtension"]==28 && ![prefs boolForKey:@"LCFloatingMenu.compactMode"] && [prefs boolForKey:@"LCFloatingMenu.idleFade"],nil);
    [dock rebuild];[dock.view layoutIfNeeded];
    UISlider *restored=(UISlider *)DockControl(dock.view,@"FMDockSlider",@"fadeDelay");
    Check(@"dock-page-reads-the-defaults-after-a-reset",restored && restored.value==5 && restored.minimumValue==2 && restored.maximumValue==15,nil);
    dockManager.settingsWindow.hidden=YES;dockManager.settingsWindow.rootViewController=nil;
    dockManager.settingsWindow=dockOldWindow;dockManager.settingsNavigation=dockOldNavigation;
    dockManager.orbPreviewHost=dockOldHost;dockManager.dimensionsPreview=dockOldPreview;
    [prefs setObject:savedSide forKey:@"LCFloatingMenu.onLeft"];
    // The drawer itself at the largest settings the page allows.
    NSDictionary<NSString *,NSNumber *> *largest=@{@"menuExtension":@44,@"menuCornerRadius":@36,@"menuCurveSoftness":@.9,@"menuCompactIconSize":@50,@"menuListIconSize":@44};
    for(NSString *key in largest) [prefs setObject:largest[key] forKey:[@"LCFloatingMenu." stringByAppendingString:key]];
    for(NSNumber *compact in @[@NO,@YES]) for(NSNumber *left in @[@NO,@YES]) {
        FMManager *extreme=Manager(compact.boolValue,1,667,ordinary,left.boolValue,YES,@"apps");
        Check([NSString stringWithFormat:@"menu-extreme-layout-%@-%@",compact,left],extreme.panel && extreme.appsScroll.bounds.size.height>0,nil);
        Snapshot(extreme,[NSString stringWithFormat:@"menu-extreme-%@-%@",compact,left]);
    }
    [style resetDockSettings];
    // What moved to the sidebar page is gone from the root page, and its entry looks like the others.
    UIStackView *appearanceOnly=[UIStackView new];[style populateSettingsCategory:@"appearance" stack:appearanceOnly];
    BOOL relocated=YES;for(UIView *view in Views(appearanceOnly)) if(([view isKindOfClass:UISlider.class] && view.tag>=10 && view.tag<45) ||
        ([view isKindOfClass:UISwitch.class] && (view.tag==16 || view.tag==18))) relocated=NO;
    Check(@"dock-settings-removed-from-appearance",relocated,nil);
    UIStackView *behaviorOnly=[UIStackView new];[style populateSettingsCategory:@"behavior" stack:behaviorOnly];
    BOOL fadeMoved=YES;for(UIView *view in Views(behaviorOnly)) if([view isKindOfClass:UISwitch.class] && view.tag==21) fadeMoved=NO;
    Check(@"fade-switch-moved-off-the-interaction-page",fadeMoved,nil);
    UIControl *entry=nil;for(UIView *view in Views(appearanceOnly)) if([view isKindOfClass:UIControl.class] && [[(UIControl *)view actionsForTarget:style forControlEvent:UIControlEventTouchUpInside] containsObject:@"openDock"]) entry=(UIControl *)view;
    BOOL entryHeight=NO;for(NSLayoutConstraint *constraint in entry.constraints) if(constraint.firstAttribute==NSLayoutAttributeHeight && constraint.constant==65) entryHeight=YES;
    Check(@"dock-entry-uses-settings-card",entryHeight && entry.layer.cornerRadius==16 && [entry viewWithTag:9235]!=nil,nil);

    [prefs removeObjectForKey:@"LCFloatingMenu.orbHandleReach"];
    id savedMode=[prefs objectForKey:@"LCFloatingMenu.appearanceMode"];
    id savedAccent=[prefs objectForKey:@"LCFloatingMenu.accentLight"];
    [prefs setObject:@1 forKey:@"LCFloatingMenu.appearanceMode"];
    FMManager *theme=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    CAGradientLayer *dayCapsule=nil;
    for(UIView *view in Views(theme.orb)) for(CALayer *layer in view.layer.sublayers)
        if([layer.name isEqualToString:@"fm.orb.capsule"]) dayCapsule=(CAGradientLayer *)layer;
    UIColor *dayEdge=dayCapsule.colors.count?[UIColor colorWithCGColor:(__bridge CGColorRef)dayCapsule.colors.firstObject]:nil;
    CGFloat dayWhite=1,dayAlpha=0;[dayEdge getWhite:&dayWhite alpha:&dayAlpha];
    Check(@"day-capsule-has-neutral-contrast",dayCapsule && dayWhite<.1 && dayAlpha>=.12,nil);
    theme.overlayView.backgroundColor=[UIColor colorWithWhite:.95 alpha:1];
    Snapshot(theme,@"collapsed-bead-light");
    UIViewController *themePage=[UIViewController new];UIStackView *themeStack=[UIStackView new];
    [themePage.view addSubview:themeStack];[theme populateSettingsCategory:@"appearance" stack:themeStack];
    theme.settingsNavigation=[[UINavigationController alloc] initWithRootViewController:themePage];
    theme.settingsWindow=[[UIWindow alloc] initWithFrame:CGRectMake(0,0,667,667)];
    theme.settingsWindow.rootViewController=theme.settingsNavigation;
    theme.orbPreviewHost=[[UIView alloc] initWithFrame:theme.settingsWindow.bounds];
    theme.orbPreviewHost.userInteractionEnabled=NO;[theme.settingsWindow addSubview:theme.orbPreviewHost];
    UIColorWell *well=nil;UIButton *themeMode=nil;
    for(UIView *view in Views(themeStack)) {
        if([view isKindOfClass:UIColorWell.class] && view.tag==200) well=(UIColorWell *)view;
        if([view isKindOfClass:UIButton.class] && view.tag==71) themeMode=(UIButton *)view; // the selected (day) mode
    }
    UIView *wellParent=well.superview;UIColor *green=[UIColor colorWithRed:0 green:1 blue:0 alpha:1];
    well.selectedColor=green;[theme themeColorChanged:well];
    Check(@"theme-color-applies-without-replacing-picker",[[UIColor colorWithCGColor:themeMode.layer.borderColor] isEqual:green] && well.superview==wellParent && [prefs objectForKey:@"LCFloatingMenu.accentLight"]!=nil,nil);
    UIView *firstPreview=[theme.orbPreviewHost viewWithTag:9211];
    well.selectedColor=UIColor.redColor;[theme themeColorChanged:well];
    Check(@"theme-color-refreshes-preview-immediately",firstPreview!=[theme.orbPreviewHost viewWithTag:9211] && [[UIColor colorWithCGColor:themeMode.layer.borderColor] isEqual:UIColor.redColor],nil);
    [prefs setObject:savedMode forKey:@"LCFloatingMenu.appearanceMode"];
    [prefs setObject:savedAccent forKey:@"LCFloatingMenu.accentLight"];
    theme.settingsWindow=nil;theme.settingsNavigation=nil;theme.orbPreviewHost=nil;
    dispatch_async(dispatch_get_main_queue(), ^{
    FMManager *snap=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    snap.window.hidden=NO;
    FixturePan *move=[FixturePan new];move.fixturePoint=CGPointMake(640,200);move.fixtureState=UIGestureRecognizerStateBegan;[snap pan:move];
    move.fixturePoint=CGPointMake(640,230);move.fixtureState=UIGestureRecognizerStateChanged;[snap pan:move];
    UIButton *movingOrb=snap.orb;
    Check(@"moving-orb-only-capsule",CGSizeEqualToSize(movingOrb.bounds.size,CGSizeMake(22,80)) && [movingOrb viewWithTag:9204].alpha==0,NSStringFromCGRect(movingOrb.bounds));
    move.fixturePoint=CGPointMake(10,230);[snap pan:move];move.fixtureState=UIGestureRecognizerStateEnded;[snap pan:move];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        UIView *glass=[snap.orb viewWithTag:9202];CALayer *capsule=nil;
        for(CALayer *layer in glass.layer.sublayers) if([layer.name isEqualToString:@"fm.orb.capsule"]) capsule=layer;
        CGFloat markerX=0;for(UIView *view in glass.subviews) if([view.accessibilityIdentifier isEqual:@"fm.orb.update-indicator"]) markerX=view.center.x;
        Check(@"snap-restores-new-side-layout",snap.left && snap.orb!=movingOrb && fabs(capsule.frame.origin.x)<.01 && fabs(markerX-11)<.01 && [snap.orb viewWithTag:9204].alpha==1,@{@"left":@(snap.left),@"new":@(snap.orb!=movingOrb),@"capsule":NSStringFromCGRect(capsule.frame),@"marker":@(markerX),@"backdrop":@([snap.orb viewWithTag:9204].alpha),@"orb":NSStringFromCGRect(snap.orb.bounds)});
        Snapshot(snap,@"orb-after-animated-snap");snap.window.hidden=YES;
    });
    });
    // Exercise the real native settings pages with credentials behind a
    // fixture boundary. A saved token must never become text-field content.
    FMManager *githubHost=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    FMSettingsRootController *githubRoot=[FMSettingsRootController new];
    githubRoot.view.frame=githubHost.overlayView.bounds;
    [githubHost.overlayView addSubview:githubRoot.view];[githubRoot rebuild];
    BOOL hostEntry=NO;
    for(UIView *view in Views(githubRoot.view)) if([view isKindOfClass:UILabel.class])
        hostEntry |= [((UILabel *)view).text isEqual:@"GitHub 访问"];
    Check(@"github-host-access-entry",hostEntry,nil);
    FixtureHost=NO;[githubRoot rebuild];BOOL guestEntry=NO;
    for(UIView *view in Views(githubRoot.view)) if([view isKindOfClass:UILabel.class])
        guestEntry |= [((UILabel *)view).text isEqual:@"GitHub 访问"];
    Check(@"github-guest-access-entry-hidden",!guestEntry,nil);
    FixtureHost=YES;GitHubAccount=@"fixture-account";GitHubHasToken=YES;
    FMSettingsSectionController *githubPage=[[FMSettingsSectionController alloc] initWithSection:@"github"];
    UINavigationController *githubNavigation=[[UINavigationController alloc] initWithRootViewController:githubPage];
    // GeometryWindow intentionally keeps its root view detached for layout
    // fixtures. Credential actions require a presented native page, so give
    // this navigation stack its own visible UIWindow and real containment.
    UIWindow *githubWindow=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    githubWindow.rootViewController=githubNavigation;githubWindow.hidden=NO;
    [githubWindow layoutIfNeeded];[githubPage loadViewIfNeeded];[githubPage rebuild];
    Check(@"github-page-mounted-in-native-window",githubPage.view.window==githubWindow &&
          githubNavigation.topViewController==githubPage,nil);
    BOOL accountVisible=NO,tokenStatusVisible=NO;
    for(UIView *view in Views(githubPage.view)) if([view isKindOfClass:UILabel.class]) {
        accountVisible |= [((UILabel *)view).text containsString:@"fixture-account"];
        tokenStatusVisible |= [((UILabel *)view).text containsString:@"Token：已保存"];
    }
    Check(@"github-page-shows-account-and-token-status",[githubPage.title isEqual:@"GitHub 访问"] &&
          accountVisible && tokenStatusVisible,nil);
    CapturedAlert=nil;if([githubPage respondsToSelector:@selector(editGitHubCredentials)]) [githubPage editGitHubCredentials];
    NSArray<UITextField *> *credentialFields=CapturedAlert.textFields;
    Check(@"github-edit-token-secure-and-never-prefilled",credentialFields.count==2 &&
          [credentialFields[0].text isEqual:@"fixture-account"] && !credentialFields[0].secureTextEntry &&
          credentialFields[1].secureTextEntry && credentialFields[1].text.length==0,nil);
    credentialFields.firstObject.text=@"edited-account";
    InvokeAlertAction(CapturedAlert,@"保存");
    Check(@"github-empty-token-submitted-without-reading-saved-token",GitHubSaves==1 &&
          GitHubSavedEmptyToken && GitHubHasToken && [GitHubAccount isEqual:@"edited-account"],nil);
    if([githubPage respondsToSelector:@selector(clearGitHubCredentials)]) [githubPage clearGitHubCredentials];BOOL destructive=NO;
    for(UIAlertAction *action in CapturedAlert.actions) destructive |= action.style==UIAlertActionStyleDestructive;
    Check(@"github-clear-requires-destructive-confirmation",destructive &&
          [CapturedAlert.title isEqual:@"清除 GitHub 凭据？"],nil);
    InvokeAlertAction(CapturedAlert,@"清除");
    Check(@"github-clear-uses-credential-client",GitHubClears==1 && !GitHubHasToken && !GitHubAccount,nil);
    FixtureHost=NO;NSUInteger readsBefore=GitHubCredentialReads;
    [githubPage rebuild];CapturedAlert=nil;
    if([githubPage respondsToSelector:@selector(editGitHubCredentials)]) [githubPage editGitHubCredentials];
    if([githubPage respondsToSelector:@selector(verifyGitHubConnection)]) [githubPage verifyGitHubConnection];
    if([githubPage respondsToSelector:@selector(clearGitHubCredentials)]) [githubPage clearGitHubCredentials];
    Check(@"github-guest-never-reads-host-credentials",GitHubCredentialReads==readsBefore && !CapturedAlert,nil);
    FixtureHost=YES;GitHubAccount=@"fixture-account";GitHubHasToken=YES;GitHubCompletions=[NSMutableArray array];
    if([githubPage respondsToSelector:@selector(verifyGitHubConnection)]) {
        CapturedAlert=nil;NSUInteger requestsBefore=GitHubRequests;
        [githubPage verifyGitHubConnection];[githubPage verifyGitHubConnection];
        Check(@"github-verification-uses-user-endpoint-and-coalesces",GitHubRequests==requestsBefore+1 &&
              [GitHubRequestedURL isEqual:@"https://api.github.com/user"],nil);
        // Clear while the request is in flight, then deliver its old result.
        [githubPage clearGitHubCredentials];InvokeAlertAction(CapturedAlert,@"清除");CapturedAlert=nil;
        CompleteGitHub(@"fixture-account",200);
        dispatch_async(dispatch_get_main_queue(),^{
            BOOL staleShown=[CapturedAlert.title isEqual:@"GitHub 访问"];
            for(UIView *view in Views(githubPage.view)) if([view isKindOfClass:UILabel.class])
                staleShown |= [((UILabel *)view).text hasPrefix:@"连接成功"];
            Check(@"github-clearing-invalidates-in-flight-verification",!staleShown,nil);
            GitHubAccount=@"expected-account";GitHubHasToken=YES;
            [githubPage verifyGitHubConnection];CompleteGitHub(@"other-account",200);
            dispatch_async(dispatch_get_main_queue(),^{
                Check(@"github-verification-rejects-account-mismatch",[CapturedAlert.message containsString:@"账号不一致"],nil);
                CapturedAlert=nil;GitHubAccount=nil;
                [githubPage verifyGitHubConnection];CompleteGitHub(@"actual-account",200);
                dispatch_async(dispatch_get_main_queue(),^{
                    Check(@"github-verification-shows-actual-login",[CapturedAlert.message containsString:@"actual-account"],nil);
                    CapturedAlert=nil;githubWindow.hidden=YES;githubWindow.rootViewController=nil;
                    RunUpdatePromptTests();
                });
            });
        });
    } else {githubWindow.hidden=YES;githubWindow.rootViewController=nil;RunUpdatePromptTests();}
    NSArray *savedApps=FixtureApps;
    NSMutableDictionary *longName=[savedApps[0] mutableCopy];
    longName[@"title"]=@"一个很长很长的应用名称用来检查开关不会覆盖应用文字";
    NSDictionary *builtin=@{@"identity":@"builtin/SideStore",@"path":@"SideStore",@"title":@"SideStore",@"builtin":@YES};
    FixtureApps=@[longName,savedApps[1],builtin];
    FMManager *autoSettings=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    UIStackView *autoStack=[[UIStackView alloc] initWithFrame:CGRectMake(20,20,360,1000)];
    autoStack.axis=UILayoutConstraintAxisVertical;autoStack.spacing=10;
    [autoSettings.overlayView addSubview:autoStack];
    [autoSettings populateSettingsCategory:@"apps" stack:autoStack];
    CGSize settingsSize=[autoStack systemLayoutSizeFittingSize:CGSizeMake(360,UILayoutFittingCompressedSize.height)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    autoStack.frame=(CGRect){autoStack.frame.origin,settingsSize};[autoStack layoutIfNeeded];
    NSMutableArray<UISwitch *> *autoControls=[NSMutableArray array];BOOL labelsFit=YES;
    for(UIView *view in Views(autoStack)) if([view isKindOfClass:UISwitch.class] &&
        [[(UISwitch *)view actionsForTarget:autoSettings forControlEvent:UIControlEventValueChanged]
            containsObject:@"automaticPiPChanged:"]) {
        UISwitch *control=(UISwitch *)view;[autoControls addObject:control];
        for(UIView *sibling in control.superview.subviews) if([sibling isKindOfClass:UILabel.class])
            labelsFit &= CGRectGetMaxX(sibling.frame)<=CGRectGetMinX(control.frame)-9.99;
    }
    Check(@"auto-pip-real-apps-only",autoControls.count==2 && labelsFit,
          @{@"switchCount":@(autoControls.count),@"longNameDoesNotOverlap":@(labelsFit)});
    NSUInteger titleCount=0;BOOL unified=autoControls.count==2;
    for(UIView *view in Views(autoStack)) if([view isKindOfClass:UILabel.class] &&
        [((UILabel *)view).text isEqual:longName[@"title"]]) titleCount++;
    for(UISwitch *control in autoControls) {
        NSDictionary *target=objc_getAssociatedObject(control,@selector(automaticPiPChanged:));
        BOOL pinFound=NO,dragFound=objc_getAssociatedObject(control.superview,@selector(sortDrag:))==target;
        for(UIView *sibling in control.superview.subviews) {
            if([sibling isKindOfClass:UIControl.class] &&
               [[(UIControl *)sibling actionsForTarget:autoSettings forControlEvent:UIControlEventTouchUpInside]
                   containsObject:@"pinApp:"])
                pinFound=objc_getAssociatedObject(sibling,@selector(pinApp:))==target;
            if(objc_getAssociatedObject(sibling,@selector(sortDrag:)))
                dragFound=objc_getAssociatedObject(sibling,@selector(sortDrag:))==target;
        }
        unified &= pinFound && dragFound;
    }
    Check(@"app-management-one-record-per-app",titleCount==1,@{@"titleOccurrences":@(titleCount)});
    Check(@"app-management-controls-share-target",unified,nil);
    UIView *firstAppRow=autoControls.firstObject.superview;
    UIView *builtinRow=((UIStackView *)firstAppRow.superview).arrangedSubviews.lastObject;
    BOOL builtinPreserved=builtinRow.bounds.size.height==68;
    for(UIView *view in Views(builtinRow)) builtinPreserved &= ![view isKindOfClass:UISwitch.class];
    Check(@"app-management-builtin-keeps-original-row",builtinPreserved,nil);
    for(NSNumber *width in @[@284,@366,@400]) {
        autoStack.frame=CGRectMake(20,20,width.doubleValue,settingsSize.height);[autoStack layoutIfNeeded];
        BOOL fits=YES;
        for(UISwitch *control in autoControls) {
            CGRect rect=control.frame;
            fits &= CGRectGetMinX(rect)>=0 && CGRectGetMaxX(rect)<=control.superview.bounds.size.width &&
                CGRectGetMinY(rect)>=0 && CGRectGetMaxY(rect)<=control.superview.bounds.size.height;
            for(UIView *sibling in control.superview.subviews) if([sibling isKindOfClass:UILabel.class])
                fits &= sibling.frame.size.width>0 && CGRectGetMaxX(sibling.frame)<=CGRectGetMinX(rect)-9.99;
        }
        Check([NSString stringWithFormat:@"app-management-width-%@",width],fits,nil);
    }
    autoStack.frame=CGRectMake(20,20,360,settingsSize.height);[autoStack layoutIfNeeded];
    UISwitch *autoControl=autoControls.firstObject;
    Check(@"auto-pip-default-off",autoControl && !autoControl.isOn && autoControl.enabled,nil);
    Snapshot(autoSettings,@"settings-auto-pip-apps");
    autoControl.on=YES;[autoSettings automaticPiPChanged:autoControl];
    Check(@"auto-pip-exact-app-action",LastAutoPiPTarget==longName &&
          [AutoPiPStates[longName[@"identity"]] boolValue] && ![AutoPiPStates[savedApps[1][@"identity"]] boolValue],nil);
    RejectAutoPiP=YES;CapturedAlert=nil;autoControl.on=NO;
    [autoSettings automaticPiPChanged:autoControl];
    Check(@"auto-pip-rejected-save-restores-switch",autoControl.isOn && CapturedAlert!=nil,nil);
    RejectAutoPiP=NO;
    // A dragged whole row becomes a floating snapshot. Its original 68pt
    // arranged slot visibly empties and travels to the hovered index.
    id orderBeforeMergeTest=[prefs objectForKey:@"LCFloatingMenu.menuOrder"];
    UIView *dragHandle=firstAppRow;
    UIStackView *manageGroup=(UIStackView *)firstAppRow.superview;
    FixtureLongPress *managementDrag=[FixtureLongPress new];
    [dragHandle addGestureRecognizer:managementDrag];
    managementDrag.fixtureState=UIGestureRecognizerStateBegan;
    managementDrag.fixturePoint=CGPointMake(CGRectGetMidX(firstAppRow.frame),CGRectGetMidY(firstAppRow.frame));
    autoSettings.panel=autoStack;
    [autoSettings sortDrag:managementDrag];
    BOOL vacant=firstAppRow.layer.borderWidth>0 &&
        manageGroup.subviews.count>manageGroup.arrangedSubviews.count;
    for(UIView *child in firstAppRow.subviews) vacant &= child.alpha==0;
    Check(@"app-management-drag-creates-vacant-slot",vacant,nil);
    managementDrag.fixtureState=UIGestureRecognizerStateChanged;
    managementDrag.fixturePoint=CGPointMake(CGRectGetMidX(firstAppRow.frame),
        CGRectGetMaxY(builtinRow.frame)+15);
    [autoSettings sortDrag:managementDrag];
    BOOL shifted=[manageGroup.arrangedSubviews indexOfObjectIdenticalTo:firstAppRow]==2;
    Check(@"app-management-drag-animated-vacancy-moves",shifted,nil);
    managementDrag.fixtureState=UIGestureRecognizerStateEnded;
    [autoSettings sortDrag:managementDrag];
    Check(@"app-management-mixed-height-drag",[[prefs objectForKey:@"LCFloatingMenu.menuOrder"]
        isEqual:@[savedApps[1][@"identity"],builtin[@"identity"],longName[@"identity"]]],nil);
    [prefs setObject:orderBeforeMergeTest forKey:@"LCFloatingMenu.menuOrder"];
    FixtureHost=NO;
    FMManager *guestSettings=Manager(NO,1,667,ordinary,NO,NO,@"apps");
    UIStackView *guestStack=[[UIStackView alloc] initWithFrame:CGRectMake(20,20,360,700)];
    guestStack.axis=UILayoutConstraintAxisVertical;guestStack.spacing=10;
    [guestSettings.overlayView addSubview:guestStack];[guestSettings populateSettingsCategory:@"apps" stack:guestStack];
    [guestStack layoutIfNeeded];BOOL guestHasPiP=NO,guestIndependent=NO;
    for(UIView *view in Views(guestStack)) {
        if([view isKindOfClass:UISwitch.class]) guestHasPiP |= [[(UISwitch *)view actionsForTarget:guestSettings
            forControlEvent:UIControlEventValueChanged] containsObject:@"automaticPiPChanged:"];
        if([view isKindOfClass:UILabel.class]) guestIndependent |= [((UILabel *)view).text isEqual:@"当前 App 独立设置"];
    }
    Check(@"app-management-guest-keeps-independent-settings",!guestHasPiP && guestIndependent,nil);
    FixtureHost=YES;FixtureApps=savedApps;
    // Recent ordering is opt-in, uses scoped identities, and never modifies
    // the saved manual order. Only reopening resets scroll, not row refresh.
    FMManager *recency=Manager(NO,1,667,ordinary,NO,YES,@"apps");
    NSArray *manual=[recency orderedAppsForMenu];
    id manualOrderBefore=[prefs objectForKey:@"LCFloatingMenu.menuOrder"];
    NSDictionary *second=FixtureApps[2],*third=FixtureApps[3];
    [prefs setObject:@[third[@"identity"],second[@"identity"]] forKey:@"LCFloatingMenu.recentOpenedAppKeys"];
    Check(@"recent-off-keeps-manual-order",[recency orderedAppsForMenu].firstObject==manual.firstObject,nil);
    [prefs setObject:@YES forKey:@"LCFloatingMenu.recentAppsFirst"];
    NSArray *ordered=[recency orderedAppsForMenu];
    Check(@"recent-on-moves-opened-to-front",ordered.count==manual.count &&
          ordered[0]==third && ordered[1]==second,nil);
    Check(@"recent-on-keeps-manual-preference",
          (manualOrderBefore==nil && [prefs objectForKey:@"LCFloatingMenu.menuOrder"]==nil) ||
          [manualOrderBefore isEqual:[prefs objectForKey:@"LCFloatingMenu.menuOrder"]],nil);
    FixtureCurrent=YES;
    [recency rememberCurrentApp];
    NSArray *savedRecent=[prefs objectForKey:@"LCFloatingMenu.recentOpenedAppKeys"];
    Check(@"recent-current-becomes-first",[savedRecent.firstObject isEqual:FixtureApps[0][@"identity"]] &&
          [recency orderedAppsForMenu].firstObject==FixtureApps[0],nil);
    FixtureCurrent=NO;
    [prefs setObject:@(93) forKey:@"LCFloatingMenu.appsScrollOffset"];
    recency.appsScrollOffset=51;
    [recency loadAppsScroll];
    Check(@"recent-on-open-resets-scroll",fabs(recency.appsScrollOffset)<.01,nil);
    recency.appsScrollOffset=65;
    [recency persistAppsScroll];
    Check(@"recent-on-does-not-overwrite-saved-scroll",
          [[prefs objectForKey:@"LCFloatingMenu.appsScrollOffset"] doubleValue]==93,nil);
    [prefs setObject:@NO forKey:@"LCFloatingMenu.recentAppsFirst"];
    [recency loadAppsScroll];
    Check(@"recent-off-restores-scroll",fabs(recency.appsScrollOffset-93)<.01 &&
          [recency orderedAppsForMenu].firstObject==manual.firstObject,nil);
    FixtureWidth=402;
    FMManager *portrait=Manager(NO,1,874,UIEdgeInsetsMake(62,0,34,0),NO,YES,@"apps");
    Snapshot(portrait,@"normal-portrait");
    id savedSwitcherMode=[prefs objectForKey:@"LCFloatingMenu.taskSwitcherMode"];
    [prefs setInteger:2 forKey:@"LCFloatingMenu.taskSwitcherMode"];
    id previousDockIconSize=[prefs objectForKey:@"LCFloatingMenu.adaptiveDockIconSize"];
    id previousHaptic=[prefs objectForKey:@"LCFloatingMenu.haptic"];
    [prefs setObject:@YES forKey:@"LCFloatingMenu.haptic"];
    [prefs setObject:@49 forKey:@"LCFloatingMenu.adaptiveDockIconSize"];
    Method actualHaptic=class_getInstanceMethod(UIImpactFeedbackGenerator.class,@selector(impactOccurredWithIntensity:));
    Method fixtureHaptic=class_getInstanceMethod(UIImpactFeedbackGenerator.class,
        @selector(fixtureAdaptiveImpactOccurredWithIntensity:));
    Check(@"adaptive-haptic-observer-available",actualHaptic && fixtureHaptic,nil);
    if(actualHaptic && fixtureHaptic) method_exchangeImplementations(actualHaptic,fixtureHaptic);
    SEL adaptiveEntry=@selector(presentInScene:apps:dockIconSize:iconProvider:launchHandler:error:);
    SEL fixtureEntry=@selector(fixturePresentInScene:apps:dockIconSize:iconProvider:launchHandler:error:);
    SwapClass(LCOrbitTaskSwitcher.class,adaptiveEntry,fixtureEntry);
    for(NSNumber *compact in @[@NO,@YES]) {
        FMManager *adaptive=Manager(compact.boolValue,1,874,UIEdgeInsetsMake(62,0,34,0),NO,NO,@"apps");
        NSUInteger before=AdaptivePresentations,scans=MainThreadAppScans,builds=DrawerBuilds;
        NSArray *expected=[adaptive orderedAppsForMenu];
        NSUInteger hapticsBefore=AdaptiveOpenHaptics;
        [adaptive toggle];
        Check(compact.boolValue?@"adaptive-compact-one-tick-on-success":@"adaptive-normal-one-tick-on-success",
              AdaptiveOpenHaptics==hapticsBefore+1 && fabs(AdaptiveHapticIntensity-.45)<.01,nil);
        Check(compact.boolValue?@"adaptive-compact-original-entry":@"adaptive-normal-original-entry",
              AdaptivePresentations==before+1 && !adaptive.panel && !adaptive.isOpen && [AdaptiveApps isEqual:expected] && AdaptiveLaunch!=nil && MainThreadAppScans==scans && DrawerBuilds==builds,nil);
        NSDictionary *blocked=@{@"title":@"Blocked",@"status":@"需要 JIT",@"blockReason":@"needs-jit",@"launchable":@NO};
        UIView *blockedIcon=AdaptiveIconProvider?AdaptiveIconProvider(blocked,AdaptiveIconSize,NO):nil;
        UIView *currentIcon=AdaptiveIconProvider?AdaptiveIconProvider(blocked,AdaptiveIconSize,YES):nil;
        Check(compact.boolValue?@"adaptive-compact-icon-size-from-dock-slider":@"adaptive-normal-icon-size-from-dock-slider",
              fabs(AdaptiveIconSize-49)<.01,nil);
        Check(compact.boolValue?@"adaptive-compact-drawer-artwork":@"adaptive-normal-drawer-artwork",
              AdaptiveIconSize>0 && CGRectGetWidth(blockedIcon.bounds)==AdaptiveIconSize &&
              [blockedIcon.accessibilityValue isEqualToString:@"需要 JIT"] &&
              [currentIcon.accessibilityValue isEqualToString:@"当前"],nil);
        UIView *plainIcon=AdaptiveIconProvider?AdaptiveIconProvider(@{@"launchable":@YES},AdaptiveIconSize,NO):nil;
        UIView *sharedIcon=AdaptiveIconProvider?AdaptiveIconProvider(@{@"launchable":@YES,@"shared":@YES},AdaptiveIconSize,NO):nil;
        Check(compact.boolValue?@"adaptive-compact-shared-and-jit-use-badges":@"adaptive-normal-shared-and-jit-use-badges",
              [sharedIcon.accessibilityValue isEqualToString:@"共享"]&&Views(sharedIcon).count==Views(plainIcon).count+1&&
              Views(blockedIcon).count==Views(plainIcon).count+1,nil);
        hapticsBefore=AdaptiveOpenHaptics;
        adaptive.isOpen=YES;[adaptive draw];
        Check(compact.boolValue?@"adaptive-compact-no-haptic-on-redraw":@"adaptive-normal-no-haptic-on-redraw",
              AdaptiveOpenHaptics==hapticsBefore,nil);
        Check(compact.boolValue?@"adaptive-compact-no-intermediate-drawer":@"adaptive-normal-no-intermediate-drawer",!adaptive.panel && AdaptivePresentations==before+2 && !Actions(adaptive,@"openTaskSwitcher").count,nil);
        FixturePan *pull=[FixturePan new];CGPoint start=adaptive.orb.center;
        pull.fixturePoint=start;pull.fixtureState=UIGestureRecognizerStateBegan;[adaptive pan:pull];
        pull.fixturePoint=CGPointMake(start.x-80,start.y);pull.fixtureState=UIGestureRecognizerStateChanged;[adaptive pan:pull];
        Check(compact.boolValue?@"adaptive-compact-no-haptic-while-dragging":@"adaptive-normal-no-haptic-while-dragging",
              AdaptiveOpenHaptics==hapticsBefore,nil);
        pull.fixtureState=UIGestureRecognizerStateEnded;[adaptive pan:pull];
        Check(compact.boolValue?@"adaptive-compact-one-tick-on-pull-release":@"adaptive-normal-one-tick-on-pull-release",
              AdaptiveOpenHaptics==hapticsBefore+1,nil);
        Check(compact.boolValue?@"adaptive-compact-original-pull":@"adaptive-normal-original-pull",AdaptivePresentations==before+3 && !adaptive.panel && MainThreadAppScans==scans,nil);
        hapticsBefore=AdaptiveOpenHaptics;
        [prefs setObject:@NO forKey:@"LCFloatingMenu.haptic"];
        [adaptive toggle];
        Check(compact.boolValue?@"adaptive-compact-respects-disabled-haptic":@"adaptive-normal-respects-disabled-haptic",
              AdaptiveOpenHaptics==hapticsBefore,nil);
        [prefs setObject:@YES forKey:@"LCFloatingMenu.haptic"];
        RejectAdaptiveEntry=YES;
        [adaptive toggle];
        RejectAdaptiveEntry=NO;
        Check(compact.boolValue?@"adaptive-compact-no-haptic-on-presentation-failure":@"adaptive-normal-no-haptic-on-presentation-failure",
              AdaptiveOpenHaptics==hapticsBefore,nil);
    }
    FMManager *adaptiveSettings=Manager(NO,1,874,UIEdgeInsetsMake(62,0,34,0),NO,NO,@"apps");
    UIStackView *adaptiveStack=[[UIStackView alloc] initWithFrame:CGRectMake(20,20,360,800)];adaptiveStack.axis=UILayoutConstraintAxisVertical;
    [adaptiveSettings.overlayView addSubview:adaptiveStack];[adaptiveSettings populateSettingsCategory:@"behavior" stack:adaptiveStack];
    BOOL hasAdaptiveChoice=NO;
    for(UIView *view in Views(adaptiveStack)) if([view isKindOfClass:UISegmentedControl.class]) {
        UISegmentedControl *segments=(UISegmentedControl *)view;
        if(segments.numberOfSegments==3 && [[segments titleForSegmentAtIndex:2] isEqual:@"自适应"] && segments.selectedSegmentIndex==2) hasAdaptiveChoice=YES;
    }
    Check(@"adaptive-mode-shares-existing-settings-page",hasAdaptiveChoice,nil);
    BOOL hasPresentationChoice=NO;
    UISegmentedControl *presentation=nil;
    for(UIView *view in Views(adaptiveStack)) if([view isKindOfClass:UISegmentedControl.class]) {
        UISegmentedControl *segments=(UISegmentedControl *)view;
        if(segments.numberOfSegments==2 && [[segments titleForSegmentAtIndex:0] isEqual:@"iPhone"] && [[segments titleForSegmentAtIndex:1] isEqual:@"iPad"]) {hasPresentationChoice=YES;presentation=segments;}
    }
    Check(@"adaptive-presentation-chooses-iphone-or-ipad-on-every-device",hasPresentationChoice,nil);
    if(presentation) {
        presentation.selectedSegmentIndex=1;[adaptiveSettings multitaskPresentationChanged:presentation];
        Check(@"adaptive-ipad-choice-persists-from-phone",[[prefs objectForKey:@"LCFloatingMenu.taskSwitcherPresentation"] integerValue]==1,nil);
        presentation.selectedSegmentIndex=0;[adaptiveSettings multitaskPresentationChanged:presentation];
        Check(@"adaptive-iphone-choice-persists-from-phone",[[prefs objectForKey:@"LCFloatingMenu.taskSwitcherPresentation"] integerValue]==0,nil);
        RejectPresentation=YES;presentation.selectedSegmentIndex=1;[adaptiveSettings multitaskPresentationChanged:presentation];
        Check(@"failed-presentation-save-restores-choice",presentation.selectedSegmentIndex==0&&[[prefs objectForKey:@"LCFloatingMenu.taskSwitcherPresentation"] integerValue]==0,nil);RejectPresentation=NO;
    }
    [prefs setObject:savedSwitcherMode forKey:@"LCFloatingMenu.taskSwitcherMode"];
    [prefs setObject:previousDockIconSize forKey:@"LCFloatingMenu.adaptiveDockIconSize"];
    [prefs setObject:previousHaptic forKey:@"LCFloatingMenu.haptic"];
    if(actualHaptic && fixtureHaptic) method_exchangeImplementations(actualHaptic,fixtureHaptic);
    SwapClass(LCOrbitTaskSwitcher.class,adaptiveEntry,fixtureEntry);
    FixtureWidth=667;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3.8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        UIView *bead=[legacy.orb viewWithTag:9202];
        Check(@"legacy-auto-fade-ignored",bead && CGAffineTransformIsIdentity(bead.transform) && bead.alpha>=.99,@{@"alpha":@(bead.alpha),@"transform":NSStringFromCGAffineTransform(bead.transform)});
        RunShapePageTests();
        NSUInteger failures=0;for(NSDictionary *r in Results) if(![r[@"passed"] boolValue]) failures++;
        NSDictionary *report=@{@"kind":@"production-uikit-synthetic-host-fixtures",@"runtime":UIDevice.currentDevice.systemVersion,@"count":@(Results.count),@"failures":@(failures),@"results":Results,@"limitation":@"Real UIKit simulator; synthetic host window dimensions and task state. Does not validate LC SwiftUI host integration, hardware sensor occlusion or actual guest process closure."};
        [[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[EvidencePath stringByAppendingPathComponent:@"result.json"] atomically:YES];
        NSLog(@"DRAWER_TESTS_DONE failures=%lu",(unsigned long)failures);
    });
}
@interface LCOrbitPetBeadView (FixtureClock)
- (void)_stepAtTime:(CFTimeInterval)time;
@end

static void RunPetAndDetailChecks(UIView *view, NSString *folder) {
    FMManager *manager = [FMManager new];
    manager.window = view.window;
    manager.overlayView = [[UIView alloc] initWithFrame:view.bounds];
    [view addSubview:manager.overlayView];
    manager.orbY = .5;
    manager.left = YES;
    manager.apps = @[@{@"title":@"Example", @"bundle":@"test.orbit", @"path":@"Example.app",
        @"folder":folder, @"identity":@"private/Example.app", @"launchable":@YES}];
    manager.settingsNavigation = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    UIImage *art = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(96,96)]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.systemOrangeColor setFill];
            [context fillRect:CGRectMake(0,0,96,96)];
        }];
    NSData *png = UIImagePNGRepresentation(art);
    [png writeToFile:[folder stringByAppendingPathComponent:@"LCAppIconLight.png"] atomically:YES];
    UIStackView *stack = [UIStackView new];
    [manager managePage:stack];
    UIControl *row = nil;
    for (UIView *item in Views(stack)) {
        if ([item.accessibilityIdentifier hasPrefix:@"fm.manage.row."]) row = (UIControl *)item;
    }
    UIImageView *listIcon = (UIImageView *)[row viewWithTag:9233].subviews.firstObject;
    Check(@"list-loads-cached-art", [listIcon isKindOfClass:UIImageView.class] && listIcon.image && !listIcon.image.isSymbolImage, nil);
    [row sendActionsForControlEvents:UIControlEventTouchUpInside];
    LCOrbitAppDetailVC *detail = (LCOrbitAppDetailVC *)manager.settingsNavigation.topViewController;
    if (![detail isKindOfClass:LCOrbitAppDetailVC.class]) {
        Check(@"opens-detail", NO, nil);
        [manager.overlayView removeFromSuperview];
        return;
    }
    [detail loadViewIfNeeded];
    [detail.view layoutIfNeeded];
    UIImageView *detailIcon = (UIImageView *)detail.appIconView.subviews.firstObject;
    Check(@"detail-reuses-list-art", detailIcon.image && detailIcon.image.CGImage == listIcon.image.CGImage &&
        !detail.appIconView.userInteractionEnabled && CGRectGetWidth(detail.appIconView.bounds) == 42, nil);
    for (NSString *channel in @[@"auto", @"source", @"github", @"bound"]) {
        if ([channel isEqual:@"bound"]) [LCOrbitUpdateBinding bindRepo:@"fixture/test" bundleID:@"test.orbit"];
        else [LCOrbitUpdateBinding setChannel:channel bundleID:@"test.orbit"];
        [detail updateSettingsTheme:[detail valueForKey:@"theme"]];
        UIControl *check = (UIControl *)[detail.view viewWithTag:9742];
        BOOL enabled = ![channel isEqual:@"github"];
        Check([@"detail-check-" stringByAppendingString:channel], check && check.enabled == enabled &&
            [check.accessibilityLabel hasSuffix:enabled ? @"检测" : @"需先绑定仓库"] &&
            [[check actionsForTarget:detail forControlEvent:UIControlEventTouchUpInside] containsObject:@"checkUpdate"], nil);
    }
    [LCOrbitUpdateBinding unbindBundleID:@"test.orbit"];
    [LCOrbitUpdateBinding setChannel:@"auto" bundleID:@"test.orbit"];
    NSString *petFolder = [LCOrbitPetStore.defaultStorageDirectory stringByAppendingPathComponent:@"otter"];
    NSString *assets = [petFolder stringByAppendingPathComponent:@"assets"];
    [NSFileManager.defaultManager createDirectoryAtPath:assets withIntermediateDirectories:YES attributes:nil error:NULL];
    [png writeToFile:[assets stringByAppendingPathComponent:@"idle.png"] atomically:YES];
    NSDictionary *theme = @{@"schemaVersion":@1, @"id":@"otter", @"version":@"1", @"author":@"test",
        @"viewBox":@{@"x":@0, @"y":@0, @"width":@96, @"height":@96}, @"states":@{@"idle":@[@"idle.png"]}};
    [[NSJSONSerialization dataWithJSONObject:theme options:0 error:NULL]
        writeToFile:[petFolder stringByAppendingPathComponent:@"theme.json"] atomically:YES];
    LCOrbitPetRuntime *runtime = LCOrbitPetRuntime.sharedRuntime;
    [runtime selectInstalledPet:[LCOrbitPetStore inspectFolderAtPath:petFolder] enableBeadForm:YES];
    [UIView performWithoutAnimation:^{
        [manager drawOrb];
        LCOrbitPetBeadView *pet = [manager valueForKey:@"beadPet"];
        CGFloat width = view.bounds.size.width, size = manager.orb.bounds.size.width;
        CFTimeInterval now = CACurrentMediaTime();
        [pet _stepAtTime:now+11];
        Check(@"pet-docks-outside-left", pet.onLeft && fabs(manager.orb.center.x + size*.1) < .01, nil);
        Check(@"pet-docked-tap-requests-menu", [pet activatePetAtPoint:CGPointZero] &&
              pet.position == LCOrbitPetPositionDocked && manager.orb.center.x < 0, nil);
        [pet _stepAtTime:now+17];
        Check(@"pet-peeks-left", fabs(manager.orb.center.x-size*.35) < .01, nil);
        Check(@"pet-peeking-tap-keeps-timer", [pet activatePetAtPoint:CGPointZero] &&
              pet.position == LCOrbitPetPositionPeeking && fabs(manager.orb.center.x-size*.35) < .01, nil);
        FixturePan *pan = [FixturePan new];
        pan.fixtureState = UIGestureRecognizerStateBegan;
        [manager pan:pan];
        pan.fixtureState = UIGestureRecognizerStateChanged;
        pan.fixtureTranslation = CGPointMake(width,0);
        [manager pan:pan];
        pan.fixtureState = UIGestureRecognizerStateEnded;
        [manager pan:pan];
        Check(@"pet-crosses-to-right", !pet.onLeft && !manager.left && fabs(manager.orb.center.x-width+size*.5+6) < .01, nil);
        [pet _stepAtTime:now+11];
        Check(@"pet-docks-outside-right", fabs(manager.orb.center.x-width-size*.1) < .01, nil);
        [pet _stepAtTime:now+17];
        Check(@"pet-peeks-right", fabs(manager.orb.center.x-width+size*.35) < .01, nil);
        [pet _stepAtTime:now+19];
        Check(@"pet-retracts-right", fabs(manager.orb.center.x-width-size*.1) < .01, nil);
        manager.overlayView.bounds = CGRectMake(12,0,width-60,view.bounds.size.height);
        [manager.orb removeFromSuperview];
        manager.orb = nil;
        [manager drawOrb];
        pet = [manager valueForKey:@"beadPet"];
        CGFloat right = CGRectGetMaxX(manager.overlayView.bounds);
        Check(@"pet-visible-in-offset-host", fabs(manager.orb.center.x-right+size*.5+6) < .01, nil);
        [pet _stepAtTime:CACurrentMediaTime()+11];
        Check(@"pet-dock-in-offset-host", fabs(manager.orb.center.x-right-size*.1) < .01, nil);
        manager.orbPreviewHost = [[UIView alloc] initWithFrame:view.bounds];
        [manager refreshOrbPreview];
        UIView *preview = manager.orbPreviewHost.subviews.firstObject;
        LCOrbitPetBeadView *previewPet = (LCOrbitPetBeadView *)preview.subviews.firstObject;
        [previewPet _stepAtTime:now+11];
        Check(@"settings-preview-docks-right", fabs(preview.center.x-width-size*.1) < .01, nil);
    }];
    NSMutableDictionary *animated = theme.mutableCopy;
    for (NSString *name in @[@"wave.png", @"jump.png", @"drag.png"])
        [png writeToFile:[assets stringByAppendingPathComponent:name] atomically:YES];
    animated[@"miniMode"] = @{@"supported":@NO};
    animated[@"states"] = @{@"idle":@[@"idle.png"], @"attention":@[@"jump.png"], @"waking":@[@"wave.png"]};
    animated[@"reactions"] = @{@"clickLeft":@{@"file":@"wave.png"}, @"clickRight":@{@"file":@"jump.png"},
                               @"drag":@{@"file":@"drag.png"}};
    [[NSJSONSerialization dataWithJSONObject:animated options:0 error:NULL]
        writeToFile:[petFolder stringByAppendingPathComponent:@"theme.json"] atomically:YES];
    [runtime selectInstalledPet:nil enableBeadForm:NO];
    [runtime selectInstalledPet:[LCOrbitPetStore inspectFolderAtPath:petFolder] enableBeadForm:YES];
    LCOrbitPetBeadView *sprite = [manager valueForKey:@"beadPet"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSString *(^asset)(void) = ^{ return (NSString *)[sprite valueForKeyPath:@"lastDecision.actualFile"]; };
        Check(@"pet-static-keeps-deadline", sprite.usesThemeMotion && [sprite valueForKey:@"motionDeadline"] &&
              ![sprite valueForKey:@"displayLink"], nil);
        Check(@"pet-left-click", [sprite activatePetAtPoint:CGPointZero] && [asset() isEqual:@"wave.png"], asset());
        Check(@"pet-right-click", [sprite activatePetAtPoint:CGPointMake(manager.orb.bounds.size.width,0)] &&
              [asset() isEqual:@"jump.png"], asset());
        sprite.menuPresented = YES;
        Check(@"pet-menu-keeps-click", [asset() isEqual:@"jump.png"], asset());
        sprite.menuPresented = NO;
        Check(@"pet-menu-close-feedback", [asset() isEqual:@"wave.png"], asset());
        FixtureLongPress *hold = [FixtureLongPress new];
        [manager.orb addGestureRecognizer:hold];
        hold.fixtureState = UIGestureRecognizerStateBegan;
        [manager hold:hold];
        Check(@"pet-hold-feedback", [asset() isEqual:@"jump.png"], asset());
        hold.fixtureState = UIGestureRecognizerStateEnded;
        [manager hold:hold];
        FixturePan *drag = [FixturePan new];
        [manager.orb addGestureRecognizer:drag];
        drag.fixtureState = UIGestureRecognizerStateBegan;
        [manager pan:drag];
        Check(@"pet-drag-priority", [asset() isEqual:@"drag.png"], asset());
        UIImageView *image = [sprite valueForKey:@"spriteView"];
        drag.fixtureState = UIGestureRecognizerStateChanged;
        drag.fixtureTranslation = CGPointMake(-30,0);
        [manager pan:drag];
        Check(@"pet-turns-left", image.transform.a < 0, nil);
        drag.fixtureTranslation = CGPointMake(-15,0);
        [manager pan:drag];
        Check(@"pet-turns-right", image.transform.a > 0, nil);
        drag.fixtureState = UIGestureRecognizerStateEnded;
        [manager pan:drag];
        Check(@"pet-land-feedback", [asset() isEqual:@"jump.png"], asset());
        [manager.orb sendActionsForControlEvents:UIControlEventTouchUpInside];
        Check(@"pet-tap-opens-menu", manager.isOpen, nil);
        [manager.overlayView removeFromSuperview];
        [runtime selectInstalledPet:nil enableBeadForm:NO];
    });
}

@interface LCAppBannerRootView : UIView
@end
@implementation LCAppBannerRootView
@end

@interface LCAppIconCell : UICollectionViewCell
@end
@implementation LCAppIconCell
@end

@interface LCAppInfo : NSObject
@property(nonatomic,strong) UIImage *art;
@property(nonatomic,copy) NSString *bundlePath;
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic,assign) BOOL success;
@end
@implementation LCAppInfo
- (NSString *)bundleIdentifier { return self.identifier ?: @"test.orbit"; }
- (void)patchExecAndSignIfNeedWithCompletionHandler:(void(^)(bool,NSString *))completion
                                   progressHandler:(void(^)(NSProgress *))progress forceSign:(BOOL)force {
    completion(self.success, self.success ? nil : @"failed");
}
- (UIImage *)iconIsDarkIcon:(BOOL)dark { return self.art; }
@end

@interface LCOrbitGridModelFixture : NSObject
@property(nonatomic,strong) LCAppInfo *appInfo;
@end
@implementation LCOrbitGridModelFixture
- (NSString *)displayName { return @"Example - Name"; }
@end

@interface LCUITweakHelper : NSObject
@end
@implementation LCUITweakHelper
+ (NSArray *)apps {
    static LCOrbitGridModelFixture *model;
    if (!model) {
        model = [LCOrbitGridModelFixture new];
        model.appInfo = [LCAppInfo new];
        model.appInfo.art = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64,64)]
            imageWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:CGRectMake(0,0,64,64)]; }];
    }
    return @[model];
}
@end

static UIView *UpdateOverlay(UIView *view, NSString *name) {
    for (UIView *child in view.subviews) if ([child isKindOfClass:NSClassFromString(name)]) return child;
    return nil;
}

static void RunOfficialInstallChecks(NSString *documents, void (^done)(void)) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSMutableDictionary *updates = [NSMutableDictionary dictionary];
    for (NSString *bundle in @[@"test.first", @"test.second"]) {
        NSString *folder = [documents stringByAppendingPathComponent:[@"Applications/" stringByAppendingString:
            [bundle stringByAppendingPathExtension:@"app"]]];
        [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        NSDictionary *original = @{@"CFBundleIdentifier":bundle, @"CFBundleVersion":@"1"};
        [original writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
        NSString *path = [documents stringByAppendingPathComponent:[bundle stringByAppendingPathExtension:@"ipa"]];
        LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:path];
        NSDictionary *package = @{@"CFBundleIdentifier":bundle, @"CFBundleVersion":@"2"};
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:package format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        [writer addData:data name:@"Payload/Example.app/Info.plist" mode:0600];
        [writer finish];
        updates[bundle] = @{@"bundleId":bundle, @"appName":bundle, @"localVersion":@"1", @"latestVersion":@"2",
            @"downloadURL":[NSURL fileURLWithPath:path].absoluteString, @"kind":@2};
    }
    [LCOrbitStorage setObject:updates forKey:@"updates" module:@"LCOrbit.module.update"];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __block NSUInteger count = 0;
    __block BOOL success = NO;
    NSMutableArray *submitted = [NSMutableArray array];
    id observer = [center addObserverForName:@"InstallAppNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        NSURL *file = note.object[@"url"];
        [submitted addObject:file];
        NSDictionary *package = [LCOrbitUpdateEngine ipaInfoAtPath:file.path];
        NSString *bundle = package[@"CFBundleIdentifier"];
        NSString *folder = [documents stringByAppendingPathComponent:[@"Applications/" stringByAppendingString:
            [bundle stringByAppendingPathExtension:@"app"]]];
        count++;
        Check(@"official-local-url", file.isFileURL && [bundle isEqual:count == 3 ? @"test.second" : @"test.first"], bundle);
        NSString *old = [folder stringByAppendingFormat:@".old-%lu",(unsigned long)count];
        [files moveItemAtPath:folder toPath:old error:NULL];
        [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        [package writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
        LCAppInfo *info = [LCAppInfo new];
        info.bundlePath = folder;
        info.identifier = bundle;
        info.success = success;
        [info patchExecAndSignIfNeedWithCompletionHandler:^(bool result, NSString *error) {
            Check(@"official-result-forwarded", result == success, nil);
            [@{@"installationDate":NSDate.date} writeToFile:[folder stringByAppendingPathComponent:@"LCAppInfo.plist"] atomically:YES];
        } progressHandler:nil forceSign:NO];
    }];
    [LCOrbitUpdateInstall toggleBatch:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        Check(@"official-failure-stops-batch", count == 1 && !LCOrbitUpdateInstall.busy &&
            ![LCOrbitStorage objectForKey:@"versionMap" module:@"LCOrbit.module.update"][@"test.first"], @(count));
        NSString *folder = [documents stringByAppendingPathComponent:@"Applications/test.first.app"];
        [files removeItemAtPath:folder error:NULL];
        [files moveItemAtPath:[folder stringByAppendingString:@".old-1"] toPath:folder error:NULL];
        success = YES;
        [LCOrbitUpdateInstall toggleBatch:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [center removeObserver:observer];
            Check(@"official-two-verified-updates", count == 3 && !LCOrbitUpdateInstall.busy &&
                !LCOrbitUpdateEngine.updates.count, @(count));
            BOOL removed = YES;
            for (NSURL *file in submitted) if ([files fileExistsAtPath:file.path]) removed = NO;
            Check(@"official-temporary-ipa-cleaned", removed && submitted.count == 3, nil);
            done();
        });
    });
}

@interface LCOrbitUpdateSettingsVC (ToggleFixture)
- (void)autoCheckToggled:(UISwitch *)sender;
@end

static void RunUpdateIntegration(UIView *view) {
    LCOrbitPreferences *preferences = LCOrbitStorage.preferences;
    [preferences setBool:NO forKey:@"LCFloatingMenu.builtinSourcesEnabled"];
    [preferences setBool:NO forKey:@"LCFloatingMenu.updateNotifyEnabled"];
    [preferences setInteger:0 forKey:@"LCFloatingMenu.updateCheckScope"];
    NSString *documents = EvidencePath.stringByDeletingLastPathComponent;
    NSString *folder = [documents stringByAppendingPathComponent:@"Applications/Example.app"];
    NSFileManager *files = NSFileManager.defaultManager;
    [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *original = @{@"CFBundleIdentifier":@"test.orbit", @"CFBundleVersion":@"1"};
    NSDictionary *package = @{@"CFBundleIdentifier":@"test.orbit", @"CFBundleVersion":@"2"};
    [original writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
    RunPetAndDetailChecks(view, folder);
    LCOrbitBackupZipWriter *writer = [[LCOrbitBackupZipWriter alloc] initWithPath:[documents stringByAppendingPathComponent:@"Example.ipa"]];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:package format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    Check(@"local-package", [writer addData:data name:@"Payload/Example.app/Info.plist" mode:0600] && [writer finish], nil);
    UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 50, 390, 50)];
    UINavigationItem *item = [[UINavigationItem alloc] initWithTitle:NSLocalizedString(@"lc.appList.myApps",nil)];
    UIBarButtonItem *host = [[UIBarButtonItem alloc] initWithTitle:@"Host" style:UIBarButtonItemStylePlain target:nil action:NULL];
    UIBarButtonItemGroup *group = [host creatingFixedGroup];
    item.trailingItemGroups = @[group];
    bar.items = @[item];
    [view addSubview:bar];
    UINavigationBar *gridBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 100, 390, 50)];
    UINavigationItem *gridItem = [[UINavigationItem alloc] initWithTitle:item.title];
    UIBarButtonItem *link = [[UIBarButtonItem alloc] initWithTitle:@"Link" style:UIBarButtonItemStylePlain target:nil action:NULL];
    gridItem.rightBarButtonItems = @[link];
    gridBar.items = @[gridItem];
    [view addSubview:gridBar];
    LCAppIconCell *cell = [[LCAppIconCell alloc] initWithFrame:CGRectMake(0,170,90,100)];
    LCOrbitGridModelFixture *model = LCUITweakHelper.apps.firstObject;
    UIImageView *gridImage = [[UIImageView alloc] initWithFrame:CGRectMake(8,8,64,64)];
    gridImage.image = [model.appInfo iconIsDarkIcon:NO];
    cell.accessibilityLabel = model.displayName;
    [cell.contentView addSubview:gridImage];
    [view addSubview:cell];
    LCAppBannerRootView *banner = [[LCAppBannerRootView alloc] initWithFrame:CGRectMake(0,290,320,90)];
    UILabel *versionLabel = [UILabel new];
    versionLabel.text = @"1 - test.orbit";
    [banner addSubview:versionLabel];
    [banner addSubview:[[UIImageView alloc] initWithFrame:CGRectMake(8,8,60,60)]];
    [view addSubview:banner];
    LCOrbitStartUpdateHost();
    LCOrbitStartUpdateHost();
    Check(@"uikit-toolbar-preserved", gridItem.rightBarButtonItems.count == 2 && gridItem.rightBarButtonItems.firstObject == link, nil);
    gridItem.rightBarButtonItems = @[link];
    LCOrbitRefreshUpdateBadges();
    LCOrbitRefreshUpdateBadges();
    Check(@"uikit-toolbar-rebuilt-once", gridItem.rightBarButtonItems.count == 2 && gridItem.rightBarButtonItems.firstObject == link, nil);
    Check(@"single-host-group-preserved", item.trailingItemGroups.count == 2 && [item.trailingItemGroups containsObject:group], nil);
    UIButton *button = (UIButton *)item.trailingItemGroups.firstObject.barButtonItems.firstObject.customView;
    Check(@"empty-queue-check-enabled", button.enabled && [button.accessibilityLabel isEqual:@"立即检测"], nil);
    LCOrbitUpdateSettingsVC *settings = [[LCOrbitUpdateSettingsVC alloc] initWithTheme:[LCOrbitSettingsTheme new]];
    UISwitch *toggle = [UISwitch new];
    void (^setAutomatic)(BOOL) = ^(BOOL enabled) {
        toggle.on = enabled;
        [settings autoCheckToggled:toggle];
    };
    UIBarButtonItem *queueEntry = item.trailingItemGroups.firstObject.barButtonItems.firstObject;
    UIBarButtonItem *gridEntry = gridItem.rightBarButtonItems.lastObject;
    __block NSUInteger requests = 0;
    __block NSString *scenario = @"busy";
    __block NSMutableDictionary *cancelledTicket = nil;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __block NSUInteger duplicateSubmissions = 0;
    id duplicateObserver = [center addObserverForName:@"InstallAppNotification" object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) { duplicateSubmissions++; }];
    id observer = [center addObserverForName:@"LCOrbit.InstallRequest" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        NSMutableDictionary *ticket = note.object;
        if ([scenario isEqual:@"busy"]) {
            ticket[@"status"] = @"busy";
            return;
        }
        if ([scenario isEqual:@"cancel"]) {
            ticket[@"status"] = @"accepted";
            cancelledTicket = ticket;
            return;
        }
        if ([scenario isEqual:@"failure"]) {
            ticket[@"status"] = @"accepted";
            cancelledTicket[@"status"] = @"installed";
            [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbit.InstallResult" object:cancelledTicket];
            Check(@"late-result-does-not-advance-new-queue", LCOrbitUpdateInstall.busy, nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                [files removeItemAtURL:ticket[@"file"] error:NULL];
                ticket[@"status"] = @"failed";
                [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbit.InstallResult" object:ticket];
            });
            return;
        }
        requests++;
        Check(@"validated-handoff", [ticket[@"bundle"] isEqual:@"test.orbit"] && [ticket[@"version"] isEqual:@"2"], nil);
        ticket[@"status"] = @"accepted";
        dispatch_async(dispatch_get_main_queue(), ^{
            [files moveItemAtPath:folder toPath:[folder stringByAppendingString:@".old"] error:NULL];
            [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
            [package writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
            [files removeItemAtURL:ticket[@"file"] error:NULL];
            ticket[@"status"] = @"installed";
            [NSNotificationCenter.defaultCenter postNotificationName:@"LCOrbit.InstallResult" object:ticket];
        });
    }];
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        Check(@"local-update-visible", LCOrbitHasAppUpdates() && button.enabled, nil);
        Check(@"banner-badge", UpdateOverlay(banner, @"LCOrbitUpdateBadge") != nil, nil);
        Check(@"cached-grid-image-badge", UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge") != nil, nil);
        setAutomatic(NO);
        Check(@"disabled-hides-update-buttons", queueEntry.hidden && gridEntry.hidden &&
              !host.hidden && !link.hidden, nil);
        Check(@"disabled-hides-badges-keeps-cache", LCOrbitHasAppUpdates() &&
              !UpdateOverlay(banner, @"LCOrbitUpdateBadge") && !UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge"), nil);
        LCOrbitStartUpdateHost();
        Check(@"disabled-survives-host-refresh", queueEntry.hidden && gridEntry.hidden &&
              !UpdateOverlay(banner, @"LCOrbitUpdateBadge"), nil);
        setAutomatic(YES);
        Check(@"enabled-restores-update-controls", !queueEntry.hidden && !gridEntry.hidden &&
              item.trailingItemGroups.count == 2 && gridItem.rightBarButtonItems.count == 2 &&
              UpdateOverlay(banner, @"LCOrbitUpdateBadge") && UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge"), nil);
        [cell prepareForReuse];
        Check(@"grid-reuse-clears-overlays", !UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge") &&
            !UpdateOverlay(cell.contentView, @"LCOrbitIconMask"), nil);
        gridImage.image = [UIImage systemImageNamed:@"app"];
        LCOrbitRefreshUpdateBadges();
        Check(@"grid-unknown-image-not-bound-by-title", !UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge"), nil);
        gridImage.image = [model.appInfo iconIsDarkIcon:YES];
        LCOrbitRefreshUpdateBadges();
        Check(@"reconfigured-grid-badge", UpdateOverlay(cell.contentView, @"LCOrbitUpdateBadge") != nil, nil);
        [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            Check(@"busy-host-stops-queue", !LCOrbitUpdateInstall.busy && LCOrbitHasAppUpdates(), nil);
            scenario = @"cancel";
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            Check(@"awaiting-host", LCOrbitUpdateInstall.busy && cancelledTicket != nil, nil);
            UIView *gridMask = UpdateOverlay(cell.contentView, @"LCOrbitIconMask");
            Check(@"grid-progress-mask", gridMask && !gridMask.hidden && CGRectEqualToRect(gridMask.frame, gridImage.frame), nil);
            setAutomatic(NO);
            Check(@"disabled-preserves-install-progress", LCOrbitUpdateInstall.busy && gridEntry.hidden &&
                  gridMask.superview == cell.contentView && !gridMask.hidden, nil);
            setAutomatic(YES);
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            Check(@"cancel-stops-queue", !LCOrbitUpdateInstall.busy && [cancelledTicket[@"cancelled"] boolValue], nil);
            if (cancelledTicket) [files removeItemAtURL:cancelledTicket[@"file"] error:NULL];
            scenario = @"failure";
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            Check(@"failed-install-keeps-badge", !LCOrbitUpdateInstall.busy && LCOrbitHasAppUpdates(), nil);
            scenario = @"success";
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 7*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [center removeObserver:observer];
            [center removeObserver:duplicateObserver];
            Check(@"custom-host-never-double-posts", duplicateSubmissions == 0, @(duplicateSubmissions));
            Check(@"single-install", requests == 1 && !LCOrbitUpdateInstall.busy, @(requests));
            Check(@"installed-badge-removed", !LCOrbitHasAppUpdates(), nil);
            Check(@"verified-version-recorded", [[LCOrbitStorage objectForKey:@"versionMap" module:@"LCOrbit.module.update"][@"test.orbit"][@"plist"] isEqual:@"2"], nil);
            RunOfficialInstallChecks(documents, ^{
            NSUInteger failures = 0;
            for (NSDictionary *result in Results) if (![result[@"passed"] boolValue]) failures++;
            NSDictionary *report = @{@"runtime":UIDevice.currentDevice.systemVersion, @"count":@(Results.count),
                @"failures":@(failures), @"results":Results};
            [[NSJSONSerialization dataWithJSONObject:report options:0 error:NULL] writeToFile:[EvidencePath stringByAppendingPathComponent:@"result.json"] atomically:YES];
            });
        });
    });
}

@interface DrawerController : UIViewController @end
@implementation DrawerController
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];static BOOL ran=NO;if(ran)return;ran=YES;
    NSString *home=NSHomeDirectory();setenv("LC_HOME_PATH",home.UTF8String,1);EvidencePath=[home stringByAppendingPathComponent:@"Documents/DrawerEvidence"];
    [NSFileManager.defaultManager createDirectoryAtPath:EvidencePath withIntermediateDirectories:YES attributes:nil error:nil];
    Results=[NSMutableArray array];Managers=[NSMutableArray array];AutoPiPStates=[NSMutableDictionary dictionary];GitHubCompletions=[NSMutableArray array];NSMutableArray *apps=[NSMutableArray array];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--update-only"]) {
        RunUpdateIntegration(self.view);
        return;
    }
    for(NSUInteger i=0;i<8;i++) {NSString *folder=[home stringByAppendingFormat:@"/Documents/Fixture%lu.app",(unsigned long)i];[NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];[@{@"CFBundleName":[NSString stringWithFormat:@"App %lu",(unsigned long)i]} writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:YES];[apps addObject:@{@"folder":folder,@"title":[NSString stringWithFormat:@"App %lu",(unsigned long)i],@"identity":folder,@"path":folder,@"launchable":@YES}];}FixtureApps=apps;
    SwapClass(LCOrbitGuestService.class,@selector(installedApps),@selector(fixtureApps));SwapClass(LCOrbitGuestService.class,@selector(isCurrentGuest:),@selector(fixtureCurrent:));
    SwapClass(LCOrbitMultitask.class,@selector(isCurrentGuest:),@selector(fixtureCurrent:));SwapClass(LCOrbitMultitask.class,@selector(isRunningGuest:),@selector(fixtureRunning:));SwapClass(LCOrbitMultitask.class,@selector(closeGuest:error:),@selector(fixtureClose:error:));SwapClass(LCOrbitMultitask.class,@selector(isEnabled),@selector(fixtureEnabled));SwapClass(LCOrbitMultitask.class,@selector(setTaskSwitcherPresentation:error:),@selector(fixtureSetTaskSwitcherPresentation:error:));SwapClass(LCOrbitHost.class,@selector(isHostUI),@selector(fixtureHost));
    SwapClass(LCOrbitMultitask.class,@selector(automaticPiPEnabledForGuest:),@selector(fixtureAutoPiP:));
    SwapClass(LCOrbitMultitask.class,@selector(setAutomaticPiPEnabled:forGuest:error:),@selector(fixtureSetAutoPiP:forGuest:error:));
    SwapClass(LCOrbitTweakSync.class,@selector(pluginInventory),@selector(fixturePluginInventory));
    if([LCOrbitTweakSync respondsToSelector:@selector(automaticSyncEnabledForPlugin:)])
        SwapClass(LCOrbitTweakSync.class,@selector(automaticSyncEnabledForPlugin:),@selector(fixtureAutomaticSyncEnabledForPlugin:));
    if([LCOrbitTweakSync respondsToSelector:@selector(setAutomaticSyncEnabled:forPlugin:error:)])
        SwapClass(LCOrbitTweakSync.class,@selector(setAutomaticSyncEnabled:forPlugin:error:),@selector(fixtureSetAutomaticSyncEnabled:forPlugin:error:));
    SwapClass(LCOrbitTweakSync.class,@selector(syncAutomaticallyIfNeeded),@selector(fixtureSyncAutomaticallyIfNeeded));
    SwapClass(LCOrbitTweakCenter.class,@selector(pluginInfo:shared:),@selector(fixturePluginInfo:shared:));
    if([LCOrbitGitHub respondsToSelector:NSSelectorFromString(@"downloadReleaseAsset:progress:completion:")])
        SwapClass(LCOrbitGitHub.class,NSSelectorFromString(@"downloadReleaseAsset:progress:completion:"),@selector(fixtureDownloadReleaseAsset:progress:completion:));
    SwapClass(LCOrbitPluginUpdater.class,@selector(installDownloadedPlugin:expectedSHA256:error:),@selector(fixtureInstallDownloadedPlugin:expectedSHA256:error:));
    SwapClass(LCOrbitPluginUpdater.class,@selector(installDownloadedPluginAndSign:expectedSHA256:completion:),@selector(fixtureInstallDownloadedPluginAndSign:expectedSHA256:completion:));
    SwapClass(LCOrbitPluginUpdater.class,@selector(restartHostAfterSignedUpdate:),@selector(fixtureRestartHostAfterSignedUpdate:));
    SwapClass(LCOrbitStorage.class,@selector(lastError),@selector(fixtureLastError));
    SwapClass(LCOrbitGitHub.class,@selector(accountWithError:),@selector(fixtureAccountWithError:));
    SwapClass(LCOrbitGitHub.class,@selector(hasTokenWithError:),@selector(fixtureHasTokenWithError:));
    SwapClass(LCOrbitGitHub.class,@selector(saveAccount:token:error:),@selector(fixtureSaveAccount:token:error:));
    SwapClass(LCOrbitGitHub.class,@selector(clearCredentialsWithError:),@selector(fixtureClearCredentialsWithError:));
    SwapClass(LCOrbitGitHub.class,@selector(requestForURL:timeout:error:),@selector(fixtureRequestForURL:timeout:error:));
    SwapClass(LCOrbitGitHub.class,@selector(performRequest:completion:),@selector(fixturePerformRequest:completion:));
    SwapInstance(LCOrbitPreferences.class,@selector(setObject:forKey:),@selector(fixtureSetObject:forKey:));SwapInstance(UIViewController.class,@selector(presentViewController:animated:completion:),@selector(fixturePresent:animated:completion:));
    SwapInstance(FMManager.class,@selector(buildPanel),@selector(fixtureBuildPanel));
    SwapInstance(FMManager.class,@selector(applyDropletPull:offsetY:),@selector(fixtureApplyDropletPull:offsetY:));
    if([NSProcessInfo.processInfo.arguments containsObject:@"--drawer-performance"] ||
       [NSProcessInfo.processInfo.arguments containsObject:@"--water-popup-only"] ||
       [NSProcessInfo.processInfo.arguments containsObject:@"--droplet-drag-only"]) {
        SwapInstance(LCOrbitPreferences.class,@selector(objectForKey:),@selector(fixtureObjectForKey:));
        SwapInstance(LCOrbitPreferences.class,@selector(dictionaryRepresentation),@selector(fixtureDictionaryRepresentation));
        RunDrawerPerformanceTests();
    } else RunTests();
}
@end
@interface DrawerDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation DrawerDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[DrawerController new];[self.window makeKeyAndVisible];return YES;}
@end
int main(int argc,char **argv) {@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(DrawerDelegate.class));}}
