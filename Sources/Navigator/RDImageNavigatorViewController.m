//
//  RDImageNavigatorViewController.m
//  ReadiumOC
//

#import "RDImageNavigatorViewController.h"

#pragma mark - Configuration

@implementation RDImageNavigatorConfiguration

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    if ((self = [super init])) {
        _edgeTapNavigation = YES;
        _edgeTapAreaRatio = 0.22;
        _backgroundColor = UIColor.blackColor;
        _maximumZoomScale = 4;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    RDImageNavigatorConfiguration *copy = [[RDImageNavigatorConfiguration alloc] init];
    copy.edgeTapNavigation = _edgeTapNavigation;
    copy.edgeTapAreaRatio = _edgeTapAreaRatio;
    copy.backgroundColor = _backgroundColor;
    copy.maximumZoomScale = _maximumZoomScale;
    return copy;
}

@end

#pragma mark - Image page

/// A zoomable page displaying a single image of the publication.
@interface RDImagePageViewController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, readonly) NSUInteger index;
@property (nonatomic, copy, nullable) void (^onTap)(CGPoint point);
- (instancetype)initWithIndex:(NSUInteger)index loader:(void (^)(NSUInteger index, void (^completion)(UIImage *_Nullable image)))loader maximumZoomScale:(CGFloat)maximumZoomScale;
@end

@implementation RDImagePageViewController {
    UIScrollView *_scrollView;
    UIImageView *_imageView;
    UIActivityIndicatorView *_spinner;
    void (^_loader)(NSUInteger, void (^)(UIImage *));
    CGFloat _maximumZoomScale;
}

- (instancetype)initWithIndex:(NSUInteger)index loader:(void (^)(NSUInteger, void (^)(UIImage *)))loader maximumZoomScale:(CGFloat)maximumZoomScale {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _index = index;
        _loader = [loader copy];
        _maximumZoomScale = MAX(1, maximumZoomScale);
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    _scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrollView.delegate = self;
    _scrollView.minimumZoomScale = 1;
    _scrollView.maximumZoomScale = _maximumZoomScale;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:_scrollView];

    _imageView = [[UIImageView alloc] initWithFrame:_scrollView.bounds];
    _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    [_scrollView addSubview:_imageView];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = UIColor.lightGrayColor;
    _spinner.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds));
    _spinner.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [self.view addSubview:_spinner];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [_scrollView addGestureRecognizer:doubleTap];
    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTap:)];
    [singleTap requireGestureRecognizerToFail:doubleTap];
    [_scrollView addGestureRecognizer:singleTap];

    [_spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    _loader(_index, ^(UIImage *image) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        [self_->_spinner stopAnimating];
        self_->_imageView.image = image;
    });
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [_scrollView setZoomScale:1 animated:NO];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_scrollView setZoomScale:1 animated:NO];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return _imageView;
}

- (void)didDoubleTap:(UITapGestureRecognizer *)recognizer {
    if (_scrollView.zoomScale > 1.01) {
        [_scrollView setZoomScale:1 animated:YES];
        return;
    }
    CGFloat scale = MIN(2.5, _maximumZoomScale);
    CGPoint point = [recognizer locationInView:_imageView];
    CGSize size = CGSizeMake(_scrollView.bounds.size.width / scale, _scrollView.bounds.size.height / scale);
    [_scrollView zoomToRect:CGRectMake(point.x - size.width / 2, point.y - size.height / 2, size.width, size.height) animated:YES];
}

- (void)didTap:(UITapGestureRecognizer *)recognizer {
    if (self.onTap) {
        self.onTap([recognizer locationInView:self.view]);
    }
}

@end

#pragma mark - Navigator

@interface RDImageNavigatorViewController () <UIPageViewControllerDataSource, UIPageViewControllerDelegate>
@end

@implementation RDImageNavigatorViewController {
    UIPageViewController *_pageViewController;
    NSCache<NSNumber *, UIImage *> *_imageCache;
    dispatch_queue_t _loadingQueue;
    NSUInteger _initialIndex;
    NSString *_lastLocationJSON;
}

@synthesize publication = _publication;
@synthesize currentLocation = _currentLocation;
@synthesize delegate = _delegate;
@synthesize readingProgression = _readingProgression;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(RDLocator *)initialLocation
                      configuration:(RDImageNavigatorConfiguration *)configuration {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _publication = publication;
        _configuration = [configuration ?: [RDImageNavigatorConfiguration defaultConfiguration] copy];
        RDReadingProgression progression = publication.metadata.effectiveReadingProgression;
        _readingProgression = progression == RDReadingProgressionRTL ? RDReadingProgressionRTL : RDReadingProgressionLTR;
        _imageCache = [[NSCache alloc] init];
        _imageCache.countLimit = 12;
        _loadingQueue = dispatch_queue_create("org.readium.oc.image-navigator", DISPATCH_QUEUE_CONCURRENT);
        NSUInteger index = initialLocation ? [self indexForLocator:initialLocation] : NSNotFound;
        _initialIndex = index != NSNotFound ? index : 0;
        _currentIndex = _initialIndex;
    }
    return self;
}

#pragma mark - View lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = _configuration.backgroundColor;

    _pageViewController = [[UIPageViewController alloc] initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll
                                                          navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal
                                                                        options:@{UIPageViewControllerOptionInterPageSpacingKey : @8}];
    _pageViewController.dataSource = self;
    _pageViewController.delegate = self;
    [self addChildViewController:_pageViewController];
    _pageViewController.view.frame = self.view.bounds;
    _pageViewController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_pageViewController.view];
    [_pageViewController didMoveToParentViewController:self];

    if (_publication.readingOrder.count > 0) {
        [self showIndex:_initialIndex animated:NO completion:nil];
    }
}

#pragma mark - Pages

- (RDImagePageViewController *)pageAtIndex:(NSUInteger)index {
    if (index >= _publication.readingOrder.count) {
        return nil;
    }
    __weak typeof(self) weakSelf = self;
    RDImagePageViewController *page = [[RDImagePageViewController alloc] initWithIndex:index loader:^(NSUInteger i, void (^completion)(UIImage *)) {
        [weakSelf loadImageAtIndex:i completion:completion];
    } maximumZoomScale:_configuration.maximumZoomScale];
    page.onTap = ^(CGPoint point) {
        [weakSelf handleTapAtPoint:point];
    };
    return page;
}

- (void)loadImageAtIndex:(NSUInteger)index completion:(void (^)(UIImage *))completion {
    UIImage *cached = [_imageCache objectForKey:@(index)];
    if (cached) {
        completion(cached);
        return;
    }
    RDPublication *publication = _publication;
    RDLink *link = publication.readingOrder[index];
    NSCache *cache = _imageCache;
    __weak typeof(self) weakSelf = self;
    dispatch_async(_loadingQueue, ^{
        RDResource *resource = [publication resourceForLink:link];
        NSError *error = nil;
        NSData *data = [resource readWithError:&error];
        [resource close];
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (image) {
            // Decodes the bitmap off the main thread.
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:image.size];
            image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [image drawAtPoint:CGPointZero];
            }];
            [cache setObject:image forKey:@(index)];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(image);
            if (!image) {
                typeof(self) self_ = weakSelf;
                NSError *failure = error ?: RDMakeError(RDErrorParsing, @"The image could not be decoded");
                if (self_ && [self_->_delegate respondsToSelector:@selector(navigator:didFailToLoadResourceAtHREF:error:)]) {
                    [self_->_delegate navigator:self_ didFailToLoadResourceAtHREF:link.href error:failure];
                }
            }
        });
    });
}

/// Index of the page displayed after `index` in the visual (left-to-right) order of UIPageViewController.
- (NSUInteger)visualIndexAfter:(NSUInteger)index {
    if (_readingProgression == RDReadingProgressionRTL) {
        return index == 0 ? NSNotFound : index - 1;
    }
    return index + 1 < _publication.readingOrder.count ? index + 1 : NSNotFound;
}

- (NSUInteger)visualIndexBefore:(NSUInteger)index {
    if (_readingProgression == RDReadingProgressionRTL) {
        return index + 1 < _publication.readingOrder.count ? index + 1 : NSNotFound;
    }
    return index == 0 ? NSNotFound : index - 1;
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerBeforeViewController:(UIViewController *)viewController {
    NSUInteger index = [self visualIndexBefore:((RDImagePageViewController *)viewController).index];
    return index == NSNotFound ? nil : [self pageAtIndex:index];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerAfterViewController:(UIViewController *)viewController {
    NSUInteger index = [self visualIndexAfter:((RDImagePageViewController *)viewController).index];
    return index == NSNotFound ? nil : [self pageAtIndex:index];
}

- (void)pageViewController:(UIPageViewController *)pageViewController didFinishAnimating:(BOOL)finished previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers transitionCompleted:(BOOL)completed {
    RDImagePageViewController *page = (RDImagePageViewController *)pageViewController.viewControllers.firstObject;
    if (completed && page) {
        [self didShowIndex:page.index];
    }
}

- (void)showIndex:(NSUInteger)index animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    RDImagePageViewController *page = [self pageAtIndex:index];
    if (!page) {
        if (completion) {
            completion();
        }
        return;
    }
    BOOL forward = index >= _currentIndex;
    BOOL visualForward = _readingProgression == RDReadingProgressionRTL ? !forward : forward;
    UIPageViewControllerNavigationDirection direction = visualForward ? UIPageViewControllerNavigationDirectionForward : UIPageViewControllerNavigationDirectionReverse;
    BOOL animate = animated && index != _currentIndex && _pageViewController.viewControllers.count > 0;
    __weak typeof(self) weakSelf = self;
    [_pageViewController setViewControllers:@[ page ] direction:direction animated:animate completion:^(BOOL finished) {
        if (completion) {
            completion();
        }
    }];
    [weakSelf didShowIndex:index];
    [self preloadAroundIndex:index];
}

- (void)preloadAroundIndex:(NSUInteger)index {
    for (NSInteger offset = 1; offset <= 2; offset++) {
        NSUInteger next = index + offset;
        if (next < _publication.readingOrder.count) {
            [self loadImageAtIndex:next completion:^(UIImage *image) {}];
        }
    }
}

- (void)didShowIndex:(NSUInteger)index {
    _currentIndex = index;
    RDLocator *locator = [self locatorAtIndex:index];
    _currentLocation = locator;
    NSString *json = locator.JSONString;
    if (json && ![json isEqualToString:_lastLocationJSON]) {
        _lastLocationJSON = json;
        if ([_delegate respondsToSelector:@selector(navigator:locationDidChange:)]) {
            [_delegate navigator:self locationDidChange:locator];
        }
    }
}

#pragma mark - Locations

- (RDLocator *)locatorAtIndex:(NSUInteger)index {
    RDLink *link = _publication.readingOrder[index];
    NSUInteger count = MAX(_publication.readingOrder.count, 1);
    RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@0
                                                                totalProgression:@((double)index / (double)count)
                                                                        position:@(index + 1)];
    NSString *title = [_publication tableOfContentsTitleForHREF:link.href] ?: link.title;
    return [[RDLocator alloc] initWithHREF:link.href type:link.type ?: @"image/jpeg" title:title locations:locations text:nil];
}

- (NSUInteger)indexForLocator:(RDLocator *)locator {
    NSUInteger count = _publication.readingOrder.count;
    NSUInteger index = [_publication readingOrderIndexOfHREF:[RDHREF pathOfHREF:locator.href]];
    if (index != NSNotFound) {
        return index;
    }
    NSNumber *position = locator.locations.position;
    if (position.integerValue > 0 && (NSUInteger)position.integerValue <= count) {
        return (NSUInteger)position.integerValue - 1;
    }
    NSNumber *totalProgression = locator.locations.totalProgression;
    if (totalProgression && count > 0) {
        return MIN((NSUInteger)floor(MAX(0, totalProgression.doubleValue) * count), count - 1);
    }
    return NSNotFound;
}

#pragma mark - RDNavigator

- (BOOL)goToLocator:(RDLocator *)locator animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    NSUInteger index = [self indexForLocator:locator];
    if (index == NSNotFound) {
        return NO;
    }
    if (!self.isViewLoaded) {
        _initialIndex = index;
        _currentIndex = index;
        if (completion) {
            completion();
        }
        return YES;
    }
    [self showIndex:index animated:animated completion:completion];
    return YES;
}

- (BOOL)goToLink:(RDLink *)link animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    RDLocator *locator = [_publication locatorFromLink:link]
        ?: [[RDLocator alloc] initWithHREF:link.hrefWithoutFragment type:link.type ?: @"image/jpeg" title:link.title locations:nil text:nil];
    return [self goToLocator:locator animated:animated completion:completion];
}

- (BOOL)goForwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (_currentIndex + 1 >= _publication.readingOrder.count) {
        return NO;
    }
    [self showIndex:_currentIndex + 1 animated:animated completion:completion];
    return YES;
}

- (BOOL)goBackwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (_currentIndex == 0) {
        return NO;
    }
    [self showIndex:_currentIndex - 1 animated:animated completion:completion];
    return YES;
}

- (BOOL)goLeftAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    return _readingProgression == RDReadingProgressionRTL ? [self goForwardAnimated:animated completion:completion]
                                                           : [self goBackwardAnimated:animated completion:completion];
}

- (BOOL)goRightAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    return _readingProgression == RDReadingProgressionRTL ? [self goBackwardAnimated:animated completion:completion]
                                                           : [self goForwardAnimated:animated completion:completion];
}

#pragma mark - Taps

- (void)handleTapAtPoint:(CGPoint)pagePoint {
    UIViewController *page = _pageViewController.viewControllers.firstObject;
    CGPoint point = page ? [page.view convertPoint:pagePoint toView:self.view] : pagePoint;
    if (_configuration.edgeTapNavigation) {
        CGFloat width = self.view.bounds.size.width;
        CGFloat edge = width * _configuration.edgeTapAreaRatio;
        if (point.x < edge) {
            [self goLeftAnimated:YES completion:nil];
            return;
        }
        if (point.x > width - edge) {
            [self goRightAnimated:YES completion:nil];
            return;
        }
    }
    if ([_delegate respondsToSelector:@selector(navigator:didTapAtPoint:)]) {
        [_delegate navigator:self didTapAtPoint:point];
    }
}

@end
