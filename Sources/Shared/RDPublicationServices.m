//
//  RDPublicationServices.m
//  ReadiumOC
//

#import "RDPublicationServices.h"
#import "RDPublication.h"
#import "RDError.h"
#import "RDHREF.h"

@implementation RDCancellableToken {
    BOOL _cancelled;
}

- (void)cancel {
    @synchronized(self) {
        _cancelled = YES;
    }
}

- (BOOL)isCancelled {
    @synchronized(self) {
        return _cancelled;
    }
}

@end

@implementation RDSearchOptions

- (id)copyWithZone:(NSZone *)zone {
    RDSearchOptions *o = [[RDSearchOptions alloc] init];
    o.caseSensitive = self.caseSensitive;
    o.diacriticSensitive = self.diacriticSensitive;
    o.wholeWord = self.wholeWord;
    o.maxResults = self.maxResults;
    return o;
}

@end

@implementation RDPublicationServicesBuilder {
    NSMutableDictionary<NSString *, RDServiceFactory> *_custom;
}

- (instancetype)init {
    if ((self = [super init])) {
        _custom = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSDictionary<NSString *, RDServiceFactory> *)customServiceFactories {
    return [_custom copy];
}

- (void)setFactory:(RDServiceFactory)factory forKey:(NSString *)key {
    _custom[key] = [factory copy];
}

@end

#pragma mark - RDPerResourcePositionsService

@implementation RDPerResourcePositionsService {
    NSArray<RDLink *> *_readingOrder;
    NSString *_fallbackMediaType;
}

- (instancetype)initWithReadingOrder:(NSArray<RDLink *> *)readingOrder fallbackMediaType:(NSString *)fallbackMediaType {
    if ((self = [super init])) {
        _readingOrder = [readingOrder copy];
        _fallbackMediaType = [fallbackMediaType copy];
    }
    return self;
}

+ (RDServiceFactory)factoryWithFallbackMediaType:(NSString *)fallbackMediaType {
    return ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDPerResourcePositionsService alloc] initWithReadingOrder:publication.readingOrder fallbackMediaType:fallbackMediaType];
    };
}

- (NSArray<NSArray<RDLocator *> *> *)positionsByReadingOrder {
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger count = _readingOrder.count;
    [_readingOrder enumerateObjectsUsingBlock:^(RDLink *link, NSUInteger idx, BOOL *stop) {
        RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@0
                                                                    totalProgression:@((double)idx / (double)count)
                                                                            position:@(idx + 1)];
        RDLocator *locator = [[RDLocator alloc] initWithHREF:link.href
                                                        type:link.type ?: self->_fallbackMediaType
                                                       title:link.title
                                                   locations:locations
                                                        text:nil];
        [result addObject:@[ locator ]];
    }];
    return result;
}

@end

#pragma mark - RDResourceCoverService

@interface RDResourceCoverService ()
@property (nonatomic, weak) RDPublication *publication;
@end

@implementation RDResourceCoverService

+ (RDServiceFactory)factory {
    return ^id<RDPublicationService>(RDPublication *publication) {
        RDResourceCoverService *service = [[RDResourceCoverService alloc] init];
        service.publication = publication;
        return service;
    };
}

- (NSData *)coverData {
    RDPublication *publication = self.publication;
    if (!publication) {
        return nil;
    }
    RDLink *link = [publication linkWithRel:@"cover"];
    if (!link || !link.mediaType.isBitmap) {
        for (RDLink *candidate in [publication linksWithRel:@"cover"]) {
            if (candidate.mediaType.isBitmap) {
                link = candidate;
                break;
            }
        }
    }
    if (!link && publication.readingOrder.firstObject.mediaType.isBitmap) {
        link = publication.readingOrder.firstObject;
    }
    if (!link || !link.mediaType.isBitmap) {
        return nil;
    }
    return [[publication resourceForLink:link] readWithError:nil];
}

@end

#pragma mark - RDDefaultLocatorService

@interface RDDefaultLocatorService ()
@property (nonatomic, weak) RDPublication *publication;
@end

@implementation RDDefaultLocatorService

- (instancetype)initWithPublication:(RDPublication *)publication {
    if ((self = [super init])) {
        _publication = publication;
    }
    return self;
}

+ (RDServiceFactory)factory {
    return ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDDefaultLocatorService alloc] initWithPublication:publication];
    };
}

- (RDLocator *)locate:(RDLocator *)locator {
    RDPublication *publication = self.publication;
    NSUInteger index = [publication readingOrderIndexOfHREF:locator.href];
    if (index != NSNotFound) {
        RDLink *link = publication.readingOrder[index];
        RDLocator *result = locator;
        if (![link.href isEqualToString:locator.href]) {
            result = [result copyWithHREF:link.href];
        }
        if (!result.locations.totalProgression && result.locations.progression) {
            NSNumber *total = [publication totalProgressionForReadingOrderIndex:index progression:result.locations.progression.doubleValue];
            result = [result copyByModifyingLocations:^(RDLocatorLocations *locations) {
                locations.totalProgression = total;
            }];
        }
        return result;
    }
    if (locator.locations.totalProgression) {
        return [self locateProgression:locator.locations.totalProgression.doubleValue];
    }
    return nil;
}

- (RDLocator *)locateProgression:(double)totalProgression {
    RDPublication *publication = self.publication;
    if (totalProgression < 0 || totalProgression > 1) {
        return nil;
    }
    NSArray<NSArray<RDLocator *> *> *byResource = publication.positionsByReadingOrder;
    NSInteger resourceIndex = -1;
    for (NSUInteger i = 0; i < byResource.count; i++) {
        RDLocator *first = byResource[i].firstObject;
        if (first && first.locations.totalProgression.doubleValue <= totalProgression) {
            resourceIndex = (NSInteger)i;
        }
    }
    if (resourceIndex < 0) {
        return nil;
    }
    NSArray<RDLocator *> *positions = byResource[(NSUInteger)resourceIndex];
    double start = positions.firstObject.locations.totalProgression.doubleValue;
    double end = 1.0;
    for (NSUInteger i = (NSUInteger)resourceIndex + 1; i < byResource.count; i++) {
        if (byResource[i].count > 0) {
            end = byResource[i].firstObject.locations.totalProgression.doubleValue;
            break;
        }
    }
    double progression = end > start ? MAX(0, MIN(1, (totalProgression - start) / (end - start))) : 0;
    RDLocator *position = positions.firstObject;
    for (RDLocator *candidate in positions) {
        if (candidate.locations.totalProgression.doubleValue <= totalProgression) {
            position = candidate;
        }
    }
    return [position copyByModifyingLocations:^(RDLocatorLocations *locations) {
        locations.progression = @(progression);
        locations.totalProgression = @(totalProgression);
    }];
}

- (RDLocator *)locateLink:(RDLink *)link {
    RDPublication *publication = self.publication;
    NSUInteger index = [publication readingOrderIndexOfHREF:link.href];
    RDLink *resourceLink = index != NSNotFound ? publication.readingOrder[index] : [publication linkWithHREF:link.hrefWithoutFragment];
    if (!resourceLink) {
        return nil;
    }
    NSString *fragment = link.fragment;
    RDLocatorLocations *locations = [[RDLocatorLocations alloc] init];
    if (fragment) {
        locations.fragments = @[ fragment ];
    } else {
        locations.progression = @0;
    }
    if (index != NSNotFound && index < publication.positionsByReadingOrder.count) {
        RDLocator *first = publication.positionsByReadingOrder[index].firstObject;
        locations.position = first.locations.position;
        if (!fragment) {
            locations.totalProgression = first.locations.totalProgression;
        }
    }
    NSString *type = resourceLink.type ?: resourceLink.mediaType.string ?: @"text/html";
    return [[RDLocator alloc] initWithHREF:resourceLink.href
                                      type:type
                                     title:link.title ?: [publication tableOfContentsTitleForHREF:link.href]
                                 locations:locations
                                      text:nil];
}

@end

#pragma mark - RDHTMLTextExtractor

@implementation RDHTMLTextExtractor

+ (NSString *)replace:(NSString *)pattern in:(NSString *)string with:(NSString *)template {
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                           options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators
                                                                             error:nil];
    return [regex stringByReplacingMatchesInString:string options:0 range:NSMakeRange(0, string.length) withTemplate:template];
}

+ (NSString *)textFromHTML:(NSString *)html {
    NSString *body = html;
    NSRange bodyStart = [html rangeOfString:@"<body" options:NSCaseInsensitiveSearch];
    if (bodyStart.location != NSNotFound) {
        NSRange tagEnd = [html rangeOfString:@">" options:0 range:NSMakeRange(bodyStart.location, html.length - bodyStart.location)];
        NSRange bodyEnd = [html rangeOfString:@"</body" options:NSCaseInsensitiveSearch | NSBackwardsSearch];
        if (tagEnd.location != NSNotFound) {
            NSUInteger start = NSMaxRange(tagEnd);
            NSUInteger end = (bodyEnd.location != NSNotFound && bodyEnd.location > start) ? bodyEnd.location : html.length;
            body = [html substringWithRange:NSMakeRange(start, end - start)];
        }
    }
    body = [self replace:@"<!--.*?-->" in:body with:@""];
    body = [self replace:@"<script\\b.*?</script\\s*>" in:body with:@""];
    body = [self replace:@"<style\\b.*?</style\\s*>" in:body with:@""];
    body = [self replace:@"<!\\[CDATA\\[(.*?)\\]\\]>" in:body with:@"$1"];
    body = [self replace:@"<[^>]*>" in:body with:@""];
    body = [self decodeHTMLEntities:body];
    return [self collapseWhitespaces:body];
}

+ (NSString *)collapseWhitespaces:(NSString *)string {
    NSString *collapsed = [self replace:@"\\s+" in:string with:@" "];
    return [collapsed stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

+ (NSString *)decodeHTMLEntities:(NSString *)string {
    if ([string rangeOfString:@"&"].location == NSNotFound) {
        return string;
    }
    static NSDictionary<NSString *, NSString *> *named;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        named = @{
            @"amp" : @"&", @"lt" : @"<", @"gt" : @">", @"quot" : @"\"", @"apos" : @"'", @"nbsp" : @"\u00A0",
            @"mdash" : @"\u2014", @"ndash" : @"\u2013", @"hellip" : @"\u2026", @"lsquo" : @"\u2018",
            @"rsquo" : @"\u2019", @"ldquo" : @"\u201C", @"rdquo" : @"\u201D", @"copy" : @"\u00A9",
            @"reg" : @"\u00AE", @"trade" : @"\u2122", @"middot" : @"\u00B7", @"bull" : @"\u2022",
            @"laquo" : @"\u00AB", @"raquo" : @"\u00BB", @"shy" : @"\u00AD", @"emsp" : @"\u2003",
            @"ensp" : @"\u2002", @"thinsp" : @"\u2009", @"times" : @"\u00D7", @"deg" : @"\u00B0",
            @"eacute" : @"\u00E9", @"egrave" : @"\u00E8", @"agrave" : @"\u00E0", @"ccedil" : @"\u00E7",
        };
    });
    NSMutableString *result = [NSMutableString stringWithCapacity:string.length];
    NSScanner *scanner = [NSScanner scannerWithString:string];
    scanner.charactersToBeSkipped = nil;
    while (!scanner.isAtEnd) {
        NSString *chunk = nil;
        if ([scanner scanUpToString:@"&" intoString:&chunk]) {
            [result appendString:chunk];
        }
        if (scanner.isAtEnd) {
            break;
        }
        NSUInteger ampLocation = scanner.scanLocation;
        NSRange semicolon = [string rangeOfString:@";" options:0 range:NSMakeRange(ampLocation, MIN((NSUInteger)12, string.length - ampLocation))];
        if (semicolon.location == NSNotFound) {
            [result appendString:@"&"];
            scanner.scanLocation = ampLocation + 1;
            continue;
        }
        NSString *entity = [string substringWithRange:NSMakeRange(ampLocation + 1, semicolon.location - ampLocation - 1)];
        NSString *decoded = nil;
        if ([entity hasPrefix:@"#x"] || [entity hasPrefix:@"#X"]) {
            unsigned int code = 0;
            if ([[NSScanner scannerWithString:[entity substringFromIndex:2]] scanHexInt:&code] && code > 0) {
                UTF32Char c = code;
                decoded = [[NSString alloc] initWithBytes:&c length:4 encoding:NSUTF32LittleEndianStringEncoding];
            }
        } else if ([entity hasPrefix:@"#"]) {
            int code = [[entity substringFromIndex:1] intValue];
            if (code > 0) {
                UTF32Char c = (UTF32Char)code;
                decoded = [[NSString alloc] initWithBytes:&c length:4 encoding:NSUTF32LittleEndianStringEncoding];
            }
        } else {
            decoded = named[entity];
        }
        if (decoded) {
            [result appendString:decoded];
            scanner.scanLocation = NSMaxRange(semicolon);
        } else {
            [result appendString:@"&"];
            scanner.scanLocation = ampLocation + 1;
        }
    }
    return result;
}

@end

#pragma mark - RDStringSearchService

@interface RDStringSearchService ()
@property (nonatomic, weak) RDPublication *publication;
@end

@implementation RDStringSearchService {
    dispatch_queue_t _queue;
    NSCache<NSString *, NSString *> *_textCache;
}

- (instancetype)initWithPublication:(RDPublication *)publication {
    if ((self = [super init])) {
        _publication = publication;
        _snippetLength = 60;
        _queue = dispatch_queue_create("org.readium.oc.search", DISPATCH_QUEUE_SERIAL);
        _textCache = [[NSCache alloc] init];
    }
    return self;
}

+ (RDServiceFactory)factory {
    return ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDStringSearchService alloc] initWithPublication:publication];
    };
}

- (RDSearchOptions *)defaultOptions {
    return [[RDSearchOptions alloc] init];
}

- (NSString *)textOfLink:(RDLink *)link {
    NSString *cached = [_textCache objectForKey:link.href];
    if (cached) {
        return cached;
    }
    NSString *html = [[self.publication resourceForLink:link] readAsStringWithError:nil];
    if (!html) {
        return nil;
    }
    NSString *text = [RDHTMLTextExtractor textFromHTML:html];
    [_textCache setObject:text forKey:link.href];
    return text;
}

static BOOL RDIsWordCharacter(unichar c) {
    return [NSCharacterSet.alphanumericCharacterSet characterIsMember:c];
}

- (id<RDCancellable>)searchWithQuery:(NSString *)query
                             options:(RDSearchOptions *)options
                           onResults:(RDSearchResultsBlock)onResults
                          completion:(RDSearchCompletionBlock)completion {
    RDCancellableToken *token = [[RDCancellableToken alloc] init];
    RDSearchOptions *opts = [options copy] ?: self.defaultOptions;
    NSString *trimmedQuery = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    RDPublication *publication = self.publication;
    if (trimmedQuery.length == 0 || !publication) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(trimmedQuery.length == 0 ? nil : RDMakeError(RDErrorUnavailable, @"Publication closed"));
        });
        return token;
    }

    dispatch_async(_queue, ^{
        NSStringCompareOptions compareOptions = 0;
        if (!opts.caseSensitive) {
            compareOptions |= NSCaseInsensitiveSearch;
        }
        if (!opts.diacriticSensitive) {
            compareOptions |= NSDiacriticInsensitiveSearch;
        }
        NSUInteger total = 0;
        NSArray<RDLink *> *readingOrder = publication.readingOrder;
        for (NSUInteger index = 0; index < readingOrder.count; index++) {
            if (token.isCancelled) {
                break;
            }
            RDLink *link = readingOrder[index];
            if (!link.mediaType.isHTML) {
                continue;
            }
            NSString *text = [self textOfLink:link];
            if (text.length == 0) {
                continue;
            }
            NSString *title = [publication tableOfContentsTitleForHREF:link.href] ?: link.title;
            NSMutableArray *batch = [NSMutableArray array];
            NSRange searchRange = NSMakeRange(0, text.length);
            while (searchRange.length > 0) {
                NSRange match = [text rangeOfString:trimmedQuery options:compareOptions range:searchRange];
                if (match.location == NSNotFound) {
                    break;
                }
                searchRange = NSMakeRange(NSMaxRange(match), text.length - NSMaxRange(match));
                if (opts.wholeWord) {
                    BOOL startOK = match.location == 0 || !RDIsWordCharacter([text characterAtIndex:match.location - 1]);
                    BOOL endOK = NSMaxRange(match) >= text.length || !RDIsWordCharacter([text characterAtIndex:NSMaxRange(match)]);
                    if (!startOK || !endOK) {
                        continue;
                    }
                }
                NSUInteger beforeStart = match.location > self.snippetLength ? match.location - self.snippetLength : 0;
                NSUInteger afterEnd = MIN(text.length, NSMaxRange(match) + self.snippetLength);
                NSRange beforeRange = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(beforeStart, match.location - beforeStart)];
                NSRange afterRange = [text rangeOfComposedCharacterSequencesForRange:NSMakeRange(NSMaxRange(match), afterEnd - NSMaxRange(match))];
                double progression = (double)match.location / (double)text.length;

                RDLocatorLocations *locations = [[RDLocatorLocations alloc] init];
                locations.progression = @(progression);
                locations.totalProgression = [publication totalProgressionForReadingOrderIndex:index progression:progression];
                locations.position = [publication positionForReadingOrderIndex:index progression:progression].locations.position;
                RDLocatorText *locatorText = [RDLocatorText textWithBefore:[text substringWithRange:beforeRange]
                                                                 highlight:[text substringWithRange:match]
                                                                     after:[text substringWithRange:afterRange]];
                RDLocator *locator = [[RDLocator alloc] initWithHREF:link.href
                                                                type:link.type ?: @"application/xhtml+xml"
                                                               title:title
                                                           locations:locations
                                                                text:locatorText];
                [batch addObject:locator];
                total++;
                if (opts.maxResults > 0 && total >= opts.maxResults) {
                    break;
                }
            }
            if (batch.count > 0 && !token.isCancelled) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!token.isCancelled) {
                        onResults(batch);
                    }
                });
            }
            if (opts.maxResults > 0 && total >= opts.maxResults) {
                break;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(token.isCancelled ? RDMakeError(RDErrorCancelled, @"Search cancelled") : nil);
        });
    });
    return token;
}

@end
