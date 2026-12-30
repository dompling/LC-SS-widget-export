#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/loader.h>
#import <mach/machine.h>
#import <stdbool.h>
#import <stdlib.h>
#import <string.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <sys/stat.h>
#import "../Core/LCOrbitPluginUpdater.h"
#import "../Core/LCOrbitHost.h"

static BOOL Host=YES,HasCert=YES,SignerSuccess=YES,VerifySuccess=YES,RestartAccepted=YES;
static BOOL RestartTargetSafe=NO;
static NSUInteger Calls=0,RestartCalls=0,Assertions=0,Failures=0;
static NSString *Destination;
static void Check(BOOL ok,NSString *name);

@implementation LCOrbitHost
+ (BOOL)isHostUI { return Host; }
+ (NSUserDefaults *)hostDefaults { return NSUserDefaults.standardUserDefaults; }
@end

@interface LCUtils : NSObject
+ (NSData *)certificateData;
@end
@implementation LCUtils
+ (NSData *)certificateData { return HasCert?[@"fixture-certificate" dataUsingEncoding:NSUTF8StringEncoding]:nil; }
@end

// 3.8.11 exposes signFilesWithZSignWithURLs:completionHandler: (ZSign);
// 3.8.18 exposes signFilesWithURLs:completionHandler: (SecuritySigner, ZSign
// removed upstream). The fixture installs only the selector the simulated LC
// release would have, so the updater's fallback probe is what gets exercised.
static void InstallFixtureSigner(BOOL modern) {
    SEL selector=NSSelectorFromString(modern
        ? @"signFilesWithURLs:completionHandler:"
        : @"signFilesWithZSignWithURLs:completionHandler:");
    if([LCUtils respondsToSelector:selector]) return;
    IMP imp=imp_implementationWithBlock(^NSProgress *(id self, NSArray<NSURL *> *urls,
                                                        void (^done)(BOOL,NSError *)) {
        Calls++;
        if(!SignerSuccess) {
            done(NO,[NSError errorWithDomain:@"FakeSigner" code:1
                                    userInfo:@{NSLocalizedDescriptionKey:@"fixture refused signature"}]);
            return nil;
        }
        NSMutableData *data=[[NSData dataWithContentsOfURL:urls.firstObject] mutableCopy];
        [data appendData:[@"SIGNED" dataUsingEncoding:NSUTF8StringEncoding]];
        NSURL *target=urls.firstObject;
        BOOL written;
        if(modern) {
            NSFileManager *manager=NSFileManager.defaultManager;
            NSURL *stage=[target.URLByDeletingLastPathComponent URLByAppendingPathComponent:
                [@".lc-sign-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
            NSURL *copy=[stage URLByAppendingPathComponent:target.lastPathComponent];
            struct stat before,after;
            written=stat(target.fileSystemRepresentation,&before)==0 &&
                [manager createDirectoryAtURL:stage withIntermediateDirectories:NO attributes:nil error:NULL] &&
                [manager copyItemAtURL:target toURL:copy error:NULL] &&
                [data writeToURL:copy atomically:NO] &&
                rename(copy.fileSystemRepresentation,target.fileSystemRepresentation)==0;
            [manager removeItemAtURL:stage error:NULL];
            Check(written && stat(target.fileSystemRepresentation,&after)==0 &&
                  before.st_ino!=after.st_ino,@"modern signing replaces inode");
        } else {
            written=[data writeToURL:target atomically:NO];
        }
        done(written,written?nil:[NSError errorWithDomain:@"FakeSigner" code:2 userInfo:nil]);
        return nil;
    });
    // LCUtils exposes these as CLASS methods, so install on the metaclass.
    class_addMethod(object_getClass(LCUtils.class),selector,imp,"@@:@?");
}

@interface LCSharedUtils : NSObject
+ (NSString *)certificatePassword;
+ (BOOL)launchToGuestAppWithClassicMode:(NSUInteger)classicMode;
@end
@implementation LCSharedUtils
+ (NSString *)certificatePassword { return HasCert?@"fixture-password":nil; }
+ (BOOL)launchToGuestAppWithClassicMode:(NSUInteger)classicMode {
    RestartCalls++;
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    RestartTargetSafe=classicMode==0 &&
        [[defaults stringForKey:@"selected"] isEqualToString:@"ui"] &&
        [defaults objectForKey:@"selectedContainer"]==nil &&
        [defaults objectForKey:@"launchAppUrlScheme"]==nil &&
        ![defaults boolForKey:@"LCOpenSideStore"];
    return RestartAccepted;
}
@end

// Exported by the dedicated fixture executable: equivalent contract to LC's
// main-app checkCodeSignature symbol, not a real signing trust assertion.
bool checkCodeSignature(const char *path) {
    NSData *data=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
    NSData *tail=[@"SIGNED" dataUsingEncoding:NSUTF8StringEncoding];
    if(!VerifySuccess || data.length<tail.length) return false;
    return [[data subdataWithRange:NSMakeRange(data.length-tail.length,tail.length)] isEqual:tail];
}

static NSData *MakePlugin(void) {
    const char *name="@rpath/LCFloatingMenu.dylib";
    NSUInteger cmdsize=(sizeof(struct dylib_command)+strlen(name)+1+7)&~(NSUInteger)7;
    NSMutableData *data=[NSMutableData dataWithLength:sizeof(struct mach_header_64)+cmdsize+32];
    char *bytes=data.mutableBytes;
    struct mach_header_64 *header=(void *)bytes;
    header->magic=MH_MAGIC_64;
    header->cputype=CPU_TYPE_ARM64;
    header->cpusubtype=CPU_SUBTYPE_ARM64_ALL;
    header->filetype=MH_DYLIB;
    header->ncmds=1;
    header->sizeofcmds=(uint32_t)cmdsize;
    struct dylib_command *command=(void *)(bytes+sizeof(*header));
    command->cmd=LC_ID_DYLIB;
    command->cmdsize=(uint32_t)cmdsize;
    command->dylib.name.offset=sizeof(*command);
    strcpy((char *)command+sizeof(*command),name);
    return data;
}
static NSString *Digest(NSData *data) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,bytes);
    NSMutableString *text=[NSMutableString stringWithString:@"sha256:"];
    for(NSUInteger i=0;i<sizeof(bytes);i++) [text appendFormat:@"%02x",bytes[i]];
    return text;
}
static void Check(BOOL ok,NSString *name) {
    Assertions++;
    if(!ok) { Failures++;fprintf(stderr,"FAIL %s\n",name.UTF8String); }
}
static void Pump(void) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.08]];
}
static NSError *Install(NSData *plugin) {
    __block NSError *failure=nil;
    __block BOOL complete=NO;
    [LCOrbitPluginUpdater installDownloadedPluginAndSign:plugin expectedSHA256:Digest(plugin)
        completion:^(BOOL ok,NSError *error) {
            failure=error;
            complete=YES;
            if(ok) Check(error==nil,@"success has no error");
            else Check(error!=nil,@"failure has clear error");
        }];
    for(int i=0;i<35 && !complete;i++) Pump();
    Check(complete,@"completion returns");
    return failure;
}
int main(void) {
    @autoreleasepool {
        NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *dir=[root stringByAppendingPathComponent:@"Documents/Tweaks"];
        [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        Destination=[dir stringByAppendingPathComponent:@"LCFloatingMenu.dylib"];
        setenv("LC_HOME_PATH",root.UTF8String,1);
        NSData *original=MakePlugin();
        NSMutableData *candidate=[original mutableCopy];
        [candidate appendData:[@"NEW" dataUsingEncoding:NSUTF8StringEncoding]];
        BOOL modernSigner=getenv("ORBIT_SIGNER_MODE") && !strcmp(getenv("ORBIT_SIGNER_MODE"),"modern");
        InstallFixtureSigner(modernSigner);
        Check([LCUtils respondsToSelector:NSSelectorFromString(modernSigner
            ? @"signFilesWithURLs:completionHandler:"
            : @"signFilesWithZSignWithURLs:completionHandler:")],@"fixture exposes exactly the simulated LC signer selector");
        Check(![LCUtils respondsToSelector:NSSelectorFromString(modernSigner
            ? @"signFilesWithZSignWithURLs:completionHandler:"
            : @"signFilesWithURLs:completionHandler:")],@"fixture signer selector matches the simulated LC release");
        [original writeToFile:Destination atomically:YES];
        NSError *error=Install(candidate);
        Check(error==nil,@"sign succeeds");
        Check(checkCodeSignature(Destination.UTF8String),@"signature verified");
        Check(Calls==1,@"one file signed");
        NSData *working=[NSData dataWithContentsOfFile:Destination];
        Check(working.length>original.length,@"installed content differs from old");

        [original writeToFile:Destination atomically:YES];
        SignerSuccess=NO;
        error=Install(candidate);
        Check(error!=nil,@"signer reports failure");
        Check([[NSData dataWithContentsOfFile:Destination] isEqual:original],@"failed signer rolls back exact original");
        SignerSuccess=YES;

        [original writeToFile:Destination atomically:YES];
        VerifySuccess=NO;
        error=Install(candidate);
        Check(error!=nil,@"invalid signature refused");
        Check([[NSData dataWithContentsOfFile:Destination] isEqual:original],@"invalid signature rolls back");
        VerifySuccess=YES;

        HasCert=NO;
        NSUInteger calls=Calls;
        error=Install(candidate);
        Check(error!=nil && Calls==calls && [[NSData dataWithContentsOfFile:Destination] isEqual:original],
              @"missing certificate never replaces");
        HasCert=YES;

        Host=NO;
        error=Install(candidate);
        Check(error!=nil && Calls==calls && [[NSData dataWithContentsOfFile:Destination] isEqual:original],
              @"guest never replaces");
        Host=YES;

        NSFileManager *manager=NSFileManager.defaultManager;
        NSString *global=[dir stringByAppendingPathComponent:@"global/LCFloatingMenu.dylib"];
        NSString *addon=[dir stringByAppendingPathComponent:@"UIAddOns/LCFloatingMenu.dylib"];
        for(NSString *path in @[global,addon]) {
            [manager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                withIntermediateDirectories:YES attributes:nil error:NULL];
            [original writeToFile:path atomically:YES];
            Check(!Install(candidate) && [[NSData dataWithContentsOfFile:path] isEqual:working],
                  [@"fallback updates " stringByAppendingString:path]);
            [original writeToFile:path atomically:YES];
        }
        Check([[NSData dataWithContentsOfFile:Destination] isEqual:original] &&
              [[NSData dataWithContentsOfFile:global] isEqual:original],@"fallback leaves lower priority copies intact");
        [manager removeItemAtPath:global error:NULL];
        [manager removeItemAtPath:Destination error:NULL];
        VerifySuccess=NO;
        error=Install(candidate);
        Check(error.code==16 && [[NSData dataWithContentsOfFile:addon] isEqual:original],
              @"add-on verification failure restores original");
        VerifySuccess=YES;
        Check(!Install(candidate) && [[NSData dataWithContentsOfFile:addon] isEqual:working],
              @"standalone add-on signs in place");
        [original writeToFile:addon atomically:YES];
        NSString *fixture=[NSBundle.mainBundle pathForResource:@"LoadedFixture" ofType:@"dylib"];
        Check([manager copyItemAtPath:fixture toPath:global error:NULL],@"copy loadable fixture");
        void *handle=dlopen(global.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL);
        Check(handle!=NULL,@"dyld loads global fixture");
        Check(!Install(candidate) && [[NSData dataWithContentsOfFile:global] isEqual:working] &&
              [[NSData dataWithContentsOfFile:addon] isEqual:original],@"loaded global wins over add-on");
        if(handle) dlclose(handle);
        NSArray *leftovers=[[manager subpathsOfDirectoryAtPath:dir error:NULL]
            filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *name,NSDictionary *bindings) {
                return [name hasSuffix:@".rollback"] || [name.lastPathComponent hasPrefix:@".lc-sign-"];
            }]];
        Check(leftovers.count==0,@"no rollback artifacts after completed transactions");
        NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
        NSArray<NSString *> *keys=@[@"selected",@"selectedContainer",@"launchAppUrlScheme",@"LCOpenSideStore"];
        NSMutableDictionary<NSString *,id> *saved=[NSMutableDictionary dictionary];
        for(NSString *key in keys) saved[key]=[defaults objectForKey:key]?:NSNull.null;
        [defaults setObject:@"builtinSideStore" forKey:@"selected"];
        [defaults setObject:@"original-container" forKey:@"selectedContainer"];
        [defaults setObject:@"custom-url" forKey:@"launchAppUrlScheme"];
        [defaults setBool:YES forKey:@"LCOpenSideStore"];
        Host=NO;
        NSError *restartError=nil;
        BOOL restarted=[LCOrbitPluginUpdater restartHostAfterSignedUpdate:&restartError];
        Check(!restarted && restartError!=nil && RestartCalls==0,@"guest never starts a host restart");
        Host=YES;
        RestartAccepted=NO;
        restartError=nil;
        restarted=[LCOrbitPluginUpdater restartHostAfterSignedUpdate:&restartError];
        Check(!restarted && restartError!=nil && RestartCalls==1 && RestartTargetSafe,
              @"failed launcher never claims success and receives only host target");
        Check([[defaults stringForKey:@"selected"] isEqualToString:@"builtinSideStore"] &&
              [[defaults stringForKey:@"selectedContainer"] isEqualToString:@"original-container"] &&
              [[defaults stringForKey:@"launchAppUrlScheme"] isEqualToString:@"custom-url"] &&
              [defaults boolForKey:@"LCOpenSideStore"],
              @"launcher rejection restores all previous LC boot flags");
        RestartAccepted=YES;
        restartError=nil;
        restarted=[LCOrbitPluginUpdater restartHostAfterSignedUpdate:&restartError];
        Check(restarted && restartError==nil && RestartCalls==2 && RestartTargetSafe,
              @"verified install may relaunch host through native LC launcher");
        Check([[defaults stringForKey:@"selected"] isEqualToString:@"ui"] &&
              [defaults objectForKey:@"selectedContainer"]==nil &&
              [defaults objectForKey:@"launchAppUrlScheme"]==nil &&
              ![defaults boolForKey:@"LCOpenSideStore"],
              @"accepted restart prepares safe host UI bootstrap");
        for(NSString *key in keys) {
            id prior=saved[key];
            if(prior==NSNull.null) [defaults removeObjectForKey:key];
            else [defaults setObject:prior forKey:key];
        }
        [defaults synchronize];
        [NSFileManager.defaultManager removeItemAtPath:root error:nil];
        NSString *result=[NSString stringWithFormat:@"%lu/%lu assertions passed",(unsigned long)(Assertions-Failures),(unsigned long)Assertions];
        NSString *resultPath=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/PluginAutoSignResult.txt"];
        [[NSString stringWithFormat:@"%lu %lu %@",(unsigned long)Assertions,(unsigned long)Failures,result]
            writeToFile:resultPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        printf("Plugin auto-sign transaction: %lu assertions, %lu failures\n",
               (unsigned long)Assertions,(unsigned long)Failures);
        return Failures?1:0;
    }
}
