#import "LCOrbitPetRuntime.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitHost.h"
#import <assert.h>

@implementation LCOrbitHost
+ (NSUserDefaults *)hostDefaults { return NSUserDefaults.standardUserDefaults; }
+ (BOOL)isHostUI { return YES; }
+ (NSString *)appGroupPath { return nil; }
+ (NSDictionary *)guestInfo { return nil; }
+ (NSString *)guestIdentifier { return @"test"; }
+ (UIWindowScene *)activeScene { return nil; }
+ (BOOL)isSupportedGuest { return NO; }
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        NSString *root = @(argv[1]);
        NSString *folder = [root stringByAppendingPathComponent:@"otter"];
        NSString *assets = [folder stringByAppendingPathComponent:@"assets"];
        NSFileManager *files = NSFileManager.defaultManager;
        assert([files createDirectoryAtPath:assets withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSDictionary *theme = @{@"schemaVersion":@1, @"id":@"otter", @"version":@"1", @"author":@"test",
            @"viewBox":@{@"x":@0, @"y":@0, @"width":@32, @"height":@32},
            @"states":@{@"idle":@[@"idle.png"], @"notification":@[@"notify.png"]}};
        NSData *json = [NSJSONSerialization dataWithJSONObject:theme options:0 error:NULL];
        assert([json writeToFile:[folder stringByAppendingPathComponent:@"theme.json"] atomically:YES]);
        NSData *png = [[NSData alloc] initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=" options:0];
        assert([png writeToFile:[assets stringByAppendingPathComponent:@"idle.png"] atomically:YES]);
        assert(![LCOrbitPetStore inspectFolderAtPath:folder]);
        assert([png writeToFile:[assets stringByAppendingPathComponent:@"notify.png"] atomically:YES]);
        NSArray *roots = @[root, root];
        NSArray *installed = [LCOrbitPetStore scanInstalledPetsInDirectories:roots];
        assert(installed.count == 1);
        LCOrbitInstalledPet *pet = installed.firstObject;
        assert([pet.selectionKey isEqual:@"clawd:otter"]);
        CGImageRef preview = [LCOrbitPetRuntime copyPreviewImageForPet:pet maxPixels:64];
        assert(preview);
        CGImageRelease(preview);
        assert(!LCOrbitPetIsSafeAssetFile(@"../idle.png"));
        assert(!LCOrbitPetIsValidThemeId(@"../otter"));
        assert([LCOrbitPetStore downloadByteLimitForCatalogEntry:@{@"codex":@YES}] == 20*1024*1024);
        assert(LCOrbitCodexRowFromToken(LCOrbitCodexRowToken(7)) == 7);
        assert([LCOrbitDockExpandFormLabel(YES) isEqual:@"宠物"]);
        LCOrbitPetStateMachine *machine = [[LCOrbitPetStateMachine alloc] initWithPet:pet nowMs:0];
        assert([machine evaluateAtMs:0].state == LCOrbitPetLogicalStateIdle);
        assert([machine evaluateAtMs:10000].dockedHidden);
        assert([machine evaluateAtMs:15000].state == LCOrbitPetLogicalStatePeeking);
        [machine notifyCurrentClipFinishedOneShotAtMs:15100];
        assert([machine evaluateAtMs:15200].dockedHidden);
        machine.appUpdateAvailable = YES;
        assert([machine evaluateAtMs:16000].alertTint == LCOrbitPetAlertTintYellow);
        machine.selfUpdateAvailable = YES;
        assert([machine evaluateAtMs:17000].alertTint == LCOrbitPetAlertTintRed);
        [machine setDragging:YES nowMs:18000];
        assert([machine evaluateAtMs:18000].state == LCOrbitPetLogicalStateDragging);
        puts("Pet scan, preview, resource validation and state transitions: PASS");
    }
}
