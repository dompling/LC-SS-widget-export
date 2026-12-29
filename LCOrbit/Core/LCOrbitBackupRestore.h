#import "LCOrbitBackupZip.h"

BOOL LCOrbitBackupAllowed(NSString *path);
NSString *LCOrbitBackupRootKey(NSString *root);
NSDictionary *LCOrbitBackupGroups(LCOrbitBackupZipReader *reader);
BOOL LCOrbitBackupInstall(LCOrbitBackupZipReader *reader, LCOrbitBackupZipEntry *entry,
                          NSString *root, NSString *digest, BOOL preflight);
