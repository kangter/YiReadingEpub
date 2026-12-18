//
//  RDLocalizedString.h
//  ReadiumOC
//
//  A string which can be translated in several languages (BCP 47 language tags).
//

#import <Foundation/Foundation.h>
#import "RDJSON.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDLocalizedString : NSObject <NSCopying, RDJSONSerializable>

/// Translations indexed by BCP 47 language tag. The key `@""` is used for an undefined language.
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *translations;
/// Language tags in their original order.
@property (nonatomic, readonly, copy) NSArray<NSString *> *languages;
/// The default translation (undefined language, or the first one).
@property (nonatomic, readonly, copy) NSString *string;

+ (instancetype)stringWithString:(NSString *)string;
+ (instancetype)stringWithTranslations:(NSDictionary<NSString *, NSString *> *)translations
                                 order:(nullable NSArray<NSString *> *)order;
/// Parses a JSON string or dictionary of translations.
+ (nullable instancetype)stringWithJSON:(nullable id)json;

/// Returns the translation for the given language, falling back on the default string.
- (NSString *)stringForLanguage:(nullable NSString *)language;

@end

NS_ASSUME_NONNULL_END
