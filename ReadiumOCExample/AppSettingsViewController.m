//
//  AppSettingsViewController.m
//  ReadiumOCExample
//

#import "AppSettingsViewController.h"

typedef NS_ENUM(NSInteger, AppSettingsRow) {
    AppSettingsRowFontSize,
    AppSettingsRowFontFamily,
    AppSettingsRowTheme,
    AppSettingsRowScroll,
    AppSettingsRowLineHeight,
    AppSettingsRowMargins,
    AppSettingsRowTextAlign,
    AppSettingsRowPublisherStyles,
    AppSettingsRowPDFScroll,
};

static NSArray<NSString *> *AppFontFamilies(void) {
    return @[ @"", @"serif", @"sans-serif", @"kaiti" ];
}

static NSArray<NSNumber *> *AppLineHeights(void) {
    return @[ @0, @1.4, @1.8, @2.2 ];
}

static NSArray<NSString *> *AppTextAlignments(void) {
    return @[ @"", @"justify", @"start" ];
}

@implementation AppSettingsViewController {
    RDEPUBPreferences *_preferences;
    void (^_onEPUBChange)(RDEPUBPreferences *);
    BOOL _pdfScroll;
    void (^_onPDFChange)(BOOL);
    NSArray<NSArray<NSNumber *> *> *_sections;
}

- (instancetype)initWithEPUBPreferences:(RDEPUBPreferences *)preferences onChange:(void (^)(RDEPUBPreferences *))onChange {
    return [self initWithEPUBPreferences:preferences scrollable:YES onChange:onChange];
}

- (instancetype)initWithEPUBPreferences:(RDEPUBPreferences *)preferences scrollable:(BOOL)scrollable onChange:(void (^)(RDEPUBPreferences *))onChange {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _preferences = [preferences copy];
        _onEPUBChange = [onChange copy];
        NSMutableArray<NSNumber *> *layout = [NSMutableArray arrayWithObjects:@(AppSettingsRowLineHeight), @(AppSettingsRowMargins), @(AppSettingsRowTextAlign), nil];
        if (scrollable) {
            [layout insertObject:@(AppSettingsRowScroll) atIndex:0];
        }
        _sections = @[
            @[ @(AppSettingsRowFontSize), @(AppSettingsRowFontFamily), @(AppSettingsRowTheme) ],
            layout,
            @[ @(AppSettingsRowPublisherStyles) ],
        ];
    }
    return self;
}

- (instancetype)initWithPDFScroll:(BOOL)scroll onChange:(void (^)(BOOL))onChange {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _pdfScroll = scroll;
        _onPDFChange = [onChange copy];
        _sections = @[ @[ @(AppSettingsRowPDFScroll) ] ];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"阅读设置";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close:)];
}

- (void)close:(id)sender {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)notify {
    if (_onEPUBChange) {
        _onEPUBChange([_preferences copy]);
    }
    if (_onPDFChange) {
        _onPDFChange(_pdfScroll);
    }
}

#pragma mark - Table view

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)_sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_sections[(NSUInteger)section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (_onEPUBChange && section == 2) {
        return @"关闭后，字体、行距和对齐方式会覆盖出版方的样式。固定版式的书籍不受排版设置影响。";
    }
    return nil;
}

- (UISegmentedControl *)segmentedControlWithItems:(NSArray<NSString *> *)items selected:(NSUInteger)selected action:(SEL)action {
    UISegmentedControl *control = [[UISegmentedControl alloc] initWithItems:items];
    control.selectedSegmentIndex = (NSInteger)selected;
    [control addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [control sizeToFit];
    return control;
}

- (UIStepper *)stepperWithValue:(double)value min:(double)min max:(double)max step:(double)step action:(SEL)action {
    UIStepper *stepper = [[UIStepper alloc] init];
    stepper.minimumValue = min;
    stepper.maximumValue = max;
    stepper.stepValue = step;
    stepper.value = value;
    [stepper addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return stepper;
}

- (UISwitch *)switchWithValue:(BOOL)value action:(SEL)action {
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.on = value;
    [toggle addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return toggle;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    AppSettingsRow row = (AppSettingsRow)_sections[(NSUInteger)indexPath.section][(NSUInteger)indexPath.row].integerValue;
    switch (row) {
        case AppSettingsRowFontSize:
            cell.textLabel.text = [NSString stringWithFormat:@"字号  %.0f%%", _preferences.fontSize * 100];
            cell.accessoryView = [self stepperWithValue:_preferences.fontSize min:0.5 max:3 step:0.1 action:@selector(fontSizeChanged:)];
            break;
        case AppSettingsRowFontFamily: {
            NSUInteger index = [AppFontFamilies() indexOfObject:_preferences.fontFamily ?: @""];
            cell.textLabel.text = @"字体";
            cell.accessoryView = [self segmentedControlWithItems:@[ @"原版", @"宋体", @"黑体", @"楷体" ] selected:index == NSNotFound ? 0 : index action:@selector(fontFamilyChanged:)];
            break;
        }
        case AppSettingsRowTheme:
            cell.textLabel.text = @"主题";
            cell.accessoryView = [self segmentedControlWithItems:@[ @"白天", @"护眼", @"夜间" ] selected:(NSUInteger)_preferences.theme action:@selector(themeChanged:)];
            break;
        case AppSettingsRowScroll:
            cell.textLabel.text = @"滚动模式";
            cell.accessoryView = [self switchWithValue:_preferences.scroll action:@selector(scrollChanged:)];
            break;
        case AppSettingsRowLineHeight: {
            NSUInteger index = [AppLineHeights() indexOfObject:@(_preferences.lineHeight)];
            cell.textLabel.text = @"行距";
            cell.accessoryView = [self segmentedControlWithItems:@[ @"默认", @"1.4", @"1.8", @"2.2" ] selected:index == NSNotFound ? 0 : index action:@selector(lineHeightChanged:)];
            break;
        }
        case AppSettingsRowMargins:
            cell.textLabel.text = [NSString stringWithFormat:@"页边距  %.2gx", _preferences.pageMargins];
            cell.accessoryView = [self stepperWithValue:_preferences.pageMargins min:0 max:4 step:0.25 action:@selector(marginsChanged:)];
            break;
        case AppSettingsRowTextAlign: {
            NSUInteger index = [AppTextAlignments() indexOfObject:_preferences.textAlign ?: @""];
            cell.textLabel.text = @"对齐";
            cell.accessoryView = [self segmentedControlWithItems:@[ @"默认", @"两端", @"左对齐" ] selected:index == NSNotFound ? 0 : index action:@selector(textAlignChanged:)];
            break;
        }
        case AppSettingsRowPublisherStyles:
            cell.textLabel.text = @"使用出版方样式";
            cell.accessoryView = [self switchWithValue:_preferences.publisherStyles action:@selector(publisherStylesChanged:)];
            break;
        case AppSettingsRowPDFScroll:
            cell.textLabel.text = @"连续滚动";
            cell.accessoryView = [self switchWithValue:_pdfScroll action:@selector(pdfScrollChanged:)];
            break;
    }
    return cell;
}

#pragma mark - Actions

- (void)fontSizeChanged:(UIStepper *)sender {
    _preferences.fontSize = round(sender.value * 10) / 10;
    [self.tableView reloadData];
    [self notify];
}

- (void)fontFamilyChanged:(UISegmentedControl *)sender {
    NSString *family = AppFontFamilies()[(NSUInteger)sender.selectedSegmentIndex];
    _preferences.fontFamily = family.length > 0 ? family : nil;
    if (_preferences.fontFamily) {
        _preferences.publisherStyles = NO;
    }
    [self.tableView reloadData];
    [self notify];
}

- (void)themeChanged:(UISegmentedControl *)sender {
    _preferences.theme = (RDTheme)sender.selectedSegmentIndex;
    [self notify];
}

- (void)scrollChanged:(UISwitch *)sender {
    _preferences.scroll = sender.on;
    [self notify];
}

- (void)lineHeightChanged:(UISegmentedControl *)sender {
    _preferences.lineHeight = AppLineHeights()[(NSUInteger)sender.selectedSegmentIndex].doubleValue;
    if (_preferences.lineHeight > 0) {
        _preferences.publisherStyles = NO;
    }
    [self.tableView reloadData];
    [self notify];
}

- (void)marginsChanged:(UIStepper *)sender {
    _preferences.pageMargins = sender.value;
    [self.tableView reloadData];
    [self notify];
}

- (void)textAlignChanged:(UISegmentedControl *)sender {
    NSString *align = AppTextAlignments()[(NSUInteger)sender.selectedSegmentIndex];
    _preferences.textAlign = align.length > 0 ? align : nil;
    if (_preferences.textAlign) {
        _preferences.publisherStyles = NO;
    }
    [self.tableView reloadData];
    [self notify];
}

- (void)publisherStylesChanged:(UISwitch *)sender {
    _preferences.publisherStyles = sender.on;
    [self notify];
}

- (void)pdfScrollChanged:(UISwitch *)sender {
    _pdfScroll = sender.on;
    [self notify];
}

@end
