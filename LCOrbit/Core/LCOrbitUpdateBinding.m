#import "LCOrbitUpdateEngineInternal.h"

static void SetEntry(NSString *key, NSString *bid, id value) {
    NSMutableDictionary *entries = [UpdateDict(UpdateRead(key)) mutableCopy];
    entries[bid] = value;
    UpdateWrite(key, entries);
}

@implementation LCOrbitUpdateBinding
+ (NSDictionary *)bindings { return UpdateDict(UpdateRead(@"githubBindings")); }
+ (NSDictionary *)candidates { return UpdateDict(UpdateRead(@"githubCandidates")); }

+ (NSString *)normalizedRepo:(NSString *)repo {
    NSString *name = [OrbitSearchSafeString(repo) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSString *prefix in @[@"https://github.com/", @"http://github.com/", @"github.com/"])
        if ([name.lowercaseString hasPrefix:prefix]) name = [name substringFromIndex:prefix.length];
    if ([name hasSuffix:@"/"]) name = [name substringToIndex:name.length - 1];
    if ([name hasSuffix:@".git"]) name = [name substringToIndex:name.length - 4];
    if (!name.length || [name hasSuffix:@"/."] || [name hasSuffix:@"/.."]) return nil;
    return [name rangeOfString:@"^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$"
                       options:NSRegularExpressionSearch].length == name.length ? name : nil;
}

+ (NSDictionary *)sectionsForApps:(NSArray *)apps {
    NSDictionary *bindings = self.bindings, *candidates = self.candidates;
    NSDictionary *channels = UpdateDict(UpdateRead(@"channelPrefs"));
    NSSet *covered = [NSSet setWithArray:UpdateArray(UpdateRead(@"sourceCoveredBids"))];
    NSMutableArray *bound = [NSMutableArray array], *other = [NSMutableArray array], *pending = [NSMutableArray array];
    NSArray *sections = @[bound, other, pending];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *app in apps) {
        NSString *bid = app[@"bundleId"];
        if (!bid.length || [seen containsObject:bid]) continue;
        [seen addObject:bid];
        NSInteger zone = OrbitBindingZone(bid, candidates, bindings, channels, covered);
        if (zone >= 0) [sections[zone] addObject:app];
    }
    return @{@"bound":bound, @"other":other, @"pending":pending};
}

+ (BOOL)bindRepo:(NSString *)repo bundleID:(NSString *)bundleID {
    NSString *name = [self normalizedRepo:repo];
    if (!name || !bundleID.length || !LCOrbitModulesEnabled()) return NO;
    @synchronized(self) {
        SetEntry(@"githubBindings", bundleID, name);
        SetEntry(@"hintRejected", bundleID, nil);
        return [self.bindings[bundleID] isEqual:name];
    }
}

+ (void)unbindBundleID:(NSString *)bundleID {
    if (!bundleID.length || !LCOrbitModulesEnabled()) return;
    @synchronized(self) {
        NSString *repo = self.bindings[bundleID];
        if (!repo) return;
        SetEntry(@"hintRejected", bundleID, repo);
        SetEntry(@"githubBindings", bundleID, nil);
    }
    [LCOrbitUpdateEngine revalidate];
}

+ (NSString *)resolveItems:(NSArray *)items app:(NSDictionary *)app complete:(BOOL)complete {
    NSString *bid = app[@"bundleId"];
    @synchronized(self) {
        if (self.bindings[bid] || !complete || !LCOrbitModulesEnabled()) return nil;
        NSDictionary *old = UpdateDict(self.candidates[bid]);
        if (OrbitBoolFlag(old, @"ignored")) return nil;
        NSDictionary *top = items.firstObject;
        NSInteger score = [top[@"score"] integerValue];
        NSInteger runner = items.count > 1 ? [items[1][@"score"] integerValue] : 0;
        SetEntry(@"githubCandidates", bid, OrbitReconcileCandidateEntry(old, app[@"name"],
            app[@"version"], items, NSDate.date.timeIntervalSince1970));
        NSString *repo = top[@"repo"];
        NSString *rejected = UpdateDict(UpdateRead(@"hintRejected"))[bid];
        if (!OrbitBoolFlag(old, @"handled") && score >= 100 && score - runner >= 25 &&
            OrbitCandidateAutoBindAllowed(top[@"assetKindCode"], top[@"downloadURL"]) &&
            ![rejected.lowercaseString isEqual:repo.lowercaseString] && [self bindRepo:repo bundleID:bid])
            return repo;
        return nil;
    }
}

+ (NSArray *)ignoredEntries {
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    for (NSDictionary *app in LCOrbitUpdateEngine.installedApps) names[app[@"bundleId"]] = app[@"name"];
    return OrbitUnifiedIgnoreEntries(self.candidates, UpdateDict(UpdateRead(@"ignoredVersions")), names);
}

+ (NSString *)channelForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return @"auto";
    return OrbitChannelPref(UpdateDict(UpdateRead(@"channelPrefs")), bundleID);
}

+ (void)setChannel:(NSString *)channel bundleID:(NSString *)bundleID {
    if (!bundleID.length || !LCOrbitModulesEnabled()) return;
    NSString *value = [channel isEqualToString:@"source"] || [channel isEqualToString:@"github"]
        ? channel : @"auto";
    @synchronized (self) {
        SetEntry(@"channelPrefs", bundleID, value);
    }
    [LCOrbitUpdateEngine revalidate];
}

+ (NSString *)ignoredVersionForBundleID:(NSString *)bundleID {
    if (!bundleID.length) return @"";
    return OrbitSearchSafeString(UpdateDict(UpdateRead(@"ignoredVersions"))[bundleID]) ?: @"";
}

+ (BOOL)isIgnored:(NSString *)bundleID version:(NSString *)version {
    if (OrbitBoolFlag(UpdateDict(self.candidates[bundleID]), @"ignored")) return YES;
    NSString *ignored = OrbitSearchSafeString(UpdateDict(UpdateRead(@"ignoredVersions"))[bundleID]);
    return ignored.length && version.length && OrbitVMCompareVersions(ignored, version) == NSOrderedSame;
}

+ (void)setAppIgnored:(BOOL)ignored bundleID:(NSString *)bundleID {
    if (!bundleID.length || !LCOrbitModulesEnabled()) return;
    @synchronized(self) {
        NSMutableDictionary *entry = [UpdateDict(self.candidates[bundleID]) mutableCopy];
        entry[@"ignored"] = @(ignored);
        SetEntry(@"githubCandidates", bundleID, entry);
    }
    [LCOrbitUpdateEngine revalidate];
}

+ (void)setIgnoredVersion:(NSString *)version bundleID:(NSString *)bundleID {
    if (!bundleID.length || !LCOrbitModulesEnabled()) return;
    @synchronized(self) {
        SetEntry(@"ignoredVersions", bundleID, version.length ? version : nil);
    }
    [LCOrbitUpdateEngine revalidate];
}
@end
