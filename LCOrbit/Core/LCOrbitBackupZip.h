#import <Foundation/Foundation.h>

@interface LCOrbitBackupZipEntry : NSObject
@property NSString *digest;
@property NSString *name; @property uint16_t method; @property uint32_t crc;
@property unsigned long long compSize, size, offset; @property uint32_t mode; @property time_t mtime;
@end

@interface LCOrbitBackupZipWriter : NSObject
@property int fd; @property unsigned long long offset;
@property NSMutableArray<LCOrbitBackupZipEntry *> *entries;
- (instancetype)initWithPath:(NSString*)path;
- (BOOL)addData:(NSData*)data name:(NSString*)name mode:(uint32_t)mode;
- (BOOL)addFile:(NSString*)src name:(NSString*)name mode:(uint32_t)mode mtime:(time_t)mtime
        progress:(void(^)(unsigned long long inFile))progress stage:(NSString**)stageOut err:(int*)errOut;
- (BOOL)finish;
- (void)abort;
@end

@interface LCOrbitBackupZipReader : NSObject
@property(nonatomic,copy) void (^readProgress)(unsigned long long bytes);
@property NSString *path; @property NSArray<LCOrbitBackupZipEntry *> *entries;
+ (instancetype)readerWithPath:(NSString*)path;
- (LCOrbitBackupZipEntry*)entryNamed:(NSString*)name;
- (NSData*)dataForEntry:(LCOrbitBackupZipEntry*)e maxSize:(unsigned long long)max;
- (NSString *)digestForEntry:(LCOrbitBackupZipEntry *)entry toFd:(int)output;
@end
