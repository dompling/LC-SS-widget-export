#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const LCOrbitCodexPetsBaseURL;
FOUNDATION_EXPORT NSString *const LCOrbitClawdCatalogURL;

typedef NS_ENUM(NSInteger, LCOrbitPetSourceKind) {
    LCOrbitPetSourceCodex = 0,
    LCOrbitPetSourceClawd = 1,
    LCOrbitPetSourceCustom = 2
};

FOUNDATION_EXPORT BOOL LCOrbitPetIsValidThemeId(NSString *themeId);
FOUNDATION_EXPORT BOOL LCOrbitPetIsSafeAssetFile(NSString *fileName);
FOUNDATION_EXPORT NSString * _Nullable LCOrbitPetSHA256Hex(NSData *data);
FOUNDATION_EXPORT NSString *LCOrbitCodexRowToken(NSUInteger row);
FOUNDATION_EXPORT NSInteger LCOrbitCodexRowFromToken(NSString *token);
FOUNDATION_EXPORT NSArray<NSNumber *> * _Nullable LCOrbitCodexRowDelaysMs(NSUInteger row);

FOUNDATION_EXPORT NSDictionary * _Nullable LCOrbitParseCodexPageJSON(NSData *data);
FOUNDATION_EXPORT NSDictionary * _Nullable LCOrbitParseCodexManifestJSON(NSData *data, NSString *expectedThemeId);
FOUNDATION_EXPORT NSArray<NSDictionary *> * _Nullable LCOrbitParseClawdCatalogJSON(NSData *data);

@interface LCOrbitInstalledPet : NSObject
@property(nonatomic,copy) NSString *themeId;
@property(nonatomic,copy) NSString *name;
@property(nonatomic,copy) NSString *version;
@property(nonatomic,copy) NSString *author;
@property(nonatomic,copy) NSString *license;
@property(nonatomic,copy) NSString *folderPath;
@property(nonatomic,assign) LCOrbitPetSourceKind sourceKind;
@property(nonatomic,assign) NSUInteger spriteVersion; // 1 or 2 for Codex
@property(nonatomic,assign) CGRect viewBox;
@property(nonatomic,copy) NSDictionary<NSString *, NSArray<NSString *> *> *states;
@property(nonatomic,copy) NSDictionary<NSString *, NSArray<NSString *> *> *miniStates;
@property(nonatomic,copy,nullable) NSString *dragFile;

@property(nonatomic,readonly) NSString *selectionKey; // "codex:<id>", "clawd:<id>", or "custom:<id>"
- (nullable NSString *)primaryAssetForState:(NSString *)state preferMini:(BOOL)preferMini;
- (NSArray<NSString *> *)coreAssetFiles;
@end

@interface LCOrbitPetStore : NSObject
+ (NSString *)defaultStorageDirectory;
+ (NSString *)activeStorageDirectory;
+ (NSArray<NSString *> *)searchRootDirectories;
+ (BOOL)hasInstalledPetInDirectory:(NSString *)directory;

+ (nullable LCOrbitInstalledPet *)inspectFolderAtPath:(NSString *)folderPath;
+ (NSArray<LCOrbitInstalledPet *> *)scanInstalledPetsInDirectories:(NSArray<NSString *> *)directories;
+ (NSArray<LCOrbitInstalledPet *> *)scanAllInstalledPets;

+ (int64_t)downloadByteLimitForCatalogEntry:(NSDictionary *)entry;
+ (nullable LCOrbitInstalledPet *)installArchiveAtURL:(NSURL *)zipURL
                                        intoDirectory:(NSString *)directory
                                         catalogEntry:(nullable NSDictionary *)entry
                                             isCustom:(BOOL)isCustom
                                            cancelled:(BOOL (^ _Nullable)(void))cancelled
                                                error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)deleteInstalledPet:(LCOrbitInstalledPet *)pet error:(NSError * _Nullable * _Nullable)error;
+ (unsigned long long)totalBytesForInstalledPets:(NSArray<LCOrbitInstalledPet *> *)pets;
@end

NS_ASSUME_NONNULL_END
