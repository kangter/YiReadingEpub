//
//  RDPublication.h
//  ReadiumOC
//
//  Shared model for a Readium Publication.
//

#import <Foundation/Foundation.h>
#import "RDManifest.h"
#import "RDFetcher.h"
#import "RDLocator.h"
#import "RDPublicationServices.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDPublication : NSObject

@property (nonatomic, readonly) RDManifest *manifest;
@property (nonatomic, readonly) RDFetcher *fetcher;

@property (nonatomic, readonly) RDMetadata *metadata;
@property (nonatomic, readonly) NSArray<RDLink *> *links;
@property (nonatomic, readonly) NSArray<RDLink *> *readingOrder;
@property (nonatomic, readonly) NSArray<RDLink *> *resources;
@property (nonatomic, readonly) NSArray<RDLink *> *tableOfContents;
@property (nonatomic, readonly) NSArray<RDLink *> *pageList;
@property (nonatomic, readonly) NSArray<RDLink *> *landmarks;

/// Rendition layout of the publication (EPUB `rendition:layout`).
@property (nonatomic, readonly) RDLayout layout;

- (instancetype)initWithManifest:(RDManifest *)manifest
                         fetcher:(nullable RDFetcher *)fetcher
                 servicesBuilder:(nullable RDPublicationServicesBuilder *)servicesBuilder NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

#pragma mark - Links & resources

- (nullable RDLink *)linkWithHREF:(NSString *)href;
- (nullable RDLink *)linkWithRel:(NSString *)rel;
- (NSArray<RDLink *> *)linksWithRel:(NSString *)rel;
/// Index of the resource with the given HREF in the reading order, or NSNotFound.
- (NSUInteger)readingOrderIndexOfHREF:(NSString *)href;
- (RDResource *)resourceForLink:(RDLink *)link;
- (RDResource *)resourceForHREF:(NSString *)href;
- (BOOL)conformsToProfile:(NSString *)profile;

#pragma mark - Positions

/// List of all the positions in the publication.
@property (nonatomic, readonly) NSArray<RDLocator *> *positions;
/// Positions grouped by reading order index.
@property (nonatomic, readonly) NSArray<NSArray<RDLocator *> *> *positionsByReadingOrder;
/// Computes the total progression for a progression inside the resource at the given reading order index.
- (nullable NSNumber *)totalProgressionForReadingOrderIndex:(NSUInteger)index progression:(double)progression;
/// Returns the position matching a progression inside the resource at the given reading order index.
- (nullable RDLocator *)positionForReadingOrderIndex:(NSUInteger)index progression:(double)progression;

#pragma mark - Cover

/// Returns the bitmap data of the publication cover.
- (nullable NSData *)coverData;

#pragma mark - Locators

- (nullable RDLocator *)locate:(RDLocator *)locator;
- (nullable RDLocator *)locateProgression:(double)totalProgression;
- (nullable RDLocator *)locatorFromLink:(RDLink *)link;
/// Title of the deepest table of contents entry targeting the given HREF.
- (nullable NSString *)tableOfContentsTitleForHREF:(NSString *)href;

#pragma mark - Search

@property (nonatomic, readonly, getter=isSearchable) BOOL searchable;
@property (nonatomic, readonly, nullable) id<RDSearchService> searchService;

#pragma mark - Services

@property (nonatomic, readonly, nullable) id<RDPositionsService> positionsService;
@property (nonatomic, readonly, nullable) id<RDCoverService> coverService;
@property (nonatomic, readonly, nullable) id<RDLocatorService> locatorService;
- (nullable id<RDPublicationService>)serviceForKey:(NSString *)key;

/// Closes the publication and releases the resources.
- (void)close;

@end

NS_ASSUME_NONNULL_END
