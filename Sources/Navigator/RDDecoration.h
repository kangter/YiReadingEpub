//
//  RDDecoration.h
//  ReadiumOC
//

#import <UIKit/UIKit.h>
#import "RDLocator.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RDDecorationStyle) {
    RDDecorationStyleHighlight = 0,
    RDDecorationStyleUnderline,
};

/// A decoration is a user interface element drawn on top of the publication content,
/// anchored to a locator (highlights, search results, TTS utterance...).
@interface RDDecoration : NSObject <NSCopying>

@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) RDLocator *locator;
@property (nonatomic, readonly) RDDecorationStyle style;
@property (nonatomic, readonly) UIColor *tint;
/// Free-form data attached by the application.
@property (nonatomic, readonly, copy, nullable) NSDictionary<NSString *, id> *userInfo;

- (instancetype)initWithIdentifier:(NSString *)identifier
                           locator:(RDLocator *)locator
                             style:(RDDecorationStyle)style
                              tint:(UIColor *)tint
                          userInfo:(nullable NSDictionary<NSString *, id> *)userInfo NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

+ (instancetype)highlightWithIdentifier:(NSString *)identifier locator:(RDLocator *)locator tint:(UIColor *)tint;

/// JSON representation sent to the JavaScript layer.
- (NSDictionary<NSString *, id> *)scriptJSON;

@end

/// CSS `rgba()` representation of a color.
FOUNDATION_EXPORT NSString *RDCSSColorFromUIColor(UIColor *color);

NS_ASSUME_NONNULL_END
