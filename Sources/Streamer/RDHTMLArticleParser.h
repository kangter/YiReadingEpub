//
//  RDHTMLArticleParser.h
//  ReadiumOC
//
//  Opens a standalone HTML document (e.g. a saved web article) as a single-resource publication,
//  rendered by the EPUB navigator. The HTML is sanitized so that it plays well with the navigator:
//  scripts are removed, absolute font sizes become relative, media are kept inside the page and the
//  `alt` texts of the images are displayed as captions.
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

/// Profile of the publications created by `RDHTMLArticleParser`.
FOUNDATION_EXPORT NSString *const RDProfileHTMLArticle;

@interface RDHTMLArticleParser : NSObject <RDPublicationParser>

/// HREF of the article in the reading order of the publication.
@property (class, nonatomic, readonly) NSString *articleHREF;

/// Decodes HTML bytes, using the BOM, the declared charset, then UTF-8 and GB18030 as fallbacks.
+ (nullable NSString *)stringFromHTMLData:(NSData *)data;

/// Returns a sanitized, UTF-8 declared HTML document suitable for the EPUB navigator.
+ (NSString *)sanitizedHTMLFromString:(NSString *)html;

@end

NS_ASSUME_NONNULL_END
