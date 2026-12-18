//
//  RDEPUBPositionsService.m
//  ReadiumOC
//

#import "RDEPUBPositionsService.h"

@interface RDEPUBPositionsService ()
@property (nonatomic, weak) RDPublication *publication;
@end

@implementation RDEPUBPositionsService

- (instancetype)initWithPublication:(RDPublication *)publication {
    if ((self = [super init])) {
        _publication = publication;
        _reflowablePositionLength = 1024;
    }
    return self;
}

+ (RDServiceFactory)factory {
    return ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDEPUBPositionsService alloc] initWithPublication:publication];
    };
}

- (BOOL)isFixedLayoutLink:(RDLink *)link publication:(RDPublication *)publication {
    NSString *layout = link.properties.layout;
    if (layout) {
        return RDLayoutFromString(layout) == RDLayoutFixed;
    }
    return publication.layout == RDLayoutFixed;
}

- (long long)lengthOfLink:(RDLink *)link publication:(RDPublication *)publication {
    NSNumber *originalLength = RDJSONNumber(link.properties.encrypted[@"originalLength"]);
    if (originalLength) {
        return originalLength.longLongValue;
    }
    NSNumber *entryLength = RDJSONNumber(link.properties.archive[@"entryLength"]);
    if (entryLength) {
        return entryLength.longLongValue;
    }
    RDResource *resource = [publication resourceForLink:link];
    long long length = [resource lengthWithError:nil];
    [resource close];
    return MAX(0, length);
}

- (NSArray<NSArray<RDLocator *> *> *)positionsByReadingOrder {
    RDPublication *publication = self.publication;
    if (!publication) {
        return @[];
    }
    NSUInteger positionLength = MAX((NSUInteger)1, _reflowablePositionLength);
    // First pass: number of positions in each resource.
    NSMutableArray<NSNumber *> *counts = [NSMutableArray array];
    for (RDLink *link in publication.readingOrder) {
        NSUInteger count = 1;
        if (![self isFixedLayoutLink:link publication:publication]) {
            long long length = [self lengthOfLink:link publication:publication];
            count = MAX((NSUInteger)1, (NSUInteger)ceil((double)length / (double)positionLength));
        }
        [counts addObject:@(count)];
    }
    NSUInteger total = 0;
    for (NSNumber *count in counts) {
        total += count.unsignedIntegerValue;
    }

    NSMutableArray *result = [NSMutableArray array];
    NSUInteger position = 1;
    for (NSUInteger index = 0; index < publication.readingOrder.count; index++) {
        RDLink *link = publication.readingOrder[index];
        NSUInteger count = counts[index].unsignedIntegerValue;
        NSString *title = [publication tableOfContentsTitleForHREF:link.href] ?: link.title;
        NSString *type = link.type ?: @"text/html";
        NSMutableArray *positions = [NSMutableArray arrayWithCapacity:count];
        for (NSUInteger i = 0; i < count; i++) {
            RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@((double)i / (double)count)
                                                                        totalProgression:@((double)(position - 1) / (double)total)
                                                                                position:@(position)];
            [positions addObject:[[RDLocator alloc] initWithHREF:link.href type:type title:title locations:locations text:nil]];
            position++;
        }
        [result addObject:positions];
    }
    return result;
}

@end
