#import <Foundation/Foundation.h>

@interface LCOrbitBackupSource : NSObject
+ (NSString *)location;
+ (BOOL)selectLocation:(NSString *)location externalFolder:(NSURL *)folder error:(NSError **)error;
/// 存系统文件夹选择器选中的目录本身：bookmark + 路径，后续用 openFolder: 重新取回。 */
+ (BOOL)selectFolder:(NSURL *)folder error:(NSError **)error;
+ (NSURL *)openFolder:(NSError **)error;
+ (void)closeFolder:(NSURL *)folder;
+ (NSArray<NSURL *> *)snapshotsInFolder:(NSURL *)folder error:(NSError **)error;
+ (NSURL *)newArchiveInFolder:(NSURL *)folder;
@end
