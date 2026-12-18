//
//  YiWebTextHandle.m
//  ReadiumOCExample
//

#import "YiWebTextHandle.h"

static void YiOnMainThread(dispatch_block_t block) {
    if (NSThread.isMainThread) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

@implementation YiWebTextHandle

+ (void)readParagraphWithText:(nullable RDLocatorText *)text
                   evaluator:(YiWebTextEvaluator)evaluator
                  completion:(void (^)(RDLocatorText *_Nullable paragraph, NSError *_Nullable error))completion {
    NSString *argument = text ? RDJSONStringify(text.JSON, NO) : @"null";
    if (!argument) {
        YiOnMainThread(^{
            completion(nil, [NSError errorWithDomain:@"YiWebTextHandle" code:1 userInfo:@{ NSLocalizedDescriptionKey : @"无法序列化选区定位" }]);
        });
        return;
    }
    NSString *script = [NSString stringWithFormat:@"window.readium.getSelectionParagraph(%@)", argument];
    YiOnMainThread(^{
        evaluator(script, ^(id result, NSError *error) {
            YiOnMainThread(^{
                if (error) {
                    completion(nil, error);
                    return;
                }
                if (!result || [result isKindOfClass:NSNull.class]) {
                    completion(nil, nil);
                    return;
                }
                NSDictionary *info = RDJSONDictionary(result);
                NSDictionary *json = RDJSONDictionary(info[@"text"]);
                RDLocatorText *paragraph = json ? [RDLocatorText textWithJSON:json] : nil;
                if (paragraph.highlight.length == 0) {
                    completion(nil, [NSError errorWithDomain:@"YiWebTextHandle" code:2 userInfo:@{ NSLocalizedDescriptionKey : @"段落数据无效" }]);
                    return;
                }
                completion(paragraph, nil);
            });
        });
    });
}

+ (void)paragraphTextInWebView:(WKWebView *)webView
                   completion:(void (^)(NSString *_Nullable text, NSError *_Nullable error))completion {
    [self readParagraphWithText:nil evaluator:^(NSString *script, YiWebTextEvaluationCompletion callback) {
        [webView evaluateJavaScript:script completionHandler:callback];
    } completion:^(RDLocatorText *paragraph, NSError *error) {
        completion(paragraph.highlight, error);
    }];
}

+ (void)paragraphSelectionForSelection:(RDSelection *)selection
                            evaluator:(YiWebTextEvaluator)evaluator
                           completion:(void (^)(RDSelection *_Nullable paragraph, NSError *_Nullable error))completion {
    if (selection.locator.text.highlight.length == 0) {
        YiOnMainThread(^{ completion(nil, nil); });
        return;
    }
    // 固定快照，避免异步执行期间外部修改选区内容。
    RDLocator *locator = [selection.locator copy];
    CGRect frame = selection.frame;
    [self readParagraphWithText:locator.text evaluator:evaluator completion:^(RDLocatorText *paragraph, NSError *error) {
        RDSelection *result = paragraph ? [[RDSelection alloc] initWithLocator:[locator copyWithText:paragraph] frame:frame] : nil;
        completion(result, error);
    }];
}

#if DEBUG
+ (void)runParagraphChecksWithEvaluator:(YiWebTextEvaluator)evaluator
                            completion:(void (^)(NSDictionary *_Nullable report, NSError *_Nullable error))completion {
    // 使用实际章节及实际 WebKit Range，覆盖行内格式、多段选择和边界节点。
    NSString *script = @"(function () {"
        " var s = getSelection(), saved = s.rangeCount ? s.getRangeAt(0).cloneRange() : null, cases = [];"
        " function nodes(p) { var w = document.createTreeWalker(p, NodeFilter.SHOW_TEXT), ns = [], n;"
        "   while ((n = w.nextNode())) { if (n.data.trim()) { ns.push(n); } } return ns; }"
        " function norm(t) { return t.replace(/\\s+/g, ' ').trim(); }"
        " function select(a, x, b, y) { var r = document.createRange(); r.setStart(a, x); r.setEnd(b, y); s.removeAllRanges(); s.addRange(r); }"
        " function check(name, expected, text) { var p = readium.getSelectionParagraph(text), actual = p ? p.text.highlight : null;"
        "   cases.push({name:name, pass:actual === expected, actual:actual, expected:expected}); }"
        " try {"
        "   var ps = Array.from(document.querySelectorAll('p')).filter(function(p) { return nodes(p).length > 0; });"
        "   if (ps.length < 2) { throw Error('测试章节至少需要两个正文段落'); }"
        "   var first = ps.find(function(p) { return p.nextElementSibling && p.nextElementSibling.tagName.toLowerCase() === 'p' && nodes(p.nextElementSibling).length; });"
        "   if (!first) { throw Error('测试章节需要两个相邻正文段落'); }"
        "   var next = first.nextElementSibling, a = nodes(first)[0], aEnd = nodes(first).slice(-1)[0], b = nodes(next)[0];"
        "   var expected = norm(first.textContent), second = norm(next.textContent), snapshot;"
        "   readium.clearSelection(); check('无选区', null);"
        "   select(a, 0, a, 0); check('折叠选区', null);"
        "   select(a, 0, a, Math.min(3, a.length)); check('单段局部选字', expected);"
        "   var formatted = ps.find(function(p) { return p.querySelector('strong,em,span,a'); });"
        "   var inline = formatted && formatted.querySelector('strong,em,span,a'), inlineNode = inline && nodes(inline)[0];"
        "   if (inlineNode) { select(inlineNode, 0, inlineNode, 1); check('行内元素', norm(formatted.textContent)); }"
        "   select(a, 0, b, Math.min(3, b.length)); check('跨段取第一段', expected);"
        "   s.setBaseAndExtent(b, Math.min(3, b.length), a, 0); check('反向跨段', expected);"
        "   select(first, 0, b, Math.min(3, b.length)); check('元素边界起点', expected);"
        "   select(aEnd, aEnd.length, b, Math.min(3, b.length)); check('起点在上一段结尾', second);"
        "   select(a, 0, a, Math.min(3, a.length)); snapshot = readium.getSelection().text;"
        "   readium.clearSelection(); check('选区清除后的快照', expected, snapshot);"
        "   select(b, 0, b, Math.min(3, b.length)); check('当前选区改变后的快照', expected, snapshot);"
        "   return {cases:cases, snapshot:snapshot, paragraph:expected};"
        " } finally { s.removeAllRanges(); if (saved) { s.addRange(saved); } }"
        "})()";
    YiOnMainThread(^{
        evaluator(script, ^(id value, NSError *error) {
            NSDictionary *report = RDJSONDictionary(value);
            if (!report || error) {
                completion(report, error);
                return;
            }
            RDLocator *locator = [[RDLocator alloc] initWithHREF:@"paragraph-check.xhtml" type:@"application/xhtml+xml" title:nil locations:nil text:[RDLocatorText textWithJSON:report[@"snapshot"]]];
            RDSelection *selection = [[RDSelection alloc] initWithLocator:locator frame:CGRectMake(1, 2, 3, 4)];
            [self paragraphSelectionForSelection:selection evaluator:evaluator completion:^(RDSelection *paragraph, NSError *readError) {
                BOOL passed = !readError && [paragraph.locator.text.highlight isEqualToString:report[@"paragraph"]] &&
                    [paragraph.locator.href isEqualToString:locator.href] && CGRectEqualToRect(paragraph.frame, selection.frame) &&
                    [selection.locator.text.highlight isEqualToString:report[@"snapshot"][@"highlight"]] && NSThread.isMainThread;
                NSMutableArray *cases = [report[@"cases"] mutableCopy];
                [cases addObject:@{ @"name" : @"原生完整段落与快照不可变性", @"pass" : @(passed) }];
                BOOL allPassed = passed;
                for (NSDictionary *item in cases) {
                    allPassed = allPassed && [item[@"pass"] boolValue];
                }
                completion(@{ @"cases" : cases, @"passed" : @(allPassed) }, readError);
            }];
        });
    });
}
#endif

@end
