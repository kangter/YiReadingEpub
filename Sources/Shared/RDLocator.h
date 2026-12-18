//
//  RDLocator.h
//  ReadiumOC
//
//  Provides a precise location in a publication in a format that can be stored and shared.
//  https://readium.org/architecture/models/locators/
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDLocatorLocations : NSObject <NSCopying, RDJSONSerializable>

/// Contains one or more fragment in the resource referenced by the locator (e.g. `id`, `page=12`, `t=30`).
@property (nonatomic, copy) NSArray<NSString *> *fragments;
/// Progression in the resource expressed as a percentage (between 0 and 1).
@property (nonatomic, copy, nullable) NSNumber *progression;
/// Progression in the publication expressed as a percentage (between 0 and 1).
@property (nonatomic, copy, nullable) NSNumber *totalProgression;
/// An index in the publication (>= 1).
@property (nonatomic, copy, nullable) NSNumber *position;
/// Additional locations for extensions (e.g. `cssSelector`, `partialCfi`, `domRange`).
@property (nonatomic, copy) NSDictionary<NSString *, id> *otherLocations;

@property (nonatomic, readonly, nullable) NSString *cssSelector;

+ (instancetype)locationsWithJSON:(nullable id)json;
+ (instancetype)locationsWithProgression:(nullable NSNumber *)progression
                        totalProgression:(nullable NSNumber *)totalProgression
                                position:(nullable NSNumber *)position;
@property (nonatomic, readonly, getter=isEmpty) BOOL empty;

@end

@interface RDLocatorText : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, copy, nullable) NSString *before;
@property (nonatomic, copy, nullable) NSString *highlight;
@property (nonatomic, copy, nullable) NSString *after;

+ (instancetype)textWithJSON:(nullable id)json;
+ (instancetype)textWithBefore:(nullable NSString *)before highlight:(nullable NSString *)highlight after:(nullable NSString *)after;
@property (nonatomic, readonly, getter=isEmpty) BOOL empty;

@end

@interface RDLocator : NSObject <NSCopying, RDJSONSerializable>

@property (nonatomic, readonly, copy) NSString *href;
@property (nonatomic, readonly, copy) NSString *type;
@property (nonatomic, readonly, copy, nullable) NSString *title;
@property (nonatomic, readonly, copy) RDLocatorLocations *locations;
@property (nonatomic, readonly, copy) RDLocatorText *text;

- (instancetype)initWithHREF:(NSString *)href
                        type:(NSString *)type
                       title:(nullable NSString *)title
                   locations:(nullable RDLocatorLocations *)locations
                        text:(nullable RDLocatorText *)text NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

+ (nullable instancetype)locatorWithJSON:(nullable id)json;
+ (nullable instancetype)locatorWithJSONString:(nullable NSString *)string;
@property (nonatomic, readonly, nullable) NSString *JSONString;

- (RDLocator *)copyWithHREF:(NSString *)href;
- (RDLocator *)copyWithTitle:(nullable NSString *)title;
- (RDLocator *)copyWithLocations:(RDLocatorLocations *)locations;
- (RDLocator *)copyWithText:(nullable RDLocatorText *)text;
/// Returns a copy with the locations modified by the block.
- (RDLocator *)copyByModifyingLocations:(void (^)(RDLocatorLocations *locations))block;

@end

NS_ASSUME_NONNULL_END
