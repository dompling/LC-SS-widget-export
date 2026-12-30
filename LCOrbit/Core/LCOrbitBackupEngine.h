#import <Foundation/Foundation.h>

typedef void (^LCOrbitBackupProgress)(NSUInteger files, unsigned long long bytes);
typedef void (^LCOrbitBackupStatus)(NSString *stage, NSUInteger files, unsigned long long bytes, double fraction);

@interface LCOrbitBackupEngine : NSObject
+ (NSDictionary<NSString *, NSString *> *)roots;
+ (NSDictionary *)createArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots
                           progress:(LCOrbitBackupProgress)progress error:(NSError **)error;
+ (NSDictionary *)createArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots
                           progress:(LCOrbitBackupProgress)progress status:(LCOrbitBackupStatus)status error:(NSError **)error;
+ (NSDictionary *)verifyArchiveAtURL:(NSURL *)archive error:(NSError **)error;
+ (NSDictionary *)verifyArchiveAtURL:(NSURL *)archive status:(LCOrbitBackupStatus)status error:(NSError **)error;
+ (NSDictionary *)restoreCatalogAtURL:(NSURL *)archive error:(NSError **)error;
+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection mirror:(BOOL)mirror
                 progress:(LCOrbitBackupProgress)progress error:(NSError **)error;
+ (BOOL)mergeArchiveAtURL:(NSURL *)archive roots:(NSDictionary *)roots catalog:(NSDictionary *)catalog
                selection:(NSSet<NSString *> *)selection mirror:(BOOL)mirror
                 progress:(LCOrbitBackupProgress)progress status:(LCOrbitBackupStatus)status error:(NSError **)error;
@end
