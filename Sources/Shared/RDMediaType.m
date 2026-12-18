//
//  RDMediaType.m
//  ReadiumOC
//

#import "RDMediaType.h"

@interface RDMediaType ()
@property (nonatomic, readwrite, copy) NSString *string;
@property (nonatomic, readwrite, copy) NSString *type;
@property (nonatomic, readwrite, copy) NSString *subtype;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *parameters;
@property (nonatomic, readwrite, copy, nullable) NSString *name;
@property (nonatomic, readwrite, copy, nullable) NSString *fileExtension;
@end

/// Table of known formats: media type string, name, file extensions (first is the default).
static NSArray<NSArray *> *RDKnownFormats(void) {
    static NSArray *formats;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formats = @[
            @[ @"application/epub+zip", @"EPUB", @[ @"epub" ] ],
            @[ @"application/pdf", @"PDF", @[ @"pdf" ] ],
            @[ @"application/vnd.comicbook+zip", @"Comic Book Archive", @[ @"cbz" ] ],
            @[ @"application/x-cbz", @"Comic Book Archive", @[] ],
            @[ @"application/x-cbr", @"Comic Book Archive (RAR)", @[ @"cbr" ] ],
            @[ @"application/webpub+zip", @"Readium Web Publication", @[ @"webpub" ] ],
            @[ @"application/webpub+json", @"Readium Web Publication Manifest", @[] ],
            @[ @"application/audiobook+zip", @"Readium Audiobook", @[ @"audiobook" ] ],
            @[ @"application/audiobook+json", @"Readium Audiobook Manifest", @[] ],
            @[ @"application/divina+zip", @"Digital Visual Narratives", @[ @"divina" ] ],
            @[ @"application/divina+json", @"Digital Visual Narratives Manifest", @[] ],
            @[ @"application/x.readium.zab+zip", @"Zipped Audio Book", @[ @"zab" ] ],
            // Standalone HTML article: sniffed from the content, `.html` resources stay `text/html`.
            @[ @"application/x.readium.html-article", @"HTML Article", @[] ],
            @[ @"application/vnd.openxmlformats-officedocument.wordprocessingml.document", @"Word Document", @[ @"docx" ] ],
            @[ @"application/msword", @"Word 97-2003 Document", @[ @"doc" ] ],
            @[ @"application/zip", @"ZIP", @[ @"zip" ] ],
            @[ @"application/json", @"JSON", @[ @"json" ] ],
            @[ @"application/xml", @"XML", @[ @"xml" ] ],
            @[ @"text/xml", @"XML", @[] ],
            @[ @"application/oebps-package+xml", @"OPF", @[ @"opf" ] ],
            @[ @"application/x-dtbncx+xml", @"NCX", @[ @"ncx" ] ],
            @[ @"application/smil+xml", @"SMIL", @[ @"smil" ] ],
            @[ @"application/atom+xml;profile=opds-catalog", @"OPDS 1", @[] ],
            @[ @"application/opds+json", @"OPDS 2", @[] ],
            @[ @"text/html", @"HTML", @[ @"html", @"htm" ] ],
            @[ @"application/xhtml+xml", @"XHTML", @[ @"xhtml", @"xht" ] ],
            @[ @"text/css", @"CSS", @[ @"css" ] ],
            @[ @"text/javascript", @"JavaScript", @[ @"js", @"mjs" ] ],
            @[ @"application/javascript", @"JavaScript", @[] ],
            @[ @"text/plain", @"Text", @[ @"txt", @"text" ] ],
            @[ @"image/jpeg", @"JPEG", @[ @"jpg", @"jpeg", @"jpe", @"jif", @"jfif", @"jfi" ] ],
            @[ @"image/png", @"PNG", @[ @"png" ] ],
            @[ @"image/gif", @"GIF", @[ @"gif" ] ],
            @[ @"image/webp", @"WebP", @[ @"webp" ] ],
            @[ @"image/avif", @"AVIF", @[ @"avif" ] ],
            @[ @"image/bmp", @"BMP", @[ @"bmp", @"dib" ] ],
            @[ @"image/tiff", @"TIFF", @[ @"tiff", @"tif" ] ],
            @[ @"image/svg+xml", @"SVG", @[ @"svg" ] ],
            @[ @"audio/mpeg", @"MP3", @[ @"mp3" ] ],
            @[ @"audio/aac", @"AAC", @[ @"aac" ] ],
            @[ @"audio/mp4", @"MPEG-4 Audio", @[ @"m4a" ] ],
            @[ @"audio/flac", @"FLAC", @[ @"flac" ] ],
            @[ @"audio/ogg", @"OGG", @[ @"oga", @"ogg" ] ],
            @[ @"audio/wav", @"WAV", @[ @"wav" ] ],
            @[ @"audio/aiff", @"AIFF", @[ @"aiff", @"aif" ] ],
            @[ @"video/mp4", @"MPEG-4", @[ @"mp4", @"m4v" ] ],
            @[ @"video/webm", @"WebM", @[ @"webm" ] ],
            @[ @"font/otf", @"OpenType Font", @[ @"otf" ] ],
            @[ @"font/ttf", @"TrueType Font", @[ @"ttf" ] ],
            @[ @"font/woff", @"WOFF", @[ @"woff" ] ],
            @[ @"font/woff2", @"WOFF2", @[ @"woff2" ] ],
            @[ @"application/vnd.ms-opentype", @"OpenType Font", @[] ],
            @[ @"application/octet-stream", @"Binary", @[] ],
        ];
    });
    return formats;
}

@implementation RDMediaType

+ (instancetype)mediaTypeWithString:(NSString *)string {
    if (string.length == 0) {
        return nil;
    }
    NSArray<NSString *> *components = [string componentsSeparatedByString:@";"];
    NSString *typeString = [components.firstObject stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
    NSArray<NSString *> *types = [typeString componentsSeparatedByString:@"/"];
    if (types.count != 2 || types[0].length == 0 || types[1].length == 0) {
        return nil;
    }

    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < components.count; i++) {
        NSString *component = [components[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSRange eq = [component rangeOfString:@"="];
        if (eq.location == NSNotFound) {
            continue;
        }
        NSString *key = [[component substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
        NSString *value = [[component substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        value = [value stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]];
        if ([key isEqualToString:@"charset"]) {
            value = value.uppercaseString;
        }
        if (key.length > 0) {
            params[key] = value;
        }
    }

    RDMediaType *mediaType = [[self alloc] init];
    mediaType.type = types[0];
    mediaType.subtype = types[1];
    mediaType.parameters = params;

    NSMutableString *full = [NSMutableString stringWithFormat:@"%@/%@", types[0], types[1]];
    for (NSString *key in [params.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [full appendFormat:@";%@=%@", key, params[key]];
    }
    mediaType.string = full;

    for (NSArray *format in RDKnownFormats()) {
        RDMediaType *known = [self rd_rawMediaTypeWithString:format[0]];
        if ([known.type isEqualToString:mediaType.type] && [known.subtype isEqualToString:mediaType.subtype]) {
            mediaType.name = format[1];
            mediaType.fileExtension = [format[2] firstObject];
            break;
        }
    }
    return mediaType;
}

/// Parses a type without looking up the known formats table (avoids recursion).
+ (RDMediaType *)rd_rawMediaTypeWithString:(NSString *)string {
    NSString *base = [[string componentsSeparatedByString:@";"].firstObject lowercaseString];
    NSArray *types = [base componentsSeparatedByString:@"/"];
    RDMediaType *mediaType = [[self alloc] init];
    mediaType.type = types.firstObject;
    mediaType.subtype = types.lastObject;
    mediaType.parameters = @{};
    mediaType.string = string;
    return mediaType;
}

+ (instancetype)mediaTypeForFileExtension:(NSString *)fileExtension {
    NSString *ext = fileExtension.lowercaseString;
    if (ext.length == 0) {
        return nil;
    }
    for (NSArray *format in RDKnownFormats()) {
        if ([format[2] containsObject:ext]) {
            return [self mediaTypeWithString:format[0]];
        }
    }
    return nil;
}

+ (instancetype)mediaTypeForPath:(NSString *)path {
    if (path.length == 0) {
        return nil;
    }
    NSString *clean = path;
    NSRange r = [clean rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"#?"]];
    if (r.location != NSNotFound) {
        clean = [clean substringToIndex:r.location];
    }
    return [self mediaTypeForFileExtension:clean.pathExtension];
}

#define RD_MEDIA_TYPE(NAME, STRING) \
    +(RDMediaType *)NAME { \
        static RDMediaType *value; \
        static dispatch_once_t onceToken; \
        dispatch_once(&onceToken, ^{ value = [RDMediaType mediaTypeWithString:STRING]; }); \
        return value; \
    }

RD_MEDIA_TYPE(AAC, @"audio/aac")
RD_MEDIA_TYPE(AIFF, @"audio/aiff")
RD_MEDIA_TYPE(AVIF, @"image/avif")
RD_MEDIA_TYPE(binary, @"application/octet-stream")
RD_MEDIA_TYPE(BMP, @"image/bmp")
RD_MEDIA_TYPE(CBZ, @"application/vnd.comicbook+zip")
RD_MEDIA_TYPE(CSS, @"text/css")
RD_MEDIA_TYPE(divina, @"application/divina+zip")
RD_MEDIA_TYPE(divinaManifest, @"application/divina+json")
RD_MEDIA_TYPE(DOC, @"application/msword")
RD_MEDIA_TYPE(DOCX, @"application/vnd.openxmlformats-officedocument.wordprocessingml.document")
RD_MEDIA_TYPE(EPUB, @"application/epub+zip")
RD_MEDIA_TYPE(FLAC, @"audio/flac")
RD_MEDIA_TYPE(GIF, @"image/gif")
RD_MEDIA_TYPE(HTML, @"text/html")
RD_MEDIA_TYPE(HTMLArticle, @"application/x.readium.html-article")
RD_MEDIA_TYPE(JavaScript, @"text/javascript")
RD_MEDIA_TYPE(JPEG, @"image/jpeg")
RD_MEDIA_TYPE(JSON, @"application/json")
RD_MEDIA_TYPE(MP3, @"audio/mpeg")
RD_MEDIA_TYPE(MP4, @"video/mp4")
RD_MEDIA_TYPE(NCX, @"application/x-dtbncx+xml")
RD_MEDIA_TYPE(OGG, @"audio/ogg")
RD_MEDIA_TYPE(OPF, @"application/oebps-package+xml")
RD_MEDIA_TYPE(OPDS1, @"application/atom+xml;profile=opds-catalog")
RD_MEDIA_TYPE(OPDS2, @"application/opds+json")
RD_MEDIA_TYPE(OTF, @"font/otf")
RD_MEDIA_TYPE(PDF, @"application/pdf")
RD_MEDIA_TYPE(PNG, @"image/png")
RD_MEDIA_TYPE(readiumAudiobook, @"application/audiobook+zip")
RD_MEDIA_TYPE(readiumAudiobookManifest, @"application/audiobook+json")
RD_MEDIA_TYPE(readiumWebPub, @"application/webpub+zip")
RD_MEDIA_TYPE(readiumWebPubManifest, @"application/webpub+json")
RD_MEDIA_TYPE(SMIL, @"application/smil+xml")
RD_MEDIA_TYPE(SVG, @"image/svg+xml")
RD_MEDIA_TYPE(text, @"text/plain")
RD_MEDIA_TYPE(TIFF, @"image/tiff")
RD_MEDIA_TYPE(TTF, @"font/ttf")
RD_MEDIA_TYPE(WAV, @"audio/wav")
RD_MEDIA_TYPE(WebM, @"video/webm")
RD_MEDIA_TYPE(WebP, @"image/webp")
RD_MEDIA_TYPE(WOFF, @"font/woff")
RD_MEDIA_TYPE(WOFF2, @"font/woff2")
RD_MEDIA_TYPE(XHTML, @"application/xhtml+xml")
RD_MEDIA_TYPE(XML, @"application/xml")
RD_MEDIA_TYPE(ZAB, @"application/x.readium.zab+zip")
RD_MEDIA_TYPE(ZIP, @"application/zip")

#pragma mark - Accessors

- (NSString *)stringWithoutParameters {
    return [NSString stringWithFormat:@"%@/%@", self.type, self.subtype];
}

- (NSString *)charset {
    return self.parameters[@"charset"];
}

#pragma mark - Matching

- (BOOL)matches:(RDMediaType *)other {
    if (!other) {
        return NO;
    }
    BOOL typeMatches = [self.type isEqualToString:@"*"] || [other.type isEqualToString:@"*"] || [self.type isEqualToString:other.type];
    BOOL subtypeMatches = [self.subtype isEqualToString:@"*"] || [other.subtype isEqualToString:@"*"] || [self.subtype isEqualToString:other.subtype];
    if (!typeMatches || !subtypeMatches) {
        return NO;
    }
    // The parameters of one must be a subset of the other.
    NSDictionary *small = self.parameters.count <= other.parameters.count ? self.parameters : other.parameters;
    NSDictionary *big = small == self.parameters ? other.parameters : self.parameters;
    for (NSString *key in small) {
        if (![big[key] isEqualToString:small[key]]) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)matchesString:(NSString *)other {
    return [self matches:[RDMediaType mediaTypeWithString:other]];
}

- (BOOL)matchesAny:(NSArray<RDMediaType *> *)others {
    for (RDMediaType *other in others) {
        if ([self matches:other]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)isZIP {
    return [self matchesAny:@[ RDMediaType.ZIP, RDMediaType.EPUB, RDMediaType.CBZ, RDMediaType.readiumWebPub,
                               RDMediaType.readiumAudiobook, RDMediaType.divina, RDMediaType.ZAB ]] ||
        [self.subtype hasSuffix:@"+zip"];
}

- (BOOL)isJSON {
    return [self matches:RDMediaType.JSON] || [self.subtype hasSuffix:@"+json"];
}

- (BOOL)isXML {
    return [self.subtype isEqualToString:@"xml"] || [self.subtype hasSuffix:@"+xml"];
}

- (BOOL)isHTML {
    return [self matchesAny:@[ RDMediaType.HTML, RDMediaType.XHTML ]];
}

- (BOOL)isBitmap {
    return [self matchesAny:@[ RDMediaType.BMP, RDMediaType.GIF, RDMediaType.JPEG, RDMediaType.PNG,
                               RDMediaType.TIFF, RDMediaType.WebP, RDMediaType.AVIF ]];
}

- (BOOL)isAudio {
    return [self.type isEqualToString:@"audio"];
}

- (BOOL)isVideo {
    return [self.type isEqualToString:@"video"];
}

- (BOOL)isText {
    return [self.type isEqualToString:@"text"] || self.isXML || self.isJSON || self.isHTML;
}

- (BOOL)isRWPM {
    return [self matchesAny:@[ RDMediaType.readiumWebPubManifest, RDMediaType.readiumAudiobookManifest, RDMediaType.divinaManifest ]];
}

- (BOOL)isPublication {
    return [self matchesAny:@[ RDMediaType.EPUB, RDMediaType.PDF, RDMediaType.CBZ, RDMediaType.readiumWebPub,
                               RDMediaType.readiumWebPubManifest, RDMediaType.readiumAudiobook,
                               RDMediaType.readiumAudiobookManifest, RDMediaType.divina, RDMediaType.divinaManifest,
                               RDMediaType.ZAB, RDMediaType.HTMLArticle, RDMediaType.DOCX, RDMediaType.text ]];
}

#pragma mark - NSObject

- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:[RDMediaType class]]) {
        return NO;
    }
    return [self.string isEqualToString:((RDMediaType *)object).string];
}

- (NSUInteger)hash {
    return self.string.hash;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (NSString *)description {
    return self.string;
}

@end
