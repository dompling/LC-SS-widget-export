#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitUpdateInstall.h"
#import "LCOrbitGuestService.h"
#import "LCOrbitHost.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitGitHub.h"
#import "LCOrbitUpdateNotify.h"
#import "LCOrbitLog.h"
#import "LCOrbitStorage.h"
#import <UIKit/UIKit.h>

NSString *const LCOrbitUpdatesDidChangeNotification = @"LCOrbitUpdatesDidChangeNotification";

static NSString *const kKeyUpdates = @"updates";
static NSString *const kKeyInstalled = @"installedCache";
static NSString *const kKeyInstalledAt = @"installedCacheAt";
static NSString *const kKeyLastCheck = @"lastCheck";
static NSString *const kKeyVersionMap = @"versionMap";
static NSString *const kAltStoreSourceURLsKey = @"LCAltStoreSourceURLs";
/// 内置大源聚合开关（设置 → 仓库源），默认 YES，与 LCUC 的 kBuiltinSources 对齐。
static NSString *const kBuiltinSourcesEnabledKey = @"LCFloatingMenu.builtinSourcesEnabled";
/// 用户停用的源地址（源管理里停用，停用项不参与检测）。
static NSString *const kDisabledSourcesKey = @"LCFloatingMenu.disabledSources";

static NSMutableDictionary<NSString *, NSDictionary *> *gUpdates;
static NSArray<NSDictionary *> *gInstalled;
static NSDate *gInstalledAt;
static NSRecursiveLock *gLock;
static NSLock *gCheckLock;
static BOOL gChecking;
/// 本轮是后台轻量检测：只查源与已绑定 GitHub 仓库，失败整轮丢弃。
static BOOL gLightCheck;

static NSDictionary *Dict(id v) { return [v isKindOfClass:NSDictionary.class] ? v : @{}; }
static NSArray *Arr(id v) { return [v isKindOfClass:NSArray.class] ? v : @[]; }
static NSString *Str(id v) { return [v isKindOfClass:NSString.class] ? v : nil; }

static NSString *UpdateDocs(void) {
    const char *home = getenv("LC_HOME_PATH");
    if (home && home[0]) return [[NSString stringWithUTF8String:home] stringByAppendingPathComponent:@"Documents"];
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
}

static void PostChange(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:LCOrbitUpdatesDidChangeNotification object:nil];
    });
}

static NSDictionary *LoadUpdates(void) {
    id raw = UpdateRead(kKeyUpdates);
    return [raw isKindOfClass:NSDictionary.class] ? raw : @{};
}

static void SaveUpdates(NSDictionary *updates) {
    UpdateWrite(kKeyUpdates, updates);
}

@implementation LCOrbitUpdateEngine

+ (NSDictionary<NSString *, NSString *> *)legacyKeyMap {
    return @{
        @"updates": @"LCUC.cachedUpdates",
        @"githubBindings": @"LCUC.githubBindings",
        @"githubCandidates": @"LCUC.githubCandidates",
        @"ignoredVersions": @"LCUC.ignored",
        @"channelPrefs": @"LCUC.channelPrefs",
        @"sourceCoveredBids": @"LCUC.sourceCoveredBids",
        @"versionMapPending": @"LCUC.versionMapPending",
        @"versionMap": @"LCUC.versionMap"
    };
}

+ (NSArray<NSDictionary *> *)installedApps {
    static NSLock *scanLock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ scanLock = [NSLock new]; });
    [scanLock lock];
    NSDate *now = NSDate.date;
    if (gInstalled && gInstalledAt && [now timeIntervalSinceDate:gInstalledAt] < 8.0) {
        NSArray *cached = gInstalled;
        [scanLock unlock];
        return cached;
    }
    NSMutableArray<NSDictionary *> *apps = [NSMutableArray array];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSString *docs = UpdateDocs();
    if (docs) [dirs addObject:[docs stringByAppendingPathComponent:@"Applications"]];
    NSString *group = [LCOrbitHost appGroupPath];
    if (group.length) [dirs addObject:[group stringByAppendingPathComponent:@"LiveContainer/Applications"]];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *dir in dirs) {
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:NULL];
        for (NSString *name in names ?: @[]) {
            if (![name hasSuffix:@".app"]) continue;
            NSString *path = [dir stringByAppendingPathComponent:name];
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Info.plist"]];
            NSDictionary *lc = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"LCAppInfo.plist"]];
            if (!info) continue;
            NSString *bid = Str(lc[@"LCOrignalBundleIdentifier"]) ?: Str(info[@"LCOrignalBundleIdentifier"]) ?: Str(info[@"CFBundleIdentifier"]);
            NSString *cfBid = Str(info[@"CFBundleIdentifier"]);
            NSString *ver = Str(info[@"CFBundleShortVersionString"]) ?: Str(info[@"CFBundleVersion"]);
            NSString *build = Str(info[@"CFBundleVersion"]) ?: @"";
            NSString *disp = Str(info[@"CFBundleDisplayName"]) ?: Str(info[@"CFBundleName"]) ?: name.stringByDeletingPathExtension;
            if (!bid.length || !ver.length || [seen containsObject:bid]) continue;
            [seen addObject:bid];
            NSDate *mtime = [fm attributesOfItemAtPath:path error:NULL][NSFileModificationDate];
            [apps addObject:@{@"bundleId": bid, @"cfBundleId": cfBid ?: bid, @"version": ver, @"build": build,
                              @"name": disp, @"folder": path,
                              @"isHidden": @([lc[@"isHidden"] boolValue]),
                              @"isLocked": @([lc[@"isLocked"] boolValue]),
                              @"mtime": @(mtime ? mtime.timeIntervalSince1970 : 0)}];
        }
    }
    gInstalled = [apps copy];
    gInstalledAt = now;
    [scanLock unlock];
    return gInstalled;
}

+ (NSDictionary<NSString *, NSDictionary *> *)updates {
    if (!gUpdates) gUpdates = [(NSDictionary *)LoadUpdates() mutableCopy] ?: [@{} mutableCopy];
    return gUpdates;
}

+ (void)revalidate {
    NSDictionary *current = self.updates;
    NSArray *apps = self.installedApps;
    NSMutableDictionary<NSString *, NSString *> *versions = [NSMutableDictionary dictionary];
    for (NSDictionary *app in apps) {
        NSString *bid = app[@"bundleId"];
        if (bid.length) versions[bid] = app[@"version"];
        NSString *cf = app[@"cfBundleId"];
        if (cf.length && !versions[cf]) versions[cf] = app[@"version"];
    }
    NSMutableDictionary *next = [NSMutableDictionary dictionary];
    for (NSString *bid in current) {
        NSDictionary *up = Dict(current[bid]);
        NSString *local = versions[bid];
        NSString *latest = Str(up[@"latestVersion"]);
        if (!latest.length) continue;
        if (local.length && OrbitVMCompareVersions(latest, local) != NSOrderedDescending) continue;
        next[bid] = up;
    }
    if (![next isEqualToDictionary:current]) {
        @synchronized (self) { gUpdates = [next mutableCopy]; SaveUpdates(next); }
        PostChange();
    }
}

+ (NSString *)bundleIDForApp:(NSDictionary *)app {
    NSString *bid = Str(app[@"bundleId"]);
    return bid.length ? bid : Str(app[@"cfBundleId"]);
}

+ (BOOL)matchesBundle:(NSString *)bid candidate:(NSString *)other {
    if (!bid.length || !other.length) return NO;
    return [bid isEqualToString:other];
}

+ (NSDictionary *)ipaInfoAtPath:(NSString *)path {
    // iOS has no system(); read the bundle Info.plist straight out of the zip
    // with the same pure-C zip reader the backup module already uses.
    if (!path.length) return @{};
    LCOrbitBackupZipReader *reader = [LCOrbitBackupZipReader readerWithPath:path];
    if (!reader) return @{};
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        if (![entry.name hasSuffix:@"/Info.plist"]) continue;
        if (![entry.name hasPrefix:@"Payload/"]) continue;
        NSData *data = [reader dataForEntry:entry maxSize:2 * 1024 * 1024];
        if (!data.length) continue;
        id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
        if ([plist isKindOfClass:NSDictionary.class]) return plist;
    }
    return @{};
}

+ (void)recordInstalledUpdate:(NSDictionary *)update info:(NSDictionary *)info {
    NSString *bid = Str(update[@"bundleId"]);
    if (!bid.length) return;
    NSMutableDictionary *map = [Dict(UpdateRead(kKeyVersionMap)) mutableCopy];
    NSDictionary *old = Dict(map[bid]);
    NSMutableDictionary *entry = [old mutableCopy] ?: [@{} mutableCopy];
    entry[@"src"] = Str(update[@"latestVersion"]) ?: @"";
    entry[@"plist"] = Str(info[@"CFBundleShortVersionString"]) ?: Str(info[@"CFBundleVersion"]) ?: @"";
    entry[@"build"] = Str(info[@"CFBundleVersion"]) ?: @"";
    entry[@"at"] = @(NSDate.date.timeIntervalSince1970);
    map[bid] = entry;
    UpdateWrite(kKeyVersionMap, map);
}

+ (NSInteger)autoCheckIntervalHours {
    id v = [[LCOrbitStorage preferences] objectForKey:@"LCFloatingMenu.updateCheckIntervalHours"];
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 6;
}

+ (NSTimeInterval)lastAutoCheckBase {
    NSTimeInterval last = [UpdateRead(kKeyLastCheck) doubleValue];
    NSTimeInterval autoAt = [UpdateRead(@"lastAutoCheck") doubleValue];
    NSTimeInterval attempt = [UpdateRead(@"lastAttempt") doubleValue];
    return MAX(MAX(last, autoAt), attempt);
}

+ (void)checkIfDueWithTrigger:(NSString *)trigger
                     progress:(void (^)(NSInteger, NSInteger, NSString *))progress
                   completion:(void (^)(NSDictionary *))completion {
    NSInteger hours = [self autoCheckIntervalHours];
    if (hours <= 0) { // 手动：自动入口一律不跑
        if (completion) completion(@{@"skipped": @"manual"});
        return;
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval last = [self lastAutoCheckBase];
    if (last > 0 && last <= now && (now - last) < (NSTimeInterval)hours * 3600) {
        if (completion) completion(@{@"skipped": @"interval"});
        return;
    }
    @synchronized (self) {
        if (gChecking) { if (completion) completion(@{@"skipped": @"busy"}); return; }
        gChecking = YES;
    }
    UpdateWrite(@"lastAutoCheck", @(now));
    UpdateWrite(@"lastAttempt", @(now));
    [self checkForced:NO gitHubToken:@"" progress:progress completion:^(NSDictionary *summary) {
        @synchronized (self) { gChecking = NO; }
        if (completion) completion(summary);
    }];
}

+ (BOOL)checkLightWithCompletion:(void (^)(NSDictionary *))completion {
    if (!LCOrbitModulesEnabled()) return NO;
    @synchronized (self) {
        if (gChecking) return NO;
        gChecking = YES;
    }
    gLightCheck = YES;
    [self checkForced:NO gitHubToken:@"" progress:nil completion:^(NSDictionary *summary) {
        gLightCheck = NO;
        @synchronized (self) { gChecking = NO; }
        if (completion) completion(summary);
    }];
    return YES;
}

+ (void)checkForced:(BOOL)force
        gitHubToken:(NSString *)token
           progress:(void (^)(NSInteger, NSInteger, NSString *))progress
         completion:(void (^)(NSDictionary *))completion {
    NSArray<NSDictionary *> *apps = self.installedApps;
    NSMutableDictionary<NSString *, NSDictionary *> *byBid = [NSMutableDictionary dictionary];
    for (NSDictionary *app in apps) {
        NSString *bid = Str(app[@"bundleId"]);
        NSString *cf = Str(app[@"cfBundleId"]);
        if (bid.length) byBid[bid] = app;
        if (cf.length && !byBid[cf]) byBid[cf] = app;
    }
    (void)token; // GitHub credentials come from LCOrbitGitHub, never the caller.
    NSDictionary *ignored = Dict(UpdateRead(@"ignoredVersions"));
    NSArray<NSURL *> *sources = [self sourceURLs];
    NSInteger total = (NSInteger)(sources.count + apps.count);
    if (total <= 0) total = 1;
    __block NSInteger done = 0;
    NSMutableDictionary<NSString *, NSDictionary *> *found = [NSMutableDictionary dictionary];
    __block BOOL sourceFailed = NO;
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    // Source mode: read AltSource JSON and compare by exact bundleIdentifier.
    for (NSURL *source in sources) {
        dispatch_group_enter(group);
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:source];
        request.timeoutInterval = 20;
        NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request
            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class]
                ? ((NSHTTPURLResponse *)response).statusCode : 0;
            if (data.length && data.length <= 12 * 1024 * 1024 && !error && code < 400) {
                NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([json isKindOfClass:NSDictionary.class]) {
                    NSString *srcName = Str(json[@"name"]) ?: source.host ?: source.absoluteString;
                    for (NSDictionary *entry in Arr(json[@"apps"])) {
                        if (![entry isKindOfClass:NSDictionary.class]) continue;
                        NSString *bid = Str(entry[@"bundleIdentifier"]);
                        NSDictionary *local = bid ? byBid[bid] : nil;
                        if (!local) continue;
                        NSDictionary *latest = [self latestVersionEntry:Arr(entry[@"versions"]) app:entry];
                        NSString *newVersion = Str(latest[@"version"]) ?: Str(entry[@"version"]);
                        NSString *localVersion = Str(local[@"version"]) ?: @"";
                        if (!newVersion.length) continue;
                        if (OrbitVMCompareVersions(newVersion, localVersion) != NSOrderedDescending) continue;
                        if ([LCOrbitUpdateBinding isIgnored:bid version:newVersion]) continue;
                        NSString *download = Str(latest[@"downloadURL"]) ?: Str(entry[@"downloadURL"]) ?: @"";
                        NSString *notes = Str(latest[@"localizedDescription"]) ?: Str(entry[@"localizedDescription"]) ?: @"";
                        [found setObject:@{@"bundleId": bid, @"appName": Str(local[@"name"]) ?: bid,
                                           @"localVersion": localVersion, @"latestVersion": newVersion,
                                           @"sourceName": srcName, @"sourceURL": source.absoluteString,
                                           @"downloadURL": download, @"notes": notes,
                                           @"kind": @0} forKey:bid];
                    }
                }
            } else {
                @synchronized (found) { sourceFailed = YES; }
            }
            @synchronized (found) { done++; if (progress) progress(done, total, @"源检测"); }
            dispatch_group_leave(group);
        }];
        [task resume];
    }

    // GitHub mode: bound repositories first, then candidate search for the
    // rest. All GitHub traffic goes through LCOrbitGitHub (host Keychain
    // credentials, shared rate-limit handling) — never a second credential path.
    NSInteger scope = [[LCOrbitStorage preferences] integerForKey:@"LCFloatingMenu.updateCheckScope"];
    BOOL scopeAllowsGitHub = (scope == 1 || scope == 2);
    NSDictionary *bindings = Dict(UpdateRead(@"githubBindings"));
    NSDictionary *channelPrefs = Dict(UpdateRead(@"channelPrefs"));
    for (NSDictionary *app in apps) {
        NSString *bid = Str(app[@"bundleId"]);
        NSString *repo = bid ? Str(bindings[bid]) : nil;
        if (!scopeAllowsGitHub || (bid.length && !OrbitChannelAllowsGitHub(channelPrefs, bid))) {
            @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            continue;
        }
        if (!repo.length) {
            if (gLightCheck) {
                // 轻量检测不做全网搜索。
                @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
                continue;
            }
            // Unbound: search only when this app's candidate research is due.
            NSDictionary *candidate = Dict(Dict(UpdateRead(@"githubCandidates"))[bid]);
            if (bid.length && OrbitShouldResearchCandidate(candidate, NSDate.date.timeIntervalSince1970, force)) {
                dispatch_group_enter(group);
                dispatch_async(queue, ^{
                    BOOL stopped = NO;
                    NSArray *verified = [LCOrbitUpdateBinding searchCandidatesForApp:app token:@"" progress:nil stopped:&stopped];
                    if (verified.count) {
                        NSString *tag = Str(verified.firstObject[@"latestTag"]);
                        NSDictionary *top = verified.firstObject;
                        NSString *localVersion = Str(app[@"version"]) ?: @"";
                        if (tag.length && OrbitVMCompareVersions(tag, localVersion) == NSOrderedDescending &&
                            ![LCOrbitUpdateBinding isIgnored:bid version:tag]) {
                            @synchronized (found) {
                                found[bid] = @{@"bundleId": bid, @"appName": Str(app[@"name"]) ?: bid,
                                               @"localVersion": localVersion, @"latestVersion": tag,
                                               @"sourceName": [@"GitHub " stringByAppendingString:Str(top[@"repo"]) ?: @""],
                                               @"sourceURL": [@"https://github.com/" stringByAppendingString:Str(top[@"repo"]) ?: @""],
                                               @"downloadURL": Str(top[@"downloadURL"]) ?: @"",
                                               @"notes": @"", @"kind": @1};
                            }
                        }
                        // 候选与置信度自动绑定（评分≥100 且领先≥25）
                        [LCOrbitUpdateBinding autoBindIfConfident:verified app:app];
                    }
                    @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 搜索"); }
                    dispatch_group_leave(group);
                });
            } else {
                @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            }
            continue;
        }
        NSString *urlString = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=10", repo];
        NSError *requestError = nil;
        NSMutableURLRequest *request = [LCOrbitGitHub requestForURL:[NSURL URLWithString:urlString]
                                                           timeout:20 error:&requestError];
        if (!request) {
            @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            continue;
        }
        [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
        dispatch_group_enter(group);
        [LCOrbitGitHub performRequest:request
                          completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
            NSInteger code = response.statusCode;
            if (data.length && !error && code == 200) {
                id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([json isKindOfClass:NSArray.class]) {
                    NSString *kind = nil, *download = nil;
                    NSDictionary *release = OrbitSelectRelease(json, NO, &kind, &download);
                    NSString *tag = Str(release[@"tag_name"]);
                    NSString *localVersion = Str(app[@"version"]) ?: @"";
                    if (tag.length && OrbitVMCompareVersions(tag, localVersion) == NSOrderedDescending &&
                        ![LCOrbitUpdateBinding isIgnored:bid version:tag]) {
                        [found setObject:@{@"bundleId": bid, @"appName": Str(app[@"name"]) ?: bid,
                                           @"localVersion": localVersion, @"latestVersion": tag,
                                           @"sourceName": [@"GitHub " stringByAppendingString:repo],
                                           @"sourceURL": Str(release[@"html_url"]) ?: [@"https://github.com/" stringByAppendingString:repo],
                                           @"downloadURL": download ?: @"",
                                           @"notes": Str(release[@"body"]) ?: @"",
                                           @"kind": @1} forKey:bid];
                    }
                }
            }
            @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            dispatch_group_leave(group);
        }];
    }

    // Local mode: IPAs and local AltSource JSON dropped into Documents.
    // Skips the same subtrees LCUC did (Data/Applications/plugin dirs/Tweaks).
    // 轻量检测不扫本地 IPA。
    if (!gLightCheck) [self scanLocalFilesInto:found apps:apps ignored:ignored];

    dispatch_group_notify(group, queue, ^{
        NSDictionary *previousForNotify = self.updates;
        // Drop anything ignored or already superseded before publishing.
        NSMutableDictionary *next = [found mutableCopy];
        NSDictionary *previous = self.updates;
        if (!sourceFailed) {
            for (NSString *bid in previous) {
                if (next[bid]) continue;
                NSDictionary *old = Dict(previous[bid]);
                if ([LCOrbitUpdateBinding isIgnored:bid version:Str(old[@"latestVersion"]) ?: @""]) continue;
                NSInteger kind = [old[@"kind"] integerValue];
                if (kind == 0 && sourceFailed) next[bid] = old;
            }
        } else {
            [next addEntriesFromDictionary:previous];
        }
        if (gLightCheck && sourceFailed) {
            // 轻量检测：任一渠道失败整轮丢弃，不动旧缓存与红点。
            if (completion) completion(@{@"discarded": @"sourceFailed"});
            return;
        }
        @synchronized (self) {
            gUpdates = [next mutableCopy];
            SaveUpdates(next);
        }
        NSString *now = [NSString stringWithFormat:@"%f", NSDate.date.timeIntervalSince1970];
        UpdateWrite(kKeyLastCheck, now);
        PostChange();
        [LCOrbitUpdateNotify notifyNewUpdatesFrom:previousForNotify to:next];
        // 检测诊断写进运行日志（设置 → 诊断日志 → 微珠运行日志可见）。
        [LCOrbitLog appendEvent:@"update-check"
                         details:@{@"apps": @(apps.count),
                                   @"sources": @(sources.count),
                                   @"scope": @(scope),
                                   @"found": @(next.count),
                                   @"sourceFailed": @(sourceFailed),
                                   @"force": @(force)}
                            kind:@"runtime"];
        if (progress) progress(total, total, @"完成");
        if (completion) completion(@{@"total": @(total), @"updated": @(next.count)});
    });
}


+ (void)considerLocal:(NSMutableDictionary *)found ignored:(NSDictionary *)ignored
                  app:(NSDictionary *)local newVersion:(NSString *)newVersion
              srcName:(NSString *)srcName srcURL:(NSString *)srcURL
                  dl:(NSString *)download notes:(NSString *)notes {
    NSString *bid = Str(local[@"bundleId"]);
    if (!bid.length || !newVersion.length) return;
    if (OrbitVMCompareVersions(newVersion, Str(local[@"version"]) ?: @"") != NSOrderedDescending) return;
    if ([LCOrbitUpdateBinding isIgnored:bid version:newVersion]) return;
    NSDictionary *entry = @{@"bundleId": bid, @"appName": Str(local[@"name"]) ?: bid,
                            @"localVersion": Str(local[@"version"]) ?: @"",
                            @"latestVersion": newVersion,
                            @"sourceName": srcName ?: @"本地",
                            @"sourceURL": srcURL ?: @"",
                            @"downloadURL": download ?: @"",
                            @"notes": notes ?: @"", @"kind": @2};
    @synchronized (found) {
        NSDictionary *old = found[bid];
        if (!old) { found[bid] = entry; return; }
        NSComparisonResult cmp = OrbitVMCompareVersions(newVersion, Str(old[@"latestVersion"]) ?: @"");
        if (cmp == NSOrderedDescending ||
            (cmp == NSOrderedSame && [old[@"kind"] integerValue] != 2)) found[bid] = entry;
    }
}

+ (void)scanLocalFilesInto:(NSMutableDictionary *)found apps:(NSArray *)apps ignored:(NSDictionary *)ignored {
    NSMutableDictionary<NSString *, NSDictionary *> *byBid = [NSMutableDictionary dictionary];
    for (NSDictionary *app in apps) {
        NSString *bid = Str(app[@"bundleId"]);
        NSString *cf = Str(app[@"cfBundleId"]);
        if (bid.length) byBid[bid] = app;
        if (cf.length && !byBid[cf]) byBid[cf] = app;
    }
    NSString *docs = UpdateDocs();
    if (!docs.length) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator *en = [fm enumeratorAtPath:docs];
    for (NSString *relative in en) {
        if ([relative isEqual:@"Data"] || [relative isEqual:@"Applications"] ||
            [relative hasPrefix:@"Applications/"] || [relative isEqual:@"Tweaks"] ||
            [relative hasPrefix:@"Tweaks/"] || [relative hasPrefix:@"LCOrbit/"] ||
            [relative hasPrefix:@"LCUpdateChecker/"] || [relative hasPrefix:@"LCUCDownloads/"]) {
            [en skipDescendants];
            continue;
        }
        NSString *ext = relative.pathExtension.lowercaseString;
        if ([ext isEqual:@"app"]) { [en skipDescendants]; continue; }
        if (![ext isEqual:@"ipa"] && ![ext isEqual:@"tipa"] && ![ext isEqual:@"json"]) continue;
        NSString *full = [docs stringByAppendingPathComponent:relative];
        if ([ext isEqual:@"ipa"] || [ext isEqual:@"tipa"]) {
            NSDictionary *info = [self ipaInfoAtPath:full];
            NSString *bid = Str(info[@"CFBundleIdentifier"]);
            NSString *ver = Str(info[@"CFBundleShortVersionString"]) ?: Str(info[@"CFBundleVersion"]);
            NSDictionary *local = bid ? byBid[bid] : nil;
            if (local && ver.length) {
                NSString *fn = relative.lastPathComponent.stringByDeletingPathExtension;
                NSString *notes = [NSString stringWithFormat:@"本地文件 %@ 里有更新版本。", relative.lastPathComponent];
                [self considerLocal:found ignored:ignored app:local newVersion:ver
                            srcName:@"本地 IPA" srcURL:full dl:full notes:notes];
            }
        } else {
            NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
            unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
            if (!size || size > 5 * 1024 * 1024) continue;
            NSData *data = [NSData dataWithContentsOfFile:full];
            if (!data) continue;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if (![json isKindOfClass:NSDictionary.class] || ![json[@"apps"] isKindOfClass:NSArray.class]) continue;
            NSString *srcName = Str(json[@"name"]) ?: relative.lastPathComponent;
            for (NSDictionary *entry in json[@"apps"]) {
                if (![entry isKindOfClass:NSDictionary.class]) continue;
                NSString *bid = Str(entry[@"bundleIdentifier"]);
                NSDictionary *local = bid ? byBid[bid] : nil;
                if (!local) continue;
                NSDictionary *latest = [self latestVersionEntry:Arr(entry[@"versions"]) app:entry];
                NSString *ver = Str(latest[@"version"]) ?: Str(entry[@"version"]);
                NSString *dl = Str(latest[@"downloadURL"]) ?: Str(entry[@"downloadURL"]) ?: full;
                NSString *notes = Str(latest[@"localizedDescription"]) ?: Str(entry[@"localizedDescription"]) ?: @"";
                if (ver.length) {
                    [self considerLocal:found ignored:ignored app:local newVersion:ver
                                srcName:[@"本地源 " stringByAppendingString:srcName] srcURL:full
                                    dl:dl notes:notes];
                }
            }
        }
    }
}

+ (NSArray<NSURL *> *)sourceURLs {
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    NSArray *raw = [LCOrbitHost.hostDefaults arrayForKey:kAltStoreSourceURLsKey];
    for (id item in raw) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *value = [(NSString *)item stringByTrimmingCharactersInSet:
                           NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length && ![urls containsObject:value]) [urls addObject:value];
    }
    if (self.builtinSourcesEnabled) {
        // 内置大源聚合：URL 取自 LCUpdateChecker AllSourceURLsImpl（LCUC 五个内置源），
        // 大源覆盖面广，bundleId 精确匹配零误绑；设置里可关。
        for (NSString *value in self.builtinSourceURLs) {
            if (![urls containsObject:value]) [urls addObject:value];
        }
    }
    for (NSString *value in self.disabledSourceURLs) {
        [urls removeObject:value];
    }
    NSMutableArray<NSURL *> *out = [NSMutableArray array];
    for (NSString *value in urls) {
        NSURL *url = [NSURL URLWithString:value];
        if (url) [out addObject:url];
    }
    return out;
}

/// 内置五大源：与 LCUpdateChecker 的 kBuiltinSources 列表保持一致（SideStore Community /
/// AltGallery / CyPwn / Quantum Source++ / WuXu）。
+ (NSArray<NSString *> *)builtinSourceURLs {
    static NSArray<NSString *> *urls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        urls = @[@"https://community-apps.sidestore.io/sidecommunity.json",
                 @"https://raw.githubusercontent.com/bebound/AltGallery/master/all-apps-proxy.json",
                 @"https://ipa.cypwn.xyz/cypwn.json",
                 @"https://quarksources.github.io/quantumsource++.json",
                 @"https://wuxu1.github.io/wuxu-complete-plus.json"];
    });
    return urls;
}

/// 内置大源聚合开关：未设置时默认 YES（与 LCUC 的 BuiltinSourcesOn 一致）。
+ (BOOL)builtinSourcesEnabled {
    id value = [[LCOrbitStorage preferences] objectForKey:kBuiltinSourcesEnabledKey];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : YES;
}

/// 用户停用的源地址列表：停用项从合成结果里剔除。
+ (NSArray<NSString *> *)disabledSourceURLs {
    NSArray *raw = [[LCOrbitStorage preferences] objectForKey:kDisabledSourcesKey];
    if (![raw isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in raw) {
        if ([item isKindOfClass:NSString.class] && [(NSString *)item length]) [out addObject:item];
    }
    return [out copy];
}

+ (NSDictionary *)latestVersionEntry:(NSArray *)versions app:(NSDictionary *)app {
    NSDictionary *best = nil;
    NSString *bestVersion = nil;
    for (id raw in versions) {
        if (![raw isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *entry = raw;
        NSString *version = Str(entry[@"version"]);
        if (!version.length) continue;
        NSComparisonResult cmp = bestVersion
            ? OrbitVMCompareVersions(version, bestVersion) : NSOrderedDescending;
        if (cmp == NSOrderedDescending ||
            (cmp == NSOrderedSame && !Str(best[@"downloadURL"]).length && Str(entry[@"downloadURL"]).length)) {
            best = entry;
            bestVersion = version;
        }
    }
    if (best) return best;
    return Str(app[@"version"]).length ? app : @{};
}

@end
