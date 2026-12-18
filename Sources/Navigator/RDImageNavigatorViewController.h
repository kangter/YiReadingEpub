//
//  RDImageNavigatorViewController.h
//  ReadiumOC
//
//  Displays a publication made of bitmap images (CBZ, Divina), one image per page,
//  mirroring `CBZNavigatorViewController` from the Swift toolkit.
//

#import <UIKit/UIKit.h>
#import "RDNavigator.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDImageNavigatorConfiguration : NSObject <NSCopying>
/// Turns pages when the user taps the left or right edge of the screen.
@property (nonatomic, assign) BOOL edgeTapNavigation;
/// Width of the edge areas, as a ratio of the view width.
@property (nonatomic, assign) CGFloat edgeTapAreaRatio;
/// Background color displayed around the images.
@property (nonatomic, strong) UIColor *backgroundColor;
/// Maximum zoom scale of an image.
@property (nonatomic, assign) CGFloat maximumZoomScale;
+ (instancetype)defaultConfiguration;
@end

@interface RDImageNavigatorViewController : UIViewController <RDVisualNavigator>

@property (nonatomic, readonly) RDPublication *publication;
@property (nonatomic, readonly, nullable) RDLocator *currentLocation;
@property (nonatomic, weak, nullable) id<RDNavigatorDelegate> delegate;
@property (nonatomic, readonly) RDReadingProgression readingProgression;
@property (nonatomic, readonly, copy) RDImageNavigatorConfiguration *configuration;
/// Index of the displayed image in the reading order.
@property (nonatomic, readonly) NSUInteger currentIndex;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(nullable RDLocator *)initialLocation
                      configuration:(nullable RDImageNavigatorConfiguration *)configuration NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
