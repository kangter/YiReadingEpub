//
//  RDResource.m
//  ReadiumOC
//

#import "RDResource.h"
#import "RDError.h"

static NSRange RDClampRange(NSRange range, unsigned long long length) {
    if (range.location == NSNotFound) {
        return NSMakeRange(0, (NSUInteger)length);
    }
    if (range.location >= length) {
        return NSMakeRange((NSUInteger)length, 0);
    }
    NSUInteger maxLength = (NSUInteger)(length - range.location);
    return NSMakeRange(range.location, MIN(range.length, maxLength));
}

@implementation RDResource

- (instancetype)initWithLink:(RDLink *)link {
    if ((self = [super init])) {
        _link = link;
    }
    return self;
}

- (NSURL *)fileURL {
    return nil;
}

- (long long)lengthWithError:(NSError **)error {
    NSData *data = [self readWithError:error];
    return data ? (long long)data.length : -1;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    RDSetError(error, RDMakeError(RDErrorUnavailable, @"Abstract resource"));
    return nil;
}

- (NSData *)readWithError:(NSError **)error {
    return [self readRange:NSMakeRange(NSNotFound, 0) error:error];
}

- (NSString *)readAsStringWithError:(NSError **)error {
    NSData *data = [self readWithError:error];
    if (!data) {
        return nil;
    }
    NSString *string = [RDResource stringFromData:data charset:self.link.mediaType.charset];
    if (!string) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"Unable to decode the resource as text"));
    }
    return string;
}

- (id)readAsJSONWithError:(NSError **)error {
    NSData *data = [self readWithError:error];
    if (!data) {
        return nil;
    }
    NSError *jsonError = nil;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
    if (!json) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, @"Invalid JSON resource", jsonError));
    }
    return json;
}

- (void)close {
}

+ (NSStringEncoding)encodingForCharset:(NSString *)charset {
    if (charset.length == 0) {
        return 0;
    }
    CFStringEncoding cf = CFStringConvertIANACharSetNameToEncoding((__bridge CFStringRef)charset);
    if (cf == kCFStringEncodingInvalidId) {
        return 0;
    }
    return CFStringConvertEncodingToNSStringEncoding(cf);
}

+ (NSString *)stringFromData:(NSData *)data charset:(NSString *)charset {
    if (data.length == 0) {
        return @"";
    }
    const uint8_t *bytes = data.bytes;
    // Byte order marks.
    if (data.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(3, data.length - 3)] encoding:NSUTF8StringEncoding];
    }
    if (data.length >= 2 && ((bytes[0] == 0xFE && bytes[1] == 0xFF) || (bytes[0] == 0xFF && bytes[1] == 0xFE))) {
        return [[NSString alloc] initWithData:data encoding:NSUTF16StringEncoding];
    }

    NSStringEncoding encoding = [self encodingForCharset:charset];
    if (encoding == 0) {
        // Sniffs the encoding declared in the XML declaration or HTML meta tags.
        NSUInteger headLength = MIN(data.length, (NSUInteger)1024);
        NSString *head = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, headLength)] encoding:NSISOLatin1StringEncoding];
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"(?:encoding|charset)\\s*=\\s*[\"']?([A-Za-z0-9_\\-:.]+)"
                                                                               options:NSRegularExpressionCaseInsensitive
                                                                                 error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:head options:0 range:NSMakeRange(0, head.length)];
        if (match) {
            encoding = [self encodingForCharset:[head substringWithRange:[match rangeAtIndex:1]]];
        }
    }

    if (encoding != 0) {
        NSString *s = [[NSString alloc] initWithData:data encoding:encoding];
        if (s) {
            return s;
        }
    }
    NSString *utf8 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (utf8) {
        return utf8;
    }
    // GB18030 is common in Chinese e-books with an undeclared encoding.
    NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    NSString *gbString = [[NSString alloc] initWithData:data encoding:gb];
    if (gbString) {
        return gbString;
    }
    return [[NSString alloc] initWithData:data encoding:NSWindowsCP1252StringEncoding];
}

@end

#pragma mark - RDDataResource

@implementation RDDataResource {
    NSData *_data;
}

- (instancetype)initWithLink:(RDLink *)link data:(NSData *)data {
    if ((self = [super initWithLink:link])) {
        _data = data ?: [NSData data];
    }
    return self;
}

- (instancetype)initWithLink:(RDLink *)link string:(NSString *)string {
    return [self initWithLink:link data:[string dataUsingEncoding:NSUTF8StringEncoding]];
}

- (long long)lengthWithError:(NSError **)error {
    return (long long)_data.length;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    NSRange r = RDClampRange(range, _data.length);
    if (r.location == 0 && r.length == _data.length) {
        return _data;
    }
    return [_data subdataWithRange:r];
}

@end

#pragma mark - RDFileResource

@implementation RDFileResource {
    NSURL *_fileURL;
    NSFileHandle *_handle;
    long long _length;
}

- (instancetype)initWithLink:(RDLink *)link fileURL:(NSURL *)fileURL {
    if ((self = [super initWithLink:link])) {
        _fileURL = fileURL;
        _length = -1;
    }
    return self;
}

- (NSURL *)fileURL {
    return _fileURL;
}

- (long long)lengthWithError:(NSError **)error {
    if (_length >= 0) {
        return _length;
    }
    NSError *attrError = nil;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:_fileURL.path error:&attrError];
    if (!attrs) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorNotFound, @"File not found", attrError));
        return -1;
    }
    _length = (long long)[attrs fileSize];
    return _length;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    @synchronized(self) {
        long long length = [self lengthWithError:error];
        if (length < 0) {
            return nil;
        }
        NSRange r = RDClampRange(range, (unsigned long long)length);
        if (r.location == 0 && r.length == (NSUInteger)length) {
            NSError *readError = nil;
            NSData *data = [NSData dataWithContentsOfURL:_fileURL options:NSDataReadingMappedIfSafe error:&readError];
            if (!data) {
                RDSetError(error, RDMakeErrorWithUnderlying(RDErrorIO, @"Unable to read the file", readError));
            }
            return data;
        }
        if (!_handle) {
            NSError *openError = nil;
            _handle = [NSFileHandle fileHandleForReadingFromURL:_fileURL error:&openError];
            if (!_handle) {
                RDSetError(error, RDMakeErrorWithUnderlying(RDErrorIO, @"Unable to open the file", openError));
                return nil;
            }
        }
        @try {
            [_handle seekToFileOffset:r.location];
            return [_handle readDataOfLength:r.length];
        } @catch (NSException *exception) {
            RDSetError(error, RDMakeError(RDErrorIO, exception.reason));
            return nil;
        }
    }
}

- (void)close {
    @synchronized(self) {
        [_handle closeFile];
        _handle = nil;
    }
}

- (void)dealloc {
    [_handle closeFile];
}

@end

#pragma mark - RDFailureResource

@implementation RDFailureResource

- (instancetype)initWithLink:(RDLink *)link error:(NSError *)error {
    if ((self = [super initWithLink:link])) {
        _error = error;
    }
    return self;
}

- (long long)lengthWithError:(NSError **)error {
    RDSetError(error, self.error);
    return -1;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    RDSetError(error, self.error);
    return nil;
}

@end

#pragma mark - RDLazyResource

@implementation RDLazyResource {
    RDResource * (^_factory)(void);
    RDResource *_resource;
}

- (instancetype)initWithLink:(RDLink *)link factory:(RDResource * (^)(void))factory {
    if ((self = [super initWithLink:link])) {
        _factory = [factory copy];
    }
    return self;
}

- (RDResource *)resource {
    @synchronized(self) {
        if (!_resource) {
            _resource = _factory();
        }
        return _resource;
    }
}

- (NSURL *)fileURL {
    return self.resource.fileURL;
}

- (long long)lengthWithError:(NSError **)error {
    return [self.resource lengthWithError:error];
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    return [self.resource readRange:range error:error];
}

- (void)close {
    @synchronized(self) {
        [_resource close];
    }
}

@end

#pragma mark - RDTransformingResource

@implementation RDTransformingResource {
    NSData *_Nullable (^_transform)(NSData *, NSError **);
    NSData *_cache;
}

- (instancetype)initWithResource:(RDResource *)resource transform:(NSData *(^)(NSData *, NSError **))transform {
    return [self initWithResource:resource link:resource.link transform:transform];
}

- (instancetype)initWithResource:(RDResource *)resource link:(RDLink *)link transform:(NSData *(^)(NSData *, NSError **))transform {
    if ((self = [super initWithLink:link])) {
        _resource = resource;
        _transform = [transform copy];
    }
    return self;
}

- (NSData *)transformedDataWithError:(NSError **)error {
    @synchronized(self) {
        if (_cache) {
            return _cache;
        }
        NSData *data = [self.resource readWithError:error];
        if (!data) {
            return nil;
        }
        NSData *transformed = _transform(data, error);
        _cache = transformed;
        return transformed;
    }
}

- (long long)lengthWithError:(NSError **)error {
    NSData *data = [self transformedDataWithError:error];
    return data ? (long long)data.length : -1;
}

- (NSData *)readRange:(NSRange)range error:(NSError **)error {
    NSData *data = [self transformedDataWithError:error];
    if (!data) {
        return nil;
    }
    NSRange r = RDClampRange(range, data.length);
    if (r.location == 0 && r.length == data.length) {
        return data;
    }
    return [data subdataWithRange:r];
}

- (void)close {
    [self.resource close];
    @synchronized(self) {
        _cache = nil;
    }
}

@end
