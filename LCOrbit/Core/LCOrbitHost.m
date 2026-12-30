#import "LCOrbitHost.h"
#import <objc/message.h>

@implementation LCOrbitHost
+ (id)callHostSelector:(NSString *)name {
    SEL sel=NSSelectorFromString(name);
    if(![NSUserDefaults respondsToSelector:sel]) return nil;
    return ((id(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,sel);
}
+ (NSUserDefaults *)hostDefaults {
    id defaults=[self callHostSelector:@"lcUserDefaults"];
    return [defaults isKindOfClass:NSUserDefaults.class]?defaults:NSUserDefaults.standardUserDefaults;
}
+ (NSString *)appGroupPath { return [self callHostSelector:@"lcAppGroupPath"]; }
+ (NSDictionary *)guestInfo {
    NSDictionary *info=[self callHostSelector:@"guestAppInfo"];
    if([info isEqual:@{@"LCTweakFolder":@"UIAddOns"}] &&
       ![self callHostSelector:@"lcGuestAppId"] && ![self callHostSelector:@"guestContainerInfo"] &&
       [self isMainHostProcess]) return nil;
    return info;
}
+ (NSString *)guestIdentifier {
    return [self callHostSelector:@"lcGuestAppId"] ?: NSBundle.mainBundle.bundleIdentifier ?: @"unknown";
}
+ (UIWindowScene *)activeScene {
    if(@available(iOS 13.0,*)) {
        for(UIScene *scene in UIApplication.sharedApplication.connectedScenes)
            if([scene isKindOfClass:UIWindowScene.class] &&
               scene.activationState==UISceneActivationStateForegroundActive)
                return (UIWindowScene *)scene;
    }
    return nil;
}
+ (BOOL)isMainHostProcess {
    NSBundle *hostBundle=[self callHostSelector:@"lcMainBundle"];
    if(![hostBundle isKindOfClass:NSBundle.class] ||
       ![hostBundle.bundlePath isEqualToString:NSBundle.mainBundle.bundlePath]) return NO;
    // isLiveProcess is the SideStore/LiveProcess guest container; still a guest.
    SEL process=NSSelectorFromString(@"isLiveProcess");
    if(![NSUserDefaults respondsToSelector:process]) return NO;
    if(((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,process)) return NO;
    SEL side=NSSelectorFromString(@"isSideStore");
    if([NSUserDefaults respondsToSelector:side] &&
       ((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,side)) return NO;
    return YES;
}
+ (BOOL)isHostUI {
    return ![self guestInfo] && [self isMainHostProcess];
}
+ (BOOL)isSupportedGuest {
    if(![self activeScene] || ![self guestInfo]) return NO;
    SEL side=NSSelectorFromString(@"isSideStore");
    SEL process=NSSelectorFromString(@"isLiveProcess");
    if(![NSUserDefaults respondsToSelector:side] ||
       ![NSUserDefaults respondsToSelector:process]) return NO;
    return !((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,side) &&
           !((BOOL(*)(id,SEL))objc_msgSend)(NSUserDefaults.class,process);
}
@end
