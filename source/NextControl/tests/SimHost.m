// Shows one design (or the Settings page) in the iOS Simulator, for the pictures.
#import "../NC.h"
@interface AppDelegate : UIResponder <UIApplicationDelegate> @property(nonatomic, strong) UIWindow *window; @end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSArray<NSString *> *a = NSProcessInfo.processInfo.arguments; NSUInteger i = [a indexOfObject:@"-scene"]; NSString *scene = i == NSNotFound ? @"0" : a[i + 1]; self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds]; NCSystem.shared.sample = YES;
    if ([scene isEqual:@"settings"]) { UIViewController *c = [NSClassFromString(@"NCRootController") new]; self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:c]; [self.window makeKeyAndVisible]; }
    else {
        UIViewController *c = [UIViewController new]; self.window.rootViewController = c; [self.window makeKeyAndVisible]; NCStage *s = [[NCStage alloc] initWithStyle:scene.integerValue]; s.frame = c.view.bounds; [c.view addSubview:s]; [s follow]; [s appear:0]; __weak NCStage *w = s; NCSystem.shared.changed = ^{ [w.face refresh]; }; NCSystem.shared.song = ^{ [w.face song]; };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ for (NCButton *b in s.face.buttons.copy) { [NCSystem.shared tap:b.item]; [NCSystem.shared tap:b.item]; } for (NSInteger k = 0; k < 4; k++) { [NCSystem.shared pickFocus:k]; [NCSystem.shared pickSim:k % 2]; } [NCSystem.shared pickFocus:3]; [NCSystem.shared pickSim:0]; [NCSystem.shared media:2]; [NCSystem.shared media:2]; for (NSInteger k = 0; k < 4; k++) { s.style = k; [s layoutIfNeeded]; } s.style = scene.integerValue; if ([scene hasSuffix:@"b"]) [s openLightFrom:s.face.subviews.lastObject sound:scene.integerValue % 2]; if ([scene hasSuffix:@"e"]) { NSArray *all = [s.face.buttons filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"loose == YES"]]; s.editing = YES; for (NCButton *b in all) if (arc4random_uniform(3)) continue; else [s.face move:b.item away:YES]; if (scene.integerValue % 2 == 0) s.othersOpen = YES; NCSetPref([NSString stringWithFormat:@"gone.%ld", (long)scene.integerValue], nil); } NSLog(@"SIMHOST ok %@", scene); });
    }
    return YES;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
