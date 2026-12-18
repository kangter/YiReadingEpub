//
//  AppBookshelfViewController.h
//  ReadiumOCExample
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class AppBook;

/// Grid of the books of the library, with import from the Files app.
@interface AppBookshelfViewController : UIViewController
- (void)openBook:(AppBook *)book;
@end

NS_ASSUME_NONNULL_END
