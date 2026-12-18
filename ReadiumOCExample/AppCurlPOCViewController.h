//
//  AppCurlPOCViewController.h
//  ReadiumOCExample
//
//  DEBUG-only prototype: page curl turns with a pool of live WKWebViews (no snapshots).
//  Each page controller of a UIPageViewController hosts a pooled web view positioned on one
//  CSS column; the idle web views are parked in the window, behind the page view controller.
//  On rotation every web view is resized and paginated again; the reading position is kept with
//  the text offset of the first character of the page.
//  The reading features are the ones of AppReaderViewController with RDEPUBNavigatorViewController:
//  preferences, selection menu (copy, highlight, share, comment), highlights and paragraph comment
//  badges, outline, search, progress bars and the saved reading position.
//

#import <UIKit/UIKit.h>
#import <EpubSources/RDNavigator.h>
#import "AppLibrary.h"

NS_ASSUME_NONNULL_BEGIN

#if DEBUG

@interface AppCurlPOCViewController : UIViewController

/// `doublePage`: double page spreads in landscape, single pages in portrait (otherwise single
/// pages in both orientations). `steps`: comma-separated automation steps, see `-runNextStep`.
/// The highlights and the reading position are the ones of `book`.
- (instancetype)initWithBook:(AppBook *)book
                 publication:(RDPublication *)publication
                  doublePage:(BOOL)doublePage
                    poolSize:(NSUInteger)poolSize
                       steps:(nullable NSString *)steps NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@end

#endif

NS_ASSUME_NONNULL_END
