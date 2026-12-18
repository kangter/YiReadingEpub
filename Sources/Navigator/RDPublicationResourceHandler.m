//
//  RDPublicationResourceHandler.m
//  ReadiumOC
//

#import "RDPublicationResourceHandler.h"
#import "RDHREF.h"

NSString *const RDPublicationURLScheme = @"readium";
static NSString *const RDPublicationURLHost = @"publication";

@implementation RDPublicationResourceHandler {
    NSHashTable<id<WKURLSchemeTask>> *_activeTasks;
    dispatch_queue_t _queue;
}

- (instancetype)initWithPublication:(RDPublication *)publication {
    if ((self = [super init])) {
        _publication = publication;
        _activeTasks = [NSHashTable weakObjectsHashTable];
        _queue = dispatch_queue_create("org.readium.oc.resource-handler", DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}

+ (NSURL *)URLForHREF:(NSString *)href {
    NSString *path = [RDHREF pathOfHREF:href];
    NSString *fragment = [RDHREF fragmentOfHREF:href];
    NSString *string = [NSString stringWithFormat:@"%@://%@/%@", RDPublicationURLScheme, RDPublicationURLHost, [RDHREF percentEncodedPath:path]];
    if (fragment.length > 0) {
        NSString *encodedFragment = [fragment stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLFragmentAllowedCharacterSet] ?: fragment;
        string = [string stringByAppendingFormat:@"#%@", encodedFragment];
    }
    return [NSURL URLWithString:string];
}

+ (NSString *)HREFForURL:(NSURL *)url {
    if (![url.scheme isEqualToString:RDPublicationURLScheme]) {
        return nil;
    }
    NSString *path = url.path ?: @"";
    if ([path hasPrefix:@"/"]) {
        path = [path substringFromIndex:1];
    }
    NSString *fragment = url.fragment.stringByRemovingPercentEncoding ?: url.fragment;
    return fragment.length > 0 ? [NSString stringWithFormat:@"%@#%@", path, fragment] : path;
}

#pragma mark - WKURLSchemeHandler

- (void)webView:(WKWebView *)webView startURLSchemeTask:(id<WKURLSchemeTask>)task {
    @synchronized(_activeTasks) {
        [_activeTasks addObject:task];
    }
    NSURL *url = task.request.URL;
    NSString *rangeHeader = [task.request valueForHTTPHeaderField:@"Range"];
    NSString *href = [RDHREF pathOfHREF:[RDPublicationResourceHandler HREFForURL:url] ?: @""];

    __weak typeof(self) weakSelf = self;
    dispatch_async(_queue, ^{
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        RDLink *link = [self_.publication linkWithHREF:href];
        RDResource *resource = link ? [self_.publication resourceForLink:link] : [self_.publication resourceForHREF:href];
        NSString *type = link.type ?: resource.link.type ?: [RDMediaType mediaTypeForPath:href].string ?: @"application/octet-stream";

        NSError *error = nil;
        NSData *data = nil;
        NSInteger statusCode = 200;
        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        long long totalLength = -1;
        NSRange requestedRange = NSMakeRange(NSNotFound, 0);
        if (rangeHeader.length > 0 && [self_ parseRange:rangeHeader resource:resource range:&requestedRange totalLength:&totalLength]) {
            data = [resource readRange:requestedRange error:&error];
            statusCode = 206;
            headers[@"Content-Range"] = [NSString stringWithFormat:@"bytes %lu-%lu/%lld", (unsigned long)requestedRange.location,
                                                                   (unsigned long)(requestedRange.location + data.length - 1), totalLength];
        } else {
            data = [resource readWithError:&error];
        }
        [resource close];

        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self_ isTaskActive:task]) {
                return;
            }
            if (!data) {
                NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:404 HTTPVersion:@"HTTP/1.1" headerFields:@{ @"Content-Type" : @"text/plain" }];
                [task didReceiveResponse:response];
                [task didReceiveData:[(error.localizedDescription ?: @"Not found") dataUsingEncoding:NSUTF8StringEncoding]];
                [task didFinish];
            } else {
                RDMediaType *mediaType = [RDMediaType mediaTypeWithString:type];
                NSString *contentType = mediaType.stringWithoutParameters ?: type;
                if (mediaType.isHTML || mediaType.isText || mediaType.isXML || [mediaType matches:RDMediaType.CSS] || [mediaType matches:RDMediaType.JavaScript]) {
                    contentType = [contentType stringByAppendingFormat:@"; charset=%@", mediaType.charset ?: @"utf-8"];
                }
                headers[@"Content-Type"] = contentType;
                headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)data.length];
                headers[@"Accept-Ranges"] = @"bytes";
                headers[@"Access-Control-Allow-Origin"] = @"*";
                headers[@"Cache-Control"] = @"no-cache";
                NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:statusCode HTTPVersion:@"HTTP/1.1" headerFields:headers];
                [task didReceiveResponse:response];
                [task didReceiveData:data];
                [task didFinish];
            }
            [self_ removeTask:task];
        });
    });
}

- (void)webView:(WKWebView *)webView stopURLSchemeTask:(id<WKURLSchemeTask>)task {
    [self removeTask:task];
}

- (BOOL)isTaskActive:(id<WKURLSchemeTask>)task {
    @synchronized(_activeTasks) {
        return [_activeTasks containsObject:task];
    }
}

- (void)removeTask:(id<WKURLSchemeTask>)task {
    @synchronized(_activeTasks) {
        [_activeTasks removeObject:task];
    }
}

/// Parses a `bytes=start-end` header.
- (BOOL)parseRange:(NSString *)header resource:(RDResource *)resource range:(NSRange *)range totalLength:(long long *)totalLength {
    if (![header hasPrefix:@"bytes="]) {
        return NO;
    }
    long long length = [resource lengthWithError:nil];
    if (length <= 0) {
        return NO;
    }
    NSString *spec = [[header substringFromIndex:6] componentsSeparatedByString:@","].firstObject;
    NSArray<NSString *> *parts = [spec componentsSeparatedByString:@"-"];
    if (parts.count != 2) {
        return NO;
    }
    long long start, end;
    if (parts[0].length == 0) {
        // Suffix range: last N bytes.
        long long suffix = parts[1].longLongValue;
        start = MAX(0, length - suffix);
        end = length - 1;
    } else {
        start = parts[0].longLongValue;
        end = parts[1].length > 0 ? MIN(parts[1].longLongValue, length - 1) : length - 1;
    }
    if (start < 0 || start > end || start >= length) {
        return NO;
    }
    *range = NSMakeRange((NSUInteger)start, (NSUInteger)(end - start + 1));
    *totalLength = length;
    return YES;
}

@end
