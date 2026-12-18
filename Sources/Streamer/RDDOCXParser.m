//
//  RDDOCXParser.m
//  ReadiumOC
//

#import "RDDOCXParser.h"
#import "RDEPUBPositionsService.h"
#import "RDTextParser.h"
#import "RDXMLDocument.h"

NSString *const RDProfileDOCX = @"urn:x-readium-oc:profile:docx";

/// Number of characters above which a chapter continues in another resource, to keep the pagination fast.
static const NSUInteger RDDOCXMaxChapterLength = 60000;
/// Deepest heading level listed in the table of contents, relative to the top level of the document.
static const NSInteger RDDOCXMaxTOCDepth = 3;
/// Twentieths of a point per em, for a 12pt font.
static const double RDDOCXTwipsPerEm = 240;
/// English Metric Units per CSS pixel.
static const double RDDOCXEMUPerPixel = 9525;

static NSString *const RDDOCXStyleSheet =
    @"p{margin:0 0 0.5em;}"
     "h1,h2,h3,h4,h5,h6{line-height:1.4;margin:0.8em 0 0.6em;text-indent:0;}"
     "h1{font-size:1.5em;}h2{font-size:1.3em;}h3{font-size:1.15em;}h4,h5,h6{font-size:1.05em;}"
     "h1.rd-doc-title{text-align:center;font-size:1.6em;}"
     "img{max-width:100%;height:auto;}"
     "table.rd-table{border-collapse:collapse;margin:0.6em 0;width:100%;}"
     ".rd-table td{border:1px solid rgba(128,128,128,0.6);padding:0.2em 0.4em;vertical-align:top;}"
     ".rd-table p{margin:0;text-indent:0;}"
     "a.rd-noteref{text-decoration:none;}"
     "sup,sub{line-height:0;}";

typedef NS_OPTIONS(NSUInteger, RDDOCXFormat) {
    RDDOCXFormatBold = 1 << 0,
    RDDOCXFormatItalic = 1 << 1,
    RDDOCXFormatUnderline = 1 << 2,
    RDDOCXFormatStrike = 1 << 3,
    RDDOCXFormatSuperscript = 1 << 4,
    RDDOCXFormatSubscript = 1 << 5,
};

#pragma mark - Helpers

static NSString *RDEscape(NSString *string) {
    return [RDTextParser escapedXHTMLString:string ?: @""];
}

static NSString *RDVal(RDXMLElement *element) {
    return [element attributeForName:@"val"];
}

/// Value of an OOXML on/off property, e.g. `<w:b/>` or `<w:b w:val="false"/>`.
static BOOL RDOnOff(RDXMLElement *element) {
    if (!element) {
        return NO;
    }
    NSString *value = RDVal(element).lowercaseString;
    return !value || ![@[ @"0", @"false", @"off", @"none" ] containsObject:value];
}

static NSString *RDEm(double value) {
    return [NSString stringWithFormat:@"%.3gem", MAX(-4.0, MIN(8.0, value))];
}

static NSString *RDCollapsed(NSString *string) {
    NSArray<NSString *> *words = [string componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    return [words componentsJoinedByString:@" "];
}

static BOOL RDIsBlank(NSString *string) {
    return [string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length == 0;
}

#pragma mark Paths

static NSString *RDNormalizedPath(NSString *path) {
    NSMutableArray<NSString *> *components = [NSMutableArray array];
    for (NSString *component in [path componentsSeparatedByString:@"/"]) {
        if (component.length == 0 || [component isEqualToString:@"."]) {
            continue;
        }
        if ([component isEqualToString:@".."]) {
            if (components.count > 0) {
                [components removeLastObject];
            }
            continue;
        }
        [components addObject:component];
    }
    return [components componentsJoinedByString:@"/"];
}

static NSString *RDResolvePath(NSString *directory, NSString *target) {
    if ([target hasPrefix:@"/"] || directory.length == 0) {
        return RDNormalizedPath(target);
    }
    return RDNormalizedPath([NSString stringWithFormat:@"%@/%@", directory, target]);
}

/// Relationships part of a package part, e.g. `word/_rels/document.xml.rels`.
static NSString *RDRelationshipsPath(NSString *part) {
    NSString *directory = part.stringByDeletingLastPathComponent;
    NSString *name = part.lastPathComponent;
    return directory.length > 0 ? [NSString stringWithFormat:@"%@/_rels/%@.rels", directory, name] : [NSString stringWithFormat:@"_rels/%@.rels", name];
}

static NSString *RDRelativePath(NSString *directory, NSString *path) {
    NSArray<NSString *> *from = directory.length > 0 ? [directory componentsSeparatedByString:@"/"] : @[];
    NSArray<NSString *> *to = [path componentsSeparatedByString:@"/"];
    NSUInteger common = 0;
    while (common < from.count && common + 1 < to.count && [from[common] isEqualToString:to[common]]) {
        common++;
    }
    NSMutableArray<NSString *> *components = [NSMutableArray array];
    for (NSUInteger i = common; i < from.count; i++) {
        [components addObject:@".."];
    }
    [components addObjectsFromArray:[to subarrayWithRange:NSMakeRange(common, to.count - common)]];
    NSString *relative = [components componentsJoinedByString:@"/"];
    return [relative stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet] ?: relative;
}

#pragma mark Numbering formats

static NSString *RDRomanNumber(NSInteger number) {
    if (number <= 0 || number >= 4000) {
        return [NSString stringWithFormat:@"%ld", (long)number];
    }
    NSArray<NSNumber *> *values = @[ @1000, @900, @500, @400, @100, @90, @50, @40, @10, @9, @5, @4, @1 ];
    NSArray<NSString *> *symbols = @[ @"M", @"CM", @"D", @"CD", @"C", @"XC", @"L", @"XL", @"X", @"IX", @"V", @"IV", @"I" ];
    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = 0; i < values.count; i++) {
        while (number >= values[i].integerValue) {
            [result appendString:symbols[i]];
            number -= values[i].integerValue;
        }
    }
    return result;
}

static NSString *RDLetterNumber(NSInteger number) {
    if (number <= 0) {
        return @"";
    }
    unichar letter = 'A' + (unichar)((number - 1) % 26);
    NSUInteger repeat = (NSUInteger)(number - 1) / 26 + 1;
    return [@"" stringByPaddingToLength:repeat withString:[NSString stringWithCharacters:&letter length:1] startingAtIndex:0];
}

static NSString *RDChineseNumber(NSInteger number) {
    NSArray<NSString *> *digits = @[ @"零", @"一", @"二", @"三", @"四", @"五", @"六", @"七", @"八", @"九" ];
    if (number <= 0 || number >= 10000) {
        return [NSString stringWithFormat:@"%ld", (long)number];
    }
    NSArray<NSString *> *units = @[ @"千", @"百", @"十", @"" ];
    NSInteger divisors[] = { 1000, 100, 10, 1 };
    NSMutableString *result = [NSMutableString string];
    BOOL zero = NO;
    for (NSUInteger i = 0; i < 4; i++) {
        NSInteger digit = (number / divisors[i]) % 10;
        if (digit == 0) {
            zero = result.length > 0;
            continue;
        }
        if (zero) {
            [result appendString:digits[0]];
            zero = NO;
        }
        [result appendString:digits[digit]];
        [result appendString:units[i]];
    }
    // 10-19 are read `十`, `十一`...
    if ([result hasPrefix:@"一十"]) {
        [result deleteCharactersInRange:NSMakeRange(0, 1)];
    }
    return result;
}

static NSString *RDFormattedNumber(NSInteger number, NSString *format) {
    if ([format isEqualToString:@"none"]) {
        return @"";
    }
    if ([format isEqualToString:@"decimalZero"]) {
        return [NSString stringWithFormat:@"%02ld", (long)number];
    }
    if ([format isEqualToString:@"upperLetter"]) {
        return RDLetterNumber(number);
    }
    if ([format isEqualToString:@"lowerLetter"]) {
        return RDLetterNumber(number).lowercaseString;
    }
    if ([format isEqualToString:@"upperRoman"]) {
        return RDRomanNumber(number);
    }
    if ([format isEqualToString:@"lowerRoman"]) {
        return RDRomanNumber(number).lowercaseString;
    }
    if ([format hasPrefix:@"decimalEnclosedCircle"] && number >= 1 && number <= 20) {
        unichar circled = 0x2460 + (unichar)(number - 1);
        return [NSString stringWithCharacters:&circled length:1];
    }
    if ([format isEqualToString:@"ideographTraditional"] && number >= 1 && number <= 10) {
        return [@"甲乙丙丁戊己庚辛壬癸" substringWithRange:NSMakeRange((NSUInteger)number - 1, 1)];
    }
    if ([format isEqualToString:@"ideographDigital"]) {
        NSMutableString *result = [NSMutableString string];
        NSString *decimal = [NSString stringWithFormat:@"%ld", (long)number];
        for (NSUInteger i = 0; i < decimal.length; i++) {
            [result appendString:[@"〇一二三四五六七八九" substringWithRange:NSMakeRange([decimal characterAtIndex:i] - '0', 1)]];
        }
        return result;
    }
    if ([format hasPrefix:@"chineseCounting"] || [format hasPrefix:@"japaneseCounting"] || [format isEqualToString:@"taiwaneseCounting"]) {
        return RDChineseNumber(number);
    }
    return [NSString stringWithFormat:@"%ld", (long)number];
}

/// Bullets of the symbol fonts are in the private use area.
static NSString *RDBullet(NSString *text) {
    if (text.length == 0) {
        return @"•";
    }
    unichar c = [text characterAtIndex:0];
    if (c == 'o') {
        return @"◦";
    }
    if (c == 0xF0A7 || c == 0xA7) {
        return @"▪";
    }
    if (c >= 0xE000 && c <= 0xF8FF) {
        return @"•";
    }
    return text;
}

#pragma mark - Model

@interface RDDOCXRelationship : NSObject
@property (nonatomic, copy) NSString *type;
@property (nonatomic, copy) NSString *target;
@property (nonatomic, assign) BOOL external;
@end

@implementation RDDOCXRelationship
@end

@interface RDDOCXStyle : NSObject
@property (nonatomic, copy, nullable) NSString *name;
@property (nonatomic, copy, nullable) NSString *basedOn;
@property (nonatomic, strong, nullable) RDXMLElement *pPr;
@property (nonatomic, strong, nullable) RDXMLElement *rPr;
@end

@implementation RDDOCXStyle
@end

@interface RDDOCXLevel : NSObject
@property (nonatomic, assign) NSInteger start;
@property (nonatomic, copy) NSString *format;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong, nullable) RDXMLElement *ind;
@end

@implementation RDDOCXLevel
@end

@interface RDDOCXNum : NSObject
@property (nonatomic, copy) NSString *abstractId;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *startOverrides;
@end

@implementation RDDOCXNum
@end

/// Numbering state of a list.
@interface RDDOCXCounters : NSObject {
@public
    NSInteger values[9];
    BOOL started[9];
}
@end

@implementation RDDOCXCounters
@end

/// Inline content of a paragraph. Consecutive runs with the same formatting are merged.
@interface RDDOCXInline : NSObject
@property (nonatomic, readonly) NSMutableString *html;
@property (nonatomic, readonly) NSMutableString *text;
@property (nonatomic, readonly) NSMutableArray<RDXMLElement *> *deferred;
@property (nonatomic, assign) BOOL hasMedia;
@property (nonatomic, assign) BOOL hasAnchors;
@property (nonatomic, assign) BOOL inLink;
@end

@implementation RDDOCXInline {
    NSMutableString *_pending;
    RDDOCXFormat _pendingFormat;
}

- (instancetype)init {
    if ((self = [super init])) {
        _html = [NSMutableString string];
        _text = [NSMutableString string];
        _deferred = [NSMutableArray array];
        _pending = [NSMutableString string];
    }
    return self;
}

- (void)append:(NSString *)html format:(RDDOCXFormat)format {
    if (html.length == 0) {
        return;
    }
    if (_pending.length > 0 && format != _pendingFormat) {
        [self flush];
    }
    _pendingFormat = format;
    [_pending appendString:html];
}

- (void)appendRaw:(NSString *)html {
    [self flush];
    [_html appendString:html];
}

- (void)flush {
    if (_pending.length == 0) {
        return;
    }
    NSArray<NSArray *> *tags = @[ @[ @(RDDOCXFormatBold), @"strong" ], @[ @(RDDOCXFormatItalic), @"em" ],
                                  @[ @(RDDOCXFormatUnderline), @"u" ], @[ @(RDDOCXFormatStrike), @"s" ],
                                  @[ @(RDDOCXFormatSuperscript), @"sup" ], @[ @(RDDOCXFormatSubscript), @"sub" ] ];
    NSMutableString *close = [NSMutableString string];
    for (NSArray *tag in tags) {
        if (_pendingFormat & [tag[0] unsignedIntegerValue]) {
            [_html appendFormat:@"<%@>", tag[1]];
            [close insertString:[NSString stringWithFormat:@"</%@>", tag[1]] atIndex:0];
        }
    }
    [_html appendString:_pending];
    [_html appendString:close];
    [_pending setString:@""];
}

- (void)absorb:(RDDOCXInline *)other {
    [_text appendString:other.text];
    [_deferred addObjectsFromArray:other.deferred];
    _hasMedia = _hasMedia || other.hasMedia;
    _hasAnchors = _hasAnchors || other.hasAnchors;
}

@end

@interface RDDOCXChapter : NSObject
@property (nonatomic, copy) NSString *href;
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, readonly) NSMutableString *body;
@property (nonatomic, readonly) NSMutableString *notes;
@property (nonatomic, readonly) NSMutableSet<NSString *> *noteIds;
@property (nonatomic, assign) NSUInteger length;
@property (nonatomic, assign) BOOL hasContent;
/// Whether the chapter only contains the title of the document, which stays with the first heading.
@property (nonatomic, assign) BOOL titleOnly;
@end

@implementation RDDOCXChapter

- (instancetype)init {
    if ((self = [super init])) {
        _body = [NSMutableString string];
        _notes = [NSMutableString string];
        _noteIds = [NSMutableSet set];
    }
    return self;
}

@end

@interface RDDOCXTOCNode : NSObject
@property (nonatomic, strong) RDLink *link;
@property (nonatomic, assign) NSInteger level;
@property (nonatomic, readonly) NSMutableArray<RDDOCXTOCNode *> *children;
@end

@implementation RDDOCXTOCNode

- (instancetype)init {
    if ((self = [super init])) {
        _children = [NSMutableArray array];
    }
    return self;
}

- (RDLink *)resolvedLink {
    NSMutableArray<RDLink *> *children = [NSMutableArray array];
    for (RDDOCXTOCNode *child in _children) {
        [children addObject:[child resolvedLink]];
    }
    _link.children = children;
    return _link;
}

@end

#pragma mark - RDDOCXConverter

/// Converts the main document of a Word package to XHTML chapters.
@interface RDDOCXConverter : NSObject
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *author;
@property (nonatomic, copy, nullable) NSString *language;
@property (nonatomic, copy, nullable) NSString *summary;
@property (nonatomic, readonly) NSMutableDictionary<NSString *, NSData *> *resources;
@property (nonatomic, readonly) NSMutableArray<RDLink *> *readingOrder;
@property (nonatomic, readonly) NSMutableArray<RDLink *> *tableOfContents;
@property (nonatomic, readonly) NSMutableArray<RDLink *> *images;
@end

@implementation RDDOCXConverter {
    RDFetcher *_fetcher;
    NSString *_documentDirectory;
    NSDictionary<NSString *, RDDOCXRelationship *> *_documentRelationships;
    NSDictionary<NSString *, RDDOCXRelationship *> *_relationships;
    NSMutableDictionary<NSString *, RDDOCXStyle *> *_styles;
    NSString *_defaultParagraphStyle;
    NSMutableDictionary<NSString *, NSArray<RDDOCXLevel *> *> *_abstractNums;
    NSMutableDictionary<NSString *, RDDOCXNum *> *_nums;
    NSMutableDictionary<NSString *, RDDOCXCounters *> *_counters;
    NSMutableDictionary<NSString *, RDXMLElement *> *_footnotes;
    NSMutableDictionary<NSString *, RDXMLElement *> *_endnotes;
    NSDictionary<NSString *, RDDOCXRelationship *> *_footnoteRelationships;
    NSDictionary<NSString *, RDDOCXRelationship *> *_endnoteRelationships;
    NSMutableDictionary<NSString *, NSString *> *_noteLabels;
    NSUInteger _footnoteCount;
    NSUInteger _endnoteCount;
    BOOL _renderingNote;

    NSMutableArray<RDDOCXChapter *> *_chapters;
    RDDOCXChapter *_chapter;
    NSMutableString *_output;
    NSInteger _nesting;
    NSInteger _splitLevel;
    NSInteger _topLevel;
    NSUInteger _headingCount;
    NSString *_firstTitleParagraph;
    NSMutableString *_textSample;
    NSMutableDictionary<NSString *, NSNumber *> *_bookmarks;
    NSMutableArray<RDDOCXTOCNode *> *_tocNodes;
    NSMutableSet<NSString *> *_imagePaths;
}

- (instancetype)initWithFetcher:(RDFetcher *)fetcher {
    if ((self = [super init])) {
        _fetcher = fetcher;
        _resources = [NSMutableDictionary dictionary];
        _readingOrder = [NSMutableArray array];
        _tableOfContents = [NSMutableArray array];
        _images = [NSMutableArray array];
        _styles = [NSMutableDictionary dictionary];
        _abstractNums = [NSMutableDictionary dictionary];
        _nums = [NSMutableDictionary dictionary];
        _counters = [NSMutableDictionary dictionary];
        _footnotes = [NSMutableDictionary dictionary];
        _endnotes = [NSMutableDictionary dictionary];
        _noteLabels = [NSMutableDictionary dictionary];
        _chapters = [NSMutableArray array];
        _textSample = [NSMutableString string];
        _bookmarks = [NSMutableDictionary dictionary];
        _tocNodes = [NSMutableArray array];
        _imagePaths = [NSMutableSet set];
    }
    return self;
}

#pragma mark Package

- (RDXMLElement *)XMLAtPath:(NSString *)path {
    if (path.length == 0) {
        return nil;
    }
    NSData *data = [[_fetcher resourceForHREF:path] readWithError:NULL];
    return data.length > 0 ? [RDXMLDocument documentWithData:data error:NULL].root : nil;
}

- (NSDictionary<NSString *, RDDOCXRelationship *> *)relationshipsOfPart:(NSString *)part {
    NSMutableDictionary *relationships = [NSMutableDictionary dictionary];
    NSString *directory = part.stringByDeletingLastPathComponent;
    for (RDXMLElement *element in [[self XMLAtPath:RDRelationshipsPath(part)] childrenNamed:@"Relationship"]) {
        NSString *identifier = [element attributeForName:@"Id"];
        NSString *target = [element attributeForName:@"Target"];
        if (!identifier || !target) {
            continue;
        }
        RDDOCXRelationship *relationship = [[RDDOCXRelationship alloc] init];
        relationship.type = [element attributeForName:@"Type"] ?: @"";
        relationship.external = [[element attributeForName:@"TargetMode"] isEqualToString:@"External"];
        relationship.target = relationship.external ? target : RDResolvePath(directory, target);
        relationships[identifier] = relationship;
    }
    return relationships;
}

- (NSString *)targetOfType:(NSString *)type in:(NSDictionary<NSString *, RDDOCXRelationship *> *)relationships {
    for (RDDOCXRelationship *relationship in relationships.allValues) {
        if (!relationship.external && [relationship.type hasSuffix:type]) {
            return relationship.target;
        }
    }
    return nil;
}

- (NSString *)partOfType:(NSString *)type defaultName:(NSString *)name {
    return [self targetOfType:type in:_documentRelationships] ?: RDResolvePath(_documentDirectory, name);
}

- (void)loadStyles {
    RDXMLElement *root = [self XMLAtPath:[self partOfType:@"/styles" defaultName:@"styles.xml"]];
    for (RDXMLElement *element in [root childrenNamed:@"style"]) {
        NSString *identifier = [element attributeForName:@"styleId"];
        if (!identifier) {
            continue;
        }
        RDDOCXStyle *style = [[RDDOCXStyle alloc] init];
        style.name = RDVal([element firstChildNamed:@"name"]);
        style.basedOn = RDVal([element firstChildNamed:@"basedOn"]);
        style.pPr = [element firstChildNamed:@"pPr"];
        style.rPr = [element firstChildNamed:@"rPr"];
        _styles[identifier] = style;
        NSString *isDefault = [element attributeForName:@"default"];
        if ([[element attributeForName:@"type"] isEqualToString:@"paragraph"] && ([isDefault isEqualToString:@"1"] || [isDefault isEqualToString:@"true"])) {
            _defaultParagraphStyle = identifier;
        }
    }
}

- (void)loadNumbering {
    RDXMLElement *root = [self XMLAtPath:[self partOfType:@"/numbering" defaultName:@"numbering.xml"]];
    for (RDXMLElement *element in [root childrenNamed:@"abstractNum"]) {
        NSMutableArray<RDDOCXLevel *> *levels = [NSMutableArray array];
        for (NSInteger i = 0; i < 9; i++) {
            RDDOCXLevel *level = [[RDDOCXLevel alloc] init];
            level.start = 1;
            level.format = @"decimal";
            level.text = [NSString stringWithFormat:@"%%%ld.", (long)i + 1];
            [levels addObject:level];
        }
        for (RDXMLElement *lvl in [element childrenNamed:@"lvl"]) {
            NSInteger index = [lvl attributeForName:@"ilvl"].integerValue;
            if (index < 0 || index >= 9) {
                continue;
            }
            RDDOCXLevel *level = levels[(NSUInteger)index];
            NSString *start = RDVal([lvl firstChildNamed:@"start"]);
            if (start) {
                level.start = start.integerValue;
            }
            level.format = RDVal([lvl firstChildNamed:@"numFmt"]) ?: level.format;
            RDXMLElement *text = [lvl firstChildNamed:@"lvlText"];
            if (text) {
                level.text = RDVal(text) ?: @"";
            }
            level.ind = [[lvl firstChildNamed:@"pPr"] firstChildNamed:@"ind"];
        }
        NSString *identifier = [element attributeForName:@"abstractNumId"];
        if (identifier) {
            _abstractNums[identifier] = levels;
        }
    }
    for (RDXMLElement *element in [root childrenNamed:@"num"]) {
        NSString *identifier = [element attributeForName:@"numId"];
        NSString *abstractId = RDVal([element firstChildNamed:@"abstractNumId"]);
        if (!identifier || !abstractId) {
            continue;
        }
        RDDOCXNum *num = [[RDDOCXNum alloc] init];
        num.abstractId = abstractId;
        num.startOverrides = [NSMutableDictionary dictionary];
        for (RDXMLElement *override in [element childrenNamed:@"lvlOverride"]) {
            NSString *start = RDVal([override firstChildNamed:@"startOverride"]);
            if (start) {
                num.startOverrides[@([override attributeForName:@"ilvl"].integerValue)] = @(start.integerValue);
            }
        }
        _nums[identifier] = num;
    }
}

- (void)loadNotes:(NSString *)type into:(NSMutableDictionary<NSString *, RDXMLElement *> *)notes relationships:(NSDictionary **)relationships {
    NSString *path = [self partOfType:[@"/" stringByAppendingString:type] defaultName:[type stringByAppendingString:@".xml"]];
    RDXMLElement *root = [self XMLAtPath:path];
    NSString *name = [type substringToIndex:type.length - 1];
    for (RDXMLElement *note in [root childrenNamed:name]) {
        NSString *identifier = [note attributeForName:@"id"];
        NSString *noteType = [note attributeForName:@"type"];
        if (identifier && (!noteType || [noteType isEqualToString:@"normal"])) {
            notes[identifier] = note;
        }
    }
    *relationships = root ? [self relationshipsOfPart:path] : @{};
}

- (void)loadCoreProperties:(NSDictionary<NSString *, RDDOCXRelationship *> *)packageRelationships {
    NSString *path = [self targetOfType:@"/metadata/core-properties" in:packageRelationships] ?: @"docProps/core.xml";
    RDXMLElement *root = [self XMLAtPath:path];
    NSString *title = RDCollapsed([root firstChildNamed:@"title"].textContent ?: @"");
    for (NSString *prefix in @[ @"Microsoft Word - ", @"Microsoft Word-" ]) {
        if ([title hasPrefix:prefix]) {
            title = [[title substringFromIndex:prefix.length] stringByDeletingPathExtension];
        }
    }
    _title = title.length > 0 ? title : nil;
    NSString *author = RDCollapsed([root firstChildNamed:@"creator"].textContent ?: @"");
    _author = author.length > 0 ? author : nil;
    NSString *language = RDCollapsed([root firstChildNamed:@"language"].textContent ?: @"");
    _language = language.length > 0 ? language : nil;
    NSString *summary = RDCollapsed([root firstChildNamed:@"description"].textContent ?: @"");
    _summary = summary.length > 0 ? summary : nil;
}

#pragma mark Styles

/// Style of a paragraph and its ancestors.
- (NSArray<RDDOCXStyle *> *)styleChain:(NSString *)identifier {
    NSMutableArray<RDDOCXStyle *> *chain = [NSMutableArray array];
    RDDOCXStyle *style = identifier ? _styles[identifier] : nil;
    while (style && chain.count < 10 && ![chain containsObject:style]) {
        [chain addObject:style];
        style = style.basedOn ? _styles[style.basedOn] : nil;
    }
    return chain;
}

- (NSString *)styleOfParagraph:(RDXMLElement *)pPr {
    return RDVal([pPr firstChildNamed:@"pStyle"]) ?: _defaultParagraphStyle;
}

/// Paragraph property, set directly or by the paragraph style.
- (RDXMLElement *)property:(NSString *)name ofParagraph:(RDXMLElement *)pPr {
    RDXMLElement *property = [pPr firstChildNamed:name];
    if (property) {
        return property;
    }
    for (RDDOCXStyle *style in [self styleChain:[self styleOfParagraph:pPr]]) {
        property = [style.pPr firstChildNamed:name];
        if (property) {
            return property;
        }
    }
    return nil;
}

/// Outline level of a paragraph (1 for `Heading 1`), 0 for a document title and -1 for body text.
- (NSInteger)headingLevelOfParagraph:(RDXMLElement *)paragraph {
    static NSRegularExpression *headingName;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        headingName = [NSRegularExpression regularExpressionWithPattern:@"^(?:heading|标题)\\s*([1-9])$" options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    RDXMLElement *pPr = [paragraph firstChildNamed:@"pPr"];
    NSString *outline = RDVal([pPr firstChildNamed:@"outlineLvl"]);
    if (outline) {
        return outline.integerValue < 9 ? outline.integerValue + 1 : -1;
    }
    for (RDDOCXStyle *style in [self styleChain:[self styleOfParagraph:pPr]]) {
        NSString *name = [style.name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] ?: @"";
        NSTextCheckingResult *match = [headingName firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
        if (match) {
            return [name substringWithRange:[match rangeAtIndex:1]].integerValue;
        }
        if ([name caseInsensitiveCompare:@"title"] == NSOrderedSame || [name isEqualToString:@"标题"]) {
            return 0;
        }
        outline = RDVal([style.pPr firstChildNamed:@"outlineLvl"]);
        if (outline) {
            return outline.integerValue < 9 ? outline.integerValue + 1 : -1;
        }
    }
    return -1;
}

- (RDDOCXFormat)formatOfRun:(RDXMLElement *)rPr {
    NSMutableArray<RDXMLElement *> *properties = [NSMutableArray array];
    for (RDDOCXStyle *style in [self styleChain:RDVal([rPr firstChildNamed:@"rStyle"])]) {
        if (style.rPr) {
            [properties insertObject:style.rPr atIndex:0];
        }
    }
    if (rPr) {
        [properties addObject:rPr];
    }
    RDDOCXFormat format = 0;
    for (RDXMLElement *element in properties) {
        NSArray<NSArray *> *toggles = @[ @[ @"b", @(RDDOCXFormatBold) ], @[ @"i", @(RDDOCXFormatItalic) ],
                                         @[ @"strike", @(RDDOCXFormatStrike) ], @[ @"dstrike", @(RDDOCXFormatStrike) ] ];
        for (NSArray *toggle in toggles) {
            RDXMLElement *property = [element firstChildNamed:toggle[0]];
            if (property) {
                RDDOCXFormat flag = [toggle[1] unsignedIntegerValue];
                format = RDOnOff(property) ? format | flag : format & ~flag;
            }
        }
        RDXMLElement *underline = [element firstChildNamed:@"u"];
        if (underline) {
            format = RDOnOff(underline) ? format | RDDOCXFormatUnderline : format & ~RDDOCXFormatUnderline;
        }
        NSString *vertical = RDVal([element firstChildNamed:@"vertAlign"]);
        if (vertical) {
            format &= ~(RDDOCXFormatSuperscript | RDDOCXFormatSubscript);
            if ([vertical isEqualToString:@"superscript"]) {
                format |= RDDOCXFormatSuperscript;
            } else if ([vertical isEqualToString:@"subscript"]) {
                format |= RDDOCXFormatSubscript;
            }
        }
    }
    return format;
}

#pragma mark Numbering

/// Label of a list item, advancing the counters of its list.
- (NSString *)listLabelOfParagraph:(RDXMLElement *)pPr indentation:(RDXMLElement **)indentation {
    RDXMLElement *numPr = [pPr firstChildNamed:@"numPr"];
    NSString *numId = RDVal([numPr firstChildNamed:@"numId"]);
    NSString *ilvl = RDVal([numPr firstChildNamed:@"ilvl"]);
    if (!numId) {
        for (RDDOCXStyle *style in [self styleChain:[self styleOfParagraph:pPr]]) {
            RDXMLElement *styleNumPr = [style.pPr firstChildNamed:@"numPr"];
            numId = RDVal([styleNumPr firstChildNamed:@"numId"]);
            if (numId) {
                ilvl = ilvl ?: RDVal([styleNumPr firstChildNamed:@"ilvl"]);
                break;
            }
        }
    }
    RDDOCXNum *num = numId ? _nums[numId] : nil;
    NSArray<RDDOCXLevel *> *levels = num ? _abstractNums[num.abstractId] : nil;
    if (!levels) {
        return nil;
    }
    NSInteger index = MAX(0, MIN(8, ilvl.integerValue));
    RDDOCXCounters *counters = _counters[numId];
    if (!counters) {
        counters = [[RDDOCXCounters alloc] init];
        _counters[numId] = counters;
    }
    NSInteger (^start)(NSInteger) = ^NSInteger(NSInteger i) {
        NSNumber *override = num.startOverrides[@(i)];
        return override ? override.integerValue : levels[(NSUInteger)i].start;
    };
    counters->values[index] = counters->started[index] ? counters->values[index] + 1 : start(index);
    counters->started[index] = YES;
    for (NSInteger i = index + 1; i < 9; i++) {
        counters->started[i] = NO;
    }

    RDDOCXLevel *level = levels[(NSUInteger)index];
    *indentation = level.ind;
    if ([level.format isEqualToString:@"bullet"]) {
        return RDBullet(level.text);
    }
    NSMutableString *label = [level.text mutableCopy];
    for (NSInteger i = 0; i <= index; i++) {
        NSString *placeholder = [NSString stringWithFormat:@"%%%ld", (long)i + 1];
        if ([label rangeOfString:placeholder].location == NSNotFound) {
            continue;
        }
        NSInteger value = counters->started[i] ? counters->values[i] : start(i);
        NSString *format = i == index ? level.format : levels[(NSUInteger)i].format;
        [label replaceOccurrencesOfString:placeholder withString:RDFormattedNumber(value, format) options:0 range:NSMakeRange(0, label.length)];
    }
    return label;
}

#pragma mark Chapters

- (void)startChapter {
    RDDOCXChapter *chapter = [[RDDOCXChapter alloc] init];
    NSString *name = [NSString stringWithFormat:@"rd-%04lu.xhtml", (unsigned long)_chapters.count + 1];
    chapter.href = _documentDirectory.length > 0 ? [_documentDirectory stringByAppendingPathComponent:name] : name;
    [_chapters addObject:chapter];
    _chapter = chapter;
    _output = chapter.body;
}

- (void)collectHeadingLevels:(NSArray<RDXMLElement *> *)elements into:(NSCountedSet<NSNumber *> *)levels {
    for (RDXMLElement *element in elements) {
        NSString *name = element.name;
        if ([name isEqualToString:@"p"]) {
            NSInteger level = [self headingLevelOfParagraph:element];
            if (level >= 1) {
                NSMutableString *text = [NSMutableString string];
                for (RDXMLElement *t in [element descendantsNamed:@"t"]) {
                    [text appendString:t.textContent];
                }
                if (!RDIsBlank(text)) {
                    [levels addObject:@(level)];
                }
            }
        } else if ([name isEqualToString:@"sdt"]) {
            [self collectHeadingLevels:[element firstChildNamed:@"sdtContent"].children into:levels];
        } else if ([name isEqualToString:@"customXml"]) {
            [self collectHeadingLevels:element.children into:levels];
        } else if ([name isEqualToString:@"AlternateContent"]) {
            [self collectHeadingLevels:[element firstChildNamed:@"Choice"].children into:levels];
        }
    }
}

#pragma mark Blocks

- (void)renderBlocks:(NSArray<RDXMLElement *> *)elements {
    for (RDXMLElement *element in elements) {
        NSString *name = element.name;
        if ([name isEqualToString:@"p"]) {
            [self renderParagraph:element];
        } else if ([name isEqualToString:@"tbl"]) {
            [self renderTable:element];
        } else if ([name isEqualToString:@"sdt"]) {
            [self renderBlocks:[element firstChildNamed:@"sdtContent"].children];
        } else if ([@[ @"customXml", @"ins", @"moveTo" ] containsObject:name]) {
            [self renderBlocks:element.children];
        } else if ([name isEqualToString:@"AlternateContent"]) {
            [self renderBlocks:[element firstChildNamed:@"Choice"].children];
        } else if ([name isEqualToString:@"bookmarkStart"]) {
            NSString *anchor = [self bookmarkHTML:element];
            if (anchor) {
                [_output appendString:anchor];
            }
        }
    }
}

- (NSString *)paragraphStyleAttribute:(RDXMLElement *)pPr listIndentation:(RDXMLElement *)listIndentation {
    NSMutableArray<NSString *> *declarations = [NSMutableArray array];
    NSString *alignment = RDVal([self property:@"jc" ofParagraph:pPr]);
    if ([alignment isEqualToString:@"center"]) {
        [declarations addObject:@"text-align:center"];
    } else if ([alignment isEqualToString:@"right"] || [alignment isEqualToString:@"end"]) {
        [declarations addObject:@"text-align:right"];
    }

    RDXMLElement *indentation = [pPr firstChildNamed:@"ind"] ?: listIndentation ?: [self property:@"ind" ofParagraph:pPr];
    double left = ([indentation attributeForName:@"left"] ?: [indentation attributeForName:@"start"]).doubleValue / RDDOCXTwipsPerEm;
    double hanging = [indentation attributeForName:@"hanging"].doubleValue / RDDOCXTwipsPerEm;
    NSString *firstLineChars = [indentation attributeForName:@"firstLineChars"];
    double firstLine = firstLineChars.doubleValue > 0 ? firstLineChars.doubleValue / 100 : [indentation attributeForName:@"firstLine"].doubleValue / RDDOCXTwipsPerEm;
    if (_nesting > 0) {
        // Table cells and text boxes are narrow.
        left = 0;
        hanging = 0;
    }
    if (left > 0.1) {
        [declarations addObject:[NSString stringWithFormat:@"margin-left:%@", RDEm(left)]];
    }
    if (hanging > 0.1 && left > 0.1) {
        [declarations addObject:[NSString stringWithFormat:@"text-indent:-%@", RDEm(MIN(hanging, left))]];
    } else if (firstLine > 0.1 && ![alignment isEqualToString:@"center"]) {
        [declarations addObject:[NSString stringWithFormat:@"text-indent:%@", RDEm(firstLine)]];
    }
    return declarations.count > 0 ? [NSString stringWithFormat:@" style=\"%@\"", [declarations componentsJoinedByString:@";"]] : @"";
}

- (void)renderParagraph:(RDXMLElement *)paragraph {
    RDXMLElement *pPr = [paragraph firstChildNamed:@"pPr"];
    NSInteger level = [self headingLevelOfParagraph:paragraph];
    RDXMLElement *listIndentation = nil;
    NSString *label = [self listLabelOfParagraph:pPr indentation:&listIndentation];

    BOOL isHeading = level >= 1 && _nesting == 0;
    if (_nesting == 0 && _chapter.hasContent && !_chapter.titleOnly) {
        BOOL splits = isHeading && _splitLevel > 0 && level <= _splitLevel;
        if (splits || (!isHeading && _chapter.length > RDDOCXMaxChapterLength)) {
            [self startChapter];
        }
    }

    RDDOCXInline *content = [[RDDOCXInline alloc] init];
    [self renderInline:paragraph.children into:content];
    [content flush];
    BOOL empty = RDIsBlank([content.text stringByReplacingOccurrencesOfString:@"\u2003" withString:@" "]) && !content.hasMedia;
    if (empty) {
        if (content.hasAnchors) {
            [_output appendString:content.html];
        }
        [self renderDeferred:content.deferred];
        return;
    }

    NSString *text = RDCollapsed(content.text);
    if (_textSample.length < 10000) {
        [_textSample appendString:text];
        [_textSample appendString:@"\n"];
    }
    if (level == 0 && !_firstTitleParagraph) {
        _firstTitleParagraph = text;
    }

    NSString *labelHTML = @"";
    if (label.length > 0) {
        unichar last = [label characterAtIndex:label.length - 1];
        BOOL spaced = !(last >= 0x2E80 && last <= 0x9FFF) && !(last >= 0xFF00 && last <= 0xFFEF);
        labelHTML = [NSString stringWithFormat:@"<span class=\"rd-label\">%@</span>%@", RDEscape(label), spaced ? @" " : @""];
    }
    NSString *style = [self paragraphStyleAttribute:pPr listIndentation:listIndentation];
    if (isHeading) {
        NSInteger relative = MAX(1, MIN(6, level - _topLevel + 1));
        NSString *identifier = [NSString stringWithFormat:@"rd-h-%lu", (unsigned long)++_headingCount];
        [_output appendFormat:@"<h%ld id=\"%@\"%@>%@%@</h%ld>\n", (long)relative, identifier, style, labelHTML, content.html, (long)relative];
        NSString *title = label.length > 0 ? RDCollapsed([NSString stringWithFormat:@"%@ %@", label, text]) : text;
        if (relative <= RDDOCXMaxTOCDepth) {
            NSString *href = _chapter.hasContent ? [NSString stringWithFormat:@"%@#%@", _chapter.href, identifier] : _chapter.href;
            RDDOCXTOCNode *node = [[RDDOCXTOCNode alloc] init];
            node.link = [RDLink linkWithHREF:href type:RDMediaType.XHTML.string title:title rels:nil];
            node.level = relative;
            [_tocNodes addObject:node];
        }
        _chapter.title = _chapter.title ?: title;
    } else if (level == 0 && _nesting == 0) {
        [_output appendFormat:@"<h1 class=\"rd-doc-title\"%@>%@</h1>\n", style, content.html];
    } else {
        [_output appendFormat:@"<p%@>%@%@</p>\n", style, labelHTML, content.html];
    }
    _chapter.titleOnly = level == 0 && _nesting == 0 && (!_chapter.hasContent || _chapter.titleOnly);
    _chapter.hasContent = YES;
    _chapter.length += text.length;
    [self renderDeferred:content.deferred];
}

/// Text boxes are displayed after the paragraph which anchors them.
- (void)renderDeferred:(NSArray<RDXMLElement *> *)textBoxes {
    _nesting++;
    for (RDXMLElement *textBox in textBoxes) {
        [self renderBlocks:textBox.children];
    }
    _nesting--;
}

- (void)renderTable:(RDXMLElement *)table {
    _nesting++;
    NSMutableString *saved = _output;

    // Grid position of the cells, to compute the vertical merges.
    NSMutableArray<NSArray<NSDictionary *> *> *rows = [NSMutableArray array];
    for (RDXMLElement *tr in [table childrenNamed:@"tr"]) {
        NSMutableArray<NSDictionary *> *cells = [NSMutableArray array];
        NSInteger column = RDVal([[tr firstChildNamed:@"trPr"] firstChildNamed:@"gridBefore"]).integerValue;
        NSMutableArray<RDXMLElement *> *tcs = [[tr childrenNamed:@"tc"] mutableCopy];
        for (RDXMLElement *sdt in [tr childrenNamed:@"sdt"]) {
            [tcs addObjectsFromArray:[[sdt firstChildNamed:@"sdtContent"] childrenNamed:@"tc"]];
        }
        for (RDXMLElement *tc in tcs) {
            RDXMLElement *tcPr = [tc firstChildNamed:@"tcPr"];
            NSInteger span = MAX(1, RDVal([tcPr firstChildNamed:@"gridSpan"]).integerValue);
            RDXMLElement *vMerge = [tcPr firstChildNamed:@"vMerge"];
            NSInteger merge = vMerge ? ([RDVal(vMerge) isEqualToString:@"restart"] ? 1 : 2) : 0;
            [cells addObject:@{ @"tc" : tc, @"column" : @(column), @"span" : @(span), @"merge" : @(merge) }];
            column += span;
        }
        [rows addObject:cells];
    }

    NSMutableString *html = [NSMutableString stringWithString:@"<table class=\"rd-table\"><tbody>\n"];
    for (NSUInteger r = 0; r < rows.count; r++) {
        [html appendString:@"<tr>"];
        for (NSDictionary *cell in rows[r]) {
            NSInteger merge = [cell[@"merge"] integerValue];
            if (merge == 2) {
                continue;
            }
            NSUInteger rowSpan = 1;
            if (merge == 1) {
                for (NSUInteger next = r + 1; next < rows.count; next++) {
                    BOOL continued = NO;
                    for (NSDictionary *other in rows[next]) {
                        if ([other[@"column"] isEqual:cell[@"column"]] && [other[@"merge"] integerValue] == 2) {
                            continued = YES;
                            break;
                        }
                    }
                    if (!continued) {
                        break;
                    }
                    rowSpan++;
                }
            }
            RDXMLElement *tc = cell[@"tc"];
            _output = [NSMutableString string];
            [self renderBlocks:tc.children];
            NSMutableString *attributes = [NSMutableString string];
            if ([cell[@"span"] integerValue] > 1) {
                [attributes appendFormat:@" colspan=\"%@\"", cell[@"span"]];
            }
            if (rowSpan > 1) {
                [attributes appendFormat:@" rowspan=\"%lu\"", (unsigned long)rowSpan];
            }
            [html appendFormat:@"<td%@>%@</td>", attributes, _output];
        }
        [html appendString:@"</tr>\n"];
    }
    [html appendString:@"</tbody></table>\n"];

    _output = saved;
    _nesting--;
    if (rows.count > 0) {
        [_output appendString:html];
        _chapter.hasContent = YES;
        _chapter.titleOnly = NO;
    }
}

#pragma mark Inline content

- (NSString *)bookmarkHTML:(RDXMLElement *)bookmark {
    NSString *name = [bookmark attributeForName:@"name"];
    if (name.length == 0 || [name isEqualToString:@"_GoBack"] || _renderingNote) {
        return nil;
    }
    NSString *identifier = RDEscape(name);
    if (!_bookmarks[identifier]) {
        _bookmarks[identifier] = @(_chapters.count - 1);
    }
    return [NSString stringWithFormat:@"<span id=\"%@\"></span>", identifier];
}

- (void)renderInline:(NSArray<RDXMLElement *> *)elements into:(RDDOCXInline *)content {
    for (RDXMLElement *element in elements) {
        NSString *name = element.name;
        if ([name isEqualToString:@"r"]) {
            [self renderRun:element into:content];
        } else if ([name isEqualToString:@"hyperlink"]) {
            [self renderHyperlink:element into:content];
        } else if ([name isEqualToString:@"bookmarkStart"]) {
            NSString *anchor = [self bookmarkHTML:element];
            if (anchor) {
                [content appendRaw:anchor];
                content.hasAnchors = YES;
            }
        } else if ([@[ @"ins", @"moveTo", @"smartTag", @"customXml", @"fldSimple", @"sdtContent", @"dir", @"bdo" ] containsObject:name]) {
            [self renderInline:element.children into:content];
        } else if ([name isEqualToString:@"sdt"]) {
            [self renderInline:[element firstChildNamed:@"sdtContent"].children into:content];
        } else if ([name isEqualToString:@"AlternateContent"]) {
            [self renderInline:[element firstChildNamed:@"Choice"].children into:content];
        } else if ([name isEqualToString:@"oMath"] || [name isEqualToString:@"oMathPara"]) {
            NSMutableString *math = [NSMutableString string];
            for (RDXMLElement *t in [element descendantsNamed:@"t"]) {
                [math appendString:t.textContent];
            }
            [content.text appendString:math];
            [content append:RDEscape(math) format:RDDOCXFormatItalic];
        }
    }
}

- (void)renderHyperlink:(RDXMLElement *)hyperlink into:(RDDOCXInline *)content {
    RDDOCXInline *inner = [[RDDOCXInline alloc] init];
    inner.inLink = YES;
    [self renderInline:hyperlink.children into:inner];
    [inner flush];
    [content absorb:inner];

    NSString *href = nil;
    RDDOCXRelationship *relationship = _relationships[[hyperlink attributeForName:@"id"] ?: @""];
    NSString *anchor = [hyperlink attributeForName:@"anchor"];
    if (relationship.external) {
        NSString *scheme = [NSURL URLWithString:relationship.target].scheme.lowercaseString;
        if ([@[ @"http", @"https", @"mailto", @"tel" ] containsObject:scheme ?: @""]) {
            href = anchor.length > 0 ? [NSString stringWithFormat:@"%@#%@", relationship.target, anchor] : relationship.target;
        }
    } else if (anchor.length > 0 && !_renderingNote) {
        // Resolved once the chapter of each bookmark is known.
        href = [@"rd-anchor:" stringByAppendingString:anchor];
    }
    if (href && inner.html.length > 0) {
        [content appendRaw:[NSString stringWithFormat:@"<a href=\"%@\">%@</a>", RDEscape(href), inner.html]];
    } else {
        [content appendRaw:inner.html];
    }
}

- (void)renderRun:(RDXMLElement *)run into:(RDDOCXInline *)content {
    RDXMLElement *rPr = [run firstChildNamed:@"rPr"];
    if (RDOnOff([rPr firstChildNamed:@"vanish"])) {
        return;
    }
    RDDOCXFormat format = [self formatOfRun:rPr];
    if (content.inLink) {
        format &= ~RDDOCXFormatUnderline;
    }
    if ([run firstChildNamed:@"footnoteReference"] || [run firstChildNamed:@"endnoteReference"]) {
        // The note references are already superscript.
        format &= ~(RDDOCXFormatSuperscript | RDDOCXFormatSubscript);
    }
    NSMutableString *html = [NSMutableString string];
    [self renderRunContent:run.children html:html into:content];
    [content append:html format:format];
}

- (void)renderRunContent:(NSArray<RDXMLElement *> *)elements html:(NSMutableString *)html into:(RDDOCXInline *)content {
    for (RDXMLElement *element in elements) {
        NSString *name = element.name;
        if ([name isEqualToString:@"t"]) {
            NSString *text = element.textContent;
            [content.text appendString:text];
            [html appendString:RDEscape(text)];
        } else if ([name isEqualToString:@"tab"] || [name isEqualToString:@"ptab"]) {
            [content.text appendString:@"\u2003"];
            [html appendString:@"\u2003"];
        } else if ([name isEqualToString:@"br"]) {
            NSString *type = [element attributeForName:@"type"];
            if (!type || [type isEqualToString:@"textWrapping"]) {
                [content.text appendString:@" "];
                [html appendString:@"<br/>"];
            }
        } else if ([name isEqualToString:@"cr"]) {
            [content.text appendString:@" "];
            [html appendString:@"<br/>"];
        } else if ([name isEqualToString:@"noBreakHyphen"]) {
            [content.text appendString:@"-"];
            [html appendString:@"\u2011"];
        } else if ([name isEqualToString:@"sym"]) {
            unsigned int code = (unsigned int)strtoul(([element attributeForName:@"char"] ?: @"").UTF8String, NULL, 16);
            // Symbol fonts use the private use area, which has no glyph in the fonts of the reader.
            if (code >= 0x20 && code < 0xE000) {
                unichar c = (unichar)code;
                NSString *symbol = [NSString stringWithCharacters:&c length:1];
                [content.text appendString:symbol];
                [html appendString:RDEscape(symbol)];
            }
        } else if ([name isEqualToString:@"drawing"]) {
            [html appendString:[self drawingHTML:element into:content]];
        } else if ([name isEqualToString:@"pict"] || [name isEqualToString:@"object"]) {
            [html appendString:[self pictureHTML:element into:content]];
        } else if ([name isEqualToString:@"footnoteReference"] || [name isEqualToString:@"endnoteReference"]) {
            [html appendString:[self noteReferenceHTML:element endnote:[name isEqualToString:@"endnoteReference"]]];
        } else if ([name isEqualToString:@"AlternateContent"]) {
            [self renderRunContent:[element firstChildNamed:@"Choice"].children html:html into:content];
        }
    }
}

#pragma mark Images

- (NSString *)imageHTMLForRelationship:(NSString *)identifier width:(double)width alt:(NSString *)alt into:(RDDOCXInline *)content {
    RDDOCXRelationship *relationship = identifier ? _relationships[identifier] : nil;
    if (!relationship || relationship.external) {
        return @"";
    }
    NSString *path = relationship.target;
    RDMediaType *type = [RDMediaType mediaTypeForPath:path];
    // EMF/WMF vector images cannot be displayed by WebKit.
    if (!type.isBitmap && ![type matches:RDMediaType.SVG]) {
        return @"";
    }
    if (![_imagePaths containsObject:path]) {
        [_imagePaths addObject:path];
        [_images addObject:[RDLink linkWithHREF:path type:type.string]];
    }
    content.hasMedia = YES;
    NSString *style = width >= 1 ? [NSString stringWithFormat:@" style=\"width:%.0fpx\"", width] : @"";
    return [NSString stringWithFormat:@"<img src=\"%@\" alt=\"%@\"%@/>", RDEscape(RDRelativePath(_documentDirectory, path)), RDEscape(alt), style];
}

- (NSString *)drawingHTML:(RDXMLElement *)drawing into:(RDDOCXInline *)content {
    RDXMLElement *textBox = [drawing firstDescendantNamed:@"txbxContent"];
    if (textBox) {
        [content.deferred addObject:textBox];
    }
    RDXMLElement *properties = [drawing firstDescendantNamed:@"docPr"];
    NSString *alt = [properties attributeForName:@"descr"] ?: [properties attributeForName:@"title"] ?: @"";
    NSArray<RDXMLElement *> *blips = [drawing descendantsNamed:@"blip"];
    double width = blips.count == 1 ? [[drawing firstDescendantNamed:@"extent"] attributeForName:@"cx"].doubleValue / RDDOCXEMUPerPixel : 0;
    NSMutableString *html = [NSMutableString string];
    for (RDXMLElement *blip in blips) {
        [html appendString:[self imageHTMLForRelationship:[blip attributeForName:@"embed"] width:width alt:alt into:content]];
    }
    return html;
}

/// VML picture of the legacy documents.
- (NSString *)pictureHTML:(RDXMLElement *)picture into:(RDDOCXInline *)content {
    RDXMLElement *textBox = [picture firstDescendantNamed:@"txbxContent"];
    if (textBox) {
        [content.deferred addObject:textBox];
    }
    RDXMLElement *imageData = [picture firstDescendantNamed:@"imagedata"];
    if (!imageData) {
        return @"";
    }
    double width = 0;
    NSString *style = [[picture firstDescendantNamed:@"shape"] attributeForName:@"style"] ?: @"";
    NSRange range = [style rangeOfString:@"width:"];
    if (range.location != NSNotFound) {
        NSString *value = [style substringFromIndex:NSMaxRange(range)];
        width = value.doubleValue;
        if ([value rangeOfString:@"pt"].location != NSNotFound && [value rangeOfString:@"pt"].location < 12) {
            width = width * 4.0 / 3.0;
        }
    }
    NSString *alt = [imageData attributeForName:@"title"] ?: @"";
    return [self imageHTMLForRelationship:[imageData attributeForName:@"id"] width:width alt:alt into:content];
}

#pragma mark Notes

- (NSString *)noteReferenceHTML:(RDXMLElement *)reference endnote:(BOOL)endnote {
    if (_renderingNote) {
        return @"";
    }
    NSString *identifier = [reference attributeForName:@"id"] ?: @"";
    RDXMLElement *note = (endnote ? _endnotes : _footnotes)[identifier];
    if (!note) {
        return @"";
    }
    NSString *anchor = [NSString stringWithFormat:@"%@%@", endnote ? @"rd-en-" : @"rd-fn-", RDEscape(identifier)];
    NSString *label = _noteLabels[anchor];
    if (!label) {
        label = endnote ? RDRomanNumber((NSInteger)++_endnoteCount).lowercaseString : [NSString stringWithFormat:@"%lu", (unsigned long)++_footnoteCount];
        _noteLabels[anchor] = label;
    }
    if (![_chapter.noteIds containsObject:anchor]) {
        [_chapter.noteIds addObject:anchor];
        [_chapter.notes appendString:[self asideOfNote:note anchor:anchor relationships:endnote ? _endnoteRelationships : _footnoteRelationships]];
    }
    return [NSString stringWithFormat:@"<a epub:type=\"noteref\" class=\"rd-noteref\" href=\"#%@\"><sup>%@</sup></a>", anchor, label];
}

/// Pop-up note, hidden in the text by the navigator style sheet.
- (NSString *)asideOfNote:(RDXMLElement *)note anchor:(NSString *)anchor relationships:(NSDictionary *)relationships {
    _renderingNote = YES;
    NSDictionary *saved = _relationships;
    _relationships = relationships;
    NSMutableString *html = [NSMutableString stringWithFormat:@"<aside epub:type=\"footnote\" id=\"%@\">", anchor];
    for (RDXMLElement *paragraph in [note descendantsNamed:@"p"]) {
        RDDOCXInline *content = [[RDDOCXInline alloc] init];
        [self renderInline:paragraph.children into:content];
        [content flush];
        if (!RDIsBlank(content.text) || content.hasMedia) {
            [html appendFormat:@"<p>%@</p>", content.html];
        }
    }
    [html appendString:@"</aside>\n"];
    _relationships = saved;
    _renderingNote = NO;
    return html;
}

#pragma mark Conversion

- (BOOL)convertWithError:(NSError **)error {
    NSDictionary *packageRelationships = [self relationshipsOfPart:@""];
    NSString *documentPath = [self targetOfType:@"/officeDocument" in:packageRelationships] ?: @"word/document.xml";
    RDXMLElement *body = [[self XMLAtPath:documentPath] firstChildNamed:@"body"];
    if (!body) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Invalid Word document: the main document is missing"));
        return NO;
    }
    _documentDirectory = documentPath.stringByDeletingLastPathComponent;
    _documentRelationships = [self relationshipsOfPart:documentPath];
    _relationships = _documentRelationships;
    [self loadStyles];
    [self loadNumbering];
    NSDictionary *relationships = nil;
    [self loadNotes:@"footnotes" into:_footnotes relationships:&relationships];
    _footnoteRelationships = relationships;
    [self loadNotes:@"endnotes" into:_endnotes relationships:&relationships];
    _endnoteRelationships = relationships;
    [self loadCoreProperties:packageRelationships];

    // The chapters start at the highest heading level used several times.
    NSCountedSet<NSNumber *> *levels = [[NSCountedSet alloc] init];
    [self collectHeadingLevels:body.children into:levels];
    _topLevel = 1;
    _splitLevel = 0;
    NSArray<NSNumber *> *sortedLevels = [levels.allObjects sortedArrayUsingSelector:@selector(compare:)];
    if (sortedLevels.count > 0) {
        _topLevel = sortedLevels.firstObject.integerValue;
    }
    for (NSNumber *level in sortedLevels) {
        if ([levels countForObject:level] >= 2) {
            _splitLevel = level.integerValue;
            break;
        }
    }

    [self startChapter];
    [self renderBlocks:body.children];

    _title = _title ?: _firstTitleParagraph;
    if (!_language) {
        _language = [RDTextParser languageOfText:_textSample];
    }
    [self finishChapters];
    if (_readingOrder.count == 0) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"The Word document is empty"));
        return NO;
    }
    return YES;
}

- (void)finishChapters {
    NSRegularExpression *anchorRegex = [NSRegularExpression regularExpressionWithPattern:@"href=\"rd-anchor:([^\"]*)\"" options:0 error:NULL];
    NSString *previousTitle = nil;
    for (NSUInteger i = 0; i < _chapters.count; i++) {
        RDDOCXChapter *chapter = _chapters[i];
        if (!chapter.hasContent) {
            continue;
        }
        chapter.title = chapter.title ?: previousTitle ?: _title ?: @"";
        previousTitle = chapter.title;

        NSMutableString *body = [NSMutableString stringWithFormat:@"<section>\n%@</section>\n%@", chapter.body, chapter.notes];
        NSString *source = [body copy];
        for (NSTextCheckingResult *match in [anchorRegex matchesInString:source options:0 range:NSMakeRange(0, source.length)].reverseObjectEnumerator) {
            NSString *name = [source substringWithRange:[match rangeAtIndex:1]];
            NSNumber *index = _bookmarks[name];
            NSString *href = [NSString stringWithFormat:@"#%@", name];
            if (index && index.unsignedIntegerValue != i && index.unsignedIntegerValue < _chapters.count) {
                href = [NSString stringWithFormat:@"%@#%@", _chapters[index.unsignedIntegerValue].href.lastPathComponent, name];
            }
            [body replaceCharactersInRange:match.range withString:[NSString stringWithFormat:@"href=\"%@\"", href]];
        }
        _resources[chapter.href] = [RDTextParser XHTMLDocumentWithTitle:chapter.title language:_language style:RDDOCXStyleSheet body:body];
        [_readingOrder addObject:[RDLink linkWithHREF:chapter.href type:RDMediaType.XHTML.string title:chapter.title rels:nil]];
    }

    // Headings always belong to a chapter with content, which is kept.
    NSMutableArray<RDDOCXTOCNode *> *roots = [NSMutableArray array];
    NSMutableArray<RDDOCXTOCNode *> *stack = [NSMutableArray array];
    for (RDDOCXTOCNode *node in _tocNodes) {
        while (stack.count > 0 && stack.lastObject.level >= node.level) {
            [stack removeLastObject];
        }
        if (stack.count > 0) {
            [stack.lastObject.children addObject:node];
        } else {
            [roots addObject:node];
        }
        [stack addObject:node];
    }
    for (RDDOCXTOCNode *root in roots) {
        [_tableOfContents addObject:[root resolvedLink]];
    }
    if (_tableOfContents.count == 0) {
        for (RDLink *link in _readingOrder) {
            [_tableOfContents addObject:[RDLink linkWithHREF:link.href type:link.type title:link.title rels:nil]];
        }
    }
}

@end

#pragma mark - RDDOCXParser

@implementation RDDOCXParser

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    if ([asset.mediaType matches:RDMediaType.DOC]) {
        RDSetError(error, RDMakeError(RDErrorUnsupportedFormat, @"Word 97-2003 documents (.doc) are not supported, save them as .docx"));
        return nil;
    }
    if (![asset.mediaType matches:RDMediaType.DOCX]) {
        return nil;
    }
    RDDOCXConverter *converter = [[RDDOCXConverter alloc] initWithFetcher:asset.fetcher];
    if (![converter convertWithError:error]) {
        return nil;
    }

    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.conformsTo = @[ RDProfileDOCX ];
    metadata.localizedTitle = [RDLocalizedString stringWithString:converter.title.length > 0 ? converter.title : asset.name];
    if (converter.author) {
        metadata.authors = @[ [RDContributor contributorWithName:converter.author] ];
    }
    if (converter.language) {
        metadata.languages = @[ converter.language ];
    }
    if (converter.summary) {
        metadata.descriptionText = converter.summary;
    }
    RDManifest *manifest = [[RDManifest alloc] initWithMetadata:metadata
                                                          links:@[]
                                                   readingOrder:converter.readingOrder
                                                      resources:converter.images
                                                tableOfContents:converter.tableOfContents
                                                 subcollections:nil];
    // The chapters are served from memory, the images from the package.
    RDFetcher *fetcher = [[RDDataFetcher alloc] initWithResources:converter.resources fallback:asset.fetcher];
    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = [RDEPUBPositionsService factory];
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:fetcher servicesBuilder:services];
}

@end
