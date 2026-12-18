//
//  RDPublicationParser.h
//  ReadiumOC
//
//  Parsers turn a publication asset (file, archive or directory) into a `RDPublication`.
//

#import <Foundation/Foundation.h>
#import "ReadiumOCShared.h"

NS_ASSUME_NONNULL_BEGIN

/// A publication file on the local file system, with its sniffed media type.
@interface RDPublicationAsset : NSObject

@property (nonatomic, readonly) NSURL *fileURL;
@property (nonatomic, readonly) RDMediaType *mediaType;
/// Fetcher giving access to the content of the asset (archive entries, directory files or the file itself).
@property (nonatomic, readonly) RDFetcher *fetcher;
/// Name of the asset, used as a fallback title.
@property (nonatomic, readonly) NSString *name;

/// Opens the asset at the given URL, sniffing its format.
+ (nullable instancetype)assetWithURL:(NSURL *)url error:(NSError **)error;
/// Opens the asset with a known media type.
+ (nullable instancetype)assetWithURL:(NSURL *)url mediaType:(nullable RDMediaType *)mediaType error:(NSError **)error;

/// Sniffs the media type of the file or directory at the given URL, from its extension and content.
+ (nullable RDMediaType *)sniffMediaTypeOfURL:(NSURL *)url;

@end

/// Intermediate result of a parser, which can be modified before building the publication.
@interface RDPublicationBuilder : NSObject

@property (nonatomic, strong) RDManifest *manifest;
@property (nonatomic, strong) RDFetcher *fetcher;
@property (nonatomic, strong) RDPublicationServicesBuilder *servicesBuilder;

- (instancetype)initWithManifest:(RDManifest *)manifest
                         fetcher:(RDFetcher *)fetcher
                 servicesBuilder:(nullable RDPublicationServicesBuilder *)servicesBuilder;
- (RDPublication *)build;

@end

@protocol RDPublicationParser <NSObject>

/// Parses the asset. Returns nil without error if the asset format is not supported by this parser.
- (nullable RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
