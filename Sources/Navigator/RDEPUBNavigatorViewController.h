//
//  RDEPUBNavigatorViewController.h
//  ReadiumOC
//
//  Renders the reflowable and fixed-layout resources of an EPUB (or a Readium Web
//  Publication made of HTML resources) in a WKWebView, one resource at a time.
//

#import <UIKit/UIKit.h>
#import "RDNavigator.h"
#import "RDEPUBPreferences.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDEPUBNavigatorConfiguration : NSObject
/// Initial user preferences.
@property (nonatomic, copy) RDEPUBPreferences *preferences;
/// Custom actions added to the text selection menu.
@property (nonatomic, copy) NSArray<RDEditingAction *> *editingActions;
/// Keeps the system items (Copy, Look Up, Translate, Share...) next to `editingActions`.
/// Set to NO to display only `editingActions`. Default: YES.
@property (nonatomic, assign) BOOL showsSystemEditingActions;
/// Turns pages when the user taps the left or right edge of the screen (paginated mode).
@property (nonatomic, assign) BOOL edgeTapNavigation;
/// Width of the edge areas, as a ratio of the view width.
@property (nonatomic, assign) CGFloat edgeTapAreaRatio;
/// Animates the page turns triggered by taps and swipes.
@property (nonatomic, assign) BOOL animatedPageTurns;
+ (instancetype)defaultConfiguration;
@end

@interface RDEPUBNavigatorViewController : UIViewController <RDVisualNavigator, RDSelectableNavigator, RDDecorableNavigator>

@property (nonatomic, readonly) RDPublication *publication;
@property (nonatomic, readonly, nullable) RDLocator *currentLocation;
@property (nonatomic, weak, nullable) id<RDNavigatorDelegate> delegate;
@property (nonatomic, readonly) RDReadingProgression readingProgression;
@property (nonatomic, readonly) RDEPUBNavigatorConfiguration *configuration;
@property (nonatomic, readonly, copy) RDEPUBPreferences *preferences;
/// Index of the displayed resource in the reading order, or NSNotFound before the first load.
@property (nonatomic, readonly) NSUInteger currentReadingOrderIndex;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(nullable RDLocator *)initialLocation
                      configuration:(nullable RDEPUBNavigatorConfiguration *)configuration NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Applies new user preferences, keeping the current reading position.
- (void)submitPreferences:(RDEPUBPreferences *)preferences;

/// Evaluates a script in the displayed resource.
- (void)evaluateJavaScript:(NSString *)script completion:(nullable void (^)(id _Nullable result, NSError *_Nullable error))completion;

/// Displays at the end of each paragraph holding decorations of `group` a bubble with their
/// number (e.g. paragraph comments). Tapping it calls
/// -navigator:didActivateParagraphBadgeWithDecorations:inGroup:rect: on the delegate. Default: NO.
- (void)setShowsParagraphBadges:(BOOL)showsBadges inGroup:(NSString *)group;

@end

NS_ASSUME_NONNULL_END
