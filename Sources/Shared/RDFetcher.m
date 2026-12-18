//
//  RDFetcher.m
//  ReadiumOC
//

#import "RDFetcher.h"
#import "RDError.h"
#import "RDHREF.h"

static RDResource *RDNotFoundResource(RDLink *link) {
    return [[RDFailureResource alloc] initWithLink:link
                                             error:RDMakeError(RDErrorNotFound, [NSString stringWithFormat:@"Resource not found: %@", link.href])];
}

@implementation RDFetcher

- (NSArray<RDLink *> *)links {
    return @[];
}

- (RDResource *)resourceForLink:(RDLink *)link {
    return RDNotFoundResource(link);
}

- (RDResource *)resourceForHREF:(NSString *)href {
    RDLink *link = [self.links rd_firstLinkWithHREF:href] ?: [RDLink linkWithHREF:href];
    return [self resourceForLink:link];
}

- (void)close {
}

@end

@implementation RDEmptyFetcher
@end

#pragma mark - RDFileFetcher

@implementation RDFileFetcher {
    NSDictionary<NSString *, NSURL *> *_paths;
    NSArray<RDLink *> *_links;
    NSHashTable<RDResource *> *_openedResources;
}

- (instancetype)initWithHREF:(NSString *)href fileURL:(NSURL *)fileURL {
    if ((self = [super init])) {
        _paths = @{ href : fileURL };
        _openedResources = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    if ((self = [super init])) {
        _paths = @{ @"" : directoryURL };
        _openedResources = [NSHashTable weakObjectsHashTable];
    }
    return self;
}

- (NSArray<RDLink *> *)links {
    @synchronized(self) {
        if (_links) {
            return _links;
        }
        NSMutableArray *links = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        for (NSString *href in [_paths.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            NSURL *url = _paths[href];
            BOOL isDirectory = NO;
            if (![fm fileExistsAtPath:url.path isDirectory:&isDirectory]) {
                continue;
            }
            if (!isDirectory) {
                [links addObject:[RDLink linkWithHREF:href type:[RDMediaType mediaTypeForPath:url.path].string]];
                continue;
            }
            NSString *rootPath = url.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
            NSDirectoryEnumerator *enumerator = [fm enumeratorAtURL:url
                                         includingPropertiesForKeys:@[ NSURLIsDirectoryKey ]
                                                            options:NSDirectoryEnumerationSkipsHiddenFiles
                                                       errorHandler:nil];
            NSMutableArray *dirLinks = [NSMutableArray array];
            for (NSURL *fileURL in enumerator) {
                NSNumber *isDir = nil;
                [fileURL getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
                if (isDir.boolValue) {
                    continue;
                }
                NSString *filePath = fileURL.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
                if (![filePath hasPrefix:rootPath]) {
                    continue;
                }
                NSString *relative = [filePath substringFromIndex:rootPath.length];
                while ([relative hasPrefix:@"/"]) {
                    relative = [relative substringFromIndex:1];
                }
                NSString *fullHREF = href.length > 0 ? [href stringByAppendingPathComponent:relative] : relative;
                [dirLinks addObject:[RDLink linkWithHREF:fullHREF type:[RDMediaType mediaTypeForPath:relative].string]];
            }
            [dirLinks sortUsingComparator:^NSComparisonResult(RDLink *a, RDLink *b) {
                return [a.href localizedStandardCompare:b.href];
            }];
            [links addObjectsFromArray:dirLinks];
        }
        _links = links;
        return links;
    }
}

- (RDResource *)resourceForLink:(RDLink *)link {
    NSString *linkHREF = [RDHREF pathOfHREF:link.href];
    while ([linkHREF hasPrefix:@"/"]) {
        linkHREF = [linkHREF substringFromIndex:1];
    }
    for (NSString *href in _paths) {
        NSURL *url = _paths[href];
        NSURL *fileURL = nil;
        if ([linkHREF isEqualToString:href]) {
            fileURL = url;
        } else if (href.length == 0 || [linkHREF hasPrefix:[href stringByAppendingString:@"/"]]) {
            NSString *relative = href.length == 0 ? linkHREF : [linkHREF substringFromIndex:href.length + 1];
            NSURL *candidate = [url URLByAppendingPathComponent:relative].URLByStandardizingPath;
            // Prevents escaping the root directory.
            if ([candidate.path hasPrefix:url.URLByStandardizingPath.path]) {
                fileURL = candidate;
            }
        }
        BOOL isDirectory = NO;
        if (fileURL && [[NSFileManager defaultManager] fileExistsAtPath:fileURL.path isDirectory:&isDirectory] && !isDirectory) {
            RDResource *resource = [[RDFileResource alloc] initWithLink:link fileURL:fileURL];
            @synchronized(self) {
                [_openedResources addObject:resource];
            }
            return resource;
        }
    }
    return RDNotFoundResource(link);
}

- (void)close {
    @synchronized(self) {
        for (RDResource *resource in _openedResources.allObjects) {
            [resource close];
        }
        [_openedResources removeAllObjects];
    }
}

@end

#pragma mark - RDArchiveFetcher

@interface RDZIPEntryResource : RDResource
- (instancetype)initWithLink:(RDLink *)link archive:(RDZIPArchive *)archive entry:(RDZIPEntry *)entry;
@end

@implementation RDZIPEntryResource {
    RDZIPArchive *_archive;
    RDZIPEntry *_entry;
}

- (instancetype)initWithLink:(RDLink *)link archive:(RDZIPArchive *)archive entry:(RDZIPEntry *)entry {
    if ((self = [super initWithLink:link])) {
        _archive = archive;
        _entry = entry;
    }
    return self;
}

- (long long)lengthWithError:(NSError **)error {
    return (long long)_entry.uncompressedSize;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    return [_archive readEntry:_entry range:range error:error];
}

@end

@implementation RDArchiveFetcher {
    NSArray<RDLink *> *_links;
}

- (instancetype)initWithArchive:(RDZIPArchive *)archive {
    if ((self = [super init])) {
        _archive = archive;
    }
    return self;
}

+ (instancetype)fetcherWithArchiveURL:(NSURL *)url error:(NSError **)error {
    RDZIPArchive *archive = [RDZIPArchive archiveWithURL:url error:error];
    return archive ? [[self alloc] initWithArchive:archive] : nil;
}

- (NSArray<RDLink *> *)links {
    @synchronized(self) {
        if (!_links) {
            NSMutableArray *links = [NSMutableArray array];
            for (RDZIPEntry *entry in self.archive.entries) {
                if (entry.isDirectory) {
                    continue;
                }
                RDLink *link = [RDLink linkWithHREF:entry.path type:[RDMediaType mediaTypeForPath:entry.path].string];
                [link addProperties:@{ @"archive" : @{ @"entryLength" : @(entry.isCompressed ? entry.compressedSize : entry.uncompressedSize),
                                                       @"isEntryCompressed" : @(entry.isCompressed) } }];
                [links addObject:link];
            }
            _links = links;
        }
        return _links;
    }
}

- (RDResource *)resourceForLink:(RDLink *)link {
    NSString *path = [RDHREF pathOfHREF:link.href];
    RDZIPEntry *entry = [self.archive entryWithPath:path];
    if (!entry || entry.isDirectory) {
        return RDNotFoundResource(link);
    }
    RDLink *resourceLink = link;
    if (!link.properties.archive) {
        resourceLink = [link copy];
        [resourceLink addProperties:@{ @"archive" : @{ @"entryLength" : @(entry.isCompressed ? entry.compressedSize : entry.uncompressedSize),
                                                       @"isEntryCompressed" : @(entry.isCompressed) } }];
    }
    return [[RDZIPEntryResource alloc] initWithLink:resourceLink archive:self.archive entry:entry];
}

- (void)close {
    [self.archive close];
}

@end

#pragma mark - RDDataFetcher

@implementation RDDataFetcher {
    NSDictionary<NSString *, NSData *> *_resources;
    RDFetcher *_fallback;
}

- (instancetype)initWithResources:(NSDictionary<NSString *, NSData *> *)resources fallback:(RDFetcher *)fallback {
    if ((self = [super init])) {
        _resources = [resources copy];
        _fallback = fallback;
    }
    return self;
}

- (NSArray<RDLink *> *)links {
    NSMutableArray *links = [NSMutableArray array];
    for (NSString *href in [_resources.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [links addObject:[RDLink linkWithHREF:href type:[RDMediaType mediaTypeForPath:href].string]];
    }
    [links addObjectsFromArray:_fallback.links ?: @[]];
    return links;
}

- (RDResource *)resourceForLink:(RDLink *)link {
    NSData *data = _resources[[RDHREF pathOfHREF:link.href]];
    if (data) {
        return [[RDDataResource alloc] initWithLink:link data:data];
    }
    return _fallback ? [_fallback resourceForLink:link] : RDNotFoundResource(link);
}

- (void)close {
    [_fallback close];
}

@end

#pragma mark - RDTransformingFetcher

@implementation RDTransformingFetcher {
    NSArray<RDResourceTransformer> *_transformers;
}

- (instancetype)initWithFetcher:(RDFetcher *)fetcher transformers:(NSArray<RDResourceTransformer> *)transformers {
    if ((self = [super init])) {
        _fetcher = fetcher;
        _transformers = [transformers copy];
    }
    return self;
}

- (NSArray<RDLink *> *)links {
    return self.fetcher.links;
}

- (RDResource *)resourceForLink:(RDLink *)link {
    RDResource *resource = [self.fetcher resourceForLink:link];
    for (RDResourceTransformer transformer in _transformers) {
        resource = transformer(resource);
    }
    return resource;
}

- (void)close {
    [self.fetcher close];
}

@end

#pragma mark - RDRoutingFetcher

@implementation RDRoutingFetcher {
    NSArray<RDFetcher *> *_fetchers;
}

- (instancetype)initWithFetchers:(NSArray<RDFetcher *> *)fetchers {
    if ((self = [super init])) {
        _fetchers = [fetchers copy];
    }
    return self;
}

- (NSArray<RDLink *> *)links {
    NSMutableArray *links = [NSMutableArray array];
    for (RDFetcher *fetcher in _fetchers) {
        [links addObjectsFromArray:fetcher.links];
    }
    return links;
}

- (RDResource *)resourceForLink:(RDLink *)link {
    RDResource *last = nil;
    for (RDFetcher *fetcher in _fetchers) {
        RDResource *resource = [fetcher resourceForLink:link];
        if (![resource isKindOfClass:[RDFailureResource class]]) {
            return resource;
        }
        last = resource;
    }
    return last ?: RDNotFoundResource(link);
}

- (void)close {
    for (RDFetcher *fetcher in _fetchers) {
        [fetcher close];
    }
}

@end
