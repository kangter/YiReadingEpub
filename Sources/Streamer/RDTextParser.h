//
//  RDTextParser.h
//  ReadiumOC
//
//  Opens a plain text file (e.g. a web novel `.txt`) as a reflowable publication rendered by the
//  EPUB navigator. The text encoding is detected (BOM, UTF-8, GB18030, Big5...), the chapters are
//  detected from their headings (`第一章`, `第二卷`, `Chapter 1`, `序章`...) and each one is served
//  as an XHTML resource, with a table of contents.
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

/// Profile of the publications created by `RDTextParser`.
FOUNDATION_EXPORT NSString *const RDProfileText;

@interface RDTextParser : NSObject <RDPublicationParser>

/// Decodes text bytes, using the BOM, then UTF-8, GB18030 and Big5, then Foundation detection.
+ (nullable NSString *)stringFromTextData:(NSData *)data;

/// Language guessed from the scripts of the beginning of the text (`zh`, `ja`, `ko` or `en`).
+ (nullable NSString *)languageOfText:(NSString *)text;

/// Escapes `&`, `<`, `>` and `"`, and removes the characters which are invalid in XML.
+ (NSString *)escapedXHTMLString:(NSString *)string;

/// UTF-8 XHTML document, declaring the EPUB namespace so that the footnotes are recognized.
+ (NSData *)XHTMLDocumentWithTitle:(NSString *)title language:(nullable NSString *)language style:(NSString *)style body:(NSString *)body;

@end

NS_ASSUME_NONNULL_END
