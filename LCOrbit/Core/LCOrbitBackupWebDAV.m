#import "LCOrbitBackupWebDAV.h"
#import <Security/Security.h>
#import <dlfcn.h>

static BOOL ArchiveName(NSString *name) {
    return name.length && [name rangeOfString:@"\\A(?:SideStoreLiveContainerBackup|LiveContainerBackup|LCOrbitBackup)-[A-Za-z0-9_-]{1,120}\\.zip\\z"
                       options:NSRegularExpressionSearch].location != NSNotFound &&
           ![name.lowercaseString containsString:@"incomplete"];
}

@interface LCOrbitDAVListing : NSObject <NSXMLParserDelegate>
@property(nonatomic) NSMutableSet *names;
@property(nonatomic) NSMutableString *href;
@property(nonatomic) NSString *name;
@property(nonatomic) BOOL collection, multistatus;
@end

@implementation LCOrbitDAVListing
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified attributes:(NSDictionary *)attributes {
    if (![uri isEqual:@"DAV:"]) return;
    if ([element isEqual:@"multistatus"]) self.multistatus = YES;
    if ([element isEqual:@"response"]) {
        self.collection = NO;
        self.name = nil;
        self.href = nil;
    }
    if ([element isEqual:@"collection"]) self.collection = YES;
    if ([element isEqual:@"href"]) self.href = [NSMutableString string];
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)text {
    [self.href appendString:text];
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)element namespaceURI:(NSString *)uri
 qualifiedName:(NSString *)qualified {
    if (![uri isEqual:@"DAV:"]) return;
    if ([element isEqual:@"href"]) {
        NSString *path = [self.href stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        self.name = [path hasSuffix:@"/"] ? nil : path.lastPathComponent.stringByRemovingPercentEncoding;
        self.href = nil;
    }
    if ([element isEqual:@"response"] && !self.collection && ArchiveName(self.name))
        [self.names addObject:self.name];
}
@end

static NSDictionary *Account(void) {
    CFTypeRef (*createTask)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*entitlement)(CFTypeRef, CFStringRef, CFErrorRef *) = dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = createTask ? createTask(NULL) : NULL;
    id group = task && entitlement ? CFBridgingRelease(entitlement(task, CFSTR("application-identifier"), NULL)) : nil;
    if (task) CFRelease(task);
    if (![group isKindOfClass:NSString.class] || ![group length] || [group containsString:@"*"]) return nil;
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrAccessGroup:group,
             (__bridge id)kSecAttrService:@"com.lcorbit.backup.webdav",
             (__bridge id)kSecAttrAccount:@"configuration",
             (__bridge id)kSecAttrSynchronizable:@NO};
}

@interface LCOrbitBackupWebDAV ()
@property(nonatomic, copy) NSString *user, *secret;
@end

@implementation LCOrbitBackupWebDAV
+ (NSURL *)validatedFolder:(NSString *)address {
    if (![address isKindOfClass:NSString.class] || [address containsString:@"\\"]) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:address];
    if (![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length ||
        parts.user || parts.password || parts.query || parts.fragment ||
        (parts.port && (parts.port.integerValue < 1 || parts.port.integerValue > 65535))) return nil;
    for (NSString *segment in [parts.percentEncodedPath componentsSeparatedByString:@"/"]) {
        NSString *decoded = segment.stringByRemovingPercentEncoding;
        if (!decoded || [decoded isEqual:@"."] || [decoded isEqual:@".."] ||
            [decoded rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\%"]].location != NSNotFound ||
            [decoded rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
    }
    if (![parts.path hasSuffix:@"/"]) parts.path = [parts.path stringByAppendingString:@"/"];
    return parts.URL;
}

+ (BOOL)saveFolder:(NSString *)address user:(NSString *)user secret:(NSString *)secret {
    NSURL *folder = [self validatedFolder:address];
    if (!folder || !user.length || !secret.length) return NO;
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"folder":folder.absoluteString, @"user":user,
        @"secret":secret, @"revision":NSUUID.UUID.UUIDString} options:0 error:nil];
    if (!data) return NO;
    NSDictionary *values = @{(__bridge id)kSecValueData:data,
        (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    NSMutableDictionary *query = Account().mutableCopy;
    if (!query) return NO;
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)values);
    if (status == errSecItemNotFound) {
        [query addEntriesFromDictionary:values];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    return status == errSecSuccess;
}

+ (BOOL)forget {
    NSDictionary *query = Account();
    if (!query) return NO;
    OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
    return status == errSecSuccess || status == errSecItemNotFound;
}

+ (instancetype)savedClient {
    NSMutableDictionary *query = Account().mutableCopy;
    if (!query) return nil;
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) return nil;
    NSDictionary *values = [NSJSONSerialization JSONObjectWithData:CFBridgingRelease(result) options:0 error:nil];
    if (![values isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *key in @[@"revision", @"user", @"secret"])
        if (![values[key] isKindOfClass:NSString.class] || ![values[key] length]) return nil;
    LCOrbitBackupWebDAV *client = [self new];
    client->_folder = [self validatedFolder:values[@"folder"]];
    client->_revision = values[@"revision"];
    client.user = values[@"user"];
    client.secret = values[@"secret"];
    return client.folder ? client : nil;
}

+ (NSArray *)archives:(NSData *)xml {
    if (!xml.length || xml.length > 4194304) return nil;
    LCOrbitDAVListing *listing = [LCOrbitDAVListing new];
    listing.names = [NSMutableSet set];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:xml];
    parser.shouldProcessNamespaces = YES;
    parser.shouldResolveExternalEntities = NO;
    parser.delegate = listing;
    if (![parser parse] || !listing.multistatus) return nil;
    return [listing.names.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *left, NSString *right) {
        return [right compare:left options:NSNumericSearch];
    }];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))handler {
    handler(nil);
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))handler {
    NSURLProtectionSpace *space = challenge.protectionSpace;
    if ([space.authenticationMethod isEqual:NSURLAuthenticationMethodServerTrust]) {
        handler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    } else if (!space.isProxy && [space.protocol.lowercaseString isEqual:@"https"] &&
               [space.host.lowercaseString isEqual:self.folder.host.lowercaseString] &&
               space.port == (self.folder.port ?: @443).integerValue && !challenge.previousFailureCount &&
               ([space.authenticationMethod isEqual:NSURLAuthenticationMethodHTTPBasic] ||
                [space.authenticationMethod isEqual:NSURLAuthenticationMethodHTTPDigest])) {
        handler(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialWithUser:self.user
            password:self.secret persistence:NSURLCredentialPersistenceNone]);
    } else handler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
}

- (NSURLSession *)session {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCredentialStorage = nil;
    config.URLCache = nil;
    config.HTTPCookieStorage = nil;
    return [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
}

- (void)send:(NSMutableURLRequest *)request file:(NSURL *)file
       reply:(void (^)(NSInteger, NSData *, long long))reply {
    NSURLSession *session = [self session];
    void (^finish)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        [session finishTasksAndInvalidate];
        reply(error ? 0 : [(NSHTTPURLResponse *)response statusCode], data, response.expectedContentLength);
    };
    NSURLSessionTask *task = file ? [session uploadTaskWithRequest:request fromFile:file completionHandler:finish]
                                  : [session dataTaskWithRequest:request completionHandler:finish];
    [task resume];
}

- (void)list:(void (^)(NSArray<NSString *> *, NSString *))done {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:self.folder];
    request.HTTPMethod = @"PROPFIND";
    [request setValue:@"1" forHTTPHeaderField:@"Depth"];
    [self send:request file:nil reply:^(NSInteger status, NSData *data, long long length) {
        NSArray *names = status == 207 || status == 200 ? [self.class archives:data] : nil;
        done(names, names ? nil : @"读取 WebDAV 目录失败");
    }];
}

- (void)upload:(NSURL *)file as:(NSString *)name done:(LCOrbitDAVResult)done {
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
    unsigned long long size = attributes.fileSize;
    if (!size || ![attributes.fileType isEqual:NSFileTypeRegular] || !ArchiveName(name)) {
        done(@"备份文件无效");
        return;
    }
    NSURL *part = [self.folder URLByAppendingPathComponent:[name stringByAppendingString:@".part"]];
    NSMutableURLRequest *put = [NSMutableURLRequest requestWithURL:part];
    put.HTTPMethod = @"PUT";
    [self send:put file:file reply:^(NSInteger status, NSData *data, long long length) {
        if (status != 200 && status != 201 && status != 204) { done(@"上传失败"); return; }
        NSMutableURLRequest *head = [NSMutableURLRequest requestWithURL:part];
        head.HTTPMethod = @"HEAD";
        [self send:head file:nil reply:^(NSInteger code, NSData *body, long long remote) {
            if (code != 200 || remote <= 0 || (unsigned long long)remote != size) {
                done(@"远端大小校验失败");
                return;
            }
            NSMutableURLRequest *move = [NSMutableURLRequest requestWithURL:part];
            move.HTTPMethod = @"MOVE";
            [move setValue:[self.folder URLByAppendingPathComponent:name].absoluteString forHTTPHeaderField:@"Destination"];
            [move setValue:@"F" forHTTPHeaderField:@"Overwrite"];
            [self send:move file:nil reply:^(NSInteger result, NSData *content, long long count) {
                done(result == 201 || result == 204 ? nil : @"远端重命名失败");
            }];
        }];
    }];
}

- (void)download:(NSString *)name to:(NSURL *)file done:(LCOrbitDAVResult)done {
    if (!ArchiveName(name)) { done(@"文件名无效"); return; }
    NSURLSession *session = [self session];
    [[session downloadTaskWithURL:[self.folder URLByAppendingPathComponent:name]
        completionHandler:^(NSURL *temporary, NSURLResponse *response, NSError *error) {
            [session finishTasksAndInvalidate];
            BOOL ok = !error && [(NSHTTPURLResponse *)response statusCode] == 200 && temporary &&
                [NSFileManager.defaultManager moveItemAtURL:temporary toURL:file error:nil];
            done(ok ? nil : @"下载失败");
        }] resume];
}
@end
