//
//  RDPDFParser.h
//  ReadiumOC
//
//  Parses a PDF document into a Readium publication, using PDFKit.
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDPDFParser : NSObject <RDPublicationParser>
@end

/// Positions of a PDF publication: one position per page.
@interface RDPDFPositionsService : NSObject <RDPositionsService>
- (instancetype)initWithLink:(RDLink *)link pageCount:(NSUInteger)pageCount;
@end

/// Search service using PDFKit's text search.
@interface RDPDFSearchService : NSObject <RDSearchService>
- (instancetype)initWithPublication:(RDPublication *)publication fileURL:(NSURL *)fileURL;
@end

/// Renders a page of a PDF document as a PNG image, fitting in `maxDimension` points.
FOUNDATION_EXPORT NSData *_Nullable RDPDFRenderPagePNG(NSURL *fileURL, NSUInteger pageIndex, CGFloat maxDimension);

NS_ASSUME_NONNULL_END
