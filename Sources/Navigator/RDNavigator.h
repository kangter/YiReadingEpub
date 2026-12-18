//
//  RDNavigator.h
//  ReadiumOC
//
//  Common navigator protocols, mirroring `Navigator`, `VisualNavigator`,
//  `SelectableNavigator` and `DecorableNavigator` from the Swift toolkit.
//

#import <UIKit/UIKit.h>
#import "ReadiumOCShared.h"
#import "RDDecoration.h"

NS_ASSUME_NONNULL_BEGIN

@protocol RDNavigator;

typedef void (^RDNavigatorCompletion)(void);

/// A text selection made by the user in a navigator.
@interface RDSelection : NSObject
/// Locator of the selected content, with `text.before`/`text.highlight`/`text.after`.
@property (nonatomic, readonly) RDLocator *locator;
/// Frame of the selection, in the navigator view's coordinate space.
@property (nonatomic, readonly) CGRect frame;
- (instancetype)initWithLocator:(RDLocator *)locator frame:(CGRect)frame;
@end

/// A custom action displayed in the text selection menu.
@interface RDEditingAction : NSObject
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
+ (instancetype)actionWithIdentifier:(NSString *)identifier title:(NSString *)title;
@end

@protocol RDNavigatorDelegate <NSObject>
@optional
/// Called when the current location changed (page turn, scroll, jump...).
- (void)navigator:(id<RDNavigator>)navigator locationDidChange:(RDLocator *)locator;
/// Called when the user tapped the content outside of the page-turn edges.
- (void)navigator:(id<RDNavigator>)navigator didTapAtPoint:(CGPoint)point;
/// Called when a resource could not be loaded.
- (void)navigator:(id<RDNavigator>)navigator didFailToLoadResourceAtHREF:(NSString *)href error:(NSError *)error;
/// Called when the user activated an external link. Default: ignored.
- (void)navigator:(id<RDNavigator>)navigator presentExternalURL:(NSURL *)url;
/// Called when the user activated a decoration (e.g. tapped a highlight).
- (void)navigator:(id<RDNavigator>)navigator didActivateDecoration:(RDDecoration *)decoration inGroup:(NSString *)group rect:(CGRect)rect;
/// Called when the user tapped the badge displayed at the end of a paragraph, with the
/// decorations of the paragraph (see -[RDEPUBNavigatorViewController setShowsParagraphBadges:inGroup:]).
- (void)navigator:(id<RDNavigator>)navigator didActivateParagraphBadgeWithDecorations:(NSArray<RDDecoration *> *)decorations inGroup:(NSString *)group rect:(CGRect)rect;
/// Called when the user triggered a custom editing action on a selection.
- (void)navigator:(id<RDNavigator>)navigator didPerformEditingAction:(RDEditingAction *)action selection:(RDSelection *)selection;
/// Called when the user tapped a footnote reference. Return NO to display it yourself.
- (BOOL)navigator:(id<RDNavigator>)navigator shouldPresentFootnoteWithText:(NSString *)text href:(NSString *)href;
@end

/// A navigator renders a publication and keeps track of the reading location.
@protocol RDNavigator <NSObject>
@property (nonatomic, readonly) RDPublication *publication;
@property (nonatomic, readonly, nullable) RDLocator *currentLocation;
@property (nonatomic, weak, nullable) id<RDNavigatorDelegate> delegate;

- (BOOL)goToLocator:(RDLocator *)locator animated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
- (BOOL)goToLink:(RDLink *)link animated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
- (BOOL)goForwardAnimated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
- (BOOL)goBackwardAnimated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
@end

/// A navigator displaying the publication visually, with a reading progression.
@protocol RDVisualNavigator <RDNavigator>
@property (nonatomic, readonly) RDReadingProgression readingProgression;
- (BOOL)goLeftAnimated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
- (BOOL)goRightAnimated:(BOOL)animated completion:(nullable RDNavigatorCompletion)completion;
@end

/// A navigator supporting user selection.
@protocol RDSelectableNavigator <RDNavigator>
- (void)currentSelectionWithCompletion:(void (^)(RDSelection *_Nullable selection))completion;
- (void)clearSelection;
@end

/// A navigator able to render decorations (highlights, underlines, search results...).
@protocol RDDecorableNavigator <RDNavigator>
- (BOOL)supportsDecorationStyle:(RDDecorationStyle)style;
/// Replaces the decorations of the given group.
- (void)applyDecorations:(NSArray<RDDecoration *> *)decorations inGroup:(NSString *)group;
@end

/// Builds the most appropriate navigator for a publication: EPUB/HTML, PDF or bitmap images.
@interface RDNavigatorFactory : NSObject
+ (nullable UIViewController<RDVisualNavigator> *)navigatorForPublication:(RDPublication *)publication
                                                           initialLocation:(nullable RDLocator *)initialLocation;
@end

NS_ASSUME_NONNULL_END
