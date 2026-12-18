//
//  RDMetadata.h
//  ReadiumOC
//
//  https://readium.org/webpub-manifest/schema/metadata.schema.json
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"
#import "RDLocalizedString.h"
#import "RDContributor.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RDReadingProgression) {
    RDReadingProgressionAuto = 0,
    RDReadingProgressionLTR,
    RDReadingProgressionRTL,
    RDReadingProgressionTTB,
    RDReadingProgressionBTT,
};

FOUNDATION_EXPORT NSString *RDReadingProgressionToString(RDReadingProgression progression);
FOUNDATION_EXPORT RDReadingProgression RDReadingProgressionFromString(NSString *_Nullable string);

/// Rendition layout of a publication or resource.
typedef NS_ENUM(NSInteger, RDLayout) {
    RDLayoutReflowable = 0,
    RDLayoutFixed,
    RDLayoutScrolled,
};

FOUNDATION_EXPORT NSString *RDLayoutToString(RDLayout layout);
FOUNDATION_EXPORT RDLayout RDLayoutFromString(NSString *_Nullable string);

/// Presentation hints (EPUB rendition properties, Divina presentation...).
/// https://readium.org/webpub-manifest/schema/extensions/presentation/metadata.schema.json
@interface RDPresentation : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, copy, nullable) NSNumber *clipped;
@property (nonatomic, copy, nullable) NSNumber *continuous;
/// `contain`, `cover`, `width`, `height`.
@property (nonatomic, copy, nullable) NSString *fit;
/// `auto`, `landscape`, `portrait`.
@property (nonatomic, copy, nullable) NSString *orientation;
/// `auto`, `paginated`, `scrolled`.
@property (nonatomic, copy, nullable) NSString *overflow;
/// `auto`, `both`, `none`, `landscape`.
@property (nonatomic, copy, nullable) NSString *spread;
@property (nonatomic, assign) RDLayout layout;

+ (instancetype)presentationWithJSON:(nullable id)json;

@end

@interface RDMetadata : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, copy, nullable) NSString *identifier;
/// Schema.org type, e.g. `http://schema.org/Book`.
@property (nonatomic, copy, nullable) NSString *type;
/// Profiles the publication conforms to.
@property (nonatomic, copy) NSArray<NSString *> *conformsTo;
@property (nonatomic, strong, nullable) RDLocalizedString *localizedTitle;
@property (nonatomic, strong, nullable) RDLocalizedString *localizedSubtitle;
@property (nonatomic, strong, nullable) RDLocalizedString *localizedSortAs;
@property (nonatomic, readonly, nullable) NSString *title;
@property (nonatomic, readonly, nullable) NSString *subtitle;
@property (nonatomic, readonly, nullable) NSString *sortAs;
@property (nonatomic, copy, nullable) NSDate *modified;
@property (nonatomic, copy, nullable) NSDate *published;
@property (nonatomic, copy) NSArray<NSString *> *languages;
@property (nonatomic, copy) NSArray<RDSubject *> *subjects;
@property (nonatomic, copy) NSArray<RDContributor *> *authors;
@property (nonatomic, copy) NSArray<RDContributor *> *translators;
@property (nonatomic, copy) NSArray<RDContributor *> *editors;
@property (nonatomic, copy) NSArray<RDContributor *> *artists;
@property (nonatomic, copy) NSArray<RDContributor *> *illustrators;
@property (nonatomic, copy) NSArray<RDContributor *> *letterers;
@property (nonatomic, copy) NSArray<RDContributor *> *pencilers;
@property (nonatomic, copy) NSArray<RDContributor *> *colorists;
@property (nonatomic, copy) NSArray<RDContributor *> *inkers;
@property (nonatomic, copy) NSArray<RDContributor *> *narrators;
@property (nonatomic, copy) NSArray<RDContributor *> *contributors;
@property (nonatomic, copy) NSArray<RDContributor *> *publishers;
@property (nonatomic, copy) NSArray<RDContributor *> *imprints;
@property (nonatomic, assign) RDReadingProgression readingProgression;
/// Publication description (`description` in RWPM).
@property (nonatomic, copy, nullable) NSString *descriptionText;
@property (nonatomic, copy, nullable) NSNumber *duration;
@property (nonatomic, copy, nullable) NSNumber *numberOfPages;
@property (nonatomic, copy) NSArray<RDContributor *> *belongsToCollections;
@property (nonatomic, copy) NSArray<RDContributor *> *belongsToSeries;
@property (nonatomic, strong) RDPresentation *presentation;
/// Additional metadata not covered by the properties above.
@property (nonatomic, copy) NSDictionary<NSString *, id> *otherMetadata;

/// Reading progression resolved from the language when `auto`.
@property (nonatomic, readonly) RDReadingProgression effectiveReadingProgression;

+ (nullable instancetype)metadataWithJSON:(nullable id)json normalizeHREF:(NSString *(^_Nullable)(NSString *))normalizeHREF;

@end

NS_ASSUME_NONNULL_END
