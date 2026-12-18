//
//  RDEPUBNavigationParser.h
//  ReadiumOC
//
//  Parses the navigation documents of an EPUB: EPUB 3 Navigation Document and EPUB 2 NCX.
//

#import <Foundation/Foundation.h>
#import "ReadiumOCShared.h"
#import "RDXMLDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDEPUBNavigationParser : NSObject

/// Parses the `<nav>` elements of an EPUB 3 Navigation Document.
/// @param href HREF of the navigation document, used to resolve the links.
/// @return Links indexed by `epub:type` (`toc`, `page-list`, `landmarks`, `lot`, `loi`...).
+ (NSDictionary<NSString *, NSArray<RDLink *> *> *)parseNavigationDocument:(NSData *)data href:(NSString *)href;

/// Parses an NCX document.
/// @return Links indexed by `toc` and `page-list`.
+ (NSDictionary<NSString *, NSArray<RDLink *> *> *)parseNCX:(NSData *)data href:(NSString *)href;

@end

NS_ASSUME_NONNULL_END
