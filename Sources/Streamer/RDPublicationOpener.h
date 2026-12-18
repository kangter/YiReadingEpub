//
//  RDPublicationOpener.h
//  ReadiumOC
//
//  Opens a publication file using the registered parsers (`Streamer` / `PublicationOpener` in Readium).
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^RDPublicationOpenerCompletion)(RDPublication *_Nullable publication, NSError *_Nullable error);

/// Called with the parsed builder before building the publication, to customize the manifest, fetcher or services.
typedef void (^RDPublicationBuilderCustomization)(RDPublicationBuilder *builder, RDPublicationAsset *asset);

@interface RDPublicationOpener : NSObject

/// Parsers tried in order. Defaults to EPUB, PDF, Readium Web Publication and Image parsers.
@property (nonatomic, copy) NSArray<id<RDPublicationParser>> *parsers;
@property (nonatomic, copy, nullable) RDPublicationBuilderCustomization onCreatePublication;

- (instancetype)init;
- (instancetype)initWithParsers:(NSArray<id<RDPublicationParser>> *)parsers;

/// Opens the publication synchronously.
- (nullable RDPublication *)openURL:(NSURL *)url error:(NSError **)error;
/// Opens the publication on a background queue, the completion is called on the main queue.
- (void)openURL:(NSURL *)url completion:(RDPublicationOpenerCompletion)completion;

/// Whether the file at the given URL can be opened by one of the parsers.
- (BOOL)canOpenURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
