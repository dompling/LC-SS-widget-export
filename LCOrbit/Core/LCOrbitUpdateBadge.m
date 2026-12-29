#import "LCOrbitUpdateBadge.h"
#import "LCOrbitUpdateInstall.h"
#import "LCOrbitUpdateInstallPolicy.h"
#import "LCOrbitUpdateEngine.h"
#import "LCOrbitMigration.h"
#import <objc/message.h>
#import <objc/runtime.h>

NSNotificationName const LCOrbitUpdateAvailabilityDidChange = @"LCOrbitUpdateAvailabilityDidChange";
static NSDictionary<NSString *, NSDictionary *> *updates;
static NSHashTable<UIView *> *hosts;
static NSHashTable<UINavigationBar *> *bars;
static char imageKey, overlayKey, buttonKey;
static BOOL versionStyle;

BOOL LCOrbitHasAppUpdates(void) {
    return updates.count > 0;
}

BOOL LCOrbitIsAppsBar(UINavigationBar *bar) {
    return bar.window && !bar.hidden && [bar.topItem.title isEqual:NSLocalizedString(@"lc.appList.myApps", nil)];
}

static void UpdateToolbar(UINavigationBar *bar) {
    if (!LCOrbitIsAppsBar(bar)) return;
    [bars addObject:bar];
    UINavigationItem *item = bar.topItem;
    UIBarButtonItem *entry = objc_getAssociatedObject(item, &buttonKey);
    if (!entry) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.frame = CGRectMake(0, 0, 42, 42);
        UILabel *count = [[UILabel alloc] initWithFrame:CGRectMake(24, 0, 21, 17)];
        count.textColor = UIColor.whiteColor;
        count.backgroundColor = UIColor.systemRedColor;
        count.font = [UIFont boldSystemFontOfSize:11];
        count.textAlignment = NSTextAlignmentCenter;
        count.clipsToBounds = YES;
        count.layer.cornerRadius = 8.5;
        count.tag = 9026;
        [button addSubview:count];
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
            UIView *view = action.sender;
            while (view && ![view isKindOfClass:UINavigationBar.class]) view = view.superview;
            if (view) [LCOrbitUpdateInstall toggleBatch:(UINavigationBar *)view];
        }] forControlEvents:UIControlEventTouchUpInside];
        entry = [[UIBarButtonItem alloc] initWithCustomView:button];
        objc_setAssociatedObject(item, &buttonKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIButton *button = (UIButton *)entry.customView;
    UILabel *count = [button viewWithTag:9026];
    BOOL busy = LCOrbitUpdateInstall.busy;
    count.hidden = busy || !updates.count;
    count.text = updates.count > 99 ? @"99+" : @(updates.count).stringValue;
    button.enabled = busy || updates.count;
    button.accessibilityLabel = busy ? @"停止更新" : @"批量更新";
    [button setImage:[UIImage systemImageNamed:busy ? @"stop.circle" : @"arrow.triangle.2.circlepath"]
            forState:UIControlStateNormal];
    if (item.rightBarButtonItems.count && ![item.rightBarButtonItems containsObject:entry])
        item.rightBarButtonItems = [item.rightBarButtonItems arrayByAddingObject:entry];
}

@interface LCOrbitUpdateBadge : UIButton
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) UIView *maskOverlay;
@end

@implementation LCOrbitUpdateBadge
- (void)showMenu {
    UIViewController *presenter = self.window.rootViewController;
    while (presenter.presentedViewController) presenter = presenter.presentedViewController;
    if (presenter && self.bundleID) LCOrbitShowUpdate(presenter, self.bundleID);
}
@end

static void UpdateIcon(UIView *host) {
    [hosts addObject:host];
    LCOrbitUpdateBadge *badge = objc_getAssociatedObject(host, &overlayKey);
    UIImageView *icon = nil;
    NSString *bundle = nil;
    NSMutableArray *views = [NSMutableArray arrayWithObject:host];
    while (views.count) {
        UIView *view = views.lastObject;
        [views removeLastObject];
        if (view == badge || view == badge.maskOverlay) continue;
        if ([view isKindOfClass:UILabel.class]) {
            NSString *label = [(UILabel *)view text];
            NSRange separator = [label rangeOfString:@" - " options:NSBackwardsSearch];
            if (separator.length) bundle = [label substringFromIndex:NSMaxRange(separator)];
        }
        if ([view isKindOfClass:UIImageView.class]) {
            CGSize size = view.bounds.size;
            if (size.width >= 36 && fabs(size.width - size.height) < 8 &&
                size.width > icon.bounds.size.width) icon = (UIImageView *)view;
        }
        [views addObjectsFromArray:view.subviews];
    }
    bundle = bundle ?: objc_getAssociatedObject(icon.image, &imageKey);
    NSDictionary *update = bundle ? updates[bundle] : nil;
    LCOrbitUpdateProgress *progress = bundle ? [LCOrbitUpdateInstall progressForBundle:bundle] : nil;
    if (!icon || (!update && !progress.showsMask)) {
        [badge removeFromSuperview];
        [badge.maskOverlay removeFromSuperview];
        badge.bundleID = nil;
        return;
    }
    if (!badge) {
        badge = [LCOrbitUpdateBadge buttonWithType:UIButtonTypeCustom];
        [badge addTarget:badge action:@selector(showMenu) forControlEvents:UIControlEventTouchUpInside];
        badge.layer.zPosition = 100;
        badge.titleLabel.font = [UIFont boldSystemFontOfSize:11];
        badge.titleLabel.adjustsFontSizeToFitWidth = YES;
        badge.backgroundColor = UIColor.systemRedColor;
        UILabel *mask = [UILabel new];
        mask.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.62];
        mask.textColor = UIColor.whiteColor;
        mask.font = [UIFont boldSystemFontOfSize:12];
        mask.textAlignment = NSTextAlignmentCenter;
        mask.adjustsFontSizeToFitWidth = YES;
        mask.clipsToBounds = YES;
        mask.layer.zPosition = 99;
        badge.maskOverlay = mask;
        objc_setAssociatedObject(host, &overlayKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect rect = [icon convertRect:icon.bounds toView:host];
    badge.bundleID = bundle;
    badge.hidden = progress.showsMask;
    UILabel *mask = (UILabel *)badge.maskOverlay;
    mask.hidden = !progress.showsMask;
    mask.frame = rect;
    mask.layer.cornerRadius = icon.layer.cornerRadius;
    mask.text = progress.caption;
    NSString *version = OrbitBadgeVersion(update[@"latestVersion"]);
    NSString *title = versionStyle ? version : nil;
    [badge setTitle:title forState:UIControlStateNormal];
    badge.accessibilityLabel = [NSString stringWithFormat:@"%@ 有更新 %@", bundle, version];
    CGFloat height = title.length ? 19 : 15;
    CGFloat width = title.length ? MIN(75, MAX(30, badge.titleLabel.intrinsicContentSize.width + 10)) : height;
    badge.layer.cornerRadius = height / 2;
    badge.frame = CGRectMake(MAX(0, MIN(CGRectGetWidth(host.bounds)-width, CGRectGetMaxX(rect)-width+8)),
                             MAX(0, CGRectGetMinY(rect)-8), width, height);
    if (mask.superview != host) [host addSubview:mask];
    if (badge.superview != host) [host addSubview:badge];
}

void LCOrbitRefreshUpdateBadges(void) {
    for (UIView *host in hosts.allObjects) if (host.window) UpdateIcon(host);
    for (UINavigationBar *bar in bars.allObjects) UpdateToolbar(bar);
}

static Class OrbitViewClass(NSString *suffix) {
    for (NSString *prefix in @[@"", @"LiveContainerSwiftUI.", @"LiveContainer."]) {
        Class cls = NSClassFromString([prefix stringByAppendingString:suffix]);
        if (cls) return cls;
    }
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    Class result = Nil;
    for (unsigned int index = 0; index < count; index++) {
        NSString *name = [NSString stringWithUTF8String:class_getName(classes[index])];
        if ([name hasSuffix:suffix]) { result = classes[index]; break; }
    }
    free(classes);
    return result;
}

static void ObserveLayout(Class cls, BOOL toolbar) {
    SEL selector = @selector(layoutSubviews);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    void (*original)(UIView *, SEL) = (void *)method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        original(view, selector);
        if (!view.window) return;
        if (!toolbar) {
            UpdateIcon(view);
        } else {
            UINavigationBar *bar = (UINavigationBar *)view;
            UIBarButtonItem *entry = objc_getAssociatedObject(bar.topItem, &buttonKey);
            if (LCOrbitIsAppsBar(bar) && (!entry || ![bar.topItem.rightBarButtonItems containsObject:entry]))
                dispatch_async(dispatch_get_main_queue(), ^{ UpdateToolbar(bar); });
        }
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
}

static void ReloadUpdates(void) {
    updates = LCOrbitModulesEnabled() ? LCOrbitUpdateEngine.updates : @{};
    versionStyle = [[LCOrbitStorage preferences] boolForKey:@"LCFloatingMenu.updateBadgeStyle"];
    LCOrbitRefreshUpdateBadges();
    [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitUpdateAvailabilityDidChange object:nil
        userInfo:@{@"available":@(LCOrbitHasAppUpdates())}];
}

void LCOrbitStartUpdateHost(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ LCOrbitStartUpdateHost(); });
        return;
    }
    if (!LCOrbitModulesEnabled()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        hosts = NSHashTable.weakObjectsHashTable;
        bars = NSHashTable.weakObjectsHashTable;
        Class banner = OrbitViewClass(@"LCAppBannerRootView");
        Class cell = OrbitViewClass(@"LCAppIconCell");
        Class info = NSClassFromString(@"LCAppInfo");
        SEL selector = NSSelectorFromString(@"iconIsDarkIcon:");
        Method method = class_getInstanceMethod(info, selector);
        if (cell && method) {
            UIImage *(*original)(id, SEL, BOOL) = (void *)method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^UIImage *(id app, BOOL dark) {
                UIImage *image = original(app, selector, dark);
                SEL getID = NSSelectorFromString(@"bundleIdentifier");
                if (image && [app respondsToSelector:getID]) {
                    NSString *bundle = ((id (*)(id, SEL))objc_msgSend)(app, getID);
                    objc_setAssociatedObject(image, &imageKey, bundle, OBJC_ASSOCIATION_COPY_NONATOMIC);
                }
                return image;
            });
            class_replaceMethod(info, selector, replacement, method_getTypeEncoding(method));
        }
        ObserveLayout(banner, NO);
        ObserveLayout(cell, NO);
        ObserveLayout(UINavigationBar.class, YES);
        [NSNotificationCenter.defaultCenter addObserverForName:LCOrbitUpdatesDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { ReloadUpdates(); }];
        NSMutableArray *views = [NSMutableArray array];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if ([scene isKindOfClass:UIWindowScene.class]) [views addObjectsFromArray:((UIWindowScene *)scene).windows];
        while (views.count) {
            UIView *view = views.lastObject;
            [views removeLastObject];
            if ([view isKindOfClass:banner] || [view isKindOfClass:cell]) [hosts addObject:view];
            if ([view isKindOfClass:UINavigationBar.class]) [bars addObject:(UINavigationBar *)view];
            [views addObjectsFromArray:view.subviews];
        }
    });
    [LCOrbitUpdateEngine revalidate];
    ReloadUpdates();
}
