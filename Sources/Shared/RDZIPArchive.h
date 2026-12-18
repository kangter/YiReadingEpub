//
//  RDZIPArchive.h
//  ReadiumOC
//
//  Minimal, thread-safe ZIP reader supporting stored and deflated entries (with ZIP64 support),
//  backed by zlib.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDZIPEntry : NSObject
/// Path of the entry inside the archive.
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL isDirectory;
@property (nonatomic, readonly) uint16_t compressionMethod;
@property (nonatomic, readonly) uint64_t compressedSize;
@property (nonatomic, readonly) uint64_t uncompressedSize;
@property (nonatomic, readonly) uint32_t crc32;
@property (nonatomic, readonly) BOOL isCompressed;
@property (nonatomic, readonly) BOOL isEncrypted;
@end

@interface RDZIPArchive : NSObject

@property (nonatomic, readonly) NSURL *fileURL;
/// Entries in their order in the central directory.
@property (nonatomic, readonly, copy) NSArray<RDZIPEntry *> *entries;

+ (nullable instancetype)archiveWithURL:(NSURL *)url error:(NSError **)error;

/// Returns whether the file at `url` starts with a ZIP signature.
+ (BOOL)isZIPFileAtURL:(NSURL *)url;

- (nullable RDZIPEntry *)entryWithPath:(NSString *)path;

/// Reads the uncompressed bytes of an entry. Use `NSMakeRange(NSNotFound, 0)` to read the whole entry.
- (nullable NSData *)readEntry:(RDZIPEntry *)entry range:(NSRange)range error:(NSError **)error;

- (void)close;

@end

NS_ASSUME_NONNULL_END
