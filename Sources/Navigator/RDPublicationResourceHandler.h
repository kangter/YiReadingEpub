//
//  RDPublicationResourceHandler.h
//  ReadiumOC
//
//  Serves the resources of a publication to a WKWebView through a custom URL scheme,
//  instead of the local HTTP server used by older versions of the Swift toolkit.
//

#import <WebKit/WebKit.h>
#import "RDPublication.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const RDPublicationURLScheme;

@interface RDPublicationResourceHandler : NSObject <WKURLSchemeHandler>

@property (nonatomic, readonly) RDPublication *publication;

- (instancetype)initWithPublication:(RDPublication *)publication NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// `readium://publication/<href>`
+ (NSURL *)URLForHREF:(NSString *)href;
/// Returns the publication HREF (with fragment, if any) of a URL served by the handler, or nil.
+ (nullable NSString *)HREFForURL:(NSURL *)url;

@end

NS_ASSUME_NONNULL_END
