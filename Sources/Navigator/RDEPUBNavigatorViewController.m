//
//  RDEPUBNavigatorViewController.m
//  ReadiumOC
//

#import "RDEPUBNavigatorViewController.h"
#import "RDPublicationResourceHandler.h"
#import "RDNavigatorResources.h"
#import <WebKit/WebKit.h>

static NSString *const RDScriptMessageName = @"readium";

#pragma mark - Helpers

/// Forwards the script messages to a weak target, to break the retain cycle with WKUserContentController.
@interface RDWeakScriptMessageHandler : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> target;
@end

@implementation RDWeakScriptMessageHandler
- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:userContentController didReceiveScriptMessage:message];
}
@end

/// Selectors of the legacy UIMenuController items, one per custom editing action.
static NSArray<NSString *> *RDEPUBLegacyEditingSelectors(void) {
    return @[ @"rd_editingAction0:", @"rd_editingAction1:", @"rd_editingAction2:", @"rd_editingAction3:", @"rd_editingAction4:" ];
}

/// Web view adding the custom editing actions to the text selection menu.
@interface RDEPUBWebView : WKWebView
@property (nonatomic, copy) NSArray<RDEditingAction *> *editingActions;
/// When NO, the system items (Copy, Look Up, Translate, Share...) are removed from the menu.
@property (nonatomic) BOOL showsSystemEditingActions;
@property (nonatomic, copy, nullable) void (^onEditingAction)(RDEditingAction *action);
@end

@implementation RDEPUBWebView

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(rd_performEditingAction:)) {
        return self.editingActions.count > 0;
    }
    NSUInteger index = [RDEPUBLegacyEditingSelectors() indexOfObject:NSStringFromSelector(action)];
    if (index != NSNotFound) {
        return index < self.editingActions.count;
    }
    if (!self.showsSystemEditingActions && self.editingActions.count > 0) {
        return NO;
    }
    return [super canPerformAction:action withSender:sender];
}

- (void)buildMenuWithBuilder:(id<UIMenuBuilder>)builder {
    [super buildMenuWithBuilder:builder];
    if (@available(iOS 16.0, *)) {
        if (builder.system != UIMenuSystem.contextSystem || self.editingActions.count == 0) {
            return;
        }
        if (!self.showsSystemEditingActions) {
            for (UIMenuIdentifier identifier in @[ UIMenuStandardEdit, UIMenuReplace, UIMenuShare, UIMenuLookup, UIMenuLearn, UIMenuSpeech,
                                                   UIMenuFormat, UIMenuTextStyle, UIMenuSpelling, UIMenuSubstitutions, UIMenuTransformations ]) {
                [builder removeMenuForIdentifier:identifier];
            }
        }
        NSMutableArray<UIMenuElement *> *commands = [NSMutableArray array];
        for (RDEditingAction *action in self.editingActions) {
            [commands addObject:[UICommand commandWithTitle:action.title image:nil action:@selector(rd_performEditingAction:) propertyList:action.identifier]];
        }
        UIMenu *menu = [UIMenu menuWithTitle:@"" image:nil identifier:@"org.readium.oc.editing-actions" options:UIMenuOptionsDisplayInline children:commands];
        [builder insertChildMenu:menu atStartOfMenuForIdentifier:UIMenuRoot];
    }
}

- (void)rd_performEditingAction:(UICommand *)command {
    for (RDEditingAction *action in self.editingActions) {
        if ([action.identifier isEqual:command.propertyList]) {
            [self triggerAction:action];
            return;
        }
    }
}

- (void)rd_editingAction0:(id)sender {
    [self triggerActionAtIndex:0];
}

- (void)rd_editingAction1:(id)sender {
    [self triggerActionAtIndex:1];
}

- (void)rd_editingAction2:(id)sender {
    [self triggerActionAtIndex:2];
}

- (void)rd_editingAction3:(id)sender {
    [self triggerActionAtIndex:3];
}

- (void)rd_editingAction4:(id)sender {
    [self triggerActionAtIndex:4];
}

- (void)triggerActionAtIndex:(NSUInteger)index {
    if (index < self.editingActions.count) {
        [self triggerAction:self.editingActions[index]];
    }
}

- (void)triggerAction:(RDEditingAction *)action {
    if (self.onEditingAction) {
        self.onEditingAction(action);
    }
}

/// Menu items for the legacy UIMenuController (iOS 13 to 15).
- (NSArray<UIMenuItem *> *)legacyMenuItems {
    NSArray<NSString *> *selectors = RDEPUBLegacyEditingSelectors();
    NSMutableArray<UIMenuItem *> *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN(selectors.count, self.editingActions.count); i++) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:self.editingActions[i].title action:NSSelectorFromString(selectors[i])]];
    }
    return items;
}

@end

#pragma mark - Configuration

@implementation RDEPUBNavigatorConfiguration

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    if ((self = [super init])) {
        _preferences = [RDEPUBPreferences defaultPreferences];
        _editingActions = @[];
        _showsSystemEditingActions = YES;
        _edgeTapNavigation = YES;
        _edgeTapAreaRatio = 0.22;
        _animatedPageTurns = YES;
    }
    return self;
}

@end

#pragma mark - Navigator

@interface RDEPUBNavigatorViewController () <WKNavigationDelegate, WKScriptMessageHandler, UIScrollViewDelegate, UIGestureRecognizerDelegate>
@end

@implementation RDEPUBNavigatorViewController {
    RDEPUBWebView *_webView;
    RDPublicationResourceHandler *_resourceHandler;
    RDWeakScriptMessageHandler *_messageProxy;
    UISwipeGestureRecognizer *_swipeLeft;
    UISwipeGestureRecognizer *_swipeRight;
    RDLocator *_initialLocation;

    NSUInteger _loadingIndex;
    BOOL _loadingFixed;
    BOOL _currentFixed;
    BOOL _ready;
    RDLocator *_pendingLocator;
    NSNumber *_pendingProgression;
    RDNavigatorCompletion _pendingCompletion;
    BOOL _pendingAnimated;

    double _currentProgression;
    NSString *_lastLocationJSON;
    NSMutableDictionary<NSString *, NSArray<RDDecoration *> *> *_decorations;
    NSMutableSet<NSString *> *_badgeGroups;
}

@synthesize publication = _publication;
@synthesize currentLocation = _currentLocation;
@synthesize delegate = _delegate;
@synthesize readingProgression = _readingProgression;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(RDLocator *)initialLocation
                      configuration:(RDEPUBNavigatorConfiguration *)configuration {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _publication = publication;
        _initialLocation = initialLocation;
        _configuration = configuration ?: [RDEPUBNavigatorConfiguration defaultConfiguration];
        _preferences = [_configuration.preferences copy];
        _currentReadingOrderIndex = NSNotFound;
        _loadingIndex = NSNotFound;
        _decorations = [NSMutableDictionary dictionary];
        _badgeGroups = [NSMutableSet set];
        RDReadingProgression progression = publication.metadata.effectiveReadingProgression;
        _readingProgression = progression == RDReadingProgressionRTL ? RDReadingProgressionRTL : RDReadingProgressionLTR;
    }
    return self;
}

- (void)dealloc {
    [_webView.configuration.userContentController removeScriptMessageHandlerForName:RDScriptMessageName];
    _webView.scrollView.delegate = nil;
    _webView.navigationDelegate = nil;
}

#pragma mark - View lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = _preferences.backgroundColor;

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    _resourceHandler = [[RDPublicationResourceHandler alloc] initWithPublication:_publication];
    [configuration setURLSchemeHandler:_resourceHandler forURLScheme:RDPublicationURLScheme];
    _messageProxy = [[RDWeakScriptMessageHandler alloc] init];
    _messageProxy.target = self;
    [configuration.userContentController addScriptMessageHandler:_messageProxy name:RDScriptMessageName];
    configuration.allowsInlineMediaPlayback = YES;
    configuration.dataDetectorTypes = WKDataDetectorTypeNone;
    if (@available(iOS 18.0, *)) {
        if (!_configuration.showsSystemEditingActions) {
            configuration.writingToolsBehavior = UIWritingToolsBehaviorNone;
        }
    }

    _webView = [[RDEPUBWebView alloc] initWithFrame:self.view.bounds configuration:configuration];
    _webView.navigationDelegate = self;
    _webView.opaque = NO;
    _webView.backgroundColor = UIColor.clearColor;
    _webView.allowsLinkPreview = NO;
    _webView.alpha = 0;
    _webView.scrollView.backgroundColor = UIColor.clearColor;
    _webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _webView.scrollView.delegate = self;
    _webView.editingActions = _configuration.editingActions;
    _webView.showsSystemEditingActions = _configuration.showsSystemEditingActions;
    __weak typeof(self) weakSelf = self;
    _webView.onEditingAction = ^(RDEditingAction *action) {
        [weakSelf performEditingAction:action];
    };
#if DEBUG
    if (@available(iOS 16.4, *)) {
        _webView.inspectable = YES;
    }
#endif
    [self.view addSubview:_webView];

    _swipeLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(didSwipe:)];
    _swipeLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    _swipeLeft.delegate = self;
    [_webView addGestureRecognizer:_swipeLeft];
    _swipeRight = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(didSwipe:)];
    _swipeRight.direction = UISwipeGestureRecognizerDirectionRight;
    _swipeRight.delegate = self;
    [_webView addGestureRecognizer:_swipeRight];

    RDLocator *initialLocation = _initialLocation;
    _initialLocation = nil;
    if (!(initialLocation && [self goToLocator:initialLocation animated:NO completion:nil])) {
        [self loadIndex:0 locator:nil progression:@0 animated:NO completion:nil];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect frame = CGRectIntegral(UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets));
    if (!CGRectEqualToRect(_webView.frame, frame)) {
        _webView.frame = frame;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (@available(iOS 16.0, *)) {
        // The edit menu is built by -[RDEPUBWebView buildMenuWithBuilder:].
    } else {
        UIMenuController.sharedMenuController.menuItems = [_webView legacyMenuItems];
    }
}

#pragma mark - Loading resources

- (BOOL)isFixedLayoutAtIndex:(NSUInteger)index {
    if (index >= _publication.readingOrder.count) {
        return NO;
    }
    NSString *layout = _publication.readingOrder[index].properties.layout;
    if ([layout isEqualToString:@"fixed"]) {
        return YES;
    }
    if ([layout isEqualToString:@"reflowable"]) {
        return NO;
    }
    return _publication.layout == RDLayoutFixed;
}

- (void)installUserScriptsForFixedLayout:(BOOL)fixed {
    WKUserContentController *controller = _webView.configuration.userContentController;
    [controller removeAllUserScripts];
    NSDictionary *config = @{
        @"layout" : fixed ? @"fixed" : @"reflowable",
        @"preferences" : [_preferences JSON],
        @"css" : RDNavigatorResourceString(@"readium-navigator.css") ?: @"",
    };
    NSString *configScript = [NSString stringWithFormat:@"window.__readiumConfig = %@;", RDJSONStringify(config, NO) ?: @"{}"];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:configScript injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    NSString *script = RDNavigatorResourceString(@"readium-navigator.js");
    if (script) {
        [controller addUserScript:[[WKUserScript alloc] initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES]];
    } else {
        NSLog(@"[ReadiumOC] readium-navigator.js is missing from the Navigator resources bundle");
    }
}

- (void)loadIndex:(NSUInteger)index
          locator:(RDLocator *)locator
      progression:(NSNumber *)progression
         animated:(BOOL)animated
       completion:(RDNavigatorCompletion)completion {
    if (index >= _publication.readingOrder.count) {
        if (completion) {
            completion();
        }
        return;
    }
    _loadingIndex = index;
    _loadingFixed = [self isFixedLayoutAtIndex:index];
    _ready = NO;
    _pendingLocator = locator;
    _pendingProgression = progression;
    _pendingCompletion = [completion copy];
    _pendingAnimated = animated;

    [self installUserScriptsForFixedLayout:_loadingFixed];
    [self applyScrollSettingsForFixedLayout:_loadingFixed];
    _webView.alpha = 0;
    NSURL *url = [RDPublicationResourceHandler URLForHREF:_publication.readingOrder[index].href];
    [_webView loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)applyScrollSettingsForFixedLayout:(BOOL)fixed {
    BOOL scroll = _preferences.scroll && !fixed;
    UIScrollView *scrollView = _webView.scrollView;
    scrollView.scrollEnabled = scroll;
    scrollView.bounces = scroll;
    scrollView.alwaysBounceVertical = scroll;
    scrollView.alwaysBounceHorizontal = NO;
    scrollView.showsVerticalScrollIndicator = scroll;
    scrollView.showsHorizontalScrollIndicator = NO;
    scrollView.pagingEnabled = NO;
    _swipeLeft.enabled = !scroll;
    _swipeRight.enabled = !scroll;
}

- (void)didLoadResource {
    _currentReadingOrderIndex = _loadingIndex;
    _currentFixed = _loadingFixed;
    _ready = YES;
    for (NSString *group in _decorations) {
        [self sendDecorationsInGroup:group];
    }

    NSString *script;
    if (_pendingLocator) {
        script = [NSString stringWithFormat:@"readium.goToLocator(%@, false)", RDJSONStringify([_pendingLocator JSON], NO) ?: @"{}"];
    } else {
        script = [NSString stringWithFormat:@"readium.goToProgression(%f, false)", _pendingProgression.doubleValue];
    }
    RDNavigatorCompletion completion = _pendingCompletion;
    BOOL animated = _pendingAnimated;
    _pendingLocator = nil;
    _pendingProgression = nil;
    _pendingCompletion = nil;

    __weak typeof(self) weakSelf = self;
    [_webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        if (error) {
            NSLog(@"[ReadiumOC] Failed to restore the location: %@", error);
        }
        // Gives WebKit a chance to apply the scroll position before revealing the content.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            typeof(self) self_ = weakSelf;
            if (!self_) {
                return;
            }
            [UIView animateWithDuration:animated ? 0.2 : 0 animations:^{
                self_->_webView.alpha = 1;
            }];
            if (completion) {
                completion();
            }
        });
    }];
}

#pragma mark - Script messages

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if (message.frameInfo && !message.frameInfo.isMainFrame) {
        return;
    }
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : nil;
    NSString *type = body[@"type"];
    if ([type isEqualToString:@"ready"]) {
        [self didLoadResource];
    } else if ([type isEqualToString:@"log"]) {
        NSLog(@"[ReadiumOC JS] %@", body[@"message"]);
    } else if (!_ready) {
        return;
    } else if ([type isEqualToString:@"progression"]) {
        [self didChangeProgression:[body[@"progression"] doubleValue]];
    } else if ([type isEqualToString:@"tap"]) {
        [self handleTapAtPoint:CGPointMake([body[@"x"] doubleValue], [body[@"y"] doubleValue])];
    } else if ([type isEqualToString:@"decorationActivated"]) {
        [self handleDecorationActivated:body];
    } else if ([type isEqualToString:@"decorationBadgeActivated"]) {
        [self handleDecorationBadgeActivated:body];
    } else if ([type isEqualToString:@"footnote"]) {
        [self presentFootnote:body[@"text"] href:body[@"href"]];
    } else if ([type isEqualToString:@"link"]) {
        NSURL *url = [NSURL URLWithString:body[@"href"] ?: @""];
        NSString *href = url ? [RDPublicationResourceHandler HREFForURL:url] : nil;
        if (href) {
            [self goToHREF:href];
        }
    }
}

- (void)didChangeProgression:(double)progression {
    if (_currentReadingOrderIndex == NSNotFound) {
        return;
    }
    _currentProgression = progression;
    RDLocator *locator = [self locatorAtIndex:_currentReadingOrderIndex progression:progression];
    _currentLocation = locator;
    NSString *json = locator.JSONString;
    if (json && ![json isEqualToString:_lastLocationJSON]) {
        _lastLocationJSON = json;
        if ([_delegate respondsToSelector:@selector(navigator:locationDidChange:)]) {
            [_delegate navigator:self locationDidChange:locator];
        }
    }
}

- (RDLocator *)locatorAtIndex:(NSUInteger)index progression:(double)progression {
    RDLink *link = _publication.readingOrder[index];
    NSNumber *totalProgression = [_publication totalProgressionForReadingOrderIndex:index progression:progression];
    RDLocator *position = [_publication positionForReadingOrderIndex:index progression:progression];
    RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@(progression)
                                                                totalProgression:totalProgression
                                                                        position:position.locations.position];
    NSString *title = [_publication tableOfContentsTitleForHREF:link.href] ?: link.title;
    return [[RDLocator alloc] initWithHREF:link.href type:link.type ?: @"text/html" title:title locations:locations text:nil];
}

- (void)handleTapAtPoint:(CGPoint)webPoint {
    CGPoint point = [_webView convertPoint:webPoint toView:self.view];
    BOOL paginated = !_preferences.scroll || _currentFixed;
    if (paginated && _configuration.edgeTapNavigation) {
        CGFloat width = self.view.bounds.size.width;
        CGFloat edge = width * _configuration.edgeTapAreaRatio;
        if (point.x < edge) {
            [self goLeftAnimated:_configuration.animatedPageTurns completion:nil];
            return;
        }
        if (point.x > width - edge) {
            [self goRightAnimated:_configuration.animatedPageTurns completion:nil];
            return;
        }
    }
    if ([_delegate respondsToSelector:@selector(navigator:didTapAtPoint:)]) {
        [_delegate navigator:self didTapAtPoint:point];
    }
}

- (void)didSwipe:(UISwipeGestureRecognizer *)recognizer {
    if (recognizer.direction == UISwipeGestureRecognizerDirectionLeft) {
        [self goRightAnimated:_configuration.animatedPageTurns completion:nil];
    } else {
        [self goLeftAnimated:_configuration.animatedPageTurns completion:nil];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (CGRect)viewRectFromScriptRect:(NSDictionary *)rect {
    if (![rect isKindOfClass:NSDictionary.class]) {
        return CGRectZero;
    }
    CGRect frame = CGRectMake([rect[@"x"] doubleValue], [rect[@"y"] doubleValue], [rect[@"width"] doubleValue], [rect[@"height"] doubleValue]);
    return [_webView convertRect:frame toView:self.view];
}

- (void)handleDecorationActivated:(NSDictionary *)body {
    NSString *group = body[@"group"];
    NSString *identifier = body[@"id"];
    if (![group isKindOfClass:NSString.class] || ![identifier isKindOfClass:NSString.class]) {
        return;
    }
    for (RDDecoration *decoration in _decorations[group]) {
        if ([decoration.identifier isEqualToString:identifier]) {
            if ([_delegate respondsToSelector:@selector(navigator:didActivateDecoration:inGroup:rect:)]) {
                [_delegate navigator:self didActivateDecoration:decoration inGroup:group rect:[self viewRectFromScriptRect:body[@"rect"]]];
            }
            return;
        }
    }
}

- (void)handleDecorationBadgeActivated:(NSDictionary *)body {
    NSString *group = body[@"group"];
    NSArray *identifiers = body[@"ids"];
    if (![group isKindOfClass:NSString.class] || ![identifiers isKindOfClass:NSArray.class]) {
        return;
    }
    NSMutableArray<RDDecoration *> *decorations = [NSMutableArray array];
    for (RDDecoration *decoration in _decorations[group]) {
        if ([identifiers containsObject:decoration.identifier]) {
            [decorations addObject:decoration];
        }
    }
    if (decorations.count > 0 && [_delegate respondsToSelector:@selector(navigator:didActivateParagraphBadgeWithDecorations:inGroup:rect:)]) {
        [_delegate navigator:self didActivateParagraphBadgeWithDecorations:decorations inGroup:group rect:[self viewRectFromScriptRect:body[@"rect"]]];
    }
}

- (void)presentFootnote:(NSString *)text href:(NSString *)href {
    if (![text isKindOfClass:NSString.class]) {
        return;
    }
    if ([_delegate respondsToSelector:@selector(navigator:shouldPresentFootnoteWithText:href:)]
        && ![_delegate navigator:self shouldPresentFootnoteWithText:text href:href ?: @""]) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - RDNavigator

- (BOOL)goToLocator:(RDLocator *)locator animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    NSUInteger index = [_publication readingOrderIndexOfHREF:[RDHREF pathOfHREF:locator.href]];
    if (index == NSNotFound) {
        return NO;
    }
    if (!self.isViewLoaded || !_webView) {
        _initialLocation = locator;
        return YES;
    }
    if (index == _currentReadingOrderIndex && _ready) {
        NSString *script = [NSString stringWithFormat:@"readium.goToLocator(%@, %@)", RDJSONStringify([locator JSON], NO) ?: @"{}", animated ? @"true" : @"false"];
        [_webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
            if (completion) {
                completion();
            }
        }];
        return YES;
    }
    [self loadIndex:index locator:locator progression:nil animated:animated completion:completion];
    return YES;
}

- (BOOL)goToLink:(RDLink *)link animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    RDLocator *locator = [_publication locatorFromLink:link];
    if (!locator) {
        RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:nil totalProgression:nil position:nil];
        if (link.fragment.length > 0) {
            locations.fragments = @[ link.fragment ];
        }
        locator = [[RDLocator alloc] initWithHREF:link.hrefWithoutFragment type:link.type ?: @"text/html" title:link.title locations:locations text:nil];
    }
    return [self goToLocator:locator animated:animated completion:completion];
}

- (void)goToHREF:(NSString *)href {
    RDLink *link = [_publication linkWithHREF:[RDHREF pathOfHREF:href]];
    RDLink *target = link ? [link copyWithHREF:href] : [RDLink linkWithHREF:href];
    [self goToLink:target animated:YES completion:nil];
}

- (BOOL)goForwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (!_ready) {
        return NO;
    }
    NSUInteger index = _currentReadingOrderIndex;
    BOOL hasNext = index + 1 < _publication.readingOrder.count;
    __weak typeof(self) weakSelf = self;
    [_webView evaluateJavaScript:[NSString stringWithFormat:@"readium.goForward(%@)", animated ? @"true" : @"false"] completionHandler:^(id result, NSError *error) {
        if ([result respondsToSelector:@selector(boolValue)] && [result boolValue]) {
            if (completion) {
                completion();
            }
        } else if (hasNext) {
            [weakSelf loadIndex:index + 1 locator:nil progression:@0 animated:animated completion:completion];
        } else if (completion) {
            completion();
        }
    }];
    return hasNext || !_currentFixed;
}

- (BOOL)goBackwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (!_ready) {
        return NO;
    }
    NSUInteger index = _currentReadingOrderIndex;
    BOOL hasPrevious = index > 0;
    __weak typeof(self) weakSelf = self;
    [_webView evaluateJavaScript:[NSString stringWithFormat:@"readium.goBackward(%@)", animated ? @"true" : @"false"] completionHandler:^(id result, NSError *error) {
        if ([result respondsToSelector:@selector(boolValue)] && [result boolValue]) {
            if (completion) {
                completion();
            }
        } else if (hasPrevious) {
            [weakSelf loadIndex:index - 1 locator:nil progression:@1 animated:animated completion:completion];
        } else if (completion) {
            completion();
        }
    }];
    return hasPrevious || !_currentFixed;
}

- (BOOL)goLeftAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    return _readingProgression == RDReadingProgressionRTL ? [self goForwardAnimated:animated completion:completion]
                                                           : [self goBackwardAnimated:animated completion:completion];
}

- (BOOL)goRightAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    return _readingProgression == RDReadingProgressionRTL ? [self goBackwardAnimated:animated completion:completion]
                                                           : [self goForwardAnimated:animated completion:completion];
}

#pragma mark - Preferences

- (void)submitPreferences:(RDEPUBPreferences *)preferences {
    _preferences = [preferences copy];
    self.view.backgroundColor = _preferences.backgroundColor;
    BOOL fixed = _ready ? _currentFixed : _loadingFixed;
    [self installUserScriptsForFixedLayout:fixed];
    [self applyScrollSettingsForFixedLayout:fixed];
    if (_ready) {
        NSString *script = [NSString stringWithFormat:@"readium.setPreferences(%@)", RDJSONStringify([_preferences JSON], NO) ?: @"{}"];
        [_webView evaluateJavaScript:script completionHandler:nil];
    }
}

- (void)evaluateJavaScript:(NSString *)script completion:(void (^)(id, NSError *))completion {
    [_webView evaluateJavaScript:script completionHandler:completion];
}

#pragma mark - Selection

- (void)currentSelectionWithCompletion:(void (^)(RDSelection *))completion {
    if (!_ready) {
        completion(nil);
        return;
    }
    NSUInteger index = _currentReadingOrderIndex;
    __weak typeof(self) weakSelf = self;
    [_webView evaluateJavaScript:@"readium.getSelection()" completionHandler:^(id result, NSError *error) {
        typeof(self) self_ = weakSelf;
        NSDictionary *info = [result isKindOfClass:NSDictionary.class] ? result : nil;
        NSDictionary *text = info[@"text"];
        if (!self_ || ![text isKindOfClass:NSDictionary.class] || index >= self_->_publication.readingOrder.count) {
            completion(nil);
            return;
        }
        RDLocator *locator = [[self_ locatorAtIndex:index progression:[info[@"progression"] doubleValue]] copyWithText:[RDLocatorText textWithJSON:text]];
        completion([[RDSelection alloc] initWithLocator:locator frame:[self_ viewRectFromScriptRect:info[@"rect"]]]);
    }];
}

- (void)clearSelection {
    [_webView evaluateJavaScript:@"readium.clearSelection()" completionHandler:nil];
}

- (void)performEditingAction:(RDEditingAction *)action {
    __weak typeof(self) weakSelf = self;
    [self currentSelectionWithCompletion:^(RDSelection *selection) {
        typeof(self) self_ = weakSelf;
        if (!self_ || !selection) {
            return;
        }
        if ([self_->_delegate respondsToSelector:@selector(navigator:didPerformEditingAction:selection:)]) {
            [self_->_delegate navigator:self_ didPerformEditingAction:action selection:selection];
        }
    }];
}

#pragma mark - Decorations

- (BOOL)supportsDecorationStyle:(RDDecorationStyle)style {
    return YES;
}

- (void)applyDecorations:(NSArray<RDDecoration *> *)decorations inGroup:(NSString *)group {
    _decorations[group] = [decorations copy] ?: @[];
    if (_ready) {
        [self sendDecorationsInGroup:group];
    }
}

- (void)setShowsParagraphBadges:(BOOL)showsBadges inGroup:(NSString *)group {
    if (showsBadges == [_badgeGroups containsObject:group]) {
        return;
    }
    if (showsBadges) {
        [_badgeGroups addObject:group];
    } else {
        [_badgeGroups removeObject:group];
    }
    if (_ready) {
        [self sendDecorationsInGroup:group];
    }
}

- (void)sendDecorationsInGroup:(NSString *)group {
    if (_currentReadingOrderIndex >= _publication.readingOrder.count) {
        return;
    }
    NSString *href = _publication.readingOrder[_currentReadingOrderIndex].href;
    NSMutableArray *json = [NSMutableArray array];
    for (RDDecoration *decoration in _decorations[group]) {
        if ([[RDHREF pathOfHREF:decoration.locator.href] isEqualToString:href]) {
            [json addObject:[decoration scriptJSON]];
        }
    }
    NSDictionary *options = @{ @"badges" : @([_badgeGroups containsObject:group]) };
    NSString *arguments = RDJSONStringify(@[ group, json, options ], NO) ?: @"[]";
    [_webView evaluateJavaScript:[NSString stringWithFormat:@"readium.setDecorations.apply(null, %@)", arguments] completionHandler:nil];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyCancel);
        NSURL *url = navigationAction.request.URL;
        NSString *href = [RDPublicationResourceHandler HREFForURL:url];
        if (href) {
            [self goToHREF:href];
        } else if (url && [_delegate respondsToSelector:@selector(navigator:presentExternalURL:)]) {
            [_delegate navigator:self presentExternalURL:url];
        }
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self handleLoadingError:error];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self handleLoadingError:error];
}

- (void)handleLoadingError:(NSError *)error {
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) {
        return;
    }
    _webView.alpha = 1;
    NSString *href = _loadingIndex < _publication.readingOrder.count ? _publication.readingOrder[_loadingIndex].href : @"";
    NSLog(@"[ReadiumOC] Failed to load %@: %@", href, error);
    if ([_delegate respondsToSelector:@selector(navigator:didFailToLoadResourceAtHREF:error:)]) {
        [_delegate navigator:self didFailToLoadResourceAtHREF:href error:error];
    }
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    NSUInteger index = _currentReadingOrderIndex != NSNotFound ? _currentReadingOrderIndex : 0;
    [self loadIndex:index locator:nil progression:@(_currentProgression) animated:NO completion:nil];
}

#pragma mark - UIScrollViewDelegate

/// In scrolled mode, pulling beyond the edges of a resource moves to the next or previous one.
- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)targetContentOffset {
    if (!_ready || !_preferences.scroll || _currentFixed) {
        return;
    }
    static const CGFloat threshold = 70;
    CGFloat offset = scrollView.contentOffset.y;
    CGFloat maxOffset = MAX(0, scrollView.contentSize.height - scrollView.bounds.size.height);
    NSUInteger index = _currentReadingOrderIndex;
    if (offset > maxOffset + threshold && index + 1 < _publication.readingOrder.count) {
        [self loadIndex:index + 1 locator:nil progression:@0 animated:YES completion:nil];
    } else if (offset < -threshold && index > 0) {
        [self loadIndex:index - 1 locator:nil progression:@1 animated:YES completion:nil];
    }
}

@end
