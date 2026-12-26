// Runs the real engine against stand-ins for Apple's classes, and takes the pictures.
#import "../NAL.h"
#import <notify.h>
#import <objc/runtime.h>
void MSHookMessageEx(Class cls, SEL sel, IMP imp, IMP *result) { Method m = class_getInstanceMethod(cls, sel); IMP old = method_setImplementation(m, imp); if (result) *result = old; }
void NALSimLock(BOOL locked);
NSDictionary *NALSimState(void);

@interface FakeContent : NSObject
@property(nonatomic, copy) NSString *title, *message, *defaultHeader; @property(nonatomic, strong) UIImage *icon; @property(nonatomic) BOOL isMessagingType;
@end
@implementation FakeContent @end
@interface FakeRequest : NSObject
@property(nonatomic, copy) NSString *notificationIdentifier, *sectionIdentifier; @property(nonatomic, strong) NSDate *timestamp; @property(nonatomic, strong) FakeContent *content; @property(nonatomic, strong) NSObject *defaultAction; @property(nonatomic) NSUInteger interruptionLevel; @property(nonatomic, copy) NSSet *requestDestinations;
@end
@implementation FakeRequest @end
@interface FakeSection : NSObject @property(nonatomic, strong) NSMutableArray *allNotificationRequests; @end
@implementation FakeSection @end
@interface FakeMaster : NSObject @property(nonatomic, strong) NSMutableArray *notificationSections; @end
@implementation FakeMaster @end
@interface NCNotificationListCell : UIView @end
@implementation NCNotificationListCell @end
@interface CSAdjunctItemView : UIView @end
@implementation CSAdjunctItemView @end
@interface NCNotificationStructuredListViewController : UIViewController
@property(nonatomic, strong) FakeMaster *masterList; @property(nonatomic, weak) id delegate; @property(nonatomic) BOOL deviceAuthenticated;
@end
@implementation NCNotificationStructuredListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.masterList = [FakeMaster new]; FakeSection *s = [FakeSection new]; s.allNotificationRequests = [NSMutableArray array]; self.masterList.notificationSections = [@[s] mutableCopy]; }
- (NSMutableArray *)all { return [self.masterList.notificationSections[0] allNotificationRequests]; }
- (void)insertNotificationRequest:(id)r { [[self all] addObject:r]; NCNotificationListCell *c = [[NCNotificationListCell alloc] initWithFrame:CGRectMake(10, 400 + 80 * [self all].count, 380, 70)]; c.backgroundColor = UIColor.magentaColor; [self.view addSubview:c]; }
- (void)modifyNotificationRequest:(__unused id)r {}
- (void)removeNotificationRequest:(id)r { [[self all] removeObject:r]; }
@end
@interface CSCombinedListViewController : UIViewController @property(nonatomic, strong) NCNotificationStructuredListViewController *list; @property(nonatomic) NSInteger opened, cleared; @end
@implementation CSCombinedListViewController
- (void)viewDidLoad { [super viewDidLoad]; self.list = [NCNotificationStructuredListViewController new]; self.list.delegate = self; [self addChildViewController:self.list]; self.list.view.frame = self.view.bounds; [self.view addSubview:self.list.view]; }
- (void)notificationStructuredListViewController:(id)l requestsExecuteAction:(__unused id)a forNotificationRequest:(__unused id)r requestAuthentication:(__unused BOOL)auth withParameters:(__unused id)p completion:(void (^)(BOOL))done { self.opened++; done(YES); }
- (void)notificationStructuredListViewController:(NCNotificationStructuredListViewController *)l requestsClearingNotificationRequests:(NSSet *)set { self.cleared += set.count; for (id r in set) [l removeNotificationRequest:r]; }
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate> @property(nonatomic, strong) UIWindow *window; @end
static NSInteger gBad;
static void Check(BOOL ok, NSString *what) { NSLog(@"SIMHOST %@ %@", ok ? @"ok  " : @"FAIL", what); if (!ok) gBad++; }
static UIView *Find(UIView *v, Class c) { if ([v isKindOfClass:c]) return v; for (UIView *s in v.subviews) { UIView *f = Find(s, c); if (f) return f; } return nil; }
static BOOL HasText(UIView *v, NSString *t) { if (v.hidden || v.alpha < 0.05) return NO; if ([v isKindOfClass:UILabel.class] && [((UILabel *)v).text containsString:t]) return YES; for (UIView *s in v.subviews) if (HasText(s, t)) return YES; return NO; }
static void After(double s, void (^b)(void)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }
static void Set(NSDictionary *d) { for (NSString *k in d) [NALConfig write:d[k] key:k]; notify_post(NALReloadName.UTF8String); }
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    NSArray *args = NSProcessInfo.processInfo.arguments; NSUInteger i = [args indexOfObject:@"-scene"]; NSString *scene = i == NSNotFound ? @"0" : args[i + 1];
    BOOL locked = [args containsObject:@"-locked"];
    if ([scene isEqualToString:@"settings"]) {
        UIViewController *root = [NSClassFromString(@"NALRootController") new];
        self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:root]; [self.window makeKeyAndVisible];
        NSUInteger at = [args indexOfObject:@"-scroll"];
        if (at != NSNotFound) After(1.5, ^{ UITableView *t = (UITableView *)Find(root.view, UITableView.class); [t setContentOffset:CGPointMake(0, [args[at + 1] doubleValue]) animated:NO]; });
        return YES;
    }
    CSCombinedListViewController *home = [CSCombinedListViewController new];
    self.window.rootViewController = home; [self.window makeKeyAndVisible];
    CAGradientLayer *sky = [CAGradientLayer layer]; sky.frame = self.window.bounds; sky.colors = @[(id)NALHex(@"#26405E").CGColor, (id)NALHex(@"#5B6F86").CGColor, (id)NALHex(@"#1B2A3A").CGColor]; [home.view.layer insertSublayer:sky atIndex:0];
    UILabel *time = [[UILabel alloc] initWithFrame:CGRectMake(0, 118, self.window.bounds.size.width, 104)]; time.text = @"9:41"; time.textColor = UIColor.whiteColor; time.textAlignment = NSTextAlignmentCenter; time.font = [UIFont systemFontOfSize:98 weight:UIFontWeightSemibold]; [home.view addSubview:time];
    BOOL tests = [scene isEqualToString:@"tests"];
    [NALConfig write:@NO key:@"sample"]; [NALConfig write:@(locked ? 0 : 1) key:@"content"]; [NALConfig write:@(tests ? 0 : scene.integerValue) key:@"style"]; [NALConfig write:@0 key:@"starts"];
    NSUInteger n = 0;
    for (NALItem *s in NALItem.samples) {
        FakeRequest *r = [FakeRequest new]; r.notificationIdentifier = [NSString stringWithFormat:@"n%lu", (unsigned long)n++]; r.sectionIdentifier = s.section; r.timestamp = s.date; r.interruptionLevel = 1; r.defaultAction = [NSObject new];
        r.content = [FakeContent new]; r.content.title = s.title; r.content.message = s.body; r.content.defaultHeader = s.app; r.content.icon = s.icon; r.content.isMessagingType = s.messaging;
        [home.list insertNotificationRequest:r];
    }
    After(0.5, ^{ NALSimLock(YES); });
    if (tests) [self run:home];
    return YES;
}
- (void)run:(CSCombinedListViewController *)home {
    UIView *v = home.view; Class stage = NALStage.class, cell = NCNotificationListCell.class;
    After(1.5, ^{
        Check(Find(v, stage) != nil, @"the design is up"); Check(HasText(Find(v, stage), @"Dinner") || HasText(Find(v, stage), @"dinner") || HasText(Find(v, stage), @"481 920"), @"text is shown when allowed");
        Check([Find(v, cell).layer.mask.name isEqualToString:@"NextAlerts"], @"Apple's cells are masked");
        Set(@{@"content": @0});
    });
    __block double at = 2.2;
    NSArray *secrets = @[@"481", @"Sara", @"184", @"dinner", @"Omar", @"Budget"];
    for (int s = 0; s < 5; s++) { After(at, ^{ Set(@{@"style": @(s), @"content": @0}); }); at += 0.7;
        After(at, ^{ BOOL leak = NO; for (NSString *w in secrets) leak |= HasText(Find(v, stage), w); Check(!leak, [NSString stringWithFormat:@"style %d gives nothing away while locked", s]); Set(@{@"content": @1}); }); at += 0.7;
        After(at, ^{ BOOL any = NO; for (NSString *w in secrets) any |= HasText(Find(v, stage), w); Check(any, [NSString stringWithFormat:@"style %d shows text once unlocked", s]);
            NALStage *st = (NALStage *)Find(v, stage); NSUInteger before = home.cleared; NALGroup *g = st.groups.firstObject; [st does:NALDoClear group:g]; Check(home.cleared == before + g.items.count, @"clear reaches iOS"); [st does:NALDoOpen group:st.groups.firstObject]; }); at += 0.9; }
    After(at, ^{ Check(home.opened == 5, @"open reaches iOS");
        CSAdjunctItemView *p = [[CSAdjunctItemView alloc] initWithFrame:CGRectMake(10, 620, 410, 180)]; [v addSubview:p]; }); at += 0.7;
    After(at, ^{ UIView *st = Find(v, stage); Check(CGRectGetMaxY(st.frame) <= 611, @"makes room for the music player"); Set(@{@"enabled": @NO}); }); at += 0.6;
    After(at, ^{ Check(Find(v, stage) == nil, @"switched off: design gone"); Check(Find(v, cell).layer.mask == nil && Find(v, cell).userInteractionEnabled, @"switched off: Apple's list is back"); Set(@{@"enabled": @YES}); }); at += 0.6;
    After(at, ^{ Check(Find(v, stage) != nil, @"on again"); NALSimLock(NO); }); at += 1.4;
    After(at, ^{ Check(Find(v, stage) == nil && Find(v, cell).layer.mask == nil, @"Notification Center keeps Apple's list"); NALSimLock(YES); }); at += 0.6;
    After(at, ^{ for (id r in [[(FakeSection *)home.list.masterList.notificationSections[0] allNotificationRequests] copy]) [home.list removeNotificationRequest:r]; }); at += 0.6;
    After(at, ^{ UIView *st = Find(v, stage); Check(st == nil || st.hidden, @"nothing left: nothing shown"); NSLog(@"SIMHOST %@", gBad ? @"TESTS FAILED" : @"TESTS OK"); });
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
