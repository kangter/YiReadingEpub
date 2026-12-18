//
//  RDEPUBParser.h
//  ReadiumOC
//
//  Parses an EPUB 2 or EPUB 3 publication (packaged or exploded) into a Readium publication.
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

/// EPUB parser, equivalent of `EPUBParser` in the Readium Swift toolkit.
@interface RDEPUBParser : NSObject <RDPublicationParser>

/// Parses the metadata, manifest and spine of an OPF package document (exposed for testing).
/// @param opfHREF HREF of the package document in the container, used to resolve the relative HREFs.
/// @param encryptions Encryption properties indexed by resource HREF (from `META-INF/encryption.xml`).
/// @param displayOptions Apple iBooks display options (e.g. `fixed-layout`).
+ (nullable RDManifest *)manifestFromOPFData:(NSData *)data
                                     opfHREF:(NSString *)opfHREF
                                 encryptions:(nullable NSDictionary<NSString *, NSDictionary *> *)encryptions
                              displayOptions:(nullable NSDictionary<NSString *, NSString *> *)displayOptions
                                       error:(NSError **)error;

/// Parses `META-INF/encryption.xml`.
+ (NSDictionary<NSString *, NSDictionary *> *)encryptionsFromData:(NSData *)data;

@end

NS_ASSUME_NONNULL_END
