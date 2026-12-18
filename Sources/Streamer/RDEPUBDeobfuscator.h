//
//  RDEPUBDeobfuscator.h
//  ReadiumOC
//
//  Deobfuscates the fonts of an EPUB, using the IDPF or Adobe algorithms.
//  https://www.w3.org/publishing/epub3/epub-ocf.html#sec-font-obfuscation
//

#import <Foundation/Foundation.h>
#import "ReadiumOCShared.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const RDEPUBAlgorithmIDPFObfuscation;
FOUNDATION_EXPORT NSString *const RDEPUBAlgorithmAdobeObfuscation;

@interface RDEPUBDeobfuscator : NSObject

/// @param publicationIdentifier The unique identifier of the publication (`unique-identifier` of the OPF).
- (instancetype)initWithPublicationIdentifier:(NSString *)publicationIdentifier;

/// Returns a transformer deobfuscating the resources whose link is flagged with an obfuscation algorithm.
- (RDResourceTransformer)transformer;

/// Deobfuscates the given data with the given algorithm (exposed for testing).
- (NSData *)deobfuscateData:(NSData *)data algorithm:(NSString *)algorithm;

@end

NS_ASSUME_NONNULL_END
