//
//  AppReaderViewController.h
//  ReadiumOCExample
//

#import <UIKit/UIKit.h>
#import "AppLibrary.h"

NS_ASSUME_NONNULL_BEGIN

/// Hosts the navigator matching the publication format, with the reading controls.
@interface AppReaderViewController : UIViewController
- (instancetype)initWithBook:(AppBook *)book publication:(RDPublication *)publication;
@end

NS_ASSUME_NONNULL_END
