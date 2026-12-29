#import "LCOrbitUpdateInstallDownload.h"

@interface LCOrbitUpdateInstallDownload ()
@property(nonatomic,strong) NSURLSessionDownloadTask *task;
@property(nonatomic,copy) void (^progress)(double);
@property(nonatomic,copy) void (^completion)(NSURL *, NSString *);
@property(nonatomic,strong) NSURL *file;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic,assign) BOOL cancelled;
@end

@implementation LCOrbitUpdateInstallDownload

- (void)finish:(NSString *)error {
    if (self.cancelled || error) {
        [NSFileManager.defaultManager removeItemAtURL:self.file error:NULL];
        self.file = nil;
    }
    self.completion(self.file, self.cancelled ? @"已取消" : error);
    self.completion = nil;
    self.progress = nil;
    self.task = nil;
}

- (void)start:(NSURL *)url progress:(void (^)(double))progress
   completion:(void (^)(NSURL *, NSString *))completion {
    self.progress = progress;
    self.completion = completion;
    NSString *name = [NSString stringWithFormat:@"LCOrbit-%@.ipa", NSUUID.UUID.UUIDString];
    self.file = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:name];
    if (url.isFileURL) {
        NSURL *destination = self.file;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL scoped = [url startAccessingSecurityScopedResource];
            NSNumber *regular = nil;
            BOOL copied = [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:NULL] &&
                regular.boolValue && [NSFileManager.defaultManager copyItemAtURL:url toURL:destination error:NULL];
            if (scoped) [url stopAccessingSecurityScopedResource];
            dispatch_async(dispatch_get_main_queue(), ^{ [self finish:copied ? nil : @"无法读取本地 IPA"]; });
        });
        return;
    }
    if (![url.scheme.lowercaseString isEqual:@"https"] || !url.host.length || url.user || url.password) {
        [self finish:@"无效的下载地址"];
        return;
    }
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForResource = 1800;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:self
                                                    delegateQueue:NSOperationQueue.mainQueue];
    self.task = [session downloadTaskWithURL:url];
    [self.task resume];
    [session finishTasksAndInvalidate];
}

- (void)cancel {
    self.cancelled = YES;
    [self.task cancel];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler([request.URL.scheme.lowercaseString isEqual:@"https"] ? request : nil);
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didWriteData:(int64_t)bytes totalBytesWritten:(int64_t)total totalBytesExpectedToWrite:(int64_t)expected {
    if (!self.cancelled && expected > 0) self.progress(MIN(1, (double)total / expected));
}

- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task
    didFinishDownloadingToURL:(NSURL *)location {
    NSInteger status = [(NSHTTPURLResponse *)task.response statusCode];
    if (status != 200) self.failure = [NSString stringWithFormat:@"下载失败（HTTP %ld）", (long)status];
    else if (![NSFileManager.defaultManager moveItemAtURL:location toURL:self.file error:NULL])
        self.failure = @"无法保存下载文件";
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [self finish:error ? @"下载失败" : self.failure];
}
@end
