//
//  RDZIPArchive.m
//  ReadiumOC
//

#import "RDZIPArchive.h"
#import "RDError.h"
#import <zlib.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>

#define RD_ZIP_EOCD_SIGNATURE 0x06054b50
#define RD_ZIP64_EOCD_LOCATOR_SIGNATURE 0x07064b50
#define RD_ZIP64_EOCD_SIGNATURE 0x06064b50
#define RD_ZIP_CENTRAL_SIGNATURE 0x02014b50
#define RD_ZIP_LOCAL_SIGNATURE 0x04034b50

static inline uint16_t RDReadUInt16(const uint8_t *p) {
    return (uint16_t)(p[0] | (p[1] << 8));
}

static inline uint32_t RDReadUInt32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline uint64_t RDReadUInt64(const uint8_t *p) {
    return (uint64_t)RDReadUInt32(p) | ((uint64_t)RDReadUInt32(p + 4) << 32);
}

@interface RDZIPEntry ()
@property (nonatomic, readwrite, copy) NSString *path;
@property (nonatomic, readwrite) uint16_t compressionMethod;
@property (nonatomic, readwrite) uint16_t flags;
@property (nonatomic, readwrite) uint64_t compressedSize;
@property (nonatomic, readwrite) uint64_t uncompressedSize;
@property (nonatomic, readwrite) uint32_t crc32;
@property (nonatomic, readwrite) uint64_t localHeaderOffset;
/// Offset of the entry data, resolved lazily from the local header (0 = unresolved).
@property (nonatomic, readwrite) uint64_t dataOffset;
@end

@implementation RDZIPEntry

- (BOOL)isDirectory {
    return [self.path hasSuffix:@"/"];
}

- (BOOL)isCompressed {
    return self.compressionMethod != 0;
}

- (BOOL)isEncrypted {
    return (self.flags & 0x1) != 0;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<RDZIPEntry %@ (%llu bytes)>", self.path, self.uncompressedSize];
}

@end

@implementation RDZIPArchive {
    int _fd;
    unsigned long long _fileSize;
    NSDictionary<NSString *, RDZIPEntry *> *_entriesByPath;
    NSLock *_lock;
    // Cache of the last fully inflated entry, to speed up sequential range reads.
    RDZIPEntry *_cachedEntry;
    NSData *_cachedData;
}

+ (BOOL)isZIPFileAtURL:(NSURL *)url {
    int fd = open(url.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        return NO;
    }
    uint8_t sig[4] = {0};
    ssize_t n = pread(fd, sig, 4, 0);
    close(fd);
    return n == 4 && (RDReadUInt32(sig) == RD_ZIP_LOCAL_SIGNATURE || RDReadUInt32(sig) == RD_ZIP_EOCD_SIGNATURE);
}

+ (instancetype)archiveWithURL:(NSURL *)url error:(NSError **)error {
    RDZIPArchive *archive = [[self alloc] initWithURL:url];
    if (![archive open:error]) {
        return nil;
    }
    return archive;
}

- (instancetype)initWithURL:(NSURL *)url {
    if ((self = [super init])) {
        _fileURL = url;
        _fd = -1;
        _lock = [[NSLock alloc] init];
    }
    return self;
}

- (void)dealloc {
    if (_fd >= 0) {
        close(_fd);
    }
}

- (BOOL)readBytes:(void *)buffer length:(size_t)length offset:(uint64_t)offset {
    size_t total = 0;
    while (total < length) {
        ssize_t n = pread(_fd, (uint8_t *)buffer + total, length - total, (off_t)(offset + total));
        if (n <= 0) {
            return NO;
        }
        total += (size_t)n;
    }
    return YES;
}

- (BOOL)open:(NSError **)error {
    _fd = open(self.fileURL.fileSystemRepresentation, O_RDONLY);
    if (_fd < 0) {
        RDSetError(error, RDMakeError(RDErrorNotFound, [NSString stringWithFormat:@"Unable to open %@", self.fileURL.lastPathComponent]));
        return NO;
    }
    struct stat st;
    if (fstat(_fd, &st) != 0) {
        RDSetError(error, RDMakeError(RDErrorIO, @"Unable to stat the archive"));
        return NO;
    }
    _fileSize = (unsigned long long)st.st_size;
    if (_fileSize < 22) {
        RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, @"Not a ZIP archive"));
        return NO;
    }

    // Locates the End Of Central Directory record.
    uint64_t tailLength = MIN(_fileSize, (unsigned long long)(0xFFFF + 22));
    uint64_t tailOffset = _fileSize - tailLength;
    NSMutableData *tail = [NSMutableData dataWithLength:(NSUInteger)tailLength];
    if (![self readBytes:tail.mutableBytes length:(size_t)tailLength offset:tailOffset]) {
        RDSetError(error, RDMakeError(RDErrorIO, @"Unable to read the archive"));
        return NO;
    }
    const uint8_t *bytes = tail.bytes;
    int64_t eocdIndex = -1;
    for (int64_t i = (int64_t)tailLength - 22; i >= 0; i--) {
        if (RDReadUInt32(bytes + i) == RD_ZIP_EOCD_SIGNATURE) {
            eocdIndex = i;
            break;
        }
    }
    if (eocdIndex < 0) {
        RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, @"Not a ZIP archive (missing central directory)"));
        return NO;
    }
    const uint8_t *eocd = bytes + eocdIndex;
    uint64_t entryCount = RDReadUInt16(eocd + 10);
    uint64_t cdSize = RDReadUInt32(eocd + 12);
    uint64_t cdOffset = RDReadUInt32(eocd + 16);

    // ZIP64
    if (entryCount == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
        uint64_t eocdAbsolute = tailOffset + (uint64_t)eocdIndex;
        if (eocdAbsolute >= 20) {
            uint8_t locator[20];
            if ([self readBytes:locator length:20 offset:eocdAbsolute - 20] && RDReadUInt32(locator) == RD_ZIP64_EOCD_LOCATOR_SIGNATURE) {
                uint64_t zip64Offset = RDReadUInt64(locator + 8);
                uint8_t record[56];
                if ([self readBytes:record length:56 offset:zip64Offset] && RDReadUInt32(record) == RD_ZIP64_EOCD_SIGNATURE) {
                    entryCount = RDReadUInt64(record + 32);
                    cdSize = RDReadUInt64(record + 40);
                    cdOffset = RDReadUInt64(record + 48);
                }
            }
        }
    }

    if (cdOffset + cdSize > _fileSize) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Corrupted ZIP archive"));
        return NO;
    }

    NSMutableData *cd = [NSMutableData dataWithLength:(NSUInteger)cdSize];
    if (![self readBytes:cd.mutableBytes length:(size_t)cdSize offset:cdOffset]) {
        RDSetError(error, RDMakeError(RDErrorIO, @"Unable to read the central directory"));
        return NO;
    }

    NSMutableArray *entries = [NSMutableArray arrayWithCapacity:(NSUInteger)entryCount];
    NSMutableDictionary *byPath = [NSMutableDictionary dictionaryWithCapacity:(NSUInteger)entryCount];
    const uint8_t *p = cd.bytes;
    const uint8_t *end = p + cdSize;
    while (p + 46 <= end && RDReadUInt32(p) == RD_ZIP_CENTRAL_SIGNATURE) {
        uint16_t flags = RDReadUInt16(p + 8);
        uint16_t method = RDReadUInt16(p + 10);
        uint32_t crc = RDReadUInt32(p + 16);
        uint64_t compressedSize = RDReadUInt32(p + 20);
        uint64_t uncompressedSize = RDReadUInt32(p + 24);
        uint16_t nameLength = RDReadUInt16(p + 28);
        uint16_t extraLength = RDReadUInt16(p + 30);
        uint16_t commentLength = RDReadUInt16(p + 32);
        uint64_t localOffset = RDReadUInt32(p + 42);
        if (p + 46 + nameLength + extraLength + commentLength > end) {
            break;
        }
        NSData *nameData = [NSData dataWithBytes:p + 46 length:nameLength];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding];
        if (!name) {
            // CP437 is the legacy default encoding of ZIP file names.
            name = [[NSString alloc] initWithData:nameData encoding:CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingDOSLatinUS)];
        }

        // ZIP64 extended information extra field.
        const uint8_t *extra = p + 46 + nameLength;
        const uint8_t *extraEnd = extra + extraLength;
        while (extra + 4 <= extraEnd) {
            uint16_t headerId = RDReadUInt16(extra);
            uint16_t size = RDReadUInt16(extra + 2);
            const uint8_t *data = extra + 4;
            if (data + size > extraEnd) {
                break;
            }
            if (headerId == 0x0001) {
                const uint8_t *q = data;
                if (uncompressedSize == 0xFFFFFFFF && q + 8 <= data + size) {
                    uncompressedSize = RDReadUInt64(q);
                    q += 8;
                }
                if (compressedSize == 0xFFFFFFFF && q + 8 <= data + size) {
                    compressedSize = RDReadUInt64(q);
                    q += 8;
                }
                if (localOffset == 0xFFFFFFFF && q + 8 <= data + size) {
                    localOffset = RDReadUInt64(q);
                }
            }
            extra = data + size;
        }

        if (name.length > 0) {
            RDZIPEntry *entry = [[RDZIPEntry alloc] init];
            entry.path = name;
            entry.flags = flags;
            entry.compressionMethod = method;
            entry.crc32 = crc;
            entry.compressedSize = compressedSize;
            entry.uncompressedSize = uncompressedSize;
            entry.localHeaderOffset = localOffset;
            [entries addObject:entry];
            byPath[name] = entry;
        }
        p += 46 + nameLength + extraLength + commentLength;
    }

    _entries = entries;
    _entriesByPath = byPath;
    return YES;
}

- (RDZIPEntry *)entryWithPath:(NSString *)path {
    NSString *clean = path;
    while ([clean hasPrefix:@"/"]) {
        clean = [clean substringFromIndex:1];
    }
    RDZIPEntry *entry = _entriesByPath[clean];
    if (!entry) {
        // Some archives use a different Unicode normalization form for the file names.
        entry = _entriesByPath[clean.precomposedStringWithCanonicalMapping] ?: _entriesByPath[clean.decomposedStringWithCanonicalMapping];
    }
    if (!entry) {
        // Case-insensitive fallback, for archives created on case-insensitive file systems.
        for (RDZIPEntry *candidate in _entries) {
            if ([candidate.path caseInsensitiveCompare:clean] == NSOrderedSame) {
                return candidate;
            }
        }
    }
    return entry;
}

- (BOOL)resolveDataOffsetOfEntry:(RDZIPEntry *)entry {
    if (entry.dataOffset > 0) {
        return YES;
    }
    uint8_t header[30];
    if (![self readBytes:header length:30 offset:entry.localHeaderOffset] || RDReadUInt32(header) != RD_ZIP_LOCAL_SIGNATURE) {
        return NO;
    }
    uint16_t nameLength = RDReadUInt16(header + 26);
    uint16_t extraLength = RDReadUInt16(header + 28);
    entry.dataOffset = entry.localHeaderOffset + 30 + nameLength + extraLength;
    return YES;
}

- (NSData *)readEntry:(RDZIPEntry *)entry range:(NSRange)range error:(NSError **)error {
    [_lock lock];
    @try {
        if (_fd < 0) {
            RDSetError(error, RDMakeError(RDErrorIO, @"The archive is closed"));
            return nil;
        }
        if (entry.isEncrypted) {
            RDSetError(error, RDMakeError(RDErrorForbidden, @"Encrypted ZIP entries are not supported"));
            return nil;
        }
        if (![self resolveDataOffsetOfEntry:entry]) {
            RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid ZIP local header"));
            return nil;
        }

        uint64_t length = entry.uncompressedSize;
        uint64_t start = range.location == NSNotFound ? 0 : MIN((uint64_t)range.location, length);
        uint64_t count = range.location == NSNotFound ? length : MIN((uint64_t)range.length, length - start);
        if (count == 0) {
            return [NSData data];
        }

        if (entry.compressionMethod == 0) {
            NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)count];
            if (![self readBytes:data.mutableBytes length:(size_t)count offset:entry.dataOffset + start]) {
                RDSetError(error, RDMakeError(RDErrorIO, @"Unable to read the ZIP entry"));
                return nil;
            }
            return data;
        }

        if (entry.compressionMethod != 8) {
            RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, [NSString stringWithFormat:@"Unsupported ZIP compression method %d", entry.compressionMethod]));
            return nil;
        }

        if (_cachedEntry == entry && _cachedData) {
            return [_cachedData subdataWithRange:NSMakeRange((NSUInteger)start, (NSUInteger)count)];
        }

        NSData *inflated = [self inflateEntry:entry upTo:start + count error:error];
        if (!inflated) {
            return nil;
        }
        if (inflated.length == entry.uncompressedSize && inflated.length <= 8 * 1024 * 1024) {
            _cachedEntry = entry;
            _cachedData = inflated;
        }
        if (start >= inflated.length) {
            return [NSData data];
        }
        NSUInteger available = (NSUInteger)MIN(count, inflated.length - start);
        if (start == 0 && available == inflated.length) {
            return inflated;
        }
        return [inflated subdataWithRange:NSMakeRange((NSUInteger)start, available)];
    } @finally {
        [_lock unlock];
    }
}

/// Inflates the entry until at least `limit` bytes are produced (or the whole entry).
- (NSData *)inflateEntry:(RDZIPEntry *)entry upTo:(uint64_t)limit error:(NSError **)error {
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
        RDSetError(error, RDMakeError(RDErrorIO, @"Unable to initialize zlib"));
        return nil;
    }

    NSMutableData *output = [NSMutableData dataWithCapacity:(NSUInteger)MIN(entry.uncompressedSize, limit)];
    const size_t chunkSize = 64 * 1024;
    uint8_t *inBuffer = malloc(chunkSize);
    uint8_t *outBuffer = malloc(chunkSize);
    uint64_t remaining = entry.compressedSize;
    uint64_t offset = entry.dataOffset;
    int status = Z_OK;
    BOOL failed = NO;

    while (status != Z_STREAM_END && output.length < limit) {
        if (stream.avail_in == 0) {
            if (remaining == 0) {
                break;
            }
            size_t toRead = (size_t)MIN((uint64_t)chunkSize, remaining);
            if (![self readBytes:inBuffer length:toRead offset:offset]) {
                failed = YES;
                break;
            }
            offset += toRead;
            remaining -= toRead;
            stream.next_in = inBuffer;
            stream.avail_in = (uInt)toRead;
        }
        stream.next_out = outBuffer;
        stream.avail_out = (uInt)chunkSize;
        status = inflate(&stream, Z_NO_FLUSH);
        if (status != Z_OK && status != Z_STREAM_END) {
            if (status == Z_BUF_ERROR && stream.avail_in == 0 && remaining > 0) {
                continue;
            }
            failed = (status != Z_BUF_ERROR);
            if (status == Z_BUF_ERROR) {
                [output appendBytes:outBuffer length:chunkSize - stream.avail_out];
            }
            break;
        }
        [output appendBytes:outBuffer length:chunkSize - stream.avail_out];
    }

    inflateEnd(&stream);
    free(inBuffer);
    free(outBuffer);

    if (failed) {
        RDSetError(error, RDMakeError(RDErrorParsing, [NSString stringWithFormat:@"Unable to inflate %@", entry.path]));
        return nil;
    }
    return output;
}

- (void)close {
    [_lock lock];
    if (_fd >= 0) {
        close(_fd);
        _fd = -1;
    }
    _cachedEntry = nil;
    _cachedData = nil;
    [_lock unlock];
}

@end
