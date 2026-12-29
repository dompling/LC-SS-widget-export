#import <Foundation/Foundation.h>

typedef void (^LCOrbitDAVResult)(NSString *failure);

@interface LCOrbitBackupWebDAV : NSObject <NSURLSessionTaskDelegate>
@property(nonatomic, readonly) NSString *revision;
@property(nonatomic, readonly) NSURL *folder;
+ (instancetype)savedClient;
+ (BOOL)saveFolder:(NSString *)address user:(NSString *)user secret:(NSString *)secret;
+ (BOOL)forget;
+ (NSURL *)validatedFolder:(NSString *)address;
+ (NSArray<NSString *> *)archives:(NSData *)xml;
- (void)list:(void (^)(NSArray<NSString *> *names, NSString *failure))done;
- (void)upload:(NSURL *)file as:(NSString *)name done:(LCOrbitDAVResult)done;
- (void)download:(NSString *)name to:(NSURL *)file done:(LCOrbitDAVResult)done;
@end
