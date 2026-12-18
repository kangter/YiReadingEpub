//
//  AppSettingsViewController.h
//  ReadiumOCExample
//
//  Reading settings: EPUB preferences or PDF display mode.
//

#import <UIKit/UIKit.h>
#import "AppLibrary.h"

NS_ASSUME_NONNULL_BEGIN

@interface AppSettingsViewController : UITableViewController

/// Edits EPUB preferences, `onChange` is called after each modification.
- (instancetype)initWithEPUBPreferences:(RDEPUBPreferences *)preferences onChange:(void (^)(RDEPUBPreferences *preferences))onChange;
/// `scrollable`: NO hides the scrolled mode switch (e.g. page curl reader, always paginated).
- (instancetype)initWithEPUBPreferences:(RDEPUBPreferences *)preferences scrollable:(BOOL)scrollable onChange:(void (^)(RDEPUBPreferences *preferences))onChange;
/// Edits the PDF display mode.
- (instancetype)initWithPDFScroll:(BOOL)scroll onChange:(void (^)(BOOL scroll))onChange;

@end

NS_ASSUME_NONNULL_END
