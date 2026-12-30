#import "LCOrbitPetCatalog.h"

static NSError *CatalogError(NSString *msg) {
    return [NSError errorWithDomain:@"LCOrbitPetCatalog" code:1 userInfo:@{NSLocalizedDescriptionKey: msg}];
}

@interface LCOrbitPetCatalog () <NSURLSessionDownloadDelegate>
@property(nonatomic,strong,nullable) NSURLSessionDataTask *catalogTask;
@property(nonatomic,strong,nullable) NSURLSessionDownloadTask *downloadTask;
@property(nonatomic,copy,nullable) NSDictionary *activeEntry;
@property(nonatomic,assign) BOOL activeIsCustom;
@property(nonatomic,assign) int64_t activeByteLimit;
@property(nonatomic,assign) BOOL cancelledFlag;
@property(nonatomic,assign) BOOL installingFlag;
@property(nonatomic,assign) NSUInteger catalogGen;
@property(nonatomic,assign) NSUInteger downloadGen;
@property(nonatomic,copy,nullable) void (^progressHandler)(double, int64_t, int64_t);
@property(nonatomic,copy,nullable) void (^completionHandler)(LCOrbitInstalledPet * _Nullable, BOOL, NSError * _Nullable);
@end

@implementation LCOrbitPetCatalog

- (BOOL)isDownloading {
    return self.downloadTask != nil || self.installingFlag;
}

- (void)fetchCodexPage:(NSInteger)page
                 query:(NSString *)query
            completion:(void (^)(NSArray<NSDictionary *> *, NSInteger, NSInteger, NSError *))completion {
    [self.catalogTask cancel];
    NSUInteger gen = ++self.catalogGen;
    NSURLComponents *comp = [NSURLComponents componentsWithString:[LCOrbitCodexPetsBaseURL stringByAppendingString:@"/api/pets"]];
    comp.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"page" value:[NSString stringWithFormat:@"%ld", (long)MAX(1, page)]],
        [NSURLQueryItem queryItemWithName:@"pageSize" value:@"24"],
        [NSURLQueryItem queryItemWithName:@"sort" value:@"new"],
        [NSURLQueryItem queryItemWithName:@"q" value:query ?: @""]
    ];
    if (!comp.URL) {
        if (completion) completion(nil, 0, 0, CatalogError(@"Codex Pets 目录地址无效。"));
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.catalogTask = [NSURLSession.sharedSession dataTaskWithURL:comp.URL
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        BOOL httpOK = [resp isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)resp statusCode] == 200;
        NSDictionary *parsed = (httpOK && !err) ? LCOrbitParseCodexPageJSON(data) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.catalogGen != gen) return;
            strongSelf.catalogTask = nil;
            if (parsed && [parsed[@"page"] integerValue] == MAX(1, page)) {
                if (completion) completion(parsed[@"entries"], [parsed[@"page"] integerValue], [parsed[@"totalPages"] integerValue], nil);
            } else {
                if (completion) completion(nil, 0, 0, err ?: CatalogError(@"Codex Pets 目录暂时不可用，请点击刷新重试。"));
            }
        });
    }];
    [self.catalogTask resume];
}

- (void)fetchClawdCatalogWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self.catalogTask cancel];
    NSUInteger gen = ++self.catalogGen;
    NSURL *url = [NSURL URLWithString:LCOrbitClawdCatalogURL];
    if (!url) {
        if (completion) completion(nil, CatalogError(@"Clawd 官方目录地址无效。"));
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.catalogTask = [NSURLSession.sharedSession dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        BOOL httpOK = [resp isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)resp statusCode] == 200;
        NSArray<NSDictionary *> *entries = (httpOK && !err) ? LCOrbitParseClawdCatalogJSON(data) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.catalogGen != gen) return;
            strongSelf.catalogTask = nil;
            if (entries) {
                if (completion) completion(entries, nil);
            } else {
                if (completion) completion(nil, err ?: CatalogError(@"Clawd 官方目录拉取失败，请点击刷新重试。"));
            }
        });
    }];
    [self.catalogTask resume];
}

- (void)downloadAndInstallEntry:(NSDictionary *)entry
                       progress:(void (^)(double, int64_t, int64_t))progress
                     completion:(void (^)(LCOrbitInstalledPet *, BOOL, NSError *))completion {
    NSURL *url = [entry[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:entry[@"url"]] : nil;
    int64_t limit = [LCOrbitPetStore downloadByteLimitForCatalogEntry:entry];
    if (!url || ![url.scheme isEqualToString:@"https"] || limit <= 0) {
        if (completion) completion(nil, NO, CatalogError(@"主题下载地址或大小无效。"));
        return;
    }
    [self _startDownloadWithURL:url entry:entry isCustom:NO byteLimit:limit progress:progress completion:completion];
}

- (void)downloadAndInstallCustomURL:(NSURL *)customURL
                           progress:(void (^)(double, int64_t, int64_t))progress
                         completion:(void (^)(LCOrbitInstalledPet *, BOOL, NSError *))completion {
    if (!customURL || ![customURL.scheme.lowercaseString isEqualToString:@"https"] || !customURL.host.length) {
        if (completion) completion(nil, NO, CatalogError(@"自定义形象地址必须使用 HTTPS。"));
        return;
    }
    [self _startDownloadWithURL:customURL entry:nil isCustom:YES byteLimit:(64 * 1024 * 1024) progress:progress completion:completion];
}

- (void)_startDownloadWithURL:(NSURL *)url
                        entry:(NSDictionary *)entry
                     isCustom:(BOOL)isCustom
                    byteLimit:(int64_t)byteLimit
                     progress:(void (^)(double, int64_t, int64_t))progress
                   completion:(void (^)(LCOrbitInstalledPet *, BOOL, NSError *))completion {
    if (self.isDownloading) {
        if (completion) completion(nil, NO, CatalogError(@"已有正在进行的下载任务。"));
        return;
    }
    self.cancelledFlag = NO;
    self.installingFlag = NO;
    self.activeEntry = entry;
    self.activeIsCustom = isCustom;
    self.activeByteLimit = byteLimit;
    self.progressHandler = progress;
    self.completionHandler = completion;
    self.downloadGen++;

    NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.timeoutIntervalForRequest = 45;
    cfg.timeoutIntervalForResource = 600;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:NSOperationQueue.mainQueue];
    self.downloadTask = [session downloadTaskWithURL:url];
    [self.downloadTask resume];
    [session finishTasksAndInvalidate];
}

- (void)cancelActiveDownload {
    if (!self.isDownloading) return;
    self.cancelledFlag = YES;
    self.downloadGen++;
    NSURLSessionDownloadTask *task = self.downloadTask;
    self.downloadTask = nil;
    self.installingFlag = NO;
    [task cancel];
    void (^done)(LCOrbitInstalledPet *, BOOL, NSError *) = self.completionHandler;
    self.completionHandler = nil;
    self.progressHandler = nil;
    if (done) done(nil, YES, nil);
}

- (void)_finishWithPet:(LCOrbitInstalledPet *)pet error:(NSError *)error {
    BOOL wasCancelled = self.cancelledFlag;
    self.downloadTask = nil;
    self.installingFlag = NO;
    self.activeEntry = nil;
    void (^done)(LCOrbitInstalledPet *, BOOL, NSError *) = self.completionHandler;
    self.completionHandler = nil;
    self.progressHandler = nil;
    if (done) done(pet, wasCancelled, wasCancelled ? nil : error);
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    if (downloadTask != self.downloadTask || self.cancelledFlag) return;
    if (self.activeByteLimit <= 0 || totalBytesWritten > self.activeByteLimit ||
        (totalBytesExpectedToWrite > 0 && totalBytesExpectedToWrite > self.activeByteLimit)) {
        [downloadTask cancel];
        [self _finishWithPet:nil error:CatalogError(@"下载文件大小超过安全上限。")];
        return;
    }
    if (self.progressHandler) {
        int64_t denom = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : self.activeByteLimit;
        double frac = denom > 0 ? fmin(1.0, (double)totalBytesWritten / (double)denom) : 0.0;
        self.progressHandler(frac, totalBytesWritten, totalBytesExpectedToWrite);
    }
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    if (downloadTask != self.downloadTask || self.cancelledFlag) return;
    NSInteger code = [downloadTask.response isKindOfClass:NSHTTPURLResponse.class]
        ? [(NSHTTPURLResponse *)downloadTask.response statusCode] : 0;
    if (code != 200) {
        [self _finishWithPet:nil error:CatalogError([NSString stringWithFormat:@"下载服务器返回 HTTP %ld。", (long)code])];
        return;
    }
    NSURL *tempZip = [NSURL fileURLWithPath:[NSTemporaryDirectory()
        stringByAppendingPathComponent:[@"orbit-pet-" stringByAppendingString:NSUUID.UUID.UUIDString]]];
    NSError *moveErr = nil;
    if (![NSFileManager.defaultManager moveItemAtURL:location toURL:tempZip error:&moveErr]) {
        [self _finishWithPet:nil error:moveErr];
        return;
    }
    self.installingFlag = YES;
    NSUInteger gen = self.downloadGen;
    NSDictionary *entry = self.activeEntry;
    BOOL isCustom = self.activeIsCustom;
    NSString *targetDir = [LCOrbitPetStore activeStorageDirectory];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *installErr = nil;
        LCOrbitInstalledPet *installed = [LCOrbitPetStore installArchiveAtURL:tempZip
                                                                intoDirectory:targetDir
                                                                 catalogEntry:entry
                                                                     isCustom:isCustom
                                                                    cancelled:^BOOL{
            typeof(self) s = weakSelf;
            return !s || s.cancelledFlag || s.downloadGen != gen;
        } error:&installErr];
        [NSFileManager.defaultManager removeItemAtURL:tempZip error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) s = weakSelf;
            if (!s || s.downloadGen != gen) return;
            [s _finishWithPet:installed error:installed ? nil : (installErr ?: CatalogError(@"主题校验或安装失败。"))];
        });
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (task != self.downloadTask || self.installingFlag || !error) return;
    [self _finishWithPet:nil error:error];
}

@end
