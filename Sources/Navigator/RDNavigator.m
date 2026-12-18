//
//  RDNavigator.m
//  ReadiumOC
//

#import "RDNavigator.h"
#import "RDNavigatorResources.h"
#import "RDEPUBNavigatorViewController.h"
#import "RDPDFNavigatorViewController.h"
#import "RDImageNavigatorViewController.h"

@implementation RDSelection

- (instancetype)initWithLocator:(RDLocator *)locator frame:(CGRect)frame {
    if ((self = [super init])) {
        _locator = locator;
        _frame = frame;
    }
    return self;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<RDSelection %@ %@>", NSStringFromCGRect(_frame), _locator.text.highlight];
}

@end

@implementation RDEditingAction

+ (instancetype)actionWithIdentifier:(NSString *)identifier title:(NSString *)title {
    RDEditingAction *action = [[self alloc] init];
    action->_identifier = [identifier copy];
    action->_title = [title copy];
    return action;
}

@end

#pragma mark - Resources

@interface RDNavigatorResourcesMarker : NSObject
@end

@implementation RDNavigatorResourcesMarker
@end

NSBundle *RDNavigatorResourcesBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSBundle *classBundle = [NSBundle bundleForClass:RDNavigatorResourcesMarker.class];
        for (NSBundle *candidate in @[ classBundle, NSBundle.mainBundle ]) {
            NSURL *url = [candidate URLForResource:@"ReadiumOCNavigator" withExtension:@"bundle"];
            NSBundle *resources = url ? [NSBundle bundleWithURL:url] : nil;
            if (resources) {
                bundle = resources;
                return;
            }
        }
        bundle = classBundle;
    });
    return bundle;
}

NSString *RDNavigatorResourceString(NSString *fileName) {
    static NSMutableDictionary<NSString *, NSString *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
    });
    @synchronized(cache) {
        NSString *cached = cache[fileName];
        if (cached) {
            return cached;
        }
        NSBundle *bundle = RDNavigatorResourcesBundle();
        NSURL *url = [bundle URLForResource:fileName.stringByDeletingPathExtension withExtension:fileName.pathExtension];
        if (!url) {
            url = [NSBundle.mainBundle URLForResource:fileName.stringByDeletingPathExtension withExtension:fileName.pathExtension];
        }
        NSString *string = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL] : nil;
        if (string) {
            cache[fileName] = string;
        }
        return string;
    }
}

#pragma mark - Factory

@implementation RDNavigatorFactory

+ (UIViewController<RDVisualNavigator> *)navigatorForPublication:(RDPublication *)publication initialLocation:(RDLocator *)initialLocation {
    NSArray<RDLink *> *readingOrder = publication.readingOrder;
    if (readingOrder.count == 0) {
        return nil;
    }
    BOOL allPDF = [readingOrder rd_allMatchMediaTypes:@[ RDMediaType.PDF ]];
    if (allPDF || ([publication conformsToProfile:RDProfilePDF] && readingOrder.count == 1)) {
        return [[RDPDFNavigatorViewController alloc] initWithPublication:publication initialLocation:initialLocation configuration:nil];
    }
    if ([readingOrder rd_allAreBitmap]) {
        return [[RDImageNavigatorViewController alloc] initWithPublication:publication initialLocation:initialLocation configuration:nil];
    }
    return [[RDEPUBNavigatorViewController alloc] initWithPublication:publication initialLocation:initialLocation configuration:nil];
}

@end
