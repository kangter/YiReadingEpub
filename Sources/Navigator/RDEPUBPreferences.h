//
//  RDEPUBPreferences.h
//  ReadiumOC
//
//  User preferences of the EPUB navigator, similar to `EPUBPreferences` in the Swift toolkit.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RDTheme) {
    RDThemeLight = 0,
    RDThemeSepia,
    RDThemeDark,
};

FOUNDATION_EXPORT NSString *RDThemeToString(RDTheme theme);
FOUNDATION_EXPORT RDTheme RDThemeFromString(NSString *_Nullable string);

@interface RDEPUBPreferences : NSObject <NSCopying>

/// Text size multiplier, 1.0 is the publisher size. Clamped to [0.5, 3.0].
@property (nonatomic, assign) double fontSize;
/// Font family name, or nil to keep the publisher font.
/// Generic names: `serif`, `sans-serif`, `kaiti`, `monospace`.
@property (nonatomic, copy, nullable) NSString *fontFamily;
@property (nonatomic, assign) RDTheme theme;
/// Scrolled (YES) or paginated (NO) reflowable content.
@property (nonatomic, assign) BOOL scroll;
/// Line height, or 0 to keep the publisher line height.
@property (nonatomic, assign) double lineHeight;
/// Page margins multiplier, 1.0 is the default margin. Clamped to [0, 4].
@property (nonatomic, assign) double pageMargins;
/// `justify`, `start`, or nil to keep the publisher alignment.
@property (nonatomic, copy, nullable) NSString *textAlign;
/// When NO, the user settings override the publisher styles (fonts, line height, alignment).
@property (nonatomic, assign) BOOL publisherStyles;

+ (instancetype)defaultPreferences;

@property (nonatomic, readonly) UIColor *backgroundColor;
@property (nonatomic, readonly) UIColor *textColor;

/// Representation sent to the JavaScript layer and used for persistence.
- (NSDictionary<NSString *, id> *)JSON;
+ (instancetype)preferencesWithJSON:(nullable NSDictionary<NSString *, id> *)json;

@end

NS_ASSUME_NONNULL_END
