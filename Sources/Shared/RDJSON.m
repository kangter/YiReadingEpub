//
//  RDJSON.m
//  ReadiumOC
//

#import "RDJSON.h"

NSString *RDJSONString(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value stringValue];
    }
    return nil;
}

NSNumber *RDJSONNumber(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (s.length == 0) {
            return nil;
        }
        NSScanner *scanner = [NSScanner scannerWithString:s];
        double d = 0;
        if ([scanner scanDouble:&d] && scanner.isAtEnd) {
            return @(d);
        }
    }
    return nil;
}

NSNumber *RDJSONPositiveNumber(id value) {
    NSNumber *n = RDJSONNumber(value);
    if (n && n.doubleValue > 0) {
        return n;
    }
    return nil;
}

NSNumber *RDJSONBool(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        return @([value boolValue]);
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = [value lowercaseString];
        if ([s isEqualToString:@"true"] || [s isEqualToString:@"yes"] || [s isEqualToString:@"1"]) {
            return @YES;
        }
        if ([s isEqualToString:@"false"] || [s isEqualToString:@"no"] || [s isEqualToString:@"0"]) {
            return @NO;
        }
    }
    return nil;
}

NSDictionary *RDJSONDictionary(id value) {
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

NSArray *RDJSONArray(id value) {
    if (!value || value == [NSNull null]) {
        return @[];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        return value;
    }
    return @[ value ];
}

NSArray<NSString *> *RDJSONStringArray(id value) {
    NSMutableArray *result = [NSMutableArray array];
    for (id item in RDJSONArray(value)) {
        NSString *s = RDJSONString(item);
        if (s) {
            [result addObject:s];
        }
    }
    return result;
}

static NSArray<NSDateFormatter *> *RDDateFormatters(void) {
    static NSArray *formatters;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray *formats = @[
            @"yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            @"yyyy-MM-dd'T'HH:mm:ssXXXXX",
            @"yyyy-MM-dd'T'HH:mm:ss.SSS",
            @"yyyy-MM-dd'T'HH:mm:ss",
            @"yyyy-MM-dd'T'HH:mmXXXXX",
            @"yyyy-MM-dd'T'HH:mm",
            @"yyyy-MM-dd",
            @"yyyy-MM",
            @"yyyy",
        ];
        NSMutableArray *list = [NSMutableArray array];
        for (NSString *format in formats) {
            NSDateFormatter *f = [[NSDateFormatter alloc] init];
            f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
            f.dateFormat = format;
            [list addObject:f];
        }
        formatters = list;
    });
    return formatters;
}

NSDate *RDJSONDate(id value) {
    NSString *s = [RDJSONString(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length == 0) {
        return nil;
    }
    @synchronized(RDDateFormatters()) {
        for (NSDateFormatter *f in RDDateFormatters()) {
            NSDate *date = [f dateFromString:s];
            if (date) {
                return date;
            }
        }
    }
    return nil;
}

NSString *RDJSONDateString(NSDate *date) {
    static NSISO8601DateFormatter *formatter;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSISO8601DateFormatter alloc] init];
    });
    @synchronized(formatter) {
        return [formatter stringFromDate:date];
    }
}

void RDJSONSet(NSMutableDictionary *dict, NSString *key, id value) {
    if (!value || value == [NSNull null]) {
        return;
    }
    if ([value isKindOfClass:[NSString class]] && [value length] == 0) {
        return;
    }
    if (([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSDictionary class]]) && [value count] == 0) {
        return;
    }
    dict[key] = value;
}

NSString *RDJSONStringify(id object, BOOL pretty) {
    if (!object || ![NSJSONSerialization isValidJSONObject:object]) {
        if ([object isKindOfClass:[NSString class]] || [object isKindOfClass:[NSNumber class]]) {
            NSData *data = [NSJSONSerialization dataWithJSONObject:@[ object ] options:0 error:nil];
            NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            return [s substringWithRange:NSMakeRange(1, s.length - 2)];
        }
        return nil;
    }
    NSJSONWritingOptions options = NSJSONWritingSortedKeys;
    if (@available(iOS 13.0, macOS 10.15, *)) {
        options |= NSJSONWritingWithoutEscapingSlashes;
    }
    if (pretty) {
        options |= NSJSONWritingPrettyPrinted;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:options error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

id RDJSONParse(NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return nil;
    }
    return [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:nil];
}

NSArray *RDJSONArrayOfObjects(NSArray<id<RDJSONSerializable>> *objects) {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:objects.count];
    for (id<RDJSONSerializable> object in objects) {
        id json = [object JSON];
        if (json) {
            [result addObject:json];
        }
    }
    return result;
}
