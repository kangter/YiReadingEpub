//
//  RDManifest.h
//  ReadiumOC
//
//  Holds the metadata of a Readium publication, as described in the Readium Web Publication Manifest.
//  https://readium.org/webpub-manifest/
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"
#import "RDLink.h"
#import "RDMetadata.h"

NS_ASSUME_NONNULL_BEGIN

/// Known publication profiles.
FOUNDATION_EXPORT NSString *const RDProfileEPUB;
FOUNDATION_EXPORT NSString *const RDProfileAudiobook;
FOUNDATION_EXPORT NSString *const RDProfileDivina;
FOUNDATION_EXPORT NSString *const RDProfilePDF;

/// Known subcollection roles.
FOUNDATION_EXPORT NSString *const RDCollectionRolePageList;
FOUNDATION_EXPORT NSString *const RDCollectionRoleLandmarks;
FOUNDATION_EXPORT NSString *const RDCollectionRoleListOfIllustrations;
FOUNDATION_EXPORT NSString *const RDCollectionRoleListOfTables;
FOUNDATION_EXPORT NSString *const RDCollectionRoleListOfAudioClips;
FOUNDATION_EXPORT NSString *const RDCollectionRoleListOfVideoClips;

@interface RDManifest : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, copy) NSArray<NSString *> *context;
@property (nonatomic, strong) RDMetadata *metadata;
@property (nonatomic, copy) NSArray<RDLink *> *links;
/// Identifies a list of resources in reading order for the publication.
@property (nonatomic, copy) NSArray<RDLink *> *readingOrder;
/// Identifies resources that are necessary for rendering the publication.
@property (nonatomic, copy) NSArray<RDLink *> *resources;
/// Identifies the collection that contains a table of contents.
@property (nonatomic, copy) NSArray<RDLink *> *tableOfContents;
/// Other collections indexed by role (e.g. `pageList`, `landmarks`).
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<RDLink *> *> *subcollections;

@property (nonatomic, readonly) NSArray<RDLink *> *pageList;
@property (nonatomic, readonly) NSArray<RDLink *> *landmarks;

- (instancetype)initWithMetadata:(RDMetadata *)metadata
                           links:(nullable NSArray<RDLink *> *)links
                    readingOrder:(NSArray<RDLink *> *)readingOrder
                       resources:(nullable NSArray<RDLink *> *)resources
                 tableOfContents:(nullable NSArray<RDLink *> *)tableOfContents
                  subcollections:(nullable NSDictionary<NSString *, NSArray<RDLink *> *> *)subcollections;

/// Parses a Readium Web Publication Manifest.
/// @param packaged Whether the manifest is embedded in a package (HREFs are then relative to the root).
/// @param baseHREF HREF of the manifest itself, used to resolve the relative HREFs.
+ (nullable instancetype)manifestWithJSON:(nullable id)json
                                 packaged:(BOOL)packaged
                                 baseHREF:(nullable NSString *)baseHREF
                                    error:(NSError **)error;

/// Finds the first link with the given HREF in the reading order, resources and links.
- (nullable RDLink *)linkWithHREF:(NSString *)href;
/// Finds the first link with the given relation in the publication's links.
- (nullable RDLink *)linkWithRel:(NSString *)rel;
- (NSArray<RDLink *> *)linksWithRel:(NSString *)rel;
- (BOOL)conformsToProfile:(NSString *)profile;

@end

NS_ASSUME_NONNULL_END
