//
//  AppOutlineViewController.h
//  ReadiumOCExample
//
//  Table of contents and highlights of a publication.
//

#import <UIKit/UIKit.h>
#import "AppLibrary.h"

NS_ASSUME_NONNULL_BEGIN

@interface AppOutlineViewController : UITableViewController

@property (nonatomic, copy, nullable) void (^onSelectLink)(RDLink *link);
@property (nonatomic, copy, nullable) void (^onSelectHighlight)(AppHighlight *highlight);
@property (nonatomic, copy, nullable) void (^onDeleteHighlight)(AppHighlight *highlight);

- (instancetype)initWithPublication:(RDPublication *)publication
                         highlights:(NSArray<AppHighlight *> *)highlights
                        currentHREF:(nullable NSString *)currentHREF;

@end

NS_ASSUME_NONNULL_END
