//
//  RDTextParser.m
//  ReadiumOC
//

#import "RDTextParser.h"
#import "RDEPUBPositionsService.h"

NSString *const RDProfileText = @"urn:x-readium-oc:profile:text";

/// Number of characters above which a chapter is split in several resources, to keep the pagination fast.
static const NSUInteger RDTextMaxResourceLength = 50000;
/// Length of the parts of a text without chapter headings.
static const NSUInteger RDTextPartLength = 20000;
/// Headings are short lines.
static const NSUInteger RDTextMaxHeadingLength = 40;
/// Longest heading followed by free text, e.g. `第一章出发` without separator.
static const NSUInteger RDTextMaxCompactHeadingLength = 25;

typedef NS_ENUM(NSInteger, RDTextLevel) {
    RDTextLevelNone = -1,
    RDTextLevelVolume = 0,
    RDTextLevelChapter = 1,
    /// Afterword of the whole book, listed at the top level of the table of contents.
    RDTextLevelBackMatter = 2,
};

#pragma mark - RDTextSection

@interface RDTextSection : NSObject
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, assign) RDTextLevel level;
/// Whether the title is a heading of the text, displayed at the beginning of the section.
@property (nonatomic, assign) BOOL hasHeading;
@property (nonatomic, readonly) NSMutableArray<NSString *> *paragraphs;
@property (nonatomic, readonly) NSUInteger length;
@end

@implementation RDTextSection

- (instancetype)init {
    if ((self = [super init])) {
        _level = RDTextLevelChapter;
        _paragraphs = [NSMutableArray array];
    }
    return self;
}

- (void)addParagraph:(NSString *)paragraph {
    [_paragraphs addObject:paragraph];
    _length += paragraph.length;
}

@end

#pragma mark - Helpers

static NSRegularExpression *RDTextRegex(NSString *pattern) {
    return [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
}

static NSString *RDTextGroup(NSTextCheckingResult *match, NSUInteger index, NSString *source) {
    NSRange range = [match rangeAtIndex:index];
    return range.location == NSNotFound ? @"" : [source substringWithRange:range];
}

static BOOL RDIsCJK(unichar c) {
    return (c >= 0x2E80 && c <= 0x9FFF) || (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFF00 && c <= 0xFFEF);
}

static NSCharacterSet *RDTextTrimSet(void) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *trim = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [trim addCharactersInString:@"\u200B\uFEFF"];
        set = [trim copy];
    });
    return set;
}

static NSString *RDCollapsedWhitespaces(NSString *string) {
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex = RDTextRegex(@"\\s+");
    });
    return [regex stringByReplacingMatchesInString:string options:0 range:NSMakeRange(0, string.length) withTemplate:@" "];
}

/// Decodes the data, ignoring up to 3 bytes of a character truncated at the end.
static NSString *RDDecodeTruncated(NSData *data, NSStringEncoding encoding, NSUInteger maxLength) {
    NSUInteger length = MIN(data.length, maxLength);
    for (NSUInteger cut = 0; cut < 4 && cut < length; cut++) {
        NSData *subdata = cut == 0 && length == data.length ? data : [data subdataWithRange:NSMakeRange(0, length - cut)];
        NSString *string = [[NSString alloc] initWithData:subdata encoding:encoding];
        if (string) {
            return string;
        }
    }
    return nil;
}

/// Number of very common Chinese characters (simplified and traditional), to choose between GB18030 and Big5.
static NSUInteger RDChineseScore(NSString *string) {
    static NSCharacterSet *common;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        common = [NSCharacterSet characterSetWithCharactersInString:@"的一是了不在人有我他这這个個们們中来來上大为為和国國地到以说說时時要就出会會可也你对對生能而子那得于於着著下自之年过過发發后後作里裡"];
    });
    NSUInteger score = 0;
    for (NSUInteger i = 0; i < string.length; i++) {
        if ([common characterIsMember:[string characterAtIndex:i]]) {
            score++;
        }
    }
    return score;
}

#pragma mark - Headings

static NSCharacterSet *RDHeadingSeparators(void) {
    static NSCharacterSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *separators = [NSMutableCharacterSet whitespaceCharacterSet];
        [separators addCharactersInString:@":：、.．·・-—–_|丨【[（(《「"];
        set = [separators copy];
    });
    return set;
}

/// Whether the text following a Chinese heading prefix (`第一章`) makes the line a heading.
static BOOL RDIsChineseHeadingRest(NSString *rest, NSString *line) {
    static NSCharacterSet *punctuation;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        punctuation = [NSCharacterSet characterSetWithCharactersInString:@"。，,！!？?；;…\"“”"];
    });
    if (rest.length == 0 || [RDHeadingSeparators() characterIsMember:[rest characterAtIndex:0]]) {
        return YES;
    }
    return line.length <= RDTextMaxCompactHeadingLength && [rest rangeOfCharacterFromSet:punctuation].location == NSNotFound;
}

/// Level of a heading line, `RDTextLevelNone` for the other lines.
static RDTextLevel RDHeadingLevel(NSString *line) {
    if (line.length == 0 || line.length > RDTextMaxHeadingLength) {
        return RDTextLevelNone;
    }
    static NSRegularExpression *chinese, *english, *englishRest, *special, *backMatter;
    static NSCharacterSet *numerals;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *digits = @"0-9０-９零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟";
        chinese = RDTextRegex([NSString stringWithFormat:@"^第\\s*[%@]+\\s*([章回节節话話卷部集篇])(.*)$", digits]);
        english = RDTextRegex(@"^(chapter|part|book|volume)\\s+(?:\\d+|[ivxlcdm]+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\\b(.*)$");
        englishRest = [NSRegularExpression regularExpressionWithPattern:@"^(?:\\s*[:.\\-—–].*|\\s+[A-Z\"'“‘].*)$" options:0 error:NULL];
        special = RDTextRegex(@"^(序章|序言|序|楔子|引子|前言|后记|後記|尾声|尾聲|终章|終章|完本感言|番外|prologue|epilogue|preface|introduction|afterword)(.*)$");
        backMatter = RDTextRegex(@"^(?:后记|後記|完本感言|afterword)$");
        numerals = [NSCharacterSet characterSetWithCharactersInString:@"0123456789０１２３４５６７８９一二三四五六七八九十"];
    });
    unichar first = [line characterAtIndex:0];
    NSRange range = NSMakeRange(0, line.length);
    if (first == 0x7B2C) { // 第
        NSTextCheckingResult *match = [chinese firstMatchInString:line options:0 range:range];
        if (!match || !RDIsChineseHeadingRest(RDTextGroup(match, 2, line), line)) {
            return RDTextLevelNone;
        }
        return [@"卷部集篇" containsString:RDTextGroup(match, 1, line)] ? RDTextLevelVolume : RDTextLevelChapter;
    }
    if (first < 0x80) {
        NSTextCheckingResult *match = [english firstMatchInString:line options:0 range:range];
        if (match) {
            NSString *rest = RDTextGroup(match, 2, line);
            if (rest.length > 0 && ![englishRest firstMatchInString:rest options:0 range:NSMakeRange(0, rest.length)]) {
                return RDTextLevelNone;
            }
            return [RDTextGroup(match, 1, line).lowercaseString isEqualToString:@"chapter"] ? RDTextLevelChapter : RDTextLevelVolume;
        }
    }
    NSTextCheckingResult *match = [special firstMatchInString:line options:0 range:range];
    if (match) {
        NSString *rest = RDTextGroup(match, 2, line);
        unichar next = rest.length > 0 ? [rest characterAtIndex:0] : 0;
        if (rest.length == 0 || [RDHeadingSeparators() characterIsMember:next] || [numerals characterIsMember:next]) {
            NSString *keyword = RDTextGroup(match, 1, line);
            return [backMatter firstMatchInString:keyword options:0 range:NSMakeRange(0, keyword.length)] ? RDTextLevelBackMatter : RDTextLevelChapter;
        }
    }
    return RDTextLevelNone;
}

#pragma mark - RDTextParser

@implementation RDTextParser

+ (NSString *)stringFromTextData:(NSData *)data {
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;
    if (length == 0) {
        return @"";
    }
    if (length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        return RDDecodeTruncated([data subdataWithRange:NSMakeRange(3, length - 3)], NSUTF8StringEncoding, NSUIntegerMax);
    }
    if (length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xFE && bytes[2] == 0 && bytes[3] == 0) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(4, length - 4)] encoding:NSUTF32LittleEndianStringEncoding];
    }
    if (length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, (length - 2) & ~(NSUInteger)1)] encoding:NSUTF16LittleEndianStringEncoding];
    }
    if (length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, (length - 2) & ~(NSUInteger)1)] encoding:NSUTF16BigEndianStringEncoding];
    }

    // UTF-16 without BOM: the ASCII characters (spaces, line breaks...) have a zero byte.
    NSUInteger sample = MIN(length, (NSUInteger)4096) & ~(NSUInteger)1;
    NSUInteger evenZeros = 0, oddZeros = 0;
    for (NSUInteger i = 0; i < sample; i++) {
        if (bytes[i] == 0) {
            if (i % 2 == 0) {
                evenZeros++;
            } else {
                oddZeros++;
            }
        }
    }
    if (sample >= 16 && oddZeros > sample / 8 && evenZeros < sample / 64) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, length & ~(NSUInteger)1)] encoding:NSUTF16LittleEndianStringEncoding];
    }
    if (sample >= 16 && evenZeros > sample / 8 && oddZeros < sample / 64) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, length & ~(NSUInteger)1)] encoding:NSUTF16BigEndianStringEncoding];
    }

    NSString *string = RDDecodeTruncated(data, NSUTF8StringEncoding, NSUIntegerMax);
    if (string) {
        return string;
    }
    // Legacy Chinese texts: GBK/GB2312 (subsets of GB18030) or Big5. Both usually decode without
    // error, the most plausible one contains more common characters.
    NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    NSStringEncoding big5 = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingBig5_HKSCS_1999);
    NSString *gbSample = RDDecodeTruncated(data, gb, 65536);
    NSString *big5Sample = RDDecodeTruncated(data, big5, 65536);
    BOOL prefersBig5 = big5Sample && RDChineseScore(big5Sample) > RDChineseScore(gbSample ?: @"");
    for (NSNumber *encoding in prefersBig5 ? @[ @(big5), @(gb) ] : @[ @(gb), @(big5) ]) {
        string = RDDecodeTruncated(data, encoding.unsignedIntegerValue, NSUIntegerMax);
        if (string) {
            return string;
        }
    }
    NSString *converted = nil;
    BOOL lossy = NO;
    [NSString stringEncodingForData:data encodingOptions:@{ NSStringEncodingDetectionAllowLossyKey : @YES } convertedString:&converted usedLossyConversion:&lossy];
    return converted ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

+ (NSString *)escapedXHTMLString:(NSString *)string {
    static NSCharacterSet *special;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet characterSetWithCharactersInString:@"&<>\""];
        [set addCharactersInRange:NSMakeRange(0x00, 0x09)];
        [set addCharactersInRange:NSMakeRange(0x0B, 0x02)];
        [set addCharactersInRange:NSMakeRange(0x0E, 0x12)];
        [set addCharactersInRange:NSMakeRange(0xD800, 0x800)];
        [set addCharactersInRange:NSMakeRange(0xFFFE, 0x02)];
        special = [set copy];
    });
    if (!string || [string rangeOfCharacterFromSet:special].location == NSNotFound) {
        return string ?: @"";
    }
    NSUInteger length = string.length;
    unichar *characters = malloc(length * sizeof(unichar));
    [string getCharacters:characters range:NSMakeRange(0, length)];
    NSMutableString *result = [NSMutableString stringWithCapacity:length + 16];
    NSUInteger start = 0;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = characters[i];
        NSString *replacement = nil;
        if (c == '&') {
            replacement = @"&amp;";
        } else if (c == '<') {
            replacement = @"&lt;";
        } else if (c == '>') {
            replacement = @"&gt;";
        } else if (c == '"') {
            replacement = @"&quot;";
        } else if ((c < 0x20 && c != '\t' && c != '\n' && c != '\r') || c >= 0xFFFE) {
            replacement = @"";
        } else if (CFStringIsSurrogateHighCharacter(c)) {
            if (i + 1 < length && CFStringIsSurrogateLowCharacter(characters[i + 1])) {
                i++;
                continue;
            }
            replacement = @"\uFFFD";
        } else if (CFStringIsSurrogateLowCharacter(c)) {
            replacement = @"\uFFFD";
        }
        if (replacement) {
            CFStringAppendCharacters((__bridge CFMutableStringRef)result, characters + start, i - start);
            [result appendString:replacement];
            start = i + 1;
        }
    }
    CFStringAppendCharacters((__bridge CFMutableStringRef)result, characters + start, length - start);
    free(characters);
    return result;
}

+ (NSData *)XHTMLDocumentWithTitle:(NSString *)title language:(NSString *)language style:(NSString *)style body:(NSString *)body {
    NSMutableString *document = [NSMutableString stringWithString:@"<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<!DOCTYPE html>\n"];
    NSString *lang = language.length > 0 ? [RDTextParser escapedXHTMLString:language] : nil;
    [document appendFormat:@"<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"%@>\n",
                           lang ? [NSString stringWithFormat:@" lang=\"%@\" xml:lang=\"%@\"", lang, lang] : @""];
    [document appendFormat:@"<head>\n<meta charset=\"utf-8\"/>\n<title>%@</title>\n<style>%@</style>\n</head>\n<body>\n",
                           [RDTextParser escapedXHTMLString:title], style];
    [document appendString:body];
    [document appendString:@"\n</body>\n</html>\n"];
    return [document dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
}

#pragma mark Metadata

+ (NSString *)languageOfText:(NSString *)text {
    NSUInteger length = MIN(text.length, (NSUInteger)10000);
    NSUInteger han = 0, kana = 0, hangul = 0, latin = 0;
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [text characterAtIndex:i];
        if ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF)) {
            han++;
        } else if (c >= 0x3040 && c <= 0x30FF) {
            kana++;
        } else if (c >= 0xAC00 && c <= 0xD7AF) {
            hangul++;
        } else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) {
            latin++;
        }
    }
    if (kana > 20 && kana * 10 > han) {
        return @"ja";
    }
    if (hangul > 20 && hangul > han && hangul * 4 > latin) {
        return @"ko";
    }
    if (han > 20 && han * 4 > latin) {
        return @"zh";
    }
    return latin > 20 ? @"en" : nil;
}

#pragma mark Paragraphs

/// Hard-wrapped texts (fixed width lines) are rejoined in paragraphs, either separated by blank
/// lines or starting with an indentation.
+ (void)detectWrappingOfLines:(NSArray<NSString *> *)lines
                       levels:(const RDTextLevel *)levels
                     indented:(const BOOL *)indented
               byBlankLines:(BOOL *)byBlankLines
             byIndentations:(BOOL *)byIndentations {
    NSUInteger textLines = 0, blankLines = 0, followedLines = 0, indentedLines = 0;
    NSMutableDictionary<NSNumber *, NSNumber *> *wrappedLengths = [NSMutableDictionary dictionary];
    NSUInteger wrapped = 0;
    for (NSUInteger i = 0; i < lines.count; i++) {
        if (lines[i].length == 0) {
            blankLines++;
            continue;
        }
        if (levels[i] != RDTextLevelNone) {
            continue;
        }
        textLines++;
        if (indented[i]) {
            indentedLines++;
        }
        BOOL followed = i + 1 < lines.count && lines[i + 1].length > 0 && levels[i + 1] == RDTextLevelNone;
        if (followed) {
            followedLines++;
            if (!indented[i + 1]) {
                NSNumber *key = @(lines[i].length);
                wrappedLengths[key] = @(wrappedLengths[key].unsignedIntegerValue + 1);
                wrapped++;
            }
        }
    }
    *byBlankLines = textLines >= 20 && blankLines * 4 >= textLines && followedLines * 2 >= textLines;
    *byIndentations = NO;
    if (!*byBlankLines && textLines >= 20 && wrapped >= 10 && indentedLines * 20 >= textLines && indentedLines * 10 <= textLines * 7) {
        // The wrapped lines have (almost) the same length.
        NSUInteger best = 0;
        for (NSNumber *key in wrappedLengths) {
            NSUInteger around = 0;
            for (NSInteger delta = -2; delta <= 2; delta++) {
                around += wrappedLengths[@(key.integerValue + delta)].unsignedIntegerValue;
            }
            best = MAX(best, around);
        }
        *byIndentations = best * 10 >= wrapped * 6;
    }
}

+ (void)appendLine:(NSString *)line toParagraph:(NSMutableString *)paragraph {
    if (paragraph.length > 0 && !RDIsCJK([paragraph characterAtIndex:paragraph.length - 1]) && !RDIsCJK([line characterAtIndex:0])) {
        [paragraph appendString:@" "];
    }
    [paragraph appendString:line];
}

#pragma mark Sections

+ (NSArray<RDTextSection *> *)sectionsOfText:(NSString *)text title:(NSString **)title author:(NSString **)author {
    NSArray<NSString *> *rawLines = [text componentsSeparatedByString:@"\n"];
    NSUInteger count = rawLines.count;
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:count];
    RDTextLevel *levels = malloc(MAX(count, (NSUInteger)1) * sizeof(RDTextLevel));
    BOOL *indented = malloc(MAX(count, (NSUInteger)1) * sizeof(BOOL));
    NSCharacterSet *trim = RDTextTrimSet();
    for (NSUInteger i = 0; i < count; i++) {
        NSString *raw = rawLines[i];
        NSString *line = [raw stringByTrimmingCharactersInSet:trim];
        [lines addObject:line];
        indented[i] = line.length > 0 && [trim characterIsMember:[raw characterAtIndex:0]];
        levels[i] = RDHeadingLevel(line);
    }

    // Title page: `《书名》` and `作者：xxx` lines.
    NSRegularExpression *titleRegex = RDTextRegex(@"^《([^》]{1,50})》(.*)$");
    NSRegularExpression *authorRegex = RDTextRegex(@"(?:^|\\s)(?:作\\s*者|著\\s*者|author)\\s*[:：]\\s*(\\S.{0,39})$");
    NSUInteger textLines = 0;
    for (NSUInteger i = 0; i < count && textLines < 30; i++) {
        NSString *line = lines[i];
        if (line.length == 0) {
            continue;
        }
        if (textLines == 0 && !*title) {
            NSTextCheckingResult *match = [titleRegex firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
            if (match) {
                *title = [RDTextGroup(match, 1, line) stringByTrimmingCharactersInSet:trim];
            }
        }
        textLines++;
        if (!*author && line.length <= 60) {
            NSTextCheckingResult *match = [authorRegex firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
            if (match) {
                *author = [RDTextGroup(match, 1, line) stringByTrimmingCharactersInSet:trim];
            }
        }
    }

    BOOL byBlankLines = NO, byIndentations = NO;
    [self detectWrappingOfLines:lines levels:levels indented:indented byBlankLines:&byBlankLines byIndentations:&byIndentations];

    NSMutableArray<RDTextSection *> *sections = [NSMutableArray array];
    RDTextSection *section = [[RDTextSection alloc] init];
    [sections addObject:section];
    NSMutableString *paragraph = nil;
    for (NSUInteger i = 0; i <= count; i++) {
        NSString *line = i < count ? lines[i] : @"";
        BOOL continues = paragraph && line.length > 0 && levels[i] == RDTextLevelNone &&
            (byBlankLines || (byIndentations && !indented[i]));
        if (continues) {
            [self appendLine:line toParagraph:paragraph];
            continue;
        }
        if (paragraph) {
            [section addParagraph:paragraph];
            paragraph = nil;
        }
        if (line.length == 0) {
            continue;
        }
        if (levels[i] != RDTextLevelNone) {
            section = [[RDTextSection alloc] init];
            section.title = RDCollapsedWhitespaces(line);
            section.level = levels[i];
            section.hasHeading = YES;
            [sections addObject:section];
        } else if (byBlankLines || byIndentations) {
            paragraph = [line mutableCopy];
        } else {
            [section addParagraph:line];
        }
    }
    free(levels);
    free(indented);

    // A list of chapter titles (table of contents of the text) is not made of chapters.
    NSMutableArray<RDTextSection *> *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < sections.count;) {
        NSUInteger end = i;
        while (end < sections.count && sections[end].hasHeading && sections[end].level >= RDTextLevelChapter && sections[end].paragraphs.count == 0) {
            end++;
        }
        if (end - i >= 3) {
            RDTextSection *target = result.lastObject;
            if (!target) {
                target = [[RDTextSection alloc] init];
                [result addObject:target];
            }
            for (NSUInteger j = i; j < end; j++) {
                [target addParagraph:sections[j].title];
            }
            i = end;
            continue;
        }
        RDTextSection *current = sections[i];
        if (current.hasHeading || current.paragraphs.count > 0) {
            [result addObject:current];
        }
        i++;
    }
    return result;
}

/// Splits a text without headings in parts of similar lengths.
+ (NSArray<RDTextSection *> *)partsOfSection:(RDTextSection *)section CJK:(BOOL)CJK {
    NSMutableArray<RDTextSection *> *parts = [NSMutableArray array];
    RDTextSection *part = nil;
    for (NSString *paragraph in section.paragraphs) {
        if (!part || part.length >= RDTextPartLength) {
            part = [[RDTextSection alloc] init];
            NSUInteger number = parts.count + 1;
            part.title = CJK ? [NSString stringWithFormat:@"第 %lu 部分", (unsigned long)number] : [NSString stringWithFormat:@"Part %lu", (unsigned long)number];
            [parts addObject:part];
        }
        [part addParagraph:paragraph];
    }
    return parts;
}

#pragma mark Parsing

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    if (![asset.mediaType matches:RDMediaType.text]) {
        return nil;
    }
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfURL:asset.fileURL options:NSDataReadingMappedIfSafe error:&readError];
    if (!data) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorIO, @"Cannot read the text file", readError));
        return nil;
    }
    NSString *decoded = [RDTextParser stringFromTextData:data];
    if (!decoded) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Unknown text encoding"));
        return nil;
    }
    NSMutableString *text = [decoded mutableCopy];
    NSRange all = NSMakeRange(0, text.length);
    [text replaceOccurrencesOfString:@"\r\n" withString:@"\n" options:NSLiteralSearch range:all];
    [text replaceOccurrencesOfString:@"\r" withString:@"\n" options:NSLiteralSearch range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\u2028" withString:@"\n" options:NSLiteralSearch range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\u2029" withString:@"\n" options:NSLiteralSearch range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\0" withString:@"" options:NSLiteralSearch range:NSMakeRange(0, text.length)];
    if ([text stringByTrimmingCharactersInSet:RDTextTrimSet()].length == 0) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"The text file is empty"));
        return nil;
    }

    NSString *language = [RDTextParser languageOfText:text];
    BOOL CJK = [@[ @"zh", @"ja", @"ko" ] containsObject:language ?: @""];
    NSString *title = nil, *author = nil;
    NSMutableArray<RDTextSection *> *sections = [[RDTextParser sectionsOfText:text title:&title author:&author] mutableCopy];

    // The file name may be `《书名》作者：xxx.txt`.
    NSString *name = asset.name;
    NSTextCheckingResult *nameMatch = [RDTextRegex(@"《([^》]+)》") firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
    if (nameMatch) {
        name = RDTextGroup(nameMatch, 1, name);
    }
    title = title.length > 0 ? title : name;

    BOOL hasHeadings = NO, hasVolumes = NO;
    for (RDTextSection *section in sections) {
        hasHeadings = hasHeadings || section.hasHeading;
        hasVolumes = hasVolumes || (section.hasHeading && section.level == RDTextLevelVolume);
    }
    if (!hasHeadings && sections.count == 1) {
        NSArray *parts = [RDTextParser partsOfSection:sections.firstObject CJK:CJK];
        sections = parts.count > 1 ? [parts mutableCopy] : sections;
    }
    for (RDTextSection *section in sections) {
        if (!section.title) {
            section.title = title;
        }
    }

    NSString *style = [NSString stringWithFormat:
        @"h1,h2{text-align:center;text-indent:0;line-height:1.4;margin:0.5em 0 1.2em;}"
         "h1{font-size:1.4em;}h2{font-size:1.25em;}"
         "h1.rd-volume{margin-top:2em;}"
         "%@",
        CJK ? @"p{margin:0 0 0.4em;text-indent:2em;}" : @"p{margin:0 0 0.8em;}"];
    NSMutableDictionary<NSString *, NSData *> *resources = [NSMutableDictionary dictionary];
    NSMutableArray<RDLink *> *readingOrder = [NSMutableArray array];
    NSMutableArray<RDLink *> *toc = [NSMutableArray array];
    RDLink *volume = nil;
    NSMutableArray<RDLink *> *volumeChapters = nil;
    for (RDTextSection *section in sections) {
        NSString *firstHREF = nil;
        NSUInteger index = 0;
        while (index < section.paragraphs.count || (index == 0 && !firstHREF)) {
            NSMutableString *body = [NSMutableString stringWithString:@"<section>\n"];
            if (!firstHREF && section.hasHeading) {
                BOOL isVolume = section.level == RDTextLevelVolume;
                NSString *tag = isVolume || !hasVolumes ? @"h1" : @"h2";
                [body appendFormat:@"<%@%@>%@</%@>\n", tag, isVolume ? @" class=\"rd-volume\"" : @"", [RDTextParser escapedXHTMLString:section.title], tag];
            }
            NSUInteger length = 0;
            while (index < section.paragraphs.count && (length == 0 || length + section.paragraphs[index].length <= RDTextMaxResourceLength)) {
                NSString *paragraph = section.paragraphs[index++];
                [body appendFormat:@"<p>%@</p>\n", [RDTextParser escapedXHTMLString:paragraph]];
                length += paragraph.length;
            }
            [body appendString:@"</section>"];
            NSString *href = [NSString stringWithFormat:@"text/%04lu.xhtml", (unsigned long)readingOrder.count + 1];
            resources[href] = [RDTextParser XHTMLDocumentWithTitle:section.title language:language style:style body:body];
            [readingOrder addObject:[RDLink linkWithHREF:href type:RDMediaType.XHTML.string title:section.title rels:nil]];
            firstHREF = firstHREF ?: href;
        }

        RDLink *entry = [RDLink linkWithHREF:firstHREF type:RDMediaType.XHTML.string title:section.title rels:nil];
        if (section.hasHeading && section.level == RDTextLevelVolume) {
            volume.children = volumeChapters ?: @[];
            volume = entry;
            volumeChapters = [NSMutableArray array];
            [toc addObject:entry];
        } else if (volume && section.hasHeading && section.level != RDTextLevelBackMatter) {
            [volumeChapters addObject:entry];
        } else {
            [toc addObject:entry];
        }
    }
    volume.children = volumeChapters ?: @[];

    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.conformsTo = @[ RDProfileText ];
    metadata.localizedTitle = [RDLocalizedString stringWithString:title];
    if (author.length > 0) {
        metadata.authors = @[ [RDContributor contributorWithName:author] ];
    }
    if (language) {
        metadata.languages = @[ language ];
    }
    RDManifest *manifest = [[RDManifest alloc] initWithMetadata:metadata links:@[] readingOrder:readingOrder resources:@[] tableOfContents:toc subcollections:nil];

    // The chapters are served from memory, the original file is not needed anymore.
    [asset.fetcher close];
    RDFetcher *fetcher = [[RDDataFetcher alloc] initWithResources:resources fallback:nil];
    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = [RDEPUBPositionsService factory];
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:fetcher servicesBuilder:services];
}

@end
