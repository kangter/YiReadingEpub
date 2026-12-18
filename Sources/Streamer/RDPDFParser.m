//
//  RDPDFParser.m
//  ReadiumOC
//

#import "RDPDFParser.h"
#import <PDFKit/PDFKit.h>
#import <ImageIO/ImageIO.h>

#pragma mark - Rendering

NSData *RDPDFRenderPagePNG(NSURL *fileURL, NSUInteger pageIndex, CGFloat maxDimension) {
    CGPDFDocumentRef document = CGPDFDocumentCreateWithURL((__bridge CFURLRef)fileURL);
    if (!document) {
        return nil;
    }
    NSData *result = nil;
    CGPDFPageRef page = CGPDFDocumentGetPage(document, pageIndex + 1);
    if (page) {
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
        int rotation = CGPDFPageGetRotationAngle(page);
        CGSize pageSize = (rotation % 180 == 0) ? box.size : CGSizeMake(box.size.height, box.size.width);
        CGFloat scale = MIN(maxDimension / MAX(pageSize.width, 1), maxDimension / MAX(pageSize.height, 1));
        size_t width = (size_t)MAX(1, floor(pageSize.width * scale));
        size_t height = (size_t)MAX(1, floor(pageSize.height * scale));
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, colorSpace, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(colorSpace);
        if (context) {
            CGContextSetRGBFillColor(context, 1, 1, 1, 1);
            CGContextFillRect(context, CGRectMake(0, 0, width, height));
            CGAffineTransform transform = CGPDFPageGetDrawingTransform(page, kCGPDFCropBox, CGRectMake(0, 0, width, height), 0, true);
            CGContextConcatCTM(context, transform);
            CGContextDrawPDFPage(context, page);
            CGImageRef image = CGBitmapContextCreateImage(context);
            CGContextRelease(context);
            if (image) {
                NSMutableData *data = [NSMutableData data];
                CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, CFSTR("public.png"), 1, NULL);
                if (destination) {
                    CGImageDestinationAddImage(destination, image, NULL);
                    if (CGImageDestinationFinalize(destination)) {
                        result = data;
                    }
                    CFRelease(destination);
                }
                CGImageRelease(image);
            }
        }
    }
    CGPDFDocumentRelease(document);
    return result;
}

#pragma mark - Services

@implementation RDPDFPositionsService {
    RDLink *_link;
    NSUInteger _pageCount;
}

- (instancetype)initWithLink:(RDLink *)link pageCount:(NSUInteger)pageCount {
    if ((self = [super init])) {
        _link = link;
        _pageCount = pageCount;
    }
    return self;
}

- (NSArray<NSArray<RDLocator *> *> *)positionsByReadingOrder {
    NSMutableArray *positions = [NSMutableArray arrayWithCapacity:_pageCount];
    for (NSUInteger i = 0; i < _pageCount; i++) {
        RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@((double)i / (double)_pageCount)
                                                                    totalProgression:@((double)i / (double)_pageCount)
                                                                            position:@(i + 1)];
        locations.fragments = @[ [NSString stringWithFormat:@"page=%lu", (unsigned long)(i + 1)] ];
        [positions addObject:[[RDLocator alloc] initWithHREF:_link.href type:RDMediaType.PDF.string title:nil locations:locations text:nil]];
    }
    return @[ positions ];
}

@end

@interface RDPDFCoverService : NSObject <RDCoverService>
@property (nonatomic, strong) NSURL *fileURL;
@end

@implementation RDPDFCoverService {
    NSData *_cover;
    BOOL _rendered;
}

- (NSData *)coverData {
    @synchronized(self) {
        if (!_rendered) {
            _rendered = YES;
            _cover = RDPDFRenderPagePNG(_fileURL, 0, 600);
        }
        return _cover;
    }
}

@end

/// Title of the last table of contents entry starting before the given page.
static NSString *RDPDFTitleForPage(NSArray<RDLink *> *flatTOC, NSUInteger page) {
    NSString *title = nil;
    NSUInteger bestPage = 0;
    for (RDLink *link in flatTOC) {
        NSString *fragment = link.fragment;
        if (![fragment hasPrefix:@"page="]) {
            continue;
        }
        NSUInteger linkPage = (NSUInteger)[[fragment substringFromIndex:5] integerValue];
        if (linkPage <= page && linkPage >= bestPage) {
            bestPage = linkPage;
            title = link.title;
        }
    }
    return title;
}

@interface RDPDFSearchService ()
@property (nonatomic, weak) RDPublication *publication;
@end

@implementation RDPDFSearchService {
    NSURL *_fileURL;
    dispatch_queue_t _queue;
}

- (instancetype)initWithPublication:(RDPublication *)publication fileURL:(NSURL *)fileURL {
    if ((self = [super init])) {
        _publication = publication;
        _fileURL = fileURL;
        _queue = dispatch_queue_create("org.readium.oc.pdf-search", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (RDSearchOptions *)defaultOptions {
    return [[RDSearchOptions alloc] init];
}

- (id<RDCancellable>)searchWithQuery:(NSString *)query
                             options:(RDSearchOptions *)options
                           onResults:(RDSearchResultsBlock)onResults
                          completion:(RDSearchCompletionBlock)completion {
    RDCancellableToken *token = [[RDCancellableToken alloc] init];
    RDSearchOptions *opts = [options copy] ?: self.defaultOptions;
    RDPublication *publication = self.publication;
    RDLink *link = publication.readingOrder.firstObject;
    NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0 || !link) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil);
        });
        return token;
    }
    NSURL *fileURL = _fileURL;
    NSArray<RDLink *> *flatTOC = [publication.tableOfContents rd_flattenedLinks];
    dispatch_async(_queue, ^{
        PDFDocument *document = [[PDFDocument alloc] initWithURL:fileURL];
        NSStringCompareOptions compare = 0;
        if (!opts.caseSensitive) compare |= NSCaseInsensitiveSearch;
        if (!opts.diacriticSensitive) compare |= NSDiacriticInsensitiveSearch;
        NSUInteger total = 0;
        NSUInteger pageCount = document.pageCount;
        for (NSUInteger pageIndex = 0; pageIndex < pageCount && !token.isCancelled; pageIndex++) {
            PDFPage *page = [document pageAtIndex:pageIndex];
            NSString *text = page.string;
            if (text.length == 0) {
                continue;
            }
            NSMutableArray *batch = [NSMutableArray array];
            NSRange searchRange = NSMakeRange(0, text.length);
            while (searchRange.length > 0) {
                NSRange match = [text rangeOfString:trimmed options:compare range:searchRange];
                if (match.location == NSNotFound) {
                    break;
                }
                searchRange = NSMakeRange(NSMaxRange(match), text.length - NSMaxRange(match));
                NSUInteger beforeStart = match.location > 60 ? match.location - 60 : 0;
                NSUInteger afterEnd = MIN(text.length, NSMaxRange(match) + 60);
                RDLocatorText *locatorText = [RDLocatorText textWithBefore:[text substringWithRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(beforeStart, match.location - beforeStart)]]
                                                                 highlight:[text substringWithRange:match]
                                                                     after:[text substringWithRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(NSMaxRange(match), afterEnd - NSMaxRange(match))]]];
                RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@((double)pageIndex / (double)pageCount)
                                                                            totalProgression:@((double)pageIndex / (double)pageCount)
                                                                                    position:@(pageIndex + 1)];
                locations.fragments = @[ [NSString stringWithFormat:@"page=%lu", (unsigned long)(pageIndex + 1)] ];
                [batch addObject:[[RDLocator alloc] initWithHREF:link.href
                                                            type:RDMediaType.PDF.string
                                                           title:RDPDFTitleForPage(flatTOC, pageIndex + 1)
                                                       locations:locations
                                                            text:locatorText]];
                total++;
                if (opts.maxResults > 0 && total >= opts.maxResults) {
                    break;
                }
            }
            if (batch.count > 0) {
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

#pragma mark - Parser

@implementation RDPDFParser

- (NSArray<RDLink *> *)linksFromOutline:(PDFOutline *)outline document:(PDFDocument *)document href:(NSString *)href {
    NSMutableArray *links = [NSMutableArray array];
    for (NSUInteger i = 0; i < outline.numberOfChildren; i++) {
        PDFOutline *child = [outline childAtIndex:i];
        PDFPage *page = child.destination.page;
        NSArray *children = [self linksFromOutline:child document:document href:href];
        NSString *linkHREF = href;
        if (page) {
            linkHREF = [NSString stringWithFormat:@"%@#page=%lu", href, (unsigned long)([document indexForPage:page] + 1)];
        } else if (children.count > 0) {
            linkHREF = [(RDLink *)children.firstObject href];
        }
        NSString *title = [child.label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        RDLink *link = [RDLink linkWithHREF:linkHREF type:RDMediaType.PDF.string title:title.length > 0 ? title : nil rels:nil];
        link.children = children;
        [links addObject:link];
    }
    return links;
}

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    if (![asset.mediaType matches:RDMediaType.PDF]) {
        return nil;
    }
    RDLink *pdfLink = asset.fetcher.links.firstObject;
    RDResource *resource = pdfLink ? [asset.fetcher resourceForLink:pdfLink] : nil;
    NSURL *fileURL = resource.fileURL;
    if (!fileURL) {
        RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, @"Only PDF files stored on the file system are supported"));
        return nil;
    }
    PDFDocument *document = [[PDFDocument alloc] initWithURL:fileURL];
    if (!document) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid PDF document"));
        return nil;
    }
    if (document.isLocked) {
        RDSetError(error, RDMakeError(RDErrorForbidden, @"The PDF document is protected by a password"));
        return nil;
    }
    NSUInteger pageCount = document.pageCount;
    NSString *href = pdfLink.href;
    RDLink *link = [RDLink linkWithHREF:href type:RDMediaType.PDF.string];

    NSDictionary *attributes = document.documentAttributes;
    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.conformsTo = @[ RDProfilePDF ];
    NSString *title = [attributes[PDFDocumentTitleAttribute] description];
    metadata.localizedTitle = [RDLocalizedString stringWithString:title.length > 0 ? title : asset.name];
    NSString *author = [attributes[PDFDocumentAuthorAttribute] description];
    if (author.length > 0) {
        metadata.authors = @[ [RDContributor contributorWithName:author] ];
    }
    NSString *subject = [attributes[PDFDocumentSubjectAttribute] description];
    if (subject.length > 0) {
        metadata.descriptionText = subject;
    }
    id keywords = attributes[PDFDocumentKeywordsAttribute];
    NSMutableArray *subjects = [NSMutableArray array];
    NSArray *keywordList = [keywords isKindOfClass:NSArray.class] ? keywords : ([keywords isKindOfClass:NSString.class] ? [keywords componentsSeparatedByString:@","] : @[]);
    for (id keyword in keywordList) {
        NSString *value = [[keyword description] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length > 0) {
            [subjects addObject:[[RDSubject alloc] initWithName:[RDLocalizedString stringWithString:value]]];
        }
    }
    metadata.subjects = subjects;
    if ([attributes[PDFDocumentModificationDateAttribute] isKindOfClass:NSDate.class]) {
        metadata.modified = attributes[PDFDocumentModificationDateAttribute];
    }
    if ([attributes[PDFDocumentCreationDateAttribute] isKindOfClass:NSDate.class]) {
        metadata.published = attributes[PDFDocumentCreationDateAttribute];
    }
    metadata.numberOfPages = @(pageCount);
    metadata.readingProgression = RDReadingProgressionLTR;
    metadata.presentation.layout = RDLayoutFixed;

    NSArray *toc = document.outlineRoot ? [self linksFromOutline:document.outlineRoot document:document href:href] : @[];
    RDManifest *manifest = [[RDManifest alloc] initWithMetadata:metadata links:@[] readingOrder:@[ link ] resources:@[] tableOfContents:toc subcollections:nil];

    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDPDFPositionsService alloc] initWithLink:link pageCount:pageCount];
    };
    services.coverServiceFactory = ^id<RDPublicationService>(RDPublication *publication) {
        RDPDFCoverService *cover = [[RDPDFCoverService alloc] init];
        cover.fileURL = fileURL;
        return cover;
    };
    services.searchServiceFactory = ^id<RDPublicationService>(RDPublication *publication) {
        return [[RDPDFSearchService alloc] initWithPublication:publication fileURL:fileURL];
    };
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:asset.fetcher servicesBuilder:services];
}

@end
