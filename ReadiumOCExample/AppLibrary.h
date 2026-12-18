//
//  AppLibrary.h
//  ReadiumOCExample
//
//  Stores the imported books, their reading progress, highlights and the user preferences.
//

#import <UIKit/UIKit.h>
#import <EpubSources/ReadiumOCStreamer.h>
#import <EpubSources/ReadiumOCNavigator.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const AppLibraryDidChangeNotification;

@interface AppBook : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *author;
/// File name in the `Books` directory.
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy, nullable) NSString *coverFileName;
/// `EPUB`, `PDF`, `CBZ`, `HTML` (article) or `WebPub`.
@property (nonatomic, copy) NSString *format;
/// JSON of the last read locator.
@property (nonatomic, copy, nullable) NSDictionary *lastLocation;
/// Total progression in the publication (0...1).
@property (nonatomic, assign) double progression;
@property (nonatomic, assign) NSTimeInterval addedAt;
@end

@interface AppHighlight : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *bookIdentifier;
@property (nonatomic, strong) RDLocator *locator;
/// Paragraph comment (段评) written by the user, nil for a plain highlight.
@property (nonatomic, copy, nullable) NSString *note;
@property (nonatomic, assign) NSTimeInterval createdAt;
@end

@interface AppLibrary : NSObject

@property (class, nonatomic, readonly) AppLibrary *sharedLibrary;

@property (nonatomic, readonly) NSArray<AppBook *> *books;
/// User preferences of the EPUB navigator, shared by all the books.
@property (nonatomic, copy) RDEPUBPreferences *epubPreferences;
/// Scrolled mode of the PDF navigator.
@property (nonatomic, assign) BOOL pdfScroll;

/// Copies the sample books bundled with the app which were not installed yet.
- (void)installSamplesIfNeededWithCompletion:(void (^)(void))completion;
/// Copies the file in the library and reads its metadata.
- (void)importFileAtURL:(NSURL *)url completion:(void (^)(AppBook *_Nullable book, NSError *_Nullable error))completion;
- (void)removeBook:(AppBook *)book;

- (NSURL *)fileURLForBook:(AppBook *)book;
- (nullable UIImage *)coverForBook:(AppBook *)book;
- (void)openBook:(AppBook *)book completion:(void (^)(RDPublication *_Nullable publication, NSError *_Nullable error))completion;

- (void)saveLocation:(RDLocator *)locator forBook:(AppBook *)book;

- (NSArray<AppHighlight *> *)highlightsForBook:(AppBook *)book;
- (AppHighlight *)addHighlightWithLocator:(RDLocator *)locator toBook:(AppBook *)book;
- (AppHighlight *)addHighlightWithLocator:(RDLocator *)locator note:(nullable NSString *)note toBook:(AppBook *)book;
- (void)removeHighlight:(AppHighlight *)highlight;

@end

NS_ASSUME_NONNULL_END
