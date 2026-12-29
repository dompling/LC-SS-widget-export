#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 备份进度快照（断点续备）。存在 [LCOrbitStorage preferences] 里，随进程被杀一起留在磁盘。
@interface LCOrbitBackupCheckpoint : NSObject

/// 目标归档路径（正式 zip 的最终落点）。
@property (nonatomic, copy, readonly) NSString *archivePath;
/// 本次备份开始的时间（timeIntervalSince1970）。
@property (nonatomic, readonly) NSTimeInterval startedAt;
/// 已写入归档的文件数。
@property (nonatomic, readonly) NSUInteger files;
/// 已写入归档的字节数。
@property (nonatomic, readonly) unsigned long long bytes;
/// 本进程已遍历到的游标：归档条目名（root 相对路径），用来跳过已写入的重来。
@property (nonatomic, copy, readonly, nullable) NSString *cursor;
/// 已知的总文件数（0 表示还没统计出来）。
@property (nonatomic, readonly) NSUInteger totalFiles;
/// 上次更新的时间（timeIntervalSince1970）。
@property (nonatomic, readonly) NSTimeInterval updatedAt;

+ (nullable instancetype)load;
+ (instancetype)saveWithArchivePath:(NSString *)archivePath
                              files:(NSUInteger)files
                              bytes:(unsigned long long)bytes
                             cursor:(nullable NSString *)cursor
                         totalFiles:(NSUInteger)totalFiles;
+ (void)clear;

- (BOOL)archiveExists;

@end

NS_ASSUME_NONNULL_END
