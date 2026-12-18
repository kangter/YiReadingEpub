//
//  RDImageParser.m
//  ReadiumOC
//

#import "RDImageParser.h"
#import "RDXMLDocument.h"
#import "RDEPUBPositionsService.h"

static BOOL RDIsHiddenPath(NSString *path) {
    for (NSString *component in path.pathComponents) {
        if ([component hasPrefix:@"."] || [component isEqualToString:@"__MACOSX"]) {
            return YES;
        }
    }
    return NO;
}

@implementation RDImageParser

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    RDMediaType *type = asset.mediaType;
    if (![type matches:RDMediaType.CBZ] && !type.isBitmap) {
        return nil;
    }
    NSMutableArray<RDLink *> *readingOrder = [NSMutableArray array];
    for (RDLink *link in asset.fetcher.links) {
        if (RDIsHiddenPath(link.href) || !link.mediaType.isBitmap) {
            continue;
        }
        RDLink *copy = [link copy];
        // Archive properties are an implementation detail of the fetcher.
        [copy addProperties:@{ @"archive" : [NSNull null] }];
        [readingOrder addObject:copy];
    }
    [readingOrder sortUsingComparator:^NSComparisonResult(RDLink *a, RDLink *b) {
        return [a.href localizedStandardCompare:b.href];
    }];
    if (readingOrder.count == 0) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"No bitmap found in the archive"));
        return nil;
    }
    readingOrder[0].rels = [readingOrder[0].rels arrayByAddingObject:@"cover"];

    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.conformsTo = @[ RDProfileDivina ];
    metadata.localizedTitle = [RDLocalizedString stringWithString:asset.name];
    metadata.presentation.layout = RDLayoutFixed;
    metadata.readingProgression = RDReadingProgressionAuto;
    [self applyComicInfoFromFetcher:asset.fetcher toMetadata:metadata];

    RDManifest *manifest = [[RDManifest alloc] initWithMetadata:metadata links:@[] readingOrder:readingOrder resources:@[] tableOfContents:@[] subcollections:nil];
    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = [RDPerResourcePositionsService factoryWithFallbackMediaType:@"image/*"];
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:asset.fetcher servicesBuilder:services];
}

/// Reads the metadata of the optional `ComicInfo.xml` file (ComicRack format).
- (void)applyComicInfoFromFetcher:(RDFetcher *)fetcher toMetadata:(RDMetadata *)metadata {
    RDLink *comicInfo = nil;
    for (RDLink *link in fetcher.links) {
        if ([link.href.lastPathComponent caseInsensitiveCompare:@"ComicInfo.xml"] == NSOrderedSame) {
            comicInfo = link;
            break;
        }
    }
    NSData *data = comicInfo ? [[fetcher resourceForLink:comicInfo] readWithError:nil] : nil;
    RDXMLDocument *document = data ? [RDXMLDocument documentWithData:data error:nil] : nil;
    if (!document) {
        return;
    }
    RDXMLElement *root = document.root;
    NSString *title = [root firstChildNamed:@"Title"].trimmedText;
    if (title.length > 0) {
        metadata.localizedTitle = [RDLocalizedString stringWithString:title];
    }
    NSString *summary = [root firstChildNamed:@"Summary"].trimmedText;
    if (summary.length > 0) {
        metadata.descriptionText = summary;
    }
    NSString *language = [root firstChildNamed:@"LanguageISO"].trimmedText;
    if (language.length > 0) {
        metadata.languages = @[ language ];
    }
    NSArray<RDContributor *> * (^contributors)(NSString *) = ^NSArray<RDContributor *> *(NSString *name) {
        NSMutableArray *result = [NSMutableArray array];
        for (NSString *part in [[root firstChildNamed:name].trimmedText componentsSeparatedByString:@","]) {
            NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (trimmed.length > 0) {
                [result addObject:[RDContributor contributorWithName:trimmed]];
            }
        }
        return result;
    };
    metadata.authors = contributors(@"Writer");
    metadata.pencilers = contributors(@"Penciller");
    metadata.inkers = contributors(@"Inker");
    metadata.colorists = contributors(@"Colorist");
    metadata.letterers = contributors(@"Letterer");
    metadata.editors = contributors(@"Editor");
    metadata.publishers = contributors(@"Publisher");
    NSString *series = [root firstChildNamed:@"Series"].trimmedText;
    if (series.length > 0) {
        RDContributor *collection = [RDContributor contributorWithName:series];
        NSString *number = [root firstChildNamed:@"Number"].trimmedText;
        if (number.length > 0) {
            collection.position = @(number.doubleValue);
        }
        metadata.belongsToSeries = @[ collection ];
    }
    if ([[root firstChildNamed:@"Manga"].trimmedText isEqualToString:@"YesAndRightToLeft"]) {
        metadata.readingProgression = RDReadingProgressionRTL;
    }
}

@end

#pragma mark - Readium Web Publication

@implementation RDReadiumWebPubParser

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    RDMediaType *type = asset.mediaType;
    BOOL isManifestFile = type.isRWPM && type.isJSON;
    BOOL isPackage = [type matchesAny:@[ RDMediaType.readiumWebPub, RDMediaType.divina, RDMediaType.readiumAudiobook ]];
    if (!isManifestFile && !isPackage) {
        return nil;
    }

    RDFetcher *fetcher = asset.fetcher;
    NSData *data;
    NSError *readError = nil;
    if (isManifestFile) {
        data = [NSData dataWithContentsOfURL:asset.fileURL options:0 error:&readError];
        // Resources are relative to the manifest file.
        fetcher = [[RDFileFetcher alloc] initWithDirectoryURL:asset.fileURL.URLByDeletingLastPathComponent];
    } else {
        data = [[fetcher resourceForHREF:@"manifest.json"] readWithError:&readError];
    }
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&readError] : nil;
    if (!json) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, @"Cannot read the Readium Web Publication Manifest", readError));
        return nil;
    }
    NSString *baseHREF = isManifestFile ? asset.fileURL.lastPathComponent : @"manifest.json";
    RDManifest *manifest = [RDManifest manifestWithJSON:json packaged:YES baseHREF:baseHREF error:error];
    if (!manifest) {
        return nil;
    }
    if (manifest.metadata.localizedTitle == nil) {
        manifest.metadata.localizedTitle = [RDLocalizedString stringWithString:asset.name];
    }

    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    if ([manifest.readingOrder rd_allAreBitmap]) {
        manifest.metadata.presentation.layout = RDLayoutFixed;
        services.positionsServiceFactory = [RDPerResourcePositionsService factoryWithFallbackMediaType:@"image/*"];
    } else if ([manifest.readingOrder rd_allAreHTML]) {
        services.positionsServiceFactory = [RDEPUBPositionsService factory];
    }
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:fetcher servicesBuilder:services];
}

@end
