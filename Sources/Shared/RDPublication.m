//
//  RDPublication.m
//  ReadiumOC
//

#import "RDPublication.h"
#import "RDHREF.h"
#import "RDError.h"

@implementation RDPublication {
    RDPublicationServicesBuilder *_servicesBuilder;
    id<RDPositionsService> _positionsService;
    id<RDCoverService> _coverService;
    id<RDLocatorService> _locatorService;
    id<RDSearchService> _searchService;
    NSMutableDictionary<NSString *, id<RDPublicationService>> *_customServices;
    NSArray<NSArray<RDLocator *> *> *_positionsByReadingOrder;
    NSLock *_positionsLock;
    BOOL _closed;
}

- (instancetype)initWithManifest:(RDManifest *)manifest
                         fetcher:(RDFetcher *)fetcher
                 servicesBuilder:(RDPublicationServicesBuilder *)servicesBuilder {
    if ((self = [super init])) {
        _manifest = manifest;
        _fetcher = fetcher ?: [[RDEmptyFetcher alloc] init];
        _servicesBuilder = servicesBuilder ?: [[RDPublicationServicesBuilder alloc] init];
        _positionsLock = [[NSLock alloc] init];
        _customServices = [NSMutableDictionary dictionary];
        [self buildServices];
    }
    return self;
}

- (void)buildServices {
    RDPublicationServicesBuilder *builder = _servicesBuilder;

    RDServiceFactory positions = builder.positionsServiceFactory;
    if (positions) {
        _positionsService = (id<RDPositionsService>)positions(self);
    }

    RDServiceFactory cover = builder.coverServiceFactory ?: [RDResourceCoverService factory];
    _coverService = (id<RDCoverService>)cover(self);

    RDServiceFactory locator = builder.locatorServiceFactory ?: [RDDefaultLocatorService factory];
    _locatorService = (id<RDLocatorService>)locator(self);

    RDServiceFactory search = builder.searchServiceFactory;
    if (!search && self.readingOrder.count > 0 && [self.readingOrder rd_allAreHTML]) {
        search = [RDStringSearchService factory];
    }
    if (search) {
        _searchService = (id<RDSearchService>)search(self);
    }

    [builder.customServiceFactories enumerateKeysAndObjectsUsingBlock:^(NSString *key, RDServiceFactory factory, BOOL *stop) {
        id<RDPublicationService> service = factory(self);
        if (service) {
            self->_customServices[key] = service;
        }
    }];
}

#pragma mark - Manifest shortcuts

- (RDMetadata *)metadata {
    return _manifest.metadata;
}

- (NSArray<RDLink *> *)links {
    return _manifest.links;
}

- (NSArray<RDLink *> *)readingOrder {
    return _manifest.readingOrder;
}

- (NSArray<RDLink *> *)resources {
    return _manifest.resources;
}

- (NSArray<RDLink *> *)tableOfContents {
    return _manifest.tableOfContents;
}

- (NSArray<RDLink *> *)pageList {
    return _manifest.pageList;
}

- (NSArray<RDLink *> *)landmarks {
    return _manifest.landmarks;
}

- (RDLayout)layout {
    return _manifest.metadata.presentation.layout;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p title=%@ readingOrder=%lu>", NSStringFromClass(self.class), self,
                                      self.metadata.title, (unsigned long)self.readingOrder.count];
}

#pragma mark - Links & resources

- (RDLink *)linkWithHREF:(NSString *)href {
    return [_manifest linkWithHREF:href];
}

- (RDLink *)linkWithRel:(NSString *)rel {
    return [_manifest linkWithRel:rel];
}

- (NSArray<RDLink *> *)linksWithRel:(NSString *)rel {
    return [_manifest linksWithRel:rel];
}

- (NSUInteger)readingOrderIndexOfHREF:(NSString *)href {
    if (href.length == 0) {
        return NSNotFound;
    }
    return [self.readingOrder rd_indexOfLinkWithHREF:href];
}

- (RDResource *)resourceForLink:(RDLink *)link {
    return [_fetcher resourceForLink:link];
}

- (RDResource *)resourceForHREF:(NSString *)href {
    RDLink *link = [self linkWithHREF:href];
    if (link) {
        // Keep the requested fragment/query out of the fetched resource, but use the manifest metadata.
        if (![link.href isEqualToString:[RDHREF pathOfHREF:href]] && [RDHREF HREF:link.href isEquivalentTo:href]) {
            link = [link copyWithHREF:[RDHREF pathOfHREF:href]];
        }
        return [self resourceForLink:link];
    }
    return [_fetcher resourceForHREF:[RDHREF pathOfHREF:href]];
}

- (BOOL)conformsToProfile:(NSString *)profile {
    return [_manifest conformsToProfile:profile];
}

#pragma mark - Positions

- (NSArray<NSArray<RDLocator *> *> *)positionsByReadingOrder {
    [_positionsLock lock];
    NSArray *result = _positionsByReadingOrder;
    if (!result) {
        result = [_positionsService positionsByReadingOrder] ?: @[];
        _positionsByReadingOrder = result;
    }
    [_positionsLock unlock];
    return result;
}

- (NSArray<RDLocator *> *)positions {
    NSMutableArray *all = [NSMutableArray array];
    for (NSArray<RDLocator *> *group in self.positionsByReadingOrder) {
        [all addObjectsFromArray:group];
    }
    return all;
}

- (NSUInteger)totalPositionCount {
    NSUInteger count = 0;
    for (NSArray *group in self.positionsByReadingOrder) {
        count += group.count;
    }
    return count;
}

- (NSNumber *)totalProgressionForReadingOrderIndex:(NSUInteger)index progression:(double)progression {
    NSArray<NSArray<RDLocator *> *> *byResource = self.positionsByReadingOrder;
    progression = MAX(0, MIN(1, progression));
    if (index >= byResource.count) {
        // Without positions, approximate using the reading order.
        NSUInteger count = self.readingOrder.count;
        if (count == 0 || index >= count) {
            return nil;
        }
        return @(((double)index + progression) / (double)count);
    }
    NSUInteger total = [self totalPositionCount];
    NSArray<RDLocator *> *positions = byResource[index];
    if (total == 0 || positions.count == 0) {
        return nil;
    }
    double firstPosition = positions.firstObject.locations.position.doubleValue;
    if (firstPosition < 1) {
        NSUInteger before = 0;
        for (NSUInteger i = 0; i < index; i++) {
            before += byResource[i].count;
        }
        firstPosition = before + 1;
    }
    double value = (firstPosition - 1 + progression * (double)positions.count) / (double)total;
    return @(MAX(0, MIN(1, value)));
}

- (RDLocator *)positionForReadingOrderIndex:(NSUInteger)index progression:(double)progression {
    NSArray<NSArray<RDLocator *> *> *byResource = self.positionsByReadingOrder;
    if (index >= byResource.count) {
        return nil;
    }
    NSArray<RDLocator *> *positions = byResource[index];
    if (positions.count == 0) {
        return nil;
    }
    progression = MAX(0, MIN(1, progression));
    NSUInteger positionIndex = (NSUInteger)floor(progression * (double)positions.count);
    positionIndex = MIN(positionIndex, positions.count - 1);
    return positions[positionIndex];
}

#pragma mark - Cover

- (NSData *)coverData {
    return [_coverService coverData];
}

#pragma mark - Locators

- (RDLocator *)locate:(RDLocator *)locator {
    return [_locatorService locate:locator];
}

- (RDLocator *)locateProgression:(double)totalProgression {
    return [_locatorService locateProgression:totalProgression];
}

- (RDLocator *)locatorFromLink:(RDLink *)link {
    return [_locatorService locateLink:link];
}

static RDLink *RDDeepestTOCLink(NSArray<RDLink *> *links, NSString *href, BOOL exact) {
    RDLink *found = nil;
    for (RDLink *link in links) {
        RDLink *deeper = RDDeepestTOCLink(link.children, href, exact);
        if (deeper) {
            return deeper;
        }
        if (!found) {
            BOOL matches = exact ? [link.href isEqualToString:href] : [RDHREF HREF:link.href isEquivalentTo:href];
            if (matches) {
                found = link;
            }
        }
    }
    return found;
}

- (NSString *)tableOfContentsTitleForHREF:(NSString *)href {
    if (href.length == 0) {
        return nil;
    }
    RDLink *link = RDDeepestTOCLink(self.tableOfContents, href, YES) ?: RDDeepestTOCLink(self.tableOfContents, href, NO);
    return link.title;
}

#pragma mark - Services

- (BOOL)isSearchable {
    return _searchService != nil;
}

- (id<RDSearchService>)searchService {
    return _searchService;
}

- (id<RDPositionsService>)positionsService {
    return _positionsService;
}

- (id<RDCoverService>)coverService {
    return _coverService;
}

- (id<RDLocatorService>)locatorService {
    return _locatorService;
}

- (id<RDPublicationService>)serviceForKey:(NSString *)key {
    return _customServices[key];
}

- (void)close {
    if (_closed) {
        return;
    }
    _closed = YES;
    NSMutableArray<id<RDPublicationService>> *services = [NSMutableArray array];
    if (_positionsService) [services addObject:_positionsService];
    if (_coverService) [services addObject:_coverService];
    if (_locatorService) [services addObject:_locatorService];
    if (_searchService) [services addObject:_searchService];
    [services addObjectsFromArray:_customServices.allValues];
    for (id<RDPublicationService> service in services) {
        if ([service respondsToSelector:@selector(close)]) {
            [service close];
        }
    }
    [_fetcher close];
}

- (void)dealloc {
    [self close];
}

@end
