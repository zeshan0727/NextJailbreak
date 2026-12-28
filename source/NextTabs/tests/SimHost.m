// An ordinary app with an ordinary tab bar, for the pictures.
#import "../NT.h"
@interface Page : UITableViewController @end
@implementation Page
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 40; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p { UITableViewCell *c = [UITableViewCell new]; c.textLabel.text = [NSString stringWithFormat:@"%@ row %ld", self.title, (long)p.row]; c.imageView.image = [[UIImage systemImageNamed:@"circle.fill"] imageWithTintColor:[UIColor colorWithHue:p.row % 10 / 10.0 saturation:.6 brightness:.9 alpha:1] renderingMode:UIImageRenderingModeAlwaysOriginal]; return c; }
@end
@interface AppDelegate : UIResponder <UIApplicationDelegate> @property(nonatomic, strong) UIWindow *window; @end
static NTBar *Find(UIView *v) { if ([v isKindOfClass:NTBar.class]) return (id)v; for (UIView *s in v.subviews) { NTBar *b = Find(s); if (b) return b; } return nil; }
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    NSArray<NSString *> *a = NSProcessInfo.processInfo.arguments; NSUInteger x = [a indexOfObject:@"-scene"]; NSString *scene = x == NSNotFound ? @"0" : a[x + 1]; self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    if ([scene isEqual:@"settings"]) { self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[NSClassFromString(@"NTRootController") new]]; [self.window makeKeyAndVisible]; return YES; }
    int k = scene.intValue; NSArray *names = @[@[@"Today", @"Games", @"Apps", @"Arcade", @"Search"], @[@"Updates", @"Calls", @"Communities", @"Chats", @"You"], @[@"Favorites", @"Recents", @"Contacts", @"Keypad", @"Voicemail"]][k % 3], *icons = @[@[@"doc.text.image", @"gamecontroller.fill", @"square.stack.3d.up.fill", @"arcade.stick", @"magnifyingglass"], @[@"circle.dashed", @"phone", @"person.3", @"bubble.left.and.bubble.right.fill", @"person.crop.circle"], @[@"star.fill", @"clock.fill", @"person.crop.circle.fill", @"circle.grid.3x3.fill", @"recordingtape"]][k % 3];
    UITabBarController *c = [UITabBarController new]; NSMutableArray *all = [NSMutableArray array]; for (int i = 0; i < 5; i++) { Page *p = [Page new]; p.title = names[i]; UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:p]; n.tabBarItem = [[UITabBarItem alloc] initWithTitle:names[i] image:[UIImage systemImageNamed:icons[i]] tag:i]; [all addObject:n]; } c.viewControllers = all; if (k % 3 == 1) { [all[3] tabBarItem].badgeValue = @"1"; [all[0] tabBarItem].badgeValue = @""; c.tabBar.tintColor = [UIColor colorWithRed:.1 green:.65 blue:.35 alpha:1]; }
    self.window.overrideUserInterfaceStyle = k == 2 ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight; self.window.rootViewController = c; [self.window makeKeyAndVisible]; c.selectedIndex = [@[@0, @3, @2][k % 3] intValue];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NTBar *b = Find(self.window); if ([scene hasSuffix:@"m"]) { b.position = c.selectedIndex + .5; NSLog(@"SIMHOST ok %@", scene); return; }
        SEL pick = NSSelectorFromString(@"pick:"); for (NSInteger i = 0; i < 5; i++) { ((void (*)(id, SEL, NSInteger))objc_msgSend)(b, pick, i); if ((NSInteger)c.selectedIndex != i) NSLog(@"SIMHOST FAIL tab %ld gave %lu", (long)i, (unsigned long)c.selectedIndex); } ((void (*)(id, SEL, NSInteger))objc_msgSend)(b, pick, [@[@0, @3, @2][k % 3] intValue]);
        UIView *beside = [self.window hitTest:CGPointMake(6, self.window.bounds.size.height - 40) withEvent:nil], *on = [self.window hitTest:CGPointMake(self.window.bounds.size.width / 2, self.window.bounds.size.height - 45) withEvent:nil]; NSLog(@"SIMHOST ok %@, bar %@, beside it %@, on it %@", scene, b ? @"found" : @"MISSING", beside.class, on.class);
    }); return YES;
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
