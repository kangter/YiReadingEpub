//
//  RDFetcher.h
//  ReadiumOC
//
//  Provides access to the resources of a publication (`Fetcher` in Readium).
//  `RDFetcher` is an abstract class, use one of its concrete subclasses.
//

#import <Foundation/Foundation.h>
#import "RDLink.h"
#import "RDResource.h"
#import "RDZIPArchive.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDFetcher : NSObject

/// Known resources available in the medium, such as file paths on the file system or entries in a ZIP archive.
@property (nonatomic, readonly) NSArray<RDLink *> *links;

/// Returns the resource for the given link. Never nil: returns an `RDFailureResource` if not found.
- (RDResource *)resourceForLink:(RDLink *)link;

/// Shortcut to get a resource from an HREF.
- (RDResource *)resourceForHREF:(NSString *)href;

/// Closes any opened file handles or archives.
- (void)close;

@end

/// A fetcher which doesn't contain any resource.
@interface RDEmptyFetcher : RDFetcher
@end

/// Provides access to resources on the local file system.
@interface RDFileFetcher : RDFetcher
/// Serves a single file at the given HREF.
- (instancetype)initWithHREF:(NSString *)href fileURL:(NSURL *)fileURL;
/// Serves all the files of a directory, the HREFs being the relative paths from the directory.
- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL;
@end

/// Provides access to the entries of a ZIP archive.
@interface RDArchiveFetcher : RDFetcher
@property (nonatomic, readonly) RDZIPArchive *archive;
- (instancetype)initWithArchive:(RDZIPArchive *)archive;
+ (nullable instancetype)fetcherWithArchiveURL:(NSURL *)url error:(NSError **)error;
@end

/// Serves in-memory resources, falling back on another fetcher.
@interface RDDataFetcher : RDFetcher
- (instancetype)initWithResources:(NSDictionary<NSString *, NSData *> *)resources
                         fallback:(nullable RDFetcher *)fallback;
@end

typedef RDResource *_Nonnull (^RDResourceTransformer)(RDResource *resource);

/// Transforms the resources' content of a child fetcher using a list of transformers.
@interface RDTransformingFetcher : RDFetcher
@property (nonatomic, readonly) RDFetcher *fetcher;
- (instancetype)initWithFetcher:(RDFetcher *)fetcher transformers:(NSArray<RDResourceTransformer> *)transformers;
@end

/// Routes requests to child fetchers, returning the first resource found.
@interface RDRoutingFetcher : RDFetcher
- (instancetype)initWithFetchers:(NSArray<RDFetcher *> *)fetchers;
@end

NS_ASSUME_NONNULL_END
