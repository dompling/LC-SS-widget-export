#import "LCOrbitBackupZip.h"

BOOL LCOrbitBackupAllowed(NSString *path);
NSDictionary *LCOrbitBackupGroups(LCOrbitBackupZipReader *reader);
BOOL LCOrbitBackupInstall(LCOrbitBackupZipReader *reader, LCOrbitBackupZipEntry *entry,
                          NSString *root, NSString *digest, BOOL preflight);
