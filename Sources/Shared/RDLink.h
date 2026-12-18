//
//  RDLink.h
//  ReadiumOC
//
//  Link to a resource, either relative to the publication or absolute.
//  https://readium.org/webpub-manifest/schema/link.schema.json
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"
#import "RDMediaType.h"

NS_ASSUME_NONNULL_BEGIN

/// Properties associated to a link (e.g. EPUB layout, page spread, encryption...).
@interface RDProperties : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, readonly, copy) NSDictionary<NSString *, id> *otherProperties;

- (instancetype)initWithDictionary:(nullable NSDictionary<NSString *, id> *)dictionary NS_DESIGNATED_INITIALIZER;
+ (instancetype)properties;

/// Returns a copy with the given properties merged (nil values remove the key).
- (RDProperties *)propertiesByAddingProperties:(NSDictionary<NSString *, id> *)properties;
- (nullable id)objectForKeyedSubscript:(NSString *)key;

/// Indicates how the linked resource should be displayed in a spread: `left`, `right` or `center`.
@property (nonatomic, readonly, nullable) NSString *page;
/// Identifies content contained in the linked resource (e.g. `mathml`, `svg`, `js`, `remote-resources`).
@property (nonatomic, readonly) NSArray<NSString *> *contains;
/// EPUB rendition layout of the resource (`fixed` or `reflowable`).
@property (nonatomic, readonly, nullable) NSString *layout;
/// Encryption information of the resource.
@property (nonatomic, readonly, nullable) NSDictionary<NSString *, id> *encrypted;
/// Information about the archive entry of the resource (`entryLength`, `isEntryCompressed`).
@property (nonatomic, readonly, nullable) NSDictionary<NSString *, id> *archive;

@end

@interface RDLink : NSObject <NSCopying, RDJSONSerializable>

/// URI or URI template of the linked resource.
@property (nonatomic, copy) NSString *href;
/// MIME type of the linked resource.
@property (nonatomic, copy, nullable) NSString *type;
/// Indicates that `href` is a URI template.
@property (nonatomic, assign) BOOL templated;
/// Title of the linked resource.
@property (nonatomic, copy, nullable) NSString *title;
/// Relations between the linked resource and its containing collection.
@property (nonatomic, copy) NSArray<NSString *> *rels;
/// Properties associated to the linked resource.
@property (nonatomic, strong) RDProperties *properties;
/// Height of the linked resource in pixels.
@property (nonatomic, copy, nullable) NSNumber *height;
/// Width of the linked resource in pixels.
@property (nonatomic, copy, nullable) NSNumber *width;
/// Original size of the resource in bytes.
@property (nonatomic, copy, nullable) NSNumber *size;
/// Length of the linked resource in seconds.
@property (nonatomic, copy, nullable) NSNumber *duration;
/// Bitrate of the linked resource in kbps.
@property (nonatomic, copy, nullable) NSNumber *bitrate;
/// Expected language of the linked resource.
@property (nonatomic, copy) NSArray<NSString *> *languages;
/// Alternate resources for the linked resource.
@property (nonatomic, copy) NSArray<RDLink *> *alternates;
/// Resources that are children of the linked resource, in the context of a given collection role.
@property (nonatomic, copy) NSArray<RDLink *> *children;

/// Media type parsed from `type`, or guessed from the HREF extension.
@property (nonatomic, readonly, nullable) RDMediaType *mediaType;
/// HREF without the fragment and query.
@property (nonatomic, readonly) NSString *hrefWithoutFragment;
/// Fragment identifier of the HREF, if any.
@property (nonatomic, readonly, nullable) NSString *fragment;

- (instancetype)initWithHREF:(NSString *)href NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)linkWithHREF:(NSString *)href;
+ (instancetype)linkWithHREF:(NSString *)href type:(nullable NSString *)type;
+ (instancetype)linkWithHREF:(NSString *)href type:(nullable NSString *)type title:(nullable NSString *)title rels:(nullable NSArray<NSString *> *)rels;

/// Parses a link from its RWPM JSON representation.
/// @param normalizeHREF Optional block used to normalize the HREFs (e.g. resolve against the manifest URL).
+ (nullable instancetype)linkWithJSON:(nullable id)json
                        normalizeHREF:(NSString *(^_Nullable)(NSString *href))normalizeHREF
                                error:(NSError **)error;
+ (NSArray<RDLink *> *)linksWithJSONArray:(nullable id)json
                            normalizeHREF:(NSString *(^_Nullable)(NSString *href))normalizeHREF;

- (BOOL)hasRel:(NSString *)rel;
- (RDLink *)copyWithHREF:(NSString *)href;
/// Adds properties to the link.
- (void)addProperties:(NSDictionary<NSString *, id> *)properties;
/// Expands a templated HREF with the given parameters (simple `{name}` / `{?a,b}` forms).
- (NSString *)expandedHREFWithParameters:(NSDictionary<NSString *, NSString *> *)parameters;

@end

/// Helpers to look up links in an array (including children and alternates).
@interface NSArray (RDLink)
- (nullable RDLink *)rd_firstLinkWithHREF:(NSString *)href;
- (nullable RDLink *)rd_firstLinkWithRel:(NSString *)rel;
- (NSArray<RDLink *> *)rd_linksWithRel:(NSString *)rel;
- (nullable RDLink *)rd_firstLinkMatchingMediaType:(RDMediaType *)mediaType;
- (NSArray<RDLink *> *)rd_linksMatchingMediaType:(RDMediaType *)mediaType;
/// Index of the first link with the given HREF (ignoring fragments).
- (NSUInteger)rd_indexOfLinkWithHREF:(NSString *)href;
/// Flattens the links tree (depth-first, including children).
- (NSArray<RDLink *> *)rd_flattenedLinks;
/// Returns whether all links match the given predicate media types.
- (BOOL)rd_allMatchMediaTypes:(NSArray<RDMediaType *> *)mediaTypes;
- (BOOL)rd_allAreBitmap;
- (BOOL)rd_allAreHTML;
- (BOOL)rd_allAreAudio;
@end

NS_ASSUME_NONNULL_END
