//
//  RDLink.m
//  ReadiumOC
//

#import "RDLink.h"
#import "RDError.h"
#import "RDHREF.h"

@implementation RDProperties

- (instancetype)initWithDictionary:(NSDictionary<NSString *, id> *)dictionary {
    if ((self = [super init])) {
        _otherProperties = [dictionary copy] ?: @{};
    }
    return self;
}

- (instancetype)init {
    return [self initWithDictionary:nil];
}

+ (instancetype)properties {
    return [[self alloc] initWithDictionary:nil];
}

- (RDProperties *)propertiesByAddingProperties:(NSDictionary<NSString *, id> *)properties {
    NSMutableDictionary *dict = [self.otherProperties mutableCopy];
    [properties enumerateKeysAndObjectsUsingBlock:^(NSString *key, id obj, BOOL *stop) {
        if (obj == [NSNull null]) {
            [dict removeObjectForKey:key];
        } else if ([obj isKindOfClass:[NSDictionary class]] && [dict[key] isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *merged = [dict[key] mutableCopy];
            [merged addEntriesFromDictionary:obj];
            dict[key] = merged;
        } else {
            dict[key] = obj;
        }
    }];
    return [[RDProperties alloc] initWithDictionary:dict];
}

- (id)objectForKeyedSubscript:(NSString *)key {
    return self.otherProperties[key];
}

- (NSString *)page {
    return RDJSONString(self.otherProperties[@"page"]);
}

- (NSArray<NSString *> *)contains {
    return RDJSONStringArray(self.otherProperties[@"contains"]);
}

- (NSString *)layout {
    return RDJSONString(self.otherProperties[@"layout"]);
}

- (NSDictionary<NSString *, id> *)encrypted {
    return RDJSONDictionary(self.otherProperties[@"encrypted"]);
}

- (NSDictionary<NSString *, id> *)archive {
    return RDJSONDictionary(self.otherProperties[@"archive"]);
}

- (id)JSON {
    return self.otherProperties;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[RDProperties class]] && [self.otherProperties isEqualToDictionary:[object otherProperties]];
}

- (NSUInteger)hash {
    return self.otherProperties.count;
}

@end

@implementation RDLink

- (instancetype)initWithHREF:(NSString *)href {
    if ((self = [super init])) {
        _href = [href copy] ?: @"";
        _rels = @[];
        _languages = @[];
        _alternates = @[];
        _children = @[];
        _properties = [RDProperties properties];
    }
    return self;
}

+ (instancetype)linkWithHREF:(NSString *)href {
    return [[self alloc] initWithHREF:href];
}

+ (instancetype)linkWithHREF:(NSString *)href type:(NSString *)type {
    RDLink *link = [[self alloc] initWithHREF:href];
    link.type = type;
    return link;
}

+ (instancetype)linkWithHREF:(NSString *)href type:(NSString *)type title:(NSString *)title rels:(NSArray<NSString *> *)rels {
    RDLink *link = [self linkWithHREF:href type:type];
    link.title = title;
    link.rels = rels ?: @[];
    return link;
}

+ (instancetype)linkWithJSON:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF error:(NSError **)error {
    NSDictionary *dict = RDJSONDictionary(json);
    NSString *href = RDJSONString(dict[@"href"]);
    if (!dict || !href) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid Link: missing `href`"));
        return nil;
    }
    BOOL templated = [RDJSONBool(dict[@"templated"]) boolValue];
    if (normalizeHREF && !templated) {
        href = normalizeHREF(href);
    }
    RDLink *link = [[self alloc] initWithHREF:href];
    link.type = RDJSONString(dict[@"type"]);
    link.templated = templated;
    link.title = RDJSONString(dict[@"title"]);
    link.rels = RDJSONStringArray(dict[@"rel"]);
    link.properties = [[RDProperties alloc] initWithDictionary:RDJSONDictionary(dict[@"properties"])];
    link.height = RDJSONPositiveNumber(dict[@"height"]);
    link.width = RDJSONPositiveNumber(dict[@"width"]);
    link.size = RDJSONPositiveNumber(dict[@"size"]);
    link.duration = RDJSONPositiveNumber(dict[@"duration"]);
    link.bitrate = RDJSONPositiveNumber(dict[@"bitrate"]);
    link.languages = RDJSONStringArray(dict[@"language"]);
    link.alternates = [self linksWithJSONArray:dict[@"alternate"] normalizeHREF:normalizeHREF];
    link.children = [self linksWithJSONArray:dict[@"children"] normalizeHREF:normalizeHREF];
    return link;
}

+ (NSArray<RDLink *> *)linksWithJSONArray:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF {
    NSMutableArray *links = [NSMutableArray array];
    for (id item in RDJSONArray(json)) {
        RDLink *link = [self linkWithJSON:item normalizeHREF:normalizeHREF error:nil];
        if (link) {
            [links addObject:link];
        }
    }
    return links;
}

- (id)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    json[@"href"] = self.href;
    RDJSONSet(json, @"type", self.type);
    if (self.templated) {
        json[@"templated"] = @YES;
    }
    RDJSONSet(json, @"title", self.title);
    if (self.rels.count == 1) {
        json[@"rel"] = self.rels.firstObject;
    } else {
        RDJSONSet(json, @"rel", self.rels);
    }
    RDJSONSet(json, @"properties", self.properties.JSON);
    RDJSONSet(json, @"height", self.height);
    RDJSONSet(json, @"width", self.width);
    RDJSONSet(json, @"size", self.size);
    RDJSONSet(json, @"duration", self.duration);
    RDJSONSet(json, @"bitrate", self.bitrate);
    RDJSONSet(json, @"language", self.languages);
    RDJSONSet(json, @"alternate", RDJSONArrayOfObjects(self.alternates));
    RDJSONSet(json, @"children", RDJSONArrayOfObjects(self.children));
    return json;
}

- (RDMediaType *)mediaType {
    return [RDMediaType mediaTypeWithString:self.type] ?: [RDMediaType mediaTypeForPath:self.href];
}

- (NSString *)hrefWithoutFragment {
    return [RDHREF pathOfHREF:self.href];
}

- (NSString *)fragment {
    return [RDHREF fragmentOfHREF:self.href];
}

- (BOOL)hasRel:(NSString *)rel {
    return [self.rels containsObject:rel];
}

- (RDLink *)copyWithHREF:(NSString *)href {
    RDLink *link = [self copy];
    link.href = href;
    return link;
}

- (void)addProperties:(NSDictionary<NSString *, id> *)properties {
    self.properties = [self.properties propertiesByAddingProperties:properties];
}

- (NSString *)expandedHREFWithParameters:(NSDictionary<NSString *, NSString *> *)parameters {
    if (!self.templated) {
        return self.href;
    }
    NSMutableString *result = [NSMutableString string];
    NSScanner *scanner = [NSScanner scannerWithString:self.href];
    scanner.charactersToBeSkipped = nil;
    while (!scanner.isAtEnd) {
        NSString *literal = nil;
        if ([scanner scanUpToString:@"{" intoString:&literal]) {
            [result appendString:literal];
        }
        if (scanner.isAtEnd) {
            break;
        }
        scanner.scanLocation += 1;
        NSString *expression = nil;
        [scanner scanUpToString:@"}" intoString:&expression];
        if (!scanner.isAtEnd) {
            scanner.scanLocation += 1;
        }
        BOOL isQuery = [expression hasPrefix:@"?"];
        NSString *names = isQuery ? [expression substringFromIndex:1] : expression;
        NSMutableArray *pairs = [NSMutableArray array];
        for (NSString *name in [names componentsSeparatedByString:@","]) {
            NSString *value = parameters[name];
            if (!value) {
                continue;
            }
            NSString *encoded = [value stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: value;
            [pairs addObject:isQuery ? [NSString stringWithFormat:@"%@=%@", name, encoded] : encoded];
        }
        if (pairs.count > 0) {
            if (isQuery) {
                [result appendFormat:@"?%@", [pairs componentsJoinedByString:@"&"]];
            } else {
                [result appendString:[pairs componentsJoinedByString:@","]];
            }
        }
    }
    return result;
}

- (id)copyWithZone:(NSZone *)zone {
    RDLink *link = [[RDLink allocWithZone:zone] initWithHREF:self.href];
    link.type = self.type;
    link.templated = self.templated;
    link.title = self.title;
    link.rels = self.rels;
    link.properties = self.properties;
    link.height = self.height;
    link.width = self.width;
    link.size = self.size;
    link.duration = self.duration;
    link.bitrate = self.bitrate;
    link.languages = self.languages;
    link.alternates = self.alternates;
    link.children = self.children;
    return link;
}

- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:[RDLink class]]) {
        return NO;
    }
    return [[self JSON] isEqualToDictionary:[object JSON]];
}

- (NSUInteger)hash {
    return self.href.hash;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<RDLink %@ (%@)%@>", self.href, self.type ?: @"?", self.title ? [@" " stringByAppendingString:self.title] : @""];
}

@end

@implementation NSArray (RDLink)

- (RDLink *)rd_firstLinkWithHREF:(NSString *)href {
    // Exact match first, then match ignoring the fragment.
    for (RDLink *link in [self rd_flattenedLinksWithAlternates]) {
        if ([link.href isEqualToString:href]) {
            return link;
        }
    }
    for (RDLink *link in [self rd_flattenedLinksWithAlternates]) {
        if ([RDHREF HREF:link.href isEquivalentTo:href]) {
            return link;
        }
    }
    return nil;
}

- (NSArray<RDLink *> *)rd_flattenedLinksWithAlternates {
    NSMutableArray *result = [NSMutableArray array];
    for (RDLink *link in self) {
        if (![link isKindOfClass:[RDLink class]]) {
            continue;
        }
        [result addObject:link];
        [result addObjectsFromArray:[link.alternates rd_flattenedLinksWithAlternates]];
        [result addObjectsFromArray:[link.children rd_flattenedLinksWithAlternates]];
    }
    return result;
}

- (RDLink *)rd_firstLinkWithRel:(NSString *)rel {
    for (RDLink *link in self) {
        if ([link hasRel:rel]) {
            return link;
        }
    }
    return nil;
}

- (NSArray<RDLink *> *)rd_linksWithRel:(NSString *)rel {
    NSMutableArray *result = [NSMutableArray array];
    for (RDLink *link in self) {
        if ([link hasRel:rel]) {
            [result addObject:link];
        }
    }
    return result;
}

- (RDLink *)rd_firstLinkMatchingMediaType:(RDMediaType *)mediaType {
    for (RDLink *link in self) {
        if ([link.mediaType matches:mediaType]) {
            return link;
        }
    }
    return nil;
}

- (NSArray<RDLink *> *)rd_linksMatchingMediaType:(RDMediaType *)mediaType {
    NSMutableArray *result = [NSMutableArray array];
    for (RDLink *link in self) {
        if ([link.mediaType matches:mediaType]) {
            [result addObject:link];
        }
    }
    return result;
}

- (NSUInteger)rd_indexOfLinkWithHREF:(NSString *)href {
    NSUInteger index = 0;
    for (RDLink *link in self) {
        if ([link.href isEqualToString:href]) {
            return index;
        }
        index++;
    }
    index = 0;
    for (RDLink *link in self) {
        if ([RDHREF HREF:link.href isEquivalentTo:href]) {
            return index;
        }
        index++;
    }
    return NSNotFound;
}

- (NSArray<RDLink *> *)rd_flattenedLinks {
    NSMutableArray *result = [NSMutableArray array];
    for (RDLink *link in self) {
        [result addObject:link];
        [result addObjectsFromArray:link.children.rd_flattenedLinks];
    }
    return result;
}

- (BOOL)rd_allMatchMediaTypes:(NSArray<RDMediaType *> *)mediaTypes {
    if (self.count == 0) {
        return NO;
    }
    for (RDLink *link in self) {
        if (![link.mediaType matchesAny:mediaTypes]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)rd_allAreBitmap {
    if (self.count == 0) {
        return NO;
    }
    for (RDLink *link in self) {
        if (!link.mediaType.isBitmap) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)rd_allAreHTML {
    if (self.count == 0) {
        return NO;
    }
    for (RDLink *link in self) {
        if (!link.mediaType.isHTML) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)rd_allAreAudio {
    if (self.count == 0) {
        return NO;
    }
    for (RDLink *link in self) {
        if (!link.mediaType.isAudio) {
            return NO;
        }
    }
    return YES;
}

@end
