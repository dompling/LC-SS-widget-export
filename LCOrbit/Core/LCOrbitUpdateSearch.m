#import "LCOrbitUpdateEngineInternal.h"
#import "LCOrbitUpdateBinding.h"
#import "LCOrbitGitHub.h"

// GitHub 全网搜索与候选评分。所有 GitHub 请求都走 LCOrbitGitHub（宿主 Keychain 凭据、
// 统一限流提示），这里不另建 HTTP 层、不自行拼 Authorization。

static NSString *SStr(id v) { return [v isKindOfClass:NSString.class] ? v : nil; }

static NSString *SearchEscape(NSString *text) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    });
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

// 置信度分级：高分且领先第二名足够多才自动绑定；否则进待确认。
static BOOL SearchAutoBindAllowed(NSDictionary *top, NSArray *verified) {
    NSInteger topScore = [top[@"score"] integerValue];
    NSInteger second = verified.count > 1 ? [verified[1][@"score"] integerValue] : 0;
    return topScore >= 100 && topScore - second >= 25 &&
           OrbitCandidateAutoBindAllowed(SStr(top[@"assetKindCode"]), SStr(top[@"downloadURL"]));
}

@implementation LCOrbitUpdateBinding (Search)

// 单个 app 的候选搜索。返回 verified 数组（已按 score 降序），失败时返回 nil。
+ (NSArray<NSDictionary *> *)searchCandidatesForApp:(NSDictionary *)app
                                          token:(NSString *)token
                                       progress:(void (^)(NSString *stage))progress
                                        stopped:(BOOL *)stoppedOut {
    if (stoppedOut) *stoppedOut = NO;
    NSString *name = SStr(app[@"name"]) ?: @"";
    NSString *bid = SStr(app[@"bundleId"]) ?: @"";
    NSArray *plan = OrbitSearchPlan(name, bid);
    NSMutableDictionary *pool = [NSMutableDictionary dictionary];
    BOOL rateLimited = NO;
    NSTimeInterval lastRequest = 0;
    NSTimeInterval interval = token.length ? 2.1 : 6.1;

    for (NSUInteger i = 0; i < plan.count; i++) {
        if (OrbitSearchShouldStopBefore(plan, i, pool.allValues, name, bid)) break;
        NSString *query = plan[i][@"q"];
        if (lastRequest > 0) {
            NSTimeInterval wait = interval - (NSDate.date.timeIntervalSince1970 - lastRequest);
            if (wait > 0) [NSThread sleepForTimeInterval:wait];
        }
        lastRequest = NSDate.date.timeIntervalSince1970;
        NSString *urlString = [NSString stringWithFormat:
            @"https://api.github.com/search/repositories?q=%@&sort=stars&order=desc&per_page=10",
            SearchEscape(query)];
        NSError *requestError = nil;
        NSMutableURLRequest *request = [LCOrbitGitHub requestForURL:[NSURL URLWithString:urlString]
                                                           timeout:20 error:&requestError];
        if (!request) continue;
        __block NSDictionary *json = nil;
        __block NSInteger code = 0;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [LCOrbitGitHub performRequest:request completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
            code = response.statusCode;
            if (data.length && !error && code == 200) {
                id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([parsed isKindOfClass:NSDictionary.class]) json = parsed;
            }
            dispatch_semaphore_signal(sem);
        }];
        dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        if (code == 403 || code == 429) { rateLimited = YES; break; }
        for (id item in json[@"items"]) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            NSString *full = SStr(item[@"full_name"]);
            if (full.length) pool[full] = item;
        }
        if (progress) progress(@"GitHub 搜索");
    }
    if (rateLimited && stoppedOut) *stoppedOut = YES;
    if (!pool.count) return rateLimited ? nil : @[];

    NSMutableArray *scored = [NSMutableArray array];
    for (NSDictionary *item in pool.allValues) {
        NSInteger score = OrbitCandidateScore(item, name, bid);
        if (score >= 50 && OrbitRepoHasIOSSignal(item, name, bid)) {
            [scored addObject:@{@"item": item, @"score": @(score)}];
        }
    }
    [scored sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"score"] compare:a[@"score"]];
    }];
    NSMutableArray *verified = [NSMutableArray array];
    NSUInteger limit = MIN(scored.count, (NSUInteger)5);
    for (NSUInteger i = 0; i < limit; i++) {
        NSDictionary *item = scored[i][@"item"];
        NSString *full = SStr(item[@"full_name"]) ?: @"";
        NSString *urlString = [NSString stringWithFormat:
            @"https://api.github.com/repos/%@/releases?per_page=10", full];
        NSError *requestError = nil;
        NSMutableURLRequest *request = [LCOrbitGitHub requestForURL:[NSURL URLWithString:urlString]
                                                           timeout:20 error:&requestError];
        if (!request) continue;
        __block NSArray *releases = nil;
        __block NSInteger code = 0;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [LCOrbitGitHub performRequest:request completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
            code = response.statusCode;
            if (data.length && !error && code == 200) {
                id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([parsed isKindOfClass:NSArray.class]) releases = parsed;
            }
            dispatch_semaphore_signal(sem);
        }];
        dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        if (code == 403 || code == 429) { rateLimited = YES; break; }
        if (!releases) continue;
        NSString *kind = nil, *download = nil;
        NSDictionary *release = OrbitSelectRelease(releases, YES, &kind, &download);
        if (!release) continue;
        [verified addObject:@{
            @"repo": full, @"stars": item[@"stargazers_count"] ?: @0,
            @"desc": SStr(item[@"description"]) ?: @"",
            @"latestTag": SStr(release[@"tag_name"]) ?: @"",
            @"publishedAt": SStr(release[@"published_at"]) ?: @"",
            @"score": scored[i][@"score"], @"assetKindCode": kind ?: @"",
            @"downloadURL": download ?: @""
        }];
    }
    if (rateLimited && stoppedOut) *stoppedOut = YES;
    return verified;
}

+ (BOOL)autoBindIfConfident:(NSArray *)verified app:(NSDictionary *)app {
    NSString *bid = SStr(app[@"bundleId"]);
    if (!bid.length || !verified.count) return NO;
    NSDictionary *top = verified.firstObject;
    if (!SearchAutoBindAllowed(top, verified)) return NO;
    NSString *repo = SStr(top[@"repo"]);
    NSDictionary *rejected = UpdateDict(UpdateRead(@"hintRejected"));
    if ([SStr(rejected[bid]) isEqual:repo]) return NO;
    return [self bindRepo:repo bundleID:bid];
}

@end
