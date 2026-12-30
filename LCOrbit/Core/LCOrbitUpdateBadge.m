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
static Class gridCellClass;
static Class gridControllerClass;

BOOL LCOrbitHasAppUpdates(void) {
    return updates.count > 0;
}

BOOL LCOrbitIsAppsBar(UINavigationBar *bar) {
    if (gridControllerClass && [bar.delegate isKindOfClass:UINavigationController.class]) {
        UIViewController *top = ((UINavigationController *)bar.delegate).topViewController;
        if ([top isKindOfClass:gridControllerClass])
            return bar.window && !bar.hidden && !top.isEditing && top.navigationItem == bar.topItem;
    }
    return bar.window && !bar.hidden && [bar.topItem.title isEqual:NSLocalizedString(@"lc.appList.myApps", nil)];
}

static char queueObserverKey, refreshPendingKey;
static BOOL checking;
static void UpdateToolbar(UINavigationBar *bar);

static BOOL ContainsQueueItem(UINavigationItem *item) {
    UIBarButtonItem *entry = objc_getAssociatedObject(item, &buttonKey);
    if (!entry) return NO;
    if (@available(iOS 16.0, *)) {
        for (UIBarButtonItemGroup *group in item.trailingItemGroups)
            if ([group.barButtonItems containsObject:entry]) return YES;
        if ([item.pinnedTrailingGroup.barButtonItems containsObject:entry]) return YES;
    }
    return [item.rightBarButtonItems containsObject:entry];
}

static void ScheduleToolbar(UINavigationBar *bar) {
    if (!LCOrbitIsAppsBar(bar) || ContainsQueueItem(bar.topItem) ||
        objc_getAssociatedObject(bar, &refreshPendingKey)) return;
    objc_setAssociatedObject(bar, &refreshPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(bar, &refreshPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UpdateToolbar(bar);
    });
}

@interface LCOrbitQueueButton : UIButton
@property(nonatomic,strong) UILabel *countLabel;
@property(nonatomic,weak) UINavigationBar *bar;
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
    if (!LCOrbitIsAppsBar(self.bar) || checking || !LCOrbitModulesEnabled()) return;
    if (LCOrbitUpdateInstall.busy || updates.count) {
        [LCOrbitUpdateInstall toggleBatch:self.bar];
        return;
    }
    checking = YES;
    LCOrbitRefreshUpdateBadges();
    [LCOrbitUpdateEngine checkForced:YES gitHubToken:@"" progress:nil completion:^(NSDictionary *summary) {
        dispatch_async(dispatch_get_main_queue(), ^{
            checking = NO;
            LCOrbitRefreshUpdateBadges();
        });
    }];
}
@end

@interface LCOrbitQueueBarObserver : NSObject
@property(nonatomic,weak) UINavigationBar *bar;
@end
@implementation LCOrbitQueueBarObserver
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)path; (void)change; (void)context;
    if (object == self.bar.topItem) {
        if ([path isEqual:@"leftBarButtonItems"]) [LCOrbitUpdateInstall observeAppsToolbar:self.bar];
        else ScheduleToolbar(self.bar);
    }
}
@end

static void RefreshQueueButton(UINavigationBar *bar) {
    UINavigationItem *item = bar.topItem;
    if (!item || !LCOrbitIsAppsBar(bar)) return;
    UIBarButtonItem *entry = objc_getAssociatedObject(item, &buttonKey);
    if (!entry) {
        entry = [[UIBarButtonItem alloc] initWithCustomView:[LCOrbitQueueButton new]];
        objc_setAssociatedObject(item, &buttonKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    LCOrbitQueueButton *button = (LCOrbitQueueButton *)entry.customView;
    button.bar = bar;
    if (!ContainsQueueItem(item)) {
        [UIView performWithoutAnimation:^{
            if (@available(iOS 16.0, *)) {
                NSArray *groups = item.trailingItemGroups ?: @[];
                BOOL grid = gridControllerClass && [bar.delegate isKindOfClass:UINavigationController.class] &&
                    [((UINavigationController *)bar.delegate).topViewController isKindOfClass:gridControllerClass];
                if (groups.count && !grid) {
                    UIBarButtonItemGroup *pluginGroup = [entry creatingFixedGroup];
                    item.trailingItemGroups = [@[pluginGroup] arrayByAddingObjectsFromArray:groups];
                    return;
                }
            }
            item.rightBarButtonItems = [(item.rightBarButtonItems ?: @[]) arrayByAddingObject:entry];
        }];
    }
    BOOL installing = LCOrbitUpdateInstall.busy;
    BOOL busy = installing || checking;
    if (@available(iOS 26.0, *)) {
        button.countLabel.hidden = YES;
        if (![button.countLabel.text isEqual:@(updates.count).stringValue])
            entry.badge = updates.count ? [UIBarButtonItemBadge badgeWithCount:updates.count] : nil;
    } else button.countLabel.hidden = !updates.count;
    button.countLabel.text = @(updates.count).stringValue;
    button.accessibilityLabel = installing ? @"取消更新" : (updates.count ? @"一键更新" : @"立即检测");
    button.accessibilityValue = checking ? @"检测中…" : (installing ? @"更新中…" : button.countLabel.text);
    [button setNeedsLayout];
    button.enabled = !checking;
    CALayer *layer = button.imageView.layer;
    if (!busy) [layer removeAnimationForKey:@"lcorbit.spin"];
    else if (![layer animationForKey:@"lcorbit.spin"]) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.toValue = @(2 * M_PI);
        spin.duration = 1;
        spin.repeatCount = HUGE_VALF;
        [layer addAnimation:spin forKey:@"lcorbit.spin"];
    }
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
            [item addObserver:observer forKeyPath:@"rightBarButtonItems" options:0 context:NULL];
            [item addObserver:observer forKeyPath:@"leftBarButtonItems" options:0 context:NULL];
        }
        observer.bar = bar;
    }
    [LCOrbitUpdateInstall observeAppsToolbar:bar];
    RefreshQueueButton(bar);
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

static id OrbitGetter(id receiver, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (![receiver respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [receiver methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(receiver, selector);
}

static NSString *GridBundle(UICollectionViewCell *cell, UIImage *image) {
    if (!image || image.isSymbolImage) return nil;
    id identity = objc_getAssociatedObject(image, &imageKey);
    if (identity) return [identity isKindOfClass:NSString.class] ? identity : nil;
    if (!cell.accessibilityLabel.length || !updates.count) return nil;
    id models = OrbitGetter(NSClassFromString(@"LCUITweakHelper"), @"apps");
    if (![models isKindOfClass:NSArray.class]) return nil;
    for (id model in models) {
        if (![cell.accessibilityLabel isEqual:OrbitGetter(model, @"displayName")]) continue;
        id info = OrbitGetter(model, @"appInfo");
        SEL icon = NSSelectorFromString(@"iconIsDarkIcon:");
        if (![info isKindOfClass:NSClassFromString(@"LCAppInfo")] || ![info respondsToSelector:icon]) continue;
        UIImage *(*getIcon)(id, SEL, BOOL) = (void *)objc_msgSend;
        if (getIcon(info, icon, NO) == image || getIcon(info, icon, YES) == image) break;
    }
    identity = objc_getAssociatedObject(image, &imageKey);
    return [identity isKindOfClass:NSString.class] ? identity : nil;
}

static void UpdateIcon(UIView *host) {
    [hosts addObject:host];
    UICollectionViewCell *cell = [host isKindOfClass:gridCellClass] ? (UICollectionViewCell *)host : nil;
    UIView *container = cell ? cell.contentView : host;
    LCOrbitUpdateBadge *badge = objc_getAssociatedObject(host, &overlayKey);
    UIImageView *icon = nil;
    NSString *bundle = nil;
    NSMutableArray *views = [NSMutableArray arrayWithObject:container];
    while (views.count) {
        UIView *view = views.lastObject;
        [views removeLastObject];
        if (view == badge || view == badge.maskOverlay) continue;
        if (!cell && [view isKindOfClass:UILabel.class]) {
            NSString *label = [(UILabel *)view text];
            NSRange separator = [label rangeOfString:@" - " options:NSBackwardsSearch];
            if (separator.length) bundle = [label substringFromIndex:NSMaxRange(separator)];
        }
        if ([view isKindOfClass:UIImageView.class]) {
            CGSize size = view.bounds.size;
            if ((!cell || view.superview == container) && size.width >= (cell ? 1 : 36) && fabs(size.width - size.height) < 8 &&
                size.width > icon.bounds.size.width) icon = (UIImageView *)view;
        }
        [views addObjectsFromArray:view.subviews];
    }
    if (cell) bundle = GridBundle(cell, icon.image);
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
    CGRect rect = [icon convertRect:icon.bounds toView:container];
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
    badge.frame = CGRectMake(MAX(0, MIN(CGRectGetWidth(container.bounds)-width, CGRectGetMaxX(rect)-width+8)),
                             MAX(0, CGRectGetMinY(rect)-8), width, height);
    if (mask.superview != container) [container addSubview:mask];
    if (badge.superview != container) [container addSubview:badge];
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
    if (!cls || ![cls isSubclassOfClass:UIView.class]) return;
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
            ScheduleToolbar(bar);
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
        if (![cell isSubclassOfClass:UICollectionViewCell.class]) cell = Nil;
        gridCellClass = cell;
        gridControllerClass = OrbitViewClass(@"LCAppListViewController");
        Class info = NSClassFromString(@"LCAppInfo");
        SEL selector = NSSelectorFromString(@"iconIsDarkIcon:");
        Method method = class_getInstanceMethod(info, selector);
        if (cell && method && method_getNumberOfArguments(method) == 3 &&
            method_getTypeEncoding(method)[0] == '@') {
            UIImage *(*original)(id, SEL, BOOL) = (void *)method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^UIImage *(id app, BOOL dark) {
                UIImage *image = original(app, selector, dark);
                SEL getID = NSSelectorFromString(@"bundleIdentifier");
                if (image && [app respondsToSelector:getID]) {
                    NSString *bundle = ((id (*)(id, SEL))objc_msgSend)(app, getID);
                    if ([bundle isKindOfClass:NSString.class] && bundle.length) {
                        id previous = objc_getAssociatedObject(image, &imageKey);
                        id identity = previous && ![previous isEqual:bundle] ? NSNull.null : bundle;
                        objc_setAssociatedObject(image, &imageKey, identity, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                }
                return image;
            });
            class_replaceMethod(info, selector, replacement, method_getTypeEncoding(method));
        }
        ObserveLayout(banner, NO);
        ObserveLayout(cell, NO);
        SEL reuse = @selector(prepareForReuse);
        Method prepare = class_getInstanceMethod(cell, reuse);
        if (cell && prepare) {
            void (*original)(id, SEL) = (void *)method_getImplementation(prepare);
            IMP replacement = imp_implementationWithBlock(^(UICollectionViewCell *view) {
                LCOrbitUpdateBadge *badge = objc_getAssociatedObject(view, &overlayKey);
                [badge.maskOverlay removeFromSuperview];
                [badge removeFromSuperview];
                badge.bundleID = nil;
                original(view, reuse);
            });
            class_replaceMethod(cell, reuse, replacement, method_getTypeEncoding(prepare));
        }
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
