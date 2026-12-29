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

static char queueObserverKey;
static void RefreshQueueButton(void);
static __weak UINavigationItem *gQueueItem;
static __weak UINavigationBar *gQueueBar;

@interface LCOrbitQueueButton : UIButton
@property(nonatomic,strong) UILabel *countLabel;
@end
@implementation LCOrbitQueueButton
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 40, 32)])) {
        [self setImage:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"]
              forState:UIControlStateNormal];
        [self addTarget:self action:@selector(beginQueue)
       forControlEvents:UIControlEventTouchUpInside];
        _countLabel = [UILabel new];
        _countLabel.backgroundColor = UIColor.systemRedColor;
        _countLabel.textColor = UIColor.whiteColor;
        _countLabel.font = [UIFont boldSystemFontOfSize:11];
        _countLabel.textAlignment = NSTextAlignmentCenter;
        _countLabel.layer.cornerRadius = 8;
        _countLabel.clipsToBounds = YES;
        _countLabel.adjustsFontSizeToFitWidth = YES;
        [self addSubview:_countLabel];
    }
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(40, 32); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = MIN(28, MAX(16, self.countLabel.intrinsicContentSize.width + 6));
    self.countLabel.frame = CGRectMake(CGRectGetWidth(self.bounds) - width, -2, width, 16);
}
- (void)beginQueue {
    UINavigationBar *bar = gQueueBar;
    if (!bar) return;
    [LCOrbitUpdateInstall toggleBatch:bar];
}
@end

@interface LCOrbitQueueBarObserver : NSObject
@end
@implementation LCOrbitQueueBarObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)path; (void)change; (void)context;
    if (object != gQueueItem) return;
    if (@available(iOS 16.0, *)) {
        if ([(UINavigationItem *)object trailingItemGroups].count == 2) RefreshQueueButton();
    }
}
@end

static void RefreshQueueButton(void) {
    UINavigationItem *item = gQueueItem;
    if (!item) return;
    if (@available(iOS 16.0, *)) {
        NSArray<UIBarButtonItemGroup *> *groups = item.trailingItemGroups;
        UIBarButtonItem *entry = objc_getAssociatedObject(item, &buttonKey);
        UIBarButtonItemGroup *own = entry.buttonGroup;
        BOOL attached = own && [groups containsObject:own] && own.barButtonItems.count == 1 &&
            own.barButtonItems.firstObject == entry;
        if (!LCOrbitIsAppsBar(gQueueBar)) {
            if (attached) {
                NSMutableArray *remaining = [groups mutableCopy];
                [remaining removeObjectIdenticalTo:own];
                [UIView performWithoutAnimation:^{ item.trailingItemGroups = remaining; }];
            }
            gQueueItem = nil;
            return;
        }
        BOOL replace = NO;
        if (@available(iOS 26.0, *)) {
            replace = entry && ![((LCOrbitQueueButton *)entry.customView).countLabel.text
                isEqualToString:@(updates.count).stringValue];
        }
        if (!attached) {
            if (groups.count != 2 || item.rightBarButtonItems.count || item.pinnedTrailingGroup) return;
            for (UIBarButtonItemGroup *group in groups)
                if (group.hidden || group.representativeItem || group.barButtonItems.count != 1) return;
        }
        if (!entry || replace) {
            entry = [[UIBarButtonItem alloc] initWithCustomView:[LCOrbitQueueButton new]];
            if (@available(iOS 26.0, *)) {
                if (updates.count) entry.badge = [UIBarButtonItemBadge badgeWithCount:updates.count];
            }
            objc_setAssociatedObject(item, &buttonKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!attached || replace) [UIView performWithoutAnimation:^{
            if (attached) own.barButtonItems = @[entry];
            else {
                UIBarButtonItemGroup *pluginGroup = entry.buttonGroup ?: [entry creatingFixedGroup];
                item.trailingItemGroups = [@[pluginGroup] arrayByAddingObjectsFromArray:groups];
            }
        }];
        LCOrbitQueueButton *button = (LCOrbitQueueButton *)entry.customView;
        if (@available(iOS 26.0, *)) button.countLabel.hidden = YES;
        else button.countLabel.hidden = !updates.count;
        BOOL busy = LCOrbitUpdateInstall.busy;
        button.countLabel.text = @(updates.count).stringValue;
        button.accessibilityLabel = updates.count ? @"一键更新" : @"立即检测";
        button.accessibilityValue = busy ? @"更新中…" : (updates.count ? button.countLabel.text : nil);
        [button setNeedsLayout];
        button.enabled = busy || updates.count > 0;
        CALayer *layer = button.imageView.layer;
        if (!busy) [layer removeAnimationForKey:@"lcorbit.spin"];
        else if (![layer animationForKey:@"lcorbit.spin"]) {
            CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            spin.toValue = @(2 * M_PI);
            spin.duration = 1;
            spin.repeatCount = HUGE_VALF;
            [layer addAnimation:spin forKey:@"lcorbit.spin"];
        }
        return;
    }
    // iOS 15 fallback: 右侧 bar button
    UIBarButtonItem *entry = objc_getAssociatedObject(item, &buttonKey);
    if (!entry) {
        LCOrbitQueueButton *button = [LCOrbitQueueButton new];
        entry = [[UIBarButtonItem alloc] initWithCustomView:button];
        objc_setAssociatedObject(item, &buttonKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    LCOrbitQueueButton *button = (LCOrbitQueueButton *)entry.customView;
    BOOL busy = LCOrbitUpdateInstall.busy;
    button.countLabel.hidden = busy || !updates.count;
    button.countLabel.text = updates.count > 99 ? @"99+" : @(updates.count).stringValue;
    button.userInteractionEnabled = !busy;
    button.enabled = busy || updates.count > 0;
    if (item.rightBarButtonItems.count && ![item.rightBarButtonItems containsObject:entry])
        item.rightBarButtonItems = [item.rightBarButtonItems arrayByAddingObject:entry];
}

static void UpdateToolbar(UINavigationBar *bar) {
    if (!LCOrbitIsAppsBar(bar)) return;
    [bars addObject:bar];
    UINavigationItem *item = bar.topItem;
    if (!item) return;
    if (@available(iOS 16.0, *)) {
        LCOrbitQueueBarObserver *observer = objc_getAssociatedObject(item, &queueObserverKey);
        if (!observer) {
            observer = [LCOrbitQueueBarObserver new];
            objc_setAssociatedObject(item, &queueObserverKey, observer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [item addObserver:observer forKeyPath:@"trailingItemGroups" options:0 context:NULL];
        }
    }
    gQueueBar = bar;
    gQueueItem = item;
    RefreshQueueButton();
}

/// 图标上的更新进度蒙版（仿 LCUpdateChecker 的 LCUCIconMask）：
/// 半透明黑底 + 环形进度圈（下载中）+ 转圈（安装中/未知进度）+ 文字。
@interface LCOrbitIconMask : UIView
@property(nonatomic,strong) LCOrbitUpdateProgress *state;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) CAShapeLayer *ring;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
- (void)render;
@end
@implementation LCOrbitIconMask
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.68];
        _caption = [UILabel new];
        _caption.textColor = UIColor.whiteColor;
        _caption.font = [UIFont boldSystemFontOfSize:11];
        _caption.textAlignment = NSTextAlignmentCenter;
        _caption.adjustsFontSizeToFitWidth = YES;
        [self addSubview:_caption];
        _ring = [CAShapeLayer layer];
        _ring.fillColor = nil;
        _ring.strokeColor = UIColor.whiteColor.CGColor;
        _ring.lineWidth = 3;
        [self.layer addSublayer:_ring];
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = UIColor.whiteColor;
        [self addSubview:_spinner];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGPoint center = CGPointMake(width / 2, height * 0.36);
    self.spinner.center = center;
    self.ring.path = [UIBezierPath bezierPathWithArcCenter:center radius:height * 0.21
                                                  startAngle:-M_PI_2 endAngle:3 * M_PI_2 clockwise:YES].CGPath;
    BOOL centered = self.state.stage == LCOrbitUpdateWaiting || self.state.stage == LCOrbitUpdateReady;
    self.caption.frame = CGRectMake(2, centered ? (height - 16) / 2 : height * 0.60, width - 4, 16);
}
- (void)render {
    if (!self.state.showsMask) {
        if (self.state.clearBadge) {
            [UIView animateWithDuration:0.25 animations:^{ self.alpha = 0; } completion:^(BOOL finished) {
                [self removeFromSuperview];
            }];
        } else {
            [self removeFromSuperview];
        }
        return;
    }
    BOOL downloading = self.state.stage == LCOrbitUpdateDownloading;
    self.ring.hidden = !downloading || self.state.fraction < 0;
    if (self.state.stage == LCOrbitUpdateInstalling || (downloading && self.state.fraction < 0))
        [self.spinner startAnimating];
    else
        [self.spinner stopAnimating];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.ring.strokeEnd = MAX(0, self.state.fraction);
    [CATransaction commit];
    self.caption.text = self.state.caption;
    [self setNeedsLayout];
}
@end

@interface LCOrbitUpdateBadge : UIButton
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) LCOrbitIconMask *maskOverlay;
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
        LCOrbitIconMask *mask = [LCOrbitIconMask new];
        mask.clipsToBounds = YES;
        mask.layer.zPosition = 99;
        badge.maskOverlay = mask;
        objc_setAssociatedObject(host, &overlayKey, badge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect rect = [icon convertRect:icon.bounds toView:host];
    badge.bundleID = bundle;
    badge.hidden = progress.showsMask;
    LCOrbitIconMask *mask = badge.maskOverlay;
    mask.state = progress;
    mask.hidden = !progress.showsMask;
    mask.frame = rect;
    mask.layer.cornerRadius = icon.layer.cornerRadius;
    [mask render];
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
