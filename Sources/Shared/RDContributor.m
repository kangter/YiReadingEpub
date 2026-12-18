//
//  RDContributor.m
//  ReadiumOC
//

#import "RDContributor.h"

@implementation RDContributor

- (instancetype)initWithName:(RDLocalizedString *)name {
    if ((self = [super init])) {
        _localizedName = name;
        _roles = @[];
        _links = @[];
    }
    return self;
}

+ (instancetype)contributorWithName:(NSString *)name {
    return [[self alloc] initWithName:[RDLocalizedString stringWithString:name]];
}

+ (instancetype)contributorWithJSON:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF {
    if ([json isKindOfClass:[NSString class]]) {
        return [self contributorWithName:json];
    }
    NSDictionary *dict = RDJSONDictionary(json);
    RDLocalizedString *name = [RDLocalizedString stringWithJSON:dict[@"name"]];
    if (!name) {
        return nil;
    }
    RDContributor *c = [[self alloc] initWithName:name];
    c.identifier = RDJSONString(dict[@"identifier"]);
    c.sortAs = RDJSONString(dict[@"sortAs"]);
    c.roles = RDJSONStringArray(dict[@"role"]);
    c.position = RDJSONNumber(dict[@"position"]);
    c.links = [RDLink linksWithJSONArray:dict[@"links"] normalizeHREF:normalizeHREF];
    return c;
}

+ (NSArray<RDContributor *> *)contributorsWithJSON:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF {
    NSMutableArray *result = [NSMutableArray array];
    for (id item in RDJSONArray(json)) {
        RDContributor *c = [self contributorWithJSON:item normalizeHREF:normalizeHREF];
        if (c) {
            [result addObject:c];
        }
    }
    return result;
}

- (NSString *)name {
    return self.localizedName.string;
}

- (id)JSON {
    if (!self.identifier && !self.sortAs && self.roles.count == 0 && !self.position && self.links.count == 0 &&
        [self.localizedName.JSON isKindOfClass:[NSString class]]) {
        return self.localizedName.JSON;
    }
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    json[@"name"] = self.localizedName.JSON;
    RDJSONSet(json, @"identifier", self.identifier);
    RDJSONSet(json, @"sortAs", self.sortAs);
    RDJSONSet(json, @"role", self.roles);
    RDJSONSet(json, @"position", self.position);
    RDJSONSet(json, @"links", RDJSONArrayOfObjects(self.links));
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDContributor *c = [[RDContributor alloc] initWithName:self.localizedName];
    c.identifier = self.identifier;
    c.sortAs = self.sortAs;
    c.roles = self.roles;
    c.position = self.position;
    c.links = self.links;
    return c;
}

- (NSString *)description {
    return self.name;
}

@end

@implementation RDSubject

- (instancetype)initWithName:(RDLocalizedString *)name {
    if ((self = [super init])) {
        _localizedName = name;
        _links = @[];
    }
    return self;
}

+ (NSArray<RDSubject *> *)subjectsWithJSON:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF {
    NSMutableArray *result = [NSMutableArray array];
    for (id item in RDJSONArray(json)) {
        if ([item isKindOfClass:[NSString class]]) {
            [result addObject:[[RDSubject alloc] initWithName:[RDLocalizedString stringWithString:item]]];
            continue;
        }
        NSDictionary *dict = RDJSONDictionary(item);
        RDLocalizedString *name = [RDLocalizedString stringWithJSON:dict[@"name"]];
        if (!name) {
            continue;
        }
        RDSubject *s = [[RDSubject alloc] initWithName:name];
        s.sortAs = RDJSONString(dict[@"sortAs"]);
        s.scheme = RDJSONString(dict[@"scheme"]);
        s.code = RDJSONString(dict[@"code"]);
        s.links = [RDLink linksWithJSONArray:dict[@"links"] normalizeHREF:normalizeHREF];
        [result addObject:s];
    }
    return result;
}

- (NSString *)name {
    return self.localizedName.string;
}

- (id)JSON {
    if (!self.sortAs && !self.scheme && !self.code && self.links.count == 0 &&
        [self.localizedName.JSON isKindOfClass:[NSString class]]) {
        return self.localizedName.JSON;
    }
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    json[@"name"] = self.localizedName.JSON;
    RDJSONSet(json, @"sortAs", self.sortAs);
    RDJSONSet(json, @"scheme", self.scheme);
    RDJSONSet(json, @"code", self.code);
    RDJSONSet(json, @"links", RDJSONArrayOfObjects(self.links));
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDSubject *s = [[RDSubject alloc] initWithName:self.localizedName];
    s.sortAs = self.sortAs;
    s.scheme = self.scheme;
    s.code = self.code;
    s.links = self.links;
    return s;
}

@end
