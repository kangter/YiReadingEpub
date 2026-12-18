//
//  YiWebTextHandle.h
//  ReadiumOCExample
//

#import <WebKit/WebKit.h>
#import <EpubSources/RDNavigator.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^YiWebTextEvaluationCompletion)(id _Nullable result, NSError *_Nullable error);
typedef void (^YiWebTextEvaluator)(NSString *script, YiWebTextEvaluationCompletion completion);

/// 段评正文工具，只提取段落和定位，不负责发布、持久化或弹窗。
/// WebView 需已加载 readium-navigator.js；所有回调均在主线程执行。
@interface YiWebTextHandle : NSObject

/// 返回当前选区第一行所在的完整段落内容（连续空白折叠为空格）。
/// 跨段或反向拖选均以正文顺序中的起始段落为准；无有效选区返回 nil。
+ (void)paragraphTextInWebView:(WKWebView *)webView
                   completion:(void (^)(NSString *_Nullable text, NSError *_Nullable error))completion;

/// 将选区快照转换为整段定位。段落内容在 paragraph.locator.text.highlight 中。
/// 保留原选区的 frame、章节和进度；原 locator 不会被修改。
/// evaluator 可接入 WKWebView 或 RDEPUBNavigatorViewController 的 JS 执行接口。
/// 选区已清除时使用快照定位；宿主需保证执行前后仍为该快照所属章节。
+ (void)paragraphSelectionForSelection:(RDSelection *)selection
                            evaluator:(YiWebTextEvaluator)evaluator
                           completion:(void (^)(RDSelection *_Nullable paragraph, NSError *_Nullable error))completion;

#if DEBUG
/// 在当前文档执行段落提取回归检查，不发布段评；检查后恢复原选区。
+ (void)runParagraphChecksWithEvaluator:(YiWebTextEvaluator)evaluator
                            completion:(void (^)(NSDictionary *_Nullable report, NSError *_Nullable error))completion;
#endif

@end

NS_ASSUME_NONNULL_END
