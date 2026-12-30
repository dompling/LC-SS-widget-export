#import "LCOrbitUpdateBadge.h"
#import "LCOrbitUpdateInstall.h"
#import "LCOrbitUpdateInstallPolicy.h"
#import "LCOrbitUpdateEngine.h"
#import "LCOrbitUpdateLaunchGuard.h"
#import "LCOrbitMigration.h"
#import <objc/message.h>
#import <objc/runtime.h>

NSNotificationName const LCOrbitUpdateAvailabilityDidChange = @"LCOrbitUpdateAvailabilityDidChange";
static NSDictionary<NSString *, NSDictionary *> *updates;
static NSHashTable<UIView *> *hosts;
static NSHashTable<UINavigationBar *> *bars;
static char imageKey, overlayKey, buttonKey, hostCacheKey;
static BOOL versionStyle;
static BOOL showAppUpdates;
static Class gridCellClass;
static Class gridControllerClass;

@interface LCOrbitIconHostCache : NSObject
@property(nonatomic,weak) UIImageView *iconView;
@property(nonatomic,weak) UILabel *bundleLabel;
@property(nonatomic,weak) UIImage *lastGridImage;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,copy) NSString *latestVersion;
@property(nonatomic) NSUInteger updateRevision;
@property(nonatomic) BOOL hasUpdate;
@property(nonatomic) BOOL showsMask;
@property(nonatomic) NSInteger stage;
@property(nonatomic) double fraction;
@property(nonatomic) BOOL versionStyle;
@property(nonatomic) CGRect iconRect;
@property(nonatomic) CGFloat iconCornerRadius;
@property(nonatomic) CGRect containerBounds;
@property(nonatomic) BOOL hasRenderedState;
@end
@implementation LCOrbitIconHostCache @end

BOOL LCOrbitHasAppUpdates(void) {
    return updates.count > 0;
}

BOOL LCOrbitIsAppsBar(UINavigationBar *bar) {
    if (!bar.window || bar.hidden || !bar.topItem) return NO;
    if (gridControllerClass && [bar.delegate isKindOfClass:UINavigationController.class]) {
        UIViewController *top = ((UINavigationController *)bar.delegate).topViewController;
        if ([top isKindOfClass:gridControllerClass])
            return !top.isEditing && top.navigationItem == bar.topItem;
    }
    static NSString *myAppsTitle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ myAppsTitle = NSLocalizedString(@"lc.appList.myApps", nil); });
    return [bar.topItem.title isEqual:myAppsTitle];
}

static char queueObserverKey, refreshPendingKey;
static NSUInteger updateRevision;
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

@interface LCOrbitQueueButton : UIButton
@property(nonatomic,strong) UILabel *countLabel;
@property(nonatomic,weak) UINavigationBar *bar;
@property(nonatomic) NSUInteger displayedRevision;
@property(nonatomic,copy) NSString *badgeText;
@end

/// UIBarButtonItem.badge 是 iOS 26 新增 API，CI 的 Xcode 16.4 / iOS 18.5 SDK 里没有声明，
/// 用运行时读写，避免编译期依赖。
static id OrbitItemBadge(UIBarButtonItem *entry) {
    SEL getter = NSSelectorFromString(@"badge");
    if (![entry respondsToSelector:getter]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(entry, getter);
}

static void OrbitSetItemBadge(UIBarButtonItem *entry, id badge) {
    SEL setter = NSSelectorFromString(@"setBadge:");
    if (![entry respondsToSelector:setter]) return;
    ((void (*)(id, SEL, id))objc_msgSend)(entry, setter, badge);
}

static id OrbitBadgeWithCount(NSInteger count) {
    Class badgeClass = NSClassFromString(@"UIBarButtonItemBadge");
    SEL make = NSSelectorFromString(@"badgeWithCount:");
    if (!badgeClass || ![badgeClass respondsToSelector:make]) return nil;
    return ((id (*)(id, SEL, NSInteger))objc_msgSend)(badgeClass, make, count);
}

static NSString *OrbitBadgeStringValue(id badge) {
    SEL value = NSSelectorFromString(@"stringValue");
    if (!badge || ![badge respondsToSelector:value]) return nil;
    id result = ((id (*)(id, SEL))objc_msgSend)(badge, value);
    return [result isKindOfClass:NSString.class] ? result : nil;
}

static BOOL QueueBadgeIsCurrent(UIBarButtonItem *entry) {
    if (!showAppUpdates) return entry.hidden;
    if (entry.hidden) return NO;
    LCOrbitQueueButton *button = (LCOrbitQueueButton *)entry.customView;
    if (!button || button.displayedRevision != updateRevision) return NO;
    if (@available(iOS 26.0, *)) {
        id badge = OrbitItemBadge(entry);
        if (!updates.count) return badge == nil;
        if (!badge) return NO;
        NSString *actual = OrbitBadgeStringValue(badge);
        return actual == button.badgeText || [actual isEqual:button.badgeText];
    }
    return button.countLabel.hidden == (updates.count == 0) &&
           [button.countLabel.text isEqual:@(updates.count).stringValue];
}

static void ScheduleToolbar(UINavigationBar *bar) {
    if (!LCOrbitIsAppsBar(bar) || objc_getAssociatedObject(bar, &refreshPendingKey)) return;
    if (ContainsQueueItem(bar.topItem) &&
        QueueBadgeIsCurrent(objc_getAssociatedObject(bar.topItem, &buttonKey))) return;
    objc_setAssociatedObject(bar, &refreshPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(bar, &refreshPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UpdateToolbar(bar);
    });
}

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
    if (!showAppUpdates) {
        if (entry && !entry.hidden) entry.hidden = YES;
        return;
    }
    if (entry.hidden) entry.hidden = NO;
    if (!entry) {
        entry = [[UIBarButtonItem alloc] initWithCustomView:[LCOrbitQueueButton new]];
        objc_setAssociatedObject(item, &buttonKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    LCOrbitQueueButton *button = (LCOrbitQueueButton *)entry.customView;
    button.bar = bar;
    BOOL attached = ContainsQueueItem(item);
    if (!attached) {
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
    NSString *countText = @(updates.count).stringValue;
    BOOL shouldHideLabel = YES;
    BOOL needsLayout = NO;
    if (@available(iOS 26.0, *)) {
        if (!attached || !QueueBadgeIsCurrent(entry)) {
            id badge = updates.count ? OrbitBadgeWithCount(updates.count) : nil;
            button.badgeText = OrbitBadgeStringValue(badge);
            OrbitSetItemBadge(entry, badge);
            needsLayout = YES;
        }
    } else {
        shouldHideLabel = !updates.count;
    }
    if (button.countLabel.hidden != shouldHideLabel) {
        button.countLabel.hidden = shouldHideLabel;
        needsLayout = YES;
    }
    if (![button.countLabel.text isEqualToString:countText]) {
        button.countLabel.text = countText;
        needsLayout = YES;
    }
    button.displayedRevision = updateRevision;
    NSString *nextLabel = installing ? @"取消更新" : (updates.count ? @"一键更新" : @"立即检测");
    NSString *nextValue = checking ? @"检测中…" : (installing ? @"更新中…" : countText);
    if (![button.accessibilityLabel isEqualToString:nextLabel]) button.accessibilityLabel = nextLabel;
    if (![button.accessibilityValue isEqualToString:nextValue]) button.accessibilityValue = nextValue;
    if (needsLayout) [button setNeedsLayout];
    BOOL nextEnabled = !checking;
    if (button.enabled != nextEnabled) button.enabled = nextEnabled;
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
/// 点击蒙版取消该 App 的更新（等待中/下载中）；安装中提示不可取消。
/// 蒙版本身吃掉点击，不穿透触发 App 启动。
@interface LCOrbitIconMask : UIView
@property(nonatomic,strong) LCOrbitUpdateProgress *state;
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) CAShapeLayer *ring;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
- (void)render;
@end
@implementation LCOrbitIconMask {
    BOOL _hasRendered;
    BOOL _lastShowsMask;
    NSInteger _lastStage;
    BOOL _lastIndeterminate;
    double _lastFraction;
    NSString *_lastCaption;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.userInteractionEnabled = YES;
        self.accessibilityLabel = @"更新进度，点击取消";
        self.accessibilityTraits = UIAccessibilityTraitButton;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                             action:@selector(tapCancel)];
        [self addGestureRecognizer:tap];
        self.backgroundColor = [UIColor colorWithWhite:0.18 alpha:0.68];
        _caption = [UILabel new];
        _caption.userInteractionEnabled = NO;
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
        _spinner.userInteractionEnabled = NO;
        _spinner.color = UIColor.whiteColor;
        [self addSubview:_spinner];
    }
    return self;
}
/// 点击蒙版：取消该 App 的更新。安装阶段不允许取消，给出提示，同样不穿透。
- (void)tapCancel {
    NSString *bundle = self.bundleID;
    if (!bundle.length) return;
    LCOrbitUpdateProgress *meter = self.state;
    if (meter.stage == LCOrbitUpdateInstalling || ![LCOrbitUpdateInstall cancelBundle:bundle]) {
        if (meter.stage == LCOrbitUpdateInstalling) [self notifyInstalling];
        return;
    }
    self.bundleID = nil;
    [self removeFromSuperview];
}
- (void)notifyInstalling {
    UIImpactFeedbackGenerator *haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [haptic impactOccurred];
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
        _hasRendered = NO;
        _lastShowsMask = NO;
        if (self.state.clearBadge) {
            [UIView animateWithDuration:0.25 animations:^{ self.alpha = 0; } completion:^(BOOL finished) {
                [self removeFromSuperview];
            }];
        } else {
            [self removeFromSuperview];
        }
        return;
    }
    NSInteger stage = self.state.stage;
    double fraction = self.state.fraction;
    BOOL downloading = stage == LCOrbitUpdateDownloading;
    BOOL indeterminate = stage == LCOrbitUpdateInstalling || (downloading && fraction < 0);
    BOOL hideRing = !downloading || fraction < 0;
    NSString *nextCaption = self.state.caption ?: @"";
    BOOL layoutChanged = !_hasRendered || !_lastShowsMask || _lastStage != stage ||
        ![(_lastCaption ?: @"") isEqualToString:nextCaption];
    if (self.ring.hidden != hideRing) self.ring.hidden = hideRing;
    if (!_hasRendered || _lastIndeterminate != indeterminate) {
        if (indeterminate) [self.spinner startAnimating];
        else [self.spinner stopAnimating];
    }
    double clampedFraction = MAX(0, fraction);
    if (!_hasRendered || fabs(_lastFraction - clampedFraction) > 0.002) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.ring.strokeEnd = clampedFraction;
        [CATransaction commit];
    }
    if (![self.caption.text isEqualToString:nextCaption]) self.caption.text = nextCaption;
    _hasRendered = YES;
    _lastShowsMask = YES;
    _lastStage = stage;
    _lastIndeterminate = indeterminate;
    _lastFraction = clampedFraction;
    _lastCaption = [nextCaption copy];
    if (layoutChanged) [self setNeedsLayout];
}
@end

@interface LCOrbitUpdateBadge : UIButton
@property(nonatomic,copy) NSString *bundleID;
@property(nonatomic,strong) LCOrbitIconMask *maskOverlay;
@end

@implementation LCOrbitUpdateBadge
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (CGRectGetWidth(self.bounds) > 8) return [super pointInside:point withEvent:event];
    return CGRectContainsPoint(CGRectInset(self.bounds, -5, -5), point);
}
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
    LCOrbitIconHostCache *cache = objc_getAssociatedObject(host, &hostCacheKey);
    if (!cache) {
        cache = [LCOrbitIconHostCache new];
        objc_setAssociatedObject(host, &hostCacheKey, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIImageView *icon = cache.iconView;
    UILabel *bundleLabel = cache.bundleLabel;
    BOOL iconValid = icon && [icon isDescendantOfView:container] &&
        (!cell || icon.superview == container);
    BOOL labelValid = cell || (bundleLabel && [bundleLabel isDescendantOfView:container]);

    NSString *bundle = nil;
    if (!iconValid || !labelValid) {
        icon = nil;
        bundleLabel = nil;
        NSMutableArray *views = [NSMutableArray arrayWithObject:container];
        while (views.count) {
            UIView *view = views.lastObject;
            [views removeLastObject];
            if (view == badge || view == badge.maskOverlay) continue;
            if (!cell && [view isKindOfClass:UILabel.class]) {
                NSString *label = [(UILabel *)view text];
                NSRange separator = [label rangeOfString:@" - " options:NSBackwardsSearch];
                if (separator.length) {
                    bundle = [label substringFromIndex:NSMaxRange(separator)];
                    bundleLabel = (UILabel *)view;
                }
            }
            if ([view isKindOfClass:UIImageView.class]) {
                CGSize size = view.bounds.size;
                if ((!cell || view.superview == container) && size.width >= (cell ? 1 : 36) && fabs(size.width - size.height) < 8 &&
                    size.width > icon.bounds.size.width) icon = (UIImageView *)view;
            }
            [views addObjectsFromArray:view.subviews];
        }
        cache.iconView = icon;
        cache.bundleLabel = bundleLabel;
        cache.lastGridImage = nil;
    } else if (!cell && bundleLabel) {
        NSString *label = bundleLabel.text;
        NSRange separator = [label rangeOfString:@" - " options:NSBackwardsSearch];
        if (separator.length) bundle = [label substringFromIndex:NSMaxRange(separator)];
    }

    if (cell) {
        UIImage *img = icon.image;
        if (img && img == cache.lastGridImage && cache.updateRevision == updateRevision) {
            bundle = cache.bundleID;
        } else {
            bundle = GridBundle(cell, img);
            cache.lastGridImage = img;
        }
    }

    NSDictionary *update = showAppUpdates && bundle ? updates[bundle] : nil;
    LCOrbitUpdateProgress *progress = bundle ? [LCOrbitUpdateInstall progressForBundle:bundle] : nil;
    BOOL showsMask = progress.showsMask;
    BOOL hasUpdate = update != nil;
    NSInteger stage = progress ? progress.stage : -1;
    double fraction = progress ? progress.fraction : -1.0;
    NSString *latestVersion = hasUpdate ? (OrbitBadgeVersion(update[@"latestVersion"]) ?: @"") : @"";

    if (!icon || (!hasUpdate && !showsMask)) {
        if (badge.superview || badge.maskOverlay.superview || badge.bundleID) {
            [badge removeFromSuperview];
            [badge.maskOverlay removeFromSuperview];
            badge.bundleID = nil;
        }
        cache.bundleID = bundle;
        cache.updateRevision = updateRevision;
        cache.hasUpdate = NO;
        cache.showsMask = NO;
        cache.hasRenderedState = NO;
        return;
    }

    CGRect rect = [icon convertRect:icon.bounds toView:container];
    CGFloat cornerRadius = icon.layer.cornerRadius;
    CGRect containerBounds = container.bounds;
    BOOL sameBundle = (cache.bundleID == bundle) || [cache.bundleID isEqualToString:bundle];
    BOOL sameVersion = [cache.latestVersion ?: @"" isEqualToString:latestVersion];
    if (badge && cache.hasRenderedState && sameBundle && sameVersion &&
        cache.updateRevision == updateRevision &&
        cache.hasUpdate == hasUpdate &&
        cache.showsMask == showsMask &&
        cache.stage == stage &&
        fabs(cache.fraction - fraction) <= 0.002 &&
        cache.versionStyle == versionStyle &&
        fabs(cache.iconCornerRadius - cornerRadius) <= 0.1 &&
        CGRectEqualToRect(cache.iconRect, rect) &&
        CGRectEqualToRect(cache.containerBounds, containerBounds) &&
        badge.maskOverlay.superview == container &&
        badge.superview == container) {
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

    badge.bundleID = bundle;
    if (badge.hidden != showsMask) badge.hidden = showsMask;
    LCOrbitIconMask *mask = badge.maskOverlay;
    mask.state = progress;
    mask.bundleID = bundle;
    if (mask.hidden != !showsMask) mask.hidden = !showsMask;
    if (!CGRectEqualToRect(mask.frame, rect)) mask.frame = rect;
    if (fabs(mask.layer.cornerRadius - cornerRadius) > 0.1) mask.layer.cornerRadius = cornerRadius;
    [mask render];

    NSString *title = versionStyle ? latestVersion : nil;
    NSString *currentTitle = [badge titleForState:UIControlStateNormal];
    BOOL titleChanged = (title != currentTitle) && ![title isEqualToString:currentTitle];
    if (titleChanged) [badge setTitle:title forState:UIControlStateNormal];
    if (!cache.hasRenderedState || !sameBundle || !sameVersion) {
        badge.accessibilityLabel = [NSString stringWithFormat:@"%@ 有更新 %@", bundle, latestVersion];
    }
    CGFloat height = title.length ? 19 : 8;
    CGFloat width = title.length ? MIN(75, MAX(30, badge.titleLabel.intrinsicContentSize.width + 10)) : height;
    CGFloat badgeRadius = height / 2;
    CGFloat borderWidth = title.length ? 0 : 1;
    if (fabs(badge.layer.cornerRadius - badgeRadius) > 0.1) badge.layer.cornerRadius = badgeRadius;
    if (fabs(badge.layer.borderWidth - borderWidth) > 0.1) badge.layer.borderWidth = borderWidth;
    if (!badge.layer.borderColor) badge.layer.borderColor = UIColor.whiteColor.CGColor;
    CGFloat offset = title.length ? 8 : -1;
    CGRect badgeFrame = CGRectMake(MAX(0, MIN(CGRectGetWidth(containerBounds)-width, CGRectGetMaxX(rect)-width+offset)),
                                   MAX(0, CGRectGetMinY(rect)-offset), width, height);
    if (!CGRectEqualToRect(badge.frame, badgeFrame)) badge.frame = badgeFrame;
    if (mask.superview != container) [container addSubview:mask];
    if (badge.superview != container) [container addSubview:badge];

    cache.bundleID = bundle;
    cache.latestVersion = latestVersion;
    cache.updateRevision = updateRevision;
    cache.hasUpdate = hasUpdate;
    cache.showsMask = showsMask;
    cache.stage = stage;
    cache.fraction = fraction;
    cache.versionStyle = versionStyle;
    cache.iconRect = rect;
    cache.iconCornerRadius = cornerRadius;
    cache.containerBounds = containerBounds;
    cache.hasRenderedState = YES;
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
            if (!bar.hidden && bar.topItem) ScheduleToolbar(bar);
        }
    });
    class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
}

static void ReloadUpdates(void) {
    id automatic = [LCOrbitStorage.preferences objectForKey:@"LCFloatingMenu.autoCheckUpdate"];
    showAppUpdates = ![automatic respondsToSelector:@selector(boolValue)] || [automatic boolValue];
    updates = LCOrbitModulesEnabled() ? LCOrbitUpdateEngine.updates : @{};
    updateRevision++;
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
    // 原生网格走 LCSharedUtils，挂上启动守卫，正在更新的 App 不允许打开。
    LCOrbitInstallUpdateLaunchGuards();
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
                objc_setAssociatedObject(view, &hostCacheKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
