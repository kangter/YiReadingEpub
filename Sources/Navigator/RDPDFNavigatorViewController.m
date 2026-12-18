//
//  RDPDFNavigatorViewController.m
//  ReadiumOC
//

#import "RDPDFNavigatorViewController.h"
#import <PDFKit/PDFKit.h>

#pragma mark - PDF view

/// Selectors of the legacy UIMenuController items, one per custom editing action.
static NSArray<NSString *> *RDPDFLegacyEditingSelectors(void) {
    return @[ @"rd_editingAction0:", @"rd_editingAction1:", @"rd_editingAction2:", @"rd_editingAction3:", @"rd_editingAction4:" ];
}

/// PDF view adding the custom editing actions to the text selection menu.
@interface RDPDFView : PDFView
@property (nonatomic, copy) NSArray<RDEditingAction *> *editingActions;
/// When NO, the system items (Copy, Look Up, Share...) are removed from the menu.
@property (nonatomic) BOOL showsSystemEditingActions;
@property (nonatomic, copy, nullable) void (^onEditingAction)(RDEditingAction *action);
@end

@implementation RDPDFView

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(rd_performEditingAction:)) {
        return self.editingActions.count > 0 && self.currentSelection.string.length > 0;
    }
    NSUInteger index = [RDPDFLegacyEditingSelectors() indexOfObject:NSStringFromSelector(action)];
    if (index != NSNotFound) {
        return index < self.editingActions.count && self.currentSelection.string.length > 0;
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
        UIMenu *menu = [UIMenu menuWithTitle:@"" image:nil identifier:@"org.readium.oc.pdf-editing-actions" options:UIMenuOptionsDisplayInline children:commands];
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

- (NSArray<UIMenuItem *> *)legacyMenuItems {
    NSArray<NSString *> *selectors = RDPDFLegacyEditingSelectors();
    NSMutableArray<UIMenuItem *> *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN(selectors.count, self.editingActions.count); i++) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:self.editingActions[i].title action:NSSelectorFromString(selectors[i])]];
    }
    return items;
}

@end

#pragma mark - Configuration

@implementation RDPDFNavigatorConfiguration

+ (instancetype)defaultConfiguration {
    return [[self alloc] init];
}

- (instancetype)init {
    if ((self = [super init])) {
        _scroll = NO;
        _edgeTapNavigation = YES;
        _edgeTapAreaRatio = 0.22;
        _backgroundColor = UIColor.systemGray5Color;
        _editingActions = @[];
        _showsSystemEditingActions = YES;
    }
    return self;
}

- (id)copyWithZone:(NSZone *)zone {
    RDPDFNavigatorConfiguration *copy = [[RDPDFNavigatorConfiguration alloc] init];
    copy.scroll = _scroll;
    copy.edgeTapNavigation = _edgeTapNavigation;
    copy.edgeTapAreaRatio = _edgeTapAreaRatio;
    copy.backgroundColor = _backgroundColor;
    copy.editingActions = _editingActions;
    copy.showsSystemEditingActions = _showsSystemEditingActions;
    return copy;
}

@end

#pragma mark - Navigator

/// A table of contents entry resolved to a page number.
@interface RDPDFOutlineEntry : NSObject
@property (nonatomic, assign) NSUInteger page;
@property (nonatomic, copy) NSString *title;
@end

@implementation RDPDFOutlineEntry
@end

@interface RDPDFNavigatorViewController () <PDFViewDelegate, UIGestureRecognizerDelegate>
@end

@implementation RDPDFNavigatorViewController {
    RDPDFView *_pdfView;
    RDLink *_link;
    RDLocator *_pendingLocator;
    RDNavigatorCompletion _pendingCompletion;
    NSArray<RDPDFOutlineEntry *> *_outline;
    NSString *_lastLocationJSON;
    NSMutableDictionary<NSString *, NSArray<RDDecoration *> *> *_decorations;
    NSMutableDictionary<NSString *, NSArray<PDFAnnotation *> *> *_annotations;
    NSMapTable<PDFAnnotation *, RDDecoration *> *_decorationByAnnotation;
}

@synthesize publication = _publication;
@synthesize currentLocation = _currentLocation;
@synthesize delegate = _delegate;
@synthesize readingProgression = _readingProgression;

- (instancetype)initWithPublication:(RDPublication *)publication
                    initialLocation:(RDLocator *)initialLocation
                      configuration:(RDPDFNavigatorConfiguration *)configuration {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _publication = publication;
        _link = publication.readingOrder.firstObject;
        _pendingLocator = initialLocation;
        _configuration = [configuration ?: [RDPDFNavigatorConfiguration defaultConfiguration] copy];
        _decorations = [NSMutableDictionary dictionary];
        _annotations = [NSMutableDictionary dictionary];
        _decorationByAnnotation = [NSMapTable weakToStrongObjectsMapTable];
        RDReadingProgression progression = publication.metadata.effectiveReadingProgression;
        _readingProgression = progression == RDReadingProgressionRTL ? RDReadingProgressionRTL : RDReadingProgressionLTR;
        _outline = [self outlineFromLinks:publication.tableOfContents.rd_flattenedLinks];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (PDFView *)pdfView {
    return _pdfView;
}

- (PDFDocument *)document {
    return _pdfView.document;
}

#pragma mark - View lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = _configuration.backgroundColor;

    _pdfView = [[RDPDFView alloc] initWithFrame:self.view.bounds];
    _pdfView.delegate = self;
    _pdfView.backgroundColor = _configuration.backgroundColor;
    _pdfView.editingActions = _configuration.editingActions;
    _pdfView.showsSystemEditingActions = _configuration.showsSystemEditingActions;
    __weak typeof(self) weakSelf = self;
    _pdfView.onEditingAction = ^(RDEditingAction *action) {
        [weakSelf performEditingAction:action];
    };
    [self.view addSubview:_pdfView];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(didTap:)];
    tap.delegate = self;
    [_pdfView addGestureRecognizer:tap];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pageDidChange:) name:PDFViewPageChangedNotification object:_pdfView];
    [self openDocument];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect frame = CGRectIntegral(UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets));
    if (!CGRectEqualToRect(_pdfView.frame, frame)) {
        _pdfView.frame = frame;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (@available(iOS 16.0, *)) {
        // The edit menu is built by -[RDPDFView buildMenuWithBuilder:].
    } else {
        UIMenuController.sharedMenuController.menuItems = [_pdfView legacyMenuItems];
    }
}

- (void)openDocument {
    RDLink *link = _link;
    RDPublication *publication = _publication;
    if (!link) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        RDResource *resource = [publication resourceForLink:link];
        NSError *error = nil;
        PDFDocument *document = nil;
        if (resource.fileURL) {
            document = [[PDFDocument alloc] initWithURL:resource.fileURL];
        }
        if (!document) {
            NSData *data = [resource readWithError:&error];
            document = data ? [[PDFDocument alloc] initWithData:data] : nil;
        }
        [resource close];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf didOpenDocument:document error:error];
        });
    });
}

- (void)didOpenDocument:(PDFDocument *)document error:(NSError *)error {
    if (!document) {
        NSError *failure = error ?: RDMakeError(RDErrorParsing, @"The PDF document could not be opened");
        NSLog(@"[ReadiumOC] Failed to open %@: %@", _link.href, failure);
        if ([_delegate respondsToSelector:@selector(navigator:didFailToLoadResourceAtHREF:error:)]) {
            [_delegate navigator:self didFailToLoadResourceAtHREF:_link.href error:failure];
        }
        return;
    }
    _pdfView.document = document;
    [self applyDisplaySettings];
    for (NSString *group in _decorations.allKeys) {
        [self renderDecorationsInGroup:group];
    }
    RDLocator *locator = _pendingLocator;
    RDNavigatorCompletion completion = _pendingCompletion;
    _pendingLocator = nil;
    _pendingCompletion = nil;
    if (locator) {
        [self goToLocator:locator animated:NO completion:completion];
    } else {
        [self updateCurrentLocation];
        if (completion) {
            completion();
        }
    }
}

- (void)applyDisplaySettings {
    PDFPage *page = _pdfView.currentPage;
    _pdfView.displaysRTL = _readingProgression == RDReadingProgressionRTL;
    _pdfView.displaysPageBreaks = YES;
    if (_configuration.scroll) {
        [_pdfView usePageViewController:NO withViewOptions:nil];
        _pdfView.displayMode = kPDFDisplaySinglePageContinuous;
        _pdfView.displayDirection = kPDFDisplayDirectionVertical;
    } else {
        _pdfView.displayMode = kPDFDisplaySinglePage;
        _pdfView.displayDirection = kPDFDisplayDirectionHorizontal;
        [_pdfView usePageViewController:YES withViewOptions:nil];
    }
    _pdfView.autoScales = YES;
    if (page) {
        [_pdfView goToPage:page];
    }
}

- (void)submitConfiguration:(RDPDFNavigatorConfiguration *)configuration {
    _configuration = [configuration copy];
    if (!self.isViewLoaded) {
        return;
    }
    self.view.backgroundColor = _configuration.backgroundColor;
    _pdfView.backgroundColor = _configuration.backgroundColor;
    _pdfView.editingActions = _configuration.editingActions;
    _pdfView.showsSystemEditingActions = _configuration.showsSystemEditingActions;
    if (_pdfView.document) {
        [self applyDisplaySettings];
    }
}

#pragma mark - Locations

- (NSArray<RDPDFOutlineEntry *> *)outlineFromLinks:(NSArray<RDLink *> *)links {
    NSMutableArray<RDPDFOutlineEntry *> *entries = [NSMutableArray array];
    for (RDLink *link in links) {
        NSUInteger page = [self pageNumberFromFragment:link.fragment];
        if (page > 0 && link.title.length > 0) {
            RDPDFOutlineEntry *entry = [[RDPDFOutlineEntry alloc] init];
            entry.page = page;
            entry.title = link.title;
            [entries addObject:entry];
        }
    }
    [entries sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(RDPDFOutlineEntry *a, RDPDFOutlineEntry *b) {
        return a.page < b.page ? NSOrderedAscending : (a.page > b.page ? NSOrderedDescending : NSOrderedSame);
    }];
    return entries;
}

/// Page number (1-based) from a `page=N` fragment, or 0.
- (NSUInteger)pageNumberFromFragment:(NSString *)fragment {
    if (![fragment hasPrefix:@"page="]) {
        return 0;
    }
    NSInteger page = [fragment substringFromIndex:5].integerValue;
    return page > 0 ? (NSUInteger)page : 0;
}

- (NSString *)titleForPageNumber:(NSUInteger)page {
    NSString *title = nil;
    for (RDPDFOutlineEntry *entry in _outline) {
        if (entry.page > page) {
            break;
        }
        title = entry.title;
    }
    return title ?: _publication.metadata.title;
}

/// Page index (0-based) targeted by a locator.
- (NSUInteger)pageIndexForLocator:(RDLocator *)locator {
    NSUInteger count = _pdfView.document.pageCount;
    if (count == 0) {
        return 0;
    }
    NSMutableArray<NSString *> *fragments = [locator.locations.fragments mutableCopy] ?: [NSMutableArray array];
    NSString *hrefFragment = [RDHREF fragmentOfHREF:locator.href];
    if (hrefFragment) {
        [fragments addObject:hrefFragment];
    }
    for (NSString *fragment in fragments) {
        NSUInteger page = [self pageNumberFromFragment:fragment];
        if (page > 0) {
            return MIN(page, count) - 1;
        }
    }
    NSNumber *position = locator.locations.position;
    if (position.integerValue > 0) {
        return MIN((NSUInteger)position.integerValue, count) - 1;
    }
    NSNumber *progression = locator.locations.progression ?: locator.locations.totalProgression;
    if (progression) {
        double value = MAX(0, MIN(1, progression.doubleValue));
        return MIN((NSUInteger)floor(value * count), count - 1);
    }
    return 0;
}

- (RDLocator *)locatorForPageIndex:(NSUInteger)index text:(RDLocatorText *)text {
    NSUInteger count = MAX(_pdfView.document.pageCount, 1);
    double progression = (double)index / (double)count;
    RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@(progression)
                                                                totalProgression:@(progression)
                                                                        position:@(index + 1)];
    locations.fragments = @[ [NSString stringWithFormat:@"page=%lu", (unsigned long)(index + 1)] ];
    return [[RDLocator alloc] initWithHREF:_link.href
                                      type:_link.type ?: RDMediaType.PDF.string
                                     title:[self titleForPageNumber:index + 1]
                                 locations:locations
                                      text:text];
}

- (void)pageDidChange:(NSNotification *)notification {
    [self updateCurrentLocation];
}

- (void)updateCurrentLocation {
    PDFPage *page = _pdfView.currentPage;
    PDFDocument *document = _pdfView.document;
    if (!page || !document) {
        return;
    }
    RDLocator *locator = [self locatorForPageIndex:[document indexForPage:page] text:nil];
    _currentLocation = locator;
    NSString *json = locator.JSONString;
    if (json && ![json isEqualToString:_lastLocationJSON]) {
        _lastLocationJSON = json;
        if ([_delegate respondsToSelector:@selector(navigator:locationDidChange:)]) {
            [_delegate navigator:self locationDidChange:locator];
        }
    }
}

/// Finds the text of a locator on a page, using its context to disambiguate.
- (PDFSelection *)selectionForText:(RDLocatorText *)text onPage:(PDFPage *)page {
    NSString *highlight = text.highlight;
    NSString *content = page.string;
    if (highlight.length == 0 || content.length == 0) {
        return nil;
    }
    NSRange range = NSMakeRange(NSNotFound, 0);
    NSString *before = text.before;
    if (before.length > 0) {
        NSString *suffix = before.length > 16 ? [before substringFromIndex:before.length - 16] : before;
        NSRange match = [content rangeOfString:[suffix stringByAppendingString:highlight]];
        if (match.location != NSNotFound) {
            range = NSMakeRange(match.location + suffix.length, highlight.length);
        }
    }
    if (range.location == NSNotFound) {
        range = [content rangeOfString:highlight];
    }
    if (range.location == NSNotFound) {
        range = [content rangeOfString:highlight options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch];
    }
    if (range.location == NSNotFound) {
        return nil;
    }
    return [page selectionForRange:range];
}

#pragma mark - RDNavigator

- (BOOL)goToLocator:(RDLocator *)locator animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (_link && ![[RDHREF pathOfHREF:locator.href] isEqualToString:[RDHREF pathOfHREF:_link.href]]) {
        return NO;
    }
    PDFDocument *document = _pdfView.document;
    if (!document) {
        _pendingLocator = locator;
        _pendingCompletion = [completion copy];
        return YES;
    }
    PDFPage *page = [document pageAtIndex:[self pageIndexForLocator:locator]];
    if (!page) {
        return NO;
    }
    PDFSelection *selection = locator.text.highlight.length > 0 ? [self selectionForText:locator.text onPage:page] : nil;
    if (selection) {
        selection.color = [UIColor.systemYellowColor colorWithAlphaComponent:0.5];
        _pdfView.highlightedSelections = @[ selection ];
        [_pdfView goToPage:page];
        if (_configuration.scroll) {
            [_pdfView goToSelection:selection];
        }
    } else {
        _pdfView.highlightedSelections = nil;
        [_pdfView goToPage:page];
    }
    [self updateCurrentLocation];
    if (completion) {
        completion();
    }
    return YES;
}

- (BOOL)goToLink:(RDLink *)link animated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    RDLocator *locator = [_publication locatorFromLink:link];
    if (!locator) {
        RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:nil totalProgression:nil position:nil];
        if (link.fragment.length > 0) {
            locations.fragments = @[ link.fragment ];
        }
        locator = [[RDLocator alloc] initWithHREF:link.hrefWithoutFragment type:link.type ?: RDMediaType.PDF.string title:link.title locations:locations text:nil];
    }
    return [self goToLocator:locator animated:animated completion:completion];
}

- (BOOL)goForwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (!_pdfView.canGoToNextPage) {
        return NO;
    }
    _pdfView.highlightedSelections = nil;
    [_pdfView goToNextPage:nil];
    if (completion) {
        completion();
    }
    return YES;
}

- (BOOL)goBackwardAnimated:(BOOL)animated completion:(RDNavigatorCompletion)completion {
    if (!_pdfView.canGoToPreviousPage) {
        return NO;
    }
    _pdfView.highlightedSelections = nil;
    [_pdfView goToPreviousPage:nil];
    if (completion) {
        completion();
    }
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

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)didTap:(UITapGestureRecognizer *)recognizer {
    CGPoint pdfPoint = [recognizer locationInView:_pdfView];
    PDFPage *page = [_pdfView pageForPoint:pdfPoint nearest:NO];
    if (page) {
        PDFAnnotation *annotation = [page annotationAtPoint:[_pdfView convertPoint:pdfPoint toPage:page]];
        RDDecoration *decoration = annotation ? [_decorationByAnnotation objectForKey:annotation] : nil;
        if (decoration) {
            for (NSString *group in _decorations) {
                if ([_decorations[group] containsObject:decoration]) {
                    if ([_delegate respondsToSelector:@selector(navigator:didActivateDecoration:inGroup:rect:)]) {
                        CGRect rect = [_pdfView convertRect:[_pdfView convertRect:annotation.bounds fromPage:page] toView:self.view];
                        [_delegate navigator:self didActivateDecoration:decoration inGroup:group rect:rect];
                    }
                    return;
                }
            }
        }
    }
    _pdfView.highlightedSelections = nil;

    CGPoint point = [recognizer locationInView:self.view];
    if (!_configuration.scroll && _configuration.edgeTapNavigation) {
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

#pragma mark - PDFViewDelegate

- (void)PDFViewWillClickOnLink:(PDFView *)sender withURL:(NSURL *)url {
    if ([_delegate respondsToSelector:@selector(navigator:presentExternalURL:)]) {
        [_delegate navigator:self presentExternalURL:url];
    }
}

#pragma mark - Selection

- (void)currentSelectionWithCompletion:(void (^)(RDSelection *))completion {
    PDFSelection *selection = _pdfView.currentSelection;
    PDFPage *page = selection.pages.firstObject;
    NSString *string = [selection.string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!page || string.length == 0) {
        completion(nil);
        return;
    }
    NSString *content = page.string ?: @"";
    NSString *before = nil;
    NSString *after = nil;
    NSRange range = [content rangeOfString:string];
    if (range.location != NSNotFound) {
        NSUInteger start = range.location > 32 ? range.location - 32 : 0;
        NSUInteger end = MIN(content.length, NSMaxRange(range) + 32);
        before = [content substringWithRange:[content rangeOfComposedCharacterSequencesForRange:NSMakeRange(start, range.location - start)]];
        after = [content substringWithRange:[content rangeOfComposedCharacterSequencesForRange:NSMakeRange(NSMaxRange(range), end - NSMaxRange(range))]];
    }
    RDLocatorText *text = [RDLocatorText textWithBefore:before highlight:string after:after];
    RDLocator *locator = [self locatorForPageIndex:[_pdfView.document indexForPage:page] text:text];
    CGRect frame = [_pdfView convertRect:[_pdfView convertRect:[selection boundsForPage:page] fromPage:page] toView:self.view];
    completion([[RDSelection alloc] initWithLocator:locator frame:frame]);
}

- (void)clearSelection {
    [_pdfView clearSelection];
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
    if (_pdfView.document) {
        [self renderDecorationsInGroup:group];
    }
}

- (void)renderDecorationsInGroup:(NSString *)group {
    for (PDFAnnotation *annotation in _annotations[group]) {
        [annotation.page removeAnnotation:annotation];
        [_decorationByAnnotation removeObjectForKey:annotation];
    }
    PDFDocument *document = _pdfView.document;
    NSMutableArray<PDFAnnotation *> *annotations = [NSMutableArray array];
    for (RDDecoration *decoration in _decorations[group]) {
        PDFPage *page = [document pageAtIndex:[self pageIndexForLocator:decoration.locator]];
        PDFSelection *selection = page ? [self selectionForText:decoration.locator.text onPage:page] : nil;
        if (!selection) {
            continue;
        }
        BOOL underline = decoration.style == RDDecorationStyleUnderline;
        CGFloat alpha = 1;
        [decoration.tint getRed:NULL green:NULL blue:NULL alpha:&alpha];
        UIColor *color = (!underline && alpha >= 0.99) ? [decoration.tint colorWithAlphaComponent:0.4] : decoration.tint;
        for (PDFSelection *line in selection.selectionsByLine) {
            CGRect bounds = [line boundsForPage:page];
            if (CGRectIsEmpty(bounds)) {
                continue;
            }
            PDFAnnotation *annotation = [[PDFAnnotation alloc] initWithBounds:bounds
                                                                      forType:underline ? PDFAnnotationSubtypeUnderline : PDFAnnotationSubtypeHighlight
                                                               withProperties:nil];
            annotation.color = color;
            [page addAnnotation:annotation];
            [_decorationByAnnotation setObject:decoration forKey:annotation];
            [annotations addObject:annotation];
        }
    }
    _annotations[group] = annotations;
}

@end
