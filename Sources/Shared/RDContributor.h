//
//  RDContributor.h
//  ReadiumOC
//
//  https://readium.org/webpub-manifest/schema/contributor-object.schema.json
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"
#import "RDLocalizedString.h"
#import "RDLink.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDContributor : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, strong) RDLocalizedString *localizedName;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, copy, nullable) NSString *identifier;
@property (nonatomic, copy, nullable) NSString *sortAs;
/// Roles (e.g. MARC relator codes `aut`, `trl`, `edt`...).
@property (nonatomic, copy) NSArray<NSString *> *roles;
/// Position of the publication in a collection/series, when the contributor represents a collection.
@property (nonatomic, copy, nullable) NSNumber *position;
@property (nonatomic, copy) NSArray<RDLink *> *links;

- (instancetype)initWithName:(RDLocalizedString *)name;
+ (instancetype)contributorWithName:(NSString *)name;
+ (nullable instancetype)contributorWithJSON:(nullable id)json normalizeHREF:(NSString *(^_Nullable)(NSString *))normalizeHREF;
/// Parses a single contributor or an array of contributors.
+ (NSArray<RDContributor *> *)contributorsWithJSON:(nullable id)json normalizeHREF:(NSString *(^_Nullable)(NSString *))normalizeHREF;

@end

/// https://readium.org/webpub-manifest/schema/subject-object.schema.json
@interface RDSubject : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, strong) RDLocalizedString *localizedName;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, copy, nullable) NSString *sortAs;
@property (nonatomic, copy, nullable) NSString *scheme;
@property (nonatomic, copy, nullable) NSString *code;
@property (nonatomic, copy) NSArray<RDLink *> *links;

- (instancetype)initWithName:(RDLocalizedString *)name;
+ (NSArray<RDSubject *> *)subjectsWithJSON:(nullable id)json normalizeHREF:(NSString *(^_Nullable)(NSString *))normalizeHREF;

@end

NS_ASSUME_NONNULL_END
