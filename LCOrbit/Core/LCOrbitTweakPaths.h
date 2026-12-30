#import <Foundation/Foundation.h>
#import <sys/stat.h>

NS_ASSUME_NONNULL_BEGIN

// LC's TweakLoader layout changed between releases:
//   3.8.11: LC_GLOBAL_TWEAKS_FOLDER points straight at the tweaks root and the
//           loader scans that directory for global tweaks.
//   3.8.18: LC_TWEAKS_FOLDER_ROOT points at the same root, but the loader scans
//           only <root>/global (global tweaks) and <root>/<LCTweakFolder>
//           (an app's selected folder). A dylib left in <root> is NOT loaded.
// So "where global tweaks actually live" is <root>/global on 3.8.18 and <root>
// on 3.8.11. Everything here derives that directory from observable state, so
// both releases keep working without a version number.

static inline BOOL LCOrbitTweakIsDirectory(NSString * _Nullable path) {
    if(path.length==0) return NO;
    struct stat st;
    return lstat(path.fileSystemRepresentation,&st)==0 && S_ISDIR(st.st_mode);
}

static inline BOOL LCOrbitIsModernTweakLayout(NSString * _Nullable root) {
    if(root.length==0) return NO;
    if(LCOrbitTweakIsDirectory([root stringByAppendingPathComponent:@"global"])) return YES;
    // 3.8.18 ships an ObjC-visible LCUITweakHelper; 3.8.11 does not.
    if(NSClassFromString(@"LCUITweakHelper")) return YES;
    if(NSClassFromString(@"LiveContainerSwiftUI.LCAddOn")) return YES;
    return NO;
}

/// Directory the running LC scans for global tweaks.
static inline NSString * _Nullable LCOrbitTweakGlobalDirectory(NSString * _Nullable root) {
    if(root.length==0) return nil;
    if(!LCOrbitIsModernTweakLayout(root)) return root;
    return [root stringByAppendingPathComponent:@"global"];
}

/// Same as above, but also creates <root>/global on 3.8.18 so a write has
/// somewhere to go. Returns nil when the directory cannot be created.
static inline NSString * _Nullable LCOrbitTweakGlobalDirectoryCreating(NSString * _Nullable root) {
    NSString *directory=LCOrbitTweakGlobalDirectory(root);
    if(directory.length==0) return nil;
    if(directory.length && ![directory isEqualToString:root])
        [NSFileManager.defaultManager createDirectoryAtPath:directory
                                withIntermediateDirectories:YES attributes:nil error:nil];
    return directory;
}

NS_ASSUME_NONNULL_END
