//
//  AppCurlPOCViewController.m
//  ReadiumOCExample
//

#import "AppCurlPOCViewController.h"

#if DEBUG

#import "AppOutlineViewController.h"
#import "AppSearchViewController.h"
#import "AppSettingsViewController.h"
#import "YiWebTextHandle.h"
#import <WebKit/WebKit.h>
#import <mach/mach.h>


static NSString *const AppPOCCommentsGroup = @"comments";
static NSString *const AppPOCSearchGroup = @"search";
static NSString *const AppPOCCopyAction = @"copy";
static NSString *const AppPOCHighlightAction = @"highlight";
static NSString *const AppPOCShareAction = @"share";
static NSString *const AppPOCCommentAction = @"comment";
static NSString *const AppPOCHighlightsGroup = @"highlights";
static NSString *const AppPOCMessageName = @"readium";
static const NSInteger AppPOCLastPage = NSIntegerMax;
/// Width of the edge areas turning the pages on tap, as RDEPUBNavigatorConfiguration.edgeTapAreaRatio.
static const CGFloat AppPOCEdgeTapAreaRatio = 0.22;
/// Height of the status bar of the devices without a sensor housing.
static const CGFloat AppPOCStatusBarHeight = 20;
/// Top margin of the paginated content, `--rd-margin-v` of readium-navigator.css (default margins).
static const CGFloat AppPOCContentTopMargin = 24;

/// The prototype positions the web views itself: blocks the resize relayout of readium-navigator.js,
/// which would scroll back to its last progression and race with the positioning after a rotation.
static NSString *const AppPOCEarlyScript = @"window.addEventListener('resize', function (event) { event.stopImmediatePropagation(); }, true);";

static NSString *const AppPOCScript = @
"(function () {\n"
"  if (window.__poc) { return; }\n"
"  function scroller() { return document.scrollingElement || document.documentElement; }\n"
"  function width() { return window.innerWidth; }\n"
"  function post(m) { try { window.webkit.messageHandlers.readium.postMessage(m); } catch (e) {} }\n"
"  function pageCount() { return Math.max(1, Math.round(scroller().scrollWidth / width())); }\n"
"  function textModel() {\n"
"    var nodes = [], offsets = [], total = 0;\n"
"    if (!document.body) { return { nodes: nodes, offsets: offsets, total: 0 }; }\n"
"    (function collect(parent) {\n"
"      for (var n = parent.firstChild; n; n = n.nextSibling) {\n"
"        if (n.nodeType === 3) { if (n.data.length) { nodes.push(n); offsets.push(total); total += n.data.length; } continue; }\n"
"        if (n.nodeType !== 1) { continue; }\n"
"        var name = n.nodeName.toLowerCase();\n"
"        if (/^(img|svg|video|canvas|iframe|object)$/.test(name)) { nodes.push(n); offsets.push(total); total += 1; }\n"
"        else if (name !== 'script' && name !== 'style') { collect(n); }\n"
"      }\n"
"    })(document.body);\n"
"    return { nodes: nodes, offsets: offsets, total: total };\n"
"  }\n"
"  function length(node) { return node.nodeType === 3 ? node.data.length : 1; }\n"
"  function pageAt(model, offset, range) {\n"
"    if (!model.nodes.length) { return -1; }\n"
"    var lo = 0, hi = model.nodes.length - 1;\n"
"    while (lo < hi) { var mid = (lo + hi + 1) >> 1; if (model.offsets[mid] <= offset) { lo = mid; } else { hi = mid - 1; } }\n"
"    var w = width(), sl = Math.abs(scroller().scrollLeft);\n"
"    for (var i = lo, o = offset - model.offsets[lo]; i < model.nodes.length; i++, o = 0) {\n"
"      var node = model.nodes[i], rects;\n"
"      for (; o < length(node); o++) {\n"
"        if (node.nodeType === 3) {\n"
"          if (/\\s/.test(node.data[o])) { continue; }\n"
"          range.setStart(node, o); range.setEnd(node, o + 1);\n"
"          rects = range.getClientRects();\n"
"        } else {\n"
"          rects = node.getClientRects();\n"
"        }\n"
"        if (rects.length && (rects[0].width > 0 || rects[0].height > 0)) { return Math.floor((rects[0].left + sl + 1) / w); }\n"
"      }\n"
"    }\n"
"    return -1;\n"
"  }\n"
"  function pageStarts() {\n"
"    var model = textModel(), count = pageCount(), starts = [0], range = document.createRange();\n"
"    for (var p = 1; p < count; p++) {\n"
"      var lo = starts[p - 1], hi = model.total;\n"
"      while (lo < hi) { var mid = (lo + hi) >> 1, pg = pageAt(model, mid, range); if (pg === -1 || pg >= p) { hi = mid; } else { lo = mid + 1; } }\n"
"      starts.push(lo);\n"
"    }\n"
"    return starts.join(',');\n"
"  }\n"
"  function startOf(model, range, p) {\n"
"    var lo = 0, hi = model.total;\n"
"    if (p <= 0) { return 0; }\n"
"    while (lo < hi) { var mid = (lo + hi) >> 1, pg = pageAt(model, mid, range); if (pg === -1 || pg >= p) { hi = mid; } else { lo = mid + 1; } }\n"
"    return lo;\n"
"  }\n"
"  function firstOffset(p) {\n"
"    var model = textModel();\n"
"    if (!model.total) { return -1; }\n"
"    var o = startOf(model, document.createRange(), p);\n"
"    return o < model.total ? o : -1;\n"
"  }\n"
"  function boundary(model, o) {\n"
"    if (!model.nodes.length) { return null; }\n"
"    var i = model.nodes.length - 1, n;\n"
"    if (o < model.total) {\n"
"      var lo = 0, hi = i;\n"
"      while (lo < hi) { var mid = (lo + hi + 1) >> 1; if (model.offsets[mid] <= o) { lo = mid; } else { hi = mid - 1; } }\n"
"      n = model.nodes[lo];\n"
"      return n.nodeType === 3 ? [n, o - model.offsets[lo]] : [n.parentNode, Array.prototype.indexOf.call(n.parentNode.childNodes, n)];\n"
"    }\n"
"    n = model.nodes[i];\n"
"    return n.nodeType === 3 ? [n, n.data.length] : [n.parentNode, Array.prototype.indexOf.call(n.parentNode.childNodes, n) + 1];\n"
"  }\n"
"  function outsidePage(range) {\n"
"    var rects = range.getClientRects(), w = width();\n"
"    for (var i = 0; i < rects.length; i++) {\n"
"      var r = rects[i];\n"
"      if ((r.width > 0 || r.height > 0) && (r.left >= w - 1 || r.right <= 1)) { return true; }\n"
"    }\n"
"    return false;\n"
"  }\n"
"  // The selection stays on the visible page: a handle dragged beyond the page would select the\n"
"  // text of the next (or previous) columns.\n"
"  function clampSelection(s) {\n"
"    var range = s.getRangeAt(0);\n"
"    if (!outsidePage(range)) { return; }\n"
"    var model = textModel(), r = document.createRange(), p = window.__poc.visiblePage();\n"
"    var a = boundary(model, startOf(model, r, p)), b = boundary(model, startOf(model, r, p + 1));\n"
"    if (!a || !b) { return; }\n"
"    var page = document.createRange();\n"
"    page.setStart(a[0], a[1]); page.setEnd(b[0], b[1]);\n"
"    var start = range.compareBoundaryPoints(Range.START_TO_START, page) < 0 ? a : [range.startContainer, range.startOffset];\n"
"    var end = range.compareBoundaryPoints(Range.END_TO_END, page) > 0 ? b : [range.endContainer, range.endOffset];\n"
"    var kept = document.createRange();\n"
"    kept.setStart(start[0], start[1]); kept.setEnd(end[0], end[1]);\n"
"    if (kept.collapsed) { return; }\n"
"    if (s.anchorNode === range.endContainer && s.anchorOffset === range.endOffset) { s.setBaseAndExtent(end[0], end[1], start[0], start[1]); }\n"
"    else { s.setBaseAndExtent(start[0], start[1], end[0], end[1]); }\n"
"  }\n"
"  function pageOfOffset(o) {\n"
"    var model = textModel();\n"
"    if (o < 0 || o >= model.total) { return -1; }\n"
"    return pageAt(model, o, document.createRange());\n"
"  }\n"
"  function pageOfNode(e) {\n"
"    // Not rendered (e.g. a hidden footnote): the closest preceding rendered element.\n"
"    while (e && e !== document.body && !e.getClientRects().length) { e = e.previousElementSibling || e.parentElement; }\n"
"    if (!e || e === document.body) { return 0; }\n"
"    var r = e.getClientRects()[0];\n"
"    return Math.max(0, Math.floor((r.left + Math.abs(scroller().scrollLeft) + 1) / width()));\n"
"  }\n"
"  function pageOfElement(id) {\n"
"    var e = document.getElementById(id);\n"
"    return e ? pageOfNode(e) : -1;\n"
"  }\n"
"  function pageOfDecoration(id) {\n"
"    var all = document.querySelectorAll('.rd-decoration');\n"
"    for (var i = 0; i < all.length; i++) { if (all[i].getAttribute('data-rd-id') === id) { return pageOfNode(all[i]); } }\n"
"    return -1;\n"
"  }\n"
"  function images() {\n"
"    var all = document.images, done = 0;\n"
"    for (var i = 0; i < all.length; i++) { if (all[i].complete) { done++; } }\n"
"    return done + '/' + all.length;\n"
"  }\n"
"  window.__poc = {\n"
"    token: Math.random().toString(36).slice(2, 10),\n"
"    visiblePage: function () { return Math.round(Math.abs(scroller().scrollLeft) / width()); },\n"
"    goToPage: function (p) { var s = scroller(); s.scrollLeft = p * width(); heldLeft = s.scrollLeft; return Math.round(Math.abs(s.scrollLeft) / width()); },\n"
"    firstOffset: firstOffset,\n"
"    pageOfOffset: pageOfOffset,\n"
"    pageOfElement: pageOfElement,\n"
"    pageOfDecoration: pageOfDecoration,\n"
"    // readium.setPreferences scrolls back to its last progression on the next frame: the web\n"
"    // view is positioned by the prototype, after the new pagination is measured.\n"
"    setPreferences: function (p) {\n"
"      var raf = window.requestAnimationFrame;\n"
"      window.requestAnimationFrame = function () { return 0; };\n"
"      try { readium.setPreferences(p); } finally { window.requestAnimationFrame = raf; }\n"
"      return true;\n"
"    },\n"
"    layout: function () { return JSON.stringify({ width: width(), pageCount: pageCount() }); },\n"
"    state: function () {\n"
"      return JSON.stringify({ token: window.__poc.token, visible: window.__poc.visiblePage(), pageCount: pageCount(),\n"
"        width: width(), scrollWidth: scroller().scrollWidth, images: images(), starts: pageStarts() });\n"
"    }\n"
"  };\n"
"  var lastWidth = -1;\n"
"  setInterval(function () {\n"
"    var sw = scroller().scrollWidth;\n"
"    if (lastWidth !== -1 && sw !== lastWidth) { post({ type: 'pocLayout', scrollWidth: sw, pageCount: pageCount() }); }\n"
"    lastWidth = sw;\n"
"  }, 300);\n"
"  // Links of the content (e.g. a contents page): handled natively, the web view stays on its\n"
"  // chapter. Footnote references are already taken by readium-navigator.js.\n"
"  document.addEventListener('click', function (event) {\n"
"    var a = event.defaultPrevented || !event.target.closest ? null : event.target.closest('a[href]');\n"
"    if (!a || typeof a.href !== 'string') { return; }\n"
"    event.preventDefault();\n"
"    post({ type: 'pocLink', href: a.href });\n"
"  });\n"
"  // While text is selected the page does not move: the selection autoscroll (a handle dragged\n"
"  // to the edge) would slide the next columns in.\n"
"  var selecting = false, heldLeft = null;\n"
"  window.addEventListener('scroll', function () {\n"
"    var s = scroller();\n"
"    if (selecting && heldLeft !== null && s.scrollLeft !== heldLeft) { s.scrollLeft = heldLeft; }\n"
"  }, true);\n"
"  document.addEventListener('selectionchange', function () {\n"
"    var s = window.getSelection(), active = !!(s && !s.isCollapsed && s.rangeCount);\n"
"    if (active) {\n"
"      if (heldLeft === null) { heldLeft = Math.round(scroller().scrollLeft / width()) * width(); }\n"
"      clampSelection(s);\n"
"    }\n"
"    if (active !== selecting) { selecting = active; post({ type: 'pocSelection', active: active }); }\n"
"  });\n"
"})();\n";

static NSIndexPath *AppPOCPage(NSInteger chapter, NSInteger item) {
    return [NSIndexPath indexPathForItem:item inSection:chapter];
}

static NSString *AppPOCDescribe(NSIndexPath *page) {
    if (!page) {
        return @"-";
    }
    if (page.item == AppPOCLastPage) {
        return [NSString stringWithFormat:@"%ld:last", (long)page.section];
    }
    return [NSString stringWithFormat:@"%ld:%ld", (long)page.section, (long)page.item];
}

static double AppPOCFootprintMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) {
        return -1;
    }
    return info.phys_footprint / 1048576.0;
}

/// WebKit 强持有消息处理器，代理只弱引用阅读器。
@interface AppPOCWeakHandler : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> target;
@end

@implementation AppPOCWeakHandler

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:userContentController didReceiveScriptMessage:message];
}

@end

/// Selectors of the legacy UIMenuController items, one per custom editing action.
static NSArray<NSString *> *AppPOCLegacyEditingSelectors(void) {
    return @[ @"poc_editingAction0:", @"poc_editingAction1:", @"poc_editingAction2:", @"poc_editingAction3:", @"poc_editingAction4:" ];
}

static NSArray<UIMenuItem *> *AppPOCLegacyMenuItems(NSArray<RDEditingAction *> *actions) {
    NSArray<NSString *> *selectors = AppPOCLegacyEditingSelectors();
    NSMutableArray<UIMenuItem *> *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < MIN(selectors.count, actions.count); i++) {
        [items addObject:[[UIMenuItem alloc] initWithTitle:actions[i].title action:NSSelectorFromString(selectors[i])]];
    }
    return items;
}

@interface AppPOCWebView : WKWebView
@property (nonatomic, copy) NSArray<RDEditingAction *> *editingActions;
/// When NO, the system items (Copy, Look Up, Translate, Share...) are removed from the menu.
@property (nonatomic) BOOL showsSystemEditingActions;
@property (nonatomic, copy, nullable) void (^onEditingAction)(AppPOCWebView *webView, RDEditingAction *action);
@property (nonatomic) NSUInteger slot;
/// Chapter loaded (or being loaded), -1 if none.
@property (nonatomic) NSInteger chapter;
/// Page the web view is assigned to, nil when idle.
@property (nonatomic, nullable) NSIndexPath *page;
/// The document of `chapter` is loaded (its `ready` message was received).
@property (nonatomic) BOOL documentReady;
/// The document is loaded and paginated at the current page size.
@property (nonatomic) BOOL loaded;
@property (nonatomic) BOOL positioned;
@property (nonatomic) NSUInteger requestedLoads;
@property (nonatomic) NSUInteger loadStarts;
@property (nonatomic) NSUInteger serial;
@property (nonatomic) CFTimeInterval loadStartedAt;
@property (nonatomic, copy, nullable) NSString *token;
@end

@implementation AppPOCWebView

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(poc_performEditingAction:)) {
        return self.editingActions.count > 0;
    }
    NSUInteger index = [AppPOCLegacyEditingSelectors() indexOfObject:NSStringFromSelector(action)];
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
            [commands addObject:[UICommand commandWithTitle:action.title image:nil action:@selector(poc_performEditingAction:) propertyList:action.identifier]];
        }
        UIMenu *menu = [UIMenu menuWithTitle:@"" image:nil identifier:@"org.readium.oc.example.curl.editing-actions" options:UIMenuOptionsDisplayInline children:commands];
        [builder insertChildMenu:menu atStartOfMenuForIdentifier:UIMenuRoot];
    }
}

- (void)poc_performEditingAction:(UICommand *)command {
    for (RDEditingAction *action in self.editingActions) {
        if ([action.identifier isEqual:command.propertyList]) {
            [self triggerAction:action];
            return;
        }
    }
}

- (void)poc_editingAction0:(id)sender {
    [self triggerActionAtIndex:0];
}

- (void)poc_editingAction1:(id)sender {
    [self triggerActionAtIndex:1];
}

- (void)poc_editingAction2:(id)sender {
    [self triggerActionAtIndex:2];
}

- (void)poc_editingAction3:(id)sender {
    [self triggerActionAtIndex:3];
}

- (void)poc_editingAction4:(id)sender {
    [self triggerActionAtIndex:4];
}

- (void)triggerActionAtIndex:(NSUInteger)index {
    if (index < self.editingActions.count) {
        [self triggerAction:self.editingActions[index]];
    }
}

- (void)triggerAction:(RDEditingAction *)action {
    if (self.onEditingAction) {
        self.onEditingAction(self, action);
    }
}

@end

@class AppPOCPageController;
@interface AppCurlPOCViewController () <UIPageViewControllerDataSource, UIPageViewControllerDelegate, WKNavigationDelegate, WKScriptMessageHandler>
@property (nonatomic, readonly) UIColor *pageBackgroundColor;
@property (nonatomic, readonly) BOOL showsDebugOverlay;
- (void)pageControllerWillAppear:(AppPOCPageController *)controller;
- (void)pageControllerDidDisappear:(AppPOCPageController *)controller;
@end

@interface AppPOCPageController : UIViewController
@property (nonatomic) NSIndexPath *page;
@property (nonatomic, weak, nullable) AppPOCWebView *webView;
@property (nonatomic, weak, nullable) AppCurlPOCViewController * owner;
@property (nonatomic, copy) NSString *badge;
- (instancetype)initWithPage:(NSIndexPath *)page owner:(AppCurlPOCViewController *)owner;
- (void)hostWebView:(nullable AppPOCWebView *)webView;
@end

@implementation AppPOCPageController {
    UILabel *_badgeLabel;
}

- (instancetype)initWithPage:(NSIndexPath *)page owner:(AppCurlPOCViewController *)owner {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _page = page;
        _owner = owner;
        _badge = @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = _owner.pageBackgroundColor ?: UIColor.whiteColor;
    _badgeLabel = [[UILabel alloc] init];
    _badgeLabel.font = [UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightRegular];
    _badgeLabel.textColor = UIColor.systemRedColor;
    _badgeLabel.text = _badge;
    _badgeLabel.hidden = !_owner.showsDebugOverlay;
    [self.view addSubview:_badgeLabel];
    if (_webView) {
        [self hostWebView:_webView];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [_badgeLabel sizeToFit];
    CGSize size = self.view.bounds.size;
    _badgeLabel.frame = CGRectMake(size.width - _badgeLabel.bounds.size.width - 4, size.height - _badgeLabel.bounds.size.height - 2, _badgeLabel.bounds.size.width, _badgeLabel.bounds.size.height);
}

- (void)setBadge:(NSString *)badge {
    _badge = [badge copy];
    _badgeLabel.text = _badge;
    [self.view setNeedsLayout];
}

- (void)hostWebView:(AppPOCWebView *)webView {
    _webView = webView;
    if (!webView || !self.isViewLoaded) {
        return;
    }
    CGRect frame = webView.frame;
    frame.origin = CGPointZero;
    webView.frame = frame;
    [self.view insertSubview:webView atIndex:0];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_owner pageControllerWillAppear:self];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_owner pageControllerDidDisappear:self];
}

@end

@implementation AppCurlPOCViewController {
    // 出版物与阅读配置
    AppBook *_book;
    RDPublication *_publication;
    /// Preferences of the web views, the ones of the library (always paginated).
    RDEPUBPreferences *_preferences;
    NSArray<RDEditingAction *> *_editingActions;
    BOOL _systemEditingActions;
    /// Decorations by group, sent to every web view of their chapter, as RDEPUBNavigatorViewController.
    NSMutableDictionary<NSString *, NSArray<RDDecoration *> *> *_decorations;
    /// 需要按段落显示计数气泡的装饰组。
    NSSet<NSString *> *_badgeGroups;

    // WebView 池与脚本
    NSUInteger _poolSize;
    NSMutableArray<AppPOCWebView *> *_pool;
    NSMutableArray<RDPublicationResourceHandler *> *_handlers;
    AppPOCWeakHandler *_messageHandler;
    NSString *_navigatorScript;

    // 页面容器与版心
    UIPageViewController *_pageController;
    UIView *_parking;
    UIView *_cover;
    CGRect _pageArea;
    CGSize _pageSize;
    /// Double page spreads are allowed: in landscape, portrait shows single pages.
    BOOL _spreads;
    /// Current layout shows double page spreads.
    BOOL _double;

    // Bars, as AppReaderViewController.
    UIVisualEffectView *_topBar;
    UIVisualEffectView *_bottomBar;
    UIButton *_backButton;
    UILabel *_titleLabel;
    UIStackView *_actions;
    UISlider *_slider;
    UILabel *_progressLabel;
    BOOL _barsHidden;
    /// Top safe area inset with the status bar shown, for the view size `_topInsetSize`.
    CGFloat _topInset;
    CGSize _topInsetSize;
    AppSearchViewController *_search;
    NSString *_lastLocationJSON;

    // 翻页、转屏与跳转状态
    NSMutableDictionary<NSNumber *, NSNumber *> *_pageCounts;
    NSHashTable<AppPOCPageController *> *_controllers;
    NSIndexPath *_current;
    BOOL _started;
    BOOL _turning;
    /// A gesture driven turn is animating (between willTransition and didFinishAnimating).
    BOOL _pageTransitioning;
    /// The view is changing size (rotation), from viewWillTransitionToSize to its completion.
    BOOL _sizeTransitioning;
    /// The device turned: the interface is about to rotate, no page turn may start until then.
    CFTimeInterval _rotationExpectedUntil;
    /// Completion of the programmatic turn of the current page view controller.
    void (^_turnCompletion)(BOOL turned);
    /// Page view controllers replaced by a relayout, kept alive while they may still be curling.
    NSMutableArray<UIPageViewController *> *_retiredPageControllers;
    BOOL _selecting;
    BOOL _backward;
    /// A table of contents jump is preparing or animating the destination spread.
    BOOL _jumping;
    CFTimeInterval _jumpStartedAt;

    // Relayout (rotation): every web view is resized and paginated again, the reading position is
    // kept with the text offset of the first character of the page shown before the first turn.
    BOOL _relayouting;
    NSUInteger _layoutGeneration;
    CFTimeInterval _relayoutStartedAt;
    NSIndexPath *_anchorPage;
    NSUInteger _anchorGeneration;
    NSInteger _anchorOffset;
    double _anchorProgression;

    // 自动化、调试浮层与统计
    NSArray<NSString *> *_steps;
    NSUInteger _stepIndex;
    /// Web view and point (in the web view) of the text selected by the `select` automation step.
    __weak AppPOCWebView *_debugSelectionWebView;
    CGPoint _debugSelectionPoint;
    BOOL _debugOverlay;
    UILabel *_hud;
    NSTimer *_timer;
    NSUInteger _relayouts;
    NSUInteger _requests;
    NSUInteger _notReady;
    NSUInteger _blockedTurns;
    NSUInteger _unexpectedReloads;
    NSUInteger _terminations;
    NSUInteger _layoutChanges;
    NSUInteger _turns;
    NSUInteger _positionings;
    double _positioningTotal;
    double _positioningMax;
    CFTimeInterval _gestureStartedAt;
}

#pragma mark - 生命周期

- (instancetype)initWithBook:(AppBook *)book publication:(RDPublication *)publication doublePage:(BOOL)doublePage poolSize:(NSUInteger)poolSize steps:(NSString *)steps {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _book = book;
        _publication = publication;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        _preferences = [AppLibrary.sharedLibrary.epubPreferences copy] ?: [RDEPUBPreferences defaultPreferences];
        _preferences.scroll = NO;
        double fontSize = [defaults doubleForKey:@"AppCurlPOCFontSize"];
        if (fontSize > 0) {
            _preferences.fontSize = fontSize;
        }
        // Only these items are displayed in the selection menu, the system ones are hidden
        // (`-AppSystemMenu YES` keeps them), as AppReaderViewController.
        _editingActions = @[
            [RDEditingAction actionWithIdentifier:AppPOCCopyAction title:@"复制"],
            [RDEditingAction actionWithIdentifier:AppPOCHighlightAction title:@"高亮"],
            [RDEditingAction actionWithIdentifier:AppPOCShareAction title:@"分享"],
            [RDEditingAction actionWithIdentifier:AppPOCCommentAction title:@"段评"],
        ];
        _systemEditingActions = [defaults boolForKey:@"AppSystemMenu"];
        _decorations = [NSMutableDictionary dictionary];
        _badgeGroups = [NSSet setWithObject:AppPOCCommentsGroup];
        // `-AppCurlPOCDebug YES`: HUD of the pool and badges of the pages.
        _debugOverlay = [defaults boolForKey:@"AppCurlPOCDebug"];
        _spreads = doublePage;
        _anchorOffset = -1;
        _poolSize = MAX(poolSize, doublePage ? 2 : 1);
        NSMutableArray<NSString *> *list = [NSMutableArray array];
        for (NSString *step in [steps componentsSeparatedByString:@","]) {
            NSString *trimmed = [step stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (trimmed.length > 0) {
                [list addObject:trimmed];
            }
        }
        _steps = [list copy];
        _pool = [NSMutableArray array];
        _handlers = [NSMutableArray array];
        _pageCounts = [NSMutableDictionary dictionary];
        _controllers = [NSHashTable weakObjectsHashTable];
        _retiredPageControllers = [NSMutableArray array];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_started) {
        [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
    }
    for (AppPOCWebView *webView in _pool) {
        [webView.configuration.userContentController removeScriptMessageHandlerForName:AppPOCMessageName];
        webView.navigationDelegate = nil;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];

    _parking = [[UIView alloc] init];
    _parking.clipsToBounds = YES;
    [self.view addSubview:_parking];

    // Covers the pages during a relayout; the page view controller is inserted below it.
    _cover = [[UIView alloc] init];
    _cover.hidden = YES;
    UILabel *coverLabel = [[UILabel alloc] init];
    coverLabel.text = @"重新排版…";
    coverLabel.textColor = UIColor.secondaryLabelColor;
    coverLabel.font = [UIFont systemFontOfSize:15];
    [coverLabel sizeToFit];
    [_cover addSubview:coverLabel];
    [self.view addSubview:_cover];

    _hud = [[UILabel alloc] init];
    _hud.numberOfLines = 0;
    _hud.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
    _hud.textColor = UIColor.labelColor;
    _hud.hidden = !_debugOverlay;
    _hud.userInteractionEnabled = NO;
    [self.view addSubview:_hud];

    [self setupBars];
    [self applyTheme];
    [self reloadHighlights];
    [self updateProgress:nil];

    _navigatorScript = RDNavigatorResourceString(@"readium-navigator.js") ?: @"";

    if (_debugOverlay) {
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
            [weakSelf updateHUD];
        }];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (@available(iOS 16.0, *)) {
        return; // 新版菜单由 AppPOCWebView 构建。
    }
    UIMenuController.sharedMenuController.menuItems = AppPOCLegacyMenuItems(_editingActions);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) {
        return;
    }
    _started = YES;
    [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(deviceOrientationDidChange:) name:UIDeviceOrientationDidChangeNotification object:nil];
    NSLog(@"[POC] start mode=%@ pool=%lu page=%.0fx%.0f chapters=%lu footprint=%.1fMB", _double ? @"double" : @"single", (unsigned long)_poolSize, _pageSize.width, _pageSize.height, (unsigned long)_publication.readingOrder.count, AppPOCFootprintMB());
    _messageHandler = [[AppPOCWeakHandler alloc] init];
    _messageHandler.target = self;
    for (NSUInteger slot = 0; slot < _poolSize; slot++) {
        [_pool addObject:[self makeWebViewWithSlot:slot]];
    }
    __weak typeof(self) weakSelf = self;
    dispatch_block_t then = ^{
        [weakSelf runNextStep];
    };
    if ([_steps.firstObject hasPrefix:@"start:"]) {
        NSArray<NSString *> *parts = [_steps.firstObject componentsSeparatedByString:@":"];
        _stepIndex = 1;
        NSInteger chapter = MIN(parts[1].integerValue, [self chapterCount] - 1);
        NSInteger item = parts.count > 2 ? parts[2].integerValue : 0;
        [self showGroup:[self groupStartOfPage:AppPOCPage(chapter, item)] then:then];
        return;
    }
    RDLocator *locator = _book.lastLocation ? [RDLocator locatorWithJSON:_book.lastLocation] : nil;
    NSUInteger chapter = locator ? [_publication readingOrderIndexOfHREF:[RDHREF pathOfHREF:locator.href]] : NSNotFound;
    if (chapter != NSNotFound) {
        [self openAtChapter:(NSInteger)chapter progression:locator.locations.progression.doubleValue then:then];
    } else {
        [self showGroup:AppPOCPage(0, 0) then:then];
    }
}

- (void)close:(id)sender {
    [_timer invalidate];
    RDPublication *publication = _publication;
    [self.presentingViewController dismissViewControllerAnimated:YES completion:^{
        [publication close];
    }];
}

#pragma mark - 页面容器布局与转屏

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // The pages fill the safe area, the bars float over them, as in AppReaderViewController. The
    // top of the pages goes up under the status bar (immersive reading), see -pageTopInset.
    UIEdgeInsets safe = self.view.safeAreaInsets;
    UIEdgeInsets pageInsets = safe;
    pageInsets.top = [self pageTopInset];
    CGRect area = CGRectIntegral(UIEdgeInsetsInsetRect(self.view.bounds, pageInsets));
    BOOL spread = _spreads && self.view.bounds.size.width > self.view.bounds.size.height;
    CGFloat pageWidth = spread ? floor(area.size.width / 2) : area.size.width;
    CGFloat totalWidth = spread ? pageWidth * 2 : pageWidth;
    CGRect pageArea = CGRectMake(area.origin.x + floor((area.size.width - totalWidth) / 2), area.origin.y, totalWidth, area.size.height);
    CGSize pageSize = CGSizeMake(pageWidth, area.size.height);
    _pageArea = pageArea;
    [self layoutBars];
    _hud.frame = CGRectMake(safe.left + 8, CGRectGetMinY(_bottomBar.frame) - 54, self.view.bounds.size.width - safe.left - safe.right - 16, 50);
    _cover.frame = pageArea;
    _cover.subviews.firstObject.center = CGPointMake(pageArea.size.width / 2, pageArea.size.height / 2);
    if (_pool.count == 0) {
        _pageSize = pageSize;
        if (!_pageController || _double != spread) {
            _double = spread;
            [self installPageController];
        }
    } else if (!CGSizeEqualToSize(_pageSize, pageSize) || _double != spread) {
        [self relayoutToPageSize:pageSize doublePage:spread];
    }
    _pageController.view.frame = pageArea;
    _parking.frame = CGRectMake(pageArea.origin.x, pageArea.origin.y, _pageSize.width, _pageSize.height);
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    _sizeTransitioning = YES;
    [self updatePageGestures];
    __weak typeof(self) weakSelf = self;
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        self_->_sizeTransitioning = NO;
        [self_ updatePageGestures];
    }];
}

/// The interface rotates a moment after the device does (the scene geometry is updated by the
/// system): a page curl started in between overlaps the rotation, and such a curl never ends, its
/// completion is not called and UIKit keeps rejecting rotations. Turns are refused meanwhile.
- (void)deviceOrientationDidChange:(NSNotification *)notification {
    UIDeviceOrientation orientation = UIDevice.currentDevice.orientation;
    if (!UIDeviceOrientationIsValidInterfaceOrientation(orientation)) {
        return;
    }
    CGSize size = self.view.bounds.size;
    if (UIDeviceOrientationIsLandscape(orientation) != (size.width > size.height)) {
        [self expectRotation];
    }
}

- (void)expectRotation {
    _rotationExpectedUntil = CACurrentMediaTime() + 0.5;
    [self updatePageGestures];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf updatePageGestures];
    });
}

- (BOOL)canTurn {
    return _current != nil && !_turning && !_pageTransitioning && (!_sizeTransitioning && !_relayouting && !_selecting && !_jumping && CACurrentMediaTime() >= _rotationExpectedUntil);
}

/// 点击由正文消息处理，不使用 UIPageViewController 的点击手势。
- (void)updatePageGestures {
    BOOL enabled = !_sizeTransitioning && !_relayouting && !_selecting && !_jumping && CACurrentMediaTime() >= _rotationExpectedUntil;
    for (UIGestureRecognizer *recognizer in _pageController.gestureRecognizers) {
        recognizer.enabled = enabled && ![recognizer isKindOfClass:UITapGestureRecognizer.class];
    }
}

#pragma mark - 阅读栏与沉浸模式

- (UIButton *)barButtonWithSymbol:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:configuration] forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    button.tintColor = [UIColor labelColor];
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
    _titleLabel.text = _book.title ?: _publication.metadata.title;
    _titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [_topBar.contentView addSubview:_titleLabel];

    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    [buttons addObject:[self barButtonWithSymbol:@"list.bullet" action:@selector(showOutline:)]];
    [buttons addObject:[self barButtonWithSymbol:@"textformat.size" action:@selector(showSettings:)]];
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

/// Top safe area inset with the status bar shown. The safe area shrinks while the status bar is
/// hidden with the bars (devices without a sensor housing, iPad), and is updated a moment after it
/// is shown again: the top bar would be laid out under the status bar meanwhile.
- (CGFloat)topInset {
    CGSize size = self.view.bounds.size;
    if (!CGSizeEqualToSize(size, _topInsetSize)) {
        _topInsetSize = size;
        _topInset = 0;
    }
    CGFloat top = self.view.safeAreaInsets.top;
    if (!_barsHidden) {
        top = MAX(top, self.view.window.windowScene.statusBarManager.statusBarFrame.size.height);
    }
    _topInset = MAX(_topInset, top);
    return _topInset;
}

- (void)layoutBars {
    CGRect bounds = self.view.bounds;
    UIEdgeInsets insets = self.view.safeAreaInsets;
    insets.top = [self topInset];
    CGFloat topHeight = insets.top + 48;
    _topBar.frame = CGRectMake(0, 0, bounds.size.width, topHeight);
    _backButton.frame = CGRectMake(insets.left + 6, insets.top + 2, 40, 44);
    CGSize actionsSize = [_actions systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    _actions.frame = CGRectMake(bounds.size.width - insets.right - 25 - actionsSize.width, insets.top + 2, actionsSize.width, 44);
    CGFloat titleInset = MAX(actionsSize.width, 46) + insets.left + 12;
    _titleLabel.frame = CGRectMake(titleInset, insets.top + 2, MAX(0, bounds.size.width - 2 * titleInset), 44);

    CGFloat bottomHeight = MAX(insets.bottom, 8) + 64;
    _bottomBar.frame = CGRectMake(0, bounds.size.height - bottomHeight, bounds.size.width, bottomHeight);
    _slider.frame = CGRectMake(insets.left + 20, 8, bounds.size.width - insets.left - insets.right - 40, 30);
    _progressLabel.frame = CGRectMake(insets.left + 20, 40, bounds.size.width - insets.left - insets.right - 40, 18);
}

/// Immersive reading: the status bar is hidden with the bars.
- (void)setBarsHidden:(BOOL)hidden animated:(BOOL)animated {
    _barsHidden = hidden;
    [UIView animateWithDuration:animated ? 0.25 : 0 animations:^{
        self->_topBar.alpha = hidden ? 0 : 1;
        self->_bottomBar.alpha = hidden ? 0 : 1;
        [self setNeedsStatusBarAppearanceUpdate];
        // The bars are laid out with the status bar now shown, not with the previous safe area.
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    }];
    _topBar.userInteractionEnabled = !hidden;
    _bottomBar.userInteractionEnabled = !hidden;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return _preferences.theme == RDThemeDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault;
}

- (BOOL)prefersStatusBarHidden {
    return _barsHidden;
}

- (UIStatusBarAnimation)preferredStatusBarUpdateAnimation {
    return UIStatusBarAnimationFade;
}

/// Top of the pages: under the status bar, only the sensor housing (notch, Dynamic Island) is
/// avoided, by the top margin of the content. It does not depend on the status bar, hidden with
/// the bars: showing them must not paginate the pages again.
- (CGFloat)pageTopInset {
    CGFloat top = [self topInset];
    // Without a sensor housing, the top safe area is the status bar only (none when hidden).
    if (top <= AppPOCStatusBarHeight) {
        return 0;
    }
    return MAX(0, top - AppPOCContentTopMargin);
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

/// As RDEPUBNavigatorViewController: the edge areas turn the pages, the middle shows or hides the
/// bars. The tap gesture recognizers of the page view controller are disabled, see
/// -updatePageGestures. `point` is in the view.
- (void)handleTapAtPoint:(CGPoint)point {
    CGFloat width = self.view.bounds.size.width;
    CGFloat edge = width * AppPOCEdgeTapAreaRatio;
    if (point.x < edge || point.x > width - edge) {
        BOOL forward = point.x > width - edge;
        [self turnForward:forward completion:^(BOOL turned) {}];
        return;
    }
    [self setBarsHidden:!_barsHidden animated:YES];
}

#pragma mark - 目录、搜索与阅读设置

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
    if (_jumping) {
        return;
    }
    NSString *href = _current ? _publication.readingOrder[(NSUInteger)_current.section].href : nil;
    AppOutlineViewController *outline = [[AppOutlineViewController alloc] initWithPublication:_publication
                                                                                   highlights:[AppLibrary.sharedLibrary highlightsForBook:_book]
                                                                                  currentHREF:href];
    __weak typeof(self) weakSelf = self;
    // Jumps once the sheet is gone, for the curl to be seen.
    outline.onSelectLink = ^(RDLink *link) {
        [weakSelf dismissViewControllerAnimated:YES completion:^{
            [weakSelf jumpToLink:link attempt:0];
        }];
    };
    outline.onSelectHighlight = ^(AppHighlight *highlight) {
        [weakSelf dismissViewControllerAnimated:YES completion:^{
            [weakSelf jumpToLocator:highlight.locator decoration:highlight.identifier];
        }];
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
            [weakSelf dismissViewControllerAnimated:YES completion:^{
                [weakSelf showSearchResult:locator];
            }];
        };
    }
    [self presentSheet:_search];
}

- (void)showSearchResult:(RDLocator *)locator {
    RDDecoration *decoration = [[RDDecoration alloc] initWithIdentifier:@"search-result"
                                                                locator:locator
                                                                  style:RDDecorationStyleUnderline
                                                                   tint:UIColor.systemOrangeColor
                                                               userInfo:nil];
    [self applyDecorations:@[ decoration ] inGroup:AppPOCSearchGroup];
    [self jumpToLocator:locator decoration:decoration.identifier];
}

/// The reading settings of AppReaderViewController, without the scrolled mode.
- (void)showSettings:(id)sender {
    __weak typeof(self) weakSelf = self;
    AppSettingsViewController *settings = [[AppSettingsViewController alloc] initWithEPUBPreferences:_preferences scrollable:NO onChange:^(RDEPUBPreferences *preferences) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        // The stored scrolled mode is the one of the other reader.
        RDEPUBPreferences *stored = [preferences copy];
        stored.scroll = AppLibrary.sharedLibrary.epubPreferences.scroll;
        AppLibrary.sharedLibrary.epubPreferences = stored;
        [self_ submitPreferences:preferences];
    }];
    [self presentSheet:settings];
}

/// Layout preferences, the ones changing the pagination (not the colors).
- (NSDictionary *)layoutJSONOfPreferences:(RDEPUBPreferences *)preferences {
    NSMutableDictionary *json = [preferences.JSON mutableCopy];
    [json removeObjectsForKeys:@[ @"theme", @"backgroundColor", @"textColor" ]];
    return json;
}

/// Applies the preferences to every web view of the pool. A change of the layout paginates them
/// again, keeping the reading position as a rotation does.
- (void)submitPreferences:(RDEPUBPreferences *)preferences {
    RDEPUBPreferences *previous = _preferences;
    _preferences = [preferences copy];
    _preferences.scroll = NO;
    NSString *json = RDJSONStringify(_preferences.JSON, NO) ?: @"{}";
    for (AppPOCWebView *webView in _pool) {
        [self installUserScriptsInWebView:webView];
        if (webView.documentReady) {
            [webView evaluateJavaScript:[NSString stringWithFormat:@"__poc.setPreferences(%@)", json] completionHandler:nil];
        }
    }
    [self applyTheme];
    BOOL layoutChanged = ![[self layoutJSONOfPreferences:previous] isEqualToDictionary:[self layoutJSONOfPreferences:_preferences]];
    NSLog(@"[POC] preferences: %@%@", json, layoutChanged ? @" (relayout)" : @"");
    if (layoutChanged && _pool.count > 0) {
        [self relayoutToPageSize:_pageSize doublePage:_double];
    }
}

- (void)applyTheme {
    UIColor *background = _preferences.backgroundColor;
    self.view.backgroundColor = background;
    _cover.backgroundColor = background;
    for (AppPOCPageController *controller in _controllers) {
        if (controller.isViewLoaded) {
            controller.view.backgroundColor = background;
        }
    }
    self.overrideUserInterfaceStyle = _preferences.theme == RDThemeDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    [self setNeedsStatusBarAppearanceUpdate];
}

- (UIColor *)pageBackgroundColor {
    return _preferences.backgroundColor;
}

#pragma mark - 阅读进度与恢复

/// As -[RDEPUBNavigatorViewController locatorAtIndex:progression:].
- (RDLocator *)locatorAtChapter:(NSInteger)chapter progression:(double)progression {
    RDLink *link = _publication.readingOrder[(NSUInteger)chapter];
    NSNumber *totalProgression = [_publication totalProgressionForReadingOrderIndex:(NSUInteger)chapter progression:progression];
    RDLocator *position = [_publication positionForReadingOrderIndex:(NSUInteger)chapter progression:progression];
    RDLocatorLocations *locations = [RDLocatorLocations locationsWithProgression:@(progression)
                                                                totalProgression:totalProgression
                                                                        position:position.locations.position];
    NSString *title = [_publication tableOfContentsTitleForHREF:link.href] ?: link.title;
    return [[RDLocator alloc] initWithHREF:link.href type:link.type ?: @"text/html" title:title locations:locations text:nil];
}

/// The current group changed: progress of the bottom bar and reading position of the book.
- (void)currentPageDidChange {
    NSIndexPath *page = _current;
    NSInteger count = page ? [self rawCountOfChapter:page.section] : -1;
    if (!page || _relayouting || (count <= 0 && page.item != AppPOCLastPage)) {
        return;
    }
    double progression = page.item == AppPOCLastPage ? 1 : (double)page.item / count;
    RDLocator *locator = [self locatorAtChapter:page.section progression:progression];
    [self updateProgress:locator];
    NSString *json = locator.JSONString;
    if (json && ![json isEqualToString:_lastLocationJSON]) {
        _lastLocationJSON = json;
        [AppLibrary.sharedLibrary saveLocation:locator forBook:_book];
    }
}

- (void)sliderChanged:(UISlider *)slider {
    RDLocator *locator = [_publication locateProgression:slider.value];
    if (locator) {
        [self jumpToLocator:locator decoration:nil];
    }
}

/// Shows the page at `progression` of `chapter`, once the chapter is paginated.
- (void)openAtChapter:(NSInteger)chapter progression:(double)progression then:(dispatch_block_t)then {
    NSLog(@"[POC] restoring the reading position: chapter %ld progression %.3f", (long)chapter, progression);
    // A relayout meanwhile (rotation) restores the same position.
    _anchorPage = AppPOCPage(chapter, 0);
    _anchorGeneration = _layoutGeneration;
    _anchorOffset = -1;
    _anchorProgression = progression;
    [self openAtChapter:chapter progression:progression generation:_layoutGeneration until:CACurrentMediaTime() + 10 then:then];
}

- (void)openAtChapter:(NSInteger)chapter progression:(double)progression generation:(NSUInteger)generation until:(CFTimeInterval)deadline then:(dispatch_block_t)then {
    if (generation != _layoutGeneration) {
        NSLog(@"[POC] restoring the reading position: left to the relayout");
        if (then) {
            then();
        }
        return;
    }
    NSInteger count = [self rawCountOfChapter:chapter];
    if (count < 0 && CACurrentMediaTime() < deadline) {
        BOOL loading = NO;
        for (AppPOCWebView *webView in _pool) {
            loading = loading || webView.chapter == chapter;
        }
        if (!loading) {
            [self loadChapter:chapter inWebView:_pool.firstObject];
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf openAtChapter:chapter progression:progression generation:generation until:deadline then:then];
        });
        return;
    }
    NSInteger item = count > 0 ? MAX(0, MIN(count - 1, (NSInteger)floor(progression * count + 1e-6))) : 0;
    [self showGroup:[self groupStartOfPage:AppPOCPage(chapter, item)] then:then];
}

#pragma mark - 目录、链接与标注跳转

/// Entries of the table of contents, as listed by the outline.
- (NSArray<RDLink *> *)outlineLinks {
    NSMutableArray<RDLink *> *links = [NSMutableArray array];
    [self flattenLinks:_publication.tableOfContents.count > 0 ? _publication.tableOfContents : _publication.readingOrder into:links];
    return links;
}

- (void)flattenLinks:(NSArray<RDLink *> *)list into:(NSMutableArray<RDLink *> *)links {
    for (RDLink *link in list) {
        [links addObject:link];
        [self flattenLinks:link.children into:links];
    }
}

/// Jumps to the start of the chapter of `link`, or to the page of its fragment.
- (void)jumpToLink:(RDLink *)link attempt:(NSUInteger)attempt {
    NSUInteger chapter = [_publication readingOrderIndexOfHREF:link.href];
    if (chapter == NSNotFound) {
        NSLog(@"[POC] jump: %@ is not in the reading order", link.href);
        return;
    }
    NSString *fragment = [RDHREF fragmentOfHREF:link.href];
    NSString *script = fragment.length ? [NSString stringWithFormat:@"__poc.pageOfElement(%@[0])", RDJSONStringify(@[ fragment ], NO) ?: @"[\"\"]"] : nil;
    NSString *description = [NSString stringWithFormat:@"%@ (chapter %lu%@)", link.title ?: link.href, (unsigned long)chapter, fragment.length ? [@" #" stringByAppendingString:fragment] : @""];
    [self jumpToChapter:(NSInteger)chapter locate:script progression:0 description:description attempt:attempt];
}

/// Jumps to the page of a locator: the one of its decoration `decoration` when given (a highlight,
/// a search result), of its fragment, otherwise of its progression.
- (void)jumpToLocator:(RDLocator *)locator decoration:(nullable NSString *)decoration {
    NSUInteger chapter = [_publication readingOrderIndexOfHREF:[RDHREF pathOfHREF:locator.href]];
    if (chapter == NSNotFound) {
        NSLog(@"[POC] jump: %@ is not in the reading order", locator.href);
        return;
    }
    NSString *script = nil;
    NSString *fragment = locator.locations.fragments.firstObject ?: [RDHREF fragmentOfHREF:locator.href];
    if (decoration.length) {
        script = [NSString stringWithFormat:@"__poc.pageOfDecoration(%@[0])", RDJSONStringify(@[ decoration ], NO) ?: @"[\"\"]"];
    } else if (fragment.length && [fragment rangeOfString:@"="].location == NSNotFound) {
        script = [NSString stringWithFormat:@"__poc.pageOfElement(%@[0])", RDJSONStringify(@[ fragment ], NO) ?: @"[\"\"]"];
    }
    double progression = locator.locations.progression.doubleValue;
    NSString *description = [NSString stringWithFormat:@"%@ (chapter %lu, %@progression %.3f)", locator.title ?: locator.href, (unsigned long)chapter, decoration.length ? [NSString stringWithFormat:@"decoration %@, ", decoration] : @"", progression];
    [self jumpToChapter:(NSInteger)chapter locate:script progression:progression description:description attempt:0];
}

/// Jumps to the page of `chapter` returned by the `locate` script (in a web view of the chapter),
/// or to its `progression`. The destination spread is prepared in the pool (both pages loaded and
/// positioned) while the current one stays visible, then the whole spread is replaced: the left
/// and the right page both change, with one curl. Turns are refused meanwhile.
- (void)jumpToChapter:(NSInteger)chapter locate:(nullable NSString *)script progression:(double)progression description:(NSString *)description attempt:(NSUInteger)attempt {
    if (_jumping) {
        return;
    }
    // A turn or a rotation in progress: retried once it is over.
    if (![self canTurn]) {
        if (attempt < 100) {
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf jumpToChapter:chapter locate:script progression:progression description:description attempt:attempt + 1];
            });
        } else {
            NSLog(@"[POC] jump to %@ given up: still busy", description);
        }
        return;
    }
    _jumping = YES;
    _jumpStartedAt = CACurrentMediaTime();
    [self updatePageGestures];
    NSLog(@"[POC] jump to %@ from %@", description, AppPOCDescribe(_current));
    // The visible pages keep their web views until the curl: with a pool too small to prepare the
    // destination aside, they are released (the current spread goes blank meanwhile).
    if (_pool.count < [self pagesOfGroup:_current].count * 2) {
        for (AppPOCWebView *webView in _pool) {
            if ([self isHosted:webView]) {
                [self park:webView];
            }
        }
    }
    [self prepareJumpGroup:AppPOCPage(chapter, 0)];
    [self locatePageInChapter:chapter script:script progression:progression generation:_layoutGeneration until:CACurrentMediaTime() + 10];
}

/// The destination becomes the current group: the pool loads and positions its pages, and a
/// relayout (rotation) meanwhile shows it.
- (void)prepareJumpGroup:(NSIndexPath *)group {
    NSIndexPath *visible = [self visibleGroup];
    _backward = visible && [group compare:visible] == NSOrderedAscending;
    _current = group;
    [self refreshPool];
    [self updateAnchor];
}

- (void)locatePageInChapter:(NSInteger)chapter script:(NSString *)script progression:(double)progression generation:(NSUInteger)generation until:(CFTimeInterval)deadline {
    if (generation != _layoutGeneration) {
        [self endJump:@"abandoned for a relayout, which shows the destination"];
        return;
    }
    if (!script && progression <= 0) {
        [self waitForJumpGroupUntil:CACurrentMediaTime() + 10 generation:generation];
        return;
    }
    AppPOCWebView *webView = nil;
    for (AppPOCWebView *candidate in _pool) {
        if (candidate.chapter == chapter && candidate.loaded) {
            webView = candidate;
            break;
        }
    }
    if (!webView) {
        if (CACurrentMediaTime() < deadline) {
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf locatePageInChapter:chapter script:script progression:progression generation:generation until:deadline];
            });
            return;
        }
        NSLog(@"[POC] jump: chapter %ld not paginated in time, %@ ignored", (long)chapter, script ?: @"progression");
        [self waitForJumpGroupUntil:CACurrentMediaTime() + 10 generation:generation];
        return;
    }
    __weak typeof(self) weakSelf = self;
    void (^place)(NSInteger) = ^(NSInteger item) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        if (generation != self_->_layoutGeneration) {
            [self_ endJump:@"abandoned for a relayout, which shows the destination"];
            return;
        }
        NSInteger count = [self_ rawCountOfChapter:chapter];
        if (item < 0) {
            item = (NSInteger)floor(progression * count + 1e-6);
        }
        NSIndexPath *group = [self_ groupStartOfPage:AppPOCPage(chapter, MAX(0, MIN(item, count - 1)))];
        if (![group isEqual:self_->_current]) {
            [self_ prepareJumpGroup:group];
        }
        [self_ waitForJumpGroupUntil:CACurrentMediaTime() + 10 generation:generation];
    };
    if (!script) {
        place(-1);
        return;
    }
    [webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        NSInteger item = [result respondsToSelector:@selector(integerValue)] ? [result integerValue] : -1;
        if (item < 0) {
            NSLog(@"[POC] jump: %@ not found in chapter %ld, by progression %.3f %@", script, (long)chapter, progression, error.localizedDescription ?: @"");
        }
        place(item);
    }];
}

- (void)waitForJumpGroupUntil:(CFTimeInterval)deadline generation:(NSUInteger)generation {
    if (generation != _layoutGeneration) {
        [self endJump:@"abandoned for a relayout, which shows the destination"];
        return;
    }
    BOOL ready = [self isGroupReady:_current];
    if (!ready && CACurrentMediaTime() < deadline) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf waitForJumpGroupUntil:deadline generation:generation];
        });
        return;
    }
    NSIndexPath *target = _current;
    NSIndexPath *visible = [self visibleGroup];
    NSLog(@"[POC] jump: %@ prepared in %.0f ms%@", AppPOCDescribe(target), (CACurrentMediaTime() - _jumpStartedAt) * 1000, ready ? @"" : @" (TIMEOUT)");
    if ([target isEqual:visible]) {
        [self endJump:@"already shown"];
        return;
    }
    // A rotation is coming: a curl overlapping it would never end, the spread is replaced at once.
    if (_sizeTransitioning || CACurrentMediaTime() < _rotationExpectedUntil) {
        [_pageController setViewControllers:[self controllersForGroup:target reason:@"jump"] direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];
        [self refreshPool];
        [self endJump:@"shown without animation (rotation)"];
        return;
    }
    BOOL forward = [target compare:visible] == NSOrderedDescending;
    __weak typeof(self) weakSelf = self;
    [self curlToGroup:target forward:forward reason:@"jump" completion:^(BOOL turned) {
        [weakSelf endJump:turned ? @"done" : @"interrupted"];
    }];
}

- (void)endJump:(NSString *)outcome {
    if (!_jumping) {
        return;
    }
    _jumping = NO;
    [self updatePageGestures];
    NSMutableArray<NSString *> *pages = [NSMutableArray array];
    for (AppPOCPageController *controller in _pageController.viewControllers) {
        [pages addObject:controller.badge];
    }
    NSLog(@"[POC] jump %@ in %.0f ms, showing [%@]", outcome, (CACurrentMediaTime() - _jumpStartedAt) * 1000, [pages componentsJoinedByString:@" | "]);
}

#pragma mark - 单双页与补白页

- (NSInteger)chapterCount {
    return (NSInteger)_publication.readingOrder.count;
}

- (NSInteger)rawCountOfChapter:(NSInteger)chapter {
    NSNumber *count = _pageCounts[@(chapter)];
    return count ? count.integerValue : -1;
}

/// In double page mode every chapter starts on a left page, its page count is rounded up to even.
- (NSInteger)effectiveCountOfChapter:(NSInteger)chapter {
    NSInteger raw = [self rawCountOfChapter:chapter];
    if (raw < 0) {
        return -1;
    }
    return _double ? raw + raw % 2 : raw;
}

- (BOOL)isBlankPage:(NSIndexPath *)page {
    NSInteger raw = [self rawCountOfChapter:page.section];
    return raw >= 0 && page.item != AppPOCLastPage && page.item >= raw;
}

- (NSIndexPath *)pageAfter:(NSIndexPath *)page {
    if (page.item == AppPOCLastPage) {
        return nil;
    }
    if (_double && page.item % 2 == 0) {
        return AppPOCPage(page.section, page.item + 1);
    }
    NSInteger count = [self effectiveCountOfChapter:page.section];
    if (count < 0) {
        return nil;
    }
    if (page.item + 1 < count) {
        return AppPOCPage(page.section, page.item + 1);
    }
    return page.section + 1 < [self chapterCount] ? AppPOCPage(page.section + 1, 0) : nil;
}

- (NSIndexPath *)pageBefore:(NSIndexPath *)page {
    if (page.item == AppPOCLastPage) {
        return nil;
    }
    if (page.item > 0) {
        return AppPOCPage(page.section, page.item - 1);
    }
    if (page.section == 0) {
        return nil;
    }
    NSInteger count = [self effectiveCountOfChapter:page.section - 1];
    if (count >= 0) {
        return AppPOCPage(page.section - 1, count - 1);
    }
    return _double ? nil : AppPOCPage(page.section - 1, AppPOCLastPage);
}

- (NSIndexPath *)groupStartOfPage:(NSIndexPath *)page {
    if (!_double || page.item == AppPOCLastPage) {
        return page;
    }
    return AppPOCPage(page.section, page.item - page.item % 2);
}

- (NSArray<NSIndexPath *> *)pagesOfGroup:(NSIndexPath *)group {
    return _double ? @[ group, AppPOCPage(group.section, group.item + 1) ] : @[ group ];
}

- (NSIndexPath *)groupAfter:(NSIndexPath *)group {
    return [self pageAfter:[self pagesOfGroup:group].lastObject];
}

- (NSIndexPath *)groupBefore:(NSIndexPath *)group {
    NSIndexPath *page = [self pageBefore:group];
    return page ? [self groupStartOfPage:page] : nil;
}

- (BOOL)isAtEnd {
    return _current && ![self groupAfter:_current] && [self rawCountOfChapter:_current.section] >= 0;
}

#pragma mark - 重排与锚点恢复

- (void)updateAnchor {
    NSIndexPath *page = _current;
    if (!page) {
        return;
    }
    NSInteger count = [self rawCountOfChapter:page.section];
    _anchorPage = page;
    _anchorGeneration = _layoutGeneration;
    _anchorOffset = -1;
    _anchorProgression = page.item == AppPOCLastPage ? 1 : (count > 0 ? (double)page.item / count : 0);
    [self computeAnchorOffset];
    [self currentPageDidChange];
}

- (void)computeAnchorOffset {
    NSIndexPath *page = _anchorPage;
    AppPOCWebView *webView = page ? [self webViewForPage:page] : nil;
    if (!webView.loaded || _anchorOffset >= 0 || _anchorGeneration != _layoutGeneration || page.item == AppPOCLastPage) {
        return;
    }
    NSUInteger generation = _layoutGeneration;
    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:[NSString stringWithFormat:@"__poc.firstOffset(%ld)", (long)page.item] completionHandler:^(id result, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_ || generation != self_->_layoutGeneration || ![self_->_anchorPage isEqual:page] || ![result respondsToSelector:@selector(integerValue)]) {
            return;
        }
        self_->_anchorOffset = [result integerValue];
    }];
}

- (void)relayoutToPageSize:(CGSize)size doublePage:(BOOL)doublePage {
    _layoutGeneration += 1;
    if (!_relayouting) {
        _relayouting = YES;
        _relayoutStartedAt = CACurrentMediaTime();
    }
    NSLog(@"[POC] relayout %@ %.0fx%.0f -> %@ %.0fx%.0f, anchor %@ offset=%ld progression=%.3f", _double ? @"double" : @"single", _pageSize.width, _pageSize.height, doublePage ? @"double" : @"single", size.width, size.height, AppPOCDescribe(_anchorPage), (long)_anchorOffset, _anchorProgression);
    [_cover.layer removeAllAnimations];
    _cover.alpha = 1;
    _cover.hidden = NO;
    [self updatePageGestures];
    _double = doublePage;
    _pageSize = size;
    _current = nil;
    [_pageCounts removeAllObjects];
    for (AppPOCWebView *webView in _pool) {
        webView.page = nil;
        webView.serial += 1;
        webView.positioned = NO;
        [self park:webView];
        webView.frame = CGRectMake(0, 0, size.width, size.height);
        if (webView.documentReady) {
            webView.loaded = NO;
            webView.loadStartedAt = CACurrentMediaTime();
            [self measureWebView:webView attempt:0 fallbackCount:1];
        }
    }
    NSUInteger generation = _layoutGeneration;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf restorePositionAfterRelayout:generation until:CACurrentMediaTime() + 10];
    });
}

- (void)restorePositionAfterRelayout:(NSUInteger)generation until:(CFTimeInterval)deadline {
    if (generation != _layoutGeneration) {
        return;
    }
    NSInteger chapter = _anchorPage ? _anchorPage.section : 0;
    AppPOCWebView *webView = nil;
    BOOL loading = NO;
    for (AppPOCWebView *candidate in _pool) {
        if (candidate.chapter == chapter) {
            loading = YES;
            if (candidate.loaded) {
                webView = candidate;
                break;
            }
        }
    }
    if (!webView) {
        if (CACurrentMediaTime() > deadline) {
            NSLog(@"[POC] relayout: chapter %ld not paginated in time", (long)chapter);
            [self showAfterRelayout:generation page:AppPOCPage(chapter, 0) method:@"timeout"];
            return;
        }
        if (!loading) {
            [self loadChapter:chapter inWebView:_pool.firstObject];
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf restorePositionAfterRelayout:generation until:deadline];
        });
        return;
    }
    NSInteger count = [self rawCountOfChapter:chapter];
    NSInteger byProgression = (NSInteger)floor(_anchorProgression * count + 1e-6);
    if (_anchorOffset < 0) {
        [self showAfterRelayout:generation page:AppPOCPage(chapter, byProgression) method:@"progression"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:[NSString stringWithFormat:@"__poc.pageOfOffset(%ld)", (long)_anchorOffset] completionHandler:^(id result, NSError *error) {
        NSInteger item = [result respondsToSelector:@selector(integerValue)] ? [result integerValue] : -1;
        BOOL found = item >= 0;
        [weakSelf showAfterRelayout:generation page:AppPOCPage(chapter, found ? item : byProgression) method:found ? @"text offset" : @"progression"];
    }];
}

- (void)showAfterRelayout:(NSUInteger)generation page:(NSIndexPath *)page method:(NSString *)method {
    if (generation != _layoutGeneration) {
        return;
    }
    NSInteger count = [self rawCountOfChapter:page.section];
    NSIndexPath *group = [self groupStartOfPage:AppPOCPage(page.section, MAX(0, MIN(page.item, count - 1)))];
    CFTimeInterval paginated = CACurrentMediaTime();
    [self installPageController];
    __weak typeof(self) weakSelf = self;
    [self showGroup:group then:^{
        [weakSelf didShowAfterRelayout:group method:method count:count paginated:paginated];
    }];
}

- (void)didShowAfterRelayout:(NSIndexPath *)group method:(NSString *)method count:(NSInteger)count paginated:(CFTimeInterval)paginated {
    _relayouting = NO;
    [self updatePageGestures];
    [self currentPageDidChange];
    _relayouts += 1;
    CFTimeInterval now = CACurrentMediaTime();
    NSLog(@"[POC] relayout done: %@ (anchor %@ offset=%ld, by %@, chapter pages=%ld) in %.0f ms (paginated %.0f ms + shown %.0f ms)", AppPOCDescribe(group), AppPOCDescribe(_anchorPage), (long)_anchorOffset, method, (long)count, (now - _relayoutStartedAt) * 1000, (paginated - _relayoutStartedAt) * 1000, (now - paginated) * 1000);
    UIView *cover = _cover;
    [UIView animateWithDuration:0.15 animations:^{
        cover.alpha = 0;
    } completion:^(BOOL finished) {
        if (finished) {
            cover.hidden = YES;
        }
    }];
}

#pragma mark - 页面容器与可见页面

/// The spine location of a page view controller cannot be changed reliably: a new one is created
/// when the layout changes. The previous one may still be curling (a gesture cancelled by the
/// rotation animates back), and the targets of its gesture recognizers and curl animation are not
/// retained: it is kept alive a while after being removed.
- (void)installPageController {
    if (_pageController) {
        for (AppPOCWebView *webView in _pool) {
            if ([self isHosted:webView]) {
                [self park:webView];
            }
        }
        UIPageViewController *retired = _pageController;
        retired.dataSource = nil;
        [retired willMoveToParentViewController:nil];
        [retired.view removeFromSuperview];
        [retired removeFromParentViewController];
        [_retiredPageControllers addObject:retired];
        NSMutableArray *retiredPageControllers = _retiredPageControllers;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [retiredPageControllers removeObject:retired];
        });
        if (_turning || _pageTransitioning) {
            NSLog(@"[POC] page view controller retired during a turn (turning=%d gesture=%d)", _turning, _pageTransitioning);
        }
        // Its pending turn may never end: the turn state belongs to the current page view controller.
        _turning = NO;
        _pageTransitioning = NO;
        void (^completion)(BOOL) = _turnCompletion;
        _turnCompletion = nil;
        if (completion) {
            completion(NO);
        }
    }
    NSDictionary *options = @{ UIPageViewControllerOptionSpineLocationKey : @(_double ? UIPageViewControllerSpineLocationMid : UIPageViewControllerSpineLocationMin) };
    _pageController = [[UIPageViewController alloc] initWithTransitionStyle:UIPageViewControllerTransitionStylePageCurl navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal options:options];
    _pageController.doubleSided = _double;
    _pageController.dataSource = self;
    _pageController.delegate = self;
    [self addChildViewController:_pageController];
    _pageController.view.frame = _pageArea;
    [self.view insertSubview:_pageController.view belowSubview:_cover];
    [_pageController didMoveToParentViewController:self];
    for (UIGestureRecognizer *recognizer in _pageController.gestureRecognizers) {
        [recognizer addTarget:self action:@selector(pageGesture:)];
    }
    [self updatePageGestures];
}

- (AppPOCPageController *)controllerForPage:(NSIndexPath *)page reason:(NSString *)reason {
    AppPOCPageController *controller = [[AppPOCPageController alloc] initWithPage:page owner:self];
    [_controllers addObject:controller];
    if ([self isBlankPage:page]) {
        controller.badge = [NSString stringWithFormat:@"%@ blank", AppPOCDescribe(page)];
        NSLog(@"[POC] request %@ (%@) -> blank page", AppPOCDescribe(page), reason);
        return controller;
    }
    AppPOCWebView *webView = [self webViewForPage:page];
    if (!webView) {
        webView = [self freeWebViewForPage:page excluding:[NSSet set]];
        if (webView) {
            [self assignWebView:webView toPage:page];
        }
    }
    BOOL ready = webView.loaded && webView.positioned;
    _requests += 1;
    if (!ready) {
        _notReady += 1;
    }
    if (webView && [self isHosted:webView]) {
        NSLog(@"[POC] s%lu moved from another page controller", (unsigned long)webView.slot);
    }
    NSLog(@"[POC] request %@ (%@) -> %@ %@", AppPOCDescribe(page), reason, webView ? [NSString stringWithFormat:@"s%lu", (unsigned long)webView.slot] : @"no web view", ready ? @"ready" : @"NOT READY");
    controller.badge = [NSString stringWithFormat:@"%@ %@ %@", AppPOCDescribe(page), webView ? [NSString stringWithFormat:@"s%lu", (unsigned long)webView.slot] : @"-", ready ? @"✓" : @"✗"];
    [controller hostWebView:webView];
    return controller;
}

- (NSArray<AppPOCPageController *> *)controllersForGroup:(NSIndexPath *)group reason:(NSString *)reason {
    NSMutableArray *controllers = [NSMutableArray array];
    for (NSIndexPath *page in [self pagesOfGroup:group]) {
        [controllers addObject:[self controllerForPage:page reason:reason]];
    }
    return controllers;
}

- (void)pageControllerWillAppear:(AppPOCPageController *)controller {
    AppPOCWebView *webView = controller.webView;
    if (webView && controller.parentViewController == _pageController && [webView.page isEqual:controller.page] && webView.superview != controller.view) {
        NSLog(@"[POC] s%lu re-hosted on appearance of %@", (unsigned long)webView.slot, AppPOCDescribe(controller.page));
        [controller hostWebView:webView];
    }
}

- (void)pageControllerDidDisappear:(AppPOCPageController *)controller {
    AppPOCWebView *webView = controller.webView;
    if (webView && webView.superview == controller.view) {
        [self park:webView];
    }
}

- (NSIndexPath *)visibleGroup {
    AppPOCPageController *controller = (AppPOCPageController *)_pageController.viewControllers.firstObject;
    return controller ? [self groupStartOfPage:controller.page] : nil;
}

/// Web views of the visible pages, from left to right.
- (NSArray<AppPOCWebView *> *)visibleWebViews {
    NSMutableArray<AppPOCWebView *> *visible = [NSMutableArray array];
    for (AppPOCPageController *controller in _pageController.viewControllers) {
        if (controller.webView && [controller.webView.page isEqual:controller.page]) {
            [visible addObject:controller.webView];
        }
    }
    return visible;
}

#pragma mark - 显示与卷页

- (void)showGroup:(NSIndexPath *)group then:(dispatch_block_t)then {
    _current = group;
    [self refreshPool];
    [self waitForCurrentGroupUntil:CACurrentMediaTime() + 20 startedAt:CACurrentMediaTime() generation:_layoutGeneration then:then];
}

- (void)waitForCurrentGroupUntil:(CFTimeInterval)deadline startedAt:(CFTimeInterval)start generation:(NSUInteger)generation then:(dispatch_block_t)then {
    if (generation != _layoutGeneration) {
        NSLog(@"[POC] show of %@ abandoned by a relayout", AppPOCDescribe(_current));
        return;
    }
    BOOL ready = [self isGroupReady:_current];
    if (!ready && CACurrentMediaTime() < deadline) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf waitForCurrentGroupUntil:deadline startedAt:start generation:generation then:then];
        });
        return;
    }
    NSLog(@"[POC] show %@ after %.0f ms%@", AppPOCDescribe(_current), (CACurrentMediaTime() - start) * 1000, ready ? @"" : @" (TIMEOUT)");
    [_pageController setViewControllers:[self controllersForGroup:_current reason:@"show"] direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];
    [self refreshPool];
    if (!_relayouting) {
        [self updateAnchor];
    }
    if (then) {
        then();
    }
}

- (void)turnForward:(BOOL)forward completion:(void (^)(BOOL turned))completion {
    if (![self canTurn]) {
        completion(NO);
        return;
    }
    NSIndexPath *target = forward ? [self groupAfter:_current] : [self groupBefore:_current];
    if (!target) {
        _blockedTurns += 1;
        NSLog(@"[POC] cannot turn %@ from %@ (end or page count unknown)", forward ? @"forward" : @"backward", AppPOCDescribe(_current));
        completion(NO);
        return;
    }
    [self curlToGroup:target forward:forward reason:forward ? @"next" : @"prev" completion:completion];
}

/// Replaces the whole group (both pages of a spread) with a curl animation.
- (void)curlToGroup:(NSIndexPath *)target forward:(BOOL)forward reason:(NSString *)reason completion:(void (^)(BOOL turned))completion {
    BOOL jump = [reason isEqualToString:@"jump"];
    _turning = YES;
    _turnCompletion = completion;
    CFTimeInterval start = CACurrentMediaTime();
    NSUInteger generation = _layoutGeneration;
    UIPageViewController *pageController = _pageController;
    NSArray *controllers = [self controllersForGroup:target reason:reason];
    __weak typeof(self) weakSelf = self;
    [_pageController setViewControllers:controllers direction:forward ? UIPageViewControllerNavigationDirectionForward : UIPageViewControllerNavigationDirectionReverse animated:YES completion:^(BOOL finished) {
        typeof(self) self_ = weakSelf;
        // A retired page view controller: installPageController already completed the turn.
        if (!self_ || pageController != self_->_pageController) {
            return;
        }
        self_->_turnCompletion = nil;
        self_->_turning = NO;
        [self_ reevaluateOrientation];
        if (generation != self_->_layoutGeneration) {
            NSLog(@"[POC] turn interrupted by a relayout");
            completion(NO);
            return;
        }
        if (!jump) {
            self_->_turns += 1;
        }
        self_->_backward = !forward;
        self_->_current = [self_ groupStartOfPage:((AppPOCPageController *)self_->_pageController.viewControllers.firstObject).page];
        NSLog(@"[POC] %@ to %@ in %.0f ms", jump ? @"curled" : @"turned", AppPOCDescribe(self_->_current), (CACurrentMediaTime() - start) * 1000);
        [self_ refreshPool];
        [self_ updateAnchor];
        completion(YES);
    }];
}

// UIKit only allows the current orientation while a curl animates, so a device rotation during a
// turn is dropped; ask it to look at the device orientation again once the turn is over.
- (void)reevaluateOrientation {
    if (@available(iOS 16.0, *)) {
        [self setNeedsUpdateOfSupportedInterfaceOrientations];
    } else {
        [UIViewController attemptRotationToDeviceOrientation];
    }
}

- (void)pageGesture:(UIGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        _gestureStartedAt = CACurrentMediaTime();
        NSLog(@"[POC] gesture %@ began", NSStringFromClass(recognizer.class));
    }
}

#pragma mark - UIPageViewController 代理

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerBeforeViewController:(UIViewController *)viewController {
    if (pageViewController != _pageController || _relayouting) {
        return nil;
    }
    NSIndexPath *page = [self pageBefore:((AppPOCPageController *)viewController).page];
    if (!page) {
        NSLog(@"[POC] before %@: none", AppPOCDescribe(((AppPOCPageController *)viewController).page));
        return nil;
    }
    return [self controllerForPage:page reason:@"gesture"];
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerAfterViewController:(UIViewController *)viewController {
    if (pageViewController != _pageController || _relayouting) {
        return nil;
    }
    NSIndexPath *page = [self pageAfter:((AppPOCPageController *)viewController).page];
    if (!page) {
        NSLog(@"[POC] after %@: none", AppPOCDescribe(((AppPOCPageController *)viewController).page));
        return nil;
    }
    return [self controllerForPage:page reason:@"gesture"];
}

- (void)pageViewController:(UIPageViewController *)pageViewController willTransitionToViewControllers:(NSArray<UIViewController *> *)pendingViewControllers {
    if (pageViewController == _pageController) {
        _pageTransitioning = YES;
    }
    NSMutableArray *pages = [NSMutableArray array];
    for (AppPOCPageController *controller in pendingViewControllers) {
        [pages addObject:AppPOCDescribe(controller.page)];
    }
    NSLog(@"[POC] gesture transition to %@", [pages componentsJoinedByString:@" "]);
}

- (void)pageViewController:(UIPageViewController *)pageViewController didFinishAnimating:(BOOL)finished previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers transitionCompleted:(BOOL)completed {
    if (pageViewController == _pageController) {
        _pageTransitioning = NO;
        [self reevaluateOrientation];
    }
    if (pageViewController != _pageController || _relayouting) {
        return;
    }
    if (completed) {
        _turns += 1;
        NSIndexPath *previous = _current;
        _current = [self groupStartOfPage:((AppPOCPageController *)pageViewController.viewControllers.firstObject).page];
        _backward = [_current compare:previous] == NSOrderedAscending;
        NSLog(@"[POC] gesture turned to %@ in %.0f ms", AppPOCDescribe(_current), (CACurrentMediaTime() - _gestureStartedAt) * 1000);
        [self updateAnchor];
    } else {
        NSLog(@"[POC] gesture cancelled, still on %@", AppPOCDescribe(_current));
    }
    [self refreshPool];
}

#pragma mark - WebView 配置与脚本

- (AppPOCWebView *)makeWebViewWithSlot:(NSUInteger)slot {
    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    RDPublicationResourceHandler *handler = [[RDPublicationResourceHandler alloc] initWithPublication:_publication];
    [_handlers addObject:handler];
    [configuration setURLSchemeHandler:handler forURLScheme:RDPublicationURLScheme];
    configuration.dataDetectorTypes = WKDataDetectorTypeNone;
    if (@available(iOS 18.0, *)) {
        if (!_systemEditingActions) {
            configuration.writingToolsBehavior = UIWritingToolsBehaviorNone;
        }
    }
    [configuration.userContentController addScriptMessageHandler:_messageHandler name:AppPOCMessageName];

    AppPOCWebView *webView = [[AppPOCWebView alloc] initWithFrame:CGRectMake(0, 0, _pageSize.width, _pageSize.height) configuration:configuration];
    webView.slot = slot;
    webView.chapter = -1;
    webView.editingActions = _editingActions;
    webView.showsSystemEditingActions = _systemEditingActions;
    __weak typeof(self) weakSelf = self;
    webView.onEditingAction = ^(AppPOCWebView *source, RDEditingAction *action) {
        [weakSelf performEditingAction:action inWebView:source];
    };
    [self installUserScriptsInWebView:webView];
    webView.navigationDelegate = self;
    webView.opaque = NO;
    webView.backgroundColor = UIColor.clearColor;
    webView.allowsLinkPreview = NO;
    webView.scrollView.backgroundColor = UIColor.clearColor;
    webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    webView.scrollView.scrollEnabled = NO;
    webView.scrollView.bounces = NO;
    webView.scrollView.showsHorizontalScrollIndicator = NO;
    webView.scrollView.showsVerticalScrollIndicator = NO;
    webView.autoresizingMask = UIViewAutoresizingNone;
    if (@available(iOS 16.4, *)) {
        webView.inspectable = YES;
    }
    [_parking addSubview:webView];
    return webView;
}

/// Same configuration as RDEPUBNavigatorViewController, from the current preferences.
- (NSString *)configScript {
    NSDictionary *config = @{
        @"layout" : @"reflowable",
        @"preferences" : _preferences.JSON,
        @"css" : RDNavigatorResourceString(@"readium-navigator.css") ?: @"",
    };
    return [NSString stringWithFormat:@"window.__readiumConfig = %@;", RDJSONStringify(config, NO) ?: @"{}"];
}

/// The configuration script carries the preferences: installed again when they change, for the
/// next documents loaded.
- (void)installUserScriptsInWebView:(AppPOCWebView *)webView {
    WKUserContentController *controller = webView.configuration.userContentController;
    [controller removeAllUserScripts];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:AppPOCEarlyScript injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:[self configScript] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:_navigatorScript injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES]];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:AppPOCScript injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES]];
}

#pragma mark - WebView 复用与预加载

- (BOOL)isHosted:(AppPOCWebView *)webView {
    return webView.superview != nil && webView.superview != _parking;
}

- (void)park:(AppPOCWebView *)webView {
    CGRect frame = webView.frame;
    frame.origin = CGPointZero;
    webView.frame = frame;
    [_parking addSubview:webView];
}

- (AppPOCWebView *)webViewForPage:(NSIndexPath *)page {
    for (AppPOCWebView *webView in _pool) {
        if ([webView.page isEqual:page]) {
            return webView;
        }
    }
    return nil;
}

- (AppPOCWebView *)freeWebViewForPage:(NSIndexPath *)page excluding:(NSSet<AppPOCWebView *> *)excluded {
    NSSet<NSIndexPath *> *desired = [NSSet setWithArray:[self desiredPages]];
    AppPOCWebView *best = nil;
    NSInteger bestScore = NSIntegerMin;
    for (AppPOCWebView *webView in _pool) {
        if ([excluded containsObject:webView] || [self isHosted:webView]) {
            continue;
        }
        NSInteger score = 0;
        if (webView.chapter == page.section) {
            score += webView.loaded ? 100 : 50;
        }
        score += (webView.page && [desired containsObject:webView.page]) ? -1000 : 20;
        if (score > bestScore) {
            best = webView;
            bestScore = score;
        }
    }
    return best;
}

- (void)assignWebView:(AppPOCWebView *)webView toPage:(NSIndexPath *)page {
    webView.page = page;
    webView.serial += 1;
    webView.positioned = NO;
    if (!webView.superview) {
        [self park:webView];
    }
    if (webView.chapter == page.section) {
        if (webView.loaded) {
            [self positionWebView:webView];
        }
    } else {
        [self loadChapter:page.section inWebView:webView];
    }
}

- (void)loadChapter:(NSInteger)chapter inWebView:(AppPOCWebView *)webView {
    webView.chapter = chapter;
    webView.documentReady = NO;
    webView.loaded = NO;
    webView.positioned = NO;
    webView.token = nil;
    webView.requestedLoads += 1;
    webView.loadStartedAt = CACurrentMediaTime();
    NSURL *url = [RDPublicationResourceHandler URLForHREF:_publication.readingOrder[(NSUInteger)chapter].href];
    [webView loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)positionWebView:(AppPOCWebView *)webView {
    NSIndexPath *page = webView.page;
    if (!page || !webView.loaded || page.item == AppPOCLastPage) {
        return;
    }
    NSUInteger serial = webView.serial;
    NSInteger item = page.item;
    CFTimeInterval start = CACurrentMediaTime();
    __weak AppPOCWebView *weakWebView = webView;
    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:[NSString stringWithFormat:@"__poc.goToPage(%ld)", (long)item] completionHandler:^(id result, NSError *error) {
        AppPOCWebView *strongWebView = weakWebView;
        typeof(self) self_ = weakSelf;
        if (!strongWebView || !self_ || strongWebView.serial != serial) {
            return;
        }
        double elapsed = (CACurrentMediaTime() - start) * 1000;
        self_->_positionings += 1;
        self_->_positioningTotal += elapsed;
        self_->_positioningMax = MAX(self_->_positioningMax, elapsed);
        strongWebView.positioned = !error && [result respondsToSelector:@selector(integerValue)] && [result integerValue] == item;
        if (!strongWebView.positioned) {
            NSLog(@"[POC] s%lu failed to position on %@: %@ %@", (unsigned long)strongWebView.slot, AppPOCDescribe(page), result, error.localizedDescription ?: @"");
        }
    }];
}

/// Pages that should have a positioned web view, by priority: current, next, previous, then the
/// group after next (or before previous, when the last turn was backward).
- (NSArray<NSIndexPath *> *)desiredPages {
    if (!_current) {
        return @[];
    }
    NSIndexPath *next = [self groupAfter:_current];
    NSIndexPath *previous = [self groupBefore:_current];
    NSIndexPath *next2 = next ? [self groupAfter:next] : nil;
    NSIndexPath *previous2 = previous ? [self groupBefore:previous] : nil;
    // Double page: the last spread of the previous chapter is unknown until it is paginated,
    // probe it with a web view on its last page, with the priority of the previous group.
    NSIndexPath *probe = nil;
    if (_double && !previous && _current.item == 0 && _current.section > 0 && [self rawCountOfChapter:_current.section - 1] < 0) {
        probe = AppPOCPage(_current.section - 1, AppPOCLastPage);
    }
    NSArray *ahead = _backward ? @[ previous2 ?: NSNull.null, next2 ?: NSNull.null ] : @[ next2 ?: NSNull.null, previous2 ?: NSNull.null ];
    NSMutableArray<NSIndexPath *> *pages = [NSMutableArray array];
    for (id group in [@[ _current, next ?: NSNull.null, previous ?: probe ?: NSNull.null ] arrayByAddingObjectsFromArray:ahead]) {
        if (![group isKindOfClass:NSIndexPath.class]) {
            continue;
        }
        for (NSIndexPath *page in (group == probe ? @[ probe ] : [self pagesOfGroup:group])) {
            if (pages.count < _poolSize && ![self isBlankPage:page] && ![pages containsObject:page]) {
                [pages addObject:page];
            }
        }
    }
    return pages;
}

- (BOOL)isGroupReady:(NSIndexPath *)group {
    for (NSIndexPath *page in [self pagesOfGroup:group]) {
        if ([self rawCountOfChapter:page.section] < 0) {
            return NO;
        }
        if ([self isBlankPage:page]) {
            continue;
        }
        AppPOCWebView *webView = [self webViewForPage:page];
        if (!(webView.loaded && webView.positioned)) {
            return NO;
        }
    }
    return YES;
}

- (void)refreshPool {
    if (!_current) {
        return;
    }
    NSArray<NSIndexPath *> *desired = [self desiredPages];
    NSMutableSet<AppPOCWebView *> *claimed = [NSMutableSet set];
    NSMutableSet<AppPOCWebView *> *assigned = [NSMutableSet set];
    NSMutableArray<NSIndexPath *> *missing = [NSMutableArray array];
    for (NSIndexPath *page in desired) {
        AppPOCWebView *webView = [self webViewForPage:page];
        if (webView) {
            [claimed addObject:webView];
        } else {
            [missing addObject:page];
        }
    }
    for (AppPOCWebView *webView in _pool) {
        if (!webView.superview) {
            [self park:webView];
        }
        if ([self isHosted:webView]) {
            [claimed addObject:webView];
        }
    }
    for (NSIndexPath *page in missing) {
        AppPOCWebView *webView = [self freeWebViewForPage:page excluding:claimed];
        if (!webView) {
            webView = [self webViewToPreemptForPage:page desired:desired excluding:assigned];
        }
        if (!webView) {
            break;
        }
        [claimed addObject:webView];
        [assigned addObject:webView];
        BOOL reuse = webView.chapter == page.section;
        NSLog(@"[POC] pool s%lu %@ -> %@ (%@)", (unsigned long)webView.slot, AppPOCDescribe(webView.page), AppPOCDescribe(page), reuse ? @"reposition" : @"load chapter");
        [self assignWebView:webView toPage:page];
    }
}

/// No free web view: takes the one of a lower priority desired page (e.g. after a jump moved the
/// current group, the pages around the former destination), preferably with the chapter loaded.
- (AppPOCWebView *)webViewToPreemptForPage:(NSIndexPath *)page desired:(NSArray<NSIndexPath *> *)desired excluding:(NSSet<AppPOCWebView *> *)excluded {
    NSUInteger priority = [desired indexOfObject:page];
    AppPOCWebView *best = nil;
    NSInteger bestScore = NSIntegerMin;
    for (AppPOCWebView *webView in _pool) {
        NSUInteger index = webView.page ? [desired indexOfObject:webView.page] : NSNotFound;
        if ([excluded containsObject:webView] || [self isHosted:webView] || index == NSNotFound || index <= priority) {
            continue;
        }
        NSInteger score = (NSInteger)index + (webView.chapter == page.section && webView.loaded ? 1000 : 0);
        if (score > bestScore) {
            best = webView;
            bestScore = score;
        }
    }
    return best;
}

- (void)resolveLastPageOfChapter:(NSInteger)chapter {
    NSInteger raw = [self rawCountOfChapter:chapter];
    NSIndexPath *placeholder = AppPOCPage(chapter, AppPOCLastPage);
    NSIndexPath *resolved = AppPOCPage(chapter, MAX(0, raw - 1));
    for (AppPOCWebView *webView in _pool) {
        if ([webView.page isEqual:placeholder]) {
            webView.page = resolved;
        }
    }
    for (AppPOCPageController *controller in _controllers) {
        if ([controller.page isEqual:placeholder]) {
            controller.page = resolved;
            controller.badge = [controller.badge stringByReplacingOccurrencesOfString:AppPOCDescribe(placeholder) withString:AppPOCDescribe(resolved)];
        }
    }
    if ([_current isEqual:placeholder]) {
        _current = resolved;
    }
}

#pragma mark - 章节加载与测量

- (void)webViewDidBecomeReady:(AppPOCWebView *)webView pageCount:(NSInteger)count {
    webView.loaded = YES;
    NSInteger chapter = webView.chapter;
    NSInteger known = [self rawCountOfChapter:chapter];
    if (known >= 0 && known != count) {
        _layoutChanges += 1;
        NSLog(@"[POC] s%lu PAGE COUNT MISMATCH c%ld: %ld (known) vs %ld", (unsigned long)webView.slot, (long)chapter, (long)known, (long)count);
    }
    _pageCounts[@(chapter)] = @(count);
    NSLog(@"[POC] s%lu ready c%ld pages=%ld in %.0f ms (loads %lu/%lu)", (unsigned long)webView.slot, (long)chapter, (long)count, (CACurrentMediaTime() - webView.loadStartedAt) * 1000, (unsigned long)webView.loadStarts, (unsigned long)webView.requestedLoads);
    __weak AppPOCWebView *weakWebView = webView;
    [webView evaluateJavaScript:@"__poc.token" completionHandler:^(id result, NSError *error) {
        weakWebView.token = [result isKindOfClass:NSString.class] ? result : nil;
    }];
    [self resolveLastPageOfChapter:chapter];
    if (webView.page && [self isBlankPage:webView.page]) {
        webView.page = nil;
    }
    [self positionWebView:webView];
    [self computeAnchorOffset];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf refreshPool];
    });
}

/// Paginates once the web view has its current width: after a resize, the viewport of the web
/// content process is updated asynchronously.
- (void)measureWebView:(AppPOCWebView *)webView attempt:(NSUInteger)attempt fallbackCount:(NSInteger)fallback {
    NSUInteger generation = _layoutGeneration;
    NSUInteger loads = webView.requestedLoads;
    __weak AppPOCWebView *weakWebView = webView;
    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:@"__poc.layout()" completionHandler:^(id result, NSError *error) {
        AppPOCWebView *strongWebView = weakWebView;
        typeof(self) self_ = weakSelf;
        if (!strongWebView || !self_ || generation != self_->_layoutGeneration || loads != strongWebView.requestedLoads) {
            return;
        }
        NSDictionary *layout = [result isKindOfClass:NSString.class] ? RDJSONParse(result) : nil;
        double width = [layout[@"width"] doubleValue];
        BOOL matches = [layout isKindOfClass:NSDictionary.class] && fabs(width - self_->_pageSize.width) < 1;
        if (!matches && attempt < 100) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf measureWebView:strongWebView attempt:attempt + 1 fallbackCount:fallback];
            });
            return;
        }
        if (!matches) {
            NSLog(@"[POC] s%lu viewport width %.0f instead of %.0f: %@", (unsigned long)strongWebView.slot, width, self_->_pageSize.width, error.localizedDescription ?: @"");
        }
        NSInteger count = [layout isKindOfClass:NSDictionary.class] ? [layout[@"pageCount"] integerValue] : fallback;
        [self_ webViewDidBecomeReady:strongWebView pageCount:MAX(count, 1)];
    }];
}

#pragma mark - 脚本消息与正文交互

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    AppPOCWebView *webView = (AppPOCWebView *)message.webView;
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : nil;
    if (![webView isKindOfClass:AppPOCWebView.class] || !body) {
        return;
    }
    NSString *type = body[@"type"];
    if ([type isEqualToString:@"ready"]) {
        NSURL *expected = webView.chapter >= 0 ? [RDPublicationResourceHandler URLForHREF:_publication.readingOrder[(NSUInteger)webView.chapter].href] : nil;
        if (![message.frameInfo.request.URL.path isEqualToString:expected.path]) {
            NSLog(@"[POC] s%lu ignored stale ready of %@", (unsigned long)webView.slot, message.frameInfo.request.URL.path);
            return;
        }
        webView.documentReady = YES;
        // The preferences may have changed while the document was loading; the decorations may
        // change the pagination (paragraph badges): both before the measure, evaluated in order.
        NSString *preferences = RDJSONStringify(_preferences.JSON, NO) ?: @"{}";
        [webView evaluateJavaScript:[NSString stringWithFormat:@"__poc.setPreferences(%@)", preferences] completionHandler:nil];
        for (NSString *group in _decorations) {
            [self sendDecorationsInGroup:group toWebView:webView];
        }
        [self measureWebView:webView attempt:0 fallbackCount:[body[@"pageCount"] integerValue]];
    } else if (!webView.documentReady) {
        return;
    } else if ([type isEqualToString:@"tap"]) {
        [self handleTapAtPoint:[webView convertPoint:CGPointMake([body[@"x"] doubleValue], [body[@"y"] doubleValue]) toView:self.view]];
    } else if ([type isEqualToString:@"decorationActivated"]) {
        [self handleDecorationActivated:body inWebView:webView];
    } else if ([type isEqualToString:@"decorationBadgeActivated"]) {
        [self handleDecorationBadgeActivated:body inWebView:webView];
    } else if ([type isEqualToString:@"pocLayout"]) {
        NSInteger count = [body[@"pageCount"] integerValue];
        NSInteger known = [self rawCountOfChapter:webView.chapter];
        NSLog(@"[POC] s%lu layout changed after ready: c%ld scrollWidth=%@ pages %ld -> %ld", (unsigned long)webView.slot, (long)webView.chapter, body[@"scrollWidth"], (long)known, (long)count);
        if (count != known) {
            _layoutChanges += 1;
            _pageCounts[@(webView.chapter)] = @(count);
        }
    } else if ([type isEqualToString:@"pocSelection"]) {
        BOOL active = [body[@"active"] boolValue];
        NSLog(@"[POC] s%lu selection %@, page turn gestures %@", (unsigned long)webView.slot, active ? @"started" : @"ended", active ? @"disabled" : @"enabled");
        _selecting = active;
        [self updatePageGestures];
    } else if ([type isEqualToString:@"pocLink"] || [type isEqualToString:@"link"]) {
        [self openContentLinkURL:[NSURL URLWithString:body[@"href"] ?: @""] from:webView];
    } else if ([type isEqualToString:@"footnote"]) {
        [self presentFootnote:body[@"text"]];
    } else if ([type isEqualToString:@"log"]) {
        NSLog(@"[POC] s%lu js: %@", (unsigned long)webView.slot, body[@"message"]);
    }
}

/// A link tapped in the content: a resource of the publication is reached with a jump (the whole
/// spread changes), other URLs are opened outside.
- (void)openContentLinkURL:(NSURL *)url from:(AppPOCWebView *)webView {
    NSString *href = url ? [RDPublicationResourceHandler HREFForURL:url] : nil;
    NSLog(@"[POC] s%lu link tapped on %@: %@", (unsigned long)webView.slot, AppPOCDescribe(webView.page), href ?: url.absoluteString);
    if (href) {
        RDLink *link = [_publication linkWithHREF:[RDHREF pathOfHREF:href]];
        [self jumpToLink:link ? [link copyWithHREF:href] : [RDLink linkWithHREF:href] attempt:0];
    } else if ([url.scheme hasPrefix:@"http"] || [url.scheme isEqualToString:@"mailto"]) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)presentFootnote:(NSString *)text {
    if (![text isKindOfClass:NSString.class] || self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - WKNavigationDelegate

// A pooled web view only shows the chapter it was given: a link activated without the script
// (which handles the taps) is cancelled and handled as a jump too.
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyCancel);
        [self openContentLinkURL:navigationAction.request.URL from:(AppPOCWebView *)webView];
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    AppPOCWebView *poc = (AppPOCWebView *)webView;
    poc.loadStarts += 1;
    if (poc.loadStarts > poc.requestedLoads) {
        _unexpectedReloads += 1;
        NSLog(@"[POC] s%lu UNEXPECTED RELOAD (%lu starts / %lu requests)", (unsigned long)poc.slot, (unsigned long)poc.loadStarts, (unsigned long)poc.requestedLoads);
    }
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) {
        NSLog(@"[POC] s%lu load failed: %@", (unsigned long)((AppPOCWebView *)webView).slot, error.localizedDescription);
    }
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    AppPOCWebView *poc = (AppPOCWebView *)webView;
    _terminations += 1;
    NSLog(@"[POC] s%lu WEB CONTENT PROCESS TERMINATED on %@", (unsigned long)poc.slot, AppPOCDescribe(poc.page));
    NSIndexPath *page = poc.page;
    poc.chapter = -1;
    poc.documentReady = NO;
    poc.loaded = NO;
    if (page) {
        [self assignWebView:poc toPage:page];
    }
}

#pragma mark - 高亮与段评装饰

- (CGRect)viewRectFromScriptRect:(NSDictionary *)rect inWebView:(AppPOCWebView *)webView {
    if (![rect isKindOfClass:NSDictionary.class]) {
        return CGRectZero;
    }
    CGRect frame = CGRectMake([rect[@"x"] doubleValue], [rect[@"y"] doubleValue], [rect[@"width"] doubleValue], [rect[@"height"] doubleValue]);
    return [webView convertRect:frame toView:self.view];
}

- (void)handleDecorationActivated:(NSDictionary *)body inWebView:(AppPOCWebView *)webView {
    NSString *group = body[@"group"];
    NSString *identifier = body[@"id"];
    if (![group isKindOfClass:NSString.class] || ![identifier isKindOfClass:NSString.class]) {
        return;
    }
    if (![group isEqualToString:AppPOCHighlightsGroup] && ![group isEqualToString:AppPOCCommentsGroup]) {
        return;
    }
    AppHighlight *highlight = [self highlightWithIdentifier:identifier];
    if (highlight) {
        [self presentHighlight:highlight fromRect:[self viewRectFromScriptRect:body[@"rect"] inWebView:webView]];
    }
}

- (void)handleDecorationBadgeActivated:(NSDictionary *)body inWebView:(AppPOCWebView *)webView {
    NSString *group = body[@"group"];
    NSArray *identifiers = body[@"ids"];
    if (![group isEqualToString:AppPOCCommentsGroup] || ![identifiers isKindOfClass:NSArray.class]) {
        return;
    }
    NSMutableArray<AppHighlight *> *comments = [NSMutableArray array];
    for (id identifier in identifiers) {
        AppHighlight *highlight = [identifier isKindOfClass:NSString.class] ? [self highlightWithIdentifier:identifier] : nil;
        if (highlight.note) {
            [comments addObject:highlight];
        }
    }
    NSLog(@"[POC] paragraph badge tapped: %lu comment(s)", (unsigned long)comments.count);
    CGRect rect = [self viewRectFromScriptRect:body[@"rect"] inWebView:webView];
    if (comments.count == 1) {
        [self presentHighlight:comments.firstObject fromRect:rect];
    } else if (comments.count > 1) {
        [self presentComments:comments fromRect:rect];
    }
}

/// Decorations of every web view, as -[RDEPUBNavigatorViewController applyDecorations:inGroup:].
- (void)applyDecorations:(NSArray<RDDecoration *> *)decorations inGroup:(NSString *)group {
    _decorations[group] = [decorations copy] ?: @[];
    for (AppPOCWebView *webView in _pool) {
        if (webView.documentReady) {
            [self sendDecorationsInGroup:group toWebView:webView];
        }
    }
}

- (void)sendDecorationsInGroup:(NSString *)group toWebView:(AppPOCWebView *)webView {
    if (webView.chapter < 0 || webView.chapter >= [self chapterCount]) {
        return;
    }
    NSString *href = _publication.readingOrder[(NSUInteger)webView.chapter].href;
    NSMutableArray *json = [NSMutableArray array];
    for (RDDecoration *decoration in _decorations[group]) {
        if ([[RDHREF pathOfHREF:decoration.locator.href] isEqualToString:href]) {
            [json addObject:[decoration scriptJSON]];
        }
    }
    NSDictionary *options = @{ @"badges" : @([_badgeGroups containsObject:group]) };
    NSString *arguments = RDJSONStringify(@[ group, json, options ], NO) ?: @"[]";
    [webView evaluateJavaScript:[NSString stringWithFormat:@"readium.setDecorations.apply(null, %@)", arguments] completionHandler:nil];
}

- (void)reloadHighlights {
    NSMutableArray<RDDecoration *> *highlights = [NSMutableArray array];
    NSMutableArray<RDDecoration *> *comments = [NSMutableArray array];
    for (AppHighlight *highlight in [AppLibrary.sharedLibrary highlightsForBook:_book]) {
        if (highlight.note) {
            [comments addObject:[[RDDecoration alloc] initWithIdentifier:highlight.identifier locator:highlight.locator style:RDDecorationStyleUnderline tint:UIColor.systemOrangeColor userInfo:nil]];
        } else {
            [highlights addObject:[RDDecoration highlightWithIdentifier:highlight.identifier locator:highlight.locator tint:UIColor.systemYellowColor]];
        }
    }
    [self applyDecorations:highlights inGroup:AppPOCHighlightsGroup];
    [self applyDecorations:comments inGroup:AppPOCCommentsGroup];
}

- (AppHighlight *)highlightWithIdentifier:(NSString *)identifier {
    for (AppHighlight *highlight in [AppLibrary.sharedLibrary highlightsForBook:_book]) {
        if ([highlight.identifier isEqualToString:identifier]) {
            return highlight;
        }
    }
    return nil;
}

#pragma mark - 选区菜单与段评

/// Selection of a web view, as -[RDEPUBNavigatorViewController currentSelectionWithCompletion:].
- (void)selectionInWebView:(AppPOCWebView *)webView completion:(void (^)(RDSelection *_Nullable selection))completion {
    NSInteger chapter = webView.chapter;
    if (!webView || !webView.documentReady || chapter < 0 || chapter >= [self chapterCount]) {
        completion(nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:@"readium.getSelection()" completionHandler:^(id result, NSError *error) {
        typeof(self) self_ = weakSelf;
        NSDictionary *info = [result isKindOfClass:NSDictionary.class] ? result : nil;
        NSDictionary *text = info[@"text"];
        if (!self_ || ![text isKindOfClass:NSDictionary.class] || webView.chapter != chapter) {
            completion(nil);
            return;
        }
        RDLocator *locator = [[self_ locatorAtChapter:chapter progression:[info[@"progression"] doubleValue]] copyWithText:[RDLocatorText textWithJSON:text]];
        completion([[RDSelection alloc] initWithLocator:locator frame:[self_ viewRectFromScriptRect:info[@"rect"] inWebView:webView]]);
    }];
}

- (void)performEditingAction:(RDEditingAction *)action inWebView:(AppPOCWebView *)webView {
    __weak typeof(self) weakSelf = self;
    [self selectionInWebView:webView completion:^(RDSelection *selection) {
        if (selection) {
            [weakSelf didPerformEditingAction:action selection:selection];
        }
    }];
}

/// Same actions as -[AppReaderViewController navigator:didPerformEditingAction:selection:].
- (void)didPerformEditingAction:(RDEditingAction *)action selection:(RDSelection *)selection {
    NSString *text = selection.locator.text.highlight ?: @"";
    NSLog(@"[POC] editing action %@ on [%@]", action.identifier, text);
    if ([action.identifier isEqualToString:AppPOCCopyAction]) {
        UIPasteboard.generalPasteboard.string = text;
        [self clearSelection];
    } else if ([action.identifier isEqualToString:AppPOCHighlightAction]) {
        [AppLibrary.sharedLibrary addHighlightWithLocator:selection.locator toBook:_book];
        [self clearSelection];
        [self reloadHighlights];
    } else if ([action.identifier isEqualToString:AppPOCShareAction]) {
        [self shareText:text fromRect:selection.frame];
    } else if ([action.identifier isEqualToString:AppPOCCommentAction]) {
        [self presentCommentEditorForSelection:selection];
    }
}

- (void)clearSelection {
    for (AppPOCWebView *webView in _pool) {
        if (webView.documentReady) {
            [webView evaluateJavaScript:@"readium.clearSelection()" completionHandler:nil];
        }
    }
}

/// `rect` is in the view, empty for its center.
- (CGRect)sourceRectForRect:(CGRect)rect {
    return CGRectIsEmpty(rect) ? CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1) : rect;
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
    activity.popoverPresentationController.sourceRect = [self sourceRectForRect:frame];
    [self presentViewController:activity animated:YES completion:nil];
}

- (void)paragraphForSelection:(RDSelection *)selection completion:(void (^)(RDSelection *_Nullable paragraph, NSError *_Nullable error))completion {
    AppPOCWebView *source = nil;
    for (AppPOCWebView *webView in [self visibleWebViews]) {
        NSInteger chapter = webView.chapter;
        if (webView.documentReady && chapter >= 0 && chapter < [self chapterCount] &&
            [[RDHREF pathOfHREF:selection.locator.href] isEqualToString:[RDHREF pathOfHREF:_publication.readingOrder[(NSUInteger)chapter].href]]) {
            source = webView;
            break;
        }
    }
    if (!source) {
        completion(nil, nil);
        return;
    }
    NSInteger chapter = source.chapter;
    [YiWebTextHandle paragraphSelectionForSelection:selection evaluator:^(NSString *script, YiWebTextEvaluationCompletion callback) {
        if (!source.documentReady || source.chapter != chapter) {
            callback(nil, nil);
            return;
        }
        [source evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
            callback(source.documentReady && source.chapter == chapter ? result : nil, error);
        }];
    } completion:completion];
}

- (void)presentCommentEditorForSelection:(RDSelection *)selection {
    __weak typeof(self) weakSelf = self;
    [self paragraphForSelection:selection completion:^(RDSelection *paragraph, NSError *error) {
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
    sheet.popoverPresentationController.sourceRect = [self sourceRectForRect:rect];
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
    sheet.popoverPresentationController.sourceRect = [self sourceRectForRect:rect];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - 调试浮层与统计

- (BOOL)showsDebugOverlay {
    return _debugOverlay;
}

- (void)updateHUD {
    NSMutableArray<NSString *> *slots = [NSMutableArray array];
    for (AppPOCWebView *webView in _pool) {
        NSString *state = webView.loaded ? (webView.positioned ? @"✓" : @"~") : (webView.chapter >= 0 ? @"…" : @"·");
        [slots addObject:[NSString stringWithFormat:@"s%lu %@%@%@", (unsigned long)webView.slot, AppPOCDescribe(webView.page), state, [self isHosted:webView] ? @"H" : @""]];
    }
    _hud.text = [NSString stringWithFormat:@"%@%@ pool %lu | 当前 %@ | 请求 %lu 未就绪 %lu 阻塞 %lu | 重载 %lu 崩溃 %lu 重排 %lu 旋转 %lu | %.0fMB\n%@",
                 _double ? @"双页" : @"单页", _relayouting ? @"(重排中)" : @"", (unsigned long)_poolSize, AppPOCDescribe(_current),
                 (unsigned long)_requests, (unsigned long)_notReady, (unsigned long)_blockedTurns,
                 (unsigned long)_unexpectedReloads, (unsigned long)_terminations, (unsigned long)_layoutChanges, (unsigned long)_relayouts,
                 AppPOCFootprintMB(), [slots componentsJoinedByString:@"  "]];
}

- (void)logStats {
    UIWindow *window = self.view.window;
    NSMutableArray<NSString *> *locks = [NSMutableArray array];
    for (NSString *key in @[ @"isInterfaceAutorotationDisabled" ]) {
        SEL selector = NSSelectorFromString(key);
        if ([window respondsToSelector:selector]) {
            [locks addObject:[NSString stringWithFormat:@"%@=%@", key, [window valueForKey:key]]];
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [locks addObject:[NSString stringWithFormat:@"ignoringEvents=%d", UIApplication.sharedApplication.isIgnoringInteractionEvents]];
#pragma clang diagnostic pop
    NSLog(@"[POC] locks turning=%d gesture=%d sizeTransition=%d relayouting=%d %@", _turning, _pageTransitioning, _sizeTransitioning, _relayouting, [locks componentsJoinedByString:@" "]);
    NSLog(@"[POC] stats mode=%@ pool=%lu current=%@ turns=%lu requests=%lu notReady=%lu blocked=%lu unexpectedReloads=%lu terminations=%lu layoutChanges=%lu repositions=%lu avg=%.1fms max=%.1fms footprint=%.1fMB",
          _double ? @"double" : @"single", (unsigned long)_poolSize, AppPOCDescribe(_current), (unsigned long)_turns,
          (unsigned long)_requests, (unsigned long)_notReady, (unsigned long)_blockedTurns, (unsigned long)_unexpectedReloads,
          (unsigned long)_terminations, (unsigned long)_layoutChanges, (unsigned long)_positionings,
          _positionings ? _positioningTotal / _positionings : 0, _positioningMax, AppPOCFootprintMB());
}

#pragma mark - 分页一致性检查

- (void)checkWithCompletion:(dispatch_block_t)completion {
    NSMutableArray<AppPOCWebView *> *views = [NSMutableArray array];
    for (AppPOCWebView *webView in _pool) {
        if (webView.loaded) {
            [views addObject:webView];
        }
    }
    if (views.count == 0) {
        NSLog(@"[POC] check: no loaded web view");
        completion();
        return;
    }
    NSMutableDictionary<NSNumber *, NSDictionary *> *states = [NSMutableDictionary dictionary];
    __block NSUInteger pending = views.count;
    __weak typeof(self) weakSelf = self;
    for (AppPOCWebView *webView in views) {
        [webView evaluateJavaScript:@"__poc.state()" completionHandler:^(id result, NSError *error) {
            NSDictionary *state = [result isKindOfClass:NSString.class] ? RDJSONParse(result) : nil;
            states[@(webView.slot)] = [state isKindOfClass:NSDictionary.class] ? state : @{ @"error" : error.localizedDescription ?: @"invalid state" };
            if (--pending == 0) {
                [weakSelf summarizeCheck:states views:views];
                completion();
            }
        }];
    }
}

- (void)summarizeCheck:(NSDictionary<NSNumber *, NSDictionary *> *)states views:(NSArray<AppPOCWebView *> *)views {
    NSMutableDictionary<NSNumber *, NSMutableArray<NSDictionary *> *> *byChapter = [NSMutableDictionary dictionary];
    NSUInteger tokenMismatches = 0;
    NSUInteger positionMismatches = 0;
    for (AppPOCWebView *webView in views) {
        NSDictionary *state = states[@(webView.slot)];
        if (state[@"error"]) {
            NSLog(@"[POC] check s%lu error: %@", (unsigned long)webView.slot, state[@"error"]);
            continue;
        }
        BOOL tokenOK = webView.token && [state[@"token"] isEqual:webView.token];
        if (!tokenOK) {
            tokenMismatches += 1;
        }
        NSInteger visible = [state[@"visible"] integerValue];
        BOOL positionOK = !webView.page || !webView.positioned || visible == webView.page.item;
        if (!positionOK) {
            positionMismatches += 1;
        }
        NSString *starts = state[@"starts"];
        NSLog(@"[POC] check s%lu c%ld page=%@ visible=%ld pages=%@ width=%@ images=%@ token=%@ position=%@ starts=[%@]",
              (unsigned long)webView.slot, (long)webView.chapter, AppPOCDescribe(webView.page), (long)visible, state[@"pageCount"], state[@"width"],
              state[@"images"], tokenOK ? @"ok" : @"CHANGED", positionOK ? @"ok" : @"WRONG",
              starts.length > 120 ? [[starts substringToIndex:120] stringByAppendingString:@"…"] : starts);
        NSMutableArray *list = byChapter[@(webView.chapter)] ?: [NSMutableArray array];
        [list addObject:@{ @"slot" : @(webView.slot), @"starts" : starts ?: @"" }];
        byChapter[@(webView.chapter)] = list;
    }
    BOOL consistent = YES;
    NSUInteger compared = 0;
    for (NSNumber *chapter in byChapter) {
        NSArray<NSDictionary *> *list = byChapter[chapter];
        NSArray<NSString *> *reference = [list.firstObject[@"starts"] componentsSeparatedByString:@","];
        for (NSUInteger i = 1; i < list.count; i++) {
            compared += 1;
            NSArray<NSString *> *other = [list[i][@"starts"] componentsSeparatedByString:@","];
            if (![other isEqualToArray:reference]) {
                consistent = NO;
                NSUInteger index = 0;
                while (index < MIN(other.count, reference.count) && [other[index] isEqualToString:reference[index]]) {
                    index += 1;
                }
                NSLog(@"[POC] check PAGINATION DIFFERS c%@ s%@ vs s%@: %lu vs %lu pages, first difference at page %lu", chapter, list.firstObject[@"slot"], list[i][@"slot"], (unsigned long)reference.count, (unsigned long)other.count, (unsigned long)index);
            }
        }
    }
    NSLog(@"[POC] check summary: views=%lu chapters=%lu comparedPairs=%lu paginationConsistent=%@ tokenMismatches=%lu positionMismatches=%lu",
          (unsigned long)views.count, (unsigned long)byChapter.count, (unsigned long)compared, consistent ? @"YES" : @"NO",
          (unsigned long)tokenMismatches, (unsigned long)positionMismatches);
    [self logStats];
}

#pragma mark - 自动化命令

/// Steps: `wait:S`, `speed:X` (window layer speed, slows animations down for screenshots),
/// `next`, `prev`, `rapid:N[:D]`, `rapidback:N[:D]` (N turns, D seconds between them),
/// `goto:C[:P]`, `check` (pagination / reload / position check), `stats`, `mark:NAME`,
/// `rotate:L|P` (landscape / portrait, continues once the relayout is done), `flip:L|P` (rotation
/// request without waiting nor retrying), `turn` (forward,
/// without waiting for the animation), `reload` (reloads the chapters of the pool at the current
/// page size, a page count different from the relayout is logged as a mismatch), `toc:N` (jumps to
/// the entry N of the table of contents), `link:HREF` (jumps to an HREF, with its fragment),
/// `click:HREF` (clicks a link to HREF, relative to the chapter, added to the visible left page),
/// `clicknote` (clicks the first footnote reference of the visible pages), `selectover` (selects
/// from the left page into the next column, then scrolls as the selection autoscroll would; the
/// selection and the scroll position are logged).
/// As the `-AppAutoSteps` of AppReaderViewController: `theme:dark|sepia|light`, `font:S`, `bars:0|1`,
/// `settings`, `outline`, `searchui`, `dismiss`, `search:Q`, `highlight:Q` (highlights the first
/// result), `select[:A-B]`, `menu` (logs the items of the selection menu), `action:ID`,
/// `paragraphcheck`, `comment:TEXT`, `unmark:TEXT` (removes the highlights of this note or text), `badge:N`,
/// `progress:P` (total progression, as the slider), `tap:X` (fraction of the width), `log` (current
/// page, progress and saved location).
- (void)runNextStep {
    if (_stepIndex >= _steps.count) {
        if (_steps.count > 0) {
            NSLog(@"[POC] steps done");
        }
        return;
    }
    NSString *step = _steps[_stepIndex++];
    NSArray<NSString *> *parts = [step componentsSeparatedByString:@":"];
    NSString *name = parts.firstObject;
    double argument = parts.count > 1 ? parts[1].doubleValue : 0;
    double argument2 = parts.count > 2 ? parts[2].doubleValue : 0;
    NSLog(@"[POC] step %@", step);
    __weak typeof(self) weakSelf = self;
    void (^continueAfter)(double) = ^(double delay) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runNextStep];
        });
    };
    if ([name isEqualToString:@"wait"]) {
        continueAfter(argument);
    } else if ([name isEqualToString:@"speed"]) {
        self.view.window.layer.speed = argument > 0 ? (float)argument : 1;
        continueAfter(0.1);
    } else if ([name isEqualToString:@"next"] || [name isEqualToString:@"prev"]) {
        [self turnForward:[name isEqualToString:@"next"] completion:^(BOOL turned) {
            continueAfter(0.3);
        }];
    } else if ([name isEqualToString:@"rapid"] || [name isEqualToString:@"rapidback"]) {
        NSDictionary *base = @{ @"requests" : @(_requests), @"notReady" : @(_notReady), @"start" : @(CACurrentMediaTime()), @"from" : AppPOCDescribe(_current) };
        [self rapidTurns:MAX(1, (NSInteger)argument) total:MAX(1, (NSInteger)argument) delay:argument2 forward:[name isEqualToString:@"rapid"] stall:0 base:base completion:^{
            continueAfter(0.5);
        }];
    } else if ([name isEqualToString:@"goto"]) {
        [self showGroup:[self groupStartOfPage:AppPOCPage((NSInteger)argument, (NSInteger)argument2)] then:^{
            continueAfter(0.3);
        }];
    } else if ([name isEqualToString:@"check"]) {
        [self checkWithCompletion:^{
            continueAfter(0.1);
        }];
    } else if ([name isEqualToString:@"stats"]) {
        [self logStats];
        continueAfter(0);
    } else if ([name isEqualToString:@"mark"]) {
        NSLog(@"[POC] mark %@", parts.count > 1 ? parts[1] : @"");
        continueAfter(0);
    } else if ([name isEqualToString:@"rotate"]) {
        [self rotateToLandscape:parts.count > 1 && [parts[1].lowercaseString hasPrefix:@"l"] completion:^{
            continueAfter(0.3);
        }];
    } else if ([name isEqualToString:@"flip"] || [name isEqualToString:@"flipraw"]) {
        // As when the phone is turned: the device orientation changes before the interface rotates.
        // `flipraw` leaves that out, as if the notification came late.
        if ([name isEqualToString:@"flip"]) {
            [self expectRotation];
        }
        [self requestLandscape:parts.count > 1 && [parts[1].lowercaseString hasPrefix:@"l"] attempt:100 startedAt:CACurrentMediaTime()];
        continueAfter(0);
    } else if ([name isEqualToString:@"turn"]) {
        [self turnForward:YES completion:^(BOOL turned) {
            NSLog(@"[POC] turn step finished: %@", turned ? @"turned" : @"not turned");
        }];
        continueAfter(0.05);
    } else if ([name isEqualToString:@"toc"] || [name isEqualToString:@"link"]) {
        RDLink *link = nil;
        if ([name isEqualToString:@"toc"]) {
            NSArray<RDLink *> *links = [self outlineLinks];
            link = (NSUInteger)argument < links.count ? links[(NSUInteger)argument] : nil;
        } else if (parts.count > 1) {
            link = [[RDLink alloc] initWithHREF:[step substringFromIndex:name.length + 1]];
        }
        if (!link) {
            NSLog(@"[POC] no link for step %@", step);
            continueAfter(0);
            return;
        }
        [self jumpToLink:link attempt:0];
        [self whenJumpEndsUntil:CACurrentMediaTime() + 20 then:^{
            continueAfter(0.3);
        }];
    } else if ([name isEqualToString:@"click"] || [name isEqualToString:@"clicknote"]) {
        NSString *href = parts.count > 1 ? [step substringFromIndex:name.length + 1] : @"";
        NSString *script;
        if ([name isEqualToString:@"click"]) {
            script = [NSString stringWithFormat:@"(function (h) { var a = document.createElement('a'); a.href = h; a.textContent = h; document.body.appendChild(a); a.click(); a.remove(); return 1; })(%@[0])", RDJSONStringify(@[ href ], NO) ?: @"[\"\"]"];
        } else {
            script = @"(function () { var all = document.querySelectorAll('a[href]'); for (var i = 0; i < all.length; i++) { if ((all[i].getAttribute('epub:type') || '').split(/\\s+/).indexOf('noteref') !== -1) { all[i].click(); return 1; } } return 0; })()";
        }
        [self clickWithScript:script inWebViews:[self visibleWebViews] all:[name isEqualToString:@"clicknote"] completion:^{
            // The click reaches the app as a script message: give it time to start the jump.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf whenJumpEndsUntil:CACurrentMediaTime() + 20 then:^{
                    continueAfter(0.3);
                }];
            });
        }];
    } else if ([name isEqualToString:@"selectover"]) {
        AppPOCPageController *controller = (AppPOCPageController *)_pageController.viewControllers.firstObject;
        AppPOCWebView *webView = controller.webView;
        if (!webView) {
            NSLog(@"[POC] selectover: no web view");
            continueAfter(0);
            return;
        }
        NSString *select = @"(function () { var w = innerWidth, walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), n, r = document.createRange(), start = null, end = null;"
            " while (!end && (n = walker.nextNode())) { for (var i = 0; i < n.data.length; i++) { if (/\\s/.test(n.data[i])) { continue; } r.setStart(n, i); r.setEnd(n, i + 1); var c = r.getClientRects()[0]; if (!c) { continue; }"
            " if (!start && c.left >= 0 && c.left < w) { start = [n, i]; } if (start && c.left >= w) { end = [n, i + 1]; break; } } }"
            " if (!start || !end) { return 'no text across the page end'; } var s = getSelection(); s.setBaseAndExtent(start[0], start[1], end[0], end[1]);"
            " var out = 0, rects = s.getRangeAt(0).getClientRects(); for (var j = 0; j < rects.length; j++) { if (rects[j].left >= w - 1 && (rects[j].width > 0 || rects[j].height > 0)) { out++; } }"
            " return 'selected up to the first character of the next column: ' + s.toString().length + ' chars, ' + out + ' rects outside the page'; })()";
        NSString *report = @"(function () { var s = getSelection(), w = innerWidth, out = 0, rects = s.rangeCount ? s.getRangeAt(0).getClientRects() : [];"
            " for (var i = 0; i < rects.length; i++) { var r = rects[i]; if ((r.width > 0 || r.height > 0) && (r.left >= w - 1 || r.right <= 1)) { out++; } }"
            " return JSON.stringify({ scrollLeft: document.scrollingElement.scrollLeft, visiblePage: __poc.visiblePage(), selectedChars: s.toString().length, rectsOutsidePage: out, tail: s.toString().slice(-6) }); })()";
        [webView evaluateJavaScript:select completionHandler:^(id result, NSError *error) {
            NSLog(@"[POC] selectover s%lu: %@ %@", (unsigned long)webView.slot, result, error.localizedDescription ?: @"");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [webView evaluateJavaScript:report completionHandler:^(id selected, NSError *error2) {
                    NSLog(@"[POC] selectover after the selection: %@", selected);
                    [webView evaluateJavaScript:@"document.scrollingElement.scrollLeft += 120; document.scrollingElement.scrollLeft" completionHandler:^(id scrolled, NSError *error3) {
                        NSLog(@"[POC] selectover scrolled by 120 -> %@", scrolled);
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [webView evaluateJavaScript:report completionHandler:^(id after, NSError *error4) {
                                NSLog(@"[POC] selectover after the scroll: %@ contentOffset=%@", after, NSStringFromCGPoint(webView.scrollView.contentOffset));
                                continueAfter(0.3);
                            }];
                        });
                    }];
                }];
            });
        }];
    } else if ([name isEqualToString:@"theme"] || [name isEqualToString:@"font"]) {
        RDEPUBPreferences *preferences = [_preferences copy];
        if ([name isEqualToString:@"theme"]) {
            preferences.theme = RDThemeFromString(parts.count > 1 ? parts[1] : nil);
        } else {
            preferences.fontSize = argument;
        }
        [self submitPreferences:preferences];
        [self whenIdleUntil:CACurrentMediaTime() + 20 then:^{
            continueAfter(0.3);
        }];
    } else if ([name isEqualToString:@"bars"]) {
        [self setBarsHidden:argument == 0 animated:NO];
        continueAfter(0.1);
    } else if ([name isEqualToString:@"settings"] || [name isEqualToString:@"outline"] || [name isEqualToString:@"searchui"]) {
        if ([name isEqualToString:@"settings"]) {
            [self showSettings:nil];
        } else if ([name isEqualToString:@"outline"]) {
            [self showOutline:nil];
        } else {
            [self showSearch:nil];
        }
        continueAfter(0.8);
    } else if ([name isEqualToString:@"dismiss"]) {
        [self dismissViewControllerAnimated:NO completion:nil];
        continueAfter(0.3);
    } else if ([name isEqualToString:@"search"] || [name isEqualToString:@"highlight"]) {
        NSString *query = parts.count > 1 ? [step substringFromIndex:name.length + 1] : @"";
        BOOL highlight = [name isEqualToString:@"highlight"];
        __block BOOL handled = NO;
        [_publication.searchService searchWithQuery:query options:nil onResults:^(NSArray<RDLocator *> *results) {
            typeof(self) self_ = weakSelf;
            if (handled || results.count == 0 || !self_) {
                return;
            }
            handled = YES;
            NSLog(@"[POC] first result for %@: %@", query, results.firstObject.JSONString);
            if (highlight) {
                AppHighlight *added = [AppLibrary.sharedLibrary addHighlightWithLocator:results.firstObject toBook:self_->_book];
                [self_ reloadHighlights];
                [self_ jumpToLocator:results.firstObject decoration:added.identifier];
            } else {
                [self_ showSearchResult:results.firstObject];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf whenIdleUntil:CACurrentMediaTime() + 20 then:^{
                    continueAfter(0.3);
                }];
            });
        } completion:^(NSError *error) {
            NSLog(@"[POC] search %@ finished: %@", query, error ?: @"OK");
            if (!handled) {
                handled = YES;
                continueAfter(0);
            }
        }];
    } else if ([name isEqualToString:@"select"]) {
        // Selects characters of the first paragraph starting on the visible left page, e.g.
        // `select:20-26` (in its first text, the text of a decoration excluded).
        NSArray<NSString *> *bounds = parts.count > 1 ? [parts[1] componentsSeparatedByString:@"-"] : @[];
        NSInteger start = bounds.count == 2 ? bounds[0].integerValue : 0;
        NSInteger end = bounds.count == 2 ? bounds[1].integerValue : 12;
        NSString *script = [NSString stringWithFormat:@"(function () { var w = innerWidth, ps = document.querySelectorAll('p'), r = document.createRange();"
            " for (var i = 0; i < ps.length; i++) { var walker = document.createTreeWalker(ps[i], NodeFilter.SHOW_TEXT), n; while ((n = walker.nextNode()) && !n.data.trim()) {}"
            " if (!n) { continue; } r.setStart(n, 0); r.setEnd(n, Math.min(1, n.length)); var c = r.getClientRects()[0]; if (!c || c.left < 0 || c.left >= w) { continue; }"
            " var range = document.createRange(); range.setStart(n, Math.min(%ld, n.length)); range.setEnd(n, Math.min(%ld, n.length)); var s = getSelection(); s.removeAllRanges(); s.addRange(range);"
            " var b = range.getBoundingClientRect(); return [b.left + b.width / 2, b.top, s.toString()]; } return null; })()", (long)start, (long)end];
        AppPOCWebView *webView = [self visibleWebViews].firstObject;
        [webView evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
            typeof(self) self_ = weakSelf;
            NSArray *point = [result isKindOfClass:NSArray.class] ? result : nil;
            if (self_ && point.count == 3) {
                self_->_debugSelectionWebView = webView;
                self_->_debugSelectionPoint = CGPointMake([point[0] doubleValue], [point[1] doubleValue]);
            }
            NSLog(@"[POC] selected in s%lu: %@ %@", (unsigned long)webView.slot, result, error.localizedDescription ?: @"");
            continueAfter(0.5);
        }];
        if (!webView) {
            NSLog(@"[POC] select: no visible web view");
            continueAfter(0);
        }
    } else if ([name isEqualToString:@"paragraphcheck"]) {
        AppPOCWebView *webView = [self visibleWebViews].firstObject;
        if (!webView) {
            NSLog(@"[POC] YiWebTextHandle 回归 FAIL: 无可见页面");
            continueAfter(0.8);
            return;
        }
        [YiWebTextHandle runParagraphChecksWithEvaluator:^(NSString *script, YiWebTextEvaluationCompletion callback) {
            [webView evaluateJavaScript:script completionHandler:callback];
        } completion:^(NSDictionary *report, NSError *error) {
            for (NSDictionary *item in report[@"cases"]) {
                NSLog(@"[POC] YiWebTextHandle %@ %@", item[@"name"], [item[@"pass"] boolValue] ? @"PASS" : @"FAIL");
            }
            NSLog(@"[POC] YiWebTextHandle 总结果 %@ %@", [report[@"passed"] boolValue] ? @"PASS" : @"FAIL", error ?: @"");
            continueAfter(0.8);
        }];
    } else if ([name isEqualToString:@"menu"]) {
        [self presentDebugEditMenu];
        continueAfter(1);
    } else if ([name isEqualToString:@"action"] || [name isEqualToString:@"comment"]) {
        NSString *value = parts.count > 1 ? [step substringFromIndex:name.length + 1] : @"";
        BOOL comment = [name isEqualToString:@"comment"];
        // `action:ID` triggers a selection menu action, `comment:TEXT` publishes a comment on the
        // selection without the editor.
        [self selectionInWebView:_debugSelectionWebView ?: [self visibleWebViews].firstObject completion:^(RDSelection *selection) {
            typeof(self) self_ = weakSelf;
            NSLog(@"[POC] selection for %@: %@", step, selection.locator.text.highlight);
            if (self_ && selection) {
                if (comment) {
                    [self_ paragraphForSelection:selection completion:^(RDSelection *paragraph, NSError *error) {
                        typeof(self) reader = weakSelf;
                        if (reader && paragraph && value.length > 0) {
                            NSLog(@"[POC] 段评完整段落: %@", paragraph.locator.text.highlight);
                            [AppLibrary.sharedLibrary addHighlightWithLocator:paragraph.locator note:value toBook:reader->_book];
                            [reader clearSelection];
                            [reader reloadHighlights];
                        }
                        continueAfter(0.8);
                    }];
                    return;
                } else {
                    [self_ didPerformEditingAction:[RDEditingAction actionWithIdentifier:value title:value] selection:selection];
                    if ([value isEqualToString:AppPOCCopyAction]) {
                        NSLog(@"[POC] pasteboard: [%@] equal=%d", UIPasteboard.generalPasteboard.string, [UIPasteboard.generalPasteboard.string isEqualToString:selection.locator.text.highlight]);
                    }
                }
            }
            continueAfter(0.8);
        }];
    } else if ([name isEqualToString:@"unmark"]) {
        // Removes the highlights whose note or text is TEXT, e.g. the ones added by a test.
        NSString *value = parts.count > 1 ? [step substringFromIndex:name.length + 1] : @"";
        for (AppHighlight *highlight in [AppLibrary.sharedLibrary highlightsForBook:_book]) {
            if ([highlight.note isEqualToString:value] || [highlight.locator.text.highlight isEqualToString:value]) {
                [AppLibrary.sharedLibrary removeHighlight:highlight];
            }
        }
        [self reloadHighlights];
        continueAfter(0.3);
    } else if ([name isEqualToString:@"badge"]) {
        // Taps the paragraph badge N of the visible pages, e.g. `badge:1` for the second one.
        NSString *script = [NSString stringWithFormat:@"(function () { var w = innerWidth, k = %ld, bs = document.querySelectorAll('.rd-badge'); for (var i = 0; i < bs.length; i++) { var r = bs[i].getBoundingClientRect(); if (r.left >= 0 && r.left < w && k-- === 0) { bs[i].click(); return 1; } } return 0; })()", (long)argument];
        [self clickWithScript:script inWebViews:[self visibleWebViews] all:YES completion:^{
            continueAfter(0.8);
        }];
    } else if ([name isEqualToString:@"progress"]) {
        _slider.value = (float)argument;
        [self sliderChanged:_slider];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf whenIdleUntil:CACurrentMediaTime() + 20 then:^{
                continueAfter(0.3);
            }];
        });
    } else if ([name isEqualToString:@"tap"]) {
        // Taps at the fraction `X` of the width, in the middle of the height, e.g. `tap:0.5`.
        [self handleTapAtPoint:CGPointMake(self.view.bounds.size.width * argument, self.view.bounds.size.height / 2)];
        continueAfter(0.8);
    } else if ([name isEqualToString:@"log"]) {
        NSLog(@"[POC] location %@ progress [%@] saved %@", AppPOCDescribe(_current), _progressLabel.text, RDJSONStringify(_book.lastLocation ?: @{}, NO));
        continueAfter(0);
    } else if ([name isEqualToString:@"reload"]) {
        for (AppPOCWebView *webView in _pool) {
            if (webView.chapter >= 0) {
                [self loadChapter:webView.chapter inWebView:webView];
            }
        }
        continueAfter(0.1);
    } else {
        NSLog(@"[POC] unknown step %@", step);
        continueAfter(0);
    }
}

/// Runs `script` in the first web view, or (`all`) in each one until it returns 1.
- (void)clickWithScript:(NSString *)script inWebViews:(NSArray<AppPOCWebView *> *)webViews all:(BOOL)all completion:(dispatch_block_t)completion {
    if (webViews.count == 0) {
        NSLog(@"[POC] click: nothing clicked");
        completion();
        return;
    }
    __weak typeof(self) weakSelf = self;
    [webViews.firstObject evaluateJavaScript:script completionHandler:^(id result, NSError *error) {
        BOOL clicked = [result respondsToSelector:@selector(integerValue)] && [result integerValue] == 1;
        if (clicked || !all) {
            NSLog(@"[POC] click in s%lu: %@ %@", (unsigned long)webViews.firstObject.slot, clicked ? @"clicked" : @"not clicked", error.localizedDescription ?: @"");
            completion();
            return;
        }
        [weakSelf clickWithScript:script inWebViews:[webViews subarrayWithRange:NSMakeRange(1, webViews.count - 1)] all:all completion:completion];
    }];
}

- (void)whenJumpEndsUntil:(CFTimeInterval)deadline then:(dispatch_block_t)then {
    if (_jumping && CACurrentMediaTime() < deadline) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf whenJumpEndsUntil:deadline then:then];
        });
        return;
    }
    then();
}

/// Once no jump nor relayout is in progress.
- (void)whenIdleUntil:(CFTimeInterval)deadline then:(dispatch_block_t)then {
    if ((_jumping || _relayouting) && CACurrentMediaTime() < deadline) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf whenIdleUntil:deadline then:then];
        });
        return;
    }
    then();
}

#pragma mark - 编辑菜单、转屏与连翻回归

/// Presents the edit menu of the selection made by the `select` step, as a long press would, as
/// -[AppReaderViewController presentDebugEditMenu]: the suggested actions are logged.
- (void)presentDebugEditMenu {
    AppPOCWebView *webView = _debugSelectionWebView;
    UIView *contentView = [self debugSubviewOfView:webView passingTest:^BOOL(UIView *view) {
        return [NSStringFromClass(view.class) isEqualToString:@"WKContentView"];
    }];
    if (@available(iOS 16.0, *)) {
        if (!contentView) {
            NSLog(@"[POC] menu: no selection");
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
    NSLog(@"[POC] suggested menu actions: %@", [titles componentsJoinedByString:@" | "]);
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

- (void)rotateToLandscape:(BOOL)landscape completion:(dispatch_block_t)completion {
    [self requestLandscape:landscape attempt:0 startedAt:CACurrentMediaTime()];
    [self waitForLandscape:landscape until:CACurrentMediaTime() + 15 startedAt:CACurrentMediaTime() completion:completion];
}

/// UIKit rejects the request while a page curl is animating: retried until it is accepted.
- (void)requestLandscape:(BOOL)landscape attempt:(NSUInteger)attempt startedAt:(CFTimeInterval)start {
    if (@available(iOS 16.0, *)) {
        UIWindowSceneGeometryPreferencesIOS *preferences = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:landscape ? UIInterfaceOrientationMaskLandscapeRight : UIInterfaceOrientationMaskPortrait];
        __weak typeof(self) weakSelf = self;
        [self.view.window.windowScene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError *error) {
            if (attempt == 0 || attempt == 100) {
                NSLog(@"[POC] rotation request rejected (turning=%@): %@", self->_turning ? @"YES" : @"NO", error.localizedDescription);
            }
            if (attempt < 100) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [weakSelf requestLandscape:landscape attempt:attempt + 1 startedAt:start];
                });
            }
        }];
    } else {
        NSLog(@"[POC] rotate step requires iOS 16");
    }
}

- (void)waitForLandscape:(BOOL)landscape until:(CFTimeInterval)deadline startedAt:(CFTimeInterval)start completion:(dispatch_block_t)completion {
    CGSize size = self.view.bounds.size;
    BOOL done = (size.width > size.height) == landscape && !_relayouting && _current != nil;
    if (!done && CACurrentMediaTime() < deadline) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf waitForLandscape:landscape until:deadline startedAt:start completion:completion];
        });
        return;
    }
    NSLog(@"[POC] rotated to %@: %@ page %.0fx%.0f, showing %@ after %.0f ms%@", landscape ? @"landscape" : @"portrait", _double ? @"double" : @"single", _pageSize.width, _pageSize.height, AppPOCDescribe(_current), (CACurrentMediaTime() - start) * 1000, done ? @"" : @" (TIMEOUT)");
    completion();
}

- (void)rapidTurns:(NSInteger)remaining total:(NSInteger)total delay:(double)delay forward:(BOOL)forward stall:(double)stall base:(NSDictionary *)base completion:(dispatch_block_t)completion {
    __weak typeof(self) weakSelf = self;
    void (^finish)(NSString *) = ^(NSString *reason) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        NSLog(@"[POC] rapid%@ %ld delay=%.2fs %@ -> %@: turns=%ld requests=%lu notReady=%lu stall=%.0fms elapsed=%.1fs%@",
              forward ? @"" : @"back", (long)total, delay, base[@"from"], AppPOCDescribe(self_->_current), (long)(total - remaining),
              (unsigned long)(self_->_requests - [base[@"requests"] unsignedIntegerValue]),
              (unsigned long)(self_->_notReady - [base[@"notReady"] unsignedIntegerValue]),
              stall * 1000, CACurrentMediaTime() - [base[@"start"] doubleValue], reason);
        completion();
    };
    if (remaining <= 0) {
        finish(@"");
        return;
    }
    [self turnForward:forward completion:^(BOOL turned) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        if (!turned) {
            BOOL atEdge = forward ? [self_ isAtEnd] : (self_->_current.section == 0 && self_->_current.item == 0);
            if (atEdge || stall > 10) {
                finish(atEdge ? @" (reached the edge)" : @" (stalled)");
                return;
            }
            // The neighbour chapter is still loading: its page count is unknown.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf rapidTurns:remaining total:total delay:delay forward:forward stall:stall + 0.05 base:base completion:completion];
            });
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf rapidTurns:remaining - 1 total:total delay:delay forward:forward stall:stall base:base completion:completion];
        });
    }];
}

@end

#endif
