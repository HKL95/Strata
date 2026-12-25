@import UIKit;
#import "../LiveContainer/utils.h"

// Inside a launched app: move its windows to an external screen instead of mirroring the iPhone.
// Apps that size themselves once from the main screen may still draw at the iPhone's shape.

static UIWindow *StrataPhoneCover;
static NSMutableArray<NSDictionary *> *StrataMovedWindows;
static BOOL StrataKeepOnPhone;

@interface StrataPhoneCoverController : UIViewController
@end

static void StrataRestoreWindows(void) {
    for (NSDictionary *item in StrataMovedWindows) {
        UIWindow *window = item[@"window"];
        window.transform = CGAffineTransformIdentity;
        if (item[@"scene"] != NSNull.null) window.windowScene = item[@"scene"];
        else window.screen = UIScreen.mainScreen;
        window.frame = [item[@"frame"] CGRectValue];
    }
    [StrataMovedWindows removeAllObjects];
    StrataPhoneCover.hidden = YES;
    StrataPhoneCover = nil;
}

@implementation StrataPhoneCoverController
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"Show on iPhone" forState:UIControlStateNormal];
    button.tintColor = [UIColor colorWithWhite:0.4 alpha:1];
    [button addTarget:self action:@selector(showOnPhone) forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:button];
    [button.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor].active = YES;
    [button.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-20].active = YES;
}
- (void)showOnPhone {
    StrataKeepOnPhone = YES;
    StrataRestoreWindows();
}
@end

static UIScreen *StrataExternalScreen(void) {
    for (UIScreen *screen in UIScreen.screens) {
        if (screen != UIScreen.mainScreen) return screen;
    }
    return nil;
}

static void StrataUpdateExternal(void) {
    UIScreen *screen = StrataExternalScreen();
    if (!screen) {
        StrataKeepOnPhone = NO;
        if (StrataMovedWindows.count) StrataRestoreWindows();
        return;
    }
    if (StrataKeepOnPhone) return;

    UIWindowScene *external = nil;
    NSMutableArray<UIWindow *> *candidates = [NSMutableArray new];
    BOOL usesScenes = NO;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.screen == screen) {
            external = windowScene;
        } else {
            usesScenes = YES;
            [candidates addObjectsFromArray:windowScene.windows];
        }
    }
    if (usesScenes && !external) return;
    if (!usesScenes) [candidates addObjectsFromArray:UIApplication.sharedApplication.windows];

    screen.overscanCompensation = UIScreenOverscanCompensationNone;
    CGRect target = external ? external.coordinateSpace.bounds : screen.bounds;
    CGFloat height = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad ? 810 : 430;
    CGFloat scale = MAX(1, target.size.height / height);

    for (UIWindow *window in candidates) {
        if (window == StrataPhoneCover || window.hidden || window.windowLevel >= UIWindowLevelStatusBar || window.screen == screen) continue;
        UIWindowScene *original = window.windowScene;
        [StrataMovedWindows addObject:@{@"window": window, @"scene": original ?: (id)NSNull.null, @"frame": [NSValue valueWithCGRect:window.frame]}];
        if (external) window.windowScene = external;
        else window.screen = screen;
        window.transform = CGAffineTransformIdentity;
        window.bounds = CGRectMake(0, 0, target.size.width / scale, target.size.height / scale);
        window.center = CGPointMake(CGRectGetMidX(target), CGRectGetMidY(target));
        window.transform = CGAffineTransformMakeScale(scale, scale);

        if (!StrataPhoneCover) {
            StrataPhoneCover = original ? [[UIWindow alloc] initWithWindowScene:original] : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
            StrataPhoneCover.rootViewController = [StrataPhoneCoverController new];
            StrataPhoneCover.hidden = NO;
        }
    }
}

static void StrataScheduleExternalUpdate(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ StrataUpdateExternal(); });
}

__attribute__((constructor))
static void StrataExternalAppsInit(void) {
    if (!NSUserDefaults.lcGuestAppId) return;
    id setting = [NSUserDefaults.lcSharedDefaults objectForKey:@"StrataExternalApps"];
    if (![setting boolValue]) return; // Off unless turned on in Settings.
    StrataMovedWindows = [NSMutableArray new];
    for (NSNotificationName name in @[UIScreenDidConnectNotification, UIScreenDidDisconnectNotification,
                                      UIApplicationDidBecomeActiveNotification, UIWindowDidBecomeVisibleNotification,
                                      UISceneWillConnectNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            // The cover becoming visible must not trigger another pass.
            if (note.object != StrataPhoneCover || !StrataPhoneCover) StrataScheduleExternalUpdate();
        }];
    }
}
