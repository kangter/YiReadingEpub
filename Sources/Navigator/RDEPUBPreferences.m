//
//  RDEPUBPreferences.m
//  ReadiumOC
//

#import "RDEPUBPreferences.h"
#import "RDDecoration.h"

NSString *RDThemeToString(RDTheme theme) {
    switch (theme) {
        case RDThemeSepia: return @"sepia";
        case RDThemeDark: return @"dark";
        case RDThemeLight: return @"light";
    }
    return @"light";
}

RDTheme RDThemeFromString(NSString *string) {
    if ([string isEqualToString:@"sepia"]) return RDThemeSepia;
    if ([string isEqualToString:@"dark"]) return RDThemeDark;
    return RDThemeLight;
}

static UIColor *RDHexColor(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:1];
}

static double RDClamp(double value, double min, double max) {
    return MAX(min, MIN(max, value));
}

@implementation RDEPUBPreferences

+ (instancetype)defaultPreferences {
    return [[self alloc] init];
}

- (instancetype)init {
    if ((self = [super init])) {
        _fontSize = 1.0;
        _theme = RDThemeLight;
        _scroll = NO;
        _lineHeight = 0;
        _pageMargins = 1.0;
        _publisherStyles = YES;
    }
    return self;
}

- (void)setFontSize:(double)fontSize {
    _fontSize = RDClamp(fontSize, 0.5, 3.0);
}

- (void)setPageMargins:(double)pageMargins {
    _pageMargins = RDClamp(pageMargins, 0, 4);
}

- (void)setLineHeight:(double)lineHeight {
    _lineHeight = lineHeight <= 0 ? 0 : RDClamp(lineHeight, 1.0, 3.0);
}

- (id)copyWithZone:(NSZone *)zone {
    return [RDEPUBPreferences preferencesWithJSON:[self JSON]];
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:RDEPUBPreferences.class] && [[self JSON] isEqualToDictionary:[object JSON]];
}

- (NSUInteger)hash {
    return [self JSON].hash;
}

- (UIColor *)backgroundColor {
    switch (_theme) {
        case RDThemeSepia: return RDHexColor(0xFAF4E8);
        case RDThemeDark: return RDHexColor(0x121212);
        case RDThemeLight: return UIColor.whiteColor;
    }
    return UIColor.whiteColor;
}

- (UIColor *)textColor {
    switch (_theme) {
        case RDThemeSepia: return RDHexColor(0x5B4636);
        case RDThemeDark: return RDHexColor(0xD6D6D6);
        case RDThemeLight: return RDHexColor(0x121212);
    }
    return UIColor.blackColor;
}

- (NSDictionary<NSString *, id> *)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    json[@"fontSize"] = @(_fontSize);
    json[@"theme"] = RDThemeToString(_theme);
    json[@"scroll"] = @(_scroll);
    json[@"lineHeight"] = @(_lineHeight);
    json[@"pageMargins"] = @(_pageMargins);
    json[@"publisherStyles"] = @(_publisherStyles);
    json[@"backgroundColor"] = RDCSSColorFromUIColor(self.backgroundColor);
    json[@"textColor"] = RDCSSColorFromUIColor(self.textColor);
    if (_fontFamily.length > 0) {
        json[@"fontFamily"] = _fontFamily;
    }
    if (_textAlign.length > 0) {
        json[@"textAlign"] = _textAlign;
    }
    return json;
}

+ (instancetype)preferencesWithJSON:(NSDictionary<NSString *, id> *)json {
    RDEPUBPreferences *preferences = [[self alloc] init];
    if (![json isKindOfClass:NSDictionary.class]) {
        return preferences;
    }
    id value;
    if ([(value = json[@"fontSize"]) isKindOfClass:NSNumber.class]) preferences.fontSize = [value doubleValue];
    if ([(value = json[@"theme"]) isKindOfClass:NSString.class]) preferences.theme = RDThemeFromString(value);
    if ([(value = json[@"scroll"]) isKindOfClass:NSNumber.class]) preferences.scroll = [value boolValue];
    if ([(value = json[@"lineHeight"]) isKindOfClass:NSNumber.class]) preferences.lineHeight = [value doubleValue];
    if ([(value = json[@"pageMargins"]) isKindOfClass:NSNumber.class]) preferences.pageMargins = [value doubleValue];
    if ([(value = json[@"publisherStyles"]) isKindOfClass:NSNumber.class]) preferences.publisherStyles = [value boolValue];
    if ([(value = json[@"fontFamily"]) isKindOfClass:NSString.class]) preferences.fontFamily = value;
    if ([(value = json[@"textAlign"]) isKindOfClass:NSString.class]) preferences.textAlign = value;
    return preferences;
}

@end
