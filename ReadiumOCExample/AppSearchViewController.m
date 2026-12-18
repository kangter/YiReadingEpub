//
//  AppSearchViewController.m
//  ReadiumOCExample
//

#import "AppSearchViewController.h"

@interface AppSearchViewController () <UISearchBarDelegate>
@end

@implementation AppSearchViewController {
    RDPublication *_publication;
    UISearchBar *_searchBar;
    NSMutableArray<RDLocator *> *_results;
    id<RDCancellable> _task;
    BOOL _searching;
    NSString *_query;
}

- (instancetype)initWithPublication:(RDPublication *)publication {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _publication = publication;
        _results = [NSMutableArray array];
    }
    return self;
}

- (void)dealloc {
    [_task cancel];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _searchBar = [[UISearchBar alloc] init];
    _searchBar.placeholder = @"搜索全文";
    _searchBar.delegate = self;
    _searchBar.returnKeyType = UIReturnKeySearch;
    self.navigationItem.titleView = _searchBar;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close:)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_results.count == 0) {
        [_searchBar becomeFirstResponder];
    }
}

- (void)close:(id)sender {
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Search

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self searchQuery:searchBar.text];
}

- (void)searchQuery:(NSString *)query {
    [_task cancel];
    _task = nil;
    [_results removeAllObjects];
    _query = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_query.length == 0 || !_publication.searchService) {
        _searching = NO;
        [self.tableView reloadData];
        return;
    }
    _searching = YES;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    _task = [_publication.searchService searchWithQuery:_query options:nil onResults:^(NSArray<RDLocator *> *results) {
        typeof(self) self_ = weakSelf;
        [self_->_results addObjectsFromArray:results];
        [self_.tableView reloadData];
    } completion:^(NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            return;
        }
        self_->_searching = NO;
        if (error) {
            NSLog(@"[Example] Search ended: %@", error);
        }
        [self_.tableView reloadData];
    }];
}

#pragma mark - Table view

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (_query.length == 0) {
        return nil;
    }
    return _searching ? [NSString stringWithFormat:@"正在搜索…已找到 %lu 处", (unsigned long)_results.count]
                      : [NSString stringWithFormat:@"共找到 %lu 处", (unsigned long)_results.count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"result"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"result"];
    RDLocator *locator = _results[(NSUInteger)indexPath.row];
    RDLocatorText *text = locator.text;
    NSString *before = [text.before stringByReplacingOccurrencesOfString:@"\n" withString:@" "] ?: @"";
    NSString *after = [text.after stringByReplacingOccurrencesOfString:@"\n" withString:@" "] ?: @"";
    if (before.length > 24) {
        before = [@"…" stringByAppendingString:[before substringFromIndex:before.length - 24]];
    }
    NSMutableAttributedString *string = [[NSMutableAttributedString alloc] initWithString:before attributes:@{NSForegroundColorAttributeName : UIColor.secondaryLabelColor}];
    [string appendAttributedString:[[NSAttributedString alloc] initWithString:text.highlight ?: @""
                                                                   attributes:@{NSFontAttributeName : [UIFont boldSystemFontOfSize:15], NSBackgroundColorAttributeName : [UIColor.systemYellowColor colorWithAlphaComponent:0.4]}]];
    [string appendAttributedString:[[NSAttributedString alloc] initWithString:after attributes:@{NSForegroundColorAttributeName : UIColor.secondaryLabelColor}]];
    cell.textLabel.attributedText = string;
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont systemFontOfSize:15];
    NSNumber *position = locator.locations.position;
    cell.detailTextLabel.text = position ? [NSString stringWithFormat:@"%@ · 第 %@ 页", locator.title ?: @"", position] : locator.title;
    cell.detailTextLabel.textColor = UIColor.tertiaryLabelColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.onSelectResult) {
        self.onSelectResult(_results[(NSUInteger)indexPath.row]);
    }
}

@end
