//
//  RDLocalizedString.m
//  ReadiumOC
//

#import "RDLocalizedString.h"

@interface RDLocalizedString ()
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *translations;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *languages;
@end

@implementation RDLocalizedString

+ (instancetype)stringWithString:(NSString *)string {
    return [self stringWithTranslations:@{ @"" : string ?: @"" } order:@[ @"" ]];
}

+ (instancetype)stringWithTranslations:(NSDictionary<NSString *, NSString *> *)translations order:(NSArray<NSString *> *)order {
    RDLocalizedString *s = [[self alloc] init];
    s.translations = translations;
    NSMutableArray *languages = [NSMutableArray array];
    for (NSString *lang in order) {
        if (translations[lang] && ![languages containsObject:lang]) {
            [languages addObject:lang];
        }
    }
    for (NSString *lang in [translations.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![languages containsObject:lang]) {
            [languages addObject:lang];
        }
    }
    s.languages = languages;
    return s;
}

+ (instancetype)stringWithJSON:(id)json {
    if ([json isKindOfClass:[NSString class]]) {
        return [self stringWithString:json];
    }
    if ([json isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *translations = [NSMutableDictionary dictionary];
        [(NSDictionary *)json enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            if ([key isKindOfClass:[NSString class]] && [obj isKindOfClass:[NSString class]]) {
                translations[key] = obj;
            }
        }];
        if (translations.count == 0) {
            return nil;
        }
        return [self stringWithTranslations:translations order:nil];
    }
    return nil;
}

- (NSString *)string {
    NSString *s = self.translations[@""];
    if (s) {
        return s;
    }
    NSString *first = self.languages.firstObject;
    return first ? self.translations[first] : @"";
}

- (NSString *)stringForLanguage:(NSString *)language {
    if (language.length > 0) {
        NSString *s = self.translations[language];
        if (s) {
            return s;
        }
        // Matches on the primary language subtag (e.g. `zh` for `zh-Hans`).
        NSString *primary = [language componentsSeparatedByString:@"-"].firstObject.lowercaseString;
        for (NSString *lang in self.languages) {
            if ([[lang componentsSeparatedByString:@"-"].firstObject.lowercaseString isEqualToString:primary]) {
                return self.translations[lang];
            }
        }
    }
    return self.string;
}

- (id)JSON {
    if (self.translations.count == 1 && self.translations[@""]) {
        return self.translations[@""];
    }
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    [self.translations enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *obj, BOOL *stop) {
        json[key.length > 0 ? key : @"und"] = obj;
    }];
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[RDLocalizedString class]] && [self.translations isEqualToDictionary:[object translations]];
}

- (NSUInteger)hash {
    return self.translations.hash;
}

- (NSString *)description {
    return self.string;
}

@end
