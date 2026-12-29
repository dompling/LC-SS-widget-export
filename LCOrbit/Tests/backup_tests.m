#import "LCOrbitBackupEngine.h"
#import "LCOrbitBackupRestore.h"
#import "LCOrbitHost.h"
#import <assert.h>

@implementation LCOrbitHost
+ (NSUserDefaults *)hostDefaults { return NSUserDefaults.standardUserDefaults; }
+ (BOOL)isHostUI { return YES; }
+ (NSString *)appGroupPath { return nil; }
+ (NSDictionary *)guestInfo { return nil; }
+ (NSString *)guestIdentifier { return @"test"; }
+ (UIWindowScene *)activeScene { return nil; }
+ (BOOL)isSupportedGuest { return NO; }
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSString *root = [@(argv[1]) stringByAppendingPathComponent:@"Documents"];
        NSFileManager *files = NSFileManager.defaultManager;
        assert([files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *source = [root stringByAppendingPathComponent:@"file"];
        NSData *data = [@"sample" dataUsingEncoding:NSUTF8StringEncoding];
        assert([data writeToFile:source atomically:YES]);
        NSURL *archive = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"LCOrbitBackup-test.zip"]];
        NSDictionary *roots = @{@"documents":root};
        assert(!LCOrbitBackupAllowed(@"documents/LCOrbitBackup-old.zip"));
        NSDictionary *result = [LCOrbitBackupEngine createArchiveAtURL:archive roots:roots progress:nil error:NULL];
        assert([result[@"files"] integerValue] == 1);
        NSData *saved = [NSData dataWithContentsOfURL:archive];
        assert(saved.length);
        assert(![LCOrbitBackupEngine createArchiveAtURL:archive roots:roots progress:nil error:NULL]);
        assert([saved isEqual:[NSData dataWithContentsOfURL:archive]]);
        NSDictionary *catalog = [LCOrbitBackupEngine restoreCatalogAtURL:archive error:NULL];
        NSSet *selection = [NSSet setWithArray:[catalog[@"paths"] allKeys]];
        assert(selection.count == 1);
        NSString *other = [root stringByAppendingPathComponent:@"other"];
        assert([data writeToFile:other atomically:YES]);
        assert(![LCOrbitBackupEngine mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:YES progress:nil error:NULL]);
        assert([files fileExistsAtPath:other]);
        assert([files removeItemAtPath:source error:NULL]);
        assert([LCOrbitBackupEngine mergeArchiveAtURL:archive roots:roots catalog:catalog selection:selection mirror:NO progress:nil error:NULL]);
        assert([data isEqual:[NSData dataWithContentsOfFile:source]]);
        puts("Backup tests PASS");
    }
}
