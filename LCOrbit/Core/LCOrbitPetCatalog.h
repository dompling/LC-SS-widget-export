#import <Foundation/Foundation.h>
#import "LCOrbitPetArchive.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitPetCatalog : NSObject

@property(nonatomic,readonly) BOOL isDownloading;

- (void)fetchCodexPage:(NSInteger)page
                 query:(nullable NSString *)query
            completion:(void (^)(NSArray<NSDictionary *> * _Nullable entries,
                                 NSInteger page,
                                 NSInteger totalPages,
                                 NSError * _Nullable error))completion;

- (void)fetchClawdCatalogWithCompletion:(void (^)(NSArray<NSDictionary *> * _Nullable entries,
                                                  NSError * _Nullable error))completion;

- (void)downloadAndInstallEntry:(NSDictionary *)entry
                       progress:(void (^ _Nullable)(double fraction, int64_t receivedBytes, int64_t expectedBytes))progress
                     completion:(void (^)(LCOrbitInstalledPet * _Nullable installed,
                                          BOOL cancelled,
                                          NSError * _Nullable error))completion;

- (void)downloadAndInstallCustomURL:(NSURL *)customURL
                           progress:(void (^ _Nullable)(double fraction, int64_t receivedBytes, int64_t expectedBytes))progress
                         completion:(void (^)(LCOrbitInstalledPet * _Nullable installed,
                                              BOOL cancelled,
                                              NSError * _Nullable error))completion;

- (void)cancelActiveDownload;

@end

NS_ASSUME_NONNULL_END
