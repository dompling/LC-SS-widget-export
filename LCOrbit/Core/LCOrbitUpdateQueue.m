#import "LCOrbitUpdateEngineInternal.h"


@implementation LCOrbitUpdateProgress
- (BOOL)advance:(LCOrbitUpdateStage)next{
    if(!self.showsMask)return NO;
    if(next!=LCOrbitUpdateFailed && !(
        ((_stage==LCOrbitUpdateWaiting||_stage==LCOrbitUpdateDownloading)&&next==LCOrbitUpdateDownloading)||
        (_stage==LCOrbitUpdateDownloading&&next==LCOrbitUpdateReady)||
        (_stage==LCOrbitUpdateReady&&next==LCOrbitUpdateInstalling)||
        (_stage==LCOrbitUpdateInstalling&&next==LCOrbitUpdateSucceeded)))return NO;
    _stage=next;
    _fraction=next==LCOrbitUpdateDownloading?-1:0;
    return YES;
}
- (void)written:(int64_t)bytes expected:(int64_t)expected{
    if(_stage==LCOrbitUpdateDownloading)
        _fraction=expected>0?MIN(1.0,MAX(0.0,(double)bytes/expected)):-1;
}
- (NSString *)caption{
    switch(_stage){
        case LCOrbitUpdateWaiting: case LCOrbitUpdateReady:return @"等待中…";
        case LCOrbitUpdateDownloading:return _fraction<0?@"下载中…":
            [NSString stringWithFormat:@"%ld%%",(long)(_fraction*100)];
        case LCOrbitUpdateInstalling:return @"安装中…";
        default:return nil;
    }
}
- (BOOL)showsMask{return _stage!=LCOrbitUpdateSucceeded&&_stage!=LCOrbitUpdateFailed;}
- (BOOL)clearBadge{return _stage==LCOrbitUpdateSucceeded;}
@end


BOOL LCOrbitGridMaySelect(LCOrbitGridPhase phase, BOOL owner, BOOL progressVisible,
                                 BOOL exactPrompt, NSInteger choices, BOOL exactPath,
                                 BOOL samePayload, BOOL originalUnchanged) {
    return phase == LCOrbitGridAwaitChoice && owner && progressVisible && exactPrompt &&
           choices == 3 && exactPath && samePayload && originalUnchanged;
}
LCOrbitGridDecision LCOrbitGridPoll(LCOrbitGridPhase phase, BOOL connected, BOOL busy,
                                    BOOL prompt, BOOL expired) {
    if (!connected || prompt || expired) return LCOrbitGridStop;
    return phase == LCOrbitGridSigning && !busy ? LCOrbitGridVerify : LCOrbitGridWait;
}
BOOL LCOrbitGridVerified(BOOL identity, BOOL version, BOOL build, BOOL replaced) {
    return identity && version && build && replaced;
}

@implementation LCOrbitUpdateQueue {
    NSArray<NSDictionary *> *_items;
    NSUInteger _index, _succeeded, _failed;
}

- (instancetype)initWithUpdates:(NSArray<NSDictionary *> *)updates installedApps:(NSArray<NSDictionary *> *)apps {
    if (!(self = [super init])) return nil;
    NSMutableDictionary *targets = [NSMutableDictionary dictionary];
    NSMutableSet *duplicates = [NSMutableSet set];
    for (NSDictionary *app in apps) {
        NSString *bid = app[@"bundleId"];
        if (targets[bid]) [duplicates addObject:bid];
        targets[bid] = app;
    }
    NSMutableArray *items = [NSMutableArray array];
    NSMutableDictionary *meters = [NSMutableDictionary dictionary];
    for (NSDictionary *update in updates) {
        NSString *bid = update[@"bundleId"];
        NSDictionary *app = targets[bid];
        if (!app || meters[bid] || [duplicates containsObject:bid] ||
            [app[@"isHidden"] boolValue] || [app[@"isLocked"] boolValue] ||
            ![update[@"localVersion"] isEqual:app[@"version"]] ||
            ![update[@"downloadURL"] length] ||
            OrbitVMCompareVersions(update[@"latestVersion"], app[@"version"]) != NSOrderedDescending ||
            [LCOrbitUpdateBinding isIgnored:bid version:update[@"latestVersion"]]) continue;
        [items addObject:update];
        meters[bid] = [LCOrbitUpdateProgress new];
    }
    _items = [items sortedArrayUsingDescriptors:@[
        [NSSortDescriptor sortDescriptorWithKey:@"appName" ascending:YES selector:@selector(localizedCaseInsensitiveCompare:)],
        [NSSortDescriptor sortDescriptorWithKey:@"bundleId" ascending:YES]
    ]];
    _progressByBundleID = meters.copy;
    return self;
}

- (NSDictionary *)current {
    return _index < _items.count ? _items[_index] : nil;
}

- (NSDictionary *)summary {
    return @{@"total":@(_items.count), @"succeeded":@(_succeeded), @"failed":@(_failed),
             @"cancelled":@(_cancelled), @"remaining":@(_items.count - _succeeded - _failed)};
}

- (void)finishCurrentWithSuccess:(BOOL)success {
    if (!self.current) return;
    LCOrbitUpdateProgress *meter = _progressByBundleID[self.current[@"bundleId"]];
    LCOrbitUpdateStage terminal = success ? LCOrbitUpdateSucceeded : LCOrbitUpdateFailed;
    if (meter.stage != terminal && ![meter advance:terminal]) return;
    if (success) _succeeded++; else _failed++;
    _index = _cancelled ? _items.count : _index + 1;
}

- (void)cancel {
    _cancelled = YES;
    BOOL installing = self.current && _progressByBundleID[self.current[@"bundleId"]].stage == LCOrbitUpdateInstalling;
    for (NSUInteger index = _index + installing; index < _items.count; index++)
        [_progressByBundleID[_items[index][@"bundleId"]] advance:LCOrbitUpdateFailed];
    if (!installing) _index = _items.count;
}
@end
