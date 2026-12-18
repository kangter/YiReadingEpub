//
//  RDResource.h
//  ReadiumOC
//
//  Acts as a proxy to an actual resource by handling read access.
//  `RDResource` is an abstract class, use one of its concrete subclasses.
//

#import <Foundation/Foundation.h>
#import "RDLink.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDResource : NSObject

/// The link from which the resource was retrieved (may contain additional computed properties).
@property (nonatomic, readonly, strong) RDLink *link;

/// File URL of the resource, when it is stored as a plain file on the file system.
@property (nonatomic, readonly, nullable) NSURL *fileURL;

- (instancetype)initWithLink:(RDLink *)link NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Returns the data length from metadata if available, or calculated from reading the bytes otherwise.
/// Returns -1 on error.
- (long long)lengthWithError:(NSError **)error;

/// Reads the bytes in the given range. Use `NSMakeRange(NSNotFound, 0)` to read the whole resource.
/// The range is clamped to the length of the resource.
- (nullable NSData *)readRange:(NSRange)range error:(NSError **)error;

/// Reads the whole content of the resource.
- (nullable NSData *)readWithError:(NSError **)error;

/// Reads the content as a string, guessing the encoding from the link type, BOM, XML declaration or HTML meta tags.
- (nullable NSString *)readAsStringWithError:(NSError **)error;

/// Reads the content as a JSON object.
- (nullable id)readAsJSONWithError:(NSError **)error;

/// Closes any opened file handles.
- (void)close;

/// Decodes text data, guessing its encoding.
+ (nullable NSString *)stringFromData:(NSData *)data charset:(nullable NSString *)charset;

@end

/// A resource serving an in-memory buffer.
@interface RDDataResource : RDResource
- (instancetype)initWithLink:(RDLink *)link data:(NSData *)data;
- (instancetype)initWithLink:(RDLink *)link string:(NSString *)string;
@end

/// A resource reading a file on the file system.
@interface RDFileResource : RDResource
- (instancetype)initWithLink:(RDLink *)link fileURL:(NSURL *)fileURL;
@end

/// A resource which always fails with the given error.
@interface RDFailureResource : RDResource
@property (nonatomic, readonly) NSError *error;
- (instancetype)initWithLink:(RDLink *)link error:(NSError *)error;
@end

/// A resource lazily created when first accessed.
@interface RDLazyResource : RDResource
- (instancetype)initWithLink:(RDLink *)link factory:(RDResource * (^)(void))factory;
@end

/// Transforms the content of a wrapped resource. The transformation is applied on the full content,
/// which is cached.
@interface RDTransformingResource : RDResource
@property (nonatomic, readonly) RDResource *resource;
- (instancetype)initWithResource:(RDResource *)resource
                       transform:(NSData *_Nullable (^)(NSData *data, NSError **error))transform;
/// Creates a transforming resource with a different link (e.g. with an updated type).
- (instancetype)initWithResource:(RDResource *)resource
                            link:(RDLink *)link
                       transform:(NSData *_Nullable (^)(NSData *data, NSError **error))transform;
@end

NS_ASSUME_NONNULL_END
