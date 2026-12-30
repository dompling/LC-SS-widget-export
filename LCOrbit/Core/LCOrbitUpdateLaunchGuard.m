#import "LCOrbitUpdateLaunchGuard.h"
#import "LCOrbitUpdateInstall.h"
#import "LCOrbitHost.h"
#import <objc/message.h>
#import <objc/runtime.h>

/// LC 原生网格（Swift 的 LCAppModel.runApp）点启动时，最终一定落到 LCSharedUtils 的两个
/// ObjC 方法：launchToGuestAppWithClassicMode: 和 launchToGuestAppWithURL:。
/// 这里在它们上挂钩，从 selected / bundle-name 反查 bundleId，正在更新的 App 直接拦下，
/// 并把残留的 selected / selectedContainer / launchAppUrlScheme 清掉，
/// 否则 LC 下次冷启动会拿这个残留值自动拉起。
/// 反查不到 bundleId（builtin SideStore、未知条目）时放行，不误伤。

static BOOL (*gOriginalClassic)(id, SEL, NSUInteger);
static BOOL (*gOriginalURL)(id, SEL, NSURL *);

static void ClearPendingLaunch(NSUserDefaults *defaults) {
    if (![defaults isKindOfClass:NSUserDefaults.class]) return;
    [defaults removeObjectForKey:@"selected"];
    [defaults removeObjectForKey:@"selectedContainer"];
    [defaults removeObjectForKey:@"launchAppUrlScheme"];
    [defaults setBool:NO forKey:@"LCOpenSideStore"];
}

static NSString *BundleForRelative(NSString *relative) {
    Class install = NSClassFromString(@"LCOrbitUpdateInstall");
    SEL sel = NSSelectorFromString(@"bundleIDForRelativePath:");
    if (!install || ![install respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL, NSString *))objc_msgSend)(install, sel, relative);
}

static BOOL BlocksBundle(NSString *bundleID) {
    Class install = NSClassFromString(@"LCOrbitUpdateInstall");
    SEL sel = NSSelectorFromString(@"blocksLaunchForBundle:error:");
    if (!install || ![install respondsToSelector:sel]) return NO;
    return ((BOOL (*)(id, SEL, NSString *, NSError **))objc_msgSend)(install, sel, bundleID, NULL);
}

/// selected 里存的是 relativeBundlePath 或 "ui"。
static BOOL GuardedClassic(id self, SEL cmd, NSUInteger classicMode) {
    NSUserDefaults *defaults = [LCOrbitHost hostDefaults];
    NSString *selected = [defaults stringForKey:@"selected"];
    if (selected.length && ![selected isEqual:@"ui"]) {
        NSString *bundle = BundleForRelative(selected);
        if (bundle.length && BlocksBundle(bundle)) {
            ClearPendingLaunch(defaults);
            return NO;
        }
    }
    return gOriginalClassic ? gOriginalClassic(self, cmd, classicMode) : NO;
}

/// URL 的 bundle-name 参数同样是 relativeBundlePath。
static BOOL GuardedURL(id self, SEL cmd, NSURL *url) {
    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if ([components.host isEqual:@"livecontainer-launch"]) {
        NSString *relative = nil;
        for (NSURLQueryItem *item in components.queryItems)
            if ([item.name isEqual:@"bundle-name"]) { relative = item.value; break; }
        if (relative.length && ![relative isEqual:@"ui"]) {
            NSString *bundle = BundleForRelative(relative);
            if (bundle.length && BlocksBundle(bundle)) {
                ClearPendingLaunch([LCOrbitHost hostDefaults]);
                return NO;
            }
        }
    }
    return gOriginalURL ? gOriginalURL(self, cmd, url) : NO;
}

/// LCSharedUtils 的启动方法都是类方法（+），要在 metaclass 上找。
static void HookClassMethod(Class cls, NSString *name, IMP replacement, IMP *original) {
    Class meta = object_getClass(cls);
    SEL selector = NSSelectorFromString(name);
    Method method = meta ? class_getInstanceMethod(meta, selector) : NULL;
    if (!method) return;
    *original = method_getImplementation(method);
    class_replaceMethod(meta, selector, replacement, method_getTypeEncoding(method));
}

void LCOrbitInstallUpdateLaunchGuards(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class shared = NSClassFromString(@"LCSharedUtils");
        if (!shared) return;
        HookClassMethod(shared, @"launchToGuestAppWithClassicMode:",
                        (IMP)GuardedClassic, (IMP *)&gOriginalClassic);
        HookClassMethod(shared, @"launchToGuestAppWithURL:",
                        (IMP)GuardedURL, (IMP *)&gOriginalURL);
    });
}
