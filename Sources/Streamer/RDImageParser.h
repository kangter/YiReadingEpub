//
//  RDImageParser.h
//  ReadiumOC
//
//  Parses a comic book archive (CBZ) or a single bitmap into an image-based publication.
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDImageParser : NSObject <RDPublicationParser>
@end

/// Parses a Readium Web Publication (packaged `.webpub`, exploded directory or standalone `manifest.json`).
@interface RDReadiumWebPubParser : NSObject <RDPublicationParser>
@end

NS_ASSUME_NONNULL_END
