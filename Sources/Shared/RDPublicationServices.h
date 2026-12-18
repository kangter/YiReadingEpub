//
//  RDPublicationServices.h
//  ReadiumOC
//
//  Publication services, providing additional features on top of the manifest
//  (positions, cover, locator resolution, search...).
//

#import <Foundation/Foundation.h>
#import "RDLink.h"
#import "RDLocator.h"

NS_ASSUME_NONNULL_BEGIN

@class RDPublication;

/// Base protocol for publication services.
@protocol RDPublicationService <NSObject>
@optional
/// Called when the publication is closed.
- (void)close;
@end

/// Provides a list of discrete locations in the publication, no matter what the original format is.
@protocol RDPositionsService <RDPublicationService>
/// List of all the positions in the publication, grouped by the resource reading order index.
- (NSArray<NSArray<RDLocator *> *> *)positionsByReadingOrder;
@end

/// Provides an easy access to a bitmap version of the publication cover.
@protocol RDCoverService <RDPublicationService>
- (nullable NSData *)coverData;
@end

/// Locates the destination of various sources (locators, progression...) in the publication.
@protocol RDLocatorService <RDPublicationService>
/// Validates the given locator and returns an up-to-date locator for this publication.
- (nullable RDLocator *)locate:(RDLocator *)locator;
/// Locates the target at the given total progression (0..1) in the publication.
- (nullable RDLocator *)locateProgression:(double)totalProgression;
/// Creates a locator pointing to the given link (e.g. from the table of contents).
- (nullable RDLocator *)locateLink:(RDLink *)link;
@end

/// A cancellable asynchronous task.
@protocol RDCancellable <NSObject>
- (void)cancel;
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@end

@interface RDCancellableToken : NSObject <RDCancellable>
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@end

/// Options for a search.
@interface RDSearchOptions : NSObject <NSCopying>
@property (nonatomic, assign) BOOL caseSensitive;
@property (nonatomic, assign) BOOL diacriticSensitive;
@property (nonatomic, assign) BOOL wholeWord;
/// Maximum number of results (0 = unlimited).
@property (nonatomic, assign) NSUInteger maxResults;
@end

typedef void (^RDSearchResultsBlock)(NSArray<RDLocator *> *results);
typedef void (^RDSearchCompletionBlock)(NSError *_Nullable error);

/// Provides a way to search terms in a publication.
@protocol RDSearchService <RDPublicationService>
@property (nonatomic, readonly) RDSearchOptions *defaultOptions;
/// Starts a search. `onResults` is called on the main queue for each batch of results (per resource),
/// then `completion` is called once the search is done.
- (id<RDCancellable>)searchWithQuery:(NSString *)query
                             options:(nullable RDSearchOptions *)options
                           onResults:(RDSearchResultsBlock)onResults
                          completion:(RDSearchCompletionBlock)completion;
@end

typedef id<RDPublicationService> _Nullable (^RDServiceFactory)(RDPublication *publication);

/// Builds the list of services of a publication, which can be customized by the reading app.
@interface RDPublicationServicesBuilder : NSObject
@property (nonatomic, copy, nullable) RDServiceFactory positionsServiceFactory;
@property (nonatomic, copy, nullable) RDServiceFactory coverServiceFactory;
@property (nonatomic, copy, nullable) RDServiceFactory locatorServiceFactory;
@property (nonatomic, copy, nullable) RDServiceFactory searchServiceFactory;
/// Additional custom services.
@property (nonatomic, readonly) NSDictionary<NSString *, RDServiceFactory> *customServiceFactories;
- (void)setFactory:(nullable RDServiceFactory)factory forKey:(NSString *)key;
@end

#pragma mark - Default implementations

/// Positions service with one position per reading order resource (e.g. CBZ, fixed-layout EPUB).
@interface RDPerResourcePositionsService : NSObject <RDPositionsService>
- (instancetype)initWithReadingOrder:(NSArray<RDLink *> *)readingOrder fallbackMediaType:(NSString *)fallbackMediaType;
+ (RDServiceFactory)factoryWithFallbackMediaType:(NSString *)fallbackMediaType;
@end

/// Cover service using the link with the `cover` relation, or the first bitmap in the reading order.
@interface RDResourceCoverService : NSObject <RDCoverService>
+ (RDServiceFactory)factory;
@end

/// Default locator service, based on the positions of the publication.
@interface RDDefaultLocatorService : NSObject <RDLocatorService>
- (instancetype)initWithPublication:(RDPublication *)publication;
+ (RDServiceFactory)factory;
@end

/// Search service performing a simple string search through the text of the HTML resources.
@interface RDStringSearchService : NSObject <RDSearchService>
- (instancetype)initWithPublication:(RDPublication *)publication;
+ (RDServiceFactory)factory;
/// Number of characters of context around the matches.
@property (nonatomic, assign) NSUInteger snippetLength;
@end

/// Extracts the visible text of an HTML document.
@interface RDHTMLTextExtractor : NSObject
/// Returns the text content of the `<body>`, with HTML entities decoded and whitespace collapsed.
+ (NSString *)textFromHTML:(NSString *)html;
+ (NSString *)decodeHTMLEntities:(NSString *)string;
+ (NSString *)collapseWhitespaces:(NSString *)string;
@end

NS_ASSUME_NONNULL_END
