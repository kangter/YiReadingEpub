//
//  RDLocator.m
//  ReadiumOC
//

#import "RDLocator.h"

@implementation RDLocatorLocations

- (instancetype)init {
    if ((self = [super init])) {
        _fragments = @[];
        _otherLocations = @{};
    }
    return self;
}

+ (instancetype)locationsWithJSON:(id)json {
    NSDictionary *dict = RDJSONDictionary(json);
    RDLocatorLocations *l = [[self alloc] init];
    if (!dict) {
        return l;
    }
    NSMutableArray *fragments = [RDJSONStringArray(dict[@"fragments"]) mutableCopy];
    NSString *legacyFragment = RDJSONString(dict[@"fragment"]);
    if (legacyFragment) {
        [fragments addObject:legacyFragment];
    }
    l.fragments = fragments;
    NSNumber *progression = RDJSONNumber(dict[@"progression"]);
    if (progression && progression.doubleValue >= 0 && progression.doubleValue <= 1) {
        l.progression = progression;
    }
    NSNumber *total = RDJSONNumber(dict[@"totalProgression"]);
    if (total && total.doubleValue >= 0 && total.doubleValue <= 1) {
        l.totalProgression = total;
    }
    NSNumber *position = RDJSONNumber(dict[@"position"]);
    if (position && position.integerValue > 0) {
        l.position = @(position.integerValue);
    }
    NSMutableDictionary *other = [dict mutableCopy];
    [other removeObjectsForKeys:@[ @"fragments", @"fragment", @"progression", @"totalProgression", @"position" ]];
    l.otherLocations = other;
    return l;
}

+ (instancetype)locationsWithProgression:(NSNumber *)progression totalProgression:(NSNumber *)totalProgression position:(NSNumber *)position {
    RDLocatorLocations *l = [[self alloc] init];
    l.progression = progression;
    l.totalProgression = totalProgression;
    l.position = position;
    return l;
}

- (NSString *)cssSelector {
    return RDJSONString(self.otherLocations[@"cssSelector"]);
}

- (BOOL)isEmpty {
    return self.fragments.count == 0 && !self.progression && !self.totalProgression && !self.position && self.otherLocations.count == 0;
}

- (id)JSON {
    NSMutableDictionary *json = [self.otherLocations mutableCopy];
    RDJSONSet(json, @"fragments", self.fragments);
    RDJSONSet(json, @"progression", self.progression);
    RDJSONSet(json, @"totalProgression", self.totalProgression);
    RDJSONSet(json, @"position", self.position);
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDLocatorLocations *l = [[RDLocatorLocations alloc] init];
    l.fragments = self.fragments;
    l.progression = self.progression;
    l.totalProgression = self.totalProgression;
    l.position = self.position;
    l.otherLocations = self.otherLocations;
    return l;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[RDLocatorLocations class]] && [[self JSON] isEqual:[object JSON]];
}

- (NSUInteger)hash {
    return self.progression.hash ^ self.position.hash;
}

@end

@implementation RDLocatorText

+ (instancetype)textWithJSON:(id)json {
    NSDictionary *dict = RDJSONDictionary(json);
    return [self textWithBefore:RDJSONString(dict[@"before"]) highlight:RDJSONString(dict[@"highlight"]) after:RDJSONString(dict[@"after"])];
}

+ (instancetype)textWithBefore:(NSString *)before highlight:(NSString *)highlight after:(NSString *)after {
    RDLocatorText *t = [[self alloc] init];
    t.before = before;
    t.highlight = highlight;
    t.after = after;
    return t;
}

- (BOOL)isEmpty {
    return self.before.length == 0 && self.highlight.length == 0 && self.after.length == 0;
}

- (id)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    RDJSONSet(json, @"before", self.before);
    RDJSONSet(json, @"highlight", self.highlight);
    RDJSONSet(json, @"after", self.after);
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    return [RDLocatorText textWithBefore:self.before highlight:self.highlight after:self.after];
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[RDLocatorText class]] && [[self JSON] isEqual:[object JSON]];
}

- (NSUInteger)hash {
    return self.highlight.hash;
}

@end

@implementation RDLocator

- (instancetype)initWithHREF:(NSString *)href type:(NSString *)type title:(NSString *)title locations:(RDLocatorLocations *)locations text:(RDLocatorText *)text {
    if ((self = [super init])) {
        _href = [href copy] ?: @"";
        _type = [type copy] ?: @"";
        _title = [title copy];
        _locations = [locations copy] ?: [[RDLocatorLocations alloc] init];
        _text = [text copy] ?: [[RDLocatorText alloc] init];
    }
    return self;
}

+ (instancetype)locatorWithJSON:(id)json {
    NSDictionary *dict = RDJSONDictionary(json);
    NSString *href = RDJSONString(dict[@"href"]);
    NSString *type = RDJSONString(dict[@"type"]);
    if (!href || !type) {
        return nil;
    }
    return [[self alloc] initWithHREF:href
                                 type:type
                                title:RDJSONString(dict[@"title"])
                            locations:[RDLocatorLocations locationsWithJSON:dict[@"locations"]]
                                 text:[RDLocatorText textWithJSON:dict[@"text"]]];
}

+ (instancetype)locatorWithJSONString:(NSString *)string {
    return [self locatorWithJSON:RDJSONParse(string)];
}

- (NSString *)JSONString {
    return RDJSONStringify([self JSON], NO);
}

- (id)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    json[@"href"] = self.href;
    json[@"type"] = self.type;
    RDJSONSet(json, @"title", self.title);
    RDJSONSet(json, @"locations", self.locations.JSON);
    RDJSONSet(json, @"text", self.text.JSON);
    return json;
}

- (RDLocator *)copyWithHREF:(NSString *)href {
    return [[RDLocator alloc] initWithHREF:href type:self.type title:self.title locations:self.locations text:self.text];
}

- (RDLocator *)copyWithTitle:(NSString *)title {
    return [[RDLocator alloc] initWithHREF:self.href type:self.type title:title locations:self.locations text:self.text];
}

- (RDLocator *)copyWithLocations:(RDLocatorLocations *)locations {
    return [[RDLocator alloc] initWithHREF:self.href type:self.type title:self.title locations:locations text:self.text];
}

- (RDLocator *)copyWithText:(RDLocatorText *)text {
    return [[RDLocator alloc] initWithHREF:self.href type:self.type title:self.title locations:self.locations text:text];
}

- (RDLocator *)copyByModifyingLocations:(void (^)(RDLocatorLocations *))block {
    RDLocatorLocations *locations = [self.locations copy];
    block(locations);
    return [self copyWithLocations:locations];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:[RDLocator class]] && [[self JSON] isEqual:[object JSON]];
}

- (NSUInteger)hash {
    return self.href.hash ^ self.locations.hash;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<RDLocator %@>", self.JSONString];
}

@end
