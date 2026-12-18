//
//  AppLibrary.m
//  ReadiumOCExample
//

#import "AppLibrary.h"

NSNotificationName const AppLibraryDidChangeNotification = @"AppLibraryDidChangeNotification";

static NSString *const AppSamplesInstalledKey = @"AppSamplesInstalled";
static NSString *const AppInstalledSamplesKey = @"AppInstalledSamples";
static NSString *const AppEPUBPreferencesKey = @"AppEPUBPreferences";
static NSString *const AppPDFScrollKey = @"AppPDFScroll";

@implementation AppBook

+ (instancetype)bookWithJSON:(NSDictionary *)json {
    if (![json isKindOfClass:NSDictionary.class] || ![json[@"identifier"] isKindOfClass:NSString.class] || ![json[@"fileName"] isKindOfClass:NSString.class]) {
        return nil;
    }
    AppBook *book = [[AppBook alloc] init];
    book.identifier = json[@"identifier"];
    book.fileName = json[@"fileName"];
    book.title = [json[@"title"] isKindOfClass:NSString.class] ? json[@"title"] : book.fileName;
    book.author = [json[@"author"] isKindOfClass:NSString.class] ? json[@"author"] : nil;
    book.coverFileName = [json[@"coverFileName"] isKindOfClass:NSString.class] ? json[@"coverFileName"] : nil;
    book.format = [json[@"format"] isKindOfClass:NSString.class] ? json[@"format"] : @"";
    book.lastLocation = [json[@"lastLocation"] isKindOfClass:NSDictionary.class] ? json[@"lastLocation"] : nil;
    book.progression = [json[@"progression"] doubleValue];
    book.addedAt = [json[@"addedAt"] doubleValue];
    return book;
}

- (NSDictionary *)JSON {
    NSMutableDictionary *json = [@{
        @"identifier" : self.identifier,
        @"fileName" : self.fileName,
        @"title" : self.title ?: @"",
        @"format" : self.format ?: @"",
        @"progression" : @(self.progression),
        @"addedAt" : @(self.addedAt),
    } mutableCopy];
    json[@"author"] = self.author;
    json[@"coverFileName"] = self.coverFileName;
    json[@"lastLocation"] = self.lastLocation;
    return json;
}

@end

@implementation AppHighlight

+ (instancetype)highlightWithJSON:(NSDictionary *)json {
    if (![json isKindOfClass:NSDictionary.class]) {
        return nil;
    }
    RDLocator *locator = [RDLocator locatorWithJSON:json[@"locator"]];
    if (!locator || ![json[@"identifier"] isKindOfClass:NSString.class] || ![json[@"bookIdentifier"] isKindOfClass:NSString.class]) {
        return nil;
    }
    AppHighlight *highlight = [[AppHighlight alloc] init];
    highlight.identifier = json[@"identifier"];
    highlight.bookIdentifier = json[@"bookIdentifier"];
    highlight.locator = locator;
    highlight.note = [json[@"note"] isKindOfClass:NSString.class] ? json[@"note"] : nil;
    highlight.createdAt = [json[@"createdAt"] doubleValue];
    return highlight;
}

- (NSDictionary *)JSON {
    NSMutableDictionary *json = [@{
        @"identifier" : self.identifier,
        @"bookIdentifier" : self.bookIdentifier,
        @"locator" : [self.locator JSON],
        @"createdAt" : @(self.createdAt),
    } mutableCopy];
    json[@"note"] = self.note;
    return json;
}

@end

@implementation AppLibrary {
    NSMutableArray<AppBook *> *_books;
    NSMutableArray<AppHighlight *> *_highlights;
    NSCache<NSString *, UIImage *> *_covers;
    RDPublicationOpener *_opener;
}

+ (AppLibrary *)sharedLibrary {
    static AppLibrary *library;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        library = [[AppLibrary alloc] init];
    });
    return library;
}

- (instancetype)init {
    if ((self = [super init])) {
        _books = [NSMutableArray array];
        _highlights = [NSMutableArray array];
        _covers = [[NSCache alloc] init];
        _opener = [[RDPublicationOpener alloc] init];
        NSFileManager *fileManager = NSFileManager.defaultManager;
        [fileManager createDirectoryAtURL:[self booksDirectory] withIntermediateDirectories:YES attributes:nil error:NULL];
        [fileManager createDirectoryAtURL:[self coversDirectory] withIntermediateDirectories:YES attributes:nil error:NULL];
        [self load];
    }
    return self;
}

#pragma mark - Storage

- (NSURL *)documentsDirectory {
    return [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
}

- (NSURL *)booksDirectory {
    return [[self documentsDirectory] URLByAppendingPathComponent:@"Books" isDirectory:YES];
}

- (NSURL *)coversDirectory {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Covers" isDirectory:YES];
}

- (NSURL *)databaseURL {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"library.json"];
}

- (void)load {
    NSData *data = [NSData dataWithContentsOfURL:[self databaseURL]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![json isKindOfClass:NSDictionary.class]) {
        return;
    }
    for (NSDictionary *item in json[@"books"]) {
        AppBook *book = [AppBook bookWithJSON:item];
        if (book) {
            [_books addObject:book];
        }
    }
    for (NSDictionary *item in json[@"highlights"]) {
        AppHighlight *highlight = [AppHighlight highlightWithJSON:item];
        if (highlight) {
            [_highlights addObject:highlight];
        }
    }
}

- (void)save {
    NSMutableArray *books = [NSMutableArray array];
    for (AppBook *book in _books) {
        [books addObject:[book JSON]];
    }
    NSMutableArray *highlights = [NSMutableArray array];
    for (AppHighlight *highlight in _highlights) {
        [highlights addObject:[highlight JSON]];
    }
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"books" : books, @"highlights" : highlights} options:0 error:&error];
    if (!data || ![data writeToURL:[self databaseURL] options:NSDataWritingAtomic error:&error]) {
        NSLog(@"[Example] Failed to save the library: %@", error);
    }
}

- (void)notifyChange {
    [NSNotificationCenter.defaultCenter postNotificationName:AppLibraryDidChangeNotification object:self];
}

- (NSArray<AppBook *> *)books {
    return [_books copy];
}

#pragma mark - Preferences

- (RDEPUBPreferences *)epubPreferences {
    NSDictionary *json = [NSUserDefaults.standardUserDefaults dictionaryForKey:AppEPUBPreferencesKey];
    return json ? [RDEPUBPreferences preferencesWithJSON:json] : [RDEPUBPreferences defaultPreferences];
}

- (void)setEpubPreferences:(RDEPUBPreferences *)epubPreferences {
    [NSUserDefaults.standardUserDefaults setObject:[epubPreferences JSON] forKey:AppEPUBPreferencesKey];
}

- (BOOL)pdfScroll {
    return [NSUserDefaults.standardUserDefaults boolForKey:AppPDFScrollKey];
}

- (void)setPdfScroll:(BOOL)pdfScroll {
    [NSUserDefaults.standardUserDefaults setBool:pdfScroll forKey:AppPDFScrollKey];
}

#pragma mark - Books

- (NSURL *)fileURLForBook:(AppBook *)book {
    return [[self booksDirectory] URLByAppendingPathComponent:book.fileName];
}

- (UIImage *)coverForBook:(AppBook *)book {
    if (!book.coverFileName) {
        return nil;
    }
    UIImage *cover = [_covers objectForKey:book.identifier];
    if (!cover) {
        cover = [UIImage imageWithContentsOfFile:[[self coversDirectory] URLByAppendingPathComponent:book.coverFileName].path];
        if (cover) {
            [_covers setObject:cover forKey:book.identifier];
        }
    }
    return cover;
}

- (void)installSamplesIfNeededWithCompletion:(void (^)(void))completion {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray<NSString *> *names = @[ @"classical_chinese.epub", @"fixed_layout.epub", @"comic.cbz", @"sample.pdf", @"yicai_office_agents.html", @"chinese_novel.txt", @"word_sample.docx" ];
    NSMutableSet<NSString *> *installed = [NSMutableSet setWithArray:[defaults stringArrayForKey:AppInstalledSamplesKey] ?: @[]];
    if ([defaults boolForKey:AppSamplesInstalledKey]) {
        // Libraries created before the samples were tracked one by one.
        [installed addObjectsFromArray:@[ @"classical_chinese.epub", @"fixed_layout.epub", @"comic.cbz", @"sample.pdf" ]];
        [defaults removeObjectForKey:AppSamplesInstalledKey];
    }
    NSMutableArray<NSURL *> *samples = [NSMutableArray array];
    for (NSString *name in names) {
        NSURL *url = [NSBundle.mainBundle URLForResource:name.stringByDeletingPathExtension withExtension:name.pathExtension];
        if (url && ![installed containsObject:name]) {
            [samples addObject:url];
            [installed addObject:name];
        }
    }
    [defaults setObject:installed.allObjects forKey:AppInstalledSamplesKey];
    [self importURLs:samples completion:completion];
}

- (void)importURLs:(NSMutableArray<NSURL *> *)urls completion:(void (^)(void))completion {
    if (urls.count == 0) {
        completion();
        return;
    }
    NSURL *url = urls.firstObject;
    [urls removeObjectAtIndex:0];
    __weak typeof(self) weakSelf = self;
    [self importFileAtURL:url completion:^(AppBook *book, NSError *error) {
        if (error) {
            NSLog(@"[Example] Failed to import %@: %@", url.lastPathComponent, error);
        }
        [weakSelf importURLs:urls completion:completion];
    }];
}

- (NSURL *)uniqueDestinationForFileName:(NSString *)fileName {
    NSString *base = fileName.stringByDeletingPathExtension;
    NSString *extension = fileName.pathExtension;
    NSURL *destination = [[self booksDirectory] URLByAppendingPathComponent:fileName];
    NSUInteger counter = 1;
    while ([NSFileManager.defaultManager fileExistsAtPath:destination.path]) {
        NSString *name = [NSString stringWithFormat:@"%@-%lu", base, (unsigned long)counter++];
        destination = [[self booksDirectory] URLByAppendingPathComponent:extension.length > 0 ? [name stringByAppendingPathExtension:extension] : name];
    }
    return destination;
}

- (void)importFileAtURL:(NSURL *)url completion:(void (^)(AppBook *, NSError *))completion {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSURL *destination = [self uniqueDestinationForFileName:url.lastPathComponent];
    NSError *error = nil;
    BOOL copied = [NSFileManager.defaultManager copyItemAtURL:url toURL:destination error:&error];
    if (scoped) {
        [url stopAccessingSecurityScopedResource];
    }
    if (!copied) {
        completion(nil, error);
        return;
    }

    __weak typeof(self) weakSelf = self;
    [_opener openURL:destination completion:^(RDPublication *publication, NSError *openError) {
        typeof(self) self_ = weakSelf;
        if (!self_ || !publication) {
            [NSFileManager.defaultManager removeItemAtURL:destination error:NULL];
            completion(nil, openError);
            return;
        }
        AppBook *book = [[AppBook alloc] init];
        book.identifier = NSUUID.UUID.UUIDString;
        book.fileName = destination.lastPathComponent;
        book.title = publication.metadata.title.length > 0 ? publication.metadata.title : destination.lastPathComponent.stringByDeletingPathExtension;
        book.author = publication.metadata.authors.firstObject.name;
        book.format = [self_ formatOfPublication:publication];
        book.addedAt = NSDate.date.timeIntervalSince1970;
        NSData *cover = [publication coverData];
        if (cover) {
            NSString *coverFileName = [book.identifier stringByAppendingPathExtension:@"img"];
            if ([cover writeToURL:[[self_ coversDirectory] URLByAppendingPathComponent:coverFileName] atomically:YES]) {
                book.coverFileName = coverFileName;
            }
        }
        [publication close];
        [self_->_books insertObject:book atIndex:0];
        [self_ save];
        [self_ notifyChange];
        completion(book, nil);
    }];
}

- (NSString *)formatOfPublication:(RDPublication *)publication {
    if ([publication conformsToProfile:RDProfileHTMLArticle]) {
        return @"HTML";
    }
    if ([publication conformsToProfile:RDProfileText]) {
        return @"TXT";
    }
    if ([publication conformsToProfile:RDProfileDOCX]) {
        return @"Word";
    }
    if ([publication conformsToProfile:RDProfileEPUB]) {
        return @"EPUB";
    }
    if ([publication conformsToProfile:RDProfilePDF] || [publication.readingOrder rd_allMatchMediaTypes:@[ RDMediaType.PDF ]]) {
        return @"PDF";
    }
    if ([publication.readingOrder rd_allAreBitmap]) {
        return @"CBZ";
    }
    return @"WebPub";
}

- (void)removeBook:(AppBook *)book {
    [NSFileManager.defaultManager removeItemAtURL:[self fileURLForBook:book] error:NULL];
    if (book.coverFileName) {
        [NSFileManager.defaultManager removeItemAtURL:[[self coversDirectory] URLByAppendingPathComponent:book.coverFileName] error:NULL];
    }
    [_covers removeObjectForKey:book.identifier];
    [_books removeObject:book];
    [_highlights filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(AppHighlight *highlight, NSDictionary *bindings) {
        return ![highlight.bookIdentifier isEqualToString:book.identifier];
    }]];
    [self save];
    [self notifyChange];
}

- (void)openBook:(AppBook *)book completion:(void (^)(RDPublication *, NSError *))completion {
    [_opener openURL:[self fileURLForBook:book] completion:completion];
}

- (void)saveLocation:(RDLocator *)locator forBook:(AppBook *)book {
    book.lastLocation = [locator JSON];
    book.progression = locator.locations.totalProgression.doubleValue;
    [self save];
}

#pragma mark - Highlights

- (NSArray<AppHighlight *> *)highlightsForBook:(AppBook *)book {
    NSMutableArray *highlights = [NSMutableArray array];
    for (AppHighlight *highlight in _highlights) {
        if ([highlight.bookIdentifier isEqualToString:book.identifier]) {
            [highlights addObject:highlight];
        }
    }
    [highlights sortUsingComparator:^NSComparisonResult(AppHighlight *a, AppHighlight *b) {
        double pa = a.locator.locations.totalProgression.doubleValue;
        double pb = b.locator.locations.totalProgression.doubleValue;
        return pa < pb ? NSOrderedAscending : (pa > pb ? NSOrderedDescending : NSOrderedSame);
    }];
    return highlights;
}

- (AppHighlight *)addHighlightWithLocator:(RDLocator *)locator toBook:(AppBook *)book {
    return [self addHighlightWithLocator:locator note:nil toBook:book];
}

- (AppHighlight *)addHighlightWithLocator:(RDLocator *)locator note:(NSString *)note toBook:(AppBook *)book {
    AppHighlight *highlight = [[AppHighlight alloc] init];
    highlight.identifier = NSUUID.UUID.UUIDString;
    highlight.bookIdentifier = book.identifier;
    highlight.locator = locator;
    highlight.note = note.length > 0 ? note : nil;
    highlight.createdAt = NSDate.date.timeIntervalSince1970;
    [_highlights addObject:highlight];
    [self save];
    return highlight;
}

- (void)removeHighlight:(AppHighlight *)highlight {
    [_highlights removeObject:highlight];
    [self save];
}

@end
