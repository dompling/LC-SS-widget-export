#import "LCOrbitUpdateEngine.h"
#import "LCOrbitMigration.h"
#include <ctype.h>

static inline NSDictionary *UpdateDict(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
static inline NSArray *UpdateArray(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}
static inline id UpdateRead(NSString *key) {
    return [LCOrbitStorage objectForKey:key module:@"LCOrbit.module.update"];
}
static inline void UpdateWrite(NSString *key, id value) {
    [LCOrbitStorage setObject:value forKey:key module:@"LCOrbit.module.update"];
}

@interface LCOrbitUpdateBinding (Detection)
+ (NSString *)normalizedRepo:(NSString *)repo;
+ (NSString *)resolveItems:(NSArray *)items app:(NSDictionary *)app complete:(BOOL)complete;
@end

/// GitHub 全网搜索（走 LCOrbitGitHub）。实现见 LCOrbitUpdateSearch.m。
@interface LCOrbitUpdateBinding (Search)
+ (NSArray<NSDictionary *> *)searchCandidatesForApp:(NSDictionary *)app
                                              token:(NSString *)token
                                           progress:(void (^)(NSString *stage))progress
                                            stopped:(BOOL *)stoppedOut;
+ (BOOL)autoBindIfConfident:(NSArray *)verified app:(NSDictionary *)app;
@end

static inline NSString *OrbitSearchSafeString(id v) {
    return [v isKindOfClass:NSString.class] ? v
         : ([v isKindOfClass:NSNumber.class] ? [v stringValue] : nil);
}
static inline NSString *OrbitSearchNormName(NSString *s) {
    s = OrbitSearchSafeString(s) ?: @"";
    NSMutableString *o = [NSMutableString string];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < 128 && isalnum((int)c)) [o appendFormat:@"%c", tolower((int)c)];
    }
    return o;
}
static inline BOOL OrbitNameHasCJK(NSString *s) {
    s = OrbitSearchSafeString(s) ?: @"";
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF)) return YES;
    }
    return NO;
}
static inline NSString *OrbitBundleTail(NSString *bid) {
    NSString *b = [OrbitSearchSafeString(bid) stringByTrimmingCharactersInSet:
                   NSCharacterSet.whitespaceCharacterSet];
    if (!b.length) return nil;
    NSString *tail = [b componentsSeparatedByString:@"."].lastObject ?: @"";
    NSString *norm = OrbitSearchNormName(tail);
    if (norm.length < 5) return nil;
    BOOL hasLetter = NO;
    for (NSUInteger i = 0; i < norm.length; i++) {
        unichar c = [norm characterAtIndex:i];
        if (c >= 'a' && c <= 'z') { hasLetter = YES; break; }
    }
    if (!hasLetter) return nil;
    static NSSet *generic;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        generic = [NSSet setWithObjects:@"app", @"ios", @"iphone", @"ipad", @"client",
                   @"mobile", @"free", @"lite", @"pro", @"plus", @"main", @"core",
                   @"beta", @"release", @"official", @"application", @"software", nil];
    });
    if ([generic containsObject:norm]) return nil;
    return tail;
}
static inline NSArray *OrbitSearchPlan(NSString *appName, NSString *bid) {
    NSString *name = [[OrbitSearchSafeString(appName) ?: @""
        stringByReplacingOccurrencesOfString:@"\"" withString:@""]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *b = [OrbitSearchSafeString(bid) stringByTrimmingCharactersInSet:
                   NSCharacterSet.whitespaceCharacterSet];
    NSMutableArray *plan = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    void (^add)(NSString *, NSString *) = ^(NSString *q, NSString *kind) {
        if (q.length && ![seen containsObject:q]) {
            [seen addObject:q];
            [plan addObject:@{@"q": q, @"kind": kind}];
        }
    };
    if (b.length) add(b, @"bid");
    NSString *an = OrbitSearchNormName(name);
    BOOL cjk = OrbitNameHasCJK(name);
    if (an.length >= 2) {
        add([NSString stringWithFormat:@"%@ in:name", name], @"name");
        add([NSString stringWithFormat:@"%@ ios in:name,description", name], @"ios");
    }
    if (cjk && name.length >= 2) {
        NSString *tail = OrbitBundleTail(b);
        if (tail && ![OrbitSearchNormName(tail) isEqualToString:an])
            add([NSString stringWithFormat:@"%@ in:name", tail], @"tail");
        add([NSString stringWithFormat:@"%@ in:name,description", name], @"cname");
    } else if (an.length < 2) {
        NSString *tail = OrbitBundleTail(b);
        if (tail) add([NSString stringWithFormat:@"%@ in:name", tail], @"tail");
    }
    return plan;
}
static inline BOOL OrbitPoolHasExactMatch(NSArray *poolItems, NSString *appName, NSString *bid) {
    NSString *an = OrbitSearchNormName(appName);
    NSString *tailNorm = OrbitSearchNormName(OrbitBundleTail(bid));
    NSString *b = [OrbitSearchSafeString(bid) lowercaseString];
    for (id item0 in poolItems ?: @[]) {
        if (![item0 isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *item = item0;
        NSString *rn = OrbitSearchNormName(OrbitSearchSafeString(item[@"name"]) ?: @"");
        if (an.length >= 2 && [rn isEqualToString:an]) return YES;
        if (tailNorm.length >= 5 && [rn isEqualToString:tailNorm]) return YES;
        NSString *desc = [OrbitSearchSafeString(item[@"description"]) ?: @"" lowercaseString];
        if (b.length && [desc containsString:b]) return YES;
    }
    return NO;
}
static inline BOOL OrbitSearchShouldStopBefore(NSArray *plan, NSUInteger index,
                                              NSArray *poolItems,
                                              NSString *appName, NSString *bid) {
    if (index == 0 || index >= plan.count) return NO;
    BOOL ranNameQuery = NO;
    for (NSUInteger i = 0; i < index; i++) {
        NSString *kind = plan[i][@"kind"];
        if ([kind isEqualToString:@"name"] || [kind isEqualToString:@"tail"]) {
            ranNameQuery = YES;
            break;
        }
    }
    if (!ranNameQuery) return NO;
    return OrbitPoolHasExactMatch(poolItems, appName, bid);
}
static inline BOOL OrbitCJKNameMatchesRepo(NSDictionary *repo, NSString *appName) {
    NSString *name = [OrbitSearchSafeString(appName) stringByTrimmingCharactersInSet:
                      NSCharacterSet.whitespaceCharacterSet];
    if (name.length < 2 || !OrbitNameHasCJK(name)) return NO;
    NSString *rn = OrbitSearchSafeString(repo[@"name"]) ?: @"";
    NSString *desc = OrbitSearchSafeString(repo[@"description"]) ?: @"";
    return [rn containsString:name] || [desc containsString:name];
}
static inline BOOL OrbitRepoTailExact(NSDictionary *repo, NSString *bid) {
    NSString *tailNorm = OrbitSearchNormName(OrbitBundleTail(bid));
    if (tailNorm.length < 5) return NO;
    NSString *rn = OrbitSearchNormName(OrbitSearchSafeString(repo[@"name"]) ?: @"");
    return [rn isEqualToString:tailNorm];
}
static inline NSInteger OrbitCandidateScore(NSDictionary *repo, NSString *appName, NSString *bid) {
    NSString *rn = OrbitSearchNormName(OrbitSearchSafeString(repo[@"name"]) ?: @"");
    NSString *an = OrbitSearchNormName(appName);
    if (rn.length < 2) return -1;
    NSString *desc = [OrbitSearchSafeString(repo[@"description"]) ?: @"" lowercaseString];
    NSString *b = [OrbitSearchSafeString(bid) lowercaseString];
    BOOL bidInDesc = b.length && [desc containsString:b];
    NSInteger score = 0;
    BOOL capAt99 = NO;
    if (an.length >= 2) {
        if ([rn isEqualToString:an]) score += 50;
        else if ([rn hasPrefix:an] || [an hasPrefix:rn]) score += 25;
        else if ([rn containsString:an] || [an containsString:rn]) score += 15;
        else if (bidInDesc) score += 40;
        else if (OrbitRepoTailExact(repo, bid)) { score += 50; capAt99 = YES; }
        else if (OrbitCJKNameMatchesRepo(repo, appName)) { score += 50; capAt99 = YES; }
        else return -1;
    } else {
        if (bidInDesc) score += 60;
        else if (OrbitRepoTailExact(repo, bid)) { score += 50; capAt99 = YES; }
        else if (OrbitCJKNameMatchesRepo(repo, appName)) { score += 50; capAt99 = YES; }
        else return -1;
    }
    NSString *lang = OrbitSearchSafeString(repo[@"language"]) ?: @"";
    if ([lang isEqualToString:@"Swift"] || [lang isEqualToString:@"Objective-C"] ||
        [lang isEqualToString:@"Objective-C++"]) score += 25;
    NSArray *topics = [repo[@"topics"] isKindOfClass:NSArray.class] ? repo[@"topics"] : @[];
    for (id t0 in topics) {
        NSString *t = OrbitSearchSafeString(t0);
        if (!t) continue;
        if ([@[@"ios", @"ipa", @"tweak", @"sideload", @"livecontainer", @"altstore",
               @"sidestore"] containsObject:t.lowercaseString]) score += 15;
    }
    if ([desc containsString:@"ios"] || [desc containsString:@"ipa"] ||
        [desc containsString:@"iphone"] || [desc containsString:@"sideload"]) score += 15;
    if (bidInDesc) score += 30;
    if ([repo[@"archived"] isKindOfClass:NSNumber.class] && [repo[@"archived"] boolValue])
        score -= 20;
    if (capAt99 && score > 99) score = 99;
    return score;
}
static inline BOOL OrbitRepoHasIOSSignal(NSDictionary *repo, NSString *appName, NSString *bid) {
    NSString *lang = OrbitSearchSafeString(repo[@"language"]) ?: @"";
    if ([lang isEqualToString:@"Swift"] || [lang isEqualToString:@"Objective-C"] ||
        [lang isEqualToString:@"Objective-C++"]) return YES;
    NSString *desc = [OrbitSearchSafeString(repo[@"description"]) ?: @"" lowercaseString];
    if ([desc containsString:@"ios"] || [desc containsString:@"ipa"] ||
        [desc containsString:@"iphone"] || [desc containsString:@"sideload"]) return YES;
    NSString *b = [OrbitSearchSafeString(bid) lowercaseString];
    if (b.length && [desc containsString:b]) return YES;
    NSArray *topics = [repo[@"topics"] isKindOfClass:NSArray.class] ? repo[@"topics"] : @[];
    for (id t0 in topics) {
        NSString *t = OrbitSearchSafeString(t0);
        if (!t) continue;
        if ([@[@"ios", @"ipa", @"tweak", @"sideload", @"livecontainer", @"altstore",
               @"sidestore"] containsObject:t.lowercaseString]) return YES;
    }
    if (OrbitRepoTailExact(repo, bid)) return YES;
    if (OrbitCJKNameMatchesRepo(repo, appName)) return YES;
    return NO;
}
static inline NSString *OrbitChannelPref(NSDictionary *prefs, NSString *bid) {
    NSString *v = OrbitSearchSafeString(prefs[bid]);
    return ([v isEqualToString:@"source"] || [v isEqualToString:@"github"]) ? v : @"auto";
}
static inline BOOL OrbitChannelAllowsSource(NSDictionary *prefs, NSString *bid) {
    return ![OrbitChannelPref(prefs, bid) isEqualToString:@"github"];
}
static inline BOOL OrbitChannelAllowsGitHub(NSDictionary *prefs, NSString *bid) {
    return ![OrbitChannelPref(prefs, bid) isEqualToString:@"source"];
}
static inline BOOL OrbitChannelExplicitAuto(NSDictionary *prefs, NSString *bid) {
    return [OrbitSearchSafeString(prefs[bid]) isEqualToString:@"auto"];
}
static inline BOOL OrbitBoolFlag(NSDictionary *d, NSString *key) {
    return [d[key] isKindOfClass:NSNumber.class] && [d[key] boolValue];
}
static inline NSArray *OrbitCandidateItems(NSDictionary *cand) {
    return [cand[@"items"] isKindOfClass:NSArray.class] ? cand[@"items"] : @[];
}
static inline NSArray *OrbitCandidateRepos(NSArray *items) {
    NSMutableArray *repos = [NSMutableArray array];
    for (id it0 in items ?: @[]) {
        if (![it0 isKindOfClass:NSDictionary.class]) continue;
        NSString *repo = OrbitSearchSafeString(((NSDictionary *)it0)[@"repo"]);
        if (repo.length && ![repos containsObject:repo]) [repos addObject:repo];
    }
    return repos;
}
static inline NSInteger OrbitBindingZone(NSString *bid, NSDictionary *candidates,
                                        NSDictionary *bindings,
                                        NSDictionary *channelPrefs,
                                        id sourceCoveredBids) {
    NSDictionary *cand = [candidates[bid] isKindOfClass:NSDictionary.class]
        ? candidates[bid] : nil;
    if (cand && OrbitBoolFlag(cand, @"ignored")) return -1;
    if (OrbitSearchSafeString(bindings[bid]).length) return 0;
    if (OrbitChannelExplicitAuto(channelPrefs, bid)) return 1;
    NSSet *covered = [sourceCoveredBids isKindOfClass:NSSet.class] ? sourceCoveredBids
        : ([sourceCoveredBids isKindOfClass:NSArray.class]
               ? [NSSet setWithArray:sourceCoveredBids] : [NSSet set]);
    if (OrbitChannelAllowsSource(channelPrefs, bid) && [covered containsObject:bid])
        return 1;
    return 2;
}
static inline NSArray *OrbitUnifiedIgnoreEntries(NSDictionary *candidates,
                                                NSDictionary *ignoredVersions,
                                                NSDictionary *installedNames) {
    NSMutableSet *bids = [NSMutableSet set];
    for (NSString *bid in candidates.allKeys ?: @[]) {
        NSDictionary *cand = [candidates[bid] isKindOfClass:NSDictionary.class]
            ? candidates[bid] : nil;
        if (cand && OrbitBoolFlag(cand, @"ignored")) [bids addObject:bid];
    }
    for (NSString *bid in ignoredVersions.allKeys ?: @[])
        if (OrbitSearchSafeString(ignoredVersions[bid]).length) [bids addObject:bid];
    NSMutableArray *entries = [NSMutableArray array];
    for (NSString *bid in [bids.allObjects sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *cand = [candidates[bid] isKindOfClass:NSDictionary.class]
            ? candidates[bid] : nil;
        NSString *name = OrbitSearchSafeString(installedNames[bid]);
        if (!name.length) name = OrbitSearchSafeString(cand[@"appName"]);
        if (!name.length) name = bid;
        if (cand && OrbitBoolFlag(cand, @"ignored"))
            [entries addObject:@{@"bid": bid, @"type": @"app", @"appName": name}];
        NSString *ver = OrbitSearchSafeString(ignoredVersions[bid]);
        if (ver.length)
            [entries addObject:@{@"bid": bid, @"type": @"version",
                                 @"appName": name, @"version": ver}];
    }
    return entries;
}
static inline NSDictionary *OrbitReconcileCandidateEntry(NSDictionary *old,
                                                        NSString *appName,
                                                        NSString *localVersion,
                                                        NSArray *newItems,
                                                        NSTimeInterval now) {
    NSMutableDictionary *e = [NSMutableDictionary dictionary];
    e[@"appName"] = appName ?: @"";
    e[@"localVersion"] = localVersion ?: @"";
    e[@"items"] = newItems ?: @[];
    e[@"ts"] = @(now);
    BOOL wasIgnored = OrbitBoolFlag(old, @"ignored");
    BOOL wasHandled = OrbitBoolFlag(old, @"handled");
    if (!wasIgnored && !wasHandled) return e;
    NSArray *handledRepos = [old[@"handledRepos"] isKindOfClass:NSArray.class]
        ? old[@"handledRepos"] : OrbitCandidateRepos(OrbitCandidateItems(old));
    BOOL hasNewRepo = NO;
    for (NSString *repo in OrbitCandidateRepos(newItems))
        if (![handledRepos containsObject:repo]) { hasNewRepo = YES; break; }
    if (hasNewRepo && !wasIgnored) return e;
    if (wasIgnored) e[@"ignored"] = @YES;
    if (wasHandled) {
        e[@"handled"] = @YES;
        e[@"handledAt"] = [old[@"handledAt"] isKindOfClass:NSNumber.class]
            ? old[@"handledAt"] : @(now);
    }
    e[@"handledRepos"] = handledRepos;
    return e;
}
static inline BOOL OrbitShouldResearchCandidate(NSDictionary *cand,
                                               NSTimeInterval now, BOOL force) {
    if (![cand isKindOfClass:NSDictionary.class]) return YES;
    if (OrbitBoolFlag(cand, @"ignored")) return NO;
    if (OrbitCandidateItems(cand).count &&
        !OrbitBoolFlag(cand, @"ignored") && !OrbitBoolFlag(cand, @"handled")) return NO;
    NSTimeInterval ts = [cand[@"ts"] isKindOfClass:NSNumber.class]
        ? [cand[@"ts"] doubleValue] : 0;
    return now - ts > (force ? 3600 : 24 * 3600);
}

static inline NSString *OrbitVMSafeString(id v) {
    return [v isKindOfClass:NSString.class] ? v
         : ([v isKindOfClass:NSNumber.class] ? [v stringValue] : nil);
}
static inline NSComparisonResult OrbitVMCompareVersions(NSString *a, NSString *b) {
    NSString *sa = [OrbitVMSafeString(a) stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceCharacterSet] ?: @"";
    NSString *sb = [OrbitVMSafeString(b) stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceCharacterSet] ?: @"";
    if ([sa hasPrefix:@"v"] || [sa hasPrefix:@"V"]) sa = [sa substringFromIndex:1];
    if ([sb hasPrefix:@"v"] || [sb hasPrefix:@"V"]) sb = [sb substringFromIndex:1];
    BOOL preA = [sa containsString:@"-"], preB = [sb containsString:@"-"];
    for (NSString *sep in @[@"+", @"-"]) {
        NSRange ra = [sa rangeOfString:sep];
        if (ra.location != NSNotFound) sa = [sa substringToIndex:ra.location];
        NSRange rb = [sb rangeOfString:sep];
        if (rb.location != NSNotFound) sb = [sb substringToIndex:rb.location];
    }
    NSArray *pa = [sa componentsSeparatedByString:@"."];
    NSArray *pb = [sb componentsSeparatedByString:@"."];
    BOOL anyNum = NO;
    for (NSUInteger i = 0; i < MAX(pa.count, pb.count); i++) {
        NSString *xa = i < pa.count ? pa[i] : @"0";
        NSString *xb = i < pb.count ? pb[i] : @"0";
        NSScanner *sca = [NSScanner scannerWithString:xa];
        NSScanner *scb = [NSScanner scannerWithString:xb];
        NSInteger na = 0, nb = 0;
        BOOL oka = [sca scanInteger:&na], okb = [scb scanInteger:&nb];
        if (oka || okb) anyNum = YES;
        if (!oka && !okb) {
            NSComparisonResult c = [xa.lowercaseString compare:xb.lowercaseString];
            if (c != NSOrderedSame) return c;
            continue;
        }
        if (na != nb) return na > nb ? NSOrderedDescending : NSOrderedAscending;
    }
    if (!anyNum) return [sa compare:sb];
    if (preA && !preB) return NSOrderedAscending;
    if (!preA && preB) return NSOrderedDescending;
    return NSOrderedSame;
}
static inline BOOL OrbitVMIsHashLikeVersion(NSString *v) {
    NSString *s = [OrbitVMSafeString(v) stringByTrimmingCharactersInSet:
                   NSCharacterSet.whitespaceCharacterSet] ?: @"";
    if (s.length < 7) return NO;
    if ([s hasPrefix:@"v"] || [s hasPrefix:@"V"]) s = [s substringFromIndex:1];
    BOOL allHex = YES;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
            { allHex = NO; break; }
    }
    if (allHex) return YES;
    unichar c0 = [s characterAtIndex:0];
    return !(c0 >= '0' && c0 <= '9');
}
static inline BOOL OrbitVMShouldRecord(NSString *srcVer, NSString *plistVer) {
    if (!OrbitVMSafeString(srcVer).length || !OrbitVMSafeString(plistVer).length)
        return NO;
    if (OrbitVMIsHashLikeVersion(srcVer)) return YES;
    return OrbitVMCompareVersions(srcVer, plistVer) != NSOrderedSame;
}
static inline BOOL OrbitVMIsSuppressed(NSDictionary *entry, NSString *srcVer,
                                      NSString *installedVer, NSString *installedBuild) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    NSString *recSrc = OrbitVMSafeString(entry[@"src"]);
    NSString *recPlist = OrbitVMSafeString(entry[@"plist"]);
    NSString *recBuild = OrbitVMSafeString(entry[@"build"]);
    if (!recSrc.length || !recPlist.length) return NO;
    if (!OrbitVMSafeString(srcVer).length || !OrbitVMSafeString(installedVer).length)
        return NO;
    if (OrbitVMIsHashLikeVersion(recSrc) || OrbitVMIsHashLikeVersion(srcVer)) {
        NSString *a = [[OrbitVMSafeString(srcVer) stringByTrimmingCharactersInSet:
                        NSCharacterSet.whitespaceCharacterSet] lowercaseString];
        NSString *b = [[recSrc stringByTrimmingCharactersInSet:
                        NSCharacterSet.whitespaceCharacterSet] lowercaseString];
        if (![a isEqualToString:b]) return NO;
    } else if (OrbitVMCompareVersions(srcVer, recSrc) == NSOrderedDescending) return NO;
    if (OrbitVMCompareVersions(installedVer, recPlist) != NSOrderedSame) return NO;
    NSString *ib = OrbitVMSafeString(installedBuild);
    if (recBuild.length && ib.length && ![recBuild isEqualToString:ib]) return NO;
    return YES;
}

static inline NSDictionary *OrbitSelectRelease(NSArray *releases, BOOL requireAsset,
                                              NSString *__autoreleasing *kindOut, NSString *__autoreleasing *dlOut) {
    NSDictionary *bestStable = nil, *bestPre = nil;
    NSString *stableKind = nil, *preKind = nil, *stableDL = nil, *preDL = nil;
    for (id r0 in releases ?: @[]) {
        if (![r0 isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *r = r0;
        if ([r[@"draft"] isKindOfClass:NSNumber.class] && [r[@"draft"] boolValue]) continue;
        NSString *tag = [r[@"tag_name"] isKindOfClass:NSString.class] ? r[@"tag_name"] : nil;
        if (!tag.length) continue;
        NSString *kind = nil, *dl = nil;
        for (id a0 in [r[@"assets"] isKindOfClass:NSArray.class] ? r[@"assets"] : @[]) {
            if (![a0 isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *a = a0;
            NSString *name = [a[@"name"] isKindOfClass:NSString.class] ? a[@"name"] : @"";
            NSString *low = name.lowercaseString;
            if ([low hasSuffix:@".ipa"] || [low hasSuffix:@".tipa"]) {
                kind = @"ipa";
                dl = [a[@"browser_download_url"] isKindOfClass:NSString.class]
                    ? a[@"browser_download_url"] : nil;
                break;
            }
            if (!kind && ([low hasSuffix:@".zip"] || [low hasSuffix:@".deb"] ||
                          [low hasSuffix:@".dmg"]))
                kind = @"zip";
        }
        if (requireAsset && !kind) continue;
        BOOL pre = [r[@"prerelease"] isKindOfClass:NSNumber.class] && [r[@"prerelease"] boolValue];
        NSDictionary *__strong *slot = pre ? &bestPre : &bestStable;
        NSString *__strong *kindSlot = pre ? &preKind : &stableKind;
        NSString *__strong *dlSlot = pre ? &preDL : &stableDL;
        if (!*slot || OrbitVMCompareVersions(tag, (*slot)[@"tag_name"]) == NSOrderedDescending) {
            *slot = r; *kindSlot = kind; *dlSlot = dl;
        }
    }
    NSDictionary *best = bestStable ?: bestPre;
    if (kindOut) *kindOut = bestStable ? stableKind : preKind;
    if (dlOut) *dlOut = bestStable ? stableDL : preDL;
    return best;
}
static inline BOOL OrbitCandidateAutoBindAllowed(NSString *assetKind, NSString *downloadURL) {
    return [assetKind isEqualToString:@"ipa"] && downloadURL.length > 0;
}

static inline void OrbitMergeUpdate(NSMutableDictionary *found, NSDictionary *entry) {
    NSString *bid = OrbitSearchSafeString(entry[@"bundleId"]);
    NSString *version = OrbitSearchSafeString(entry[@"latestVersion"]);
    if (!bid.length || !version.length) return;
    @synchronized (found) {
        NSDictionary *old = found[bid];
        NSComparisonResult order = OrbitVMCompareVersions(version, old[@"latestVersion"]);
        if (old && order == NSOrderedAscending) return;
        if (old && order == NSOrderedSame) {
            NSInteger priority = [entry[@"kind"] integerValue] - [old[@"kind"] integerValue];
            if (priority < 0 || (priority == 0 &&
                [entry[@"sourceURL"] compare:old[@"sourceURL"] ?: @""] != NSOrderedAscending)) return;
        }
        found[bid] = entry;
    }
}
