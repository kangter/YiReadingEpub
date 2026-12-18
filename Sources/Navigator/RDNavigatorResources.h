//
//  RDNavigatorResources.h
//  ReadiumOC
//
//  Access to the scripts and stylesheets bundled with the Navigator module.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The `ReadiumOCNavigator.bundle` resource bundle, or the bundle containing the module.
FOUNDATION_EXPORT NSBundle *RDNavigatorResourcesBundle(void);
/// Contents of a bundled text resource (cached), e.g. `readium-navigator.js`.
FOUNDATION_EXPORT NSString *_Nullable RDNavigatorResourceString(NSString *fileName);

NS_ASSUME_NONNULL_END
