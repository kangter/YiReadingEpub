//
//  RDManifest.m
//  ReadiumOC
//

#import "RDManifest.h"
#import "RDError.h"
#import "RDHREF.h"

NSString *const RDProfileEPUB = @"https://readium.org/webpub-manifest/profiles/epub";
NSString *const RDProfileAudiobook = @"https://readium.org/webpub-manifest/profiles/audiobook";
NSString *const RDProfileDivina = @"https://readium.org/webpub-manifest/profiles/divina";
NSString *const RDProfilePDF = @"https://readium.org/webpub-manifest/profiles/pdf";

NSString *const RDCollectionRolePageList = @"pageList";
NSString *const RDCollectionRoleLandmarks = @"landmarks";
NSString *const RDCollectionRoleListOfIllustrations = @"loi";
NSString *const RDCollectionRoleListOfTables = @"lot";
NSString *const RDCollectionRoleListOfAudioClips = @"loa";
NSString *const RDCollectionRoleListOfVideoClips = @"lov";

@implementation RDManifest

- (instancetype)initWithMetadata:(RDMetadata *)metadata
                           links:(NSArray<RDLink *> *)links
                    readingOrder:(NSArray<RDLink *> *)readingOrder
                       resources:(NSArray<RDLink *> *)resources
                 tableOfContents:(NSArray<RDLink *> *)tableOfContents
                  subcollections:(NSDictionary<NSString *, NSArray<RDLink *> *> *)subcollections {
    if ((self = [super init])) {
        _context = @[];
        _metadata = metadata ?: [[RDMetadata alloc] init];
        _links = [links copy] ?: @[];
        _readingOrder = [readingOrder copy] ?: @[];
        _resources = [resources copy] ?: @[];
        _tableOfContents = [tableOfContents copy] ?: @[];
        _subcollections = [subcollections copy] ?: @{};
    }
    return self;
}

- (instancetype)init {
    return [self initWithMetadata:[[RDMetadata alloc] init] links:nil readingOrder:@[] resources:nil tableOfContents:nil subcollections:nil];
}

+ (instancetype)manifestWithJSON:(id)json packaged:(BOOL)packaged baseHREF:(NSString *)baseHREF error:(NSError **)error {
    NSDictionary *dict = RDJSONDictionary(json);
    if (!dict) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid manifest: not a JSON object"));
        return nil;
    }

    NSArray<RDLink *> *rawLinks = [RDLink linksWithJSONArray:dict[@"links"] normalizeHREF:nil];
    NSString *base = baseHREF;
    if (!packaged && !base) {
        // Uses the `self` link as base URL for a remote manifest.
        base = [rawLinks rd_firstLinkWithRel:@"self"].href;
    }

    NSString *(^normalize)(NSString *) = ^NSString *(NSString *href) {
        return [RDHREF normalizeHREF:href relativeTo:base];
    };

    RDMetadata *metadata = [RDMetadata metadataWithJSON:dict[@"metadata"] normalizeHREF:normalize];
    if (!metadata) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid manifest: missing `metadata`"));
        return nil;
    }

    NSArray<RDLink *> *links = [RDLink linksWithJSONArray:dict[@"links"] normalizeHREF:normalize];
    if (packaged) {
        // The `self` link is meaningless for a packaged publication.
        NSMutableArray *filtered = [NSMutableArray array];
        for (RDLink *link in links) {
            if (![link hasRel:@"self"]) {
                [filtered addObject:link];
            }
        }
        links = filtered;
    }

    NSArray<RDLink *> *readingOrder = [RDLink linksWithJSONArray:dict[@"readingOrder"] ?: dict[@"spine"] normalizeHREF:normalize];
    NSMutableArray *validReadingOrder = [NSMutableArray array];
    for (RDLink *link in readingOrder) {
        if (link.type.length > 0 || link.mediaType) {
            [validReadingOrder addObject:link];
        }
    }

    NSArray *resources = [RDLink linksWithJSONArray:dict[@"resources"] normalizeHREF:normalize];
    NSArray *toc = [RDLink linksWithJSONArray:dict[@"toc"] normalizeHREF:normalize];

    NSMutableDictionary *subcollections = [NSMutableDictionary dictionary];
    NSSet *known = [NSSet setWithArray:@[ @"@context", @"metadata", @"links", @"readingOrder", @"spine", @"resources", @"toc" ]];
    [dict enumerateKeysAndObjectsUsingBlock:^(NSString *key, id obj, BOOL *stop) {
        if ([known containsObject:key]) {
            return;
        }
        id collection = obj;
        if ([obj isKindOfClass:[NSDictionary class]]) {
            collection = obj[@"links"];
        }
        if ([collection isKindOfClass:[NSArray class]]) {
            NSArray *subLinks = [RDLink linksWithJSONArray:collection normalizeHREF:normalize];
            if (subLinks.count > 0) {
                subcollections[key] = subLinks;
            }
        }
    }];

    RDManifest *manifest = [[self alloc] initWithMetadata:metadata
                                                    links:links
                                             readingOrder:validReadingOrder
                                                resources:resources
                                          tableOfContents:toc
                                           subcollections:subcollections];
    manifest.context = RDJSONStringArray(dict[@"@context"]);
    return manifest;
}

- (NSArray<RDLink *> *)pageList {
    return self.subcollections[RDCollectionRolePageList] ?: @[];
}

- (NSArray<RDLink *> *)landmarks {
    return self.subcollections[RDCollectionRoleLandmarks] ?: @[];
}

- (RDLink *)linkWithHREF:(NSString *)href {
    if (href.length == 0) {
        return nil;
    }
    for (NSArray<RDLink *> *collection in @[ self.readingOrder, self.resources, self.links ]) {
        for (RDLink *link in collection) {
            if ([link.href isEqualToString:href]) {
                return link;
            }
        }
    }
    for (NSArray<RDLink *> *collection in @[ self.readingOrder, self.resources, self.links ]) {
        RDLink *link = [collection rd_firstLinkWithHREF:href];
        if (link) {
            return link;
        }
    }
    return nil;
}

- (RDLink *)linkWithRel:(NSString *)rel {
    for (NSArray<RDLink *> *collection in @[ self.readingOrder, self.resources, self.links ]) {
        RDLink *link = [collection rd_firstLinkWithRel:rel];
        if (link) {
            return link;
        }
    }
    return nil;
}

- (NSArray<RDLink *> *)linksWithRel:(NSString *)rel {
    NSMutableArray *result = [NSMutableArray array];
    for (NSArray<RDLink *> *collection in @[ self.readingOrder, self.resources, self.links ]) {
        [result addObjectsFromArray:[collection rd_linksWithRel:rel]];
    }
    return result;
}

- (BOOL)conformsToProfile:(NSString *)profile {
    if (self.readingOrder.count == 0) {
        return NO;
    }
    if ([profile isEqualToString:RDProfileAudiobook]) {
        if ([self.readingOrder rd_allAreAudio]) {
            return YES;
        }
    } else if ([profile isEqualToString:RDProfileDivina]) {
        if ([self.readingOrder rd_allAreBitmap]) {
            return YES;
        }
    } else if ([profile isEqualToString:RDProfileEPUB]) {
        if ([self.readingOrder rd_allAreHTML] && [self.metadata.conformsTo containsObject:RDProfileEPUB]) {
            return YES;
        }
    } else if ([profile isEqualToString:RDProfilePDF]) {
        if ([self.readingOrder rd_allMatchMediaTypes:@[ RDMediaType.PDF ]]) {
            return YES;
        }
    }
    return [self.metadata.conformsTo containsObject:profile];
}

- (id)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    if (self.context.count == 1) {
        json[@"@context"] = self.context.firstObject;
    } else {
        RDJSONSet(json, @"@context", self.context);
    }
    json[@"metadata"] = self.metadata.JSON;
    json[@"links"] = RDJSONArrayOfObjects(self.links);
    json[@"readingOrder"] = RDJSONArrayOfObjects(self.readingOrder);
    RDJSONSet(json, @"resources", RDJSONArrayOfObjects(self.resources));
    RDJSONSet(json, @"toc", RDJSONArrayOfObjects(self.tableOfContents));
    [self.subcollections enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSArray<RDLink *> *obj, BOOL *stop) {
        RDJSONSet(json, key, RDJSONArrayOfObjects(obj));
    }];
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDManifest *m = [[RDManifest alloc] initWithMetadata:[self.metadata copy]
                                                   links:self.links
                                            readingOrder:self.readingOrder
                                               resources:self.resources
                                         tableOfContents:self.tableOfContents
                                          subcollections:self.subcollections];
    m.context = self.context;
    return m;
}

@end
