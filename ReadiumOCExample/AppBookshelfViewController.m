//
//  AppBookshelfViewController.m
//  ReadiumOCExample
//

#import "AppBookshelfViewController.h"
#import "AppLibrary.h"
#import "AppReaderViewController.h"
#import "AppCurlPOCViewController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Cell

@interface AppBookCell : UICollectionViewCell
@property (nonatomic, readonly) UIImageView *coverView;
@property (nonatomic, readonly) UILabel *titleLabel;
@property (nonatomic, readonly) UILabel *detailLabel;
@end

@implementation AppBookCell

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _coverView = [[UIImageView alloc] init];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 6;
        _coverView.layer.borderWidth = 0.5;
        _coverView.layer.borderColor = [UIColor.separatorColor CGColor];
        _coverView.backgroundColor = UIColor.secondarySystemBackgroundColor;
        [self.contentView addSubview:_coverView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        _titleLabel.numberOfLines = 2;
        [self.contentView addSubview:_titleLabel];

        _detailLabel = [[UILabel alloc] init];
        _detailLabel.font = [UIFont systemFontOfSize:11];
        _detailLabel.textColor = UIColor.secondaryLabelColor;
        [self.contentView addSubview:_detailLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width;
    CGFloat coverHeight = round(width * 1.42);
    _coverView.frame = CGRectMake(0, 0, width, coverHeight);
    CGSize titleSize = [_titleLabel sizeThatFits:CGSizeMake(width, 40)];
    _titleLabel.frame = CGRectMake(0, coverHeight + 6, width, MIN(ceil(titleSize.height), 34));
    _detailLabel.frame = CGRectMake(0, CGRectGetMaxY(_titleLabel.frame) + 2, width, 14);
}

@end

#pragma mark - Bookshelf

@interface AppBookshelfViewController () <UICollectionViewDataSource, UICollectionViewDelegate, UIDocumentPickerDelegate>
@end

@implementation AppBookshelfViewController {
    UICollectionView *_collectionView;
    UICollectionViewFlowLayout *_layout;
    UILabel *_emptyLabel;
    UIActivityIndicatorView *_spinner;
    NSArray<AppBook *> *_books;
    BOOL _opening;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"书架";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    
    UIBarButtonItem *ritem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(importBook:)];
//    UIBarButtonItem *ritem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:nil];
    self.navigationItem.rightBarButtonItem = ritem;
    
    // 构建菜单项
    UIAction *action1 = [UIAction actionWithTitle:@"选项A" image:[UIImage systemImageNamed:@"book"] identifier:nil handler:^(UIAction * _Nonnull action) {
        NSLog(@"点击A");
    }];
    UIAction *action2 = [UIAction actionWithTitle:@"选项B" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction * _Nonnull action) {
        NSLog(@"点击B");
    }];
    UIMenu *menu = [UIMenu menuWithChildren:@[action1, action2]];
    self.navigationItem.rightBarButtonItem.menu = menu;
    
    

    

    _layout = [[UICollectionViewFlowLayout alloc] init];
    _layout.sectionInset = UIEdgeInsetsMake(16, 16, 24, 16);
    _layout.minimumInteritemSpacing = 16;
    _layout.minimumLineSpacing = 20;
    _collectionView = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:_layout];
    _collectionView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _collectionView.backgroundColor = UIColor.systemBackgroundColor;
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:AppBookCell.class forCellWithReuseIdentifier:@"book"];
    [self.view addSubview:_collectionView];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.text = @"点击右上角 + 从“文件”导入\nEPUB / PDF / CBZ";
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.textColor = UIColor.secondaryLabelColor;
    _collectionView.backgroundView = _emptyLabel;

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    _spinner.hidesWhenStopped = YES;
    [self.view addSubview:_spinner];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:AppLibraryDidChangeNotification object:nil];
    [_spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [AppLibrary.sharedLibrary installSamplesIfNeededWithCompletion:^{
        typeof(self) self_ = weakSelf;
        [self_->_spinner stopAnimating];
        [self_ reload];
#if DEBUG
        // Automation hook: `-AppAutoOpen <file name>` opens a book at launch, in the page curl
        // prototype with `-AppCurlPOC single|double [-AppCurlPOCPool N] [-AppCurlPOCSteps ...]`.
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *autoOpen = [defaults stringForKey:@"AppAutoOpen"];
        NSString *curl = [defaults stringForKey:@"AppCurlPOC"];
        for (AppBook *book in self_->_books) {
            if (autoOpen.length > 0 && [book.fileName isEqualToString:autoOpen]) {
                if (curl.length > 0) {
                    NSInteger pool = [defaults integerForKey:@"AppCurlPOCPool"];
                    [self_ openCurlPOCForBook:book doublePage:[curl isEqualToString:@"double"] poolSize:pool > 0 ? (NSUInteger)pool : 4 steps:[defaults stringForKey:@"AppCurlPOCSteps"]];
                } else {
                    [self_ openBook:book];
                }
                break;
            }
        }
#endif
    }];
    [self reload];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    _spinner.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds));
    CGFloat width = self.view.bounds.size.width - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right;
    NSInteger columns = width > 900 ? 6 : (width > 600 ? 4 : 3);
    CGFloat itemWidth = floor((width - 32 - 16 * (columns - 1)) / columns);
    CGSize size = CGSizeMake(itemWidth, round(itemWidth * 1.42) + 60);
    if (!CGSizeEqualToSize(_layout.itemSize, size)) {
        _layout.itemSize = size;
        [_layout invalidateLayout];
    }
}

- (void)reload {
    _books = AppLibrary.sharedLibrary.books;
    _emptyLabel.hidden = _books.count > 0 || _spinner.isAnimating;
    [_collectionView reloadData];
}

#pragma mark - Covers

- (UIImage *)placeholderCoverForBook:(AppBook *)book size:(CGSize)size {
    NSArray<UIColor *> *palette = @[ UIColor.systemTealColor, UIColor.systemIndigoColor, UIColor.systemOrangeColor, UIColor.systemPinkColor, UIColor.systemGreenColor ];
    UIColor *color = palette[(NSUInteger)book.title.hash % palette.count];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        UIRectFill(CGRectMake(0, 0, size.width, size.height));
        NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
        paragraph.alignment = NSTextAlignmentCenter;
        NSDictionary *attributes = @{
            NSFontAttributeName : [UIFont boldSystemFontOfSize:15],
            NSForegroundColorAttributeName : UIColor.whiteColor,
            NSParagraphStyleAttributeName : paragraph,
        };
        [book.title drawInRect:CGRectInset(CGRectMake(0, size.height * 0.3, size.width, size.height * 0.6), 8, 0) withAttributes:attributes];
    }];
}

#pragma mark - UICollectionView

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return _books.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    AppBookCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"book" forIndexPath:indexPath];
    AppBook *book = _books[indexPath.item];
    CGSize coverSize = CGSizeMake(_layout.itemSize.width, round(_layout.itemSize.width * 1.42));
    cell.coverView.image = [AppLibrary.sharedLibrary coverForBook:book] ?: [self placeholderCoverForBook:book size:coverSize];
    cell.titleLabel.text = book.title;
    NSString *progress = book.lastLocation ? [NSString stringWithFormat:@"%.0f%%", book.progression * 100] : @"未读";
    cell.detailLabel.text = [NSString stringWithFormat:@"%@ · %@", book.format, progress];
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [self openBook:_books[indexPath.item]];
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    AppBook *book = _books[indexPath.item];
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        UIAction *open = [UIAction actionWithTitle:@"打开" image:[UIImage systemImageNamed:@"book"] identifier:nil handler:^(UIAction *action) {
            [weakSelf openBook:book];
        }];
        UIAction *remove = [UIAction actionWithTitle:@"删除" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *action) {
            [AppLibrary.sharedLibrary removeBook:book];
        }];
        remove.attributes = UIMenuElementAttributesDestructive;
        NSMutableArray<UIMenuElement *> *children = [NSMutableArray arrayWithObject:open];
#if DEBUG
        NSArray *variants = @[ @[ @"卷页实验 · 单页(4)", @NO, @4 ], @[ @"卷页实验 · 横屏双页 竖屏单页(6)", @YES, @6 ], @[ @"卷页实验 · 横屏双页 竖屏单页(8)", @YES, @8 ] ];
        for (NSArray *variant in variants) {
            [children addObject:[UIAction actionWithTitle:variant[0] image:[UIImage systemImageNamed:@"book.pages"] identifier:nil handler:^(UIAction *action) {
                [weakSelf openCurlPOCForBook:book doublePage:[variant[1] boolValue] poolSize:[variant[2] unsignedIntegerValue] steps:nil];
            }]];
        }
#endif
        [children addObject:remove];
        return [UIMenu menuWithTitle:book.title children:children];
    }];
}

#pragma mark - Opening

- (void)openBook:(AppBook *)book {
    if (_opening) {
        return;
    }
    _opening = YES;
    [_spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [AppLibrary.sharedLibrary openBook:book completion:^(RDPublication *publication, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            [publication close];
            return;
        }
        self_->_opening = NO;
        [self_->_spinner stopAnimating];
        if (!publication) {
            [self_ presentError:error title:@"无法打开该书"];
            return;
        }
        AppReaderViewController *reader = [[AppReaderViewController alloc] initWithBook:book publication:publication];
        [self_.navigationController pushViewController:reader animated:YES];
    }];
}

#if DEBUG
- (void)openCurlPOCForBook:(AppBook *)book doublePage:(BOOL)doublePage poolSize:(NSUInteger)poolSize steps:(NSString *)steps {
    if (_opening) {
        return;
    }
    _opening = YES;
    [_spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [AppLibrary.sharedLibrary openBook:book completion:^(RDPublication *publication, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) {
            [publication close];
            return;
        }
        self_->_opening = NO;
        [self_->_spinner stopAnimating];
        if (!publication) {
            [self_ presentError:error title:@"无法打开该书"];
            return;
        }
        AppCurlPOCViewController *controller = [[AppCurlPOCViewController alloc] initWithBook:book publication:publication doublePage:doublePage poolSize:poolSize steps:steps];
        [self_ presentViewController:controller animated:YES completion:nil];
    }];
}
#endif

- (void)presentError:(NSError *)error title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Import

- (void)importBook:(UIBarButtonItem *)sender {
    
    
    NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObjects:UTTypeEPUB, UTTypePDF, UTTypeZIP, UTTypeHTML, UTTypePlainText, nil];
    for (NSString *extension in @[ @"cbz", @"docx", @"doc" ]) {
        UTType *type = [UTType typeWithFilenameExtension:extension];
        if (type) {
            [types addObject:type];
        }
    }
    [types addObject:UTTypeData];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self importURLs:[urls mutableCopy]];
}

- (void)importURLs:(NSMutableArray<NSURL *> *)urls {
    if (urls.count == 0) {
        [_spinner stopAnimating];
        return;
    }
    [_spinner startAnimating];
    NSURL *url = urls.firstObject;
    [urls removeObjectAtIndex:0];
    __weak typeof(self) weakSelf = self;
    [AppLibrary.sharedLibrary importFileAtURL:url completion:^(AppBook *book, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!book) {
            [self_ presentError:error title:[NSString stringWithFormat:@"无法导入 %@", url.lastPathComponent]];
        }
        [self_ importURLs:urls];
    }];
}

@end
