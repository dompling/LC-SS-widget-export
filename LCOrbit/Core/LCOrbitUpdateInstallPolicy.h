#import <Foundation/Foundation.h>

static inline NSString *OrbitPackageVersion(NSDictionary *info) {
    for (NSString *key in @[@"CFBundleShortVersionString", @"CFBundleVersion"]) {
        NSString *value = info[key];
        if ([value isKindOfClass:NSString.class] && value.length) return value;
    }
    return nil;
}

static inline NSString *OrbitUniqueTarget(NSArray<NSDictionary *> *apps, NSString *bundle) {
    NSString *target = nil;
    if (!bundle.length) return nil;
    for (NSDictionary *app in apps) {
        if (![app[@"bundleId"] isEqual:bundle]) continue;
        NSString *folder = app[@"folder"];
        if (target || [app[@"isHidden"] boolValue] || [app[@"isLocked"] boolValue] ||
            [app[@"builtin"] boolValue] || ![folder.pathExtension isEqual:@"app"] ||
            [NSFileManager.defaultManager destinationOfSymbolicLinkAtPath:folder error:NULL]) return nil;
        target = folder;
    }
    return target;
}

static inline BOOL OrbitInstallVerified(NSDictionary *package, NSDictionary *installed,
                                        NSNumber *before, NSNumber *after, NSDate *start, NSDate *stamp) {
    return before && after && ![before isEqual:after] && start &&
        [stamp isKindOfClass:NSDate.class] && [stamp compare:start] != NSOrderedAscending &&
        [OrbitPackageVersion(package) isEqual:OrbitPackageVersion(installed)] &&
        [(package[@"CFBundleVersion"] ?: @"") isEqual:(installed[@"CFBundleVersion"] ?: @"")];
}

static inline NSString *OrbitBadgeVersion(NSString *version) {
    NSString *label = [version stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while ([label hasPrefix:@"v"] || [label hasPrefix:@"V"]) label = [label substringFromIndex:1];
    return label.length ? [@"v" stringByAppendingString:label] : @"";
}
