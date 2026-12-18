//
//  RDHREF.h
//  ReadiumOC
//
//  Utilities to normalize and manipulate HREFs of publication resources.
//
//  ReadiumOC uses relative, percent-decoded paths for the HREFs of packaged
//  resources (e.g. `OEBPS/chapter1.xhtml#section`), resolved from the root of the
//  publication container.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface RDHREF : NSObject

/// Resolves `href` relative to the resource at `base` (a file path inside the container),
/// returning a normalized path from the container root. Absolute URLs (with a scheme) are
/// returned untouched.
+ (NSString *)normalizeHREF:(NSString *)href relativeTo:(nullable NSString *)base;

/// Returns whether the HREF is an absolute URL with a scheme (http, https, data, mailto...).
+ (BOOL)isAbsoluteURL:(NSString *)href;

/// Returns the HREF without its fragment (`#...`) and query (`?...`).
+ (NSString *)pathOfHREF:(NSString *)href;

/// Returns the fragment identifier of the HREF, without the `#`.
+ (nullable NSString *)fragmentOfHREF:(NSString *)href;

/// Percent-encodes a decoded path to be used in a URL.
+ (NSString *)percentEncodedPath:(NSString *)path;

/// Returns whether two HREFs point to the same resource (ignoring fragment and leading slashes).
+ (BOOL)HREF:(NSString *)href1 isEquivalentTo:(NSString *)href2;

@end

NS_ASSUME_NONNULL_END
