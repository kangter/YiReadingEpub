//
//  RDHTMLArticleParser.m
//  ReadiumOC
//

#import "RDHTMLArticleParser.h"
#import "RDEPUBPositionsService.h"

NSString *const RDProfileHTMLArticle = @"urn:x-readium-oc:profile:html-article";

/// Keeps the media inside the page, whatever their declared size.
static NSString *const RDArticleStyle =
    @"<style id=\"readium-oc-article\">"
     "img,svg,video,iframe,embed,object,table{max-width:100%!important;}"
     "img,video{height:auto!important;}"
     "iframe{border:0;}"
     "pre{white-space:pre-wrap!important;}"
     ".rd-article-caption{display:block;margin:0.4em 0 0.6em;font-size:0.85em;line-height:1.5;opacity:0.7;text-align:center;text-indent:0;}"
     "</style>";

#pragma mark - Helpers

static NSRegularExpression *RDRegex(NSString *pattern) {
    return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
}

static NSString *RDGroup(NSTextCheckingResult *match, NSUInteger index, NSString *source) {
    NSRange range = [match rangeAtIndex:index];
    return range.location == NSNotFound ? nil : [source substringWithRange:range];
}

static NSString *RDFirstGroup(NSString *string, NSString *pattern) {
    NSTextCheckingResult *match = [RDRegex(pattern) firstMatchInString:string options:0 range:NSMakeRange(0, string.length)];
    return match ? RDGroup(match, 1, string) : nil;
}

/// Replaces every match of `regex` in `string` with the result of `block`.
static void RDReplaceMatches(NSMutableString *string, NSRegularExpression *regex, NSString * (^block)(NSTextCheckingResult *match, NSString *source)) {
    NSString *source = [string copy];
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:source options:0 range:NSMakeRange(0, source.length)];
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        [string replaceCharactersInRange:match.range withString:block(match, source)];
    }
}

static void RDRemoveMatches(NSMutableString *string, NSString *pattern) {
    [RDRegex(pattern) replaceMatchesInString:string options:0 range:NSMakeRange(0, string.length) withTemplate:@""];
}

static double RDPixels(NSString *value, NSString *unit) {
    double number = value.doubleValue;
    return [unit caseInsensitiveCompare:@"pt"] == NSOrderedSame ? number * 4.0 / 3.0 : number;
}

static NSString *RDNumber(double value) {
    return [NSString stringWithFormat:@"%.4g", value];
}

/// Text of an HTML fragment: tags stripped, entities decoded and whitespace collapsed.
static NSString *RDPlainText(NSString *html) {
    if (!html) {
        return nil;
    }
    NSString *text = [RDRegex(@"<[^>]*>") stringByReplacingMatchesInString:html options:0 range:NSMakeRange(0, html.length) withTemplate:@" "];
    text = [RDHTMLTextExtractor decodeHTMLEntities:text];
    text = [RDRegex(@"\\s+") stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@" "];
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length > 0 ? text : nil;
}

/// Font size of the main text declared by the article style sheets (`body`, `div`, `p`...), 16px by default.
static double RDBaseFontSize(NSString *css) {
    NSString *pattern = @"(?:^|[\\s,}])(?:html|body|article|main|div|p)\\s*\\{[^}]*?font-size\\s*:\\s*([\\d.]+)\\s*(px|pt)";
    NSTextCheckingResult *match = [RDRegex(pattern) firstMatchInString:css options:0 range:NSMakeRange(0, css.length)];
    double size = match ? RDPixels(RDGroup(match, 1, css), RDGroup(match, 2, css)) : 0;
    return size >= 8 && size <= 40 ? size : 16;
}

/// Makes the font sizes and line heights relative, so that the font size preference of the navigator applies.
static NSString *RDRelativeCSS(NSString *css, double base) {
    NSMutableString *result = [css mutableCopy];
    RDReplaceMatches(result, RDRegex(@"font-size\\s*:\\s*([\\d.]+)\\s*(px|pt)\\b"), ^NSString *(NSTextCheckingResult *match, NSString *source) {
        double size = RDPixels(RDGroup(match, 1, source), RDGroup(match, 2, source));
        return [NSString stringWithFormat:@"font-size:%@em", RDNumber(size / base)];
    });
    RDReplaceMatches(result, RDRegex(@"line-height\\s*:\\s*([\\d.]+)\\s*(px|pt)\\b"), ^NSString *(NSTextCheckingResult *match, NSString *source) {
        double height = RDPixels(RDGroup(match, 1, source), RDGroup(match, 2, source));
        return [NSString stringWithFormat:@"line-height:%@", RDNumber(height / base)];
    });
    // `font` shorthand, e.g. `font: bold 12px/18px Helvetica`.
    RDReplaceMatches(result, RDRegex(@"(\\bfont\\s*:[^;{}]*?)([\\d.]+)\\s*(px|pt)(?:\\s*/\\s*([\\d.]+)\\s*(px|pt))?"), ^NSString *(NSTextCheckingResult *match, NSString *source) {
        NSMutableString *replacement = [RDGroup(match, 1, source) mutableCopy];
        [replacement appendFormat:@"%@em", RDNumber(RDPixels(RDGroup(match, 2, source), RDGroup(match, 3, source)) / base)];
        NSString *lineHeight = RDGroup(match, 4, source);
        if (lineHeight) {
            [replacement appendFormat:@"/%@", RDNumber(RDPixels(lineHeight, RDGroup(match, 5, source)) / base)];
        }
        return replacement;
    });
    return result;
}

/// Whether an `alt` text only names the image, e.g. `image`, `图片` or `IMG_0042.jpg`.
static BOOL RDIsPlaceholderAlt(NSString *alt) {
    static NSSet<NSString *> *placeholders;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        placeholders = [NSSet setWithArray:@[ @"image", @"img", @"photo", @"picture", @"图片", @"图", @"配图" ]];
    });
    if ([placeholders containsObject:alt.lowercaseString]) {
        return YES;
    }
    return [RDRegex(@"^[\\w.-]+\\.(?:jpe?g|png|gif|webp|svg|bmp)$") firstMatchInString:alt options:0 range:NSMakeRange(0, alt.length)] != nil;
}

/// Displays the `alt` text of the images as a caption below them. Web pages usually render it with
/// a script, which is removed by the sanitization.
static void RDAddImageCaptions(NSMutableString *html) {
    NSRegularExpression *altAttribute = RDRegex(@"\\salt\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')");
    NSRegularExpression *followingCaption = RDRegex(@"^(?:\\s|<[^>]*>)*<figcaption\\b");
    RDReplaceMatches(html, RDRegex(@"<img\\b[^>]*>"), ^NSString *(NSTextCheckingResult *match, NSString *source) {
        NSString *tag = [source substringWithRange:match.range];
        NSTextCheckingResult *attribute = [altAttribute firstMatchInString:tag options:0 range:NSMakeRange(0, tag.length)];
        NSString *alt = RDPlainText(attribute ? (RDGroup(attribute, 1, tag) ?: RDGroup(attribute, 2, tag)) : nil);
        if (!alt || RDIsPlaceholderAlt(alt)) {
            return tag;
        }
        // The page may already display the caption, in a `<figcaption>` or as the following text.
        NSRange rest = NSMakeRange(NSMaxRange(match.range), MIN(source.length - NSMaxRange(match.range), alt.length * 2 + 512));
        NSString *following = [source substringWithRange:rest];
        if ([followingCaption firstMatchInString:following options:0 range:NSMakeRange(0, following.length)] || [RDPlainText(following) hasPrefix:alt]) {
            return tag;
        }
        NSString *caption = [[alt stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"] stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
        // A `<span>` is valid in the paragraphs which usually contain the images, unlike a `<figure>`.
        return [NSString stringWithFormat:@"%@<span class=\"rd-article-caption\">%@</span>", tag, caption];
    });
}

static BOOL RDHasContent(NSString *html) {
    NSMutableString *body = [html mutableCopy];
    RDRemoveMatches(body, @"<head\\b[\\s\\S]*?</head\\s*>");
    RDRemoveMatches(body, @"<(script|style)\\b[\\s\\S]*?</\\1\\s*>");
    return RDPlainText(body) != nil || [RDRegex(@"<(img|video|svg)\\b") firstMatchInString:body options:0 range:NSMakeRange(0, body.length)] != nil;
}

#pragma mark - RDHTMLArticleParser

@implementation RDHTMLArticleParser

+ (NSString *)articleHREF {
    return @"index.html";
}

+ (NSString *)stringFromHTMLData:(NSData *)data {
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    if (length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(3, length - 3)] encoding:NSUTF8StringEncoding];
    }
    if (length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, length - 2)] encoding:NSUTF16LittleEndianStringEncoding];
    }
    if (length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, length - 2)] encoding:NSUTF16BigEndianStringEncoding];
    }

    NSMutableArray<NSNumber *> *encodings = [NSMutableArray array];
    NSString *head = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN(length, (NSUInteger)2048))] encoding:NSISOLatin1StringEncoding];
    NSString *charset = RDFirstGroup(head ?: @"", @"<meta\\b[^>]*charset\\s*=\\s*[\"']?\\s*([a-z0-9_.:-]+)");
    if (charset) {
        CFStringEncoding encoding = CFStringConvertIANACharSetNameToEncoding((__bridge CFStringRef)charset);
        if (encoding != kCFStringEncodingInvalidId) {
            [encodings addObject:@(CFStringConvertEncodingToNSStringEncoding(encoding))];
        }
    }
    [encodings addObject:@(NSUTF8StringEncoding)];
    // Most legacy Chinese pages are GBK/GB2312, which are subsets of GB18030.
    [encodings addObject:@(CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000))];
    for (NSNumber *encoding in encodings) {
        NSString *string = [[NSString alloc] initWithData:data encoding:encoding.unsignedIntegerValue];
        if (string) {
            return string;
        }
    }
    return nil;
}

+ (NSString *)sanitizedHTMLFromString:(NSString *)source {
    NSMutableString *html = [source mutableCopy];
    if ([html hasPrefix:@"\uFEFF"]) {
        [html deleteCharactersInRange:NSMakeRange(0, 1)];
    }

    // Scripts would conflict with the navigator scripts.
    RDRemoveMatches(html, @"<script\\b[^>]*>[\\s\\S]*?</script\\s*>");
    RDRemoveMatches(html, @"<script\\b[^>]*>");
    // The document is served as UTF-8, whatever its original encoding.
    RDRemoveMatches(html, @"<meta\\b[^>]*charset[^>]*>");
    // Inline event handlers.
    NSRegularExpression *handler = RDRegex(@"\\s+on[a-z]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>]+)");
    RDReplaceMatches(html, RDRegex(@"<[a-z][a-z0-9-]*\\b[^>]*>"), ^NSString *(NSTextCheckingResult *match, NSString *string) {
        NSString *tag = [string substringWithRange:match.range];
        return [handler stringByReplacingMatchesInString:tag options:0 range:NSMakeRange(0, tag.length) withTemplate:@""];
    });
    RDAddImageCaptions(html);

    // Relative font sizes, in the style sheets and the `style` attributes.
    NSRegularExpression *styleElement = RDRegex(@"(<style\\b[^>]*>)([\\s\\S]*?)(</style\\s*>)");
    NSMutableString *styleSheets = [NSMutableString string];
    for (NSTextCheckingResult *match in [styleElement matchesInString:html options:0 range:NSMakeRange(0, html.length)]) {
        [styleSheets appendString:RDGroup(match, 2, html)];
        [styleSheets appendString:@"\n"];
    }
    double base = RDBaseFontSize(styleSheets);
    RDReplaceMatches(html, styleElement, ^NSString *(NSTextCheckingResult *match, NSString *string) {
        return [NSString stringWithFormat:@"%@%@%@", RDGroup(match, 1, string), RDRelativeCSS(RDGroup(match, 2, string), base), RDGroup(match, 3, string)];
    });
    RDReplaceMatches(html, RDRegex(@"(\\sstyle\\s*=\\s*)(\"[^\"]*\"|'[^']*')"), ^NSString *(NSTextCheckingResult *match, NSString *string) {
        return [RDGroup(match, 1, string) stringByAppendingString:RDRelativeCSS(RDGroup(match, 2, string), base)];
    });

    // Document skeleton, with the UTF-8 declaration and the article style sheet.
    NSString *charsetMeta = @"<meta charset=\"utf-8\">";
    NSTextCheckingResult *head = [RDRegex(@"<head\\b[^>]*>") firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
    NSTextCheckingResult *root = [RDRegex(@"<html\\b[^>]*>") firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
    if (head) {
        NSRange headEnd = [html rangeOfString:@"</head" options:NSCaseInsensitiveSearch range:NSMakeRange(NSMaxRange(head.range), html.length - NSMaxRange(head.range))];
        [html insertString:RDArticleStyle atIndex:headEnd.location != NSNotFound ? headEnd.location : NSMaxRange(head.range)];
        [html insertString:charsetMeta atIndex:NSMaxRange(head.range)];
    } else if (root) {
        [html insertString:[NSString stringWithFormat:@"<head>%@%@</head>", charsetMeta, RDArticleStyle] atIndex:NSMaxRange(root.range)];
    } else {
        // HTML fragment.
        [html insertString:[NSString stringWithFormat:@"<html><head>%@%@</head><body>", charsetMeta, RDArticleStyle] atIndex:0];
        [html appendString:@"</body></html>"];
    }
    // Avoids the quirks mode.
    NSString *start = [html stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![start.lowercaseString hasPrefix:@"<!doctype"]) {
        [html insertString:@"<!DOCTYPE html>\n" atIndex:0];
    }
    return html;
}

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    if (![asset.mediaType matches:RDMediaType.HTMLArticle]) {
        return nil;
    }
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfURL:asset.fileURL options:NSDataReadingMappedIfSafe error:&readError];
    if (!data) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorIO, @"Cannot read the HTML article", readError));
        return nil;
    }
    NSString *source = [RDHTMLArticleParser stringFromHTMLData:data];
    if (!source) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Unknown text encoding of the HTML article"));
        return nil;
    }
    if (!RDHasContent(source)) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"The HTML article is empty"));
        return nil;
    }

    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.conformsTo = @[ RDProfileHTMLArticle ];
    NSString *title = RDPlainText(RDFirstGroup(source, @"<title\\b[^>]*>([\\s\\S]*?)</title\\s*>"))
        ?: RDPlainText(RDFirstGroup(source, @"<meta\\b[^>]*property\\s*=\\s*[\"']og:title[\"'][^>]*content\\s*=\\s*\"([^\"]*)\""))
        ?: RDPlainText(RDFirstGroup(source, @"<h1\\b[^>]*>([\\s\\S]*?)</h1\\s*>"))
        ?: asset.name;
    metadata.localizedTitle = [RDLocalizedString stringWithString:title];
    NSString *author = RDPlainText(RDFirstGroup(source, @"<meta\\b[^>]*name\\s*=\\s*[\"']author[\"'][^>]*content\\s*=\\s*\"([^\"]*)\""));
    if (author) {
        metadata.authors = @[ [RDContributor contributorWithName:author] ];
    }
    NSString *summary = RDPlainText(RDFirstGroup(source, @"<meta\\b[^>]*name\\s*=\\s*[\"']description[\"'][^>]*content\\s*=\\s*\"([^\"]*)\""));
    if (summary) {
        metadata.descriptionText = summary;
    }
    NSString *language = RDFirstGroup(source, @"<html\\b[^>]*\\blang\\s*=\\s*[\"']?([a-z]{2,3}(?:-[a-z0-9]+)*)");
    if (language) {
        metadata.languages = @[ language ];
    }

    NSString *href = RDHTMLArticleParser.articleHREF;
    NSData *html = [[RDHTMLArticleParser sanitizedHTMLFromString:source] dataUsingEncoding:NSUTF8StringEncoding];
    RDLink *link = [RDLink linkWithHREF:href type:RDMediaType.HTML.string title:title rels:nil];
    RDManifest *manifest = [[RDManifest alloc] initWithMetadata:metadata links:@[] readingOrder:@[ link ] resources:@[] tableOfContents:@[] subcollections:nil];

    // The sanitized document is served from memory, the original file is not needed anymore.
    [asset.fetcher close];
    RDFetcher *fetcher = [[RDDataFetcher alloc] initWithResources:@{ href : html } fallback:nil];
    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = [RDEPUBPositionsService factory];
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:fetcher servicesBuilder:services];
}

@end
