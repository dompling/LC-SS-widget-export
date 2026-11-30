#import <Foundation/Foundation.h>
#import <objc/runtime.h>

extern BOOL OrbitMethodMatches(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments);

extern NSUInteger OrbitWindowInitializerCapabilities(Class cls);
extern NSString *OrbitMethodMismatch(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments);

@interface LegacyWindow : NSObject
@end
@implementation LegacyWindow
- (id)initWindowName:(id)n bundleId:(id)b dataUUID:(id)d rootVC:(id)r { return [super init]; }
@end
@interface ScopedWindow : NSObject
@end
@implementation ScopedWindow
- (id)initWindowName:(id)n bundleId:(id)b dataUUID:(id)d scope:(id)s rootVC:(id)r { return [super init]; }
@end
@interface BothWindow : LegacyWindow
@end
@implementation BothWindow
- (id)initWindowName:(id)n bundleId:(id)b dataUUID:(id)d scope:(id)s rootVC:(id)r { return [super init]; }
@end
@interface WrongWindow : NSObject
@end
@implementation WrongWindow
- (id)initWindowName:(id)n bundleId:(id)b dataUUID:(id)d scope:(NSInteger)s rootVC:(id)r { return [super init]; }
@end

@interface OrbitHookFixture : NSObject
- (void)update:(id)value count:(uint32_t)count;
- (BOOL)visible;
@end
@implementation OrbitHookFixture
- (void)update:(id)value count:(uint32_t)count {}
- (BOOL)visible { return YES; }
@end

int main(void) {
    @autoreleasepool {
        unsigned failures=0, assertions=0;
#define EXPECT(condition) do { assertions++; if(!(condition)) { failures++; fprintf(stderr,"FAIL line %d\n",__LINE__); } } while(0)
        // Installing a hook with the wrong argument ABI can corrupt the host.
        EXPECT(OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@",@(@encode(uint32_t))]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@",@"@"]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"update:count:",@encode(void),@[@"@"]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"visible",@encode(void),@[]));
        EXPECT(OrbitMethodMatches(OrbitHookFixture.class,@"visible",@encode(BOOL),@[]));
        EXPECT(!OrbitMethodMatches(Nil,@"visible",@encode(BOOL),@[]));
        EXPECT(!OrbitMethodMatches(OrbitHookFixture.class,@"missing",@encode(void),@[]));
        EXPECT(OrbitWindowInitializerCapabilities(LegacyWindow.class)==1);
        EXPECT(OrbitWindowInitializerCapabilities(ScopedWindow.class)==2);
        EXPECT(OrbitWindowInitializerCapabilities(BothWindow.class)==3);
        EXPECT(OrbitWindowInitializerCapabilities(WrongWindow.class)==0);
        EXPECT(OrbitWindowInitializerCapabilities(Nil)==0);
        EXPECT(OrbitMethodMismatch(OrbitHookFixture.class,@"visible",@encode(BOOL),@[])==nil);
        EXPECT([OrbitMethodMismatch(OrbitHookFixture.class,@"visible",@encode(void),@[]) containsString:@"actual"]);
        EXPECT([OrbitMethodMismatch(Nil,@"missing",@encode(void),@[]) containsString:@"<missing>"]);
        fprintf(stdout,"Multitask hook ABI tests: %u assertions, %u failures\n",assertions,failures);
        return failures?1:0;
    }
}
