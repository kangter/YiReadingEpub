//
//  AppSearchViewController.h
//  ReadiumOCExample
//
//  Full-text search in a publication, using its search service.
//

#import <UIKit/UIKit.h>
#import "AppLibrary.h"

NS_ASSUME_NONNULL_BEGIN

@interface AppSearchViewController : UITableViewController
@property (nonatomic, copy, nullable) void (^onSelectResult)(RDLocator *locator);
- (instancetype)initWithPublication:(RDPublication *)publication;
@end

NS_ASSUME_NONNULL_END
