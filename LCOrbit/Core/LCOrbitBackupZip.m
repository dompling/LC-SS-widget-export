#import "LCOrbitBackupZip.h"
#import <CommonCrypto/CommonDigest.h>
#include <zlib.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>

static NSString *FinishDigest(CC_SHA256_CTX *context) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, context);
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger index = 0; index < sizeof(digest); index++) [hex appendFormat:@"%02x", digest[index]];
    return hex;
}

static void LCOrbitBackupZipPut16(NSMutableData *d, uint16_t v) { uint8_t b[2] = {v, v >> 8}; [d appendBytes:b length:2]; }
static void LCOrbitBackupZipPut32(NSMutableData *d, uint32_t v) { uint8_t b[4] = {v, v >> 8, v >> 16, v >> 24}; [d appendBytes:b length:4]; }
static void LCOrbitBackupZipPut64(NSMutableData *d, uint64_t v) { for (int i = 0; i < 8; i++) { uint8_t b = v >> (8 * i); [d appendBytes:&b length:1]; } }
static uint16_t LCOrbitBackupZipGet16(const uint8_t *p) { return p[0] | (p[1] << 8); }
static uint32_t LCOrbitBackupZipGet32(const uint8_t *p) { return p[0] | (p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint64_t LCOrbitBackupZipGet64(const uint8_t *p) { uint64_t v = 0; for (int i = 7; i >= 0; i--) v = (v << 8) | p[i]; return v; }
static uint16_t LCOrbitBackupZipDosTime(time_t t) { struct tm tmv; localtime_r(&t, &tmv);
    return (uint16_t)((tmv.tm_hour << 11) | (tmv.tm_min << 5) | (tmv.tm_sec / 2)); }
static uint16_t LCOrbitBackupZipDosDate(time_t t) { struct tm tmv; localtime_r(&t, &tmv);
    int y = tmv.tm_year + 1900; if (y < 1980) y = 1980; if (y > 2107) y = 2107;
    return (uint16_t)(((y - 1980) << 9) | ((tmv.tm_mon + 1) << 5) | tmv.tm_mday); }

static BOOL LCOrbitBackupZipShouldStore(NSString *name, unsigned long long size) {
    if (size < 4096) return YES;
    static NSSet *exts; static dispatch_once_t once;
    dispatch_once(&once, ^{ exts = [NSSet setWithArray:@[@"ipa",@"zip",@"png",@"jpg",@"jpeg",@"webp",
        @"mp4",@"m4v",@"mov",@"webm",@"mkv",@"avi",@"flv",@"wmv",@"m4a",@"mp3",@"aac",@"ogg",@"opus",@"flac",
        @"gz",@"tgz",@"bz2",@"xz",@"7z",@"rar",@"heic",@"heif",@"avif",@"gif",@"dylib",@"a",@"car",@"mom",
        @"nib",@"stringsdict",@"woff",@"woff2",@"pdf",@"epub",@"docx",@"xlsx",@"pptx",@"odt",@"apk",@"deb",
        @"dmg",@"iso",@"metallib",@"ktx",@"pvr",@"astc"]]; });
    return [exts containsObject:name.pathExtension.lowercaseString];
}

static BOOL LCOrbitBackupZipMagicIsCompressed(const uint8_t *b, size_t n) {
    if (n < 12) return NO;
    if (!memcmp(b, "\x89PNG\r\n\x1a\n", 8)) return YES;
    if (!memcmp(b, "\xff\xd8\xff", 3)) return YES;
    if (!memcmp(b, "GIF8", 4)) return YES;
    if (!memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WEBP", 4)) return YES;
    if (!memcmp(b + 4, "ftyp", 4)) return YES;
    if (!memcmp(b, "PK\x03\x04", 4)) return YES;
    if (!memcmp(b, "\x1f\x8b", 2)) return YES;
    if (!memcmp(b, "%PDF", 4)) return YES;
    if (!memcmp(b, "ID3", 3) || !memcmp(b, "fLaC", 4) || !memcmp(b, "OggS", 4)) return YES;
    if (!memcmp(b, "7z\xbc\xaf\x27\x1c", 6)) return YES;
    if (!memcmp(b, "Rar!", 4)) return YES;
    if (!memcmp(b, "\xfd" "7zXZ", 5)) return YES;
    if (!memcmp(b, "BZh", 3)) return YES;
    return NO;
}

static int LCOrbitBackupZipDeflateLevel(void) { return 2; }

@implementation LCOrbitBackupZipEntry @end

@implementation LCOrbitBackupZipWriter
- (instancetype)initWithPath:(NSString*)path {
    if ((self = [super init])) {
        _fd = open(path.fileSystemRepresentation, O_CREAT | O_EXCL | O_WRONLY, 0600);
        _entries = [NSMutableArray array];
        if (_fd < 0) return nil;
    }
    return self;
}
- (BOOL)writeData:(NSData*)data {
    const uint8_t *b = data.bytes; NSUInteger left = data.length;
    while (left) { ssize_t w = write(_fd, b, left);
        if (w <= 0) { if (errno == EINTR) continue; return NO; }
        b += w; left -= (NSUInteger)w; _offset += (unsigned long long)w; }
    return YES;
}
- (BOOL)beginEntry:(NSString*)name method:(uint16_t)method mode:(uint32_t)mode mtime:(time_t)mtime {
    LCOrbitBackupZipEntry *e = [LCOrbitBackupZipEntry new];
    e.name = name; e.method = method; e.mode = mode; e.mtime = mtime; e.offset = _offset;
    NSData *nb = [name dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *h = [NSMutableData data];
    LCOrbitBackupZipPut32(h, 0x04034b50); LCOrbitBackupZipPut16(h, 45);
    LCOrbitBackupZipPut16(h, 0x0808);
    LCOrbitBackupZipPut16(h, method);
    LCOrbitBackupZipPut16(h, LCOrbitBackupZipDosTime(mtime)); LCOrbitBackupZipPut16(h, LCOrbitBackupZipDosDate(mtime));
    LCOrbitBackupZipPut32(h, 0); LCOrbitBackupZipPut32(h, 0xffffffff); LCOrbitBackupZipPut32(h, 0xffffffff);
    LCOrbitBackupZipPut16(h, (uint16_t)nb.length); LCOrbitBackupZipPut16(h, 20);
    [h appendData:nb];
    LCOrbitBackupZipPut16(h, 0x0001); LCOrbitBackupZipPut16(h, 16); LCOrbitBackupZipPut64(h, 0); LCOrbitBackupZipPut64(h, 0);
    if (![self writeData:h]) return NO;
    [_entries addObject:e];
    return YES;
}
- (BOOL)endEntry:(LCOrbitBackupZipEntry*)e crc:(uint32_t)crc comp:(unsigned long long)comp size:(unsigned long long)size {
    e.crc = crc; e.compSize = comp; e.size = size;
    NSMutableData *d = [NSMutableData data];
    LCOrbitBackupZipPut32(d, 0x08074b50); LCOrbitBackupZipPut32(d, crc);
    LCOrbitBackupZipPut64(d, comp); LCOrbitBackupZipPut64(d, size);
    return [self writeData:d];
}
- (BOOL)rollbackEntry:(LCOrbitBackupZipEntry*)e {
    if (ftruncate(_fd, e.offset) || lseek(_fd, e.offset, SEEK_SET) < 0) { [self abort]; return NO; }
    _offset = e.offset;
    [_entries removeObject:e];
    return YES;
}
- (BOOL)addData:(NSData*)data name:(NSString*)name mode:(uint32_t)mode {
    uint16_t method = LCOrbitBackupZipShouldStore(name, data.length) ? 0 : 8;
    if (![self beginEntry:name method:method mode:mode mtime:time(NULL)]) return NO;
    LCOrbitBackupZipEntry *e = _entries.lastObject;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    CC_SHA256_Update(&context, data.bytes, (CC_LONG)data.length);
    e.digest = FinishDigest(&context);
    unsigned long long comp = 0;
    uint32_t crc = (uint32_t)crc32(crc32(0, NULL, 0), data.bytes, (uInt)data.length);
    if (method == 0) {
        if (![self writeData:data]) { [self rollbackEntry:e]; return NO; }
        comp = data.length;
    } else {
        z_stream zs = {0};
        if (deflateInit2(&zs, LCOrbitBackupZipDeflateLevel(), Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) { [self rollbackEntry:e]; return NO; }
        zs.next_in = (Bytef*)data.bytes; zs.avail_in = (uInt)data.length;
        uint8_t out[65536]; int rc;
        do { zs.next_out = out; zs.avail_out = sizeof(out);
            rc = deflate(&zs, Z_FINISH);
            NSUInteger have = sizeof(out) - zs.avail_out;
            if (have && ![self writeData:[NSData dataWithBytesNoCopy:out length:have freeWhenDone:NO]]) rc = Z_STREAM_ERROR;
            comp += have;
        } while (rc == Z_OK);
        deflateEnd(&zs);
        if (rc != Z_STREAM_END) { [self rollbackEntry:e]; return NO; }
    }
    return [self endEntry:e crc:crc comp:comp size:data.length];
}
- (BOOL)addFile:(NSString*)src name:(NSString*)name mode:(uint32_t)mode mtime:(time_t)mtime
        progress:(void(^)(unsigned long long))progress stage:(NSString**)stageOut err:(int*)errOut {
    int in = open(src.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK);
    if (in < 0) { if (stageOut) *stageOut = @"open"; if (errOut) *errOut = errno; return NO; }
    struct stat st;
    struct stat output;
    if (fstat(in, &st) || !S_ISREG(st.st_mode) || fstat(_fd, &output) ||
        (output.st_dev == st.st_dev && output.st_ino == st.st_ino)) { close(in); return NO; }
    struct stat stBefore = st;
    uint8_t *buf = malloc(1024 * 1024);

    if (!buf) { close(in); return NO; }
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    ssize_t first;
    do { first = read(in, buf, 1024 * 1024); } while (first < 0 && errno == EINTR);
    if (first < 0) {
        if (stageOut) *stageOut = @"read"; if (errOut) *errOut = errno;
        free(buf); close(in); return NO;
    }
    uint16_t method = (LCOrbitBackupZipShouldStore(name, (unsigned long long)st.st_size) ||
        LCOrbitBackupZipMagicIsCompressed(buf, (size_t)first)) ? 0 : 8;
    if (![self beginEntry:name method:method mode:mode mtime:mtime]) {
        if (stageOut) *stageOut = @"zip-write"; if (errOut) *errOut = errno ?: EIO;
        free(buf); close(in); return NO;
    }
    LCOrbitBackupZipEntry *e = _entries.lastObject;
    unsigned long long comp = 0, size = 0;
    uint32_t crc = (uint32_t)crc32(0, NULL, 0);
    BOOL ok = YES; NSString *stage = nil; int err = 0;
    z_stream zs = {0};
    if (method == 8 && deflateInit2(&zs, LCOrbitBackupZipDeflateLevel(), Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) ok = NO, stage = @"deflate", err = ENOMEM;
    ssize_t pending = first;
    while (ok) {
        ssize_t n = pending;
        if (n < 0) {
            n = read(in, buf, 1024 * 1024);
            if (n < 0) { if (errno == EINTR) continue; ok = NO; stage = @"read"; err = errno; break; }
        }
        pending = -1;
        if (n == 0) break;
        crc = (uint32_t)crc32(crc, buf, (uInt)n);
        CC_SHA256_Update(&context, buf, (CC_LONG)n);
        size += (unsigned long long)n;
        if (method == 0) {
            if (![self writeData:[NSData dataWithBytesNoCopy:buf length:(NSUInteger)n freeWhenDone:NO]])
                { ok = NO; stage = @"zip-write"; err = errno ?: EIO; break; }
            comp += (unsigned long long)n;
        } else {
            zs.next_in = buf; zs.avail_in = (uInt)n;
            while (zs.avail_in > 0) {
                uint8_t out[262144]; zs.next_out = out; zs.avail_out = sizeof(out);
                if (deflate(&zs, Z_NO_FLUSH) != Z_OK) { ok = NO; stage = @"deflate"; err = EIO; break; }
                NSUInteger have = sizeof(out) - zs.avail_out;
                if (have && ![self writeData:[NSData dataWithBytesNoCopy:out length:have freeWhenDone:NO]])
                    { ok = NO; stage = @"zip-write"; err = errno ?: EIO; break; }
                comp += have;
            }
            if (!ok) break;
        }
        if (progress) progress(size);
    }
    if (ok && method == 8) {
        int rc;
        do { uint8_t out[262144]; zs.next_out = out; zs.avail_out = sizeof(out);
            rc = deflate(&zs, Z_FINISH);
            NSUInteger have = sizeof(out) - zs.avail_out;
            if (have && ![self writeData:[NSData dataWithBytesNoCopy:out length:have freeWhenDone:NO]]) rc = Z_STREAM_ERROR;
            comp += have;
        } while (rc == Z_OK);
        if (rc != Z_STREAM_END) { ok = NO; stage = @"deflate"; err = err ?: EIO; }
    }
    if (method == 8) deflateEnd(&zs);

    if (ok) {
        struct stat stAfter, stPath;
        BOOL changed = fstat(in, &stAfter) != 0 ||
            stAfter.st_size != stBefore.st_size ||
            stAfter.st_mtimespec.tv_sec != stBefore.st_mtimespec.tv_sec ||
            stAfter.st_mtimespec.tv_nsec != stBefore.st_mtimespec.tv_nsec ||
            size != (unsigned long long)stBefore.st_size ||
            lstat(src.fileSystemRepresentation, &stPath) != 0 ||
            stPath.st_ino != stBefore.st_ino || stPath.st_dev != stBefore.st_dev;
        if (changed) { ok = NO; stage = @"changed"; err = EAGAIN; }
    }
    free(buf); close(in);
    if (!ok) {
        [self rollbackEntry:e];
        if (stageOut) *stageOut = stage; if (errOut) *errOut = err;
        return NO;
    }
    e.digest = FinishDigest(&context);
    if (![self endEntry:e crc:crc comp:comp size:size]) {
        [self rollbackEntry:e];
        if (stageOut) *stageOut = @"zip-write"; if (errOut) *errOut = errno ?: EIO;
        return NO;
    }
    return YES;
}
- (BOOL)finish {
    unsigned long long cdStart = _offset;
    for (LCOrbitBackupZipEntry *e in _entries) {
        NSData *nb = [e.name dataUsingEncoding:NSUTF8StringEncoding];
        NSMutableData *h = [NSMutableData data];
        LCOrbitBackupZipPut32(h, 0x02014b50); LCOrbitBackupZipPut16(h, (3 << 8) | 45); LCOrbitBackupZipPut16(h, 45);
        LCOrbitBackupZipPut16(h, 0x0808); LCOrbitBackupZipPut16(h, e.method);
        LCOrbitBackupZipPut16(h, LCOrbitBackupZipDosTime(e.mtime)); LCOrbitBackupZipPut16(h, LCOrbitBackupZipDosDate(e.mtime));
        LCOrbitBackupZipPut32(h, e.crc);
        LCOrbitBackupZipPut32(h, e.compSize > 0xfffffffe ? 0xffffffff : (uint32_t)e.compSize);
        LCOrbitBackupZipPut32(h, e.size > 0xfffffffe ? 0xffffffff : (uint32_t)e.size);
        LCOrbitBackupZipPut16(h, (uint16_t)nb.length);

        int n64 = (e.size > 0xfffffffe) + (e.compSize > 0xfffffffe) + (e.offset > 0xfffffffe);
        LCOrbitBackupZipPut16(h, n64 ? (uint16_t)(4 + 8 * n64) : 0);
        LCOrbitBackupZipPut16(h, 0); LCOrbitBackupZipPut16(h, 0); LCOrbitBackupZipPut16(h, 0);
        LCOrbitBackupZipPut32(h, e.mode << 16);
        LCOrbitBackupZipPut32(h, e.offset > 0xfffffffe ? 0xffffffff : (uint32_t)e.offset);
        [h appendData:nb];
        if (n64) { LCOrbitBackupZipPut16(h, 0x0001); LCOrbitBackupZipPut16(h, (uint16_t)(8 * n64));
            if (e.size > 0xfffffffe) LCOrbitBackupZipPut64(h, e.size);
            if (e.compSize > 0xfffffffe) LCOrbitBackupZipPut64(h, e.compSize);
            if (e.offset > 0xfffffffe) LCOrbitBackupZipPut64(h, e.offset); }
        if (![self writeData:h]) return NO;
    }
    unsigned long long cdSize = _offset - cdStart;
    unsigned long long count = _entries.count;
    BOOL need64 = count > 0xfffe || cdStart > 0xfffffffe || cdSize > 0xfffffffe;
    if (need64) {
        unsigned long long z64 = _offset;
        NSMutableData *h = [NSMutableData data];
        LCOrbitBackupZipPut32(h, 0x06064b50); LCOrbitBackupZipPut64(h, 44);
        LCOrbitBackupZipPut16(h, (3 << 8) | 45); LCOrbitBackupZipPut16(h, 45);
        LCOrbitBackupZipPut32(h, 0); LCOrbitBackupZipPut32(h, 0);
        LCOrbitBackupZipPut64(h, count); LCOrbitBackupZipPut64(h, count);
        LCOrbitBackupZipPut64(h, cdSize); LCOrbitBackupZipPut64(h, cdStart);
        if (![self writeData:h]) return NO;
        NSMutableData *loc = [NSMutableData data];
        LCOrbitBackupZipPut32(loc, 0x07064b50); LCOrbitBackupZipPut32(loc, 0);
        LCOrbitBackupZipPut64(loc, z64); LCOrbitBackupZipPut32(loc, 1);
        if (![self writeData:loc]) return NO;
    }
    NSMutableData *h = [NSMutableData data];
    LCOrbitBackupZipPut32(h, 0x06054b50); LCOrbitBackupZipPut16(h, 0); LCOrbitBackupZipPut16(h, 0);
    LCOrbitBackupZipPut16(h, count > 0xfffe ? 0xffff : (uint16_t)count);
    LCOrbitBackupZipPut16(h, count > 0xfffe ? 0xffff : (uint16_t)count);
    LCOrbitBackupZipPut32(h, cdSize > 0xfffffffe ? 0xffffffff : (uint32_t)cdSize);
    LCOrbitBackupZipPut32(h, cdStart > 0xfffffffe ? 0xffffffff : (uint32_t)cdStart);
    LCOrbitBackupZipPut16(h, 0);
    if (![self writeData:h]) return NO;
    BOOL ok = fsync(_fd) == 0;
    ok = close(_fd) == 0 && ok; _fd = -1;
    return ok;
}
- (void)abort { if (_fd >= 0) close(_fd); _fd = -1; }
@end

@implementation LCOrbitBackupZipReader
+ (instancetype)readerWithPath:(NSString*)path {
    if (!path.length) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat st; if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 22) { close(fd); return nil; }
    unsigned long long fsize = (unsigned long long)st.st_size;
    unsigned long long tailLen = MIN(fsize, 65557ULL);
    uint8_t *tail = malloc((size_t)tailLen);
    if (!tail || pread(fd, tail, tailLen, fsize - tailLen) != (ssize_t)tailLen) { free(tail); close(fd); return nil; }
    long long eocd = -1;
    for (long long i = (long long)tailLen - 22; i >= 0; i--)
        if (LCOrbitBackupZipGet32(tail + i) == 0x06054b50) { eocd = i; break; }
    if (eocd < 0) { free(tail); close(fd); return nil; }
    const uint8_t *e = tail + eocd;
    unsigned long long count = LCOrbitBackupZipGet16(e + 10);
    unsigned long long cdSize = LCOrbitBackupZipGet32(e + 12);
    unsigned long long cdOff = LCOrbitBackupZipGet32(e + 16);
    if (count == 0xffff || cdSize == 0xffffffff || cdOff == 0xffffffff) {

        unsigned long long eocdAbs = fsize - tailLen + (unsigned long long)eocd;
        if (eocdAbs < 20) { free(tail); close(fd); return nil; }
        uint8_t loc[20]; if (pread(fd, loc, 20, eocdAbs - 20) != 20) { free(tail); close(fd); return nil; }
        if (LCOrbitBackupZipGet32(loc) != 0x07064b50) { free(tail); close(fd); return nil; }
        unsigned long long z64off = LCOrbitBackupZipGet64(loc + 8);
        uint8_t z[56]; if (z64off > fsize || pread(fd, z, 56, z64off) != 56) { free(tail); close(fd); return nil; }
        if (LCOrbitBackupZipGet32(z) != 0x06064b50) { free(tail); close(fd); return nil; }
        count = LCOrbitBackupZipGet64(z + 32); cdSize = LCOrbitBackupZipGet64(z + 40); cdOff = LCOrbitBackupZipGet64(z + 48);
    }
    free(tail);
    if (count > 500000 || cdSize > 96*1024*1024 || cdOff > fsize || cdSize > fsize - cdOff) { close(fd); return nil; }
    uint8_t *cd = malloc((size_t)MAX(cdSize, 1));
    if (!cd || pread(fd, cd, (size_t)cdSize, (off_t)cdOff) != (ssize_t)cdSize) { free(cd); close(fd); return nil; }
    close(fd);
    NSMutableArray *entries = [NSMutableArray array];
    unsigned long long pos = 0;
    for (unsigned long long i = 0; i < count; i++) {
        if (pos + 46 > cdSize || LCOrbitBackupZipGet32(cd + pos) != 0x02014b50) { free(cd); return nil; }
        const uint8_t *c = cd + pos;
        LCOrbitBackupZipEntry *en = [LCOrbitBackupZipEntry new];
        en.method = LCOrbitBackupZipGet16(c + 10);
        en.crc = LCOrbitBackupZipGet32(c + 16);
        en.compSize = LCOrbitBackupZipGet32(c + 20);
        en.size = LCOrbitBackupZipGet32(c + 24);
        uint16_t nlen = LCOrbitBackupZipGet16(c + 28), xlen = LCOrbitBackupZipGet16(c + 30), clen = LCOrbitBackupZipGet16(c + 32);
        en.mode = LCOrbitBackupZipGet32(c + 38) >> 16;
        en.offset = LCOrbitBackupZipGet32(c + 42);
        if (pos + 46 + nlen + xlen + clen > cdSize) { free(cd); return nil; }
        en.name = [[NSString alloc] initWithBytes:c + 46 length:nlen encoding:NSUTF8StringEncoding];
        if (!en.name) { free(cd); return nil; }

        const uint8_t *x = c + 46 + nlen; unsigned long long xpos = 0;
        while (xpos + 4 <= xlen) {
            uint16_t tag = LCOrbitBackupZipGet16(x + xpos), len = LCOrbitBackupZipGet16(x + xpos + 2);
            if (len > xlen - xpos - 4) { free(cd); return nil; }
            if (tag == 0x0001) {
                NSUInteger required = 8 * ((en.size == UINT32_MAX) + (en.compSize == UINT32_MAX) + (en.offset == UINT32_MAX));
                if (len < required) { free(cd); return nil; }
                const uint8_t *v = x + xpos + 4; unsigned long long vp = 0;
                if (len == 24) {
                    en.size = LCOrbitBackupZipGet64(v); en.compSize = LCOrbitBackupZipGet64(v + 8);
                    en.offset = LCOrbitBackupZipGet64(v + 16);
                } else {
                    if (en.size == 0xffffffff) { en.size = LCOrbitBackupZipGet64(v + vp); vp += 8; }
                    if (en.compSize == 0xffffffff) { en.compSize = LCOrbitBackupZipGet64(v + vp); vp += 8; }
                    if (en.offset == 0xffffffff) { en.offset = LCOrbitBackupZipGet64(v + vp); vp += 8; }
                }
            }
            xpos += 4 + len;
        }
        if (en.offset > cdOff || en.compSize > cdOff - en.offset ||
            (en.method != 0 && en.method != 8) || (LCOrbitBackupZipGet16(c + 8) & 1)) { free(cd); return nil; }
        struct tm tmv = {0};
        uint16_t dt = LCOrbitBackupZipGet16(c + 14), dtime = LCOrbitBackupZipGet16(c + 12);
        tmv.tm_year = ((dt >> 9) & 0x7f) + 80; tmv.tm_mon = ((dt >> 5) & 0xf) - 1; tmv.tm_mday = dt & 0x1f;
        tmv.tm_hour = dtime >> 11; tmv.tm_min = (dtime >> 5) & 0x3f; tmv.tm_sec = (dtime & 0x1f) * 2;
        en.mtime = mktime(&tmv);
        [entries addObject:en];
        pos += 46 + nlen + xlen + clen;
    }
    free(cd);
    LCOrbitBackupZipReader *r = [LCOrbitBackupZipReader new];
    r.path = path; r.entries = entries;
    return r;
}
- (LCOrbitBackupZipEntry*)entryNamed:(NSString*)name {
    for (LCOrbitBackupZipEntry *e in _entries) if ([e.name isEqual:name]) return e;
    return nil;
}

- (NSString *)readEntry:(LCOrbitBackupZipEntry *)entry output:(int)output buffer:(NSMutableData *)buffer {
    if (!entry) return nil;
    int input = open(_path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (input < 0) return nil;
    uint8_t header[30];
    NSData *name = [entry.name dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *localName = [NSMutableData dataWithLength:name.length];
    BOOL valid = pread(input, header, sizeof(header), entry.offset) == sizeof(header) &&
        LCOrbitBackupZipGet32(header) == 0x04034b50 && LCOrbitBackupZipGet16(header+8) == entry.method &&
        LCOrbitBackupZipGet16(header+26) == name.length &&
        pread(input, localName.mutableBytes, name.length, entry.offset+30) == (ssize_t)name.length &&
        [name isEqual:localName] &&
        lseek(input, entry.offset+30+name.length+LCOrbitBackupZipGet16(header+28), SEEK_SET) >= 0;
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    __block unsigned long long produced = 0;
    __block uint32_t crc = 0;
    CC_SHA256_CTX *digest = &context;
    BOOL (^consume)(uint8_t *, NSUInteger) = ^BOOL(uint8_t *bytes, NSUInteger length) {
        if (length > entry.size-produced) return NO;
        produced += length;
        if (self.readProgress) self.readProgress(produced);
        crc = (uint32_t)crc32(crc, bytes, (uInt)length);
        CC_SHA256_Update(digest, bytes, (CC_LONG)length);
        [buffer appendBytes:bytes length:length];
        while (output >= 0 && length) {
            ssize_t written = write(output, bytes, length);
            if (written < 0 && errno == EINTR) continue;
            if (written <= 0) return NO;
            bytes += written;
            length -= written;
        }
        return YES;
    };
    z_stream stream = {0};
    BOOL compressed = entry.method == 8;
    BOOL initialized = compressed && inflateInit2(&stream, -15) == Z_OK;
    BOOL ended = !compressed;
    uint8_t *chunk = malloc(131072);
    valid = valid && chunk && (!compressed || initialized);
    unsigned long long left = entry.compSize;
    while (valid && left) {
        ssize_t count = read(input, chunk, MIN(left, 65536));
        if (count <= 0) { valid = NO; break; }
        left -= count;
        if (!compressed) { valid = consume(chunk, count); continue; }
        stream.next_in = chunk;
        stream.avail_in = (uInt)count;
        do {
            stream.next_out = chunk+65536;
            stream.avail_out = 65536;
            int result = inflate(&stream, Z_NO_FLUSH);
            if (result == Z_BUF_ERROR && !stream.avail_in && left) break;
            valid = (result == Z_OK || result == Z_STREAM_END) && consume(chunk+65536, 65536-stream.avail_out);
            if (result == Z_STREAM_END) {
                ended = YES;
                valid = valid && !stream.avail_in && !left;
                break;
            }
        } while (valid && (stream.avail_in || !stream.avail_out));
    }
    if (initialized) inflateEnd(&stream);
    free(chunk);
    close(input);
    return valid && ended && produced == entry.size && crc == entry.crc ? FinishDigest(&context) : nil;
}

- (NSString *)digestForEntry:(LCOrbitBackupZipEntry *)entry toFd:(int)output {
    return [self readEntry:entry output:output buffer:nil];
}

- (NSData *)dataForEntry:(LCOrbitBackupZipEntry *)entry maxSize:(unsigned long long)max {
    if (!entry || entry.size > max) return nil;
    NSMutableData *data = [NSMutableData data];
    return [self readEntry:entry output:-1 buffer:data] ? data : nil;
}
@end
