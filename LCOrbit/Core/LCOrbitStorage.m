#import "LCOrbitStorage.h"
#import "LCOrbitHost.h"
#import <sys/file.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <math.h>

static NSError *StorageError;
static NSMutableDictionary<NSString *,NSDictionary *> *LastGood;
static NSMutableDictionary<NSString *,id> *ReadCache;
static const NSUInteger MaximumConfigSize=1048576;
static NSString *const ReadSnapshotsKey=@"LCOrbitStorage.readSnapshots";
@interface LCOrbitConfigCacheEntry : NSObject
@property(nonatomic,copy) NSDictionary *values;
@property(nonatomic) dev_t rootDev;
@property(nonatomic) ino_t rootIno;
@property(nonatomic) dev_t cfgDev;
@property(nonatomic) ino_t cfgIno;
@property(nonatomic) off_t cfgSize;
@property(nonatomic) time_t cfgMtimeSec;
@property(nonatomic) long cfgMtimeNsec;
@end
@implementation LCOrbitConfigCacheEntry @end
@interface LCOrbitReadSnapshot : NSObject
@property(nonatomic,copy) NSString *root;
@property(nonatomic,copy) NSDictionary *values;
@end
@implementation LCOrbitReadSnapshot @end
static NSMutableArray<LCOrbitReadSnapshot *> *ReadSnapshots(void) {
    return NSThread.currentThread.threadDictionary[ReadSnapshotsKey];
}
static BOOL SameRoot(NSString *a,NSString *b) { return a==b || [a isEqualToString:b]; }
static void RefreshReadSnapshots(NSString *root,NSDictionary *values) {
    for(LCOrbitReadSnapshot *snapshot in ReadSnapshots())
        if(SameRoot(snapshot.root,root)) snapshot.values=values;
}
static BOOL PluginKey(id key) {
    return [key isKindOfClass:NSString.class] &&
        ![key isEqualToString:@"LCFloatingMenu.previousMultitaskMode"] &&
        ([key hasPrefix:@"LCFloatingMenu."] || [key hasPrefix:@"LCOrbit.module."]);
}
static BOOL JSONValue(id value) {
    if([value isKindOfClass:NSString.class]) return YES;
    if([value isKindOfClass:NSNumber.class]) return isfinite([value doubleValue]);
    if([value isKindOfClass:NSArray.class]) {
        for(id item in value) if(!JSONValue(item)) return NO;
        return YES;
    }
    if([value isKindOfClass:NSDictionary.class]) {
        for(id key in value) if(![key isKindOfClass:NSString.class] || !JSONValue(value[key])) return NO;
        return YES;
    }
    return NO;
}
static BOOL PreferenceValue(NSString *key,id value) {
    if(!JSONValue(value)) return NO;
    if([key hasPrefix:@"LCOrbit.module.update."]) return YES;
    NSString *name=[key hasPrefix:@"LCFloatingMenu."]?[key substringFromIndex:15]:key;
    if([name isEqual:@"taskSwitcherMode"])
        return [value isKindOfClass:NSNumber.class] && [@[@0,@1,@2] containsObject:value];
    if([name isEqual:@"taskSwitcherPresentation"])
        return [value isKindOfClass:NSNumber.class] && [@[@0,@1] containsObject:value];
    if([@[@"favoritePaths",@"menuOrder",@"autoPiPApps"] containsObject:name]) {
        if(![value isKindOfClass:NSArray.class]) return NO;
        for(id item in value) if(![item isKindOfClass:NSString.class]) return NO;
    } else if([@[@"accentLight",@"accentDark"] containsObject:name]) {
        return [value isKindOfClass:NSString.class];
    } else if([key hasPrefix:@"LCOrbit.module."] ||
              [@[@"fullscreenMultitask",@"systemMultitaskMenu",@"autoSyncSharedTweaks",@"idleAlpha",@"menuExtension",@"menuCornerRadius",@"menuCurveSoftness",@"menuCompactIconSize",@"menuListIconSize",@"menuTopPadding",@"orbHandleStyle",@"orbHandleReach",@"orbHandleLength",@"orbCapsuleCorner",@"orbSoftness",@"orbGlowLength",@"orbGlowBrightness",@"orbSnapDuration",@"orbSnapDamping",@"fadeDelay",@"fadedOpacity",@"popAnimation",@"iconFrame",@"glowLine",@"roundedTop",@"previewFollowsMode",@"orbScale",@"orbWidth",@"orbY",@"onLeft",@"roundOrb",@"autoFade",@"haptic",@"hapticStrength",@"confirm",@"showRestart",@"compactRestart",@"compactMode",@"panelScale",@"glassTint",@"clearGlass",@"appearanceMode",@"preferDarkIcons"] containsObject:name] ||
              [name hasPrefix:@"appAlpha."] || [name hasPrefix:@"override."] ||
              [name hasPrefix:@"doubleTap."] || [name hasPrefix:@"stealth."] || [name hasPrefix:@"appEnabled."]) {
        return [value isKindOfClass:NSNumber.class];
    }
    return YES;
}
static NSError *Error(NSString *description) {
    return [NSError errorWithDomain:@"LCOrbitStorage" code:1 userInfo:@{NSLocalizedDescriptionKey:description}];
}
static NSDictionary *LegacyValues(void) {
    NSDictionary *legacy=[[LCOrbitHost hostDefaults] dictionaryRepresentation];
    NSMutableDictionary *values=[NSMutableDictionary dictionary];
    for(NSString *key in legacy) if(PluginKey(key) && PreferenceValue(key,legacy[key])) values[key]=legacy[key];
    return values;
}
static NSString *ConfigPath(NSString *root) { return [root stringByAppendingPathComponent:@"config.json"]; }
static NSString *BackupPath(NSString *root) { return [root stringByAppendingPathComponent:@"config.last-good.json"]; }
static NSDictionary *ReadDocument(NSString *file,NSError **error) {
    struct stat info;
    if(lstat(file.fileSystemRepresentation,&info)!=0 || !S_ISREG(info.st_mode) || info.st_size<0 || (unsigned long long)info.st_size>MaximumConfigSize) {
        if(error) *error=Error(@"配置文件不可读取、不是普通文件或超过 1 MiB。");
        return nil;
    }
    NSData *data=[NSData dataWithContentsOfFile:file options:NSDataReadingMappedIfSafe error:error];
    id document=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:error]:nil;
    if(![document isKindOfClass:NSDictionary.class] ||
       ![document[@"schemaVersion"] isKindOfClass:NSNumber.class] ||
       [document[@"schemaVersion"] doubleValue]!=1 ||
       ![document[@"preferences"] isKindOfClass:NSDictionary.class]) {
        if(error && !*error) *error=Error(@"配置 JSON 格式或版本不受支持。");
        return nil;
    }
    NSDictionary *values=document[@"preferences"];
    for(id key in values) if(!PluginKey(key) || !PreferenceValue(key,values[key])) {
        if(error) *error=Error(@"配置包含不允许的键或不正确的值类型。");
        return nil;
    }
    return values;
}
static NSData *DocumentData(NSDictionary *values,NSError **error) {
    NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"schemaVersion":@1,@"preferences":values}
        options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:error];
    if(data.length>MaximumConfigSize) {
        if(error) *error=Error(@"配置超过 1 MiB，未写入。");
        return nil;
    }
    return data;
}
static BOOL WriteDocument(NSString *path,NSDictionary *values,NSError **error) {
    struct stat info;
    if(lstat(path.fileSystemRepresentation,&info)==0 && !S_ISREG(info.st_mode)) {
        if(error) *error=Error(@"配置目标不是普通文件，未写入。");
        return NO;
    }
    NSData *data=DocumentData(values,error);
    return data && [data writeToFile:path options:NSDataWritingAtomic error:error];
}
static int LockRoot(NSString *root,NSError **error) {
    if(!root.length || ![NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:error]) return -1;
    struct stat info;
    if(lstat(root.fileSystemRepresentation,&info)!=0 || !S_ISDIR(info.st_mode)) {
        if(error) *error=Error(@"LCOrbit 配置目录不安全。");
        return -1;
    }
    NSString *path=[root stringByAppendingPathComponent:@".config.lock"];
    int lock=open(path.fileSystemRepresentation,O_CREAT|O_RDWR|O_NOFOLLOW,0600);
    if(lock<0 || flock(lock,LOCK_EX)!=0) {
        if(lock>=0) close(lock);
        if(error) *error=Error(@"无法锁定 LCOrbit 配置文件。");
        return -1;
    }
    return lock;
}
static void Unlock(int lock) { flock(lock,LOCK_UN);close(lock); }
static BOOL ReadStatPair(NSString *root,struct stat *rootInfo,struct stat *cfgInfo) {
    if(!root.length) return NO;
    if(lstat(root.fileSystemRepresentation,rootInfo)!=0 || !S_ISDIR(rootInfo->st_mode)) return NO;
    NSString *path=ConfigPath(root);
    if(lstat(path.fileSystemRepresentation,cfgInfo)!=0 || !S_ISREG(cfgInfo->st_mode) ||
       cfgInfo->st_size<0 || (unsigned long long)cfgInfo->st_size>MaximumConfigSize) return NO;
    return YES;
}
static void UpdateReadCache(NSString *root,NSDictionary *values) {
    if(!root.length) return;
    if(!ReadCache) ReadCache=[NSMutableDictionary dictionary];
    struct stat rootInfo,cfgInfo;
    if(!values || !ReadStatPair(root,&rootInfo,&cfgInfo)) {
        [ReadCache removeObjectForKey:root];
        return;
    }
    LCOrbitConfigCacheEntry *entry=[LCOrbitConfigCacheEntry new];
    entry.values=values;
    entry.rootDev=rootInfo.st_dev;
    entry.rootIno=rootInfo.st_ino;
    entry.cfgDev=cfgInfo.st_dev;
    entry.cfgIno=cfgInfo.st_ino;
    entry.cfgSize=cfgInfo.st_size;
    entry.cfgMtimeSec=cfgInfo.st_mtimespec.tv_sec;
    entry.cfgMtimeNsec=cfgInfo.st_mtimespec.tv_nsec;
    ReadCache[root]=entry;
}
static NSDictionary *CachedValuesIfCurrent(NSString *root) {
    if(!root.length || !ReadCache) return nil;
    LCOrbitConfigCacheEntry *entry=ReadCache[root];
    if(!entry) return nil;
    struct stat rootInfo,cfgInfo;
    if(!ReadStatPair(root,&rootInfo,&cfgInfo)) {
        [ReadCache removeObjectForKey:root];
        return nil;
    }
    if(entry.rootDev==rootInfo.st_dev && entry.rootIno==rootInfo.st_ino &&
       entry.cfgDev==cfgInfo.st_dev && entry.cfgIno==cfgInfo.st_ino &&
       entry.cfgSize==cfgInfo.st_size &&
       entry.cfgMtimeSec==cfgInfo.st_mtimespec.tv_sec &&
       entry.cfgMtimeNsec==cfgInfo.st_mtimespec.tv_nsec) {
        return entry.values;
    }
    return nil;
}
// Called with process and file locks. Invalid existing documents stay untouched.
static NSDictionary *Load(NSString *root,BOOL *valid,NSError **error) {
    if(!LastGood) LastGood=[NSMutableDictionary dictionary];
    NSString *path=ConfigPath(root);struct stat info;NSDictionary *values=nil;
    if(lstat(path.fileSystemRepresentation,&info)!=0) {
        values=ReadDocument(BackupPath(root),nil) ?: LastGood[root] ?: LegacyValues();
        *valid=WriteDocument(path,values,error);
    } else {
        values=ReadDocument(path,error);*valid=values!=nil;
    }
    if(*valid) {
        NSDictionary *copy=[values copy];
        LastGood[root]=copy;
        NSDictionary *backup=ReadDocument(BackupPath(root),nil);
        if(![backup isEqual:copy]) WriteDocument(BackupPath(root),copy,nil);
        UpdateReadCache(root,copy);
        return copy;
    }
    [ReadCache removeObjectForKey:root];
    NSDictionary *recovered=ReadDocument(BackupPath(root),nil) ?: LastGood[root] ?: LegacyValues();
    LastGood[root]=[recovered copy];
    return recovered;
}
static NSDictionary *ReadValuesFromDisk(void) {
    @synchronized(LCOrbitStorage.class) {
        NSError *error=nil;NSString *root=[LCOrbitStorage rootPath];int lock=LockRoot(root,&error);
        if(lock<0) {
            if(root) [ReadCache removeObjectForKey:root];
            StorageError=error?:Error(@"无法访问 LC 宿主配置目录。");
            return (root?LastGood[root]:nil) ?: LegacyValues();
        }
        BOOL valid=NO;NSDictionary *values=Load(root,&valid,&error);
        Unlock(lock);StorageError=error;return values;
    }
}
static NSDictionary *ReadValues(void) {
    NSString *root=[LCOrbitStorage rootPath];
    for(LCOrbitReadSnapshot *snapshot in ReadSnapshots().reverseObjectEnumerator)
        if(SameRoot(snapshot.root,root)) return snapshot.values;
    @synchronized(LCOrbitStorage.class) {
        NSDictionary *cached=CachedValuesIfCurrent(root);
        if(cached) return cached;
        return ReadValuesFromDisk();
    }
}
@implementation LCOrbitPreferences
- (id)objectForKey:(NSString *)key {
    if(!PluginKey(key)) return [[LCOrbitHost hostDefaults] objectForKey:key];
    return ReadValues()[key];
}
- (void)setObject:(id)value forKey:(NSString *)key {
    if(!PluginKey(key)) {
        if(value) [[LCOrbitHost hostDefaults] setObject:value forKey:key];
        else [[LCOrbitHost hostDefaults] removeObjectForKey:key];
        return;
    }
    [self setObjectsFromDictionary:@{key:value?:NSNull.null}];
}
- (void)setObjectsFromDictionary:(NSDictionary<NSString *,id> *)objects {
    if(!objects.count) return;
    NSMutableDictionary<NSString *,id> *pluginChanges=[NSMutableDictionary dictionary];
    for(NSString *key in objects) {
        id value=objects[key];
        if(value==NSNull.null) value=nil;
        if(!PluginKey(key)) {
            if(value) [[LCOrbitHost hostDefaults] setObject:value forKey:key];
            else [[LCOrbitHost hostDefaults] removeObjectForKey:key];
        } else {
            pluginChanges[key]=objects[key];
        }
    }
    if(!pluginChanges.count) return;
    @synchronized(LCOrbitStorage.class) {
        for(NSString *key in pluginChanges) {
            id value=pluginChanges[key];
            if(value!=NSNull.null && !PreferenceValue(key,value)) {
                StorageError=Error(@"配置值类型不正确，未保存。");
                return;
            }
        }
        NSError *error=nil;NSString *root=[LCOrbitStorage rootPath];int lock=LockRoot(root,&error);
        if(lock<0) {
            if(root) [ReadCache removeObjectForKey:root];
            // A warm JSON configuration must not split into a second, stale
            // preference backend when its directory temporarily disappears.
            if(!root || !LastGood[root]) {
                for(NSString *key in pluginChanges) {
                    id value=pluginChanges[key];
                    if(value!=NSNull.null) [[LCOrbitHost hostDefaults] setObject:value forKey:key];
                    else [[LCOrbitHost hostDefaults] removeObjectForKey:key];
                }
            }
            StorageError=error?:Error(@"无法访问 LC 宿主配置目录，JSON 配置未保存。");return;
        }
        BOOL valid=NO;NSDictionary *current=Load(root,&valid,&error);
        if(valid) {
            NSMutableDictionary *next=[current mutableCopy];
            for(NSString *key in pluginChanges) {
                id value=pluginChanges[key];
                if(value!=NSNull.null) next[key]=value;else [next removeObjectForKey:key];
            }
            if(WriteDocument(ConfigPath(root),next,&error)) {
                NSDictionary *copy=[next copy];
                LastGood[root]=copy;WriteDocument(BackupPath(root),copy,nil);
                UpdateReadCache(root,copy);
                RefreshReadSnapshots(root,copy);
            }
        }
        Unlock(lock);StorageError=error;
    }
}
- (void)removeObjectForKey:(NSString *)key { [self setObject:nil forKey:key]; }
- (BOOL)boolForKey:(NSString *)key { id value=[self objectForKey:key];return [value respondsToSelector:@selector(boolValue)]?[value boolValue]:NO; }
- (NSInteger)integerForKey:(NSString *)key { id value=[self objectForKey:key];return [value respondsToSelector:@selector(integerValue)]?[value integerValue]:0; }
- (double)doubleForKey:(NSString *)key { id value=[self objectForKey:key];return [value respondsToSelector:@selector(doubleValue)]?[value doubleValue]:0; }
- (NSString *)stringForKey:(NSString *)key { id value=[self objectForKey:key];return [value isKindOfClass:NSString.class]?value:nil; }
- (NSArray *)arrayForKey:(NSString *)key { id value=[self objectForKey:key];return [value isKindOfClass:NSArray.class]?value:nil; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (NSDictionary *)dictionaryRepresentation { return ReadValues(); }
- (BOOL)synchronize { return [LCOrbitStorage reloadWithError:nil]; }
@end
@implementation LCOrbitStorage
+ (NSString *)key:(NSString *)key forModule:(NSString *)identifier { return [NSString stringWithFormat:@"%@.%@",identifier,key]; }
+ (id)objectForKey:(NSString *)key module:(NSString *)identifier { return [[self preferences] objectForKey:[self key:key forModule:identifier]]; }
+ (void)setObject:(id)object forKey:(NSString *)key module:(NSString *)identifier { [[self preferences] setObject:object forKey:[self key:key forModule:identifier]]; }
+ (NSString *)rootPath {
    const char *raw=getenv("LC_HOME_PATH");if(!raw || !raw[0]) return nil;
    return [[NSString stringWithUTF8String:raw] stringByAppendingPathComponent:@"Documents/LCOrbit"];
}
+ (LCOrbitPreferences *)preferences {
    static LCOrbitPreferences *preferences;static dispatch_once_t once;
    dispatch_once(&once,^{preferences=[LCOrbitPreferences new];});return preferences;
}
+ (void)beginReadSnapshot:(NSDictionary *)values {
    LCOrbitReadSnapshot *snapshot=[LCOrbitReadSnapshot new];
    snapshot.root=[self rootPath];
    snapshot.values=values?:ReadValuesFromDisk();
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    NSMutableArray *snapshots=thread[ReadSnapshotsKey];
    if(!snapshots) thread[ReadSnapshotsKey]=snapshots=[NSMutableArray array];
    [snapshots addObject:snapshot];
}
+ (void)endReadSnapshot {
    NSMutableArray *snapshots=ReadSnapshots();
    [snapshots removeLastObject];
    if(!snapshots.count) [NSThread.currentThread.threadDictionary removeObjectForKey:ReadSnapshotsKey];
}
+ (BOOL)reloadWithError:(NSError **)error {
    @synchronized(self) {
        NSDictionary *values=ReadValuesFromDisk();
        if(!StorageError) RefreshReadSnapshots([self rootPath],values);
        if(error) *error=StorageError;
        return StorageError==nil;
    }
}
+ (NSError *)lastError { @synchronized(self) { return StorageError; } }
@end
