//
//  RDPublicationParser.m
//  ReadiumOC
//

#import "RDPublicationParser.h"

static id RDJSONParseData(NSData *data) {
    return data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

static BOOL RDIsIgnoredPath(NSString *path) {
    NSString *name = path.lastPathComponent;
    return [name hasPrefix:@"."] || [path hasPrefix:@"__MACOSX/"] || [name isEqualToString:@"Thumbs.db"];
}

/// Whether the first bytes of a file look like an HTML document.
static BOOL RDLooksLikeHTML(NSData *head) {
    NSString *string = [[NSString alloc] initWithData:head encoding:NSISOLatin1StringEncoding];
    if ([string hasPrefix:@"\u00EF\u00BB\u00BF"]) {
        string = [string substringFromIndex:3];
    }
    string = [string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    return [string hasPrefix:@"<!doctype html"] || [string hasPrefix:@"<html"];
}

@implementation RDPublicationAsset

- (instancetype)initWithURL:(NSURL *)url mediaType:(RDMediaType *)mediaType fetcher:(RDFetcher *)fetcher {
    if ((self = [super init])) {
        _fileURL = url;
        _mediaType = mediaType;
        _fetcher = fetcher;
        _name = url.lastPathComponent.stringByDeletingPathExtension ?: @"";
    }
    return self;
}

+ (instancetype)assetWithURL:(NSURL *)url error:(NSError **)error {
    return [self assetWithURL:url mediaType:nil error:error];
}

+ (instancetype)assetWithURL:(NSURL *)url mediaType:(RDMediaType *)mediaType error:(NSError **)error {
    BOOL isDirectory = NO;
    if (!url.isFileURL || ![[NSFileManager defaultManager] fileExistsAtPath:url.path isDirectory:&isDirectory]) {
        RDSetError(error, RDMakeError(RDErrorNotFound, [NSString stringWithFormat:@"File not found: %@", url.path]));
        return nil;
    }
    RDMediaType *type = mediaType ?: [self sniffMediaTypeOfURL:url];
    if (!type) {
        RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, [NSString stringWithFormat:@"Unknown format: %@", url.lastPathComponent]));
        return nil;
    }
    RDFetcher *fetcher;
    if (isDirectory) {
        fetcher = [[RDFileFetcher alloc] initWithDirectoryURL:url];
    } else if ([RDZIPArchive isZIPFileAtURL:url]) {
        fetcher = [RDArchiveFetcher fetcherWithArchiveURL:url error:error];
        if (!fetcher) {
            return nil;
        }
    } else {
        fetcher = [[RDFileFetcher alloc] initWithHREF:url.lastPathComponent fileURL:url];
    }
    return [[self alloc] initWithURL:url mediaType:type fetcher:fetcher];
}

#pragma mark - Sniffing

+ (RDMediaType *)sniffContainerWithPaths:(NSArray<NSString *> *)paths readEntry:(NSData * (^)(NSString *path))readEntry {
    NSSet<NSString *> *set = [NSSet setWithArray:paths];
    if ([set containsObject:@"mimetype"]) {
        NSString *mimetype = [[NSString alloc] initWithData:readEntry(@"mimetype") ?: [NSData data] encoding:NSASCIIStringEncoding];
        mimetype = [mimetype stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([mimetype isEqualToString:@"application/epub+zip"]) {
            return RDMediaType.EPUB;
        }
    }
    if ([set containsObject:@"META-INF/container.xml"]) {
        return RDMediaType.EPUB;
    }
    if ([set containsObject:@"manifest.json"]) {
        id json = RDJSONParseData(readEntry(@"manifest.json"));
        NSArray *conformsTo = RDJSONStringArray(RDJSONDictionary(json)[@"metadata"][@"conformsTo"]);
        if ([conformsTo containsObject:RDProfileDivina]) {
            return RDMediaType.divina;
        }
        if ([conformsTo containsObject:RDProfileAudiobook]) {
            return RDMediaType.readiumAudiobook;
        }
        return RDMediaType.readiumWebPub;
    }
    // Office Open XML word processing document.
    if ([set containsObject:@"[Content_Types].xml"]) {
        for (NSString *path in paths) {
            if ([path hasPrefix:@"word/"]) {
                return RDMediaType.DOCX;
            }
        }
    }
    // Comic book archive: only bitmaps (and optional metadata files).
    NSUInteger bitmaps = 0;
    BOOL onlyBitmaps = YES;
    for (NSString *path in paths) {
        if ([path hasSuffix:@"/"] || RDIsIgnoredPath(path)) {
            continue;
        }
        NSString *ext = path.pathExtension.lowercaseString;
        if ([@[ @"xml", @"txt", @"acbf", @"json", @"nfo" ] containsObject:ext]) {
            continue;
        }
        if ([RDMediaType mediaTypeForPath:path].isBitmap) {
            bitmaps++;
        } else {
            onlyBitmaps = NO;
            break;
        }
    }
    if (onlyBitmaps && bitmaps > 0) {
        return RDMediaType.CBZ;
    }
    return nil;
}

+ (RDMediaType *)sniffMediaTypeOfURL:(NSURL *)url {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDirectory = NO;
    if (![fm fileExistsAtPath:url.path isDirectory:&isDirectory]) {
        return nil;
    }

    if (isDirectory) {
        NSMutableArray<NSString *> *paths = [NSMutableArray array];
        NSString *root = url.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
        NSDirectoryEnumerator *enumerator = [fm enumeratorAtURL:url includingPropertiesForKeys:@[ NSURLIsDirectoryKey ] options:0 errorHandler:nil];
        for (NSURL *fileURL in enumerator) {
            NSNumber *dir = nil;
            [fileURL getResourceValue:&dir forKey:NSURLIsDirectoryKey error:nil];
            if (dir.boolValue) {
                continue;
            }
            NSString *path = fileURL.URLByStandardizingPath.URLByResolvingSymlinksInPath.path;
            if ([path hasPrefix:root] && path.length > root.length + 1) {
                [paths addObject:[path substringFromIndex:root.length + 1]];
            }
        }
        return [self sniffContainerWithPaths:paths readEntry:^NSData *(NSString *path) {
            return [NSData dataWithContentsOfURL:[url URLByAppendingPathComponent:path]];
        }];
    }

    // Content sniffing.
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
    NSData *head = [handle readDataOfLength:1024];
    [handle closeFile];
    if (head.length >= 5 && memcmp(head.bytes, "%PDF-", 5) == 0) {
        return RDMediaType.PDF;
    }
    if ([RDZIPArchive isZIPFileAtURL:url]) {
        RDZIPArchive *archive = [RDZIPArchive archiveWithURL:url error:nil];
        if (archive) {
            NSMutableArray<NSString *> *paths = [NSMutableArray array];
            for (RDZIPEntry *entry in archive.entries) {
                [paths addObject:entry.isDirectory && ![entry.path hasSuffix:@"/"] ? [entry.path stringByAppendingString:@"/"] : entry.path];
            }
            RDMediaType *type = [self sniffContainerWithPaths:paths readEntry:^NSData *(NSString *path) {
                RDZIPEntry *entry = [archive entryWithPath:path];
                return entry ? [archive readEntry:entry range:NSMakeRange(NSNotFound, 0) error:nil] : nil;
            }];
            [archive close];
            if (type) {
                return type;
            }
        }
    }
    RDMediaType *byExtension = [RDMediaType mediaTypeForPath:url.path];
    // A standalone HTML document is opened as an article, as well as the web pages saved with a `.doc`
    // extension by Word.
    BOOL looksLikeHTML = (!byExtension || [byExtension matches:RDMediaType.DOC]) && RDLooksLikeHTML(head);
    if (byExtension.isHTML || looksLikeHTML) {
        return RDMediaType.HTMLArticle;
    }
    if (byExtension) {
        if (byExtension.isJSON || [byExtension matches:RDMediaType.readiumWebPubManifest]) {
            id json = RDJSONParseData([NSData dataWithContentsOfURL:url]);
            NSDictionary *dict = RDJSONDictionary(json);
            if (dict[@"metadata"] && (dict[@"readingOrder"] || dict[@"spine"])) {
                return RDMediaType.readiumWebPubManifest;
            }
        }
        return byExtension;
    }
    return nil;
}

@end

@implementation RDPublicationBuilder

- (instancetype)initWithManifest:(RDManifest *)manifest fetcher:(RDFetcher *)fetcher servicesBuilder:(RDPublicationServicesBuilder *)servicesBuilder {
    if ((self = [super init])) {
        _manifest = manifest;
        _fetcher = fetcher;
        _servicesBuilder = servicesBuilder ?: [[RDPublicationServicesBuilder alloc] init];
    }
    return self;
}

- (RDPublication *)build {
    return [[RDPublication alloc] initWithManifest:_manifest fetcher:_fetcher servicesBuilder:_servicesBuilder];
}

@end
