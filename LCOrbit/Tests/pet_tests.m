#import "LCOrbitPetRuntime.h"
#import "LCOrbitPetMotion.h"
#import "LCOrbitSettingsPolicy.h"
#import "LCOrbitHost.h"
#import "LCOrbitStorage.h"
#import <assert.h>

@implementation NSUserDefaults (TestGroup)
+ (NSString *)lcAppGroupPath { return [@(getenv("LC_HOME_PATH")) stringByAppendingPathComponent:@"Group"]; }
@end

@implementation LCOrbitHost
+ (NSUserDefaults *)hostDefaults { return NSUserDefaults.standardUserDefaults; }
+ (BOOL)isHostUI { return YES; }
+ (NSString *)appGroupPath { return nil; }
+ (NSDictionary *)guestInfo { return nil; }
+ (NSString *)guestIdentifier { return @"test"; }
+ (UIWindowScene *)activeScene { return nil; }
+ (BOOL)isSupportedGuest { return NO; }
@end

static void CheckMotion(void) {
    LCOrbitPetMotionSnapshot *snapshot = LCOrbitMotionCodexSnapshot(@{@"id":@"otter", @"displayName":@"Otter", @"spriteVersionNumber":@1});
    assert(snapshot);
    LCOrbitPetMotionStateMachine *motion = [[LCOrbitPetMotionStateMachine alloc] initWithSnapshot:snapshot nowMs:0];
    motion.dockDelayMs = 0;
    double start = [motion endDragToLeft:NO alreadyNearEdge:NO nowMs:0].nextDeadlineMs;
    assert(start >= 2000 && start <= 4000);
    LCOrbitPetMotionDisplayDecision *first = [motion advanceToMs:start];
    assert(![first.actualFile isEqual:LCOrbitCodexRowToken(0)]);
    double end = first.nextDeadlineMs;
    double next = [motion advanceToMs:end].nextDeadlineMs;
    assert(next-end >= 5000 && next-end <= 10000);
    assert(![[motion advanceToMs:next].actualFile isEqual:first.actualFile]);
    assert([motion playReaction:@"clickLeft"] > 0);
    assert([[motion currentDecisionAtMs:next].actualFile isEqual:LCOrbitCodexRowToken(3)]);
    assert([motion playReaction:@"clickRight"] > 0);
    assert([[motion currentDecisionAtMs:next].actualFile isEqual:LCOrbitCodexRowToken(4)]);
    assert([[motion beginDragOnLeft:NO nowMs:next+1].actualFile isEqual:LCOrbitCodexRowToken(1)]);
    assert([motion playReaction:@"clickLeft"] == 0);
    [motion endDragAtCenterX:100 nearEdge:NO nowMs:next+2];
    assert([motion enterBackgroundAtMs:next+3].nextDeadlineMs == 0);
    assert([motion playReaction:@"clickRight"] == 0);
    [motion enterForegroundAtMs:next+4 isChecking:NO];
    double mini = [motion dockOnEnterAtMs:next+5].nextDeadlineMs-next-5;
    assert(mini >= 6000 && mini <= 12000);
    motion.periodicPeekEnabled = YES;
    motion.periodicPeekIntervalMs = 5000;
    assert([motion dockOnEnterAtMs:20000].nextDeadlineMs == 25000);
    assert([motion advanceToMs:25000].positionStage != LCOrbitPetMotionPosDocked);
    [motion endDragAtCenterX:150 nearEdge:NO nowMs:30000];
    assert([motion advanceToMs:90000].sleepStage == LCOrbitPetMotionSleepSleeping);
    BOOL open = NO;
    assert([motion tapAtMs:90001 didOpenSettings:&open].sleepStage == LCOrbitPetMotionSleepWaking && open);
    assert([motion playReaction:@"clickRight"] == 0);
    assert([motion advanceToMs:96000].sleepStage == LCOrbitPetMotionSleepAwake);

    NSDictionary *theme = @{@"schemaVersion":@1, @"version":@"1", @"author":@"test",
        @"viewBox":@{@"x":@0, @"y":@0, @"width":@32, @"height":@32},
        @"states":@{@"idle":@[@"idle.png"]},
        @"idleAnimations":@[@{@"file":@"wave.png", @"duration":@1250}, @{@"file":@"missing.png"}]};
    snapshot = [LCOrbitPetMotionSnapshot localSnapshotWithData:[NSJSONSerialization dataWithJSONObject:theme options:0 error:NULL]
                                                  folderName:@"otter"];
    motion = [[LCOrbitPetMotionStateMachine alloc] initWithSnapshot:snapshot nowMs:0];
    motion.assetReadyLookup = ^BOOL(NSString *file) { return ![file isEqual:@"missing.png"]; };
    motion.dockDelayMs = 10000;
    start = [motion endDragToLeft:YES alreadyNearEdge:YES nowMs:0].nextDeadlineMs;
    assert(start >= 2000 && start <= 4000);
    first = [motion advanceToMs:start];
    assert([first.actualFile isEqual:@"wave.png"] && first.nextDeadlineMs == start+1250);
    assert([[motion advanceToMs:start+1250].actualFile isEqual:@"idle.png"]);
    assert([motion advanceToMs:10000].miniMode);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        CheckMotion();
        NSString *root = @(argv[1]);
        setenv("LC_HOME_PATH", argv[1], 1);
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
        NSString *legacy = [LCOrbitStorage.rootPath stringByAppendingPathComponent:@"Pets"];
        assert([LCOrbitPetStore.defaultStorageDirectory hasSuffix:@"Group/LiveContainer/Pets"]);
        assert([files createDirectoryAtPath:legacy withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *oldPath = [legacy stringByAppendingPathComponent:@"otter"];
        assert([files copyItemAtPath:folder toPath:oldPath error:NULL]);
        [LCOrbitStorage.preferences setObject:pet.selectionKey forKey:@"LCFloatingMenu.petSelectedId"];
        LCOrbitPetRuntime *runtime = LCOrbitPetRuntime.sharedRuntime;
        assert([runtime.activePet.folderPath isEqual:oldPath]);
        NSString *unavailable = [legacy stringByAppendingPathComponent:@".offline"];
        assert([files moveItemAtPath:oldPath toPath:unavailable error:NULL]);
        [runtime reloadActivePet];
        assert(!runtime.activePet && [[LCOrbitStorage.preferences stringForKey:@"LCFloatingMenu.petSelectedId"] isEqual:pet.selectionKey]);
        assert([files moveItemAtPath:unavailable toPath:oldPath error:NULL]);
        [runtime reloadActivePet];
        assert([runtime.activePet.selectionKey isEqual:pet.selectionKey]);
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
        assert([machine evaluateAtMs:0].mirrored);
        pet.spriteVersion = 1;
        assert(![machine evaluateAtMs:0].mirrored);
        pet.spriteVersion = 0;
        assert([machine evaluateAtMs:10000].dockedHidden);
        assert([machine evaluateAtMs:15449].dockedHidden);
        assert([machine evaluateAtMs:15450].state == LCOrbitPetLogicalStatePeeking);
        assert([machine evaluateAtMs:17249].position == LCOrbitPetPositionPeeking);
        assert([machine evaluateAtMs:17250].dockedHidden);
        assert([machine evaluateAtMs:22699].dockedHidden);
        assert([machine evaluateAtMs:22700].position == LCOrbitPetPositionPeeking);
        machine.peekIntervalSec = 0;
        assert([machine evaluateAtMs:22701].dockedHidden);
        assert([machine evaluateAtMs:32701].dockedHidden);
        machine.appUpdateAvailable = YES;
        assert([machine evaluateAtMs:33000].alertTint == LCOrbitPetAlertTintYellow);
        assert([machine evaluateAtMs:33000].dockedHidden);
        machine.selfUpdateAvailable = YES;
        assert([machine evaluateAtMs:34000].alertTint == LCOrbitPetAlertTintRed);
        assert(fabs([machine evaluateAtMs:34000].layerAlpha - 0.2) < 0.001);
        [machine setDragging:YES nowMs:35000];
        assert([machine evaluateAtMs:35000].state == LCOrbitPetLogicalStateDragging);
        assert([machine evaluateAtMs:49000].position == LCOrbitPetPositionVisible);
        machine.onLeft = NO;
        [machine setDragging:NO nowMs:50000];
        assert(![machine evaluateAtMs:50001].mirrored && ![machine evaluateAtMs:59999].dockedHidden);
        assert([machine evaluateAtMs:60000].dockedHidden);
        machine.hideDelaySec = 0;
        assert([machine evaluateAtMs:60001].position == LCOrbitPetPositionVisible);
        for (NSNumber *configured in @[@24, @85, @120]) {
            CGFloat size = configured.doubleValue;
            assert(LCOrbitPetCenterX(LCOrbitPetPositionVisible, YES, 390, size) == size/2+6);
            assert(LCOrbitPetCenterX(LCOrbitPetPositionVisible, NO, 390, size) == 390-size/2-6);
            assert(LCOrbitPetCenterX(LCOrbitPetPositionDocked, YES, 390, size) == -size*0.1);
            assert(LCOrbitPetCenterX(LCOrbitPetPositionDocked, NO, 390, size) == 390+size*0.1);
            assert(LCOrbitPetCenterX(LCOrbitPetPositionPeeking, YES, 390, size) == size*0.35);
            assert(LCOrbitPetCenterX(LCOrbitPetPositionPeeking, NO, 390, size) == 390-size*0.35);
        }
        puts("Pet scan, preview, resource validation and state transitions: PASS");
    }
}
