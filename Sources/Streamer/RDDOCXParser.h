//
//  RDDOCXParser.h
//  ReadiumOC
//
//  Opens a Word document (`.docx`, Office Open XML) as a reflowable publication rendered by the
//  EPUB navigator. The document is converted to XHTML: paragraphs and their alignment, headings
//  (split in chapters and listed in the table of contents), lists, tables, images, links,
//  bookmarks, footnotes and endnotes (displayed as pop-up notes) and text boxes.
//
//  Word 97-2003 binary documents (`.doc`) cannot be converted and fail with an explicit error.
//

#import <Foundation/Foundation.h>
#import "RDPublicationParser.h"

NS_ASSUME_NONNULL_BEGIN

/// Profile of the publications created by `RDDOCXParser`.
FOUNDATION_EXPORT NSString *const RDProfileDOCX;

@interface RDDOCXParser : NSObject <RDPublicationParser>

@end

NS_ASSUME_NONNULL_END
