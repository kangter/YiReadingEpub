//
//  RDPDFNavigatorViewController.h
//  ReadiumOC
//
//  Renders a PDF publication with PDFKit, mirroring `PDFNavigatorViewController`
//  from the Swift toolkit. Locators use the `page=N` fragment and positions.
//

#import <UIKit/UIKit.h>
#import "RDNavigator.h"

NS_ASSUME_NONNULL_BEGIN

@class PDFView;
@class PDFDocument;

@interface RDPDFNavigatorConfiguration : NSObject <NSCopying>
/// Scrolls the pages continuously (vertically) instead of paginating them.
@property (nonatomic, assign) BOOL scroll;
/// Turns pages when the user taps the left or right edge of the screen (paginated mode).
@property (nonatomic, assign) BOOL edgeTapNavigation;
/// Width of the edge areas, as a ratio of the view width.
@property (nonatomic, assign) CGFloat edgeTapAreaRatio;
/// Background color displayed around the pages.
@property (nonatomic, strong) UIColor *backgroundColor;
/// Custom actions added to the text selection menu.
@property (nonatomic, copy) NSArray<RDEditingAction *> *editingActions;
/// Keeps the system items (Copy, Look Up, Share...) next to `editingActions`.
/// Set to NO to display only `editingActions`. Default: YES.
@property (nonatomic, assign) BOOL showsSystemEditingActions;
+ (instancetype)defaultConfiguration;
@end

@interface RDPDFNavigatorViewController : UIViewController <RDVisualNavigator, RDSelectableNavigator, RDDecorableNavigator>

@property (nonatomic, readonly) RDPublication *publication;
@property (nonatomic, readonly, nullable) RDLocator *currentLocation;
@property (nonatomic, weak, nullable) id<RDNavigatorDelegate> delegate;
@property (nonatomic, readonly) RDReadingProgression readingProgression;
@property (nonatomic, readonly, copy) RDPDFNavigatorConfiguration *configuration;
/// The underlying PDFKit view.
@property (nonatomic, readonly, nullable) PDFView *pdfView;
/// The loaded document, nil until it is opened.
@property (nonatomic, readonly, nullable) PDFDocument *document;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(nullable RDLocator *)initialLocation
                      configuration:(nullable RDPDFNavigatorConfiguration *)configuration NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Applies a new configuration (scroll mode, background...), keeping the current page.
- (void)submitConfiguration:(RDPDFNavigatorConfiguration *)configuration;

@end

NS_ASSUME_NONNULL_END
