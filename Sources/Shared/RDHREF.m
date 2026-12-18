//
//  RDHREF.m
//  ReadiumOC
//

#import "RDHREF.h"

@implementation RDHREF

+ (BOOL)isAbsoluteURL:(NSString *)href {
    NSRange colon = [href rangeOfString:@":"];
    if (colon.location == NSNotFound || colon.location == 0) {
        return NO;
    }
    NSString *scheme = [href substringToIndex:colon.location];
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+.-"] invertedSet];
    return [scheme rangeOfCharacterFromSet:invalid].location == NSNotFound;
}

+ (NSString *)normalizeHREF:(NSString *)href relativeTo:(NSString *)base {
    NSString *trimmed = [href stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([self isAbsoluteURL:trimmed]) {
        return trimmed;
    }

    // Splits the suffix (query + fragment).
    NSString *path = trimmed;
    NSString *suffix = @"";
    NSRange r = [path rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
    if (r.location != NSNotFound) {
        suffix = [path substringFromIndex:r.location];
        path = [path substringToIndex:r.location];
    }
    path = path.stringByRemovingPercentEncoding ?: path;

    NSString *joined;
    if (path.length == 0) {
        // Same-document reference.
        joined = [self pathOfHREF:base ?: @""];
    } else if ([path hasPrefix:@"/"]) {
        joined = path;
    } else {
        NSString *basePath = [self pathOfHREF:base ?: @""];
        if ([base hasPrefix:@"/"] == NO && basePath.length > 0 && ![basePath hasPrefix:@"/"]) {
            basePath = [@"/" stringByAppendingString:basePath];
        }
        NSString *dir;
        if (basePath.length == 0) {
            dir = @"/";
        } else if ([basePath hasSuffix:@"/"]) {
            dir = basePath;
        } else {
            dir = [basePath stringByDeletingLastPathComponent];
        }
        if (![dir hasSuffix:@"/"]) {
            dir = [dir stringByAppendingString:@"/"];
        }
        joined = [dir stringByAppendingString:path];
    }

    // Resolves `.` and `..` segments.
    NSMutableArray<NSString *> *segments = [NSMutableArray array];
    NSArray<NSString *> *components = [joined componentsSeparatedByString:@"/"];
    for (NSUInteger i = 0; i < components.count; i++) {
        NSString *segment = components[i];
        if (segment.length == 0 || [segment isEqualToString:@"."]) {
            continue;
        }
        if ([segment isEqualToString:@".."]) {
            if (segments.count > 0) {
                [segments removeLastObject];
            }
            continue;
        }
        [segments addObject:segment];
    }
    NSString *result = [segments componentsJoinedByString:@"/"];
    if ([path hasSuffix:@"/"] && result.length > 0) {
        result = [result stringByAppendingString:@"/"];
    }
    return [result stringByAppendingString:suffix];
}

+ (NSString *)pathOfHREF:(NSString *)href {
    NSRange r = [href rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
    if (r.location == NSNotFound) {
        return href;
    }
    return [href substringToIndex:r.location];
}

+ (NSString *)fragmentOfHREF:(NSString *)href {
    NSRange r = [href rangeOfString:@"#"];
    if (r.location == NSNotFound || r.location == href.length - 1) {
        return nil;
    }
    NSString *fragment = [href substringFromIndex:r.location + 1];
    return fragment.stringByRemovingPercentEncoding ?: fragment;
}

+ (NSString *)percentEncodedPath:(NSString *)path {
    NSMutableCharacterSet *allowed = [NSCharacterSet.URLPathAllowedCharacterSet mutableCopy];
    [allowed removeCharactersInString:@"?#;"];
    return [path stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: path;
}

+ (BOOL)HREF:(NSString *)href1 isEquivalentTo:(NSString *)href2 {
    if (!href1 || !href2) {
        return NO;
    }
    NSString *(^clean)(NSString *) = ^NSString *(NSString *href) {
        NSString *p = [self pathOfHREF:href];
        while ([p hasPrefix:@"/"]) {
            p = [p substringFromIndex:1];
        }
        return p.stringByRemovingPercentEncoding ?: p;
    };
    return [clean(href1) isEqualToString:clean(href2)];
}

@end
