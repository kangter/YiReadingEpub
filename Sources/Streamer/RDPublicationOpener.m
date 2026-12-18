//
//  RDPublicationOpener.m
//  ReadiumOC
//

#import "RDPublicationOpener.h"
#import "RDEPUBParser.h"
#import "RDPDFParser.h"
#import "RDImageParser.h"
#import "RDHTMLArticleParser.h"
#import "RDTextParser.h"
#import "RDDOCXParser.h"

@implementation RDPublicationOpener

- (instancetype)init {
    return [self initWithParsers:@[
        [[RDEPUBParser alloc] init],
        [[RDPDFParser alloc] init],
        [[RDReadiumWebPubParser alloc] init],
        [[RDImageParser alloc] init],
        [[RDHTMLArticleParser alloc] init],
        [[RDTextParser alloc] init],
        [[RDDOCXParser alloc] init],
    ]];
}

- (instancetype)initWithParsers:(NSArray<id<RDPublicationParser>> *)parsers {
    if ((self = [super init])) {
        _parsers = [parsers copy];
    }
    return self;
}

- (RDPublication *)openURL:(NSURL *)url error:(NSError **)error {
    RDPublicationAsset *asset = [RDPublicationAsset assetWithURL:url error:error];
    if (!asset) {
        return nil;
    }
    for (id<RDPublicationParser> parser in self.parsers) {
        NSError *parseError = nil;
        RDPublicationBuilder *builder = [parser parseAsset:asset error:&parseError];
        if (builder) {
            if (self.onCreatePublication) {
                self.onCreatePublication(builder, asset);
            }
            return [builder build];
        }
        if (parseError) {
            [asset.fetcher close];
            RDSetError(error, parseError);
            return nil;
        }
    }
    [asset.fetcher close];
    RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, [NSString stringWithFormat:@"Unsupported format: %@", asset.mediaType.string]));
    return nil;
}

- (void)openURL:(NSURL *)url completion:(RDPublicationOpenerCompletion)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        RDPublication *publication = [self openURL:url error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(publication, publication ? nil : error);
        });
    });
}

- (BOOL)canOpenURL:(NSURL *)url {
    RDMediaType *type = [RDPublicationAsset sniffMediaTypeOfURL:url];
    return type && (type.isPublication || type.isBitmap);
}

@end
