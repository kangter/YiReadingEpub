//
//  RDXMLDocument.m
//  ReadiumOC
//

#import "RDXMLDocument.h"
#import "RDError.h"
#import "RDResource.h"
#import "RDPublicationServices.h"

NSString *const RDXMLNamespaceOPF = @"http://www.idpf.org/2007/opf";
NSString *const RDXMLNamespaceDC = @"http://purl.org/dc/elements/1.1/";
NSString *const RDXMLNamespaceXHTML = @"http://www.w3.org/1999/xhtml";
NSString *const RDXMLNamespaceOPS = @"http://www.idpf.org/2007/ops";
NSString *const RDXMLNamespaceNCX = @"http://www.daisy.org/z3986/2005/ncx/";
NSString *const RDXMLNamespaceContainer = @"urn:oasis:names:tc:opendocument:xmlns:container";
NSString *const RDXMLNamespaceEncryption = @"http://www.w3.org/2001/04/xmlenc#";
NSString *const RDXMLNamespaceSignature = @"http://www.w3.org/2000/09/xmldsig#";

@interface RDXMLElement ()
@property (nonatomic, readwrite, weak) RDXMLElement *parent;
/// Ordered child nodes: `NSString` (text) or `RDXMLElement`.
@property (nonatomic, strong) NSMutableArray *nodes;
@end

@implementation RDXMLElement

- (instancetype)initWithName:(NSString *)name namespaceURI:(NSString *)namespaceURI attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if ((self = [super init])) {
        _name = [name copy];
        _namespaceURI = namespaceURI.length > 0 ? [namespaceURI copy] : nil;
        _attributes = [attributes copy] ?: @{};
        _nodes = [NSMutableArray array];
    }
    return self;
}

- (NSArray<RDXMLElement *> *)children {
    NSMutableArray *children = [NSMutableArray array];
    for (id node in _nodes) {
        if ([node isKindOfClass:RDXMLElement.class]) {
            [children addObject:node];
        }
    }
    return children;
}

- (void)appendTextTo:(NSMutableString *)buffer {
    for (id node in _nodes) {
        if ([node isKindOfClass:NSString.class]) {
            [buffer appendString:node];
        } else {
            [(RDXMLElement *)node appendTextTo:buffer];
        }
    }
}

- (NSString *)textContent {
    NSMutableString *buffer = [NSMutableString string];
    [self appendTextTo:buffer];
    return buffer;
}

- (NSString *)trimmedText {
    return [RDHTMLTextExtractor collapseWhitespaces:self.textContent];
}

- (NSString *)attributeForQualifiedName:(NSString *)qname {
    return _attributes[qname];
}

- (NSString *)attributeForName:(NSString *)name {
    NSString *value = _attributes[name];
    if (value) {
        return value;
    }
    NSString *suffix = [@":" stringByAppendingString:name];
    for (NSString *key in _attributes) {
        if ([key hasSuffix:suffix]) {
            return _attributes[key];
        }
    }
    return nil;
}

- (RDXMLElement *)firstChildNamed:(NSString *)name {
    return [self firstChildNamed:name namespaceURI:nil];
}

- (RDXMLElement *)firstChildNamed:(NSString *)name namespaceURI:(NSString *)namespaceURI {
    for (id node in _nodes) {
        if ([node isKindOfClass:RDXMLElement.class]) {
            RDXMLElement *element = node;
            if ([element.name isEqualToString:name] && (!namespaceURI || [element.namespaceURI isEqualToString:namespaceURI])) {
                return element;
            }
        }
    }
    return nil;
}

- (NSArray<RDXMLElement *> *)childrenNamed:(NSString *)name {
    return [self childrenNamed:name namespaceURI:nil];
}

- (NSArray<RDXMLElement *> *)childrenNamed:(NSString *)name namespaceURI:(NSString *)namespaceURI {
    NSMutableArray *result = [NSMutableArray array];
    for (RDXMLElement *element in self.children) {
        if ([element.name isEqualToString:name] && (!namespaceURI || [element.namespaceURI isEqualToString:namespaceURI])) {
            [result addObject:element];
        }
    }
    return result;
}

- (void)collectDescendantsNamed:(NSString *)name into:(NSMutableArray *)result firstOnly:(BOOL)firstOnly {
    for (RDXMLElement *child in self.children) {
        if (firstOnly && result.count > 0) {
            return;
        }
        if ([child.name isEqualToString:name]) {
            [result addObject:child];
        }
        [child collectDescendantsNamed:name into:result firstOnly:firstOnly];
    }
}

- (NSArray<RDXMLElement *> *)descendantsNamed:(NSString *)name {
    NSMutableArray *result = [NSMutableArray array];
    [self collectDescendantsNamed:name into:result firstOnly:NO];
    return result;
}

- (RDXMLElement *)firstDescendantNamed:(NSString *)name {
    NSMutableArray *result = [NSMutableArray array];
    [self collectDescendantsNamed:name into:result firstOnly:YES];
    return result.firstObject;
}

- (NSString *)language {
    for (RDXMLElement *element = self; element; element = element.parent) {
        NSString *lang = element.attributes[@"xml:lang"] ?: element.attributes[@"lang"];
        if (lang.length > 0) {
            return lang;
        }
    }
    return nil;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %@>", _name, _attributes];
}

@end

#pragma mark - Parser

@interface RDXMLDocument () <NSXMLParserDelegate>
@property (nonatomic, readwrite, strong) RDXMLElement *root;
@end

@implementation RDXMLDocument {
    NSMutableArray<RDXMLElement *> *_stack;
    NSMutableDictionary<NSString *, NSString *> *_pendingNamespaces;
}

/// NSXMLParser fails on HTML named entities (e.g. `&nbsp;`) which are common in XHTML documents
/// without DTD. They are replaced by numeric character references beforehand.
+ (NSData *)sanitizedData:(NSData *)data {
    NSString *string = [RDResource stringFromData:data charset:nil];
    if (!string || [string rangeOfString:@"&"].location == NSNotFound) {
        return data;
    }
    static NSRegularExpression *regex;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"&([A-Za-z][A-Za-z0-9]*);" options:0 error:nil];
    });
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:string options:0 range:NSMakeRange(0, string.length)];
    BOOL modified = NO;
    NSMutableString *result = [string mutableCopy];
    for (NSTextCheckingResult *match in matches.reverseObjectEnumerator) {
        NSString *name = [string substringWithRange:[match rangeAtIndex:1]];
        if ([@[ @"amp", @"lt", @"gt", @"quot", @"apos" ] containsObject:name]) {
            continue;
        }
        NSString *entity = [string substringWithRange:match.range];
        NSString *decoded = [RDHTMLTextExtractor decodeHTMLEntities:entity];
        NSString *replacement;
        if (![decoded isEqualToString:entity] && decoded.length > 0) {
            UTF32Char c = 0;
            [decoded getBytes:&c maxLength:4 usedLength:NULL encoding:NSUTF32LittleEndianStringEncoding options:0 range:NSMakeRange(0, decoded.length) remainingRange:NULL];
            replacement = [NSString stringWithFormat:@"&#%u;", (unsigned int)c];
        } else {
            replacement = [NSString stringWithFormat:@"&amp;%@;", name];
        }
        [result replaceCharactersInRange:match.range withString:replacement];
        modified = YES;
    }
    if (!modified) {
        return data;
    }
    // The XML declaration may declare another encoding; we now provide UTF-8.
    NSRegularExpression *encodingRegex = [NSRegularExpression regularExpressionWithPattern:@"(<\\?xml[^>]*encoding\\s*=\\s*[\"'])[^\"']*([\"'])" options:NSRegularExpressionCaseInsensitive error:nil];
    [encodingRegex replaceMatchesInString:result options:0 range:NSMakeRange(0, MIN(result.length, (NSUInteger)200)) withTemplate:@"$1UTF-8$2"];
    return [result dataUsingEncoding:NSUTF8StringEncoding];
}

+ (instancetype)documentWithData:(NSData *)data error:(NSError **)error {
    if (data.length == 0) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Empty XML document"));
        return nil;
    }
    RDXMLDocument *document = [[RDXMLDocument alloc] init];
    if (![document parseData:[self sanitizedData:data] error:error]) {
        return nil;
    }
    return document;
}

+ (instancetype)documentWithString:(NSString *)string error:(NSError **)error {
    return [self documentWithData:[string dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data] error:error];
}

- (BOOL)parseData:(NSData *)data error:(NSError **)error {
    _stack = [NSMutableArray array];
    _pendingNamespaces = [NSMutableDictionary dictionary];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = self;
    parser.shouldProcessNamespaces = YES;
    parser.shouldReportNamespacePrefixes = NO;
    parser.shouldResolveExternalEntities = NO;
    BOOL success = [parser parse];
    if (!_root) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, @"Invalid XML document", parser.parserError));
        return NO;
    }
    if (!success && parser.parserError) {
        // Keep the partially parsed tree: many publications contain slightly malformed XML.
        NSLog(@"[ReadiumOC] XML parsing warning: %@", parser.parserError.localizedDescription);
    }
    return YES;
}

- (void)parser:(NSXMLParser *)parser
    didStartElement:(NSString *)elementName
       namespaceURI:(NSString *)namespaceURI
      qualifiedName:(NSString *)qName
         attributes:(NSDictionary<NSString *, NSString *> *)attributeDict {
    RDXMLElement *element = [[RDXMLElement alloc] initWithName:elementName namespaceURI:namespaceURI attributes:attributeDict];
    RDXMLElement *parent = _stack.lastObject;
    if (parent) {
        element.parent = parent;
        [parent.nodes addObject:element];
    } else if (!_root) {
        _root = element;
    }
    [_stack addObject:element];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    if (_stack.count > 0) {
        [_stack removeLastObject];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    RDXMLElement *current = _stack.lastObject;
    if (!current) {
        return;
    }
    id last = current.nodes.lastObject;
    if ([last isKindOfClass:NSMutableString.class]) {
        [(NSMutableString *)last appendString:string];
    } else {
        [current.nodes addObject:[string mutableCopy]];
    }
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock {
    NSString *string = [[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding];
    if (string) {
        [self parser:parser foundCharacters:string];
    }
}

@end
