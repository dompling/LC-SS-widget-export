#import <Foundation/Foundation.h>

@interface LCOrbitUpdateInstallDownload : NSObject <NSURLSessionDownloadDelegate>
- (void)start:(NSURL *)url progress:(void (^)(double fraction))progress
   completion:(void (^)(NSURL *file, NSString *error))completion;
- (void)cancel;
@end
