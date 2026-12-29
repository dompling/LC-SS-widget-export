#import <Foundation/Foundation.h>

@interface LCOrbitBackupSource : NSObject
+ (NSString *)location;
+ (BOOL)selectLocation:(NSString *)location externalFolder:(NSURL *)folder error:(NSError **)error;
+ (NSURL *)openFolder:(NSError **)error;
+ (void)closeFolder:(NSURL *)folder;
+ (NSArray<NSURL *> *)snapshotsInFolder:(NSURL *)folder error:(NSError **)error;
+ (NSURL *)newArchiveInFolder:(NSURL *)folder;
@end
