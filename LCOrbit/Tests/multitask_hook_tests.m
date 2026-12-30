#import <Foundation/Foundation.h>
#import <objc/runtime.h>

extern BOOL OrbitMethodMatches(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments);

extern NSDictionary *OrbitMethodFailure(Class cls, NSString *className, NSString *name,
                                        const char *result, NSArray<NSString *> *arguments,
                                        NSArray<NSString *> *alternateArguments);

extern BOOL OrbitLegacyFinalHookOmitted(BOOL legacySceneOS, Class remoteClass, NSDictionary *failure);

@interface OrbitHookFixture : NSObject
- (void)update:(id)value count:(uint32_t)count;
- (BOOL)visible;
- (void)acceptObject:(id)value;
- (void)acceptBlock:(void (^)(id))block;
@end
@implementation OrbitHookFixture
- (void)update:(id)value count:(uint32_t)count {}
- (BOOL)visible { return YES; }
- (void)acceptObject:(id)value {}
- (void)acceptBlock:(void (^)(id))block {}
@end

@interface OrbitHookAliasFixture : OrbitHookFixture
- (void)hook__performUpdateWithoutActivation:(id)value;
@end
@implementation OrbitHookAliasFixture
- (void)hook__performUpdateWithoutActivation:(id)value {}
@end

@protocol UIApplicationDelegate <NSObject>
- (NSUInteger)application:(id)application supportedInterfaceOrientationsForWindow:(id)window;
@end
@interface ParentDelegate : NSObject <UIApplicationDelegate>
@end
@implementation ParentDelegate
- (NSUInteger)application:(id)application supportedInterfaceOrientationsForWindow:(id)window { return 1; }
@end
@interface ChildDelegate : ParentDelegate
@end
@implementation ChildDelegate
@end
static NSUInteger FMHooked_appDelegate_supportedInterfaceOrientations(id object, SEL selector, id application, id window) {
    return 2;
}
#include "delegate.inc"

int main(void) {
    @autoreleasepool {
        unsigned failures=0, assertions=0;
#define EXPECT(...) do { assertions++; if(!(__VA_ARGS__)) { failures++; fprintf(stderr,"FAIL line %d\n",__LINE__); } } while(0)
        // Installing a hook with the wrong argument ABI can corrupt the host.
        EXPECT(OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@",@(@encode(uint32_t))]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@",@"@"]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@"]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"visible",@encode(void),@[]));
        EXPECT(OrbitMethodMatches(OrbitHookFixture.class,@"visible",@encode(BOOL),@[]));
        EXPECT(!OrbitMethodMatches(Nil,@"visible",@encode(BOOL),@[]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"missing",@encode(void),@[]));
        Class cls=OrbitHookFixture.class;
        NSString *className=@"OrbitHookFixture";
        EXPECT([OrbitMethodFailure(Nil,className,@"visible",@encode(BOOL),@[],nil)[@"reason"] isEqual:@"missing-class"]);
        EXPECT([OrbitMethodFailure(cls,className,@"missing",@encode(void),@[],nil)[@"reason"] isEqual:@"missing-selector"]);
        EXPECT(OrbitMethodFailure(cls,className,@"visible",@encode(BOOL),@[],nil)==nil);
        NSDictionary *wrongReturn=OrbitMethodFailure(cls,className,@"visible",@encode(void),@[],nil);
        EXPECT([wrongReturn[@"actualReturn"] isEqual:@(@encode(BOOL))]);
        NSDictionary *wrongCount=OrbitMethodFailure(cls,className,@"update:count:",@encode(void),@[@"@"],nil);
        EXPECT([wrongCount[@"actualArguments"] isEqual:@[@"@",@(@encode(uint32_t))]]);
        NSDictionary *wrongArg=OrbitMethodFailure(cls,className,@"update:count:",@encode(void),@[@"@",@"@"],nil);
        EXPECT([wrongArg[@"reason"] isEqual:@"abi-mismatch"]);
        EXPECT([wrongArg[@"selector"] isEqual:@"update:count:"]);
        EXPECT([wrongArg[@"expectedArguments"] isEqual:@[@[@"@",@"@"]]]);
        EXPECT(OrbitMethodFailure(cls,className,@"acceptObject:",@encode(void),@[@"@?"],@[@"@"])==nil);
        EXPECT(OrbitMethodFailure(cls,className,@"acceptBlock:",@encode(void),@[@"@?"],@[@"@"])==nil);
        NSDictionary *either=OrbitMethodFailure(cls,className,@"update:count:",@encode(void),@[@"@?"],@[@"@"]);
        EXPECT([either[@"expectedArguments"] isEqual:@[@[@"@?"],@[@"@"]]]);
        NSDictionary *missingFinal=OrbitMethodFailure(cls,@"FBScene",@"_performUpdateWithoutActivation:",@encode(void),@[@"@?"],@[@"@"]);
        EXPECT(OrbitLegacyFinalHookOmitted(YES,cls,missingFinal));
        EXPECT(!OrbitLegacyFinalHookOmitted(NO,cls,missingFinal));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,Nil,missingFinal));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,cls,nil));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,cls,wrongArg));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,cls,@{@"reason":@"abi-mismatch",@"selector":@"_performUpdateWithoutActivation:"}));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,cls,@{@"reason":@"missing-class",@"selector":@"_performUpdateWithoutActivation:"}));
        EXPECT(!OrbitLegacyFinalHookOmitted(YES,OrbitHookAliasFixture.class,missingFinal));
        ChildDelegate *child = [ChildDelegate new];
        FMHookAppDelegate(child);
        FMHookAppDelegate(child);
        EXPECT([child application:nil supportedInterfaceOrientationsForWindow:nil] == 2);
        EXPECT([[ParentDelegate new] application:nil supportedInterfaceOrientationsForWindow:nil] == 1);
        fprintf(stdout,"Multitask hook ABI tests: %u assertions, %u failures\n",assertions,failures);
        return failures?1:0;
    }
}
