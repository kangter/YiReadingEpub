//
//  AppReaderViewController.m
//  ReadiumOCExample
//

#import "AppReaderViewController.h"
#import "AppOutlineViewController.h"
#import "AppSearchViewController.h"
#import "AppSettingsViewController.h"
#import "YiWebTextHandle.h"
#import <WebKit/WebKit.h>

static NSString *const AppHighlightsGroup = @"highlights";
/// Highlights with a note (paragraph comments), counted by a badge at the end of their paragraph.
static NSString *const AppCommentsGroup = @"comments";
static NSString *const AppSearchGroup = @"search";
static NSString *const AppCopyActionIdentifier = @"copy";
static NSString *const AppHighlightActionIdentifier = @"highlight";
static NSString *const AppShareActionIdentifier = @"share";
static NSString *const AppCommentActionIdentifier = @"comment";

@interface AppReaderViewController () <RDNavigatorDelegate>
@end

@implementation AppReaderViewController {
    AppBook *_book;
    RDPublication *_publication;
    UIViewController<RDVisualNavigator> *_navigator;
    RDEPUBNavigatorViewController *_epubNavigator;
    RDPDFNavigatorViewController *_pdfNavigator;

    UIVisualEffectView *_topBar;
    UIVisualEffectView *_bottomBar;
    UIButton *_backButton;
    UILabel *_titleLabel;
    UIStackView *_actions;
    UISlider *_slider;
    UILabel *_progressLabel;
    BOOL _barsHidden;

    AppSearchViewController *_search;
#if DEBUG
    /// Point of the text selected by the `select` automation step, in the web view.
    CGPoint _debugSelectionPoint;
#endif
}

- (instancetype)initWithBook:(AppBook *)book publication:(RDPublication *)publication {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _book = book;
        _publication = publication;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)dealloc {
    [_publication close];
}

#pragma mark - View lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    _navigator = [self makeNavigator];
    _navigator.delegate = self;
    [self addChildViewController:_navigator];
    _navigator.view.frame = self.view.bounds;
    _navigator.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_navigator.view];
    [_navigator didMoveToParentViewController:self];

    [self setupBars];
    [self applyTheme];
    [self reloadHighlights];
    [self updateProgress:_navigator.currentLocation];
#if DEBUG
    NSString *steps = [NSUserDefaults.standardUserDefaults stringForKey:@"AppAutoSteps"];
    if (steps.length > 0) {
        [self runAutomationSteps:[[steps componentsSeparatedByString:@","] mutableCopy]];
    }
#endif
}

#if DEBUG
/// Automation hook used to exercise the navigators from the command line, e.g.
/// `-AppAutoSteps "next,next,theme:dark,search:桃花,outline"`. One step every 1.5 s.
- (void)runAutomationSteps:(NSMutableArray<NSString *> *)steps {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) self_ = weakSelf;
        if (!self_ || steps.count == 0) {
            return;
        }
        NSString *step = steps.firstObject;
        [steps removeObjectAtIndex:0];
        [self_ runAutomationStep:step];
        [self_ runAutomationSteps:steps];
    });
}

- (void)runAutomationStep:(NSString *)step {
    NSRange colon = [step rangeOfString:@":"];
    NSString *name = colon.location == NSNotFound ? step : [step substringToIndex:colon.location];
    NSString *argument = colon.location == NSNotFound ? @"" : [step substringFromIndex:NSMaxRange(colon)];
    NSLog(@"[Example] Automation step: %@", step);
    if ([name isEqualToString:@"next"]) {
        [_navigator goForwardAnimated:NO completion:nil];
    } else if ([name isEqualToString:@"prev"]) {
        [_navigator goBackwardAnimated:NO completion:nil];
    } else if ([name isEqualToString:@"progress"]) {
        RDLocator *locator = [_publication locateProgression:argument.doubleValue];
        if (locator) {
            [_navigator goToLocator:locator animated:NO completion:nil];
        }
    } else if ([name isEqualToString:@"bars"]) {
        [self setBarsHidden:!argument.boolValue animated:NO];
    } else if (_epubNavigator && ([name isEqualToString:@"theme"] || [name isEqualToString:@"scroll"] || [name isEqualToString:@"font"])) {
        RDEPUBPreferences *preferences = [_epubNavigator.preferences copy];
        if ([name isEqualToString:@"theme"]) {
            preferences.theme = RDThemeFromString(argument);
        } else if ([name isEqualToString:@"scroll"]) {
            preferences.scroll = argument.boolValue;
        } else {
            preferences.fontSize = argument.doubleValue;
        }
        [_epubNavigator submitPreferences:preferences];
        [self applyTheme];
    } else if ([name isEqualToString:@"pdfscroll"] && _pdfNavigator) {
        RDPDFNavigatorConfiguration *configuration = [_pdfNavigator.configuration copy];
        configuration.scroll = argument.boolValue;
        [_pdfNavigator submitConfiguration:configuration];
    } else if ([name isEqualToString:@"search"] || [name isEqualToString:@"highlight"]) {
        BOOL highlight = [name isEqualToString:@"highlight"];
        __weak typeof(self) weakSelf = self;
        __block BOOL handled = NO;
        [_publication.searchService searchWithQuery:argument options:nil onResults:^(NSArray<RDLocator *> *results) {
            typeof(self) self_ = weakSelf;
            if (handled || results.count == 0 || !self_) {
                return;
            }
            handled = YES;
            NSLog(@"[Example] First result for %@: %@", argument, results.firstObject.JSONString);
            if (highlight) {
                [AppLibrary.sharedLibrary addHighlightWithLocator:results.firstObject toBook:self_->_book];
                [self_ reloadHighlights];
                [self_->_navigator goToLocator:results.firstObject animated:NO completion:nil];
            } else {
                [self_ showSearchResult:results.firstObject];
            }
        } completion:^(NSError *error) {
            NSLog(@"[Example] Search %@ finished: %@", argument, error ?: @"OK");
        }];
    } else if ([name isEqualToString:@"outline"]) {
        [self showOutline:nil];
    } else if ([name isEqualToString:@"settings"]) {
        [self showSettings:nil];
    } else if ([name isEqualToString:@"searchui"]) {
        [self showSearch:nil];
    } else if ([name isEqualToString:@"dismiss"]) {
        [self dismissViewControllerAnimated:NO completion:nil];
    } else if ([name isEqualToString:@"log"]) {
        NSLog(@"[Example] Current location: %@", _navigator.currentLocation.JSONString);
    } else if ([name isEqualToString:@"select"] && _epubNavigator) {
        // Selects the first characters of the first paragraph of the visible page, or the
        // characters of a range, e.g. `select:20-26`.
        NSArray<NSString *> *bounds = [argument componentsSeparatedByString:@"-"];
        NSInteger start = bounds.count == 2 ? bounds[0].integerValue : 0;
        NSInteger end = bounds.count == 2 ? bounds[1].integerValue : 12;
        NSString *script = [NSString stringWithFormat:@"(function () { var w = innerWidth, ps = document.querySelectorAll('p'); for (var i = 0; i < ps.length; i++) { var n = ps[i].firstChild, r = ps[i].getBoundingClientRect(); if (n && n.nodeType === 3 && r.left >= 0 && r.left < w) { var range = document.createRange(); range.setStart(n, Math.min(%ld, n.length)); range.setEnd(n, Math.min(%ld, n.length)); var s = getSelection(); s.removeAllRanges(); s.addRange(range); var b = range.getBoundingClientRect(); return [b.left + b.width / 2, b.top]; } } return null; })()", (long)start, (long)end];
        [_epubNavigator evaluateJavaScript:script completion:^(id result, NSError *error) {
            NSArray *point = [result isKindOfClass:NSArray.class] ? result : nil;
            if (point.count == 2) {
                self->_debugSelectionPoint = CGPointMake([point[0] doubleValue], [point[1] doubleValue]);
            }
            NSLog(@"[Example] Selected text at %@ %@", result, error ?: @"");
        }];
    } else if ([name isEqualToString:@"paragraphcheck"] && _epubNavigator) {
        [YiWebTextHandle runParagraphChecksWithEvaluator:^(NSString *script, YiWebTextEvaluationCompletion callback) {
            [self->_epubNavigator evaluateJavaScript:script completion:callback];
        } completion:^(NSDictionary *report, NSError *error) {
            for (NSDictionary *item in report[@"cases"]) {
                NSLog(@"[Example] YiWebTextHandle %@ %@", item[@"name"], [item[@"pass"] boolValue] ? @"PASS" : @"FAIL");
            }
            NSLog(@"[Example] YiWebTextHandle 总结果 %@ %@", [report[@"passed"] boolValue] ? @"PASS" : @"FAIL", error ?: @"");
        }];
    } else if ([name isEqualToString:@"menu"]) {
        [self presentDebugEditMenu];
    } else if ([name isEqualToString:@"action"] && [_navigator conformsToProtocol:@protocol(RDSelectableNavigator)]) {
        // Triggers a selection menu action, e.g. `action:copy`.
        __weak typeof(self) weakSelf = self;
        [(id<RDSelectableNavigator>)_navigator currentSelectionWithCompletion:^(RDSelection *selection) {
            typeof(self) self_ = weakSelf;
            NSLog(@"[Example] Selection for %@: %@", argument, selection.locator.text.highlight);
            if (self_ && selection) {
                [self_ navigator:self_->_navigator didPerformEditingAction:[RDEditingAction actionWithIdentifier:argument title:argument] selection:selection];
                if ([argument isEqualToString:AppCopyActionIdentifier]) {
                    NSLog(@"[Example] Pasteboard: [%@] equal=%d", UIPasteboard.generalPasteboard.string, [UIPasteboard.generalPasteboard.string isEqualToString:selection.locator.text.highlight]);
                }
            }
        }];
    } else if ([name isEqualToString:@"comment"] && [_navigator conformsToProtocol:@protocol(RDSelectableNavigator)]) {
        // Publishes a comment on the selection without the editor, e.g. `comment:写得好`.
        __weak typeof(self) weakSelf = self;
        [(id<RDSelectableNavigator>)_navigator currentSelectionWithCompletion:^(RDSelection *selection) {
            typeof(self) self_ = weakSelf;
            if (self_ && selection) {
                [AppLibrary.sharedLibrary addHighlightWithLocator:selection.locator note:argument toBook:self_->_book];
                [self_ clearSelection];
                [self_ reloadHighlights];
            }
        }];
    } else if ([name isEqualToString:@"badge"] && _epubNavigator) {
        // Taps a paragraph badge of the visible page, e.g. `badge:1` for the second one.
        NSString *script = [NSString stringWithFormat:@"(function () { var w = innerWidth, k = %ld, bs = document.querySelectorAll('.rd-badge'); for (var i = 0; i < bs.length; i++) { var r = bs[i].getBoundingClientRect(); if (r.left >= 0 && r.left < w && k-- === 0) { bs[i].click(); return [bs[i].getAttribute('data-rd-count'), r.left, r.top, r.width, r.height]; } } return bs.length; })()", (long)argument.integerValue];
        [_epubNavigator evaluateJavaScript:script completion:^(id result, NSError *error) {
            NSLog(@"[Example] Badge: %@ %@", result, error ?: @"");
        }];
    }
}

/// Presents the edit menu of the selection made by the `select` step, as a long press would.
/// WebKit only presents its own menu interaction after a real gesture, so this uses a separate
/// interaction whose suggested actions are gathered from the same responder chain.
- (void)presentDebugEditMenu {
    WKWebView *webView = (WKWebView *)[self debugSubviewOfView:_navigator.view passingTest:^BOOL(UIView *view) {
        return [view isKindOfClass:WKWebView.class];
    }];
    UIView *contentView = [self debugSubviewOfView:webView passingTest:^BOOL(UIView *view) {
        return [NSStringFromClass(view.class) isEqualToString:@"WKContentView"];
    }];
    if (@available(iOS 16.0, *)) {
        if (!contentView) {
            return;
        }
        [contentView becomeFirstResponder];
        UIEditMenuInteraction *interaction = [[UIEditMenuInteraction alloc] initWithDelegate:(id<UIEditMenuInteractionDelegate>)self];
        [contentView addInteraction:interaction];
        CGPoint point = [webView convertPoint:_debugSelectionPoint toView:contentView];
        [interaction presentEditMenuWithConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil sourcePoint:point]];
    }
}

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction menuForConfiguration:(UIEditMenuConfiguration *)configuration suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions API_AVAILABLE(ios(16.0)) {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (UIMenuElement *element in suggestedActions) {
        if ([element isKindOfClass:UIMenu.class]) {
            for (UIMenuElement *child in ((UIMenu *)element).children) {
                [titles addObject:[NSString stringWithFormat:@"%@/%@", ((UIMenu *)element).identifier, child.title]];
            }
        } else {
            [titles addObject:element.title];
        }
    }
    NSLog(@"[Example] Suggested menu actions: %@", [titles componentsJoinedByString:@" | "]);
    return [UIMenu menuWithChildren:suggestedActions];
}

- (UIView *)debugSubviewOfView:(UIView *)view passingTest:(BOOL (^)(UIView *view))test {
    if (!view || test(view)) {
        return view;
    }
    for (UIView *subview in view.subviews) {
        UIView *match = [self debugSubviewOfView:subview passingTest:test];
        if (match) {
            return match;
        }
    }
    return nil;
}
#endif

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return _epubNavigator && _epubNavigator.preferences.theme == RDThemeDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault;
}

- (UIViewController<RDVisualNavigator> *)makeNavigator {
    // Only these items are displayed in the selection menu, the system ones are hidden.
    NSArray<RDEditingAction *> *editingActions = @[
        [RDEditingAction actionWithIdentifier:AppCopyActionIdentifier title:@"复制"],
        [RDEditingAction actionWithIdentifier:AppHighlightActionIdentifier title:@"高亮"],
        [RDEditingAction actionWithIdentifier:AppShareActionIdentifier title:@"分享"],
        [RDEditingAction actionWithIdentifier:AppCommentActionIdentifier title:@"段评"],
    ];
    BOOL systemEditingActions = NO;
#if DEBUG
    // `-AppSystemMenu YES` keeps the system items, to compare both menus.
    systemEditingActions = [NSUserDefaults.standardUserDefaults boolForKey:@"AppSystemMenu"];
#endif
    RDLocator *initialLocation = _book.lastLocation ? [RDLocator locatorWithJSON:_book.lastLocation] : nil;
    NSArray<RDLink *> *readingOrder = _publication.readingOrder;
    if ([readingOrder rd_allMatchMediaTypes:@[ RDMediaType.PDF ]] || [_publication conformsToProfile:RDProfilePDF]) {
        RDPDFNavigatorConfiguration *configuration = [RDPDFNavigatorConfiguration defaultConfiguration];
        configuration.scroll = AppLibrary.sharedLibrary.pdfScroll;
        configuration.editingActions = editingActions;
        configuration.showsSystemEditingActions = systemEditingActions;
        _pdfNavigator = [[RDPDFNavigatorViewController alloc] initWithPublication:_publication initialLocation:initialLocation configuration:configuration];
        return _pdfNavigator;
    }
    if ([readingOrder rd_allAreBitmap]) {
        return [[RDImageNavigatorViewController alloc] initWithPublication:_publication initialLocation:initialLocation configuration:nil];
    }
    RDEPUBNavigatorConfiguration *configuration = [RDEPUBNavigatorConfiguration defaultConfiguration];
    configuration.preferences = AppLibrary.sharedLibrary.epubPreferences;
    configuration.editingActions = editingActions;
    configuration.showsSystemEditingActions = systemEditingActions;
    _epubNavigator = [[RDEPUBNavigatorViewController alloc] initWithPublication:_publication initialLocation:initialLocation configuration:configuration];
    [_epubNavigator setShowsParagraphBadges:YES inGroup:AppCommentsGroup];
    return _epubNavigator;
}

#pragma mark - Bars

- (UIButton *)barButtonWithSymbol:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:configuration] forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.widthAnchor constraintEqualToConstant:40].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    return button;
}

- (void)setupBars {
    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
    _topBar = [[UIVisualEffectView alloc] initWithEffect:blur];
    _bottomBar = [[UIVisualEffectView alloc] initWithEffect:blur];
    [self.view addSubview:_topBar];
    [self.view addSubview:_bottomBar];

    _backButton = [self barButtonWithSymbol:@"chevron.left" action:@selector(close:)];
    [_topBar.contentView addSubview:_backButton];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = _book.title;
    _titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [_topBar.contentView addSubview:_titleLabel];

    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    [buttons addObject:[self barButtonWithSymbol:@"list.bullet" action:@selector(showOutline:)]];
    if (_publication.searchService) {
        [buttons addObject:[self barButtonWithSymbol:@"magnifyingglass" action:@selector(showSearch:)]];
    }
    if (_epubNavigator || _pdfNavigator) {
        [buttons addObject:[self barButtonWithSymbol:@"textformat.size" action:@selector(showSettings:)]];
    }
    _actions = [[UIStackView alloc] initWithArrangedSubviews:buttons];
    _actions.axis = UILayoutConstraintAxisHorizontal;
    _actions.spacing = 2;
    [_topBar.contentView addSubview:_actions];

    _slider = [[UISlider alloc] init];
    _slider.continuous = NO;
    [_slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [_bottomBar.contentView addSubview:_slider];

    _progressLabel = [[UILabel alloc] init];
    _progressLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    _progressLabel.textColor = UIColor.secondaryLabelColor;
    _progressLabel.textAlignment = NSTextAlignmentCenter;
    [_bottomBar.contentView addSubview:_progressLabel];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets insets = self.view.safeAreaInsets;
    CGFloat topHeight = insets.top + 48;
    _topBar.frame = CGRectMake(0, 0, bounds.size.width, topHeight);
    _backButton.frame = CGRectMake(insets.left + 6, insets.top + 2, 40, 44);
    CGSize actionsSize = [_actions systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    _actions.frame = CGRectMake(bounds.size.width - insets.right - 6 - actionsSize.width, insets.top + 2, actionsSize.width, 44);
    CGFloat titleInset = MAX(actionsSize.width, 46) + insets.left + 12;
    _titleLabel.frame = CGRectMake(titleInset, insets.top + 2, MAX(0, bounds.size.width - 2 * titleInset), 44);

    CGFloat bottomHeight = MAX(insets.bottom, 8) + 64;
    _bottomBar.frame = CGRectMake(0, bounds.size.height - bottomHeight, bounds.size.width, bottomHeight);
    _slider.frame = CGRectMake(insets.left + 20, 8, bounds.size.width - insets.left - insets.right - 40, 30);
    _progressLabel.frame = CGRectMake(insets.left + 20, 40, bounds.size.width - insets.left - insets.right - 40, 18);
}

- (void)setBarsHidden:(BOOL)hidden animated:(BOOL)animated {
    _barsHidden = hidden;
    [UIView animateWithDuration:animated ? 0.25 : 0 animations:^{
        self->_topBar.alpha = hidden ? 0 : 1;
        self->_bottomBar.alpha = hidden ? 0 : 1;
    }];
    _topBar.userInteractionEnabled = !hidden;
    _bottomBar.userInteractionEnabled = !hidden;
}

- (void)applyTheme {
    if (!_epubNavigator) {
        return;
    }
    RDEPUBPreferences *preferences = _epubNavigator.preferences;
    self.view.backgroundColor = preferences.backgroundColor;
    self.overrideUserInterfaceStyle = preferences.theme == RDThemeDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)updateProgress:(RDLocator *)locator {
    if (!locator) {
        _progressLabel.text = @" ";
        return;
    }
    double total = locator.locations.totalProgression.doubleValue;
    if (!_slider.isTracking) {
        _slider.value = (float)total;
    }
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (locator.title.length > 0) {
        [parts addObject:locator.title];
    }
    NSNumber *position = locator.locations.position;
    NSUInteger count = _publication.positions.count;
    if (position && count > 0) {
        [parts addObject:[NSString stringWithFormat:@"%@ / %lu", position, (unsigned long)count]];
    }
    [parts addObject:[NSString stringWithFormat:@"%.1f%%", total * 100]];
    _progressLabel.text = [parts componentsJoinedByString:@"  ·  "];
}

#pragma mark - Actions

- (void)close:(id)sender {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)sliderChanged:(UISlider *)slider {
    RDLocator *locator = [_publication locateProgression:slider.value];
    if (locator) {
        [_navigator goToLocator:locator animated:NO completion:nil];
    }
}

- (void)presentSheet:(UIViewController *)controller {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        navigation.sheetPresentationController.detents = @[ UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent ];
        navigation.sheetPresentationController.prefersGrabberVisible = YES;
    }
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)showOutline:(id)sender {
    AppOutlineViewController *outline = [[AppOutlineViewController alloc] initWithPublication:_publication
                                                                                   highlights:[AppLibrary.sharedLibrary highlightsForBook:_book]
                                                                                  currentHREF:_navigator.currentLocation.href];
    __weak typeof(self) weakSelf = self;
    outline.onSelectLink = ^(RDLink *link) {
        typeof(self) self_ = weakSelf;
        [self_ dismissViewControllerAnimated:YES completion:nil];
        [self_->_navigator goToLink:link animated:NO completion:nil];
    };
    outline.onSelectHighlight = ^(AppHighlight *highlight) {
        typeof(self) self_ = weakSelf;
        [self_ dismissViewControllerAnimated:YES completion:nil];
        [self_->_navigator goToLocator:highlight.locator animated:NO completion:nil];
    };
    outline.onDeleteHighlight = ^(AppHighlight *highlight) {
        [AppLibrary.sharedLibrary removeHighlight:highlight];
        [weakSelf reloadHighlights];
    };
    [self presentSheet:outline];
}

- (void)showSearch:(id)sender {
    if (!_search) {
        _search = [[AppSearchViewController alloc] initWithPublication:_publication];
        __weak typeof(self) weakSelf = self;
        _search.onSelectResult = ^(RDLocator *locator) {
            typeof(self) self_ = weakSelf;
            [self_ dismissViewControllerAnimated:YES completion:nil];
            [self_ showSearchResult:locator];
        };
    }
    [self presentSheet:_search];
}

- (void)showSearchResult:(RDLocator *)locator {
    if ([_navigator conformsToProtocol:@protocol(RDDecorableNavigator)] && !_pdfNavigator) {
        RDDecoration *decoration = [[RDDecoration alloc] initWithIdentifier:@"search-result"
                                                                    locator:locator
                                                                      style:RDDecorationStyleUnderline
                                                                       tint:UIColor.systemOrangeColor
                                                                   userInfo:nil];
        [(id<RDDecorableNavigator>)_navigator applyDecorations:@[ decoration ] inGroup:AppSearchGroup];
    }
    [_navigator goToLocator:locator animated:NO completion:nil];
}

- (void)showSettings:(id)sender {
    __weak typeof(self) weakSelf = self;
    AppSettingsViewController *settings;
    if (_epubNavigator) {
        settings = [[AppSettingsViewController alloc] initWithEPUBPreferences:_epubNavigator.preferences onChange:^(RDEPUBPreferences *preferences) {
            typeof(self) self_ = weakSelf;
            AppLibrary.sharedLibrary.epubPreferences = preferences;
            [self_->_epubNavigator submitPreferences:preferences];
            [self_ applyTheme];
        }];
    } else {
        settings = [[AppSettingsViewController alloc] initWithPDFScroll:_pdfNavigator.configuration.scroll onChange:^(BOOL scroll) {
            typeof(self) self_ = weakSelf;
            AppLibrary.sharedLibrary.pdfScroll = scroll;
            RDPDFNavigatorConfiguration *configuration = [self_->_pdfNavigator.configuration copy];
            configuration.scroll = scroll;
            [self_->_pdfNavigator submitConfiguration:configuration];
        }];
    }
    [self presentSheet:settings];
}

#pragma mark - Highlights

- (void)reloadHighlights {
    if (![_navigator conformsToProtocol:@protocol(RDDecorableNavigator)]) {
        return;
    }
    NSMutableArray<RDDecoration *> *highlights = [NSMutableArray array];
    NSMutableArray<RDDecoration *> *comments = [NSMutableArray array];
    for (AppHighlight *highlight in [AppLibrary.sharedLibrary highlightsForBook:_book]) {
        if (highlight.note) {
            [comments addObject:[[RDDecoration alloc] initWithIdentifier:highlight.identifier locator:highlight.locator style:RDDecorationStyleUnderline tint:UIColor.systemOrangeColor userInfo:nil]];
        } else {
            [highlights addObject:[RDDecoration highlightWithIdentifier:highlight.identifier locator:highlight.locator tint:UIColor.systemYellowColor]];
        }
    }
    [(id<RDDecorableNavigator>)_navigator applyDecorations:highlights inGroup:AppHighlightsGroup];
    [(id<RDDecorableNavigator>)_navigator applyDecorations:comments inGroup:AppCommentsGroup];
}

- (AppHighlight *)highlightWithIdentifier:(NSString *)identifier {
    for (AppHighlight *highlight in [AppLibrary.sharedLibrary highlightsForBook:_book]) {
        if ([highlight.identifier isEqualToString:identifier]) {
            return highlight;
        }
    }
    return nil;
}

#pragma mark - RDNavigatorDelegate

- (void)navigator:(id<RDNavigator>)navigator locationDidChange:(RDLocator *)locator {
    [AppLibrary.sharedLibrary saveLocation:locator forBook:_book];
    [self updateProgress:locator];
}

- (void)navigator:(id<RDNavigator>)navigator didTapAtPoint:(CGPoint)point {
    [self setBarsHidden:!_barsHidden animated:YES];
}

- (void)navigator:(id<RDNavigator>)navigator didFailToLoadResourceAtHREF:(NSString *)href error:(NSError *)error {
    NSLog(@"[Example] Failed to load %@: %@", href, error);
}

- (void)navigator:(id<RDNavigator>)navigator presentExternalURL:(NSURL *)url {
    if ([url.scheme hasPrefix:@"http"] || [url.scheme isEqualToString:@"mailto"]) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)navigator:(id<RDNavigator>)navigator didPerformEditingAction:(RDEditingAction *)action selection:(RDSelection *)selection {
    NSString *text = selection.locator.text.highlight ?: @"";
    if ([action.identifier isEqualToString:AppCopyActionIdentifier]) {
        UIPasteboard.generalPasteboard.string = text;
        [self clearSelection];
    } else if ([action.identifier isEqualToString:AppHighlightActionIdentifier]) {
        [AppLibrary.sharedLibrary addHighlightWithLocator:selection.locator toBook:_book];
        [self clearSelection];
        [self reloadHighlights];
    } else if ([action.identifier isEqualToString:AppShareActionIdentifier]) {
        [self shareText:text fromRect:selection.frame];
    } else if ([action.identifier isEqualToString:AppCommentActionIdentifier]) {
        [self presentCommentEditorForSelection:selection];
    }
}

- (void)clearSelection {
    if ([_navigator conformsToProtocol:@protocol(RDSelectableNavigator)]) {
        [(id<RDSelectableNavigator>)_navigator clearSelection];
    }
}

- (CGRect)sourceRectForSelectionFrame:(CGRect)frame {
    if (CGRectIsEmpty(frame)) {
        return CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    return [_navigator.view convertRect:frame toView:self.view];
}

- (void)shareText:(NSString *)text fromRect:(CGRect)frame {
    if (text.length == 0) {
        return;
    }
    NSString *title = _publication.metadata.title;
    NSString *content = title.length > 0 ? [NSString stringWithFormat:@"「%@」\n——《%@》", text, title] : text;
    UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[ content ] applicationActivities:nil];
    __weak typeof(self) weakSelf = self;
    activity.completionWithItemsHandler = ^(UIActivityType activityType, BOOL completed, NSArray *returnedItems, NSError *error) {
        if (completed) {
            [weakSelf clearSelection];
        }
    };
    activity.popoverPresentationController.sourceView = self.view;
    activity.popoverPresentationController.sourceRect = [self sourceRectForSelectionFrame:frame];
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)presentCommentEditorForSelection:(RDSelection *)selection {
    if (!_epubNavigator) {
        // PDF 没有正文 DOM，保留原有选区评论行为。
        [self presentCommentEditorForParagraph:selection];
        return;
    }
    RDEPUBNavigatorViewController *navigator = _epubNavigator;
    NSUInteger chapter = navigator.currentReadingOrderIndex;
    __weak typeof(self) weakSelf = self;
    [YiWebTextHandle paragraphSelectionForSelection:selection evaluator:^(NSString *script, YiWebTextEvaluationCompletion callback) {
        if (navigator.currentReadingOrderIndex != chapter ||
            ![[RDHREF pathOfHREF:navigator.currentLocation.href] isEqualToString:[RDHREF pathOfHREF:selection.locator.href]]) {
            callback(nil, nil);
            return;
        }
        [navigator evaluateJavaScript:script completion:^(id result, NSError *error) {
            callback(navigator.currentReadingOrderIndex == chapter ? result : nil, error);
        }];
    } completion:^(RDSelection *paragraph, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_ || !self_.view.window) {
            return;
        }
        if (!paragraph) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法获取段落" message:error.localizedDescription ?: @"请重新选择正文后再试" preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleCancel handler:nil]];
            [self_ presentViewController:alert animated:YES completion:nil];
            return;
        }
        [self_ presentCommentEditorForParagraph:paragraph];
    }];
}

- (void)presentCommentEditorForParagraph:(RDSelection *)selection {
    NSString *text = selection.locator.text.highlight ?: @"";
    NSString *quote = [self quoteOfText:text];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"段评" message:[NSString stringWithFormat:@"「%@」", quote] preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"写下你对这段的想法";
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"发布" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        typeof(self) self_ = weakSelf;
        NSString *note = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!self_ || note.length == 0) {
            return;
        }
        [AppLibrary.sharedLibrary addHighlightWithLocator:selection.locator note:note toBook:self_->_book];
        [self_ clearSelection];
        [self_ reloadHighlights];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)navigator:(id<RDNavigator>)navigator didActivateDecoration:(RDDecoration *)decoration inGroup:(NSString *)group rect:(CGRect)rect {
    if (![group isEqualToString:AppHighlightsGroup] && ![group isEqualToString:AppCommentsGroup]) {
        return;
    }
    AppHighlight *highlight = [self highlightWithIdentifier:decoration.identifier];
    if (highlight) {
        [self presentHighlight:highlight fromRect:rect];
    }
}

- (void)navigator:(id<RDNavigator>)navigator didActivateParagraphBadgeWithDecorations:(NSArray<RDDecoration *> *)decorations inGroup:(NSString *)group rect:(CGRect)rect {
    if (![group isEqualToString:AppCommentsGroup]) {
        return;
    }
    NSMutableArray<AppHighlight *> *comments = [NSMutableArray array];
    for (RDDecoration *decoration in decorations) {
        AppHighlight *highlight = [self highlightWithIdentifier:decoration.identifier];
        if (highlight.note) {
            [comments addObject:highlight];
        }
    }
    NSLog(@"[Example] Paragraph badge tapped: %lu comment(s)", (unsigned long)comments.count);
    if (comments.count == 1) {
        [self presentHighlight:comments.firstObject fromRect:rect];
    } else if (comments.count > 1) {
        [self presentComments:comments fromRect:rect];
    }
}

/// Lists the comments of a paragraph; choosing one displays it.
- (void)presentComments:(NSArray<AppHighlight *> *)comments fromRect:(CGRect)rect {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (AppHighlight *comment in comments) {
        [lines addObject:[NSString stringWithFormat:@"「%@」\n%@", [self quoteOfText:comment.locator.text.highlight], comment.note]];
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"本段段评（%lu）", (unsigned long)comments.count]
                                                                   message:[lines componentsJoinedByString:@"\n\n"]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    for (AppHighlight *comment in comments) {
        NSString *title = comment.note.length > 16 ? [[comment.note substringToIndex:16] stringByAppendingString:@"…"] : comment.note;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf presentHighlight:comment fromRect:rect];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectIsEmpty(rect) ? CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1) : rect;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (NSString *)quoteOfText:(NSString *)text {
    text = text ?: @"";
    return text.length > 60 ? [[text substringToIndex:60] stringByAppendingString:@"…"] : text;
}

- (void)presentHighlight:(AppHighlight *)highlight fromRect:(CGRect)rect {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:highlight.note ? @"段评" : nil
                                                                   message:highlight.note ? [NSString stringWithFormat:@"「%@」\n\n%@", highlight.locator.text.highlight ?: @"", highlight.note] : highlight.locator.text.highlight
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"复制" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIPasteboard.generalPasteboard.string = highlight.locator.text.highlight;
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:highlight.note ? @"删除段评" : @"删除高亮" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [AppLibrary.sharedLibrary removeHighlight:highlight];
        [weakSelf reloadHighlights];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectIsEmpty(rect) ? CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1) : rect;
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
