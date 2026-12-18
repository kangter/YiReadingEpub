//
//  RDMediaType.h
//  ReadiumOC
//
//  Represents a document format, identified by a unique RFC 6838 media type.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDMediaType : NSObject <NSCopying>

/// Full media type string, including parameters (e.g. `text/html;charset=utf-8`).
@property (nonatomic, readonly, copy) NSString *string;
/// Top-level type, e.g. `application`.
@property (nonatomic, readonly, copy) NSString *type;
/// Subtype, e.g. `epub+zip`.
@property (nonatomic, readonly, copy) NSString *subtype;
/// Parameters (keys are lowercased).
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *parameters;
/// Media type without the parameters.
@property (nonatomic, readonly, copy) NSString *stringWithoutParameters;
/// Human-readable name of the format, if known.
@property (nonatomic, readonly, copy, nullable) NSString *name;
/// Default file extension of the format, if known.
@property (nonatomic, readonly, copy, nullable) NSString *fileExtension;
/// Value of the `charset` parameter.
@property (nonatomic, readonly, nullable) NSString *charset;

+ (nullable instancetype)mediaTypeWithString:(nullable NSString *)string;
+ (nullable instancetype)mediaTypeForFileExtension:(nullable NSString *)fileExtension;
/// Guesses the media type from a file path or HREF extension.
+ (nullable instancetype)mediaTypeForPath:(nullable NSString *)path;

/// Returns whether this media type is structurally equal to `other` (ignoring parameter order),
/// or if `other` contains wildcards (`*`) or a subset of parameters.
- (BOOL)matches:(nullable RDMediaType *)other;
- (BOOL)matchesString:(nullable NSString *)other;
- (BOOL)matchesAny:(NSArray<RDMediaType *> *)others;

@property (nonatomic, readonly) BOOL isZIP;
@property (nonatomic, readonly) BOOL isJSON;
@property (nonatomic, readonly) BOOL isXML;
@property (nonatomic, readonly) BOOL isHTML;
@property (nonatomic, readonly) BOOL isBitmap;
@property (nonatomic, readonly) BOOL isAudio;
@property (nonatomic, readonly) BOOL isVideo;
@property (nonatomic, readonly) BOOL isText;
/// Whether this is a Readium Web Publication Manifest (or a profile of it).
@property (nonatomic, readonly) BOOL isRWPM;
/// Whether this is a supported publication format.
@property (nonatomic, readonly) BOOL isPublication;

#pragma mark - Known media types

@property (class, nonatomic, readonly) RDMediaType *AAC;
@property (class, nonatomic, readonly) RDMediaType *AIFF;
@property (class, nonatomic, readonly) RDMediaType *AVIF;
@property (class, nonatomic, readonly) RDMediaType *binary;
@property (class, nonatomic, readonly) RDMediaType *BMP;
@property (class, nonatomic, readonly) RDMediaType *CBZ;
@property (class, nonatomic, readonly) RDMediaType *CSS;
@property (class, nonatomic, readonly) RDMediaType *divina;
@property (class, nonatomic, readonly) RDMediaType *divinaManifest;
/// Word 97-2003 binary document (`.doc`).
@property (class, nonatomic, readonly) RDMediaType *DOC;
/// Word Office Open XML document (`.docx`).
@property (class, nonatomic, readonly) RDMediaType *DOCX;
@property (class, nonatomic, readonly) RDMediaType *EPUB;
@property (class, nonatomic, readonly) RDMediaType *FLAC;
@property (class, nonatomic, readonly) RDMediaType *GIF;
@property (class, nonatomic, readonly) RDMediaType *HTML;
/// A standalone HTML document (e.g. a web article) opened as a single-resource publication.
@property (class, nonatomic, readonly) RDMediaType *HTMLArticle;
@property (class, nonatomic, readonly) RDMediaType *JavaScript;
@property (class, nonatomic, readonly) RDMediaType *JPEG;
@property (class, nonatomic, readonly) RDMediaType *JSON;
@property (class, nonatomic, readonly) RDMediaType *MP3;
@property (class, nonatomic, readonly) RDMediaType *MP4;
@property (class, nonatomic, readonly) RDMediaType *NCX;
@property (class, nonatomic, readonly) RDMediaType *OGG;
@property (class, nonatomic, readonly) RDMediaType *OPF;
@property (class, nonatomic, readonly) RDMediaType *OPDS1;
@property (class, nonatomic, readonly) RDMediaType *OPDS2;
@property (class, nonatomic, readonly) RDMediaType *OTF;
@property (class, nonatomic, readonly) RDMediaType *PDF;
@property (class, nonatomic, readonly) RDMediaType *PNG;
@property (class, nonatomic, readonly) RDMediaType *readiumAudiobook;
@property (class, nonatomic, readonly) RDMediaType *readiumAudiobookManifest;
@property (class, nonatomic, readonly) RDMediaType *readiumWebPub;
@property (class, nonatomic, readonly) RDMediaType *readiumWebPubManifest;
@property (class, nonatomic, readonly) RDMediaType *SMIL;
@property (class, nonatomic, readonly) RDMediaType *SVG;
@property (class, nonatomic, readonly) RDMediaType *text;
@property (class, nonatomic, readonly) RDMediaType *TIFF;
@property (class, nonatomic, readonly) RDMediaType *TTF;
@property (class, nonatomic, readonly) RDMediaType *WAV;
@property (class, nonatomic, readonly) RDMediaType *WebM;
@property (class, nonatomic, readonly) RDMediaType *WebP;
@property (class, nonatomic, readonly) RDMediaType *WOFF;
@property (class, nonatomic, readonly) RDMediaType *WOFF2;
@property (class, nonatomic, readonly) RDMediaType *XHTML;
@property (class, nonatomic, readonly) RDMediaType *XML;
@property (class, nonatomic, readonly) RDMediaType *ZAB;
@property (class, nonatomic, readonly) RDMediaType *ZIP;

@end

NS_ASSUME_NONNULL_END
