// Runs the real Next Notify engine and settings pages inside a simulator app.
// SpringBoard's private classes are replaced by minimal stand-ins, so this checks
// rendering, engine hand-off and crashes - not SpringBoard's own behaviour.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../prefs/NNPrefs.h"
#import "../NNBridge.h"

static BOOL SimAsSpringBoard = YES;
static BOOL SimLocked = NO;

@implementation NSBundle (SimHost)
- (NSString *)sim_bundleIdentifier {
    return (SimAsSpringBoard && self == NSBundle.mainBundle) ? @"com.apple.springboard" : [self sim_bundleIdentifier];
}
+ (void)load { // before the engines' constructors
    method_exchangeImplementations(class_getInstanceMethod(self, @selector(bundleIdentifier)), class_getInstanceMethod(self, @selector(sim_bundleIdentifier)));
}
@end

@interface SBSystemApertureWindow : UIWindow
- (void)didMoveToScreen:(UIScreen *)screen;
@end
@implementation SBSystemApertureWindow
- (void)didMoveToScreen:(UIScreen *)screen {}
- (void)layoutSubviews { [super layoutSubviews]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
@end

@interface SBLockScreenManager : NSObject
@end
@implementation SBLockScreenManager
+ (instancetype)sharedInstance { static id s; if (!s) s = [self new]; return s; }
- (BOOL)isUILocked { return SimLocked; }
@end

@interface SimContent : NSObject
@property(copy) NSString *title, *message;
@end
@implementation SimContent @end
@interface NCNotificationAction : NSObject
@property(copy) NSString *identifier, *title;
@property unsigned long long behavior;
@end
@implementation NCNotificationAction @end
@interface SimRequest : NSObject
@property(copy) NSString *sectionIdentifier, *notificationIdentifier;
@property(strong) NSDate *timestamp;
@property(strong) SimContent *content;
@property(copy) NSDictionary *supplementaryActions;
@end
@implementation SimRequest @end

@interface NCNotificationShortLookViewController : UIViewController
@property(strong) id notificationRequest;
@end
@implementation NCNotificationShortLookViewController
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; }
- (void)viewDidAppear:(BOOL)a { [super viewDidAppear:a]; }
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; }
- (void)viewDidDisappear:(BOOL)a { [super viewDidDisappear:a]; }
- (void)viewDidLoad { [super viewDidLoad]; self.view.backgroundColor = UIColor.systemRedColor; self.view.layer.cornerRadius = 20; }
@end
@interface NCNotificationBannerSim : UIViewController
@end
@implementation NCNotificationBannerSim @end

@implementation PSSpecifier
+ (instancetype)emptyGroupSpecifier { return [self new]; }
- (id)propertyForKey:(NSString *)key { return nil; }
@end
@implementation PSListController
- (id)specifiers { return @[]; }
- (NSMutableArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target {
    NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:[[NSBundle bundleForClass:self.class] pathForResource:name ofType:@"plist"]];
    if (![plist[@"items"] count]) { NSLog(@"SIMHOST FAIL missing page %@", name); abort(); }
    return [NSMutableArray new];
}
- (void)reloadSpecifiers {}
- (void)viewDidLoad { [super viewDidLoad]; [self.view addSubview:[[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped]]; [self specifiers]; }
@end

static void After(double seconds, void (^block)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block); }

@interface SimDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@property(strong) SBSystemApertureWindow *aperture;
@property(strong) NCNotificationBannerSim *banner;
@property NSUInteger serial;
@end
@implementation SimDelegate
- (UIView *)wallpaper:(CGRect)frame {
    UIView *view = [[UIView alloc] initWithFrame:frame];
    view.backgroundColor = [UIColor colorWithRed:.106 green:.184 blue:.322 alpha:1];
    for (int i = 0; i < 12; i++) {
        UIView *icon = [[UIView alloc] initWithFrame:CGRectMake(30 + (i % 4) * 102, 300 + (i / 4) * 102, 64, 64)];
        icon.backgroundColor = [UIColor colorWithWhite:1 alpha:.14]; icon.layer.cornerRadius = 15; [view addSubview:icon];
    }
    return view;
}
- (void)deliver:(NSString *)bundle title:(NSString *)title text:(NSString *)text {
    [self.banner willMoveToParentViewController:nil]; [self.banner.view removeFromSuperview]; [self.banner removeFromParentViewController];
    SimRequest *request = [SimRequest new];
    request.sectionIdentifier = bundle; request.notificationIdentifier = [NSString stringWithFormat:@"sim-%lu", (unsigned long)++self.serial];
    request.timestamp = NSDate.date; request.content = [SimContent new]; request.content.title = title; request.content.message = text;
    NCNotificationAction *reply = [NCNotificationAction new]; reply.identifier = @"reply"; reply.title = @"Reply"; reply.behavior = 1;
    NCNotificationAction *read = [NCNotificationAction new]; read.identifier = @"read"; read.title = @"Mark as Read";
    request.supplementaryActions = @{@"default": @[reply, read]};
    NCNotificationShortLookViewController *look = [NCNotificationShortLookViewController new]; look.notificationRequest = request;
    self.banner = [NCNotificationBannerSim new];
    [self.banner addChildViewController:look]; look.view.frame = CGRectMake(0, 0, 398, 76); [self.banner.view addSubview:look.view]; [look didMoveToParentViewController:self.banner];
    UIViewController *root = self.window.rootViewController;
    [root addChildViewController:self.banner]; self.banner.view.frame = CGRectMake(16, 190, 398, 76); [root.view addSubview:self.banner.view]; [self.banner didMoveToParentViewController:root];
}
- (UIView *)card { for (UIView *v in self.aperture.subviews) if ([NSStringFromClass(v.class) isEqualToString:@"NANNotificationCard"]) return v; return nil; }
- (void)stress:(int)round {
    if (round >= 260) {
        NNPost(@"com.nextsolution.notifyglow/stop");
        After(3, ^{ NSLog(@"SIMHOST STRESS OK cards=%lu", (unsigned long)self.serial); });
        return;
    }
    NSArray *apps = @[@"com.apple.MobileSMS", @"net.whatsapp.WhatsApp", @"com.apple.mobilemail", @"com.example.other", @""];
    UIControl *card = (UIControl *)self.card;
    switch (arc4random_uniform(13)) {
        case 0: case 1: case 2: [self deliver:apps[arc4random_uniform(5)] title:@"Title" text:@"Body text for the stress run"]; break;
        case 3: [card sendActionsForControlEvents:UIControlEventTouchUpInside]; break;
        case 4: if ([card respondsToSelector:NSSelectorFromString(@"dismissTapped")]) { IMP f = [card methodForSelector:NSSelectorFromString(@"dismissTapped")]; ((void (*)(id, SEL))f)(card, NSSelectorFromString(@"dismissTapped")); } break;
        case 5: NNSet(@"NotificationGlowStyle", @(arc4random_uniform(15))); break;
        case 6: NNSet(@"NotificationIslandShapeStyle", @(arc4random_uniform(5))); break;
        case 7: NNSet(@"NotificationIslandVerticalPosition", @(arc4random_uniform(3) * .5)); break;
        case 8: NNSet(@"NextNotifyGlowFollowsCard", @(arc4random_uniform(4) > 0)); break;
        case 9: NNSet(arc4random_uniform(2) ? @"NotificationIslandEnabled" : @"NotificationGlowEnabled", @(arc4random_uniform(4) > 0)); break;
        case 10: SimLocked = arc4random_uniform(3) == 0; NNSet(@"NotificationGlowLockStyle", @[@0, @1, @2, @3, @9][arc4random_uniform(5)]); break;
        case 11: NNPost(@[@"com.nextsolution.unlockvibrate/test-dynamic-island-suite", @"com.nextsolution.notifyglow/test-selected", @"com.nextsolution.notifyglow/test-floating", @"com.nextsolution.notifyglow/stop-floating", @"com.nextsolution.notifyglow/stop"][arc4random_uniform(5)]); break;
        case 12: NNSet(@"NotificationGlowFloatingEnabled", @(arc4random_uniform(2))); NNSet(@"NotificationGlowFloatingAllApps", @YES); break;
    }
    After(.02 + arc4random_uniform(20) / 100.0, ^{ [self stress:round + 1]; });
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSString *scene = [NSUserDefaults.standardUserDefaults stringForKey:@"scene"] ?: @"card";
    SimLocked = [NSUserDefaults.standardUserDefaults boolForKey:@"locked"];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSDictionary *pages = @{@"hub": @"NNHubController", @"island": @"NNIslandController", @"glow": @"NNGlowController", @"floating": @"NNFloatingController"};
    if (pages[scene]) {
        UIViewController *page = [NSClassFromString(pages[scene]) new], *back = [UIViewController new];
        back.title = [scene isEqualToString:@"hub"] ? @"Settings" : @"Next Notify";
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:back];
        [nav pushViewController:page animated:NO];
        self.window.rootViewController = nav;
        [self.window makeKeyAndVisible];
        double offset = [NSUserDefaults.standardUserDefaults doubleForKey:@"scroll"];
        if (offset > 0) After(.6, ^{
            UIScrollView *scroll = nil;
            for (UIView *v in [@[page.view] arrayByAddingObjectsFromArray:page.view.subviews]) if ([v isKindOfClass:NNPageView.class]) scroll = (UIScrollView *)v;
            scroll.contentOffset = CGPointMake(0, MIN(offset, scroll.contentSize.height - scroll.bounds.size.height + scroll.adjustedContentInset.bottom));
        });
        if ([scene isEqualToString:@"glow"]) for (NSString *name in @[@"Motion", @"Locked", @"Lighting", @"Timing", @"Fire", @"Icon", @"Apps", @"Testing", @"Recovery"]) [NNGlowPage(name) loadViewIfNeeded];
        [NNFloatingAppsPicker() loadViewIfNeeded];
        return YES;
    }
    UIViewController *root = [UIViewController new];
    self.window.rootViewController = root;
    [root.view addSubview:[self wallpaper:UIScreen.mainScreen.bounds]];
    [self.window makeKeyAndVisible];
    After(.3, ^{ // UIKit wants every launch-time window to have a root controller
        self.aperture = [[SBSystemApertureWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        self.aperture.windowLevel = UIWindowLevelAlert + 10; self.aperture.backgroundColor = UIColor.clearColor; self.aperture.hidden = NO;
        [self.aperture setNeedsLayout];
    });
    if ([scene isEqualToString:@"stress"]) { After(1, ^{ [self stress:0]; }); return YES; }
    After(1, ^{
        if (![scene isEqualToString:@"test"]) [self deliver:@"com.apple.MobileSMS" title:@"Sara" text:@"See you at seven tonight. Same place as last time?"];
        else NNPost(@"com.nextsolution.unlockvibrate/test-dynamic-island-suite");
        NSString *then = [NSUserDefaults.standardUserDefaults stringForKey:@"then"];
        if ([then isEqualToString:@"expand"]) After(.9, ^{ [(UIControl *)self.card sendActionsForControlEvents:UIControlEventTouchUpInside]; });
        After(2.2, ^{ NSLog(@"SIMHOST card=%d bannerHidden=%d outline=%@", self.card != nil, self.banner.childViewControllers.firstObject.view.hidden, NSStringFromCGRect(NNIslandCardOutline().bounds)); });
    });
    return YES;
}
@end

int main(int argc, char **argv) {
    SimAsSpringBoard = NO; // only the engines' constructors need it
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"SimDelegate"); }
}
