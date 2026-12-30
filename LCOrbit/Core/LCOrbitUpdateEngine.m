#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitHost.h"
#import "LCOrbitBackupZip.h"
#import "LCOrbitGitHub.h"
#import "LCOrbitUpdateNotify.h"
#import "LCOrbitLog.h"
#import "LCOrbitStorage.h"

NSString *const LCOrbitUpdatesDidChangeNotification = @"LCOrbitUpdatesDidChangeNotification";

static NSString *const kKeyUpdates = @"updates";
static NSString *const kKeyLastCheck = @"lastCheck";
static NSString *const kKeyVersionMap = @"versionMap";
static NSString *const kAltStoreSourceURLsKey = @"LCAltStoreSourceURLs";
/// 内置大源聚合开关（设置 → 仓库源），默认 YES，与 LCUC 的 kBuiltinSources 对齐。
static NSString *const kBuiltinSourcesEnabledKey = @"LCFloatingMenu.builtinSourcesEnabled";
/// 用户停用的源地址（源管理里停用，停用项不参与检测）。
static NSString *const kDisabledSourcesKey = @"LCFloatingMenu.disabledSources";

static BOOL gChecking;
static BOOL gStartedFullCheck;
static void (^gBackgroundCompletion)(NSDictionary *);
static NSTimeInterval const OrbitCheckRetry = 15 * 60;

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
    NSMutableArray<NSDictionary *> *apps = [NSMutableArray array];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSString *docs = UpdateDocs();
    if (docs) [dirs addObject:[docs stringByAppendingPathComponent:@"Applications"]];
    NSString *group = [LCOrbitHost appGroupPath];
    if (group.length) [dirs addObject:[group stringByAppendingPathComponent:@"LiveContainer/Applications"]];
    NSFileManager *fm = NSFileManager.defaultManager;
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
            if (!bid.length || !ver.length) continue;
            NSDate *mtime = [fm attributesOfItemAtPath:path error:NULL][NSFileModificationDate];
            [apps addObject:@{@"bundleId": bid, @"cfBundleId": cfBid ?: bid, @"version": ver, @"build": build,
                              @"name": disp, @"folder": path,
                              @"isHidden": @([lc[@"isHidden"] boolValue]),
                              @"isLocked": @([lc[@"isLocked"] boolValue]),
                              @"mtime": @(mtime ? mtime.timeIntervalSince1970 : 0)}];
        }
    }
    return apps.copy;
}

+ (NSDictionary<NSString *, NSDictionary *> *)updates {
    @synchronized (self) { return LoadUpdates().copy; }
}

+ (NSInteger)checkScope {
    id value = [LCOrbitStorage.preferences objectForKey:@"LCFloatingMenu.updateCheckScope"];
    NSInteger scope = [value isKindOfClass:NSNumber.class] ? [value integerValue] : 2;
    return scope >= 0 && scope <= 2 ? scope : 2;
}

+ (NSDictionary *)eligibleApps {
    NSMutableDictionary *apps = [NSMutableDictionary dictionary];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *app in self.installedApps) {
        NSString *bundle = app[@"bundleId"];
        if ([seen containsObject:bundle] || [app[@"isHidden"] boolValue] || [app[@"isLocked"] boolValue])
            [apps removeObjectForKey:bundle];
        else apps[bundle] = app;
        [seen addObject:bundle];
    }
    return apps;
}

+ (NSDictionary *)validated:(NSDictionary *)updates {
    NSDictionary *apps = self.eligibleApps;
    NSDictionary *channels = Dict(UpdateRead(@"channelPrefs"));
    NSDictionary *bindings = LCOrbitUpdateBinding.bindings;
    NSArray *sources = [self.sourceURLs valueForKey:@"absoluteString"];
    NSDictionary *versionMap = Dict(UpdateRead(kKeyVersionMap));
    NSInteger scope = self.checkScope;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *bundle in updates) {
        NSDictionary *entry = Dict(updates[bundle]);
        NSString *local = apps[bundle][@"version"];
        NSString *latest = Str(entry[@"latestVersion"]);
        if (!local || !latest.length || ![bundle isEqual:entry[@"bundleId"]] ||
            OrbitVMCompareVersions(latest, local) != NSOrderedDescending ||
            [LCOrbitUpdateBinding isIgnored:bundle version:latest]) continue;
        // 源版本与已安装 IPA 的 plist 版本不一致（如 iCTRL）时，装完仍会看到
        // latest > local，角标永不清。按版本映射把同一源版本+已装 plist/build
        // 判成已处理；源再升版或 plist/build 变了照常提示。
        if (OrbitVMIsSuppressed(versionMap[bundle], latest, local, apps[bundle][@"build"])) continue;
        NSInteger kind = [entry[@"kind"] integerValue];
        if (kind == 1 && (scope == 0 || !OrbitChannelAllowsGitHub(channels, bundle) ||
            ![entry[@"repo"] isEqual:bindings[bundle]])) continue;
        if (kind == 0 && (scope == 1 || !OrbitChannelAllowsSource(channels, bundle) ||
            ![sources containsObject:entry[@"sourceURL"]])) continue;
        NSMutableDictionary *fresh = entry.mutableCopy;
        fresh[@"localVersion"] = local;
        result[bundle] = fresh;
    }
    return result.copy;
}

+ (void)revalidate {
    if (!LCOrbitModulesEnabled()) return;
    @synchronized (self) {
        NSDictionary *previous = self.updates;
        NSDictionary *next = [self validated:previous];
        if ([previous isEqual:next]) return;
        SaveUpdates(next);
    }
    PostChange();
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
    NSDictionary *main = nil;
    for (LCOrbitBackupZipEntry *entry in reader.entries) {
        NSArray<NSString *> *parts = [entry.name componentsSeparatedByString:@"/"];
        if (parts.count != 3 || ![parts.firstObject isEqual:@"Payload"] ||
            ![parts[1] hasSuffix:@".app"] || ![parts.lastObject isEqual:@"Info.plist"]) continue;
        if (main) return @{};
        NSData *data = [reader dataForEntry:entry maxSize:2 * 1024 * 1024];
        if (!data.length) return @{};
        id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
        if (![plist isKindOfClass:NSDictionary.class]) return @{};
        main = plist;
    }
    return main ?: @{};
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

+ (void)checkIfDueWithTrigger:(NSString *)trigger
                     progress:(void (^)(NSInteger, NSInteger, NSString *))progress
                   completion:(void (^)(NSDictionary *))completion {
    [self startCheck:NO light:NO bundleID:nil trigger:trigger progress:progress completion:completion];
}

+ (BOOL)checkLightWithCompletion:(void (^)(NSDictionary *))completion {
    return [self startCheck:NO light:YES bundleID:nil trigger:@"background" progress:nil completion:completion];
}

+ (void)checkForced:(BOOL)force gitHubToken:(NSString *)token
           progress:(void (^)(NSInteger, NSInteger, NSString *))progress
         completion:(void (^)(NSDictionary *))completion {
    [self startCheck:force light:NO bundleID:nil trigger:@"manual" progress:progress completion:completion];
}

+ (void)checkBundleID:(NSString *)bundleID completion:(void (^)(NSDictionary *))completion {
    if (!bundleID.length) {
        if (completion) completion(@{@"skipped":@"ineligible"});
        return;
    }
    [self startCheck:YES light:NO bundleID:bundleID trigger:@"single" progress:nil completion:completion];
}

+ (BOOL)startCheck:(BOOL)force light:(BOOL)light bundleID:(NSString *)bundleID trigger:(NSString *)trigger
          progress:(void (^)(NSInteger, NSInteger, NSString *))progress
        completion:(void (^)(NSDictionary *))completion {
    NSString *skip = nil;
    @synchronized (self) {
        NSInteger hours = self.autoCheckIntervalHours;
        id enabled = [LCOrbitStorage.preferences objectForKey:@"LCFloatingMenu.autoCheckUpdate"];
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        BOOL launch = !force && !light && !gStartedFullCheck;
        NSTimeInterval last = [UpdateRead(kKeyLastCheck) doubleValue];
        NSTimeInterval failed = [UpdateRead(@"lastFullFailure") doubleValue];
        NSTimeInterval delay = hours * 3600.0;
        if (failed > last) { last = failed; delay = MIN(delay, OrbitCheckRetry); }
        if (!LCOrbitModulesEnabled()) skip = @"disabled";
        else if (!force && (hours <= 0 || (enabled && ![enabled boolValue]))) skip = @"manual";
        else if (gChecking) {
            if (light && completion && !gBackgroundCompletion) {
                gBackgroundCompletion = [completion copy];
                [LCOrbitLog appendEvent:@"update-trigger" details:@"background-joined-running-check" kind:@"runtime"];
                return YES;
            }
            skip = @"busy";
        }
        else if (!force && !launch && last > 0 && now >= last && now - last < delay) skip = @"interval";
        else if (light) {
            NSTimeInterval recent = [UpdateRead(@"lastLightSuccess") doubleValue];
            NSTimeInterval retry = [UpdateRead(@"lastLightAttempt") doubleValue];
            if ((recent > 0 && now >= recent && now - recent < hours * 3600.0) ||
                (retry > 0 && now >= retry && now - retry < OrbitCheckRetry)) skip = @"interval";
        }
        if (!skip) {
            gChecking = YES;
            if (light) UpdateWrite(@"lastLightAttempt", @(now));
            else if (!bundleID) gStartedFullCheck = YES;
        }
        if (launch) trigger = @"cold-start";
    }
    if (![skip isEqual:@"interval"] || light)
        [LCOrbitLog appendEvent:@"update-trigger" details:@{@"trigger":trigger ?: @"auto", @"state":skip ?: @"started"} kind:@"runtime"];
    if (skip) {
        if (completion && !light) completion(@{@"skipped":skip});
        return NO;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [self performCheck:force light:light bundleID:bundleID progress:progress completion:^(NSDictionary *summary) {
            void (^joined)(NSDictionary *);
            @synchronized (self) {
                gChecking = NO;
                joined = gBackgroundCompletion;
                gBackgroundCompletion = nil;
            }
            if (joined) joined(summary);
            if (completion) completion(summary);
        }];
    });
    return YES;
}

+ (void)performCheck:(BOOL)force light:(BOOL)light bundleID:(NSString *)bundleID
            progress:(void (^)(NSInteger, NSInteger, NSString *))progress
          completion:(void (^)(NSDictionary *))completion {
    NSDictionary *byBid = self.eligibleApps;
    if (bundleID) {
        if (!byBid[bundleID]) {
            completion(@{@"skipped":@"ineligible"});
            return;
        }
        byBid = @{bundleID:byBid[bundleID]};
    }
    __block BOOL matched = NO;
    NSArray *apps = byBid.allValues;
    NSInteger scope = self.checkScope;
    NSDictionary *channelPrefs = Dict(UpdateRead(@"channelPrefs"));
    NSArray<NSURL *> *sources = scope == 1 || (bundleID && !OrbitChannelAllowsSource(channelPrefs, bundleID))
        ? @[] : [self sourceURLs];
    NSMutableSet *failedSources = [NSMutableSet set];
    NSMutableSet *failedGitHub = [NSMutableSet set];
    NSInteger total = (NSInteger)(sources.count + apps.count);
    if (total <= 0) total = 1;
    __block NSInteger done = 0;
    NSMutableDictionary<NSString *, NSDictionary *> *found = [NSMutableDictionary dictionary];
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
                if ([json isKindOfClass:NSDictionary.class] && [json[@"apps"] isKindOfClass:NSArray.class]) {
                    NSString *srcName = Str(json[@"name"]) ?: source.host ?: source.absoluteString;
                    for (NSDictionary *entry in Arr(json[@"apps"])) {
                        if (![entry isKindOfClass:NSDictionary.class]) continue;
                        NSString *bid = Str(entry[@"bundleIdentifier"]);
                        NSDictionary *local = bid ? byBid[bid] : nil;
                        if (!local || !OrbitChannelAllowsSource(channelPrefs, bid)) continue;
                        NSDictionary *latest = [self latestVersionEntry:Arr(entry[@"versions"]) app:entry];
                        NSString *newVersion = Str(latest[@"version"]) ?: Str(entry[@"version"]);
                        NSString *localVersion = Str(local[@"version"]) ?: @"";
                        if (!newVersion.length) continue;
                        if (bundleID) @synchronized (found) { matched = YES; }
                        if (OrbitVMCompareVersions(newVersion, localVersion) != NSOrderedDescending) continue;
                        if ([LCOrbitUpdateBinding isIgnored:bid version:newVersion]) continue;
                        NSString *download = Str(latest[@"downloadURL"]) ?: Str(entry[@"downloadURL"]) ?: @"";
                        NSString *notes = Str(latest[@"localizedDescription"]) ?: Str(entry[@"localizedDescription"]) ?: @"";
                        OrbitMergeUpdate(found, @{@"bundleId": bid, @"appName": Str(local[@"name"]) ?: bid,
                                           @"localVersion": localVersion, @"latestVersion": newVersion,
                                           @"sourceName": srcName, @"sourceURL": source.absoluteString,
                                           @"downloadURL": download, @"notes": notes,
                                           @"kind": @0});
                    }
                } else @synchronized (found) { [failedSources addObject:source.absoluteString]; }
            } else {
                @synchronized (found) { [failedSources addObject:source.absoluteString]; }
            }
            @synchronized (found) { done++; if (progress) progress(done, total, @"源检测"); }
            dispatch_group_leave(group);
        }];
        [task resume];
    }

    // GitHub mode: bound repositories first, then candidate search for the
    // rest. All GitHub traffic goes through LCOrbitGitHub (host Keychain
    // credentials, shared rate-limit handling) — never a second credential path.
    BOOL scopeAllowsGitHub = (scope == 1 || scope == 2);
    NSDictionary *bindings = Dict(UpdateRead(@"githubBindings"));
    for (NSDictionary *app in apps) {
        NSString *bid = Str(app[@"bundleId"]);
        NSString *repo = bid ? Str(bindings[bid]) : nil;
        if (!scopeAllowsGitHub || (bid.length && !OrbitChannelAllowsGitHub(channelPrefs, bid))) {
            @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            continue;
        }
        if (!repo.length) {
            if (light) {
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
                    NSString *confirmed = [LCOrbitUpdateBinding resolveItems:verified app:app complete:verified != nil && !stopped];
                    if (!verified || stopped) @synchronized (found) { [failedGitHub addObject:bid]; }
                    if (confirmed.length) {
                        NSString *tag = Str(verified.firstObject[@"latestTag"]);
                        if (bundleID && tag.length) @synchronized (found) { matched = YES; }
                        NSDictionary *top = verified.firstObject;
                        NSString *localVersion = Str(app[@"version"]) ?: @"";
                        if (tag.length && OrbitVMCompareVersions(tag, localVersion) == NSOrderedDescending &&
                            ![LCOrbitUpdateBinding isIgnored:bid version:tag]) {
                            OrbitMergeUpdate(found, @{@"bundleId": bid, @"appName": Str(app[@"name"]) ?: bid,
                                               @"localVersion": localVersion, @"latestVersion": tag,
                                               @"sourceName": [@"GitHub " stringByAppendingString:Str(top[@"repo"]) ?: @""],
                                               @"sourceURL": [@"https://github.com/" stringByAppendingString:Str(top[@"repo"]) ?: @""],
                                               @"downloadURL": Str(top[@"downloadURL"]) ?: @"",
                                               @"notes": @"", @"repo":confirmed, @"kind": @1});
                        }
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
            @synchronized (found) { [failedGitHub addObject:bid]; done++; if (progress) progress(done, total, @"GitHub 检测"); }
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
                    if (bundleID && tag.length) @synchronized (found) { matched = YES; }
                    NSString *localVersion = Str(app[@"version"]) ?: @"";
                    if (tag.length && OrbitVMCompareVersions(tag, localVersion) == NSOrderedDescending &&
                        ![LCOrbitUpdateBinding isIgnored:bid version:tag]) {
                        OrbitMergeUpdate(found, @{@"bundleId": bid, @"appName": Str(app[@"name"]) ?: bid,
                                           @"localVersion": localVersion, @"latestVersion": tag,
                                           @"sourceName": [@"GitHub " stringByAppendingString:repo],
                                           @"sourceURL": Str(release[@"html_url"]) ?: [@"https://github.com/" stringByAppendingString:repo],
                                           @"downloadURL": download ?: @"",
                                           @"notes": Str(release[@"body"]) ?: @"",
                                           @"repo":repo, @"kind": @1});
                    }
                } else @synchronized (found) { [failedGitHub addObject:bid]; }
            } else @synchronized (found) { [failedGitHub addObject:bid]; }
            @synchronized (found) { done++; if (progress) progress(done, total, @"GitHub 检测"); }
            dispatch_group_leave(group);
        }];
    }

    // Local mode: IPAs and local AltSource JSON dropped into Documents.
    // Skips the same subtrees LCUC did (Data/Applications/plugin dirs/Tweaks).
    // 轻量检测不扫本地 IPA。
    if (!light) [self scanLocalFilesInto:found installed:byBid];

    dispatch_group_notify(group, queue, ^{
        BOOL sourceFailed = failedSources.count || failedGitHub.count;
        if (!LCOrbitModulesEnabled()) {
            completion(@{@"discarded":@"disabled-or-failed"});
            return;
        }
        NSDictionary *previousForNotify;
        NSDictionary *next;
        @synchronized (self) {
            previousForNotify = self.updates;
            for (NSString *bid in previousForNotify) {
                if (bundleID && ![bid isEqual:bundleID]) continue;
                NSDictionary *old = Dict(previousForNotify[bid]);
                NSInteger kind = [old[@"kind"] integerValue];
                if ((kind == 0 && [failedSources containsObject:old[@"sourceURL"]]) ||
                    (kind == 1 && ([failedGitHub containsObject:bid] || (light && !bindings[bid]))) ||
                    (kind == 2 && light)) OrbitMergeUpdate(found, old);
            }
            next = [self validated:found];
            if (bundleID) {
                NSMutableDictionary *merged = previousForNotify.mutableCopy;
                merged[bundleID] = next[bundleID];
                SaveUpdates(merged.copy);
                previousForNotify = previousForNotify[bundleID] ? @{bundleID:previousForNotify[bundleID]} : @{};
            } else {
                SaveUpdates(next);
                NSTimeInterval now = NSDate.date.timeIntervalSince1970;
                if (!light) UpdateWrite(sourceFailed ? @"lastFullFailure" : kKeyLastCheck, @(now));
                else if (!sourceFailed) UpdateWrite(@"lastLightSuccess", @(now));
            }
        }
        PostChange();
        [LCOrbitUpdateNotify notifyNewUpdatesFrom:previousForNotify to:next];
        // 检测诊断写进运行日志（设置 → 诊断日志 → 微珠运行日志可见）。
        [LCOrbitLog appendEvent:@"update-check"
                         details:@{@"apps": @(apps.count),
                                   @"sources": @(sources.count),
                                   @"scope": @(scope),
                                   @"found": @(next.count),
                                   @"sourceFailed": @(sourceFailed),
                                   @"failedSources": @(failedSources.count),
                                   @"failedGitHub": @(failedGitHub.count),
                                   @"background": @(light),
                                   @"force": @(force)}
                            kind:@"runtime"];
        if (progress) progress(total, total, @"完成");
        if (bundleID) {
            completion(@{@"matched":@(matched), @"partial":@(sourceFailed),
                         @"version":next[bundleID][@"latestVersion"] ?: @""});
        } else {
            completion(@{@"total": @(apps.count), @"updated": @(next.count), @"partial":@(sourceFailed)});
        }
    });
}


+ (void)considerLocal:(NSMutableDictionary *)found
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
    OrbitMergeUpdate(found, entry);
}

+ (void)scanLocalFilesInto:(NSMutableDictionary *)found installed:(NSDictionary *)byBid {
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
                NSString *notes = [NSString stringWithFormat:@"本地文件 %@ 里有更新版本。", relative.lastPathComponent];
                [self considerLocal:found app:local newVersion:ver
                            srcName:@"本地 IPA" srcURL:full dl:[NSURL fileURLWithPath:full].absoluteString notes:notes];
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
                    [self considerLocal:found app:local newVersion:ver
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
