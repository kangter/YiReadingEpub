//
//  AppDelegate.m
//  ReadiumOCExample
//

#import "AppDelegate.h"
#import "AppBookshelfViewController.h"
#import "AppLibrary.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:[[AppBookshelfViewController alloc] init]];
    navigation.navigationBar.prefersLargeTitles = YES;
    self.window.rootViewController = navigation;
    [self.window makeKeyAndVisible];
    return YES;
}

/// Books shared with the app ("Open in…" / AirDrop).
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if (!url.isFileURL) {
        return NO;
    }
    [AppLibrary.sharedLibrary importFileAtURL:url completion:^(AppBook *book, NSError *error) {
        if (!book) {
            NSLog(@"[Example] Failed to import %@: %@", url.lastPathComponent, error);
        }
    }];
    return YES;
}

@end
