//
//  AppOutlineViewController.m
//  ReadiumOCExample
//

#import "AppOutlineViewController.h"

typedef NS_ENUM(NSInteger, AppOutlineSection) {
    AppOutlineSectionContents = 0,
    AppOutlineSectionPageList,
    AppOutlineSectionHighlights,
};

@implementation AppOutlineViewController {
    RDPublication *_publication;
    NSMutableArray<AppHighlight *> *_highlights;
    NSString *_currentHREF;
    NSArray<RDLink *> *_contents;
    NSArray<NSNumber *> *_levels;
    NSArray<NSNumber *> *_sections;
    UISegmentedControl *_segments;
}

- (instancetype)initWithPublication:(RDPublication *)publication highlights:(NSArray<AppHighlight *> *)highlights currentHREF:(NSString *)currentHREF {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _publication = publication;
        _highlights = [highlights mutableCopy];
        _currentHREF = [currentHREF copy];
        NSMutableArray *contents = [NSMutableArray array];
        NSMutableArray *levels = [NSMutableArray array];
        NSArray<RDLink *> *toc = publication.tableOfContents.count > 0 ? publication.tableOfContents : publication.readingOrder;
        [self flattenLinks:toc level:0 links:contents levels:levels];
        _contents = contents;
        _levels = levels;
        NSMutableArray *sections = [NSMutableArray arrayWithObject:@(AppOutlineSectionContents)];
        if (publication.pageList.count > 0) {
            [sections addObject:@(AppOutlineSectionPageList)];
        }
        [sections addObject:@(AppOutlineSectionHighlights)];
        _sections = sections;
    }
    return self;
}

- (void)flattenLinks:(NSArray<RDLink *> *)links level:(NSInteger)level links:(NSMutableArray *)result levels:(NSMutableArray *)levels {
    for (RDLink *link in links) {
        [result addObject:link];
        [levels addObject:@(level)];
        [self flattenLinks:link.children level:level + 1 links:result levels:levels];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    NSMutableArray *titles = [NSMutableArray array];
    for (NSNumber *section in _sections) {
        switch (section.integerValue) {
            case AppOutlineSectionContents: [titles addObject:@"目录"]; break;
            case AppOutlineSectionPageList: [titles addObject:@"页码"]; break;
            default: [titles addObject:[NSString stringWithFormat:@"高亮 (%lu)", (unsigned long)_highlights.count]]; break;
        }
    }
    _segments = [[UISegmentedControl alloc] initWithItems:titles];
    _segments.selectedSegmentIndex = 0;
    [_segments addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = _segments;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close:)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 48;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self scrollToCurrentEntry];
}

- (AppOutlineSection)currentSection {
    return (AppOutlineSection)_sections[(NSUInteger)MAX(0, _segments.selectedSegmentIndex)].integerValue;
}

- (void)segmentChanged:(id)sender {
    [self.tableView reloadData];
}

- (void)close:(id)sender {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)scrollToCurrentEntry {
    if (self.currentSection != AppOutlineSectionContents || !_currentHREF) {
        return;
    }
    NSString *path = [RDHREF pathOfHREF:_currentHREF];
    for (NSUInteger i = 0; i < _contents.count; i++) {
        if ([[RDHREF pathOfHREF:_contents[i].href] isEqualToString:path]) {
            [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)i inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
            return;
        }
    }
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (self.currentSection) {
        case AppOutlineSectionContents: return (NSInteger)_contents.count;
        case AppOutlineSectionPageList: return (NSInteger)_publication.pageList.count;
        case AppOutlineSectionHighlights: return (NSInteger)_highlights.count;
    }
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cell"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"cell"];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.indentationWidth = 16;
    cell.indentationLevel = 0;
    cell.detailTextLabel.text = nil;
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.textLabel.textColor = UIColor.labelColor;
    switch (self.currentSection) {
        case AppOutlineSectionContents: {
            RDLink *link = _contents[(NSUInteger)indexPath.row];
            cell.textLabel.text = link.title.length > 0 ? link.title : link.href;
            cell.indentationLevel = _levels[(NSUInteger)indexPath.row].integerValue;
            BOOL current = _currentHREF && [[RDHREF pathOfHREF:link.href] isEqualToString:[RDHREF pathOfHREF:_currentHREF]];
            cell.textLabel.textColor = current ? self.view.tintColor : UIColor.labelColor;
            break;
        }
        case AppOutlineSectionPageList: {
            RDLink *link = _publication.pageList[(NSUInteger)indexPath.row];
            cell.textLabel.text = link.title ?: link.href;
            break;
        }
        case AppOutlineSectionHighlights: {
            AppHighlight *highlight = _highlights[(NSUInteger)indexPath.row];
            cell.textLabel.text = highlight.locator.text.highlight;
            cell.textLabel.font = [UIFont systemFontOfSize:15];
            NSString *chapter = highlight.locator.title ?: @"";
            NSNumber *progression = highlight.locator.locations.totalProgression;
            cell.detailTextLabel.text = progression ? [NSString stringWithFormat:@"%@  %.0f%%", chapter, progression.doubleValue * 100] : chapter;
            break;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    switch (self.currentSection) {
        case AppOutlineSectionContents:
            if (self.onSelectLink) {
                self.onSelectLink(_contents[(NSUInteger)indexPath.row]);
            }
            break;
        case AppOutlineSectionPageList:
            if (self.onSelectLink) {
                self.onSelectLink(_publication.pageList[(NSUInteger)indexPath.row]);
            }
            break;
        case AppOutlineSectionHighlights:
            if (self.onSelectHighlight) {
                self.onSelectHighlight(_highlights[(NSUInteger)indexPath.row]);
            }
            break;
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return self.currentSection == AppOutlineSectionHighlights;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || self.currentSection != AppOutlineSectionHighlights) {
        return;
    }
    AppHighlight *highlight = _highlights[(NSUInteger)indexPath.row];
    [_highlights removeObjectAtIndex:(NSUInteger)indexPath.row];
    [tableView deleteRowsAtIndexPaths:@[ indexPath ] withRowAnimation:UITableViewRowAnimationAutomatic];
    [_segments setTitle:[NSString stringWithFormat:@"高亮 (%lu)", (unsigned long)_highlights.count] forSegmentAtIndex:(NSUInteger)_segments.selectedSegmentIndex];
    if (self.onDeleteHighlight) {
        self.onDeleteHighlight(highlight);
    }
}

@end
