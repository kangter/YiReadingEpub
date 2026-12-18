//
//  RDDecoration.m
//  ReadiumOC
//

#import "RDDecoration.h"

NSString *RDCSSColorFromUIColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat white = 0;
        if ([color getWhite:&white alpha:&a]) {
            r = g = b = white;
        }
    }
    return [NSString stringWithFormat:@"rgba(%d, %d, %d, %.3f)", (int)lround(r * 255), (int)lround(g * 255), (int)lround(b * 255), a];
}

@implementation RDDecoration

- (instancetype)initWithIdentifier:(NSString *)identifier
                           locator:(RDLocator *)locator
                             style:(RDDecorationStyle)style
                              tint:(UIColor *)tint
                          userInfo:(NSDictionary<NSString *, id> *)userInfo {
    if ((self = [super init])) {
        _identifier = [identifier copy];
        _locator = [locator copy];
        _style = style;
        _tint = tint;
        _userInfo = [userInfo copy];
    }
    return self;
}

+ (instancetype)highlightWithIdentifier:(NSString *)identifier locator:(RDLocator *)locator tint:(UIColor *)tint {
    return [[self alloc] initWithIdentifier:identifier locator:locator style:RDDecorationStyleHighlight tint:tint userInfo:nil];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:RDDecoration.class]) {
        return NO;
    }
    RDDecoration *other = object;
    return [_identifier isEqualToString:other.identifier] && _style == other.style && [_tint isEqual:other.tint]
        && [_locator.JSONString isEqualToString:other.locator.JSONString];
}

- (NSUInteger)hash {
    return _identifier.hash;
}

- (NSDictionary<NSString *, id> *)scriptJSON {
    UIColor *tint = _tint;
    if (_style == RDDecorationStyleHighlight) {
        CGFloat alpha = CGColorGetAlpha(tint.CGColor);
        if (alpha >= 0.99) {
            tint = [tint colorWithAlphaComponent:0.35];
        }
    }
    return @{
        @"id" : _identifier,
        @"style" : _style == RDDecorationStyleUnderline ? @"underline" : @"highlight",
        @"color" : RDCSSColorFromUIColor(tint),
        @"locator" : [_locator JSON] ?: @{},
    };
}

@end
